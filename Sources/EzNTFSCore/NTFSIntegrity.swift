import Darwin
import Foundation

/// Read-only on-disk checks run by the mount service before an armed recovery
/// record may be retired. Nothing here ever writes to the volume. Every read
/// goes through an injected closure so the same parser can verify a real
/// device, a private image clone, or a synthetic fixture in tests.
///
/// The three mandatory checks mirror what a technician would confirm by hand:
///   1. the $Volume dirty flag / "needs chkdsk" state is clean,
///   2. the $LogFile transaction log has a consistent restart area, and
///   3. the $Bitmap allocation bitmap is readable and its run map is valid.
/// A clean native read-only mount and a user acknowledgement are deliberately
/// not inputs: only these independent checks can clear the protection record.
public enum NTFSIntegrity {

    public struct Reading: Equatable, Sendable {
        public let offset: Int64
        public let count: Int
        public init(offset: Int64, count: Int) { self.offset = offset; self.count = count }
    }

    /// Returns exactly `count` bytes at `offset`, or throws. Implementations must
    /// not cache stale data across a re-arm and must fail closed on short reads.
    public typealias Reader = (Int64, Int) throws -> Data

    public enum Check: String, Sendable, CaseIterable {
        case boot, dirtyFlag, transactionLog, allocationBitmap
    }

    public struct Report: Equatable, Sendable {
        public let checks: [Check: Bool]
        public let details: [String]
        public var passed: Bool { Check.allCases.allSatisfy { checks[$0] == true } }

        public init(checks: [Check: Bool], details: [String]) {
            self.checks = checks
            self.details = details
        }
    }

    /// Machine-readable failure reasons; the app maps these to localized,
    /// actionable messages while the raw detail stays in technical info.
    public enum Failure: Error, Equatable, Sendable {
        case unreadable(String)
        case invalidBoot(String)
        case dirtyVolume(String)
        case journal(String)
        case bitmap(String)
        case identity(String)

        public var reason: String {
            switch self {
            case .unreadable(let d): return "unreadable:\(d)"
            case .invalidBoot(let d): return "boot:\(d)"
            case .dirtyVolume(let d): return "dirty:\(d)"
            case .journal(let d): return "journal:\(d)"
            case .bitmap(let d): return "bitmap:\(d)"
            case .identity(let d): return "identity:\(d)"
            }
        }
    }

    // MARK: - On-disk constants

    private static let bytesPerSectorRange = 512...4096
    private static let mftRecordNumber = 0
    private static let logFileRecordNumber = 2
    private static let volumeRecordNumber = 3
    private static let bitmapRecordNumber = 6

    private static let attrVolumeInformation: UInt32 = 0x70
    private static let attrData: UInt32 = 0x80

    // MARK: - Entry point

    /// Verifies the volume read-only. `expectedSerial` and `expectedBytes` come
    /// from the armed record / device identity; a mismatch fails closed.
    public static func verify(reader: Reader, expectedSerial: UInt64? = nil,
                              expectedBytes: UInt64? = nil) throws -> Report {
        var details: [String] = []
        var checks: [Check: Bool] = [:]

        let bootData = try read(reader, 0, 512, .unreadable("引导扇区不可读"))
        let boot = try parseBoot(bootData)
        checks[.boot] = true
        details.append("boot: sector=\(boot.bytesPerSector) cluster=\(boot.sectorsPerCluster) serial=\(boot.serial)")

        if let expectedSerial, boot.serial != expectedSerial {
            throw Failure.identity("卷序列号与保护记录不一致")
        }
        let volumeBytes = boot.totalSectors * UInt64(boot.bytesPerSector)
        if let expectedBytes, expectedBytes > 0,
           abs(Int64(volumeBytes) - Int64(expectedBytes)) > Int64(boot.clusterBytes) {
            throw Failure.identity("卷容量与保护记录不一致")
        }

        let recordSize = boot.mftRecordSize
        let mftBase = Int64(boot.mftLCN) * Int64(boot.clusterBytes)

        // $MFT itself must be readable and well formed before trusting any file record.
        _ = try fileRecord(reader, number: mftRecordNumber, base: mftBase, size: recordSize,
                           clusterBytes: boot.clusterBytes)

        // 1. Dirty flag from $VOLUME_INFORMATION.
        let volumeRecord = try fileRecord(reader, number: volumeRecordNumber, base: mftBase, size: recordSize,
                                          clusterBytes: boot.clusterBytes)
        let flags = try volumeFlags(volumeRecord, clusterBytes: boot.clusterBytes, reader: reader)
        let dirty = flags & 0x0001 != 0
        let needsChkdsk = flags & 0x0004 != 0
        if dirty || needsChkdsk {
            checks[.dirtyFlag] = false
            details.append("volume flags=0x\(String(format: "%04x", flags)) dirty=\(dirty) chkdsk=\(needsChkdsk)")
            throw Failure.dirtyVolume(dirty ? "卷标记为脏（未正常卸载）" : "卷需要磁盘检查")
        }
        checks[.dirtyFlag] = true
        details.append("volume flags=0x\(String(format: "%04x", flags)) clean")

        // 2. Transaction log restart record.
        let logRecord = try fileRecord(reader, number: logFileRecordNumber, base: mftBase, size: recordSize,
                                       clusterBytes: boot.clusterBytes)
        let restart = try logRestart(logRecord, clusterBytes: boot.clusterBytes, reader: reader)
        guard restart.hasValidRestart else {
            checks[.transactionLog] = false
            details.append("LogFile restart invalid")
            throw Failure.journal("事务日志重启记录无效")
        }
        checks[.transactionLog] = true
        details.append("LogFile restart lsn=\(restart.currentLSN)")

        // 3. Allocation bitmap readable with a valid run map.
        let bitmapRecord = try fileRecord(reader, number: bitmapRecordNumber, base: mftBase, size: recordSize,
                                          clusterBytes: boot.clusterBytes)
        let bitmapBytes = try bitmapSize(bitmapRecord, clusterBytes: boot.clusterBytes, reader: reader)
        guard bitmapBytes > 0 else {
            checks[.allocationBitmap] = false
            details.append("Bitmap empty")
            throw Failure.bitmap("分配位图为空或不可读")
        }
        checks[.allocationBitmap] = true
        details.append("bitmap bytes=\(bitmapBytes)")

        return Report(checks: checks, details: details)
    }

    // MARK: - Boot sector

    private struct Boot {
        let bytesPerSector: Int
        let sectorsPerCluster: Int
        let totalSectors: UInt64
        let mftLCN: UInt64
        let serial: UInt64
        var clusterBytes: Int { bytesPerSector * sectorsPerCluster }
        var mftRecordSize: Int {
            // Signed value at 0x40: positive = clusters, negative = 2^(-n) bytes.
            let raw = Int8(bitPattern: UInt8(bootRecordSize))
            return raw > 0 ? Int(raw) * clusterBytes : 1 << Int(-raw)
        }
        let bootRecordSize: UInt8
    }

    private static func parseBoot(_ data: Data) throws -> Boot {
        guard data.count >= 512, data[510] == 0x55, data[511] == 0xAA else {
            throw Failure.invalidBoot("引导扇区签名无效")
        }
        guard String(data: data[3..<11], encoding: .ascii) == "NTFS    " else {
            throw Failure.invalidBoot("不是 NTFS 卷")
        }
        let bps = Int(u16(data, 11))
        let spc = Int(data[13])
        guard bytesPerSectorRange.contains(bps), spc > 0, spc <= 128, bps * spc <= 1 << 20 else {
            throw Failure.invalidBoot("扇区/簇参数无效")
        }
        let total = u64(data, 40)
        let mft = u64(data, 48)
        let serial = u64(data, 72)
        guard total > 0, mft > 0, mft < total else {
            throw Failure.invalidBoot("MFT 位置无效")
        }
        return Boot(bytesPerSector: bps, sectorsPerCluster: spc, totalSectors: total,
                    mftLCN: mft, serial: serial, bootRecordSize: data[64])
    }

    // MARK: - MFT file records

    private struct FileRecord {
        let data: Data
        let firstAttribute: Int
        let sequence: UInt16
        let inUse: Bool
    }

    private static func fileRecord(_ reader: Reader, number: Int, base: Int64, size: Int,
                                   clusterBytes: Int) throws -> FileRecord {
        let offset = base + Int64(number * size)
        var raw = try read(reader, offset, size, .unreadable("MFT 记录 \(number) 不可读"))
        guard raw.count == size, String(data: raw[0..<4], encoding: .ascii) == "FILE" else {
            throw Failure.unreadable("MFT 记录 \(number) 签名无效")
        }
        try applyFixups(&raw, recordSize: size)
        let flags = u16(raw, 22)
        return FileRecord(data: raw, firstAttribute: Int(u16(raw, 20)),
                          sequence: u16(raw, 16), inUse: flags & 0x0001 != 0)
    }

    /// NTFS stores a 2-byte update sequence array (USA): the first entry is the
    /// fixup value; the last 2 bytes of each 512-byte sector hold the original
    /// value. Restoring them validates that no torn write occurred.
    private static func applyFixups(_ data: inout Data, recordSize: Int) throws {
        let usaOffset = Int(u16(data, 4))
        let usaCount = Int(u16(data, 6)) // includes the fixup value itself
        guard usaOffset > 0, usaCount > 0, usaOffset + usaCount * 2 <= data.count else {
            throw Failure.unreadable("MFT 更新序列数组无效")
        }
        let fixup = u16(data, usaOffset)
        let sectorSize = 512
        let sectors = recordSize / sectorSize
        guard sectors == usaCount - 1 else {
            throw Failure.unreadable("MFT 更新序列数量不匹配")
        }
        for index in 0..<sectors {
            let trailer = (index + 1) * sectorSize - 2
            guard trailer >= 0, trailer + 2 <= data.count else { throw Failure.unreadable("MFT 扇区越界") }
            guard u16(data, trailer) == fixup else {
                throw Failure.unreadable("MFT 扇区更新序列不匹配")
            }
            let original = u16(data, usaOffset + (index + 1) * 2)
            data[trailer] = UInt8(truncatingIfNeeded: original)
            data[trailer + 1] = UInt8(truncatingIfNeeded: original >> 8)
        }
    }

    private struct Attribute {
        let type: UInt32
        let resident: Bool
        let value: Data
        let nonResidentBase: Int64
        let runOffset: Int
    }

    private static func attributes(_ record: FileRecord) throws -> [Attribute] {
        var result: [Attribute] = []
        var offset = record.firstAttribute
        let data = record.data
        guard offset >= 0, offset < data.count else { throw Failure.unreadable("属性偏移无效") }
        while offset + 16 <= data.count {
            let type = u32(data, offset)
            if type == 0xFFFFFFFF { break } // end marker
            let length = Int(u32(data, offset + 4))
            guard length >= 16, offset + length <= data.count else {
                throw Failure.unreadable("属性长度无效")
            }
            let resident = data[offset + 8] == 0
            if resident {
                let valueLength = Int(u32(data, offset + 16))
                let valueOffset = Int(u16(data, offset + 20))
                guard offset + valueOffset + valueLength <= data.count else {
                    throw Failure.unreadable("常驻属性值越界")
                }
                result.append(Attribute(type: type, resident: true,
                                        value: Data(data[(offset + valueOffset)..<(offset + valueOffset + valueLength)]),
                                        nonResidentBase: 0, runOffset: 0))
            } else {
                result.append(Attribute(type: type, resident: false, value: Data(),
                                        nonResidentBase: 0, runOffset: offset + Int(u16(data, offset + 32))))
            }
            offset += length
        }
        return result
    }

    // MARK: - Dirty flag

    private static func volumeFlags(_ record: FileRecord, clusterBytes: Int, reader: Reader) throws -> UInt16 {
        let list = try attributes(record)
        guard let info = list.first(where: { $0.type == attrVolumeInformation && $0.resident }) else {
            throw Failure.dirtyVolume("缺少 $VOLUME_INFORMATION")
        }
        // $VOLUME_INFORMATION: major(1) minor(1) flags(2) at offset 8.
        guard info.value.count >= 10 else { throw Failure.dirtyVolume("$VOLUME_INFORMATION 不完整") }
        return u16(info.value, 8)
    }

    // MARK: - Transaction log

    private static func logRestart(_ record: FileRecord, clusterBytes: Int, reader: Reader) throws ->
        (hasValidRestart: Bool, currentLSN: UInt64) {
        let list = try attributes(record)
        guard let dataAttr = list.first(where: { $0.type == attrData }) else {
            throw Failure.journal("缺少 $LogFile $DATA")
        }
        let header: Data
        if dataAttr.resident {
            header = Data(dataAttr.value.prefix(512))
        } else {
            let runs = try decodeRuns(record.data, at: dataAttr.runOffset)
            guard let first = runs.first, first.length > 0 else { throw Failure.journal("$LogFile 数据区无效") }
            let offset = Int64(first.lcn) * Int64(clusterBytes)
            header = try read(reader, offset, 512, .journal("$LogFile 数据不可读"))
        }
        guard header.count >= 512 else { throw Failure.journal("$LogFile 数据不完整") }
        // The log header repeats a 64-bit LSN and an "RSTR" signature in two
        // restart areas (offsets 8 and 0x38). At least one must carry RSTR.
        let areaA = String(data: header[16..<20], encoding: .ascii) == "RSTR"
        let areaB = String(data: header[64..<68], encoding: .ascii) == "RSTR"
        let lsn = u64(header, 0)
        return (areaA || areaB, lsn)
    }

    // MARK: - Allocation bitmap

    private static func bitmapSize(_ record: FileRecord, clusterBytes: Int, reader: Reader) throws -> Int {
        let list = try attributes(record)
        guard let dataAttr = list.first(where: { $0.type == attrData }) else {
            throw Failure.bitmap("缺少 $Bitmap $DATA")
        }
        if dataAttr.resident { return dataAttr.value.count }
        let runs = try decodeRuns(record.data, at: dataAttr.runOffset)
        let total = runs.reduce(0) { $0 + $1.length * clusterBytes }
        guard total > 0 else { throw Failure.bitmap("$Bitmap 数据区无效") }
        // Touch the first cluster to prove the bitmap is actually readable now.
        guard let first = runs.first, first.lcn >= 0 else { throw Failure.bitmap("$Bitmap 运行列表无效") }
        _ = try read(reader, Int64(first.lcn) * Int64(clusterBytes), min(512, clusterBytes),
                     .bitmap("$Bitmap 数据不可读"))
        return total
    }

    private struct Run { let lcn: Int; let length: Int }

    /// Decodes NTFS mapping pairs (data runs). Returns logical clusters; the
    /// caller multiplies by cluster size. A malformed list fails closed.
    private static func decodeRuns(_ data: Data, at offset: Int) throws -> [Run] {
        var runs: [Run] = []
        var index = offset
        var lcn = 0
        guard offset >= 0, offset < data.count else { throw Failure.unreadable("数据运行偏移无效") }
        while index < data.count {
            let header = data[index]
            index += 1
            if header == 0 { break } // end of runs
            let lengthSize = Int(header & 0x0F)
            let offsetSize = Int((header >> 4) & 0x0F)
            guard lengthSize > 0, lengthSize <= 8, offsetSize <= 8,
                  index + lengthSize + offsetSize <= data.count else {
                throw Failure.unreadable("数据运行头部无效")
            }
            let length = Int(readLE(data, index, lengthSize, signed: false))
            index += lengthSize
            let delta = Int(readLE(data, index, offsetSize, signed: true))
            index += offsetSize
            guard length > 0 else { throw Failure.unreadable("数据运行长度无效") }
            lcn += delta
            guard lcn >= 0 else { throw Failure.unreadable("数据运行位置无效") }
            runs.append(Run(lcn: lcn, length: length))
        }
        guard !runs.isEmpty else { throw Failure.unreadable("数据运行为空") }
        return runs
    }

    // MARK: - Byte helpers

    private static func read(_ reader: Reader, _ offset: Int64, _ count: Int, _ error: Failure) throws -> Data {
        do {
            let data = try reader(offset, count)
            guard data.count == count else { throw error }
            return data
        } catch let failure as Failure { throw failure }
        catch { throw error }
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        var value: UInt32 = 0
        for i in 0..<4 { value |= UInt32(data[offset + i]) << (8 * UInt32(i)) }
        return value
    }

    private static func u64(_ data: Data, _ offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<8 { value |= UInt64(data[offset + i]) << (8 * UInt64(i)) }
        return value
    }

    private static func readLE(_ data: Data, _ offset: Int, _ count: Int, signed: Bool) -> Int64 {
        var raw: UInt64 = 0
        for i in 0..<count { raw |= UInt64(data[offset + i]) << (8 * UInt64(i)) }
        if signed && count > 0 && data[offset + count - 1] & 0x80 != 0 {
            raw |= (~0 as UInt64) << (8 * UInt64(count))
        }
        return Int64(bitPattern: raw)
    }
}

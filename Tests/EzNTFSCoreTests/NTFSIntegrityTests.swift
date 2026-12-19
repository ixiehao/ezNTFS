import Foundation
import Testing
@testable import EzNTFSCore

/// Builds a minimal but structurally valid NTFS image in memory: a boot sector
/// plus $MFT, $LogFile, $Volume and $Bitmap file records with proper update
/// sequence arrays and resident attributes. Each mutator flips exactly one
/// condition so a single mandatory check fails.
struct NTFSIntegrityTests {

    private let sector = 512
    private let recordSize = 1024
    private let mftLCN: UInt64 = 1
    private let totalSectors: UInt64 = 20_000
    private let serial: UInt64 = 0x1234_5678_9ABC_DEF0

    private struct Image {
        var bytes: [UInt8]
        func reader(offset: Int64, count: Int) throws -> Data {
            guard offset >= 0, count > 0, offset + Int64(count) <= bytes.count else {
                throw NTFSIntegrity.Failure.unreadable("out of range")
            }
            let start = Int(offset)
            return Data(bytes[start..<(start + count)])
        }
    }

    private func put16(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt16) {
        bytes[offset] = UInt8(truncatingIfNeeded: value)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    private func put32(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt32) {
        for i in 0..<4 { bytes[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(i))) }
    }

    private func put64(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt64) {
        for i in 0..<8 { bytes[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * UInt64(i))) }
    }

    private func write(_ text: String, into bytes: inout [UInt8], at offset: Int) {
        for (i, byte) in Array(text.utf8).enumerated() { bytes[offset + i] = byte }
    }

    /// Resident attribute header: type, length, resident(0), value length/offset.
    private func residentAttribute(_ bytes: inout [UInt8], at offset: Int, type: UInt32,
                                   value: [UInt8]) {
        put32(&bytes, offset, type)
        put32(&bytes, offset + 4, UInt32(16 + value.count))
        bytes[offset + 8] = 0 // resident
        bytes[offset + 9] = 0 // no name
        put16(&bytes, offset + 10, 0) // name offset
        put16(&bytes, offset + 12, 0) // flags
        put16(&bytes, offset + 14, 1) // attribute id
        put32(&bytes, offset + 16, UInt32(value.count))
        put16(&bytes, offset + 20, 22) // value offset
        for (i, byte) in value.enumerated() { bytes[offset + 22 + i] = byte }
    }

    /// Creates one FILE record at `offset` with a valid USA and attributes.
    private func fileRecord(_ bytes: inout [UInt8], at offset: Int, sequence: UInt16 = 1,
                            attributes: (inout [UInt8], Int) -> Void) {
        write("FILE", into: &bytes, at: offset)
        put16(&bytes, offset + 4, 0x30) // USA offset
        put16(&bytes, offset + 6, 3)    // USA count (fixup + 2 sectors)
        put16(&bytes, offset + 8, 0)    // LSN low
        put16(&bytes, offset + 16, sequence)
        put16(&bytes, offset + 20, 0x38) // first attribute
        put16(&bytes, offset + 22, 1)    // in use
        put32(&bytes, offset + 24, UInt32(recordSize))
        put32(&bytes, offset + 28, UInt32(recordSize))
        put16(&bytes, offset + 0x30, 0xA5A5) // USA fixup value (slots filled after attributes)
        // Attributes are written first; NTFS applies the update sequence fixup
        // last, so the trailer slots always hold the fixup value on disk.
        attributes(&bytes, offset + 0x38)
        let fixup: UInt16 = 0xA5A5
        put16(&bytes, offset + 0x30, fixup)
        put16(&bytes, offset + 0x32, 0) // original trailer for sector 0
        put16(&bytes, offset + 0x34, 0) // original trailer for sector 1
        put16(&bytes, offset + sector - 2, fixup)
        put16(&bytes, offset + recordSize - 2, fixup)
    }

    private func buildImage(dirty: Bool = false, validLog: Bool = true,
                            hasBitmap: Bool = true) -> Image {
        var bytes = [UInt8](repeating: 0, count: 1_048_576) // 1 MiB
        // Boot sector.
        write("NTFS    ", into: &bytes, at: 3)
        put16(&bytes, 11, UInt16(sector))
        bytes[13] = 1 // sectors per cluster
        put64(&bytes, 40, totalSectors)
        put64(&bytes, 48, mftLCN)
        bytes[64] = 0xF6 // clusters per MFT record = 2^10 = 1024 bytes
        put64(&bytes, 72, serial)
        bytes[510] = 0x55
        bytes[511] = 0xAA

        let base = Int(mftLCN) * sector
        for number in [0, 2, 3, 6] {
            let offset = base + number * recordSize
            switch number {
            case 0: // $MFT: just an end marker.
                fileRecord(&bytes, at: offset) { record, attr in
                    put32(&record, attr, 0xFFFFFFFF)
                }
            case 2: // $LogFile: resident $DATA with RSTR restart marker.
                fileRecord(&bytes, at: offset) { record, attr in
                    var value = [UInt8](repeating: 0, count: 512)
                    put64(&value, 0, 4242) // LSN
                    write(validLog ? "RSTR" : "XXXX", into: &value, at: 16)
                    residentAttribute(&record, at: attr, type: 0x80, value: value)
                    put32(&record, attr + 16 + value.count, 0xFFFFFFFF)
                }
            case 3: // $Volume: $VOLUME_INFORMATION with flags at value offset 8.
                fileRecord(&bytes, at: offset) { record, attr in
                    var value = [UInt8](repeating: 0, count: 10)
                    value[0] = 3 // major
                    value[1] = 1 // minor
                    put16(&value, 8, dirty ? 0x0001 : 0x0000)
                    residentAttribute(&record, at: attr, type: 0x70, value: value)
                    put32(&record, attr + 16 + value.count, 0xFFFFFFFF)
                }
            case 6: // $Bitmap: resident $DATA (non-empty).
                fileRecord(&bytes, at: offset) { record, attr in
                    if hasBitmap {
                        let value = [UInt8](repeating: 0xFF, count: 64)
                        residentAttribute(&record, at: attr, type: 0x80, value: value)
                        put32(&record, attr + 16 + value.count, 0xFFFFFFFF)
                    } else {
                        put32(&record, attr, 0xFFFFFFFF)
                    }
                }
            default: break
            }
        }
        return Image(bytes: bytes)
    }

    @Test func cleanVolumePassesAllMandatoryChecks() throws {
        let image = buildImage()
        let report = try NTFSIntegrity.verify(reader: image.reader)
        #expect(report.passed)
        #expect(report.checks[.dirtyFlag] == true)
        #expect(report.checks[.transactionLog] == true)
        #expect(report.checks[.allocationBitmap] == true)
    }

    @Test func expectedIdentityMustMatchBootSector() throws {
        let image = buildImage()
        #expect(throws: NTFSIntegrity.Failure.self) {
            try NTFSIntegrity.verify(reader: image.reader, expectedSerial: serial + 1)
        }
        #expect(throws: NTFSIntegrity.Failure.self) {
            try NTFSIntegrity.verify(reader: image.reader, expectedBytes: 4096)
        }
    }

    @Test func dirtyVolumeIsRejected() throws {
        let image = buildImage(dirty: true)
        #expect(throws: NTFSIntegrity.Failure.self) {
            _ = try NTFSIntegrity.verify(reader: image.reader)
        }
    }

    @Test func brokenTransactionLogIsRejected() throws {
        let image = buildImage(validLog: false)
        #expect(throws: NTFSIntegrity.Failure.self) {
            _ = try NTFSIntegrity.verify(reader: image.reader)
        }
    }

    @Test func missingBitmapIsRejected() throws {
        let image = buildImage(hasBitmap: false)
        #expect(throws: NTFSIntegrity.Failure.self) {
            _ = try NTFSIntegrity.verify(reader: image.reader)
        }
    }

    @Test func invalidBootSignatureIsRejected() throws {
        var image = buildImage()
        image.bytes[510] = 0
        #expect(throws: NTFSIntegrity.Failure.self) {
            _ = try NTFSIntegrity.verify(reader: image.reader)
        }
    }

    @Test func shortReadsFailClosed() throws {
        let short: NTFSIntegrity.Reader = { _, _ in Data([0x55, 0xAA]) }
        #expect(throws: NTFSIntegrity.Failure.self) {
            _ = try NTFSIntegrity.verify(reader: short)
        }
    }
}

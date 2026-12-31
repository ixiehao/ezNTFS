import Darwin
import Foundation

public enum Mounting {
    public static let releasePendingMessage = "macOS 尚未释放这个 NTFS 分区。"
    public static let driverReadOnlyMessage = "NTFS-3G 只以只读模式打开了这个卷。"
    public static let confirmationPendingMessage = "等待确认 NTFS 读写挂载超时。"
    public static let confirmationEndedMessage = "驱动已退出，未确认目标卷读写挂载。"
    private static let mountPointErrorPrefix = "Mount point error "
    private static let mountPointConflictPrefix = "Mount point conflict: "

    public enum MountPointConflict: String, Sendable {
        case mountedVolume, directory, symbolicLink, existingItem
    }

    public enum RecoveryStatus: String, Sendable {
        case readOnly = "已确认原生只读挂载。"
        case driverReadOnly = "已确认 NTFS-3G 只读挂载。"
        case unconfirmed = "未能确认只读挂载已恢复。"
    }

    struct DriverReadOnlyFallback: LocalizedError {
        let diagnostic: String

        var errorDescription: String? {
            [driverReadOnlyMessage, diagnostic, RecoveryStatus.driverReadOnly.rawValue]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
    }

    public static func failureParts(_ message: String) -> (cause: String, recovery: RecoveryStatus?) {
        let lines = message.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { RecoveryStatus(rawValue: $0) != nil }) else {
            return (message, nil)
        }
        return (lines[..<index].joined(separator: "\n"), RecoveryStatus(rawValue: lines[index]))
    }

    public static func mountPointFailure(in cause: String) -> (path: String, code: Int32, conflict: MountPointConflict?)? {
        let lines = cause.split(separator: "\n", maxSplits: 2)
        guard cause.hasPrefix(mountPointErrorPrefix),
              let header = lines.first else { return nil }
        let fields = header.dropFirst(mountPointErrorPrefix.count).split(separator: " ", maxSplits: 1)
        guard fields.count == 2, let code = Int32(fields[0]) else { return nil }
        let conflict = lines.count == 3 && lines[2].hasPrefix(mountPointConflictPrefix)
            ? MountPointConflict(rawValue: String(lines[2].dropFirst(mountPointConflictPrefix.count))) : nil
        return (String(fields[1]), code, conflict)
    }

    public static func privilegedMount(_ target: MountRequest, uid: UInt32, gid: UInt32,
                                       expectedNTFSSerial: UInt64? = nil) throws {
        guard geteuid() == 0, uid != 0 else { throw EZError("读写挂载需要 ezNTFS 系统服务。") }
        let partition = target.partition
        let transferSize = target.transferSize ?? .large
        let candidate = try Disks.volume(partition, known: [target.fingerprint])
        guard target.matches(candidate),
              candidate.testImageOwner == nil || candidate.testImageOwner == uid else {
            throw EZError("授权期间磁盘已变化，已取消操作。")
        }
        try SafeEjection.requireMountAllowed(candidate)
        try DriverSessions.service.status(candidate, uid: uid)
        if candidate.isWritable { return }
        try checkMountCandidate(candidate)
        guard candidate.fileSystemConfirmed else { throw EZError("macOS 尚未确认该卷为 NTFS。") }
        let driver = try SystemDriver.inspectDriver(requireStatus: true)

        // Dependency discovery runs an executable. Recheck the original connection before unmounting.
        let actual = try Disks.confirm(candidate)
        try DriverSessions.service.status(actual, uid: uid)
        if actual.isWritable { return }
        try checkMountCandidate(actual)
        let name = actual.name
        let usableName = name != "." && name != ".." && !name.isEmpty
            && !name.contains("/") && !name.contains(",") && !name.contains("\n")
        let label = usableName ? name : "ezNTFS"
        let source = "/dev/\(partition)"
        var preferredPoint = try preferredMountPoint(original: actual.mount?.path ?? candidate.mount?.path,
                                                     volumeName: name)
        var staging: URL?
        let confirmReleased = {
            guard try Disks.confirm(actual).hasReleasedMount else { throw EZError(releasePendingMessage) }
        }
        defer { if let staging { _ = rmdir(staging.path) } }
        try mountAfterRelease(partition: partition, confirm: {
            let current = try Disks.confirm(actual)
            try DriverSessions.service.status(current, uid: uid)
            if staging == nil, current.hasConfirmedNativeReadOnlyMount, let mount = current.mount {
                preferredPoint = try preferredMountPoint(original: mount.path, volumeName: name)
            }
            return current
        }, beforeUnmount: {
            try checkDeviceAccessBeforeUnmount(source)
        }, unmount: {
            try checkMountCandidate(Disks.confirm(actual))
            _ = try Tool.run(Disks.diskutil, ["unmount", source])
        }, restore: {
            if let path = staging?.path, rmdir(path) == 0 { staging = nil }
            try confirmReleased()
            _ = try Tool.run(Disks.diskutil, ["mount", "readOnly", source])
        }) {
            if staging == nil {
                try createMountPoint(preferredPoint, recheckReleased: confirmReleased)
                staging = preferredPoint
            }
            guard let destination = staging else { throw EZError(releasePendingMessage) }
            try confirmReleased()
            let environment = driver.directIO ? try directIOEnvironment(for: actual, source: source) : [:]
            let serial = environment["EZ_SERIAL"].flatMap { UInt64($0, radix: 16) }
                ?? (try? NTFSIntegrity.volumeSerial(reader: RawDeviceReader(path: "/dev/r\(partition)").read))
            if let expectedNTFSSerial, serial != expectedNTFSSerial {
                throw EZError(serial == nil ? Disks.recoverySerialUnreadableMessage : Disks.recoveryIdentityMismatchMessage)
            }
            try confirmReleased()
            do {
                try startDriver(driver.path, source: source, destination: destination, label: label,
                                uid: uid, gid: gid, target: actual, transferSize: transferSize,
                                batchAllocation: driver.batchAllocation, environment: environment, ntfsSerial: serial)
            } catch let error as EZError where error.message == confirmationPendingMessage {
                // The foreground driver may still be mounting this directory.
                staging = nil
                throw error
            }
            staging = nil
            guard try Disks.confirm(actual).isWritable else {
                throw EZError(confirmationPendingMessage)
            }
        }
    }

    static func checkDeviceAccessBeforeUnmount(_ source: String, openDevice: (String) -> Int32 = openReadOnly) throws {
        let fd = openDevice(source)
        guard fd >= 0 else {
            // A native read-only mount can still have the device open. This does not establish access.
            if errno == EBUSY || errno == EAGAIN { return }
            throw posixError("卸载前检查 NTFS 设备访问权限")
        }
        _ = close(fd)
    }

    private static func openReadOnly(_ path: String) -> Int32 {
        open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
    }

    private static func directIOEnvironment(for volume: ExternalVolume, source: String) throws -> [String: String] {
        guard volume.testImageOwner == nil,
              let sectorSize = try Disks.directIOSectorSize(for: volume) else { return [:] }
        let bytes = volume.fingerprint.partitionBytes
        guard bytes >= 4096, bytes <= UInt64(Int64.max), bytes % UInt64(sectorSize) == 0 else { return [:] }

        let fd = openReadOnly(source)
        guard fd >= 0 else {
            if errno == EBUSY || errno == EAGAIN { throw EZError(releasePendingMessage) }
            throw posixError("核对 NTFS 卷身份")
        }
        defer { _ = close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw posixError("核对 NTFS 设备") }
        guard info.st_mode & S_IFMT == S_IFBLK else { throw EZError("NTFS 设备节点已变化。") }

        let boot = UnsafeMutableRawPointer.allocate(byteCount: sectorSize, alignment: 16_384)
        defer { boot.deallocate() }
        let readBytes = pread(fd, boot, sectorSize, 0)
        if readBytes < 0 { throw posixError("读取 NTFS 引导扇区") }
        let header = UnsafeRawBufferPointer(start: boot, count: sectorSize)
        guard readBytes == sectorSize, header[3..<11].elementsEqual("NTFS    ".utf8),
              Int(header[11]) | (Int(header[12]) << 8) == sectorSize,
              header[510] == 0x55, header[511] == 0xaa else {
            throw EZError("NTFS 引导扇区与所选设备不匹配。")
        }
        let serial = header[72..<80].reversed().map { String(format: "%02x", $0) }.joined()
        guard serial != "0000000000000000" else { return [:] }
        guard try Disks.confirm(volume).hasReleasedMount else { throw EZError(releasePendingMessage) }
        return ["EZ_MEDIA_ID": String(volume.connection), "EZ_SIZE": String(bytes),
                "EZ_SECTOR": String(sectorSize), "EZ_SERIAL": serial]
    }

    // The mount table, Disk Arbitration and the driver's device lock can clear at
    // different times. Keep the retries in the same identity-checked switch.
    static func mountAfterRelease(partition: String, confirm: () throws -> ExternalVolume,
                                  beforeUnmount: () throws -> Void = {},
                                  unmount: () throws -> Void, restore: () throws -> Void,
                                  wait: (TimeInterval) -> Void = Thread.sleep(forTimeInterval:),
                                  start: () throws -> Void) throws {
        var requestedUnmount = false
        var unmountedHere = false
        var lastBusyDetail: String?
        let driverBusy: Set<Substring> = [
            "Error opening '/dev/\(partition)': Resource busy",
            "Failed to write lock '/dev/\(partition)': Resource temporarily unavailable",
        ]
        do {
            for delay in [0, 0.25, 0.5, 1, 2, 3] {
                if delay > 0 { wait(delay) }
                var current = try confirm()
                if current.isWritable { return }
                try checkMountCandidate(current)
                if !requestedUnmount, current.mount != nil, current.arbitrationMounted == true {
                    try beforeUnmount()
                    requestedUnmount = true
                    do {
                        try unmount()
                        unmountedHere = true
                    } catch let error as EZError where error.message.contains("\(partition) was already unmounted") {
                        // Another actor detached the volume after our snapshot.
                        lastBusyDetail = error.message
                    }
                    current = try confirm()
                    if current.isWritable { return }
                    try checkMountCandidate(current)
                }
                guard current.hasReleasedMount else { continue }
                do {
                    try start()
                    return
                } catch let error as EZError where error.message == releasePendingMessage
                    || error.message.split(separator: "\n", maxSplits: 1).first.map(driverBusy.contains) == true {
                    if error.message != releasePendingMessage { lastBusyDetail = error.message }
                }
            }
            throw EZError([releasePendingMessage, lastBusyDetail].compactMap { $0 }.joined(separator: "\n"))
        } catch let error as EZError where error.message.hasPrefix(Disks.ejectUnconfirmedMessage)
                || error.message.hasPrefix(Disks.ejectWriteFailureMessage)
                || error.message == confirmationPendingMessage {
            // Never adopt or remount an unverified, possibly still running driver.
            throw error
        } catch let readOnly as DriverReadOnlyFallback {
            // The driver already mounted the requested volume safely in read-only mode.
            throw readOnly
        } catch let mountError {
            guard unmountedHere, let current = try? confirm() else { throw mountError }
            if current.isWritable { return }
            do {
                try confirmReadOnlyRecovery(current, confirm: confirm, restore: restore, wait: wait)
            } catch {
                throw EZError("\(mountError.localizedDescription)\n\(RecoveryStatus.unconfirmed.rawValue)\n\(error.localizedDescription)")
            }
            throw EZError("\(mountError.localizedDescription)\n\(RecoveryStatus.readOnly.rawValue)")
        }
    }

    private static func confirmReadOnlyRecovery(_ current: ExternalVolume, confirm: () throws -> ExternalVolume,
                                                restore: () throws -> Void, wait: (TimeInterval) -> Void) throws {
        if current.hasConfirmedNativeReadOnlyMount { return }
        if current.hasReleasedMount {
            do { try restore() }
            catch {
                if (try? confirm().hasConfirmedNativeReadOnlyMount) == true { return }
                throw error
            }
        }
        for delay in [0, 0.25, 0.5, 1] {
            if delay > 0 { wait(delay) }
            let observed = try confirm()
            if observed.hasConfirmedNativeReadOnlyMount { return }
            if !observed.canMountReadWrite { break }
        }
        throw EZError("系统挂载表和 Disk Arbitration 尚未确认只读卷。")
    }

    static func preferredMountPoint(original: String?, volumeName: String) throws -> URL {
        let prefix = "/Volumes/"
        let path = original ?? prefix + volumeName
        let name = path.dropFirst(prefix.count)
        guard path.hasPrefix(prefix), !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\0") else {
            throw mountPointError(path, code: EINVAL)
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func createMountPoint(_ preferred: URL, recheckReleased: (() throws -> Void)? = nil,
                                 wait: (TimeInterval) -> Void = Thread.sleep(forTimeInterval:)) throws {
        let path = preferred.path
        // Disk Arbitration can create the directory before publishing the native mount,
        // or remove it after publishing the unmount.
        var delays = [0.1, 0.2, 0.4, 0.8, 1.0].makeIterator()
        while mkdir(path, 0o755) != 0 {
            let code = errno
            guard code == EEXIST || code == EBUSY else { throw mountPointError(path, code: code) }
            let conflict = try mountPointConflict(at: path)
            // A just-published mount of this volume belongs back in mountAfterRelease.
            if conflict == .mountedVolume { try recheckReleased?() }
            guard let recheckReleased, conflict == nil || conflict == .directory,
                  let delay = delays.next() else {
                throw mountPointError(path, code: code, conflict: conflict)
            }
            wait(delay)
            try recheckReleased()
        }
    }

    static func mountPointConflict(at path: String) throws -> MountPointConflict? {
        if try VolumeMount.containsMountPoint(path) { return .mountedVolume }
        var attributes = stat()
        guard lstat(path, &attributes) == 0 else {
            let code = errno
            if code == ENOENT { return nil }
            throw mountPointError(path, code: code)
        }
        switch attributes.st_mode & S_IFMT {
        case S_IFDIR: return .directory
        case S_IFLNK: return .symbolicLink
        default: return .existingItem
        }
    }

    private static func mountPointError(_ path: String, code: Int32, conflict: MountPointConflict? = nil) -> EZError {
        var detail = "\(mountPointErrorPrefix)\(code) \(String(reflecting: path))\n\(String(cString: strerror(code)))"
        if let conflict { detail += "\n\(mountPointConflictPrefix)\(conflict.rawValue)" }
        return EZError(detail)
    }

    public static func mountImage(source: String, destination: URL, label: String, driver: String? = nil,
                                  transferSize: TransferSize = .large) throws {
        guard geteuid() != 0 else { throw EZError("镜像测试只能由普通用户运行。") }
        if let driver {
            try startDriver(driver, source: source, destination: destination, label: label, uid: getuid(), gid: getgid(),
                            transferSize: transferSize)
        } else {
            try SystemDriver.withMountLock {
                let installed = try SystemDriver.inspectDriver()
                try startDriver(installed.path, source: source, destination: destination, label: label,
                                uid: getuid(), gid: getgid(), transferSize: transferSize,
                                batchAllocation: installed.batchAllocation)
            }
        }
    }

    static func startDriver(_ driver: String, source: String, destination: URL, label: String,
                            uid: UInt32, gid: UInt32, target: ExternalVolume? = nil,
                            transferSize: TransferSize = .large, batchAllocation: Bool = false,
                            environment: [String: String] = [:], ntfsSerial: UInt64? = nil,
                            sessions: DriverSessions = .service) throws {
        guard !label.contains(","), !label.contains("\n") else { throw EZError("卷标包含不可用字符。") }
        let destinationPath = try canonicalPath(destination.path)
        let sourcePath = try canonicalPath(source)
        let options = ["local", "auto_xattr", "norecover", "windows_names", "noatime", "iosize=\(transferSize.rawValue)",
                       "uid=\(uid)", "gid=\(gid)", "volname=\(label)"].joined(separator: ",")
        let partition = sourcePath.hasPrefix("/dev/") ? target?.partition : nil
        var process: DriverSupervisor?
        var diagnostic = ""
        if let target {
            let notifyStatus: @Sendable () -> Void = {
                guard partition != nil else { return }
                // A hint only. The app fetches verified status over authenticated XPC.
                DistributedNotificationCenter.default().postNotificationName(
                    .init("local.ezntfs.driverAttention"), object: nil, userInfo: nil,
                    options: [.deliverImmediately, .postToAllSessions])
            }
            process = try sessions.launch(target, uid: uid, path: destinationPath, ntfsSerial: ntfsSerial) {
                try DriverSupervisor(executable: driver,
                    arguments: ["-o", options + (partition == nil ? ",no_detach,nobrowse" : ",no_detach"),
                                sourcePath, destinationPath],
                    environment: environment, batchAllocation: batchAllocation,
                    onReady: notifyStatus, onFailure: notifyStatus)
            }
        } else {
            let output = try Tool.run(driver, ["-o", options, sourcePath, destinationPath], includeStandardError: true)
            diagnostic = String(decoding: output.prefix(1800), as: UTF8.self)
        }
        let deadline = DispatchTime.now() + .seconds(7)
        while DispatchTime.now() < deadline {
            if let process, let target {
                if process.reportedIOFailure { throw EZError(Disks.ejectWriteFailureMessage) }
                if process.hasExited {
                    if process.confirmedUnopened {
                        try sessions.unopened(target, process: process)
                        throw EZError(process.diagnostic)
                    }
                    throw EZError(Disks.ejectUnconfirmedMessage + "\n" + process.diagnostic)
                }
                guard process.isReady else {
                    Thread.sleep(forTimeInterval: 0.05)
                    continue
                }
            }
            if let observed = try? MountedDisk.at(destinationPath),
               matchesDriverMount(observed, source: sourcePath, path: destinationPath, partition: partition) {
                if let process, let target {
                    let snapshot = try observed.sessionMount()
                    try sessions.bind(target, process: process, mount: snapshot)
                    diagnostic = process.diagnostic
                }
                if observed.readOnly {
                    throw DriverReadOnlyFallback(diagnostic: diagnostic.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                let fixtureBatchBytes = batchAllocation && process == nil ? VerifiedCopy.legacyBatchBytes : 0
                try MountedTransferSize.record(transferSize, batchBytes: fixtureBatchBytes, at: observed, persist: false)
                return
            }
            Thread.sleep(forTimeInterval: 0.12)
        }
        throw EZError(confirmationPendingMessage)
    }

    static func matchesDriverMount(_ observed: MountedDisk, source: String, path: String,
                                   partition: String?) -> Bool {
        guard observed.path == path, observed.kind == "macfuse" else { return false }
        if let partition { return observed.attached(to: partition) }
        return observed.source == source
    }

    private static func checkMountCandidate(_ volume: ExternalVolume) throws {
        guard volume.canMountReadWrite else {
            throw EZError("当前卷正由其他驱动接管，请先正常卸载再切换。")
        }
    }
}

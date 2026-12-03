import Darwin
import Foundation

public enum Mounting {
    public static let releasePendingMessage = "macOS 尚未释放这个 NTFS 分区。"

    public enum RecoveryStatus: String, Sendable {
        case readOnly = "已确认原生只读挂载。"
        case unconfirmed = "未能确认只读挂载已恢复。"
    }

    public static func failureParts(_ message: String) -> (cause: String, recovery: RecoveryStatus?) {
        let lines = message.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { RecoveryStatus(rawValue: $0) != nil }) else {
            return (message, nil)
        }
        return (lines[..<index].joined(separator: "\n"), RecoveryStatus(rawValue: lines[index]))
    }

    public static func privilegedMount(partition: String, connection: UInt64, deviceConnection: UInt64,
                                       fingerprint: DiskFingerprint, uid: UInt32, gid: UInt32,
                                       transferSize: TransferSize = .large) throws {
        guard geteuid() == 0, uid != 0 else { throw EZError("读写挂载需要 ezNTFS 系统服务。") }
        let candidate = try Disks.volume(partition, known: [fingerprint])
        guard candidate.connection == connection, candidate.deviceConnection == deviceConnection,
              candidate.fingerprint == fingerprint,
              candidate.testImageOwner == nil || candidate.testImageOwner == uid else {
            throw EZError("授权期间磁盘已变化，已取消操作。")
        }
        if candidate.isWritable { return }
        try checkMountCandidate(candidate)
        guard candidate.fileSystemConfirmed else { throw EZError("macOS 尚未确认该卷为 NTFS。") }
        let driver = try SystemDriver.requireDriver()

        // Dependency discovery runs an executable. Recheck the original connection before unmounting.
        let actual = try Disks.confirm(candidate)
        if actual.isWritable { return }
        try checkMountCandidate(actual)
        let name = actual.name
        let usableName = name != "." && name != ".." && !name.isEmpty
            && !name.contains("/") && !name.contains(",") && !name.contains("\n")
        let label = usableName ? name : "ezNTFS"
        let source = "/dev/\(partition)"
        var staging: URL?
        defer { if let staging { _ = rmdir(staging.path) } }
        try mountAfterRelease(partition: partition, confirm: { try Disks.confirm(actual) },
                              unmount: { _ = try Tool.run(Disks.diskutil, ["unmount", source]) },
                              restore: {
            if let path = staging?.path, rmdir(path) == 0 { staging = nil }
            guard try Disks.confirm(actual).hasReleasedMount else { throw EZError(releasePendingMessage) }
            _ = try Tool.run(Disks.diskutil, ["mount", "readOnly", source])
        }) {
            if staging == nil { staging = try createMountPoint(label) }
            guard let destination = staging, try Disks.confirm(actual).hasReleasedMount else {
                throw EZError(releasePendingMessage)
            }
            try startDriver(driver, source: source, destination: destination, label: label,
                            uid: uid, gid: gid, partition: partition, transferSize: transferSize)
            staging = nil
            guard try Disks.confirm(actual).isWritable else {
                throw EZError("系统尚未确认目标卷可写。")
            }
        }
    }

    // The mount table, Disk Arbitration and the driver's device lock can clear at
    // different times. Keep the retries in the same identity-checked switch.
    static func mountAfterRelease(partition: String, confirm: () throws -> ExternalVolume,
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

    private static func createMountPoint(_ label: String) throws -> URL {
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        let preferred = volumes.appendingPathComponent(label, isDirectory: true)
        if mkdir(preferred.path, 0o755) == 0 { return preferred }
        let alternate = volumes.appendingPathComponent("ezNTFS-\(UUID().uuidString.prefix(8))", isDirectory: true)
        guard mkdir(alternate.path, 0o755) == 0 else { throw posixError("创建挂载点") }
        return alternate
    }

    public static func mountImage(source: String, destination: URL, label: String, driver: String? = nil,
                                  transferSize: TransferSize = .large) throws {
        guard geteuid() != 0 else { throw EZError("镜像测试只能由普通用户运行。") }
        if let driver {
            try startDriver(driver, source: source, destination: destination, label: label, uid: getuid(), gid: getgid(), transferSize: transferSize)
        } else {
            try SystemDriver.withMountLock {
                try startDriver(SystemDriver.requireDriver(), source: source, destination: destination, label: label,
                                uid: getuid(), gid: getgid(), transferSize: transferSize)
            }
        }
    }

    private static func startDriver(_ driver: String, source: String, destination: URL, label: String,
                                    uid: UInt32, gid: UInt32, partition: String? = nil,
                                    transferSize: TransferSize = .large) throws {
        guard !label.contains(","), !label.contains("\n") else { throw EZError("卷标包含不可用字符。") }
        let destinationPath = try canonicalPath(destination.path)
        let sourcePath = try canonicalPath(source)
        let options = ["local", "auto_xattr", "norecover", "windows_names", "noatime", "iosize=\(transferSize.rawValue)",
                       "uid=\(uid)", "gid=\(gid)", "volname=\(label)"].joined(separator: ",")
        _ = try Tool.run(driver, ["-o", options, sourcePath, destinationPath])
        let deadline = DispatchTime.now() + .seconds(7)
        while DispatchTime.now() < deadline {
            if let observed = try? MountedDisk.at(destinationPath),
               matchesWritableMount(observed, source: sourcePath, path: destinationPath, partition: partition) {
                try MountedTransferSize.record(transferSize, at: observed, persist: false)
                return
            }
            Thread.sleep(forTimeInterval: 0.12)
        }
        throw EZError("系统没有确认 NTFS 读写挂载。")
    }

    static func matchesWritableMount(_ observed: MountedDisk, source: String, path: String,
                                     partition: String?) -> Bool {
        guard observed.path == path, observed.kind == "macfuse", !observed.readOnly else { return false }
        if let partition { return observed.attached(to: partition) }
        return observed.source == source
    }

    private static func checkMountCandidate(_ volume: ExternalVolume) throws {
        guard volume.canMountReadWrite else {
            throw EZError("当前卷正由其他驱动接管，请先正常卸载再切换。")
        }
    }
}

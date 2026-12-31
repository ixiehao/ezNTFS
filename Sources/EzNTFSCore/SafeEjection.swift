import CoreFoundation
import Darwin
import Foundation

/// The privileged service publishes confirmed ejections for every client in the
/// current boot. The mount lock serializes this record with all new mounts.
public enum SafeEjection {
    public static let notification = "local.ezntfs.safeEjectionChanged"
    public static let alreadyEjectedMessage = "磁盘已安全弹出，请断开连接后重新插入。"
    public static let bootSession = MountedTransferSize.boot.flatMap { UUID(uuidString: $0)?.uuidString }

    private static let store = EjectionStore(directory: SystemDriver.support, protected: true)

    public static func connectedDevices() throws -> Set<UInt64> {
        guard let bootSession else { throw EZError("无法确认系统启动会话。") }
        return try store.connections(boot: bootSession).filter(Disks.isDeviceConnected)
    }

    public static func contains(_ volume: ExternalVolume, in connections: Set<UInt64>) -> Bool {
        connections.contains(volume.deviceConnection) || connections.contains(volume.storageConnection)
    }

    static func requireMountAllowed(_ volume: ExternalVolume) throws {
        guard let bootSession else { throw EZError("无法确认系统启动会话。") }
        try store.requireMountAllowed(volume, boot: bootSession)
    }

    static func eject(_ volume: ExternalVolume, perform: () throws -> Void) throws {
        guard geteuid() == 0, let bootSession else { throw EZError(Disks.ejectUnconfirmedMessage) }
        try store.eject(volume, boot: bootSession, connected: Disks.isDeviceConnected, perform: perform)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(notification as CFString), nil, nil, true)
    }
}

struct EjectionStore {
    private struct Snapshot: Codable {
        let boot: String
        let connections: Set<UInt64>
    }

    let directory: URL
    let protected: Bool
    private var path: URL { directory.appendingPathComponent("ejected-devices-v1.json") }

    func connections(boot: String) throws -> Set<UInt64> {
        var info = stat()
        if lstat(path.path, &info) != 0, errno == ENOENT { return [] }
        if protected { try SystemDriver.protectedPath(path) }
        let fd = open(path.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw EZError(Disks.ejectUnconfirmedMessage) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & 0o022 == 0, !protected || info.st_uid == 0,
              (1...65_536).contains(info.st_size), let data = try file.read(upToCount: 65_537),
              data.count == info.st_size else { throw EZError(Disks.ejectUnconfirmedMessage) }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        return snapshot.boot == boot ? snapshot.connections : []
    }

    func requireMountAllowed(_ volume: ExternalVolume, boot: String) throws {
        guard try !SafeEjection.contains(volume, in: connections(boot: boot)) else {
            throw EZError(SafeEjection.alreadyEjectedMessage)
        }
    }

    func eject(_ volume: ExternalVolume, boot: String, connected: (UInt64) -> Bool,
               perform: () throws -> Void) throws {
        // Fail before accessing the device if the shared state cannot be read.
        _ = try connections(boot: boot)
        try perform()
        try record(volume, boot: boot, connected: connected)
    }

    /// Only called after driver exit, disk eject and recovery-record retirement all succeed.
    private func record(_ volume: ExternalVolume, boot: String, connected: (UInt64) -> Bool) throws {
        if protected { try SystemDriver.protectedPath(directory) }
        var current = try connections(boot: boot).filter(connected)
        current.formUnion([volume.deviceConnection, volume.storageConnection])
        let data = try JSONEncoder().encode(Snapshot(boot: boot, connections: current))
        guard data.count <= 65_536 else { throw EZError(Disks.ejectUnconfirmedMessage) }
        let staged = directory.appendingPathComponent(".ejected-stage-\(UUID().uuidString)")
        let fd = open(staged.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw EZError(Disks.ejectUnconfirmedMessage) }
        defer { _ = unlink(staged.path) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard fchmod(fd, 0o644) == 0 else { throw EZError(Disks.ejectUnconfirmedMessage) }
        try file.write(contentsOf: data)
        try file.synchronize()
        try file.close()
        guard rename(staged.path, path.path) == 0 else { throw EZError(Disks.ejectUnconfirmedMessage) }
    }
}

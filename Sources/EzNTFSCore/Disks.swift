import Darwin
import DiskArbitration
import Foundation
import IOKit

public struct DiskFingerprint: Codable, Sendable, Hashable {
    public let serial: String
    public let vendor: UInt16
    public let product: UInt16
    public let partitionOffset: UInt64
    public let partitionBytes: UInt64

    public var canRemember: Bool { !serial.hasPrefix("connection:") }

    public init(serial: String, vendor: UInt16, product: UInt16, partitionOffset: UInt64, partitionBytes: UInt64) {
        self.serial = serial
        self.vendor = vendor
        self.product = product
        self.partitionOffset = partitionOffset
        self.partitionBytes = partitionBytes
    }
}

public struct ExternalVolume: Identifiable, Sendable, Equatable {
    public var id: UInt64 { connection }
    public let connection: UInt64
    public let deviceConnection: UInt64
    let storageConnection: UInt64
    public let fingerprint: DiskFingerprint
    public let partition: String
    public let wholeDisk: String
    public let name: String
    public let mount: VolumeMount?
    public let fileSystemConfirmed: Bool
    public let transport: String
    public let volumeUUID: UUID?
    let testImageOwner: uid_t?
    let arbitrationMounted: Bool?

    var hasReleasedMount: Bool { mount == nil && arbitrationMounted == false }
    var hasConfirmedNativeReadOnlyMount: Bool {
        arbitrationMounted == true && mount?.kind == "ntfs" && mount?.readOnly == true
    }

    public var isWritable: Bool { mount?.kind == "macfuse" && mount?.readOnly == false }

    public var canMountReadWrite: Bool {
        guard let mount else { return true }
        return mount.kind == "ntfs" && mount.readOnly
    }

    public init(connection: UInt64, deviceConnection: UInt64, fingerprint: DiskFingerprint,
                partition: String, wholeDisk: String, name: String, mount: VolumeMount?,
                fileSystemConfirmed: Bool, transport: String = "USB", testImageOwner: uid_t? = nil,
                arbitrationMounted: Bool? = nil, volumeUUID: UUID? = nil, storageConnection: UInt64? = nil) {
        self.connection = connection
        self.deviceConnection = deviceConnection
        self.storageConnection = storageConnection ?? deviceConnection
        self.fingerprint = fingerprint
        self.partition = partition
        self.wholeDisk = wholeDisk
        self.name = name
        self.mount = mount
        self.fileSystemConfirmed = fileSystemConfirmed
        self.transport = transport
        self.volumeUUID = volumeUUID
        self.testImageOwner = testImageOwner
        self.arbitrationMounted = arbitrationMounted
    }
}

public enum AutomaticMountPolicy: Sendable {
    case remembered(Set<DiskFingerprint>)
    case connectedExcept(Set<DiskFingerprint>)

    public func includes(_ fingerprint: DiskFingerprint) -> Bool {
        switch self {
        case .remembered(let disks): fingerprint.canRemember && disks.contains(fingerprint)
        case .connectedExcept(let excluded): !excluded.contains(fingerprint)
        }
    }
}

public enum Disks {
    public static let ejectPendingMessage = "这个设备仍连接，macOS 未能完成弹出。"
    public static let ejectBusyMessage = "卷仍在正常挂载，macOS 因占用无法卸载。"
    public static let ejectWriteFailureMessage = "写入或同步失败，无法确认数据已保存。"
    public static let ejectUnconfirmedMessage = "无法确认驱动正常结束或数据已保存。"
    public static let disconnectPendingMessage = "设备已断开，尚未收到驱动的最终退出状态。"
    public static let pendingRecoveryMessage = "上次写入结果未确认，需先进行只读核验。"
    public static let recoveryWriterBusyMessage = "仍有写入驱动占用该卷，请停止操作后重试核验。"
    public static let recoveryVerifyFailedMessage = "只读核验未通过，保护记录与只读访问已保留。"
    public static let recoveryHardwareUnknownMessage = "无法取得稳定的硬件身份。"
    public static let recoveryIdentityMismatchMessage = "磁盘、分区或 NTFS 卷身份与保护记录不一致。"
    public static let recoverySerialUnreadableMessage = "无法读取当前 NTFS 卷序列号。"
    public static let recoveryIdentityHistoryMissingMessage = "旧保护记录缺少可比较的卷 UUID 和 NTFS 卷序列号。"
    public static let mountIdentityMissingMessage = "无法取得卷 UUID 或 NTFS 卷序列号，已停止读写挂载。"
    public static let recoveryRemountFailedMessage = "核验通过，但按原路径恢复读写失败，可安全重试。"
    public static let recoveryConfirmFailedMessage = "系统挂载表与驱动会话尚未同时确认读写，请稍后刷新。"
    public static let recoveryCancelledMessage = "已取消核验，保护记录与只读访问已保留。"
    static let diskutil = "/usr/sbin/diskutil"
    private static let partitionPattern = #"\Adisk[0-9]+(?:s[0-9]+)?\z"#
    private static let wholeDiskPattern = #"\Adisk[0-9]+\z"#

    static func isPartitionName(_ name: String) -> Bool {
        name.range(of: partitionPattern, options: .regularExpression) != nil
    }

    public static func scan(known: Set<DiskFingerprint> = [], excluding: Set<UInt64> = []) throws -> [ExternalVolume] {
        let mounts = try VolumeMount.snapshot()
        let session = DASessionCreate(nil)
        var media: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMedia"), &media) == KERN_SUCCESS else {
            throw EZError("无法读取系统磁盘列表。")
        }
        defer { IOObjectRelease(media) }
        var volumes: [ExternalVolume] = []
        while case let entry = IOIteratorNext(media), entry != IO_OBJECT_NULL {
            defer { IOObjectRelease(entry) }
            if let volume = describe(entry, session: session, mounts: mounts, known: known, excluding: excluding) {
                volumes.append(volume)
            }
        }
        return volumes.sorted { $0.partition < $1.partition }
    }

    public static func volume(_ partition: String, known: Set<DiskFingerprint> = []) throws -> ExternalVolume {
        guard isPartitionName(partition) else {
            throw EZError("分区标识无效。")
        }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, partition))
        guard media != IO_OBJECT_NULL else { throw EZError("分区已离线。") }
        defer { IOObjectRelease(media) }
        guard let volume = describe(media, session: DASessionCreate(nil), mounts: try VolumeMount.snapshot(),
                                    known: known), volume.partition == partition else {
            throw EZError("系统未确认这是外置 NTFS 卷。请检查硬盘连接和格式。")
        }
        return volume
    }

    public static func confirm(_ volume: ExternalVolume) throws -> ExternalVolume {
        let actual = try self.volume(volume.partition, known: [volume.fingerprint])
        guard actual.fingerprint == volume.fingerprint, actual.connection == volume.connection,
              actual.storageConnection == volume.storageConnection, actual.wholeDisk == volume.wholeDisk,
              actual.testImageOwner == volume.testImageOwner,
              actual.volumeUUID == nil || volume.volumeUUID == nil || actual.volumeUUID == volume.volumeUUID else {
            throw EZError("设备连接已变化。请重新确认目标盘。")
        }
        return actual
    }

    static func directIOSectorSize(for volume: ExternalVolume) throws -> Int? {
        let media = IOServiceGetMatchingService(kIOMainPortDefault,
            IOBSDNameMatching(kIOMainPortDefault, 0, volume.partition))
        guard media != IO_OBJECT_NULL else { throw EZError("分区已离线。") }
        defer { IOObjectRelease(media) }
        guard registryID(media) == volume.connection,
              (property(media, "Size") as? NSNumber)?.uint64Value == volume.fingerprint.partitionBytes else {
            throw EZError("设备连接已变化。请重新确认目标盘。")
        }
        guard let size = (property(media, "Preferred Block Size") as? NSNumber)?.intValue,
              size == 512 || size == 4096 else { return nil }
        return size
    }

    public static func copyMount(for volume: ExternalVolume) throws -> MountedDisk {
        let actual = try confirm(volume)
        let batchBytes = try MountServiceClient.batchBytes(for: actual)
        guard actual.isWritable, let volumeMount = actual.mount, let id = volumeMount.fileSystemID else {
            throw EZError("目标卷未以 macFUSE 读写挂载。")
        }
        let path = volumeMount.path
        let mount = try MountedDisk.at(path, batchBytes: batchBytes, matchingFileSystemID: id)
        guard mount.kind == "macfuse", !mount.readOnly, mount.path == path, mount.attached(to: actual.partition) else {
            throw EZError("目标 NTFS 卷已离线或不可写。")
        }
        return mount
    }

    public static func automaticCandidates(_ volumes: [ExternalVolume], remembered: Set<DiskFingerprint>,
                                           attempted: Set<UInt64>) -> [ExternalVolume] {
        automaticCandidates(volumes, policy: .remembered(remembered), attempted: attempted)
    }

    public static func automaticCandidates(_ volumes: [ExternalVolume], policy: AutomaticMountPolicy,
                                           attempted: Set<UInt64>) -> [ExternalVolume] {
        let counts = Dictionary(grouping: volumes, by: \.fingerprint).mapValues(\.count)
        return volumes.filter {
            policy.includes($0.fingerprint) && counts[$0.fingerprint] == 1
                && $0.fileSystemConfirmed && $0.canMountReadWrite && !attempted.contains($0.connection)
        }
    }

    /// Resume only the same attached volume. A previously automatic request
    /// must still satisfy the current automatic-mount policy after authorization.
    public static func permissionRetryTarget(_ requested: ExternalVolume, in inventory: [ExternalVolume],
                                             automaticPolicy: AutomaticMountPolicy? = nil) -> ExternalVolume? {
        let candidates = automaticPolicy.map { automaticCandidates(inventory, policy: $0, attempted: []) } ?? inventory
        let request = MountRequest(requested)
        return candidates.first {
            request.matches($0) && $0.deviceConnection == requested.deviceConnection && $0.canMountReadWrite
                && (requested.volumeUUID == nil || requested.volumeUUID == $0.volumeUUID)
        }
    }

    public static func mountAttemptsAfterWake(_ attempted: Set<UInt64>,
                                             disksBeforeSleep: [ExternalVolume]) -> Set<UInt64> {
        attempted.subtracting(disksBeforeSleep.lazy.filter(\.isWritable).map(\.connection))
    }

    public static func eject(_ volume: ExternalVolume) throws {
        // Only the native, user-owned preview fixture can bypass the service.
        guard volume.testImageOwner == getuid(), try confirm(volume).hasConfirmedNativeReadOnlyMount else {
            throw EZError(ejectUnconfirmedMessage)
        }
        try systemEject(volume)
    }

    public static func privilegedStatus(_ target: MountRequest, uid: uid_t) throws -> Int64 {
        guard geteuid() == 0, uid != 0 else { throw EZError(ejectUnconfirmedMessage) }
        // A disappeared disk can still have a failed in-memory session. There
        // is no live disk whose identity can be checked in that case.
        let sessionConnection = target.storageConnection ?? target.deviceConnection
        let storageGone = !isDeviceConnected(sessionConnection)
        if storageGone || !isMediaConnected(target.connection) {
            try DriverSessions.service.statusAfterDisconnect(sessionConnection,
                partitionConnection: storageGone ? nil : target.connection, uid: uid)
            guard target.confirmingMount != true, target.fileSystemID == nil else { throw EZError("分区已离线。") }
            return 0
        }
        let actual = try verifiedTarget(target, uid: uid)
        if target.confirmingMount == true {
            let bytes = try DriverSessions.service.status(actual, uid: uid, confirmingMount: true)
            guard let expected = target.fileSystemID, actual.mount?.fileSystemID == expected else {
                throw EZError(Mounting.confirmationPendingMessage)
            }
            if actual.isWritable { RecoveryCoordinator.clearConfirmedRemount(target) }
            return bytes
        }
        if let expected = target.fileSystemID, actual.mount?.fileSystemID != expected {
            throw EZError(ejectUnconfirmedMessage)
        }
        let bytes = try DriverSessions.service.status(actual, uid: uid)
        if actual.isWritable { RecoveryCoordinator.clearConfirmedRemount(target) }
        return bytes
    }

    public static func privilegedEject(_ target: MountRequest, uid: uid_t) throws {
        guard geteuid() == 0, uid != 0 else { throw EZError(ejectUnconfirmedMessage) }
        let actual = try verifiedTarget(target, uid: uid)
        try SafeEjection.eject(actual) {
            try DriverSessions.service.eject(actual, uid: uid, mounts: {
                try VolumeMount.snapshot(checking: actual.wholeDisk)
            }, unmount: {
                _ = try confirm(actual)
                _ = try Tool.run(diskutil, ["unmountDisk", "/dev/\(actual.wholeDisk)"])
            }, ejectDisk: {
                try systemEject(actual)
            })
        }
    }

    private static func verifiedTarget(_ target: MountRequest, uid: uid_t) throws -> ExternalVolume {
        let actual = try volume(target.partition, known: [target.fingerprint])
        guard target.matches(actual),
              actual.testImageOwner == nil || actual.testImageOwner == uid else {
            throw EZError(ejectUnconfirmedMessage)
        }
        return actual
    }

    private static func systemEject(_ volume: ExternalVolume) throws {
        try eject(volume, confirm: confirm, run: { arguments in _ = try Tool.run(diskutil, arguments) },
                  mountedDevices: { Set(try VolumeMount.snapshot().keys) })
    }

    static func eject(_ volume: ExternalVolume, confirm: (ExternalVolume) throws -> ExternalVolume,
                      run: ([String]) throws -> Void, mountedDevices: () throws -> Set<String>) throws {
        let actual = try confirm(volume)
        let onThisDisk: (String) -> Bool = {
            $0 == actual.wholeDisk || $0.hasPrefix(actual.wholeDisk + "s")
        }
        do {
            try run(["eject", "/dev/\(actual.wholeDisk)"])
        } catch {
            if let devices = try? mountedDevices(), !devices.contains(where: onThisDisk),
               (try? confirm(actual)) != nil {
                throw EZError("\(ejectPendingMessage)\n\(error.localizedDescription)")
            }
            throw error
        }
        guard !(try mountedDevices()).contains(where: onThisDisk) else {
            throw EZError("硬盘上仍有卷处于挂载状态。请关闭正在使用它的文件后再试。")
        }
    }

    public static func isDeviceConnected(_ connection: UInt64) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(connection))
        guard service != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(service) }
        return IOObjectConformsTo(service, "IOUSBHostDevice") != 0
            || IOObjectConformsTo(service, "IOBlockStorageDevice") != 0
    }

    public static func isMediaConnected(_ connection: UInt64) -> Bool {
        let media = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(connection))
        guard media != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(media) }
        return IOObjectConformsTo(media, "IOMedia") != 0
    }

    private static func describe(_ media: io_service_t, session: DASession?, mounts: [String: VolumeMount],
                                 known: Set<DiskFingerprint>, excluding: Set<UInt64> = []) -> ExternalVolume? {
        guard let partition = property(media, "BSD Name") as? String,
              isPartitionName(partition),
              let size = property(media, "Size") as? NSNumber,
              let connection = registryID(media) else { return nil }
        let whole = property(media, "Whole") as? Bool == true
        guard let storage = storageIdentity(of: media),
              !excluding.contains(storage.connection), !excluding.contains(storage.storageConnection) else { return nil }
        let mount = mounts[partition]

        var offset: UInt64 = 0
        if !whole {
            guard let base = property(media, "Base") as? NSNumber else { return nil }
            offset = base.uint64Value
        }
        let fingerprint = DiskFingerprint(serial: storage.serial, vendor: storage.vendor, product: storage.product,
                                          partitionOffset: offset, partitionBytes: size.uint64Value)
        let description = session.flatMap { DADiskCreateFromIOMedia(nil, $0, media) }
            .flatMap { DADiskCopyDescription($0) as? [String: Any] }
        if storage.testImageOwner == nil, description?[kDADiskDescriptionDeviceInternalKey as String] as? Bool == true { return nil }
        let kind = description?[kDADiskDescriptionVolumeKindKey as String] as? String
        if let kind, kind != "ntfs", kind != "macfuse",
           !(kind == "lifs" && mount?.kind == "ntfs") { return nil }
        let confirmed = kind == "ntfs" || mount?.kind == "ntfs"
        // GPT Basic Data may also contain exFAT or FAT. A type ID alone cannot authorize a mount.
        guard confirmed || known.contains(fingerprint) else { return nil }
        let name = description?[kDADiskDescriptionVolumeNameKey as String] as? String
            ?? mount.map { URL(fileURLWithPath: $0.path).lastPathComponent }
            ?? partition
        if storage.testImageOwner != nil && !known.contains(fingerprint) && (!confirmed || name != "EZNTFS-QA") {
            return nil
        }
        return ExternalVolume(connection: connection, deviceConnection: storage.connection, fingerprint: fingerprint,
                              partition: partition, wholeDisk: storage.wholeDisk, name: name,
                              mount: mount, fileSystemConfirmed: confirmed, transport: storage.transport,
                              testImageOwner: storage.testImageOwner,
                              arbitrationMounted: description.map { $0[kDADiskDescriptionVolumePathKey as String] != nil },
                              volumeUUID: observedUUID(description?[kDADiskDescriptionVolumeUUIDKey as String]),
                              storageConnection: storage.storageConnection)
    }

    private static func observedUUID(_ value: Any?) -> UUID? {
        guard let value else { return nil }
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == CFUUIDGetTypeID() else { return nil }
        let uuid = object as! CFUUID
        return (CFUUIDCreateString(nil, uuid) as String?).flatMap(UUID.init(uuidString:))
    }

    private struct StorageIdentity {
        let connection: UInt64
        let storageConnection: UInt64
        let serial: String
        let vendor: UInt16
        let product: UInt16
        let wholeDisk: String
        let transport: String
        var testImageOwner: uid_t? = nil
    }

    private static func storageIdentity(of media: io_service_t) -> StorageIdentity? {
        var current = media
        defer { if current != media { IOObjectRelease(current) } }
        var wholeDisk: String?
        var deviceID: UInt64?
        var deviceSerial: String?
        var transport: String?
        while true {
            if wholeDisk == nil, IOObjectConformsTo(current, "IOMedia") != 0,
               property(current, "Whole") as? Bool == true,
               let name = property(current, "BSD Name") as? String,
               name.range(of: wholeDiskPattern, options: .regularExpression) != nil {
                wholeDisk = name
            }
            if let attributes = property(current, "Protocol Characteristics") as? [String: Any],
               attributes["Physical Interconnect Location"] as? String == "External",
               let bus = attributes["Physical Interconnect"] as? String, !bus.isEmpty {
                transport = bus
            }
            #if EZNTFS_MONTEREY_PREVIEW
            if let wholeDisk, let image = testImage(in: current, wholeDisk: wholeDisk) { return image }
            #endif
            if deviceID == nil, IOObjectConformsTo(current, "IOBlockStorageDevice") != 0 {
                deviceID = registryID(current)
                let characteristics = property(current, "Device Characteristics") as? [String: Any]
                deviceSerial = characteristics?["Serial Number"] as? String
            }
            if IOObjectConformsTo(current, "IOUSBHostDevice") != 0 {
                guard transport == "USB", let wholeDisk, let connection = registryID(current) else { return nil }
                // A transport reset can replace the USB node while the block device and its media stay live.
                let storageConnection = deviceID ?? connection
                let serial = usableSerial(property(current, "USB Serial Number") as? String)
                    ?? "connection:\(storageConnection)"
                let vendor = (property(current, "idVendor") as? NSNumber)?.uint16Value ?? 0
                let product = (property(current, "idProduct") as? NSNumber)?.uint16Value ?? 0
                return StorageIdentity(connection: connection, storageConnection: storageConnection, serial: serial, vendor: vendor,
                                       product: product, wholeDisk: wholeDisk, transport: "USB")
            }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            if current != media { IOObjectRelease(current) }
            current = parent
        }
        guard let wholeDisk, let deviceID, let transport, transport != "USB",
              transport != "Virtual Interface" else { return nil }
        let serial = usableSerial(deviceSerial).map { "\(transport):" + $0 } ?? "connection:\(deviceID)"
        return StorageIdentity(connection: deviceID, storageConnection: deviceID, serial: serial, vendor: 0, product: 0,
                               wholeDisk: wholeDisk, transport: transport)
    }

    #if EZNTFS_MONTEREY_PREVIEW
    // Preview QA recognizes only an Apple file-backed device and the private, deliberately named fixture.
    private static func testImage(in entry: io_service_t, wholeDisk: String) -> StorageIdentity? {
        guard IOObjectConformsTo(entry, "IOBlockStorageDevice") != 0,
              let attributes = property(entry, "Protocol Characteristics") as? [String: Any],
              attributes["Physical Interconnect"] as? String == "Virtual Interface",
              attributes["Physical Interconnect Location"] as? String == "File",
              let path = imagePath(attributes["Virtual Interface Location Path"]),
              path.hasPrefix("/"), let connection = registryID(entry),
              let image = PreviewTestImage.identity(of: URL(fileURLWithPath: path)) else { return nil }
        return StorageIdentity(connection: connection, storageConnection: connection, serial: image.fingerprint.serial,
                               vendor: 0, product: 0, wholeDisk: wholeDisk, transport: "Test Image",
                               testImageOwner: image.owner)
    }

    private static func imagePath(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        guard let data = value as? Data else { return nil }
        return String(data: Data(data.prefix(while: { $0 != 0 })), encoding: .utf8)
    }
    #endif

    private static func usableSerial(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.allSatisfy({ $0 == "0" }) ? nil : value
    }

    private static func registryID(_ entry: io_registry_entry_t) -> UInt64? {
        var value: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(entry, &value) == KERN_SUCCESS ? value : nil
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

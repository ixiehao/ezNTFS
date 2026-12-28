import Darwin
import Foundation
@preconcurrency import XPC

public enum MountServiceConfiguration {
    public static let name = "local.ezntfs.mount"
    public static let path = SystemDriver.support.appendingPathComponent("service.plist")

    public static var usesFoundationTransport: Bool {
        #if EZNTFS_MONTEREY || EZNTFS_MONTEREY_PREVIEW
        return false
        #else
        if #available(macOS 13.0, *) { return true }
        return false
        #endif
    }

    public struct Identity: Decodable {
        public let clientRequirement: String
        public let serviceRequirement: String
        public let appBuild: String?

        public static func load() throws -> Self {
            try SystemDriver.protectedPath(MountServiceConfiguration.path)
            return try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: MountServiceConfiguration.path))
        }
    }
}

public struct MountRequest: Codable, Sendable {
    public let partition: String
    public let connection: UInt64
    public let deviceConnection: UInt64
    let storageConnection: UInt64?
    public let fingerprint: DiskFingerprint
    public let transferSize: TransferSize?
    let fileSystemID: Data?
    let confirmingMount: Bool?

    init(_ volume: ExternalVolume, transferSize: TransferSize = .large, matchingMount: Bool = false,
         confirmingMount: Bool = false) {
        self.transferSize = transferSize
        partition = volume.partition
        connection = volume.connection
        deviceConnection = volume.deviceConnection
        storageConnection = volume.storageConnection
        fingerprint = volume.fingerprint
        fileSystemID = matchingMount ? volume.mount?.fileSystemID : nil
        self.confirmingMount = confirmingMount ? true : nil
    }

    func matches(_ volume: ExternalVolume) -> Bool {
        let sameDevice = storageConnection.map { $0 == volume.storageConnection }
            ?? (deviceConnection == volume.deviceConnection)
        return partition == volume.partition && connection == volume.connection
            && sameDevice && fingerprint == volume.fingerprint
    }
}

@objc public protocol EzNTFSMountService {
    func check(reply: @escaping @Sendable (String?) -> Void)
    /// Optional so an app update can still query an older installed service.
    @objc optional func access(reply: @escaping @Sendable (String?) -> Void)
    @objc optional func refreshAccess(reply: @escaping @Sendable (String?) -> Void)
    func status(request: Data, reply: @escaping @Sendable (String?, Int64) -> Void)
    func eject(request: Data, reply: @escaping @Sendable (String?) -> Void)
    func mount(request: Data, reply: @escaping @Sendable (String?) -> Void)
    /// Optional so an updated app can still talk to an older installed service.
    @objc optional func verifyAndRecover(request: Data, reply: @escaping @Sendable (String?) -> Void)
    /// Optional; stops an in-flight verification before it archives or remounts.
    @objc optional func cancelRecovery(reply: @escaping @Sendable (String?) -> Void)
}

public enum MountServiceClient {
    public static func check() throws {
        if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
            try call(timeout: 4) { proxy, reply in proxy.check(reply: reply) }
        } else {
            try callLegacy()
        }
    }

    /// Asks the mount service whether it can open a TCC-protected path. Only the service's own grant counts.
    public static func fullDiskAccess(refreshServiceIfDenied: Bool = false) -> FullDiskAccessStatus {
        do {
            let reply: String?
            if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
                reply = try callAccess(timeout: 2, refreshServiceIfDenied: refreshServiceIfDenied)
            } else {
                reply = try legacyAccessReply(timeout: 2, refreshServiceIfDenied: refreshServiceIfDenied)
            }
            return FullDiskAccessProbe.classify(reply)
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }

    public static func mount(_ volume: ExternalVolume, transferSize: TransferSize = .large) throws {
        let actual = try Disks.confirm(volume)
        if actual.isWritable { return try status(actual) }
        let request = try JSONEncoder().encode(MountRequest(actual, transferSize: transferSize))
        if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
            try call(timeout: 60) { proxy, reply in proxy.mount(request: request, reply: reply) }
        } else {
            try callLegacy(request: request)
        }
        try confirmReadWrite(actual, transferSize: transferSize)
    }

    @discardableResult
    public static func confirmReadWrite(_ volume: ExternalVolume, transferSize: TransferSize) throws -> ExternalVolume {
        let confirmed: ExternalVolume
        do {
            confirmed = try Disks.confirm(volume)
        } catch {
            // A vanished volume may still have an in-memory write fault at the service.
            try status(volume)
            throw error
        }
        _ = try batchBytes(for: confirmed, confirmingMount: true)
        guard let mount = confirmed.mount, let fsid = mount.fileSystemID,
              let observed = try? MountedDisk.at(mount.path, matchingFileSystemID: fsid),
              observed.path == mount.path, observed.kind == "macfuse", observed.attached(to: confirmed.partition),
              observed.readOnly == mount.readOnly else {
            throw EZError(Mounting.confirmationPendingMessage)
        }
        if observed.readOnly { throw Mounting.DriverReadOnlyFallback(diagnostic: "") }
        do { try MountedTransferSize.record(transferSize, at: observed, persist: true) }
        catch { throw EZError(Mounting.confirmationPendingMessage) }
        return confirmed
    }

    // No local fallback: a timeout or a lost XPC reply cannot establish that
    // this device was cleanly released. The service revalidates the identity.
    public static func eject(_ volume: ExternalVolume) throws {
        let request = try JSONEncoder().encode(MountRequest(volume))
        if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
            try call(timeout: 120) { proxy, reply in proxy.eject(request: request, reply: reply) }
        } else {
            try callLegacy(request: request, operation: "eject", timeout: 120)
        }
    }

    /// Runs the service-side read-only verification and read-write restoration
    /// for a volume with an armed recovery record. No terminal or technician
    /// action is required; on any failure the record and read-only mount stay.
    public static func verifyAndRecover(_ volume: ExternalVolume, transferSize: TransferSize = .large) throws {
        let request = try JSONEncoder().encode(MountRequest(volume, transferSize: transferSize))
        if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
            try call(timeout: 180) { proxy, reply in
                guard let verify = proxy.verifyAndRecover else {
                    reply("挂载服务版本过旧，请重新安装本版本后再核验。")
                    return
                }
                verify(request, reply)
            }
        } else {
            try callLegacy(request: request, operation: "verifyAndRecover", timeout: 180)
        }
    }

    /// Asks the service to stop an in-flight verification. The caller still
    /// waits for the original request's reply; the service keeps the protection
    /// record and read-only mount if it had not archived them yet.
    public static func cancelVerifyAndRecover() throws {
        if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
            try call(timeout: 4) { proxy, reply in
                guard let cancel = proxy.cancelRecovery else { reply(nil); return }
                cancel(reply)
            }
        } else {
            try callLegacy(request: Data([0]), operation: "cancelRecovery", timeout: 4)
        }
    }

    // The service uses its records and the targeted IOKit and Disk Arbitration description.
    public static func status(_ volume: ExternalVolume) throws {
        _ = try batchBytes(for: volume, matchingMount: false)
    }

    static func batchBytes(for volume: ExternalVolume, matchingMount: Bool = true,
                           confirmingMount: Bool = false) throws -> Int64 {
        let request = try JSONEncoder().encode(MountRequest(volume, matchingMount: matchingMount,
                                                          confirmingMount: confirmingMount))
        if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
            return try callForStatus(timeout: 8) { proxy, reply in proxy.status(request: request, reply: reply) }
        } else {
            return try callLegacy(request: request, operation: "status", timeout: 8)
        }
    }

    private static func openLegacyConnection() throws -> xpc_connection_t {
        let identity = try MountServiceConfiguration.Identity.load()
        try SystemDriver.verifyCode(at: SystemDriver.serviceExecutable, requirement: identity.serviceRequirement)
        let connection = xpc_connection_create_mach_service(MountServiceConfiguration.name, nil,
                                                            UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED))
        try LegacyMountIPC.requirePeer(connection, identity.serviceRequirement)
        xpc_connection_set_event_handler(connection) { _ in }
        xpc_connection_resume(connection)
        return connection
    }

    @discardableResult
    private static func callLegacy(request: Data? = nil, operation: String = "mount",
                                   timeout: TimeInterval = 60) throws -> Int64 {
        let connection = try openLegacyConnection()
        defer { xpc_connection_cancel(connection) }

        // The first round trip verifies the daemon before sending disk identifiers.
        _ = try sendLegacy(on: connection, operation: "check", request: nil, timeout: 4)
        guard let request else { return 0 }
        return try sendLegacy(on: connection, operation: operation, request: request, timeout: timeout)
    }

    private static func legacyAccessReply(timeout: TimeInterval, refreshServiceIfDenied: Bool) throws -> String? {
        let connection = try openLegacyConnection()
        defer { xpc_connection_cancel(connection) }
        _ = try sendLegacy(on: connection, operation: "check", request: nil, timeout: 4)
        do {
            _ = try sendLegacy(on: connection, operation: refreshServiceIfDenied ? "refreshAccess" : "access",
                               request: nil, timeout: timeout)
            return nil
        } catch let error as EZError {
            return error.message
        }
    }

    private static func sendLegacy(on connection: xpc_connection_t, operation: String, request: Data?,
                                   timeout: TimeInterval) throws -> Int64 {
        let message = xpc_dictionary_create(nil, nil, 0)
        xpc_dictionary_set_string(message, "operation", operation)
        if let request {
            request.withUnsafeBytes { bytes in
                if let base = bytes.baseAddress { xpc_dictionary_set_data(message, "request", base, bytes.count) }
            }
        }
        let state = Reply()
        xpc_connection_send_message_with_reply(connection, message, .global(qos: .utility)) { reply in
            guard xpc_get_type(reply) == XPC_TYPE_DICTIONARY else {
                state.finish("挂载服务拒绝连接或未启用。请检查后台服务，或重新安装本版本。")
                return
            }
            if xpc_dictionary_get_bool(reply, "ok") {
                state.finishStatus(nil, xpc_dictionary_get_int64(reply, "batchBytes"))
            } else {
                state.finish(xpc_dictionary_get_string(reply, "error").map { String(cString: $0) }
                             ?? "挂载服务返回了无效响应。")
            }
        }
        return try state.wait(timeout: timeout)
    }

    @available(macOS 13.0, *)
    private static func call(timeout: TimeInterval,
                             invoke: (EzNTFSMountService, @escaping @Sendable (String?) -> Void) -> Void) throws {
        _ = try callForStatus(timeout: timeout) { proxy, reply in
            invoke(proxy) { reply($0, 0) }
        }
    }

    @available(macOS 13.0, *)
    private static func callForStatus(timeout: TimeInterval,
                                      invoke: (EzNTFSMountService, @escaping @Sendable (String?, Int64) -> Void) -> Void) throws -> Int64 {
        let identity = try MountServiceConfiguration.Identity.load()
        try SystemDriver.verifyCode(at: SystemDriver.serviceExecutable, requirement: identity.serviceRequirement)
        let connection = NSXPCConnection(machServiceName: MountServiceConfiguration.name, options: .privileged)
        connection.setCodeSigningRequirement(identity.serviceRequirement)
        connection.remoteObjectInterface = NSXPCInterface(with: EzNTFSMountService.self)
        let state = Reply()
        connection.interruptionHandler = {
            state.finish("挂载服务连接中断，请刷新硬盘状态。")
        }
        connection.invalidationHandler = {
            state.finish("无法连接挂载服务。请检查后台服务是否允许，或重新安装本版本。")
        }
        connection.resume()
        defer { connection.invalidate() }

        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
            state.finish("挂载服务拒绝连接或未启用。请检查后台服务，或重新安装本版本。")
        }) as? EzNTFSMountService else { throw EZError("挂载服务接口不可用。") }

        invoke(proxy, state.finishStatus)
        return try state.wait(timeout: timeout)
    }

    @available(macOS 13.0, *)
    private static func callAccess(timeout: TimeInterval, refreshServiceIfDenied: Bool) throws -> String? {
        let identity = try MountServiceConfiguration.Identity.load()
        try SystemDriver.verifyCode(at: SystemDriver.serviceExecutable, requirement: identity.serviceRequirement)
        let connection = NSXPCConnection(machServiceName: MountServiceConfiguration.name, options: .privileged)
        connection.setCodeSigningRequirement(identity.serviceRequirement)
        connection.remoteObjectInterface = NSXPCInterface(with: EzNTFSMountService.self)
        let state = Reply()
        connection.interruptionHandler = { state.finish("挂载服务连接中断，请稍后重新检查。") }
        connection.invalidationHandler = { state.finish("无法连接挂载服务。请检查后台服务是否允许，或重新安装本版本。") }
        connection.resume()
        defer { connection.invalidate() }

        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
            state.finish("挂载服务不支持访问权限检测。请重新安装 ezNTFS 以更新挂载服务。")
        }) as? EzNTFSMountService else { throw EZError("挂载服务接口不可用。") }

        if refreshServiceIfDenied {
            proxy.refreshAccess?(reply: { reply in state.finish(reply) })
        } else {
            proxy.access?(reply: { reply in state.finish(reply) })
        }
        return try state.waitMessage(timeout: timeout)
    }

    final class Reply: @unchecked Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var completed = false
        private var message: String?
        private var batchBytes: Int64 = 0

        @discardableResult
        func wait(timeout: TimeInterval) throws -> Int64 {
            guard semaphore.wait(timeout: .now() + timeout) == .success else {
                throw EZError("挂载服务响应超时。请等待当前操作结束，再刷新硬盘状态。")
            }
            return try lock.withLock {
                if let message { throw EZError(message) }
                return batchBytes
            }
        }

        /// Returns the raw reply message, where nil means success.
        func waitMessage(timeout: TimeInterval) throws -> String? {
            guard semaphore.wait(timeout: .now() + timeout) == .success else {
                throw EZError("挂载服务响应超时。请稍后重新检查。")
            }
            return lock.withLock { message }
        }

        func finish(_ error: String?) {
            finishStatus(error, 0)
        }

        func finishStatus(_ error: String?, _ bytes: Int64) {
            lock.withLock {
                guard !completed else { return }
                completed = true
                message = error
                batchBytes = bytes
                semaphore.signal()
            }
        }
    }
}

public enum LegacyMountIPC {
    public static func requirePeer(_ connection: xpc_connection_t, _ requirement: String) throws {
        let status = requirement.withCString { xpc_connection_set_peer_code_signing_requirement(connection, $0) }
        guard status == 0 else { throw EZError("无法设置挂载服务的 XPC 签名校验（\(status)）。") }
    }
}

import Darwin
import EzNTFSCore
import Foundation
import OSLog
import SystemConfiguration
@preconcurrency import XPC

@main
enum Service {
    static func main() {
        let logger = Logger(subsystem: "local.ezntfs.mount", category: "service")
        do {
            guard geteuid() == 0 else { throw EZError("挂载服务必须由系统启动。") }
            let identity = try MountServiceConfiguration.Identity.load()
            try SystemDriver.verifyCode(at: SystemDriver.serviceExecutable, requirement: identity.serviceRequirement)
            if #available(macOS 13.0, *), MountServiceConfiguration.usesFoundationTransport {
                let delegate = Listener()
                let listener = NSXPCListener(machServiceName: MountServiceConfiguration.name)
                listener.setConnectionCodeSigningRequirement(identity.clientRequirement)
                listener.delegate = delegate
                listener.resume()
                withExtendedLifetime((listener, delegate)) { dispatchMain() }
            } else {
                let listener = try startLegacyListener(requirement: identity.clientRequirement)
                withExtendedLifetime(listener) { dispatchMain() }
            }
        } catch {
            logger.error("Could not start mount service: \(error.localizedDescription, privacy: .public)")
            exit(1)
        }
    }

    private static func startLegacyListener(requirement: String) throws -> xpc_connection_t {
        let listener = xpc_connection_create_mach_service(MountServiceConfiguration.name, nil,
                                                          UInt64(XPC_CONNECTION_MACH_SERVICE_LISTENER))
        try LegacyMountIPC.requirePeer(listener, requirement)
        let operations = DispatchQueue(label: "local.ezntfs.mount.operations")
        xpc_connection_set_event_handler(listener) { event in
            guard xpc_get_type(event) == XPC_TYPE_CONNECTION,
                  (try? LegacyMountIPC.requirePeer(event, requirement)) != nil else { return }
            xpc_connection_set_event_handler(event) { message in
                guard xpc_get_type(message) == XPC_TYPE_DICTIONARY,
                      let peer = xpc_dictionary_get_remote_connection(message),
                      let response = xpc_dictionary_create_reply(message) else { return }
                let user = xpc_connection_get_euid(peer)
                guard user != 0 else { return }
                let operation = xpc_dictionary_get_string(message, "operation").map { String(cString: $0) }
                let operationHandler = Operations(user: user, queue: operations)
                let reply = LegacyReply(peer: peer, response: response)
                switch operation {
                case "check":
                    operationHandler.check(reply: reply.send)
                case "access":
                    operationHandler.access(reply: reply.send)
                case "refreshAccess":
                    operationHandler.refreshAccess(reply: reply.send)
                case "cancelRecovery":
                    operationHandler.cancelRecovery(reply: reply.send)
                case "mount", "eject", "status", "verifyAndRecover":
                    var size = 0
                    guard let bytes = xpc_dictionary_get_data(message, "request", &size), (1...4096).contains(size) else {
                        reply.send("挂载请求数据无效。")
                        return
                    }
                    let request = Data(bytes: bytes, count: size)
                    if operation == "eject" {
                        operationHandler.eject(request: request, reply: reply.send)
                    } else if operation == "status" {
                        operationHandler.status(request: request, reply: reply.sendStatus)
                    } else if operation == "verifyAndRecover" {
                        operationHandler.verifyAndRecover(request: request, reply: reply.send)
                    } else {
                        operationHandler.mount(request: request, reply: reply.send)
                    }
                default:
                    reply.send("挂载请求类型无效。")
                }
            }
            xpc_connection_resume(event)
        }
        xpc_connection_resume(listener)
        return listener
    }
}

// Each reply is sent exactly once. The XPC objects are retained until the serial operation finishes.
private struct LegacyReply: @unchecked Sendable {
    let peer: xpc_connection_t
    let response: xpc_object_t

    func send(_ error: String?) {
        xpc_dictionary_set_bool(response, "ok", error == nil)
        if let error { xpc_dictionary_set_string(response, "error", error) }
        xpc_connection_send_message(peer, response)
    }

    func sendStatus(_ error: String?, _ batchBytes: Int64) {
        xpc_dictionary_set_int64(response, "batchBytes", batchBytes)
        send(error)
    }
}

private final class Listener: NSObject, NSXPCListenerDelegate {
    private let operations = DispatchQueue(label: "local.ezntfs.mount.operations")

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier != 0 else { return false }
        connection.exportedInterface = NSXPCInterface(with: EzNTFSMountService.self)
        connection.exportedObject = Operations(user: connection.effectiveUserIdentifier, queue: operations)
        connection.resume()
        return true
    }
}

private final class Operations: NSObject, EzNTFSMountService, Sendable {
    private let user: uid_t
    private let queue: DispatchQueue

    init(user: uid_t, queue: DispatchQueue) {
        self.user = user
        self.queue = queue
    }

    func check(reply: @escaping @Sendable (String?) -> Void) {
        perform(reply) { _, _ in }
    }

    @objc func access(reply: @escaping @Sendable (String?) -> Void) {
        perform(reply) { _, _ in
            switch FullDiskAccessProbe.probe() {
            case .granted: break
            case .denied: throw EZError(FullDiskAccessProbe.deniedToken)
            case .unavailable(let detail): throw EZError(detail)
            }
        }
    }

    @objc func refreshAccess(reply: @escaping @Sendable (String?) -> Void) {
        perform(reply) { _, _ in
            switch FullDiskAccessProbe.probe() {
            case .granted: return
            case .unavailable(let detail): throw EZError(detail)
            case .denied:
                // Allow the reply to travel before recycling. The next XPC request
                // starts the service through launchd with the current TCC grant.
                self.queue.asyncAfter(deadline: .now() + .milliseconds(500)) {
                    try? SystemDriver.withMountLock {
                        guard FullDiskAccessProbe.probe() == .denied,
                              SystemDriver.canRecycleMountService() else { return }
                        exit(0)
                    }
                }
                throw EZError(FullDiskAccessProbe.deniedToken)
            }
        }
    }

    func mount(request: Data, reply: @escaping @Sendable (String?) -> Void) {
        perform(reply) { uid, gid in
            let target = try Self.target(request)
            try SystemDriver.withMountLock {
                try Mounting.privilegedMount(target, uid: uid, gid: gid)
            }
        }
    }

    func eject(request: Data, reply: @escaping @Sendable (String?) -> Void) {
        perform(reply) { uid, _ in
            let target = try Self.target(request)
            try SystemDriver.withMountLock { try Disks.privilegedEject(target, uid: uid) }
        }
    }

    func status(request: Data, reply: @escaping @Sendable (String?, Int64) -> Void) {
        perform({ error, bytes in reply(error, bytes ?? 0) }) { uid, _ in
            let target = try Self.target(request)
            return try SystemDriver.withMountLock { try Disks.privilegedStatus(target, uid: uid) }
        }
    }

    @objc func cancelRecovery(reply: @escaping @Sendable (String?) -> Void) {
        // Deliberately off the serial operation queue: verification holds that
        // queue, and the cancel must be observed while verification is running.
        RecoveryCoordinator.requestCancellation()
        reply(nil)
    }

    func verifyAndRecover(request: Data, reply: @escaping @Sendable (String?) -> Void) {
        perform(reply) { uid, gid in
            let target = try Self.target(request)
            try SystemDriver.withMountLock {
                try RecoveryCoordinator.privilegedVerifyAndRestore(request: target, uid: uid, gid: gid)
            }
        }
    }

    private static func target(_ data: Data) throws -> MountRequest {
        guard (1...4096).contains(data.count) else { throw EZError("设备请求数据无效。") }
        return try JSONDecoder().decode(MountRequest.self, from: data)
    }

    private func perform(_ reply: @escaping @Sendable (String?) -> Void,
                         operation: @escaping @Sendable (uid_t, gid_t) throws -> Void) {
        perform({ error, _ in reply(error) }, operation: operation)
    }

    private func perform<T: Sendable>(_ reply: @escaping @Sendable (String?, T?) -> Void,
                                      operation: @escaping @Sendable (uid_t, gid_t) throws -> T) {
        queue.async { [user] in
            do {
                var uid: uid_t = 0
                var gid: gid_t = 0
                guard let account = SCDynamicStoreCopyConsoleUser(nil, &uid, &gid),
                      account as String != "loginwindow", uid == user else {
                    throw EZError("只有当前在这台 Mac 上登录的用户可以管理外置盘。")
                }
                reply(nil, try operation(uid, gid))
            } catch {
                reply(error.localizedDescription, nil)
            }
        }
    }
}

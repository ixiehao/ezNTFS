import Darwin
import Foundation

/// Public entry point used by the mount service. Builds the injected recovery
/// flow against live system state; keeps all internal Core types inside the
/// module so the service target only needs this one call.
public enum RecoveryCoordinator {

    /// Service-wide attempt state. The mount service serializes operations, but
    /// cancellation arrives on a separate XPC call and must be observed promptly;
    /// the pending-remount marker survives a failed remount so the retry does not
    /// need a protection record that was already archived.
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var cancelled = false
        var remountPending: Set<String> = []
    }

    private static let state = State()

    /// Called from a separate XPC request while verification is in flight.
    public static func requestCancellation() {
        state.lock.withLock { state.cancelled = true }
    }

    private static func beginAttempt() {
        state.lock.withLock { state.cancelled = false }
    }

    private static func isCancelled() -> Bool {
        state.lock.withLock { state.cancelled }
    }

    private static func key(_ request: MountRequest) -> String {
        let fp = request.fingerprint
        return "\(request.partition)|\(fp.serial)|\(fp.partitionOffset)|\(fp.partitionBytes)"
    }

    /// Runs the read-only verification and read-write restoration for a volume
    /// with an armed recovery record. Throws a localized message on any failure;
    /// the protection record and native read-only mount are never cleared unless
    /// every independent check and the final mount confirmation succeed.
    public static func privilegedVerifyAndRestore(request: MountRequest, uid: uid_t, gid: gid_t) throws {
        let sessions = DriverSessions.service
        let boot = MountedTransferSize.boot.flatMap(UUID.init(uuidString:))
        let requestKey = key(request)
        beginAttempt()

        let actions = RecoveryService.Actions(
            confirm: {
                let candidate = try Disks.volume(request.partition, known: [request.fingerprint])
                guard request.matches(candidate),
                      candidate.testImageOwner == nil || candidate.testImageOwner == uid else {
                    throw EZError("核验期间磁盘身份已变化，请重新连接后重试。")
                }
                return try Disks.confirm(candidate)
            },
            writer: {
                DriverUsage.inspectInstallation(under: SystemDriver.support.appendingPathComponent("Driver").path)
            },
            verify: { volume in
                let reader = RawDeviceReader(path: "/dev/\(volume.partition)")
                return try NTFSIntegrity.verify(reader: reader.read,
                                                expectedBytes: volume.fingerprint.partitionBytes)
            },
            begin: {
                guard let boot else { throw EZError(Disks.pendingRecoveryMessage) }
                let current = try Disks.volume(request.partition, known: [request.fingerprint])
                return try sessions.beginVerification(try Disks.confirm(current), boot: boot)
            },
            complete: { review, verifyIdentity in
                guard let boot else { throw EZError(Disks.pendingRecoveryMessage) }
                let confirmed = try verifyIdentity()
                try sessions.completeVerification(review, boot: boot, target: confirmed)
            },
            remount: {
                try Mounting.privilegedMount(request, uid: uid, gid: gid)
            },
            confirmWritable: {
                let current = try Disks.confirm(Disks.volume(request.partition, known: [request.fingerprint]))
                guard current.isWritable else { throw EZError(Disks.recoveryConfirmFailedMessage) }
                _ = try MountServiceClient.confirmReadWrite(current, transferSize: request.transferSize ?? .large)
            },
            isCancelled: { isCancelled() },
            alreadyVerified: { state.lock.withLock { state.remountPending.contains(requestKey) } },
            markRemountPending: { state.lock.withLock { _ = state.remountPending.insert(requestKey) } },
            clearRemountPending: { state.lock.withLock { _ = state.remountPending.remove(requestKey) } })

        _ = try RecoveryService.verifyAndRestore(actions: actions)
    }
}

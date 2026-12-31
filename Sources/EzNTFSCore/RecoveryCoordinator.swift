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
        struct Pending {
            let ntfsSerial: UInt64?
        }
        let lock = NSLock()
        var cancelled = false
        var remountPending: [String: Pending] = [:]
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
        return "\(request.connection)|\(request.storageConnection ?? request.deviceConnection)|\(request.partition)|\(fp.serial)|\(fp.partitionOffset)|\(fp.partitionBytes)"
    }

    static func clearConfirmedRemount(_ request: MountRequest) {
        state.lock.withLock { _ = state.remountPending.removeValue(forKey: key(request)) }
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
                try SafeEjection.requireMountAllowed(candidate)
                return try Disks.confirm(candidate)
            },
            writer: {
                // This volume is already mounted read-only by macOS.
                DriverUsage.inspect(under: SystemDriver.support.appendingPathComponent("Driver").path)
            },
            verify: { volume, review in
                let reader = RawDeviceReader(path: "/dev/r\(volume.partition)")
                return try reader.withReader { read in
                    let current = try Disks.confirm(volume)
                    guard current.hasConfirmedNativeReadOnlyMount, let mount = current.mount,
                          volume.mount?.matchesMount(mount) == true else {
                        throw EZError(Disks.recoveryIdentityMismatchMessage)
                    }
                    return try withoutActuallyEscaping(read) { read in
                        try NTFSIntegrity.verify(reader: { offset, count in
                            guard !isCancelled() else { throw RecoveryService.Failure.cancelled }
                            return try read(offset, count)
                        }, expectedSerial: review.observedSerial, expectedBytes: volume.fingerprint.partitionBytes)
                    }
                }
            },
            begin: {
                guard let boot else { throw EZError(Disks.pendingRecoveryMessage) }
                let current = try Disks.confirm(Disks.volume(request.partition, known: [request.fingerprint]))
                guard request.matches(current), current.hasConfirmedNativeReadOnlyMount else {
                    throw EZError(Disks.recoveryIdentityMismatchMessage)
                }
                let serial = try readSerial(current)
                return try sessions.beginVerification(try Disks.confirm(current), boot: boot, observedSerial: serial)
            },
            complete: { review, verifyIdentity in
                guard let boot else { throw EZError(Disks.pendingRecoveryMessage) }
                let confirmed = try verifyIdentity()
                let serial = try readSerial(confirmed)
                try state.lock.withLock {
                    guard !state.cancelled else { throw RecoveryService.Failure.cancelled }
                    try sessions.completeVerification(review, boot: boot, target: confirmed, observedSerial: serial)
                    state.remountPending[requestKey] = State.Pending(ntfsSerial: serial)
                }
            },
            remount: {
                let pending = state.lock.withLock { state.remountPending[requestKey] }
                try Mounting.privilegedMount(request, uid: uid, gid: gid, expectedNTFSSerial: pending?.ntfsSerial)
            },
            confirmWritable: {
                let current = try Disks.confirm(Disks.volume(request.partition, known: [request.fingerprint]))
                guard request.matches(current), current.isWritable else {
                    throw EZError(Disks.recoveryConfirmFailedMessage)
                }
                _ = try sessions.status(current, uid: uid, confirmingMount: true)
            },
            isCancelled: { isCancelled() },
            alreadyVerified: { state.lock.withLock { state.remountPending[requestKey] != nil } },
            clearRemountPending: { state.lock.withLock { _ = state.remountPending.removeValue(forKey: requestKey) } })

        do { _ = try RecoveryService.verifyAndRestore(actions: actions) }
        catch let failure as RecoveryService.Failure { throw EZError(failure.message) }
    }

    private static func readSerial(_ volume: ExternalVolume) throws -> UInt64? {
        do {
            return try NTFSIntegrity.volumeSerial(reader: RawDeviceReader(path: "/dev/r\(volume.partition)").read)
        } catch {
            throw EZError(Disks.recoverySerialUnreadableMessage)
        }
    }
}

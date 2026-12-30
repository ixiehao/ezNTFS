import Darwin
import Foundation

/// Orchestrates the read-only verification and read-write restoration of a
/// volume that has an armed recovery record. All external effects (device
/// reads, identity confirmation, writer inspection and mounting) are injected
/// so every success and failure path is testable without a physical disk.
public enum RecoveryService {

    public struct Result: Equatable, Sendable {
        public let report: NTFSIntegrity.Report
        public let remounted: Bool
        public init(report: NTFSIntegrity.Report, remounted: Bool) {
            self.report = report
            self.remounted = remounted
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case noWriter(writeMayHaveOccurred: Bool)
        case gate(String)
        case verify(String)
        case remount(String)
        case confirm(String)
        case cancelled

        public var message: String {
            switch self {
            case .noWriter: return Disks.recoveryWriterBusyMessage
            case .gate(let d): return d
            case .verify(let d): return "\(Disks.recoveryVerifyFailedMessage)\n\(d)"
            case .remount(let d): return "\(Disks.recoveryRemountFailedMessage)\n\(d)"
            case .confirm(let d): return "\(Disks.recoveryConfirmFailedMessage)\n\(d)"
            case .cancelled: return Disks.recoveryCancelledMessage
            }
        }
    }

    /// Dependency bundle for one verification attempt.
    public struct Actions: Sendable {
        /// Confirms the live volume matches the armed record's identity.
        public var confirm: @Sendable () throws -> ExternalVolume
        /// Returns the writer usage state for the installed driver directory.
        public var writer: @Sendable () -> DriverUsage
        /// Verifies the journal on disk and returns a report; must fail closed.
        public var verify: @Sendable (ExternalVolume, RecoveryGate.Review) throws -> NTFSIntegrity.Report
        /// Starts the review gate and returns its opaque token.
        public var begin: @Sendable () throws -> RecoveryGate.Review
        /// Independently re-confirms identity after verification, then retires records.
        public var complete: @Sendable (RecoveryGate.Review, @escaping @Sendable () throws -> ExternalVolume) throws -> Void
        /// Remounts the volume read-write at its original path.
        public var remount: @Sendable () throws -> Void
        /// Confirms both the system mount table and driver session report read-write.
        public var confirmWritable: @Sendable () throws -> Void
        /// Polled between stages so a user cancel can stop before archiving or
        /// remounting; cancelling keeps the protection record and read-only mount.
        public var isCancelled: @Sendable () -> Bool
        /// True when a previous attempt passed every check and archived the
        /// records but failed to remount; retrying then only remounts.
        public var alreadyVerified: @Sendable () -> Bool
        /// Records that verification passed and remount is still pending.
        public var markRemountPending: @Sendable () -> Void
        /// Clears the pending-remount marker once read-write is confirmed.
        public var clearRemountPending: @Sendable () -> Void

        public init(confirm: @escaping @Sendable () throws -> ExternalVolume,
                    writer: @escaping @Sendable () -> DriverUsage,
                    verify: @escaping @Sendable (ExternalVolume, RecoveryGate.Review) throws -> NTFSIntegrity.Report,
                    begin: @escaping @Sendable () throws -> RecoveryGate.Review,
                    complete: @escaping @Sendable (RecoveryGate.Review, @escaping @Sendable () throws -> ExternalVolume) throws -> Void,
                    remount: @escaping @Sendable () throws -> Void,
                    confirmWritable: @escaping @Sendable () throws -> Void,
                    isCancelled: @escaping @Sendable () -> Bool = { false },
                    alreadyVerified: @escaping @Sendable () -> Bool = { false },
                    markRemountPending: @escaping @Sendable () -> Void = {},
                    clearRemountPending: @escaping @Sendable () -> Void = {}) {
            self.confirm = confirm
            self.writer = writer
            self.verify = verify
            self.begin = begin
            self.complete = complete
            self.remount = remount
            self.confirmWritable = confirmWritable
            self.isCancelled = isCancelled
            self.alreadyVerified = alreadyVerified
            self.markRemountPending = markRemountPending
            self.clearRemountPending = clearRemountPending
        }
    }

    /// Runs all mandatory checks regardless of suspected write activity.
    public static func verifyAndRestore(actions: Actions,
                                        writeMayHaveOccurred: Bool = true) throws -> Result {
        func checkCancelled() throws {
            if actions.isCancelled() { throw Failure.cancelled }
        }

        // 1. Re-confirm identity against the device/partition before anything else.
        let target: ExternalVolume
        do { target = try actions.confirm() }
        catch { throw Failure.gate("核验期间设备发生变化，请重新连接后重试。") }
        if actions.alreadyVerified(), target.isWritable {
            try checkCancelled()
            do {
                try actions.confirmWritable()
                actions.clearRemountPending()
            } catch { throw Failure.confirm(error.localizedDescription) }
            return Result(report: NTFSIntegrity.Report(checks: [:], details: ["verified previously"]), remounted: true)
        }
        guard target.hasConfirmedNativeReadOnlyMount else {
            throw Failure.gate("macOS 尚未把该卷重新挂载为只读，请先刷新硬盘状态。")
        }
        try checkCancelled()

        // 2. No live writer may still hold the volume. A busy or unknown state
        //    blocks; we never adopt or take over a possibly running driver.
        switch actions.writer() {
        case .idle: break
        case .inUse:
            throw Failure.noWriter(writeMayHaveOccurred: true)
        case .unavailable:
            throw Failure.noWriter(writeMayHaveOccurred: true)
        }
        try checkCancelled()

        // 2b. A prior attempt already verified and archived the records but
        //     failed to remount (e.g. mount point busy). The protection record
        //     is gone, so retrying only performs the mount and confirmation.
        if actions.alreadyVerified() {
            do { try actions.remount() }
            catch { throw Failure.remount(error.localizedDescription) }
            do {
                try actions.confirmWritable()
                actions.clearRemountPending()
            } catch { throw Failure.confirm(error.localizedDescription) }
            return Result(report: NTFSIntegrity.Report(checks: [:], details: ["verified previously"]),
                          remounted: true)
        }

        // 3. Open the gate only after the writer is proven gone.
        let review: RecoveryGate.Review
        do { review = try actions.begin() }
        catch { throw Failure.gate(error.localizedDescription) }
        try checkCancelled()

        // 4. Independent read-only NTFS checks. A failed check throws and keeps
        //    the protection record and native read-only mount intact.
        let report: NTFSIntegrity.Report
        do { report = try actions.verify(target, review) }
        catch let failure as NTFSIntegrity.Failure {
            try checkCancelled()
            throw Failure.verify(failure.reason)
        }
        catch Failure.cancelled { throw Failure.cancelled }
        catch { throw Failure.verify(error.localizedDescription) }
        guard report.passed else { throw Failure.verify("只读核验未完成。") }
        try checkCancelled()

        // 5. Re-check the gate, then archive the protection records. Identity is
        //    confirmed again inside `complete` by re-running beginReview.
        do {
            try actions.complete(review) { try actions.confirm() }
        } catch Failure.cancelled { throw Failure.cancelled }
        catch { throw Failure.gate(error.localizedDescription) }
        actions.markRemountPending()

        // 6. Remount read-write at the original path with the normal mount path.
        do { try actions.remount() }
        catch { throw Failure.remount(error.localizedDescription) }

        // 7. Only clear the UI warning after both system and driver confirm rw.
        do {
            try actions.confirmWritable()
            actions.clearRemountPending()
        } catch { throw Failure.confirm(error.localizedDescription) }

        return Result(report: report, remounted: true)
    }
}

/// Opens a raw device read-only and serves byte ranges with `pread`.
/// Used by the mount service for the independent NTFS check. A verification
/// pins one read-only descriptor for its lifetime, preventing a path from
/// silently being reopened on a different device after a disconnect.
public struct RawDeviceReader: Sendable {
    public let path: String

    public init(path: String) { self.path = path }

    public func read(offset: Int64, count: Int) throws -> Data {
        try withReader { read in try read(offset, count) }
    }

    func withReader<T>(_ body: (NTFSIntegrity.Reader) throws -> T) throws -> T {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw NTFSIntegrity.Failure.unreadable("无法只读打开设备") }
        defer { _ = close(fd) }
        return try body { offset, count in try Self.read(fd: fd, offset: offset, count: count) }
    }

    private static func read(fd: Int32, offset: Int64, count: Int) throws -> Data {
        guard offset >= 0, offset <= Int64.max - (1 << 21), count > 0, count <= 1 << 20 else {
            throw NTFSIntegrity.Failure.unreadable("读取长度无效")
        }
        // Darwin raw devices require device-block aligned requests.
        let alignment: Int64 = 4096
        let start = offset / alignment * alignment
        let prefix = Int(offset - start)
        let length = (prefix + count + Int(alignment) - 1) / Int(alignment) * Int(alignment)
        var data = Data(repeating: 0, count: length)
        let got = data.withUnsafeMutableBytes { raw in
            pread(fd, raw.baseAddress, length, off_t(start))
        }
        guard got == length else { throw NTFSIntegrity.Failure.unreadable("设备读取不完整") }
        return Data(data[prefix..<(prefix + count)])
    }
}

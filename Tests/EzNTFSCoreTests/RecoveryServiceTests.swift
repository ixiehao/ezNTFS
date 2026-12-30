import Foundation
import Testing
@testable import EzNTFSCore

/// Exercises the full verify-and-restore orchestration with injected effects.
/// Every mandatory failure path keeps the protection record (i.e. never calls
/// `complete` / `remount` / `confirmWritable`) and never clears the warning.
struct RecoveryServiceTests {
    private let boot = UUID()
    private let uuid = UUID()

    /// Small thread-safe flag so @Sendable closures can record side effects.
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = false
        var value: Bool { lock.withLock { storage } }
        func set() { lock.withLock { storage = true } }
    }

    private func volume(_ generation: UInt64, readOnly: Bool = true) -> ExternalVolume {
        ExternalVolume(connection: generation, deviceConnection: generation + 10,
            fingerprint: DiskFingerprint(serial: "hardware-serial", vendor: 1, product: 2,
                                         partitionOffset: 1_048_576, partitionBytes: 536_870_912),
            partition: "disk99s1", wholeDisk: "disk99", name: "Fixture",
            mount: VolumeMount(path: "/Volumes/Fixture", kind: readOnly ? "ntfs" : "macfuse", readOnly: readOnly),
            fileSystemConfirmed: true, arbitrationMounted: true, volumeUUID: uuid)
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ezntfs-recovery-service-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func passingReport() -> NTFSIntegrity.Report {
        NTFSIntegrity.Report(checks: [.boot: true, .dirtyFlag: true, .transactionLog: true,
                                      .allocationBitmap: true], details: [])
    }

    private func expectFailure(_ expected: RecoveryService.Failure,
                               _ run: () throws -> RecoveryService.Result) {
        do {
            _ = try run()
            Issue.record("Expected failure: \(expected)")
        } catch let error as RecoveryService.Failure {
            #expect(error == expected)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private static func failure(_ message: String) -> Error { EZError(message) }

    @Test func happyPathCompletesEveryStage() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let completed = Flag()
            let remounted = Flag()
            let confirmed = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in passingReport() },
                begin: { review },
                complete: { _, _ in completed.set() },
                remount: { remounted.set() },
                confirmWritable: { confirmed.set() })

            let result = try RecoveryService.verifyAndRestore(actions: actions)
            #expect(result.remounted)
            #expect(result.report.passed)
            #expect(completed.value && remounted.value && confirmed.value)
        }
    }

    @Test func liveWriterBlocksBeforeAnyVerification() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let touched = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .inUse },
                verify: { _, _ in touched.set(); return passingReport() },
                begin: { review },
                complete: { _, _ in touched.set() },
                remount: { touched.set() },
                confirmWritable: { touched.set() })

            expectFailure(.noWriter(writeMayHaveOccurred: true)) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
            #expect(!touched.value)
        }
    }

    @Test func identityChangeDuringConfirmBlocks() throws {
        let actions = RecoveryService.Actions(
            confirm: { throw Self.failure("identity drift") },
            writer: { .idle },
            verify: { _, _ in passingReport() },
            begin: { fatalError("should not open gate") },
            complete: { _, _ in Issue.record("record retired") },
            remount: { Issue.record("remounted") },
            confirmWritable: { Issue.record("confirmed") })

        expectFailure(.gate("核验期间设备发生变化，请重新连接后重试。")) {
            try RecoveryService.verifyAndRestore(actions: actions)
        }
    }

    @Test func nativeReadOnlyMountIsRequired() throws {
        let actions = RecoveryService.Actions(
            confirm: { volume(2, readOnly: false) },
            writer: { .idle },
            verify: { _, _ in passingReport() },
            begin: { fatalError("should not open gate") },
            complete: { _, _ in Issue.record("record retired") },
            remount: { Issue.record("remounted") },
            confirmWritable: { Issue.record("confirmed") })

        expectFailure(.gate("macOS 尚未把该卷重新挂载为只读，请先刷新硬盘状态。")) {
            try RecoveryService.verifyAndRestore(actions: actions)
        }
    }

    @Test func verificationFailureKeepsRecord() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let retired = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in throw NTFSIntegrity.Failure.dirtyVolume("dirty") },
                begin: { review },
                complete: { _, _ in retired.set() },
                remount: { Issue.record("remounted") },
                confirmWritable: { Issue.record("confirmed") })

            expectFailure(.verify("dirty:dirty")) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
            #expect(!retired.value)
            let records = try gate.snapshot().records
            #expect(records.count == 1)
        }
    }

    @Test func archiveFailureKeepsRecordAndDoesNotRemount() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let remounted = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in passingReport() },
                begin: { review },
                complete: { _, _ in throw Self.failure("gate drift") },
                remount: { remounted.set() },
                confirmWritable: { Issue.record("confirmed") })

            expectFailure(.gate("gate drift")) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
            #expect(!remounted.value)
            let records = try gate.snapshot().records
            #expect(records.count == 1)
        }
    }

    @Test func remountFailureIsSafeToRetry() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let confirmed = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in passingReport() },
                begin: { review },
                complete: { _, _ in },
                remount: { throw Self.failure("mount point busy") },
                confirmWritable: { confirmed.set() })

            expectFailure(.remount("mount point busy")) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
            #expect(!confirmed.value)
        }
    }

    @Test func confirmationFailureKeepsFailureVisible() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in passingReport() },
                begin: { review },
                complete: { _, _ in },
                remount: {},
                confirmWritable: { throw Self.failure("not writable yet") })

            expectFailure(.confirm("not writable yet")) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
        }
    }

    @Test func lateWritableRecoveryOnlyReconfirmsAlreadyVerifiedVolume() throws {
        let confirmed = Flag()
        let cleared = Flag()
        let actions = RecoveryService.Actions(
            confirm: { volume(2, readOnly: false) },
            writer: { Issue.record("Unnecessary writer scan"); return .inUse },
            verify: { _, _ in Issue.record("Repeated verification"); return passingReport() },
            begin: { throw Self.failure("Unexpected begin") },
            complete: { _, _ in Issue.record("Repeated archive") },
            remount: { Issue.record("Repeated remount") },
            confirmWritable: { confirmed.set() },
            alreadyVerified: { true }, clearRemountPending: { cleared.set() })
        #expect(try RecoveryService.verifyAndRestore(actions: actions).remounted)
        #expect(confirmed.value && cleared.value)
    }

    @Test func missingReviewIsRejected() throws {
        let actions = RecoveryService.Actions(
            confirm: { volume(2) },
            writer: { .idle },
            verify: { _, _ in passingReport() },
            begin: { throw EZError(Disks.pendingRecoveryMessage) },
            complete: { _, _ in Issue.record("record retired") },
            remount: { Issue.record("remounted") },
            confirmWritable: { Issue.record("confirmed") })

        expectFailure(.gate(Disks.pendingRecoveryMessage)) {
            try RecoveryService.verifyAndRestore(actions: actions)
        }
    }

    @Test func cancelDuringVerificationKeepsRecordAndReadOnlyAccess() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let cancel = Flag()
            let retired = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in cancel.set(); return passingReport() },
                begin: { review },
                complete: { _, _ in retired.set() },
                remount: { Issue.record("must not remount after cancel") },
                confirmWritable: { Issue.record("must not confirm after cancel") },
                isCancelled: { cancel.value })

            expectFailure(.cancelled) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
            #expect(!retired.value)
            #expect(try gate.snapshot().records.count == 1)
        }
    }

    @Test func cancelBeforeVerificationBlocksGate() throws {
        let cancel = Flag()
        cancel.set()
        let actions = RecoveryService.Actions(
            confirm: { volume(2) },
            writer: { .idle },
            verify: { _, _ in Issue.record("must not verify after cancel"); return passingReport() },
            begin: { Issue.record("must not open gate after cancel"); fatalError() },
            complete: { _, _ in Issue.record("record retired") },
            remount: { Issue.record("remounted") },
            confirmWritable: { Issue.record("confirmed") },
            isCancelled: { cancel.value })
        expectFailure(.cancelled) {
            try RecoveryService.verifyAndRestore(actions: actions)
        }
    }

    @Test func retryAfterRemountFailureOnlyRemountsAndConfirms() throws {
        let remounted = Flag()
        let confirmed = Flag()
        let cleared = Flag()
        let actions = RecoveryService.Actions(
            confirm: { volume(2) },
            writer: { .idle },
            verify: { _, _ in Issue.record("must not re-verify"); return passingReport() },
            begin: { fatalError("record was already archived") },
            complete: { _, _ in Issue.record("record retired twice") },
            remount: { remounted.set() },
            confirmWritable: { confirmed.set() },
            alreadyVerified: { true },
            clearRemountPending: { cleared.set() })

        let result = try RecoveryService.verifyAndRestore(actions: actions)
        #expect(result.remounted)
        #expect(remounted.value && confirmed.value && cleared.value)
    }

    @Test func remountFailureMarksPendingForSafeRetry() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try gate.arm(volume(1), boot: boot)
            let review = try gate.beginReview(volume(2), boot: boot)
            let marked = Flag()
            let cleared = Flag()

            let actions = RecoveryService.Actions(
                confirm: { volume(2) },
                writer: { .idle },
                verify: { _, _ in passingReport() },
                begin: { review },
                complete: { _, _ in },
                remount: { throw Self.failure("mount point busy") },
                confirmWritable: { Issue.record("confirmed") },
                markRemountPending: { marked.set() },
                clearRemountPending: { cleared.set() })

            expectFailure(.remount("mount point busy")) {
                try RecoveryService.verifyAndRestore(actions: actions)
            }
            #expect(marked.value)
            #expect(!cleared.value)
        }
    }
}

import Foundation
import Testing
@testable import EzNTFSCore

struct AutomaticMountPreflightTests {
    private let start = DispatchTime(uptimeNanoseconds: 1_000_000_000)

    private func volume(id: UInt64 = 10, device: UInt64 = 20, storage: UInt64 = 30,
                        uuid: UUID? = nil) -> ExternalVolume {
        ExternalVolume(connection: id, deviceConnection: device,
            fingerprint: DiskFingerprint(serial: "fixture-\(id)", vendor: 1, product: 2,
                                         partitionOffset: 1_048_576, partitionBytes: 800_000_000),
            partition: "disk4s\(id)", wholeDisk: "disk4", name: "Fixture",
            mount: nil, fileSystemConfirmed: true, volumeUUID: uuid, storageConnection: storage)
    }

    @Test func transientFailureRetriesWithoutAnotherDiskEventAndRequiresSuccess() throws {
        let disk = volume()
        var preflight = AutomaticMountPreflight()
        preflight.updateCandidates([disk])
        let firstResult = preflight.begin(disk, now: start)
        let first = try #require(firstResult)
        #expect(!preflight.isVerified(disk))
        #expect(preflight.begin(disk, now: start) == nil)
        #expect(preflight.failed(first, matching: disk, detail: "temporary timeout", now: start) == true)
        let deadline = try #require(preflight.nextRetry)
        #expect(deadline == start + .seconds(1))
        preflight.updateCandidates([disk])  // An unrelated inventory refresh cannot bypass the delay.
        #expect(preflight.begin(disk, now: start + .milliseconds(999)) == nil)
        #expect(!preflight.isVerified(disk))
        let retryResult = preflight.begin(disk, now: deadline)
        let retry = try #require(retryResult)
        #expect(preflight.nextRetry == nil)
        #expect(preflight.succeeded(first, matching: disk) == false)
        #expect(preflight.succeeded(retry, matching: disk) == true)
        #expect(preflight.isVerified(disk))
        #expect(preflight.begin(disk, now: deadline) == nil)
        #expect(preflight.takeFailure() == nil)
    }

    @Test func persistentFailureStopsAfterThreeRetriesAndReportsOnce() throws {
        let disk = volume()
        var preflight = AutomaticMountPreflight()
        preflight.updateCandidates([disk])
        var now = start
        for seconds in [1, 2, 4] {
            let attemptResult = preflight.begin(disk, now: now)
            let attempt = try #require(attemptResult)
            #expect(preflight.failed(attempt, matching: disk, detail: "service unavailable", now: now) == true)
            let deadline = try #require(preflight.nextRetry)
            #expect(deadline == now + .seconds(seconds))
            #expect(preflight.takeFailure() == nil)
            now = deadline
        }
        let lastResult = preflight.begin(disk, now: now)
        let last = try #require(lastResult)
        #expect(preflight.failed(last, matching: disk, detail: "final timeout", now: now) == true)
        #expect(preflight.nextRetry == nil)
        #expect(!preflight.isVerified(disk))
        preflight.updateCandidates([disk])
        #expect(preflight.begin(disk, now: now + .seconds(60)) == nil)
        let failureResult = preflight.takeFailure()
        let failure = try #require(failureResult)
        #expect(failure.volume == disk)
        #expect(failure.detail == "final timeout")
        #expect(preflight.takeFailure() == nil)
        #expect(preflight.failureDetail(for: disk) == "final timeout")
        // Explicit re-enabling or a new connection starts a fresh budget.
        preflight.remove(disk.id)
        preflight.updateCandidates([disk])
        #expect(preflight.begin(disk, now: now) != nil)
    }

    @Test func waitingRetryDoesNotBlockOtherVolumes() throws {
        let first = volume(), second = volume(id: 11)
        var preflight = AutomaticMountPreflight()
        preflight.updateCandidates([first, second])
        let aResult = preflight.begin(first, now: start)
        let a = try #require(aResult)
        #expect(preflight.failed(a, matching: first, detail: "timeout", now: start) == true)
        let bResult = preflight.begin(second, now: start)
        let b = try #require(bResult)
        #expect(preflight.succeeded(b, matching: second) == true)
        #expect(preflight.isVerified(second))
        #expect(!preflight.isVerified(first))
        #expect(preflight.nextRetry == start + .seconds(1))
    }

    @Test func disconnectedOrExcludedVolumeDoesNotRetryAndLateReplyCannotVerifyIt() throws {
        let disk = volume()
        var preflight = AutomaticMountPreflight()
        preflight.updateCandidates([disk])
        let firstResult = preflight.begin(disk, now: start)
        let first = try #require(firstResult)
        #expect(preflight.failed(first, matching: disk, detail: "timeout", now: start) == true)
        preflight.updateCandidates([])
        #expect(preflight.nextRetry == nil)
        #expect(preflight.begin(disk, now: start + .seconds(10)) == nil)
        #expect(preflight.succeeded(first, matching: disk) == false)
        preflight.updateCandidates([disk])
        let newAttemptResult = preflight.begin(disk, now: start)
        let newAttempt = try #require(newAttemptResult)
        preflight.removeAll()  // Global disable, sleep or loss of dependencies.
        preflight.updateCandidates([disk])
        let afterResetResult = preflight.begin(disk, now: start)
        let afterReset = try #require(afterResetResult)
        #expect(preflight.succeeded(newAttempt, matching: disk) == false)
        #expect(preflight.failed(newAttempt, matching: disk, detail: "stale", now: start) == false)
        preflight.discard(newAttempt)
        #expect(preflight.succeeded(afterReset, matching: disk) == true)
    }

    @Test func safetyBlockStopsTheCurrentCheckWithoutSchedulingAnotherAttempt() throws {
        let disk = volume()
        var preflight = AutomaticMountPreflight()
        preflight.updateCandidates([disk])
        let result = preflight.begin(disk, now: start)
        let attempt = try #require(result)
        // A durable driver warning discards the check and removes the paused
        // volume from the eligible inventory, rather than treating it as a timeout.
        preflight.discard(attempt)
        preflight.updateCandidates([])
        #expect(preflight.nextRetry == nil)
        #expect(!preflight.isVerified(disk))
        #expect(preflight.succeeded(attempt, matching: disk) == false)
        #expect(preflight.takeFailure() == nil)
    }

    @Test func replacementWithSameConnectionCannotInheritVerificationOrRetryBudget() throws {
        let initial = volume(uuid: UUID())
        let replacements = [volume(device: 21, uuid: initial.volumeUUID),
                            volume(storage: 31, uuid: initial.volumeUUID), volume(uuid: UUID())]
        for replacement in replacements {
            var preflight = AutomaticMountPreflight()
            preflight.updateCandidates([initial])
            let staleResult = preflight.begin(initial, now: start)
            let stale = try #require(staleResult)
            preflight.updateCandidates([replacement])
            #expect(preflight.succeeded(stale, matching: replacement) == false)
            #expect(preflight.failed(stale, matching: replacement, detail: "stale", now: start) == false)
            preflight.discard(stale)
            let currentResult = preflight.begin(replacement, now: start)
            let current = try #require(currentResult)
            #expect(preflight.succeeded(current, matching: replacement) == true)
            #expect(preflight.isVerified(replacement))
            #expect(!preflight.isVerified(initial))
            preflight.updateCandidates([initial])
            #expect(!preflight.isVerified(initial))
        }
    }
}

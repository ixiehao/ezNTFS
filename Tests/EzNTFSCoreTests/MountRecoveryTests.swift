@testable import EzNTFSCore
import Foundation
import Testing

struct MountRecoveryTests {
    private let partition = "disk4s1"
    private let native = VolumeMount(path: "/Volumes/Fixture", kind: "ntfs", readOnly: true)

    @Test(arguments: [false, true])
    func waitsForBothMountRecordsAndRetriesExclusiveOpenWithoutUnmountingAgain(writeLock: Bool) throws {
        var observations = [volume(mount: native, arbitration: false),
                            volume(mount: native, arbitration: true),
                            volume(arbitration: true), volume(), volume()]
        var waits: [TimeInterval] = []
        var unmounts = 0
        var opens = 0
        try Mounting.mountAfterRelease(partition: partition, confirm: { observations.removeFirst() },
                                      unmount: { unmounts += 1 }, restore: { Issue.record("Unexpected restore") },
                                      wait: { waits.append($0) }) {
            opens += 1
            if opens == 1 {
                if writeLock {
                    throw EZError("Failed to write lock '/dev/\(partition)': Resource temporarily unavailable\nFailed to mount")
                }
                throw busy
            }
        }
        #expect(observations.isEmpty)
        #expect(unmounts == 1)
        #expect(opens == 2)
        #expect(waits == [0.25, 0.5, 1])
    }

    @Test func persistentArbitrationDisagreementNeverOpensTheDriver() throws {
        for observation in [volume(mount: native), volume(arbitration: true), volume(arbitration: nil)] {
            try expectFailure(Mounting.releasePendingMessage) {
                try Mounting.mountAfterRelease(partition: partition, confirm: { observation },
                                              unmount: { Issue.record("Unexpected unmount") },
                                              restore: { Issue.record("Unexpected restore") }, wait: { _ in },
                                              start: { Issue.record("Unexpected driver open") })
            }
        }
    }

    @Test func persistentExclusiveOpenRestoresOnceAndPreservesBothErrors() throws {
        var unmounts = 0
        var restores = 0
        var opens = 0
        do {
            try Mounting.mountAfterRelease(partition: partition,
                                          confirm: { unmounts == 0 ? volume(mount: native, arbitration: true) : volume() },
                                          unmount: { unmounts += 1 }, restore: {
                restores += 1
                throw EZError("Volume failed to mount")
            }, wait: { _ in }, start: {
                opens += 1
                throw busy
            })
            Issue.record("Busy disk was reported as mounted")
        } catch let error as EZError {
            #expect(error.message.hasPrefix(Mounting.releasePendingMessage))
            #expect(error.message.contains(busy.message))
            #expect(error.message.contains("Volume failed to mount"))
            #expect(Mounting.failureParts(error.message).recovery == .unconfirmed)
        }
        #expect(opens == 6)
        #expect(unmounts == 1)
        #expect(restores == 1)
    }

    @Test(arguments: [false, true])
    func verifiesReadOnlyRecoveryBeforeReportingIt(published: Bool) throws {
        var unmounted = false
        var restores = 0
        var waits: [TimeInterval] = []
        let failure = EZError("Operation not permitted\nDriver details")
        do {
            try Mounting.mountAfterRelease(partition: partition, confirm: {
                if !unmounted { return volume(mount: native, arbitration: true) }
                if restores > 0, published {
                    return volume(mount: native, arbitration: !waits.isEmpty)
                }
                return volume()
            }, unmount: { unmounted = true }, restore: { restores += 1 },
                                          wait: { waits.append($0) }, start: { throw failure })
            Issue.record("Read-only recovery was reported as a read-write mount")
        } catch let error as EZError {
            let parts = Mounting.failureParts(error.message)
            #expect(parts.cause == failure.message)
            #expect(parts.recovery == (published ? .readOnly : .unconfirmed))
        }
        #expect(restores == 1)
        #expect(waits == (published ? [0.25] : [0.25, 0.5, 1]))
    }

    @Test func acceptsAnAlreadyRestoredNativeReadOnlyMountWithoutMountingAgain() throws {
        var restored = false
        var unmounted = false
        let failure = EZError("Driver failed")
        do {
            try Mounting.mountAfterRelease(partition: partition, confirm: {
                (!unmounted || restored) ? volume(mount: native, arbitration: true) : volume()
            }, unmount: { unmounted = true }, restore: { Issue.record("Unexpected restore") },
                                          wait: { _ in Issue.record("Unexpected wait") }, start: {
                restored = true
                throw failure
            })
            Issue.record("Read-only recovery was reported as a read-write mount")
        } catch let error as EZError {
            #expect(Mounting.failureParts(error.message).recovery == .readOnly)
        }
    }

    @Test func retainsConfirmedDriverReadOnlyMountAndReportsStartupDetails() throws {
        var observations = [volume(mount: native, arbitration: true), volume()]
        let fallback = Mounting.DriverReadOnlyFallback(diagnostic: "Metadata kept in Windows cache, refused to mount.")
        do {
            try Mounting.mountAfterRelease(partition: partition,
                                          confirm: { observations.removeFirst() },
                                          unmount: {}, restore: { Issue.record("Unexpected restore") },
                                          wait: { _ in Issue.record("Unexpected wait") },
                                          start: { throw fallback })
            Issue.record("Driver read-only fallback was reported as a read-write mount")
        } catch {
            let parts = Mounting.failureParts(error.localizedDescription)
            #expect(parts.cause.hasPrefix(Mounting.driverReadOnlyMessage))
            #expect(parts.cause.contains(fallback.diagnostic))
            #expect(parts.recovery == .driverReadOnly)
        }
        #expect(observations.isEmpty)
    }

    @Test func disconnectDuringReadOnlyRecoveryStopsWaiting() throws {
        var unmounted = false
        var restores = 0
        let identityError = EZError("Device connection changed")
        let failure = EZError("Driver failed")
        do {
            try Mounting.mountAfterRelease(partition: partition, confirm: {
                if restores > 0 { throw identityError }
                return unmounted ? volume() : volume(mount: native, arbitration: true)
            }, unmount: { unmounted = true }, restore: { restores += 1 },
                                          wait: { _ in Issue.record("Unexpected wait") }, start: { throw failure })
            Issue.record("Disconnected disk was reported as mounted")
        } catch let error as EZError {
            #expect(Mounting.failureParts(error.message).recovery == .unconfirmed)
            #expect(error.message.contains(identityError.message))
        }
        #expect(restores == 1)
    }

    @Test func changedConnectionStopsRetryAndNeverRestoresOnReusedPartitionName() throws {
        var unmounted = false
        var changed = false
        let identityError = EZError("Device connection changed")
        try expectFailure(identityError.message) {
            try Mounting.mountAfterRelease(partition: partition, confirm: {
                if changed { throw identityError }
                return unmounted ? volume() : volume(mount: native, arbitration: true)
            }, unmount: { unmounted = true }, restore: { Issue.record("Unexpected restore") },
                                          wait: { _ in changed = true }, start: { throw busy })
        }
    }

    @Test func permissionFailureIsNotRetriedOrRestoredWhenInitiallyUnmounted() throws {
        let permission = EZError("Error opening '/dev/\(partition)': Operation not permitted")
        try expectFailure(permission.message) {
            try Mounting.mountAfterRelease(partition: partition, confirm: { volume() },
                                          unmount: { Issue.record("Unexpected unmount") },
                                          restore: { Issue.record("Unexpected restore") },
                                          wait: { _ in Issue.record("Unexpected retry") }, start: { throw permission })
        }
    }

    @Test func writeLockOnAnotherPartitionIsNotRetried() throws {
        let otherPartition = EZError("Failed to write lock '/dev/disk4s2': Resource temporarily unavailable")
        try expectFailure(otherPartition.message) {
            try Mounting.mountAfterRelease(partition: partition, confirm: { volume() },
                                          unmount: { Issue.record("Unexpected unmount") },
                                          restore: { Issue.record("Unexpected restore") },
                                          wait: { _ in Issue.record("Unexpected retry") }, start: { throw otherPartition })
        }
    }

    @Test func competingUnmountDoesNotGiveUsOwnershipOfReadOnlyRecovery() throws {
        var observations = [volume(mount: native, arbitration: true), volume()]
        let failure = EZError("Driver failed")
        try expectFailure(failure.message) {
            try Mounting.mountAfterRelease(partition: partition, confirm: { observations.removeFirst() },
                                          unmount: { throw EZError("\(partition) was already unmounted") },
                                          restore: { Issue.record("Unexpected restore") },
                                          wait: { _ in Issue.record("Unexpected retry") }, start: { throw failure })
        }
        #expect(observations.isEmpty)
    }

    private var busy: EZError { EZError("Error opening '/dev/\(partition)': Resource busy\nFailed to mount") }

    private func expectFailure(_ expected: String, operation: () throws -> Void) throws {
        do {
            try operation()
            Issue.record("Expected mount to fail")
        } catch let error as EZError {
            #expect(error.message == expected)
        }
    }

    private func volume(mount: VolumeMount? = nil, arbitration: Bool? = false) -> ExternalVolume {
        ExternalVolume(connection: 1, deviceConnection: 2,
                       fingerprint: DiskFingerprint(serial: "fixture", vendor: 1, product: 1,
                                                    partitionOffset: 0, partitionBytes: 1_048_576),
                       partition: partition, wholeDisk: "disk4", name: "Fixture", mount: mount,
                       fileSystemConfirmed: true, arbitrationMounted: arbitration)
    }
}

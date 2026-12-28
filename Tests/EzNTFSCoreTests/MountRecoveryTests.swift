@testable import EzNTFSCore
import Darwin
import Foundation
import Testing

struct MountRecoveryTests {
    private let partition = "disk4s1"
    private let native = VolumeMount(path: "/Volumes/Fixture", kind: "ntfs", readOnly: true)

    @Test func recognizesMontereyLiveFilesNTFSForTheNativeHandoff() throws {
        let record = try #require(VolumeMount.mountDevice(
            source: "ntfs://disk4s1/Backup Plus Drive", kind: "lifs"))
        #expect(record.partition == partition)
        #expect(record.kind == "ntfs")

        let mount = VolumeMount(path: "/Volumes/Backup Plus Drive", kind: record.kind, readOnly: true)
        var current = volume(mount: mount, arbitration: true)
        #expect(current.hasConfirmedNativeReadOnlyMount)
        var unmounts = 0
        var starts = 0
        try Mounting.mountAfterRelease(partition: record.partition, confirm: { current }, unmount: {
            #expect(current.hasConfirmedNativeReadOnlyMount)
            unmounts += 1
            current = volume()
        }, restore: { Issue.record("Unexpected recovery") }, wait: { _ in }) {
            #expect(current.hasReleasedMount)
            starts += 1
        }
        #expect(unmounts == 1)
        #expect(starts == 1)
        #expect(!volume(mount: VolumeMount(path: mount.path, kind: record.kind, readOnly: false),
                        arbitration: true).canMountReadWrite)
    }

    @Test func distinguishesLiveFilesNTFSFromOtherSources() {
        #expect(VolumeMount.mountDevice(source: "/dev/disk4s1", kind: "ntfs")?.partition == partition)
        #expect(VolumeMount.mountDevice(source: "/dev/rdisk4s1", kind: "macfuse")?.kind == "macfuse")
        #expect(VolumeMount.mountDevice(source: "ntfs://disk4s1/Backup", kind: "nfs") == nil)
        #expect(VolumeMount.mountDevice(source: "exfat://disk4s1/Backup", kind: "lifs") == nil)
        #expect(VolumeMount.mountDevice(source: "ntfs://disk4s1evil/Backup", kind: "lifs") == nil)
        #expect(VolumeMount.mountDevice(source: "ntfs://disk4s1", kind: "lifs") == nil)
        #expect(VolumeMount.mountDevice(source: "ntfs://otherhost/disk4s1/Backup", kind: "lifs") == nil)
        #expect(VolumeMount.mountDevice(source: "ntfs://disk4s1:0/Backup", kind: "lifs") == nil)
    }

    @Test func prefersTheActualMountPathToTheVolumeName() throws {
        let original = try Mounting.preferredMountPoint(original: "/Volumes/資料 1", volumeName: "資料")
        #expect(original.path == "/Volumes/資料 1")
        let unmounted = try Mounting.preferredMountPoint(original: nil, volumeName: "資料, 2026")
        #expect(unmounted.path == "/Volumes/資料, 2026")
    }

    @Test(arguments: ["/private/tmp/Fixture", "/Volumes/../Fixture", "/Volumes/Fixture/Child", "/Volumes/"])
    func rejectsPathsOutsideTheManagedVolumeDirectories(path: String) throws {
        do {
            _ = try Mounting.preferredMountPoint(original: path, volumeName: "Fixture")
            Issue.record("Unexpected accepted mount path")
        } catch {
            let failure = try #require(Mounting.mountPointFailure(in: error.localizedDescription))
            #expect(failure.path == String(reflecting: path))
            #expect(failure.code == EINVAL)
        }
    }

    @Test func retriesTheSamePathWhenTheOldMountDirectoryIsRemoved() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let preferred = root.appendingPathComponent("Fixture 1")
        try FileManager.default.createDirectory(at: preferred, withIntermediateDirectories: false)

        var waits: [TimeInterval] = []
        var identityChecks = 0
        try Mounting.createMountPoint(preferred, recheckReleased: {
            identityChecks += 1
        }) { delay in
            waits.append(delay)
            if waits.count == 4 { #expect(rmdir(preferred.path) == 0) }
        }
        #expect(waits == [0.1, 0.2, 0.4, 0.8])
        #expect(identityChecks == waits.count)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["Fixture 1"])
    }

    @Test func waitsForAnInitialNativeMountBeforeSwitchingAtTheOriginalPath() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let preferred = root.appendingPathComponent("Fixture")
        try FileManager.default.createDirectory(at: preferred, withIntermediateDirectories: false)
        var current = volume()
        var waits: [TimeInterval] = []
        var unmounts = 0
        var prepared = false

        try Mounting.mountAfterRelease(partition: partition, confirm: { current }, unmount: {
            #expect(current.hasConfirmedNativeReadOnlyMount)
            #expect(rmdir(preferred.path) == 0)
            unmounts += 1
            current = volume()
        }, restore: { Issue.record("Unexpected read-only recovery") }, wait: { _ in }) {
            try Mounting.createMountPoint(preferred, recheckReleased: {
                guard current.hasReleasedMount else { throw EZError(Mounting.releasePendingMessage) }
            }) { delay in
                waits.append(delay)
                current = volume(mount: native, arbitration: true)
            }
            prepared = true
        }

        #expect(waits == [0.1])
        #expect(unmounts == 1)
        #expect(prepared)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["Fixture"])
    }

    @Test func preservesAnOccupiedDirectoryAndReportsItsPathAfterReadOnlyRecovery() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let preferred = root.appendingPathComponent("Fixture 1")
        let sentinel = preferred.appendingPathComponent("keep.txt")
        let contents = Data("keep".utf8)
        try FileManager.default.createDirectory(at: preferred, withIntermediateDirectories: false)
        try contents.write(to: sentinel)

        var unmounted = false
        var restored = false
        var waits: [TimeInterval] = []
        do {
            try Mounting.mountAfterRelease(partition: partition, confirm: {
                (!unmounted || restored) ? volume(mount: native, arbitration: true) : volume()
            }, unmount: { unmounted = true }, restore: { restored = true }, wait: { _ in }) {
                try Mounting.createMountPoint(preferred, recheckReleased: {}) { waits.append($0) }
                Issue.record("Driver must not start on an occupied directory")
            }
            Issue.record("Occupied mount point was reported as writable")
        } catch {
            let parts = Mounting.failureParts(error.localizedDescription)
            let failure = try #require(Mounting.mountPointFailure(in: parts.cause))
            #expect(failure.path == String(reflecting: preferred.path))
            #expect(failure.code == EEXIST)
            #expect(failure.conflict == .directory)
            #expect(parts.recovery == .readOnly)
        }
        #expect(waits == [0.1, 0.2, 0.4, 0.8, 1.0])
        #expect(unmounted && restored)
        #expect(try Data(contentsOf: sentinel) == contents)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["Fixture 1"])

        let symlink = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: sentinel)
        for (path, kind) in [(sentinel, Mounting.MountPointConflict.existingItem), (symlink, .symbolicLink)] {
            do {
                try Mounting.createMountPoint(path, recheckReleased: {
                    Issue.record("Unexpected retry probe")
                }, wait: { _ in Issue.record("Unexpected wait for a file or symbolic link") })
                Issue.record("Occupied path was reported as created")
            } catch {
                let failure = try #require(Mounting.mountPointFailure(in: error.localizedDescription))
                #expect(failure.path == String(reflecting: path.path))
                #expect(failure.code == EEXIST)
                #expect(failure.conflict == kind)
            }
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: symlink.path) == sentinel.path)
        #expect(try Data(contentsOf: sentinel) == contents)
        #expect(try Mounting.mountPointConflict(at: "/") == .mountedVolume)
    }

    @Test(arguments: [EPERM, EACCES])
    func deniedDeviceAccessRetainsNativeReadOnlyMount(code: Int32) throws {
        let initial = volume(mount: native, arbitration: true)
        var observed = initial
        var probes = 0
        do {
            try Mounting.mountAfterRelease(partition: partition, confirm: { observed }, beforeUnmount: {
                try Mounting.checkDeviceAccessBeforeUnmount("/dev/\(partition)", openDevice: { source in
                    #expect(source == "/dev/\(partition)")
                    probes += 1
                    errno = code
                    return -1
                })
            }, unmount: { observed = volume() }, restore: { Issue.record("Unexpected restore") },
                                        wait: { _ in Issue.record("Unexpected retry") },
                                        start: { Issue.record("Unexpected driver start") })
            Issue.record("Permission denial was reported as writable")
        } catch {
            #expect(error.localizedDescription.contains(String(cString: strerror(code))))
        }
        #expect(probes == 1)
        #expect(observed == initial)
    }

    @Test func reportsNonTransientMountPointErrorsWithoutRetrying() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let preferred = root.appendingPathComponent("missing").appendingPathComponent("Fixture")
        do {
            try Mounting.createMountPoint(preferred, wait: { _ in Issue.record("Unexpected retry") })
            Issue.record("Missing parent was reported as writable")
        } catch {
            let failure = try #require(Mounting.mountPointFailure(in: error.localizedDescription))
            #expect(failure.path == String(reflecting: preferred.path))
            #expect(failure.code == ENOENT)
        }
    }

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

    @Test func confirmationTimeoutLeavesTheOriginalLaunchInPlace() throws {
        var current = volume(mount: native, arbitration: true)
        var launches = 0
        try expectFailure(Mounting.confirmationPendingMessage) {
            try Mounting.mountAfterRelease(partition: partition, confirm: { current }, unmount: {
                current = volume()
            }, restore: { Issue.record("Unexpected read-only restore") },
            wait: { _ in Issue.record("Unexpected mount restart") }, start: {
                launches += 1
                current = volume(mount: VolumeMount(path: native.path, kind: "macfuse", readOnly: false))
                throw EZError(Mounting.confirmationPendingMessage)
            })
        }
        #expect(launches == 1)
    }

    private var busy: EZError { EZError("Error opening '/dev/\(partition)': Resource busy\nFailed to mount") }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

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

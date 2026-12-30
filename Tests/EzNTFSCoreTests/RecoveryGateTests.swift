@testable import EzNTFSCore
import Darwin
import Foundation
import Testing

struct RecoveryGateTests {
    private let boot = UUID()
    private let uuid = UUID()

    private func volume(_ generation: UInt64, disk generationOfDisk: UInt64? = nil,
                        serial: String = "hardware-serial", uuid: UUID?,
                        offset: UInt64 = 1_048_576, bytes: UInt64 = 536_870_912,
                        readOnly: Bool = true) -> ExternalVolume {
        ExternalVolume(connection: generation, deviceConnection: generationOfDisk ?? generation + 10,
            fingerprint: DiskFingerprint(serial: serial, vendor: 1, product: 2,
                                         partitionOffset: offset, partitionBytes: bytes),
            partition: "disk99s1", wholeDisk: "disk99", name: "Fixture",
            mount: VolumeMount(path: "/unused", kind: readOnly ? "ntfs" : "macfuse", readOnly: readOnly),
            fileSystemConfirmed: true, arbitrationMounted: true, volumeUUID: uuid)
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ezntfs-recovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func expectBlocked<T>(_ message: String = Disks.pendingRecoveryMessage,
                                  _ operation: () throws -> T) {
        do {
            _ = try operation()
            Issue.record("Operation should have failed: \(message)")
        } catch {
            #expect((error as? EZError)?.message == message)
        }
    }

    @Test(arguments: [0, 1, 2])
    func reconnectAfterWriteErrorRetainsArmedRecord(_ run: Int) throws {
        try verifyReconnect(with: "echo 'EZNTFS/1 ERROR'", generation: UInt64(100 + run * 10))
    }

    @Test(arguments: [0, 1, 2])
    func reconnectAfterUnknownExitRetainsArmedRecord(_ run: Int) throws {
        try verifyReconnect(with: "exit 4", generation: UInt64(100 + run * 10))
    }

    private func verifyReconnect(with script: String, generation: UInt64) throws {
        try withDirectory { directory in
            let sessions = DriverSessions(directory: directory, boot: boot)
            let original = volume(generation, uuid: uuid)
            let child = try sessions.launch(original, uid: getuid(), path: "/unused") {
                let stored = try RecoveryGate(directory: directory, requireProtectedPath: false).snapshot().records
                #expect(stored.count == 1 && stored.first?.volumeUUID == uuid)
                return try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", "echo 'EZNTFS/1 READY'\n" + script])
            }
            #expect(throws: EZError.self) { try child.waitForCleanExit() }
            let pluggedBack = volume(generation + 1, uuid: uuid)
            let restarted = DriverSessions(directory: directory, boot: boot)
            let rebooted = DriverSessions(directory: directory, boot: UUID())
            for manager in [sessions, restarted, rebooted] {
                expectBlocked {
                    try manager.status(pluggedBack, uid: getuid())
                }
                expectBlocked {
                    try manager.launch(pluggedBack, uid: getuid(), path: "/unused") {
                        Issue.record("A writer was started for a volume pending recovery")
                        throw EZError("Unexpected launch")
                    }
                }
                expectBlocked {
                    try manager.eject(pluggedBack, uid: getuid(), mounts: {
                        Issue.record("Eject passed the recovery gate")
                        return [:]
                    }, unmount: { Issue.record("Unexpected unmount") }, ejectDisk: { Issue.record("Unexpected eject") })
                }
                try manager.status(volume(generation + 2, serial: "another-disk", uuid: UUID()), uid: getuid())
                let sibling = volume(generation + 3, disk: pluggedBack.deviceConnection, uuid: UUID(), offset: 134_217_728)
                expectBlocked {
                    try manager.eject(sibling, uid: getuid(), mounts: {
                        Issue.record("Whole disk eject would hide another partition's failed write")
                        return [:]
                    }, unmount: {}, ejectDisk: {})
                }
            }
            // Connection IDs can be reused after reboot. A durable record is
            // matched by volume identity even if that happens.
            expectBlocked { try rebooted.status(original, uid: getuid()) }
        }
    }

    @Test func cleanExitAndProvenUnopenedCanRetireArmedRecords() throws {
        try withDirectory { directory in
            let sessions = DriverSessions(directory: directory, boot: boot)
            let original = volume(1, uuid: uuid)
            expectBlocked("no process started") {
                try sessions.launch(original, uid: getuid(), path: "/unused") { throw EZError("no process started") }
            }
            try DriverSessions(directory: directory, boot: boot).status(volume(2, uuid: uuid), uid: getuid())
            let unopened = try sessions.launch(original, uid: getuid(), path: "/unused") {
                try DriverSupervisor(executable: "/bin/sh",
                                     arguments: ["-c", "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 UNOPENED'; exit 1"])
            }
            _ = try? unopened.waitForCleanExit()
            try sessions.unopened(original, process: unopened)
            try DriverSessions(directory: directory, boot: boot).status(volume(2, uuid: uuid), uid: getuid())
            let done = try sessions.launch(original, uid: getuid(), path: "/unused") {
                try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE'"])
            }
            try done.waitForCleanExit()
            var ejected = false
            try sessions.eject(original, uid: getuid(), mounts: { [:] }, unmount: {}, ejectDisk: { ejected = true })
            #expect(ejected)
            try DriverSessions(directory: directory, boot: boot).status(volume(2, uuid: uuid), uid: getuid())
        }
    }

    @Test func reviewedFailedSessionIsRetiredWithoutClearingUnreviewedSiblings() throws {
        try withDirectory { directory in
            let sessions = DriverSessions(directory: directory, boot: boot)
            let first = volume(1, uuid: uuid)
            let sibling = ExternalVolume(connection: 2, deviceConnection: first.deviceConnection,
                fingerprint: DiskFingerprint(serial: first.fingerprint.serial, vendor: first.fingerprint.vendor,
                    product: first.fingerprint.product, partitionOffset: 134_217_728, partitionBytes: 268_435_456),
                partition: "disk99s2", wholeDisk: first.wholeDisk, name: "Sibling", mount: nil,
                fileSystemConfirmed: true, volumeUUID: UUID())
            // Launch both before either writer reports failure.
            let stop = directory.appendingPathComponent("stop")
            var children: [DriverSupervisor] = []
            for target in [first, sibling] {
                children.append(try sessions.launch(target, uid: getuid(), path: "/unused") {
                    try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", """
                        echo 'EZNTFS/1 READY'
                        while [ ! -f "$1" ]; do sleep 0.02; done
                        echo 'EZNTFS/1 ERROR'
                        """, "driver", stop.path])
                })
            }
            defer { try? Data().write(to: stop); for child in children { _ = try? child.waitForCleanExit(timeout: 2) } }
            try Data().write(to: stop)
            for child in children { _ = try? child.waitForCleanExit(timeout: 2) }
            let reconnected = volume(3, uuid: uuid)
            let review = try sessions.beginVerification(reconnected, boot: boot, observedSerial: nil)
            try sessions.completeVerification(review, boot: boot, target: reconnected, observedSerial: nil, confirm: { $0 })
            let records = try RecoveryGate(directory: directory, requireProtectedPath: false).snapshot().records
            #expect(records.count == 1 && records[0].fingerprint == sibling.fingerprint)
            #expect(sessions.hasActiveSessions)
        }
    }

    @Test func legacyAndCorruptJournalCannotBecomeACleanSession() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            let legacy = directory.appendingPathComponent(".session-\(UUID().uuidString)-7")
            try Data().write(to: legacy)
            expectBlocked {
                try gate.check(volume(1, uuid: uuid), boot: boot, trusting: [])
            }
            try FileManager.default.removeItem(at: legacy)
            let corrupt = directory.appendingPathComponent(".recovery-v1-\(UUID().uuidString)")
            try Data("broken".utf8).write(to: corrupt)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: corrupt.path)
            expectBlocked {
                try gate.check(volume(1, uuid: uuid), boot: boot, trusting: [])
            }
        }
    }

    @Test func unmanagedWritableMountCannotPassStatus() throws {
        try withDirectory { directory in
            let sessions = DriverSessions(directory: directory, boot: boot)
            let native = volume(1, uuid: uuid)
            try sessions.status(native, uid: getuid())
            var mount = VolumeMount(path: "/unused", kind: "macfuse", readOnly: false)
            mount.fileSystemID = Data([1, 2, 3, 4])
            let unmanaged = ExternalVolume(connection: native.connection, deviceConnection: native.deviceConnection,
                fingerprint: native.fingerprint, partition: native.partition, wholeDisk: native.wholeDisk, name: native.name,
                mount: mount, fileSystemConfirmed: true, arbitrationMounted: true, volumeUUID: uuid)
            expectBlocked(Disks.ejectUnconfirmedMessage) { try sessions.status(unmanaged, uid: getuid()) }
        }
    }

    @Test(arguments: [false, true])
    func usbResetPreservesOnlyTheOriginalLiveStorageSession(hasBatchDeclaration: Bool) throws {
        try withDirectory { directory in
            let sessions = DriverSessions(directory: directory, boot: boot)
            var mount = VolumeMount(path: "/unused", kind: "macfuse", readOnly: false)
            mount.fileSystemID = Data([1, 2, 3, 4])
            let fingerprint = volume(1, uuid: uuid).fingerprint
            func attached(usb: UInt64, storage: UInt64, partition: UInt64 = 1,
                          mounted: VolumeMount? = nil) -> ExternalVolume {
                ExternalVolume(connection: partition, deviceConnection: usb, fingerprint: fingerprint,
                               partition: "disk99s1", wholeDisk: "disk99", name: "Fixture", mount: mounted ?? mount,
                               fileSystemConfirmed: true, volumeUUID: uuid, storageConnection: storage)
            }
            let original = attached(usb: 10, storage: 20)
            let reset = attached(usb: 11, storage: 20)
            let reconnect = attached(usb: 12, storage: 21, partition: 2)
            #expect(MountRequest(original).matches(reset))
            #expect(!MountRequest(original).matches(reconnect))
            #expect(!MountRequest(original).matches(attached(usb: 11, storage: 20, partition: 2)))

            let fail = directory.appendingPathComponent("fail")
            let ready = hasBatchDeclaration ? "EZNTFS/1 READY 536870912" : "EZNTFS/1 READY"
            let driver = try sessions.launch(original, uid: getuid(), path: mount.path) {
                try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", """
                    test "$EZNTFS_STATUS_BATCH_BYTES" = 1 || exit 3
                    echo '\(ready)'
                    for i in $(/usr/bin/jot 100); do
                        if [ -e "$1" ]; then echo 'EZNTFS/1 ERROR'; exit 1; fi
                        /bin/sleep 0.05
                    done
                    exit 2
                    """, "driver", fail.path], batchAllocation: true)
            }
            defer {
                if !driver.hasExited {
                    try? Data().write(to: fail)
                    try? driver.waitForCleanExit()
                }
            }
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            while !driver.isReady && ProcessInfo.processInfo.systemUptime < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            try sessions.bind(original, process: driver, mount: mount)
            #expect(try sessions.status(reset, uid: getuid()) == (hasBatchDeclaration ? 536_870_912 : VerifiedCopy.legacyBatchBytes))
            expectBlocked { try sessions.status(reconnect, uid: getuid()) }
            var differentMount = mount
            differentMount.fileSystemID = Data([5, 6, 7, 8])
            expectBlocked(Disks.ejectUnconfirmedMessage) {
                try sessions.status(attached(usb: 11, storage: 20, mounted: differentMount), uid: getuid())
            }

            try Data().write(to: fail)
            #expect(throws: EZError.self) { try driver.waitForCleanExit() }
            expectBlocked(Disks.ejectWriteFailureMessage) { try sessions.status(reset, uid: getuid()) }
            expectBlocked { try sessions.status(reconnect, uid: getuid()) }
        }
    }

    @Test func weakAndChangedHardwareCanBlockButCannotClearRecovery() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            _ = try writeLegacyRecoveryRecord(volume(1, serial: "connection:1", uuid: nil), boot: boot, in: directory)
            let reconnected = volume(2, serial: "connection:2", uuid: nil)
            expectBlocked {
                try gate.check(reconnected, boot: UUID(), trusting: [])
            }
            expectBlocked(Disks.recoveryHardwareUnknownMessage) {
                try gate.beginReview(reconnected, boot: UUID())
            }
            let sibling = volume(5, disk: reconnected.deviceConnection, serial: "connection:2", uuid: UUID(),
                                 offset: 134_217_728)
            let restarted = DriverSessions(directory: directory, boot: boot)
            expectBlocked {
                try restarted.eject(sibling, uid: getuid(), mounts: {
                    Issue.record("Unknown physical identity cannot confirm safe eject")
                    return [:]
                }, unmount: {}, ejectDisk: {})
            }
            let otherBoot = UUID()
            let trusted = try gate.arm(volume(3, uuid: uuid, bytes: 1_073_741_824), boot: boot)
            let moved = volume(4, serial: "different-bridge", uuid: uuid, bytes: 1_073_741_824)
            expectBlocked {
                try gate.check(moved, boot: otherBoot, trusting: [])
            }
            expectBlocked(Disks.recoveryIdentityMismatchMessage) {
                try gate.beginReview(moved, boot: otherBoot)
            }
            #expect(try gate.snapshot().records.contains(trusted))
        }
    }

    @Test func verificationBindsBootConnectionIdentityAndRecordVersion() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            let previous = volume(1, uuid: uuid)
            let current = volume(2, uuid: uuid)
            let original = try gate.arm(previous, boot: boot)
            expectBlocked { try gate.beginReview(previous, boot: boot) }
            let review = try gate.beginReview(current, boot: boot)
            expectBlocked {
                try gate.completeReview(review, boot: boot, target: current) { volume(3, uuid: uuid) }
            }
            expectBlocked(Disks.recoveryIdentityMismatchMessage) {
                try gate.completeReview(review, boot: boot, target: current) { volume(2, uuid: UUID()) }
            }
            expectBlocked {
                try gate.completeReview(review, boot: UUID(), target: current) { current }
            }
            expectBlocked("independent check failed") {
                try gate.completeReview(review, boot: boot, target: current) { throw EZError("independent check failed") }
            }
            #expect(try gate.snapshot().records == [original])
            let replacement = try gate.arm(previous, boot: boot)
            try gate.retire(original)
            expectBlocked {
                try gate.completeReview(review, boot: boot, target: current) { current }
            }
            #expect(try gate.snapshot().records == [replacement])
            let fresh = try gate.beginReview(current, boot: boot)
            try gate.completeReview(fresh, boot: boot, target: current) { current }
            try gate.check(current, boot: boot, trusting: [])
            let archived = directory.appendingPathComponent(".reviewed.recovery-v1-\(replacement.version.uuidString)")
            #expect(try JSONDecoder().decode(RecoveryGate.Record.self, from: Data(contentsOf: archived)) == replacement)
        }
    }

    @Test func uuidLessRecoveryRequiresBothStableHardwareAndHistoricalNTFSSerial() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            let before = volume(1, uuid: nil)
            let current = volume(2, uuid: nil)
            let original = try gate.arm(before, boot: boot, ntfsSerial: 1234)
            expectBlocked(Disks.recoverySerialUnreadableMessage) { try gate.beginReview(current, boot: boot) }
            expectBlocked(Disks.recoveryIdentityMismatchMessage) {
                try gate.beginReview(current, boot: boot, observedSerial: 4321)
            }
            expectBlocked(Disks.recoveryIdentityMismatchMessage) {
                try gate.beginReview(volume(3, serial: "different-disk", uuid: nil), boot: boot, observedSerial: 1234)
            }
            let review = try gate.beginReview(current, boot: boot, observedSerial: 1234)
            expectBlocked {
                try gate.completeReview(review, boot: boot, target: current, observedSerial: 1234) { volume(4, uuid: nil) }
            }
            #expect(try gate.snapshot().records == [original])
            try gate.completeReview(review, boot: boot, target: current, observedSerial: 1234) { current }
            #expect(try gate.snapshot().records.isEmpty)
        }
    }

    @Test(arguments: [nil, 0] as [UInt64?])
    func uuidLessLegacyRecordCanBeReviewedAfterReconnect(oldSerial: UInt64?) throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            let before = volume(1, uuid: nil)
            let current = volume(2, uuid: nil)
            let original = try writeLegacyRecoveryRecord(before, boot: boot, ntfsSerial: oldSerial, in: directory)
            expectBlocked { try gate.check(current, boot: boot, trusting: []) }
            expectBlocked { try gate.beginReview(before, boot: boot, observedSerial: 1234) }
            expectBlocked(Disks.recoverySerialUnreadableMessage) { try gate.beginReview(current, boot: boot) }
            expectBlocked(Disks.recoverySerialUnreadableMessage) { try gate.beginReview(current, boot: boot, observedSerial: 0) }
            expectBlocked(Disks.recoveryIdentityMismatchMessage) {
                try gate.beginReview(volume(2, serial: "different-bridge", uuid: nil), boot: boot, observedSerial: 1234)
            }
            expectBlocked {
                try gate.beginReview(volume(2, uuid: nil, offset: 2_097_152), boot: boot, observedSerial: 1234)
            }
            expectBlocked {
                try gate.beginReview(volume(2, uuid: nil, readOnly: false), boot: boot, observedSerial: 1234)
            }
            let review = try gate.beginReview(current, boot: boot, observedSerial: 1234)
            #expect(review.observedSerial == 1234)
            expectBlocked {
                try gate.completeReview(review, boot: boot, target: current, observedSerial: 4321) { current }
            }
            expectBlocked {
                try gate.completeReview(review, boot: boot, target: current, observedSerial: 1234) { volume(3, uuid: nil) }
            }
            #expect(try gate.snapshot().records == [original])
            try gate.completeReview(review, boot: boot, target: current, observedSerial: 1234) { current }
            try gate.check(current, boot: boot, trusting: [])
            let archived = directory.appendingPathComponent(".reviewed.recovery-v1-\(original.version.uuidString)")
            #expect(try JSONDecoder().decode(RecoveryGate.Record.self, from: Data(contentsOf: archived)) == original)
        }
    }

    @Test func legacyUUIDMustMatchWhenAvailable() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            let original = try writeLegacyRecoveryRecord(volume(1, uuid: uuid), boot: boot, in: directory)
            expectBlocked(Disks.recoveryIdentityMismatchMessage) {
                try gate.beginReview(volume(2, uuid: UUID()), boot: boot, observedSerial: 1234)
            }
            let current = volume(2, uuid: nil)
            let review = try gate.beginReview(current, boot: boot, observedSerial: 1234)
            try gate.completeReview(review, boot: boot, target: current, observedSerial: 1234) { current }
            #expect(try gate.snapshot().records.isEmpty)
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(".reviewed.recovery-v1-\(original.version.uuidString)").path))
        }
    }

    @Test func newRecordsRequireVolumeIdentityBeforeLaunchingWriter() throws {
        try withDirectory { directory in
            let gate = RecoveryGate(directory: directory, requireProtectedPath: false)
            let sessions = DriverSessions(directory: directory, boot: boot)
            let unidentified = volume(1, uuid: nil)
            for serial in [nil, 0] as [UInt64?] {
                expectBlocked(Disks.mountIdentityMissingMessage) {
                    try sessions.launch(unidentified, uid: getuid(), path: "/unused", ntfsSerial: serial) {
                        Issue.record("A writer was started without a volume identity")
                        throw EZError("Unexpected launch")
                    }
                }
                #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
            }
            let original = try gate.arm(volume(1, uuid: uuid), boot: boot)
            #expect(original.identityVersion == 1)
            expectBlocked(Disks.recoveryIdentityHistoryMissingMessage) {
                try gate.beginReview(volume(2, uuid: nil), boot: boot, observedSerial: 1234)
            }
            #expect(try gate.snapshot().records == [original])
        }
    }
}

// Serialize the historical format independently of the current Record encoder.
private struct LegacyRecoveryRecord: Encodable {
    let version: UUID
    let boot: UUID
    let deviceConnection: UInt64
    let storageConnection: UInt64?
    let connection: UInt64
    let fingerprint: DiskFingerprint
    let volumeUUID: UUID?
    let ntfsSerial: UInt64?
}

func writeLegacyRecoveryRecord(_ volume: ExternalVolume, boot: UUID, ntfsSerial: UInt64? = nil,
                               in directory: URL) throws -> RecoveryGate.Record {
    let record = LegacyRecoveryRecord(version: UUID(), boot: boot, deviceConnection: volume.deviceConnection,
                                      storageConnection: volume.storageConnection, connection: volume.connection,
                                      fingerprint: volume.fingerprint, volumeUUID: volume.volumeUUID, ntfsSerial: ntfsSerial)
    let data = try JSONEncoder().encode(record)
    let path = directory.appendingPathComponent(".recovery-v1-\(record.version.uuidString)")
    try data.write(to: path)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
    return try JSONDecoder().decode(RecoveryGate.Record.self, from: data)
}

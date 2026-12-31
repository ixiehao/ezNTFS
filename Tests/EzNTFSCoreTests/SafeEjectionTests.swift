@testable import EzNTFSCore
import Foundation
import Testing

struct SafeEjectionTests {
    private func volume(_ device: UInt64, storage: UInt64? = nil, partition: UInt64 = 1) -> ExternalVolume {
        ExternalVolume(connection: partition, deviceConnection: device,
                       fingerprint: DiskFingerprint(serial: "fixture", vendor: 0, product: 0,
                                                    partitionOffset: partition, partitionBytes: 1024),
                       partition: "disk99s\(partition)", wholeDisk: "disk99", name: "Fixture",
                       mount: nil, fileSystemConfirmed: true, storageConnection: storage)
    }

    @Test func confirmedEjectionPersistsForAnotherClientAndSurvivesRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = EjectionStore(directory: directory, protected: false)
        let cliTarget = volume(100, storage: 200)
        try service.eject(cliTarget, boot: "current", connected: { _ in true }) {}
        let secondClient = EjectionStore(directory: directory, protected: false)
        let saved = try secondClient.connections(boot: "current")
        #expect(saved == [100, 200])
        #expect(SafeEjection.contains(volume(100, storage: 200, partition: 2), in: saved))
        #expect(SafeEjection.contains(volume(101, storage: 200), in: saved))
        #expect(!SafeEjection.contains(volume(101, storage: 201), in: saved))
        #expect(throws: EZError.self) { try secondClient.requireMountAllowed(cliTarget, boot: "current") }
        #expect(throws: EZError.self) { try secondClient.requireMountAllowed(volume(101, storage: 200), boot: "current") }
        try secondClient.requireMountAllowed(volume(101, storage: 201), boot: "current")
        try secondClient.requireMountAllowed(cliTarget, boot: "next")
        #expect(try secondClient.connections(boot: "next").isEmpty)
        try service.eject(volume(300), boot: "current", connected: { $0 == 300 }) {}
        #expect(try secondClient.connections(boot: "current") == [300])
    }

    @Test func failedEjectionDoesNotPublishSuccessOrEraseOtherEjections() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EjectionStore(directory: directory, protected: false)
        try store.eject(volume(100), boot: "current", connected: { _ in true }) {}
        #expect(throws: EZError.self) {
            try store.eject(volume(200), boot: "current", connected: { _ in true }) {
                throw EZError(Disks.ejectBusyMessage)
            }
        }
        #expect(try store.connections(boot: "current") == [100])
    }
}

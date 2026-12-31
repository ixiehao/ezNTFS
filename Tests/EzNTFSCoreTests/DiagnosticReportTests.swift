@testable import EzNTFSCore
import Foundation
import Testing

struct DiagnosticReportTests {
    @Test func reportsStructuredStatusesWithoutPersonalDetails() {
        let sensitive = "PRIVATE_NAME_SERIAL_FILE_PATH"
        let ready = DependencyStatus.ready(path: "/Users/\(sensitive)", version: "5.5.0")
        let dependencies = DependencyReport(macFUSE: ready, ntfs3g: .unavailable(sensitive), service: .disabled)
        let environment = SystemEnvironmentReport(operatingSystem: .supported(current: "14", required: "14"),
                                                  macFUSE: ready, extensionApproval: .loaded(version: sensitive),
                                                  fullDiskAccess: .unavailable(sensitive))
        let mounts: [VolumeMount?] = [
            VolumeMount(path: sensitive, kind: "macfuse", readOnly: false),
            VolumeMount(path: sensitive, kind: "ntfs", readOnly: true),
            nil,
            VolumeMount(path: sensitive, kind: "other", readOnly: false),
        ]
        let volumes = mounts.enumerated().map { index, mount in
            ExternalVolume(connection: UInt64(index), deviceConnection: 1,
                           fingerprint: DiskFingerprint(serial: sensitive, vendor: 0, product: 0,
                                                        partitionOffset: 0, partitionBytes: 100),
                           partition: "disk99s\(index)", wholeDisk: "disk99", name: sensitive,
                           mount: mount, fileSystemConfirmed: true, volumeUUID: UUID())
        }
        let report = DiagnosticReport.render(version: "1.0.0", build: "52", dependencies: dependencies,
                                             environment: environment, disks: volumes, warningCount: 2, pausedCount: 1)
        #expect(report.contains("App version: 1.0.0 (build 52)"))
        #expect(report.contains("macFUSE: ready (5.5.0)"))
        #expect(report.contains("NTFS-3G: unavailable"))
        #expect(report.contains("Mount service: disabled"))
        #expect(report.contains("Full Disk Access: unavailable"))
        #expect(report.contains("macFUSE extension: loaded (unknown)"))
        #expect(report.contains("NTFS volumes: 4"))
        #expect(report.contains("Read-write (ezNTFS): 1"))
        #expect(report.contains("Read-only: 1"))
        #expect(report.contains("Unmounted: 1"))
        #expect(report.contains("Other writable driver: 1"))
        #expect(report.contains("Driver warnings: 2"))
        #expect(report.contains("Paused volumes: 1"))
        #expect(!report.contains(sensitive))
        #expect(!report.contains("disk99"))
        #expect(!report.contains("/Users/"))
    }

    @Test func distinguishesUnknownInventoryAndInProgressChecksFromEmptyInventory() {
        let pending = DiagnosticReport.render(version: nil, build: nil, dependencies: nil, environment: nil,
                                              disks: nil, checking: true)
        #expect(pending.contains("Environment check in progress: yes"))
        #expect(pending.contains("macFUSE: unknown"))
        #expect(pending.contains("NTFS volumes: unavailable"))
        #expect(pending.contains("Driver warnings: unknown"))
        let empty = DiagnosticReport.render(version: nil, build: nil, dependencies: nil, environment: nil, disks: [])
        #expect(empty.contains("NTFS volumes: 0"))
    }
}

import Darwin
@testable import EzNTFSCore
import Foundation
import Testing

struct SystemEnvironmentTests {
    @Test func systemVersionsCompareNumericallyAndFormat() {
        #expect(SystemVersion(14) > SystemVersion(13, 6, 9))
        #expect(SystemVersion(12, 7) == SystemVersion(12, 7, 0))
        #expect(SystemVersion(12, 7, 1) > SystemVersion(12, 7))
        let current = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 1)
        #expect(SystemVersion(current).description == "14.0.1")
        #expect(SystemVersion(14).description == "14.0")
        #if arch(arm64)
        #expect(SystemRequirement.minimumMacOS == SystemVersion(14))
        #else
        #expect(SystemRequirement.minimumMacOS == SystemVersion(12, 7))
        #endif
    }

    @Test func operatingSystemStatusUsesTheAdvertisedMinimum() {
        let current = SystemEnvironment.operatingSystemStatus(
            current: OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0),
            required: SystemVersion(14))
        #expect(current == .supported(current: "14.0", required: "14.0"))
        #expect(current.isSupported)

        let old = SystemEnvironment.operatingSystemStatus(
            current: OperatingSystemVersion(majorVersion: 13, minorVersion: 6, patchVersion: 9),
            required: SystemVersion(14))
        #expect(old == .unsupported(current: "13.6.9", required: "14.0"))
        #expect(!old.isSupported)

        let monterey = SystemEnvironment.operatingSystemStatus(
            current: OperatingSystemVersion(majorVersion: 12, minorVersion: 7, patchVersion: 0),
            required: SystemVersion(12, 7))
        #expect(monterey == .supported(current: "12.7", required: "12.7"))
        let older = SystemEnvironment.operatingSystemStatus(
            current: OperatingSystemVersion(majorVersion: 12, minorVersion: 6, patchVersion: 8),
            required: SystemVersion(12, 7))
        #expect(older == .unsupported(current: "12.6.8", required: "12.7"))
    }

    @Test func loadedKernelExtensionOutputReportsTheInstalledVersion() {
        let loaded = """
        No variant specified, falling back to release
        Index Refs Address            Size       Wired      Name (Version) UUID <Linked Against>
          256    0 0                  0x164f9    0x164f9    io.macfuse.filesystems.macfuse.25 (5.5.0) BA92101A-17BB-37EB-B5AF-B3FD64CE1790 <9 7 6 5 3>
        """
        #expect(MacFUSEExtension.parseLoadedKernelExtensions(loaded) == .loaded(version: "5.5.0"))
        let withoutFUSE = """
        Index Refs Address            Size       Wired      Name (Version) UUID <Linked Against>
            3  211 0                  0          0          com.apple.kpi.bsd (27.3.0) 4DF50EBC-84B7-3EF9-8530-5FB04B376D31 <>
        """
        #expect(MacFUSEExtension.parseLoadedKernelExtensions(withoutFUSE) == .notLoaded)
        #expect(MacFUSEExtension.parseLoadedKernelExtensions("") == .notLoaded)
    }

    @Test func kernelExtensionIdentifierRejectsSimilarNames() {
        #expect(MacFUSEExtension.isKernelExtensionIdentifier("io.macfuse.filesystems.macfuse"))
        #expect(MacFUSEExtension.isKernelExtensionIdentifier("io.macfuse.filesystems.macfuse.27"))
        #expect(!MacFUSEExtension.isKernelExtensionIdentifier("io.macfuse.filesystems.macfuse.other"))
        #expect(!MacFUSEExtension.isKernelExtensionIdentifier("io.macfuse.filesystems.macfuse.25.1"))
        #expect(!MacFUSEExtension.isKernelExtensionIdentifier("com.apple.filesystems.macfuse"))
    }

    @Test func systemExtensionStatesMapToLoadedOrApproval() {
        let header = """
        2 extension(s)
        --- com.apple.system_extension.driver_extension
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        """
        let enabled = header + "\n* * 3T5GSNBU6W io.macfuse.filesystems.macfuse (5.5.0) macFUSE [activated enabled]"
        #expect(MacFUSEExtension.parseSystemExtensions(enabled) == .loaded(version: "5.5.0"))
        let waiting = header + "\n* * 3T5GSNBU6W io.macfuse.filesystems.macfuse (5.5.0) macFUSE [activated waiting for user]"
        #expect(MacFUSEExtension.parseSystemExtensions(waiting) == .awaitingApproval)
        let terminated = header
            + "\n* * 3T5GSNBU6W io.macfuse.filesystems.macfuse (5.5.0) macFUSE [terminated waiting to uninstall on reboot]"
        #expect(MacFUSEExtension.parseSystemExtensions(terminated) == .notLoaded)
        let unrelated = header + "\n* * ABCD123456 com.example.driver (1.0) Sample Driver [activated enabled]"
        #expect(MacFUSEExtension.parseSystemExtensions(unrelated) == nil)
        #expect(MacFUSEExtension.parseSystemExtensions("0 extension(s)") == nil)
        let mixed = waiting + "\n* * 3T5GSNBU6W io.macfuse.filesystems.macfuse (5.5.0) macFUSE [activated enabled]"
        #expect(MacFUSEExtension.parseSystemExtensions(mixed) == .loaded(version: "5.5.0"))
    }

    @Test func environmentReportKeepsFailedProbesWithoutThrowing() {
        let report = SystemEnvironment.inspect(
            macFUSE: .unavailable("hash mismatch"),
            currentVersion: OperatingSystemVersion(majorVersion: 13, minorVersion: 6, patchVersion: 1),
            requiredVersion: SystemVersion(14),
            extensionProbe: { .unavailable("kmutil timed out") },
            accessProbe: { .unavailable("mount service did not answer") })
        #expect(report.operatingSystem == .unsupported(current: "13.6.1", required: "14.0"))
        #expect(report.macFUSE == .unavailable("hash mismatch"))
        #expect(report.extensionApproval == .unavailable("kmutil timed out"))
        #expect(report.fullDiskAccess == .unavailable("mount service did not answer"))
    }

    @Test func recheckingReadsFreshProbeResults() {
        var checks = 0
        func environment() -> SystemEnvironmentReport {
            checks += 1
            let resolved = checks > 1
            return SystemEnvironment.inspect(
                macFUSE: .ready(path: "/fixture", version: "5.5.0"),
                currentVersion: OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0),
                requiredVersion: SystemVersion(14),
                extensionProbe: { resolved ? .loaded(version: "5.5.0") : .notLoaded },
                accessProbe: { resolved ? .granted : .denied })
        }
        let before = environment()
        #expect(before.operatingSystem == .supported(current: "15.0", required: "14.0"))
        #expect(before.extensionApproval == .notLoaded)
        #expect(before.fullDiskAccess == .denied)
        let after = environment()
        #expect(after.extensionApproval == .loaded(version: "5.5.0"))
        #expect(after.fullDiskAccess == .granted)
        #expect(before != after)
    }

    @Test func pendingMountsResumeOnlyAfterTheirPrerequisiteChanges() {
        let ready = DependencyStatus.ready(path: "/fixture", version: "1")
        let installed = DependencyReport(macFUSE: ready, ntfs3g: ready, service: ready)
        let incomplete = DependencyReport(macFUSE: ready, ntfs3g: ready, service: .missing)
        func environment(_ extensionStatus: MacFUSEExtensionStatus, _ access: FullDiskAccessStatus) -> SystemEnvironmentReport {
            SystemEnvironmentReport(operatingSystem: .supported(current: "15.0", required: "14.0"), macFUSE: ready,
                                    extensionApproval: extensionStatus, fullDiskAccess: access)
        }
        let before = environment(.awaitingApproval, .denied)
        let after = environment(.loaded(version: "1"), .granted)
        #expect(!MountWaitReason.components.canResume(dependencies: incomplete, environment: after, competingAppRunning: false))
        #expect(MountWaitReason.components.canResume(dependencies: installed, environment: before, competingAppRunning: false))
        #expect(!MountWaitReason.diskAccess.canResume(dependencies: installed, environment: before, competingAppRunning: false))
        #expect(MountWaitReason.diskAccess.canResume(dependencies: installed, environment: after, competingAppRunning: false))
        #expect(!MountWaitReason.extensionApproval.canResume(dependencies: installed, environment: before, competingAppRunning: false))
        #expect(MountWaitReason.extensionApproval.canResume(dependencies: installed, environment: after, competingAppRunning: false))
        #expect(!MountWaitReason.competingApp.canResume(dependencies: installed, environment: after, competingAppRunning: true))
        #expect(MountWaitReason.competingApp.canResume(dependencies: installed, environment: after, competingAppRunning: false))
        #expect(MountWaitReason.unconfirmedDiskAccess.afterAccessCheck(.granted) == nil)
        #expect(MountWaitReason.unconfirmedDiskAccess.afterAccessCheck(.denied) == .diskAccess)
        #expect(MountWaitReason.unconfirmedExtensionApproval.afterExtensionCheck(.loaded(version: nil)) == nil)
        #expect(MountWaitReason.unconfirmedExtensionApproval.afterExtensionCheck(.notLoaded) == .extensionApproval)
        #expect(!MountWaitReason.unconfirmedExtensionApproval.canResume(dependencies: installed, environment: after, competingAppRunning: false))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_TEST_LIVE_ENVIRONMENT"] == "1"))
    func liveEnvironmentProbeReportsLocalState() {
        let extensionStatus = MacFUSEExtension.inspect()
        let access = FullDiskAccessProbe.probe()
        let serviceAccess = MountServiceClient.fullDiskAccess()
        print("Live environment check: extension=\(extensionStatus), fullDiskAccess=\(access), service=\(serviceAccess)")
        if case .unavailable(let detail) = extensionStatus {
            Issue.record("Could not inspect the local macFUSE extension: \(detail)")
        }
        if case .unavailable(let detail) = access {
            Issue.record("Could not probe the local TCC database: \(detail)")
        }
        _ = serviceAccess
    }

    @Test func fullDiskAccessRepliesMapToGrantedDeniedOrUnavailable() {
        #expect(FullDiskAccessProbe.classify(nil) == .granted)
        #expect(FullDiskAccessProbe.classify(FullDiskAccessProbe.deniedToken) == .denied)
        let timeout = "mount service did not answer"
        #expect(FullDiskAccessProbe.classify(timeout) == .unavailable(timeout))
    }

    @Test func fullDiskAccessProbeClassifiesFileAccessErrors() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ezntfs-access-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let readable = directory.appendingPathComponent("readable")
        try Data("fixture".utf8).write(to: readable)
        #expect(FullDiskAccessProbe.probe(paths: [readable.path]) == .granted)

        let missing = directory.appendingPathComponent("missing").path
        guard case .unavailable(let detail) = FullDiskAccessProbe.probe(paths: [missing]) else {
            Issue.record("A missing protected path should be unavailable")
            return
        }
        #expect(detail.contains("missing"))
        guard case .unavailable = FullDiskAccessProbe.probe(paths: []) else {
            Issue.record("No probe paths should be unavailable")
            return
        }

        guard geteuid() != 0 else { return }
        let protected = directory.appendingPathComponent("protected")
        try Data("fixture".utf8).write(to: protected)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: protected.path)
        #expect(FullDiskAccessProbe.probe(paths: [protected.path]) == .denied)
        #expect(FullDiskAccessProbe.probe(paths: [missing, protected.path]) == .denied)
        #expect(FullDiskAccessProbe.probe(paths: [missing, readable.path]) == .granted)
    }
}

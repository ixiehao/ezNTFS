import Foundation

/// A shareable snapshot built exclusively from structured status fields. Raw errors,
/// mount paths, disk identifiers, file names, and preferences never enter the report.
public enum DiagnosticReport {
    public static func render(version: String?, build: String?,
                              dependencies: DependencyReport?, environment: SystemEnvironmentReport?,
                              disks: [ExternalVolume]?, warningCount: Int? = nil,
                              pausedCount: Int? = nil, checking: Bool = false) -> String {
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        let os = SystemVersion(ProcessInfo.processInfo.operatingSystemVersion)
        var lines = ["ezNTFS diagnostic report (1)",
                     "App version: \(numericVersion(version)) (build \(numericVersion(build)))",
                     "macOS: \(os)", "App architecture: \(architecture)",
                     "Required macOS: \(SystemRequirement.minimumMacOS)",
                     "Required macFUSE: \(MacFUSEInstaller.version)",
                     "Environment check in progress: \(checking ? "yes" : "no")",
                     "macFUSE: \(dependency(dependencies?.macFUSE))",
                     "NTFS-3G: \(dependency(dependencies?.ntfs3g))",
                     "Mount service: \(dependency(dependencies?.service, includeVersion: false))",
                     "macFUSE extension: \(extensionStatus(environment?.extensionApproval))",
                     "Full Disk Access: \(access(environment?.fullDiskAccess))"]
        if let disks {
            let writable = disks.filter(\.isWritable).count
            let readOnly = disks.filter { $0.mount?.readOnly == true }.count
            let unmounted = disks.filter { $0.mount == nil }.count
            lines += ["NTFS volumes: \(disks.count)", "  Read-write (ezNTFS): \(writable)",
                      "  Read-only: \(readOnly)", "  Unmounted: \(unmounted)",
                      "  Other writable driver: \(disks.count - writable - readOnly - unmounted)"]
        } else {
            lines.append("NTFS volumes: unavailable")
        }
        lines.append("Driver warnings: \(warningCount.map(String.init) ?? "unknown")")
        lines.append("Paused volumes: \(pausedCount.map(String.init) ?? "unknown")")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func numericVersion(_ version: String?) -> String {
        guard let version, version.range(of: #"\A[0-9]{1,10}(?:\.[0-9]{1,10}){0,3}\z"#,
                                        options: .regularExpression) != nil else { return "unknown" }
        return version
    }

    private static func dependency(_ status: DependencyStatus?, includeVersion: Bool = true) -> String {
        switch status {
        case .missing: return "missing"
        case .disabled: return "disabled"
        case .unavailable: return "unavailable"
        case .ready(_, let version): return includeVersion ? "ready (\(numericVersion(version)))" : "ready"
        case nil: return "unknown"
        }
    }

    private static func extensionStatus(_ status: MacFUSEExtensionStatus?) -> String {
        switch status {
        case .loaded(let version): return "loaded (\(numericVersion(version)))"
        case .awaitingApproval: return "awaiting approval"
        case .notLoaded: return "not loaded"
        case .unavailable: return "unavailable"
        case nil: return "unknown"
        }
    }

    private static func access(_ status: FullDiskAccessStatus?) -> String {
        switch status {
        case .granted: return "granted"
        case .denied: return "denied"
        case .unavailable: return "unavailable"
        case nil: return "unknown"
        }
    }
}

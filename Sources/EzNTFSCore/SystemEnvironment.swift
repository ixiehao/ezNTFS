import Darwin
import Foundation

public struct SystemVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init(_ version: OperatingSystemVersion) {
        self.init(version.majorVersion, version.minorVersion, version.patchVersion)
    }

    public var description: String {
        patch > 0 ? "\(major).\(minor).\(patch)" : "\(major).\(minor)"
    }

    public static func < (lhs: SystemVersion, rhs: SystemVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

public enum SystemRequirement {
    /// Officially supported minimums: Apple silicon macOS 14 or later, Intel macOS 12.7 Monterey or later.
    public static var minimumMacOS: SystemVersion {
        #if arch(arm64)
        SystemVersion(14)
        #else
        SystemVersion(12, 7)
        #endif
    }
}

public enum OperatingSystemStatus: Equatable, Sendable {
    case supported(current: String, required: String)
    case unsupported(current: String, required: String)

    public var isSupported: Bool {
        if case .supported = self { return true }
        return false
    }
}

public enum MacFUSEExtensionStatus: Equatable, Sendable {
    case loaded(version: String?)
    case awaitingApproval
    case notLoaded
    case unavailable(String)
}

public enum FullDiskAccessStatus: Equatable, Sendable {
    case granted
    case denied
    case unavailable(String)
}

public struct SystemEnvironmentReport: Equatable, Sendable {
    public let operatingSystem: OperatingSystemStatus
    public let macFUSE: DependencyStatus
    public let extensionApproval: MacFUSEExtensionStatus
    public let fullDiskAccess: FullDiskAccessStatus

    public init(operatingSystem: OperatingSystemStatus, macFUSE: DependencyStatus,
                extensionApproval: MacFUSEExtensionStatus, fullDiskAccess: FullDiskAccessStatus) {
        self.operatingSystem = operatingSystem
        self.macFUSE = macFUSE
        self.extensionApproval = extensionApproval
        self.fullDiskAccess = fullDiskAccess
    }
}

/// A mount request that can be resumed after a known prerequisite changes.
public enum MountWaitReason: Equatable, Sendable {
    case components
    case diskAccess
    case unconfirmedDiskAccess
    case extensionApproval
    case unconfirmedExtensionApproval
    case competingApp

    public var isConfirmed: Bool {
        self != .unconfirmedDiskAccess && self != .unconfirmedExtensionApproval
    }

    public func afterAccessCheck(_ access: FullDiskAccessStatus) -> Self? {
        guard self == .unconfirmedDiskAccess else { return self }
        switch access {
        case .denied: return .diskAccess
        case .granted: return nil
        case .unavailable: return self
        }
    }

    public func afterExtensionCheck(_ status: MacFUSEExtensionStatus) -> Self? {
        guard self == .unconfirmedExtensionApproval else { return self }
        switch status {
        case .awaitingApproval, .notLoaded: return .extensionApproval
        case .loaded: return nil
        case .unavailable: return self
        }
    }

    public func canResume(dependencies: DependencyReport?, environment: SystemEnvironmentReport?,
                          competingAppRunning: Bool) -> Bool {
        guard dependencies?.canMountReadWrite == true, environment?.operatingSystem.isSupported != false else { return false }
        switch self {
        case .components: return true
        case .diskAccess: return environment?.fullDiskAccess == .granted
        case .unconfirmedDiskAccess, .unconfirmedExtensionApproval: return false
        case .extensionApproval:
            if case .loaded = environment?.extensionApproval { return true }
            return false
        case .competingApp: return !competingAppRunning
        }
    }
}

public enum SystemEnvironment {
    public static func operatingSystemStatus(current: OperatingSystemVersion,
                                             required: SystemVersion) -> OperatingSystemStatus {
        let version = SystemVersion(current)
        if version >= required {
            return .supported(current: version.description, required: required.description)
        }
        return .unsupported(current: version.description, required: required.description)
    }

    public static func inspect(
        macFUSE: DependencyStatus,
        currentVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        requiredVersion: SystemVersion = SystemRequirement.minimumMacOS,
        extensionProbe: () -> MacFUSEExtensionStatus = MacFUSEExtension.inspect,
        accessProbe: () -> FullDiskAccessStatus = { MountServiceClient.fullDiskAccess() }
    ) -> SystemEnvironmentReport {
        SystemEnvironmentReport(
            operatingSystem: operatingSystemStatus(current: currentVersion, required: requiredVersion),
            macFUSE: macFUSE,
            extensionApproval: extensionProbe(),
            fullDiskAccess: accessProbe()
        )
    }
}

public enum MacFUSEExtension {
    static let kernelExtensionIdentifier = "io.macfuse.filesystems.macfuse"
    static let systemExtensionsTool = "/usr/bin/systemextensionsctl"
    static let kernelExtensionsTool = "/usr/bin/kmutil"

    public static func inspect() -> MacFUSEExtensionStatus {
        if let status = inspectSystemExtensions() { return status }
        do {
            let output = try Tool.run(kernelExtensionsTool, ["showloaded"], queryTimeout: 5)
            return parseLoadedKernelExtensions(String(decoding: output, as: UTF8.self))
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }

    /// Returns nil when no macFUSE system extension is registered, so the kernel extension probe can run.
    private static func inspectSystemExtensions() -> MacFUSEExtensionStatus? {
        guard let output = try? Tool.run(systemExtensionsTool, ["list"], queryTimeout: 5) else { return nil }
        return parseSystemExtensions(String(decoding: output, as: UTF8.self))
    }

    static func parseSystemExtensions(_ output: String) -> MacFUSEExtensionStatus? {
        var registered = false
        var loaded = false
        var awaitingApproval = false
        var version: String?
        for line in output.split(whereSeparator: \.isNewline) {
            let text = String(line)
            let lower = text.lowercased()
            guard lower.contains("macfuse"), text.contains("[") else { continue }
            registered = true
            if lower.contains("activated enabled") {
                loaded = true
                if version == nil { version = versionInParentheses(text) }
            } else if lower.contains("waiting for user") {
                awaitingApproval = true
            } else if lower.contains("[activated") {
                // Active states such as waiting to uninstall on reboot still have the extension loaded now.
                loaded = true
                if version == nil { version = versionInParentheses(text) }
            }
        }
        guard registered else { return nil }
        if loaded { return .loaded(version: version) }
        return awaitingApproval ? .awaitingApproval : .notLoaded
    }

    static func parseLoadedKernelExtensions(_ output: String) -> MacFUSEExtensionStatus {
        for line in output.split(whereSeparator: \.isNewline) {
            let tokens = line.split(whereSeparator: \.isWhitespace)
            guard let index = tokens.firstIndex(where: { isKernelExtensionIdentifier(String($0)) }) else { continue }
            let rest = tokens[index...].joined(separator: " ")
            return .loaded(version: versionInParentheses(rest))
        }
        return .notLoaded
    }

    static func isKernelExtensionIdentifier(_ token: String) -> Bool {
        token == kernelExtensionIdentifier
            || token.range(of: #"^io\.macfuse\.filesystems\.macfuse\.\d+$"#,
                           options: .regularExpression) != nil
    }

    private static func versionInParentheses(_ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\((\d+(?:\.\d+)+)\)"#) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let versionRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[versionRange])
    }
}

public enum FullDiskAccessProbe {
    /// The mount service reports this sentinel when TCC refuses a protected path.
    public static let deniedToken = "ezntfs.full-disk-access-denied"
    public static let protectedPaths = ["/Library/Application Support/com.apple.TCC/TCC.db"]

    public static func probe(paths: [String] = protectedPaths) -> FullDiskAccessStatus {
        guard !paths.isEmpty else { return .unavailable("没有可检测的系统保护路径。") }
        var denied = false
        var failures: [String] = []
        for path in paths {
            let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
            if descriptor >= 0 {
                close(descriptor)
                return .granted
            }
            let code = errno
            if code == EACCES || code == EPERM {
                denied = true
            } else {
                failures.append("\(path): \(String(cString: strerror(code)))")
            }
        }
        return denied ? .denied : .unavailable(failures.joined(separator: "; "))
    }

    public static func classify(_ reply: String?) -> FullDiskAccessStatus {
        guard let reply else { return .granted }
        return reply == deniedToken ? .denied : .unavailable(reply)
    }
}

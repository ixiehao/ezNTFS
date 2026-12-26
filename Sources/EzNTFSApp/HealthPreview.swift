import Foundation

/// Named states for previewing and snapshotting the environment check without changing system state.
enum HealthScenario: String, CaseIterable {
    case ready
    case firstInstall
    case installComponents
    case upgrade
    case readyToOpen
    case extensionApproval
    case extensionNotLoaded
    case extensionUnknown
    case fullDiskAccess
    case fullDiskAccessUnknown
    case driverRepair
    case serviceDisabled
    case serviceUnavailable
    case awaitingService
    case downloading
    case awaitingFuse
    case awaitingInstaller
    case installIncomplete
    case diskBusy
    case downloadError
    case mainInstallerMissing
    case osUnsupported
    case wrongArchitecture
    case checking

    var opensInSetup: Bool {
        switch self {
        case .firstInstall, .installComponents, .upgrade, .readyToOpen, .awaitingFuse,
             .awaitingInstaller, .installIncomplete, .wrongArchitecture:
            return true
        default:
            return false
        }
    }
}

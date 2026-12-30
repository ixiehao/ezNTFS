import EzNTFSCore
import SwiftUI

/// Visual tone shared by the environment summary, checklist rows, and process panels.
enum HealthTone: Equatable {
    case ready
    case attention
    case problem
    case accent
    case neutral
}

/// A single checklist row: name, one-line purpose, plain status, and (when needed) the next step.
struct HealthRow: Equatable {
    enum Link: Equatable {
        case fullDiskAccessGuide
        case macFUSEWebsite
    }

    enum Icon: Equatable {
        case checked
        case error
        case pending
    }

    let identifier: String
    let title: String
    let purpose: String
    let pill: String
    let tone: HealthTone
    let icon: Icon
    let step: String?
    let link: Link?
    let detail: String?
    let isChecking: Bool
}

struct HealthHero: Equatable {
    let tone: HealthTone
    let icon: HealthRow.Icon
    let spinner: Bool
    let title: String
    let detail: String
}

struct HealthPanel: Equatable {
    enum Link: Equatable {
        case macFUSEWebsite
        case releasePage
        case extensionApproval
    }

    let identifier: String
    let tone: HealthTone
    let icon: HealthRow.Icon
    let spinner: Bool
    let title: String
    let body: String
    let links: [Link]
}

enum HealthPrimaryKind: Equatable {
    case installFuse
    case installComponents
    case repairDriver
    case enableService
    case reopenService
    case retryInstall
    case waiting
    case preparing
    case openPrivacy
    case openFullDiskAccess
    case checkAgain
    case softwareUpdate
    case openReleasePage
    case openInstalledApp
}

struct HealthPrimary: Equatable {
    let kind: HealthPrimaryKind
    let label: String
    let enabled: Bool
    let disabledHint: String?
}

/// Derives everything the environment sheet shows from `AppModel` so the view stays declarative
/// and every state has a single summary, a single primary action, and at most one process panel.
@MainActor
struct HealthPresentation {
    let hero: HealthHero
    let rows: [HealthRow]
    let panel: HealthPanel?
    let primary: HealthPrimary?
    let footnote: String?
    let showChecklist: Bool
    let showSkeleton: Bool
    let showOpenInstalled: Bool
    let checking: Bool
    let setup: Bool

    private enum Stage: Equatable {
        case wrongArchitecture
        case checkingFirst
        case osUnsupported(String, String)
        case diskBlocked(String)
        case installIncomplete
        case downloadFailed
        case installerMissing
        case quitToInstall
        case downloading(String)
        case waitingInstaller(String)
        case awaitingService
        case preparing
        case extensionBlocked
        case step(DependencyInstallStep)
        case extensionUnknown
        case fullDiskAccessDenied
        case fullDiskAccessUnknown
        case readySetup
        case ready
    }

    init(model: AppModel) {
        let language = model.language
        let setup = model.setup
        let checking = model.checkingDependencies
        let preparing = model.preparingDependency
        let report = model.dependencyReport
        let environment = model.systemReport
        let notice = model.dependencyNotice
        let noticeKey = notice?.key
        let step = model.dependencyStep
        let hasApp = model.hasInstalledApp
        let needsMain = model.needsMainInstall
        let archOK = model.setupArchitectureMatches

        self.setup = setup
        self.checking = checking

        func unsupportedOS() -> (String, String)? {
            guard let environment, case .unsupported(let current, let required) = environment.operatingSystem else {
                return nil
            }
            return (current, required)
        }

        let extensionNeedsPermission: Bool = {
            guard let environment, environment.macFUSE.path != nil else { return false }
            switch environment.extensionApproval {
            case .awaitingApproval, .notLoaded: return true
            default: return false
            }
        }()

        let stage: Stage
        if !archOK || noticeKey == "setup.wrongArchitecture" {
            stage = .wrongArchitecture
        } else if report == nil {
            stage = .checkingFirst
        } else if let (current, required) = unsupportedOS() {
            stage = .osUnsupported(current, required)
        } else if noticeKey == "health.repairBusy" || noticeKey == "health.repairUnknown" {
            stage = .diskBlocked(noticeKey ?? "")
        } else if noticeKey == "health.installIncomplete" {
            stage = .installIncomplete
        } else if noticeKey == "health.mainInstallerMissing" || noticeKey == "health.installerError" {
            stage = .installerMissing
        } else if noticeKey == "health.quitToInstall" {
            stage = .quitToInstall
        } else if noticeKey == "health.downloadError" || noticeKey == "health.verifyError" {
            stage = .downloadFailed
        } else if let noticeKey, ["health.downloadingFuse", "health.downloadingFuseTsinghua",
                                  "health.downloadingFuseNanjing"].contains(noticeKey) {
            stage = .downloading(noticeKey)
        } else if let noticeKey, noticeKey == "health.awaitingFuse" || noticeKey == "health.awaitingInstaller" {
            stage = .waitingInstaller(noticeKey)
        } else if noticeKey == "health.awaitingService" {
            stage = .awaitingService
        } else if preparing {
            stage = .preparing
        } else if let step {
            stage = .step(step)
        } else if extensionNeedsPermission && (environment?.extensionApproval == .awaitingApproval
                    || model.needsExtensionApproval || environment?.fullDiskAccess != .denied) {
            stage = .extensionBlocked
        } else if !setup && report?.service.path != nil && environment?.fullDiskAccess == .denied {
            stage = .fullDiskAccessDenied
        } else if isExtensionUnavailable(environment) {
            stage = .extensionUnknown
        } else if !setup && report?.service.path != nil && isFullDiskAccessUnavailable(environment) {
            stage = .fullDiskAccessUnknown
        } else if setup {
            stage = .readySetup
        } else {
            stage = .ready
        }

        let busyDisabled = checking || preparing || model.activity != nil

        // MARK: Summary (hero)

        let hero: HealthHero
        switch stage {
        case .wrongArchitecture:
            hero = HealthHero(tone: .problem, icon: .error, spinner: false,
                              title: language.text("health.hero.blockedTitle"), detail: "")
        case .checkingFirst:
            hero = HealthHero(tone: .neutral, icon: .pending, spinner: true,
                              title: language.text("health.checking"),
                              detail: language.text("health.hero.checkingDetail"))
        case .osUnsupported(let current, let required):
            hero = HealthHero(tone: .problem, icon: .error, spinner: false,
                              title: language.text("health.osUnsupportedTitle"),
                              detail: language.text("health.osUnsupportedHint", current, required))
        case .diskBlocked(let key):
            let body = notice.map { language.resolve($0) } ?? ""
            hero = HealthHero(tone: .attention, icon: .error, spinner: false,
                              title: language.text(key == "health.repairBusy"
                                                   ? "health.panel.disksInUse" : "health.panel.disksUnknown"),
                              detail: body)
        case .installIncomplete:
            hero = HealthHero(tone: .attention, icon: .error, spinner: false,
                              title: language.text("health.hero.incompleteTitle"),
                              detail: notice.map { language.resolve($0) } ?? language.text("health.installIncomplete"))
        case .downloadFailed:
            hero = HealthHero(tone: .attention, icon: .error, spinner: false,
                              title: language.text("health.hero.downloadFailedTitle"),
                              detail: language.text("health.hero.retryDetail"))
        case .installerMissing:
            hero = HealthHero(tone: .attention, icon: .error, spinner: false,
                              title: language.text("health.hero.installerMissingTitle"),
                              detail: notice.map { language.resolve($0) } ?? language.text("health.mainInstallerMissing"))
        case .quitToInstall:
            hero = HealthHero(tone: .attention, icon: .error, spinner: false,
                              title: language.text("health.hero.quitTitle"),
                              detail: notice.map { language.resolve($0) } ?? language.text("health.quitToInstall"))
        case .downloading:
            hero = HealthHero(tone: .accent, icon: .pending, spinner: true,
                              title: language.text("health.hero.downloadingTitle"),
                              detail: language.text("health.hero.downloadingDetail"))
        case .waitingInstaller(let key):
            hero = HealthHero(tone: .accent, icon: .pending, spinner: false,
                              title: language.text("health.hero.awaitingTitle"),
                              detail: language.text(key == "health.awaitingFuse"
                                                    ? "health.hero.awaitingFuseDetail"
                                                    : "health.hero.awaitingInstallerDetail"))
        case .awaitingService:
            hero = HealthHero(tone: .accent, icon: .pending, spinner: model.waitingForBackgroundService,
                              title: language.text("health.hero.awaitingServiceTitle"),
                              detail: language.text("health.hero.awaitingServiceDetail"))
        case .preparing:
            hero = HealthHero(tone: .accent, icon: .pending, spinner: true,
                              title: language.text("health.hero.preparingTitle"),
                              detail: language.text("health.hero.preparingDetail"))
        case .extensionBlocked:
            hero = HealthHero(tone: .attention, icon: .error, spinner: model.waitingForExtensionApproval,
                              title: language.text("health.hero.allowExtensionTitle"),
                              detail: language.text(Self.extensionPermissionDetailKey))
        case .step(.macFUSE):
            hero = HealthHero(tone: .accent, icon: .pending, spinner: false,
                              title: language.text("health.hero.needFuseTitle"),
                              detail: language.text("health.hero.needFuseDetail"))
        case .step(.mainInstaller):
            if setup && hasApp && needsMain {
                hero = HealthHero(tone: .attention, icon: .error, spinner: false,
                                  title: language.text("setup.upgradeTitle"),
                                  detail: language.text("setup.upgradeHint"))
            } else if setup && !hasApp {
                hero = HealthHero(tone: .accent, icon: .pending, spinner: false,
                                  title: language.text("health.hero.readyToInstallTitle"),
                                  detail: language.text("health.hero.readyToInstallDetail"))
            } else {
                hero = HealthHero(tone: .accent, icon: .pending, spinner: false,
                                  title: language.text("health.hero.needComponentsTitle"),
                                  detail: language.text("health.hero.needComponentsDetail"))
            }
        case .step(.serviceSettings):
            hero = HealthHero(tone: .accent, icon: .pending, spinner: false,
                              title: language.text("health.hero.enableServiceTitle"),
                              detail: language.text("health.hero.enableServiceDetail"))
        case .step(.driverRepair):
            hero = HealthHero(tone: .accent, icon: .pending, spinner: false,
                              title: language.text("health.hero.repairDriverTitle"),
                              detail: language.text("health.hero.repairDriverDetail"))
        case .extensionUnknown:
            hero = HealthHero(tone: .neutral, icon: .pending, spinner: false,
                              title: language.text("health.hero.extensionUnknownTitle"),
                              detail: language.text("health.hero.extensionUnknownDetail"))
        case .fullDiskAccessDenied:
            hero = HealthHero(tone: .attention, icon: .error, spinner: model.waitingForDiskPermission,
                              title: language.text("health.fullDiskAccessTitle"),
                              detail: language.text("health.hero.fdaDetail"))
        case .fullDiskAccessUnknown:
            hero = HealthHero(tone: .neutral, icon: .pending, spinner: false,
                              title: language.text("health.hero.fdaUnknownTitle"),
                              detail: language.text("health.hero.fdaUnknownDetail"))
        case .readySetup:
            hero = HealthHero(tone: .ready, icon: .checked, spinner: false,
                              title: language.text("health.hero.installedTitle"),
                              detail: language.text("health.hero.installedDetail"))
        case .ready:
            hero = HealthHero(tone: .ready, icon: .checked, spinner: false,
                              title: language.text("health.hero.readyTitle"),
                              detail: language.text("health.hero.readyDetail"))
        }
        self.hero = hero

        // MARK: Primary action

        let primary: HealthPrimary?
        switch stage {
        case .wrongArchitecture:
            primary = HealthPrimary(kind: .openReleasePage, label: language.text("health.releasePage"),
                                    enabled: !checking, disabledHint: nil)
        case .checkingFirst:
            primary = nil
        case .osUnsupported:
            primary = HealthPrimary(kind: .softwareUpdate, label: language.text("health.softwareUpdate"),
                                    enabled: !checking && !preparing, disabledHint: nil)
        case .diskBlocked, .installIncomplete, .downloadFailed, .quitToInstall:
            primary = HealthPrimary(kind: .retryInstall, label: language.text("health.action.retryInstall"),
                                    enabled: !busyDisabled, disabledHint: nil)
        case .installerMissing:
            primary = HealthPrimary(kind: .openReleasePage, label: language.text("health.releasePage"),
                                    enabled: !checking, disabledHint: nil)
        case .downloading:
            primary = HealthPrimary(kind: .waiting, label: language.text("health.action.downloading"),
                                    enabled: false, disabledHint: language.text("health.hint.waiting"))
        case .waitingInstaller:
            primary = HealthPrimary(kind: .waiting, label: language.text("health.action.waiting"),
                                    enabled: false, disabledHint: language.text("health.hint.waiting"))
        case .awaitingService:
            primary = HealthPrimary(kind: .reopenService, label: language.text("health.action.reopenService"),
                                    enabled: !checking && !preparing, disabledHint: nil)
        case .preparing:
            primary = HealthPrimary(kind: .preparing, label: language.text("health.action.preparing"),
                                    enabled: false, disabledHint: language.text("health.hint.waiting"))
        case .extensionBlocked:
            primary = HealthPrimary(kind: .openPrivacy, label: language.text(Self.extensionActionLabelKey),
                                    enabled: !checking && !preparing, disabledHint: nil)
        case .step(.macFUSE):
            primary = HealthPrimary(kind: .installFuse, label: language.text("health.action.installFuse"),
                                    enabled: !busyDisabled, disabledHint: nil)
        case .step(.mainInstaller):
            let labelKey: String
            if setup && hasApp && needsMain {
                labelKey = "setup.upgrade"
            } else if setup && !hasApp {
                labelKey = "setup.continueInstall"
            } else {
                labelKey = "health.action.installComponents"
            }
            primary = HealthPrimary(kind: .installComponents, label: language.text(labelKey),
                                    enabled: !busyDisabled, disabledHint: nil)
        case .step(.serviceSettings):
            primary = HealthPrimary(kind: .enableService, label: language.text("health.action.enableService"),
                                    enabled: !busyDisabled, disabledHint: nil)
        case .step(.driverRepair):
            primary = HealthPrimary(kind: .repairDriver, label: language.text("health.action.repairDriver"),
                                    enabled: !busyDisabled, disabledHint: nil)
        case .extensionUnknown, .fullDiskAccessUnknown:
            primary = HealthPrimary(kind: .checkAgain, label: language.text("health.refresh"),
                                    enabled: !checking && !preparing, disabledHint: nil)
        case .fullDiskAccessDenied:
            primary = HealthPrimary(kind: .openFullDiskAccess, label: language.text("health.fullDiskAccessOpen"),
                                    enabled: !checking && !preparing, disabledHint: nil)
        case .readySetup:
            primary = HealthPrimary(kind: .openInstalledApp, label: language.text("setup.openApp"),
                                    enabled: !checking && !preparing, disabledHint: nil)
        case .ready:
            primary = nil
        }
        self.primary = primary
        self.showOpenInstalled = setup && hasApp && primary?.kind != .openInstalledApp
        self.showChecklist = stage != .wrongArchitecture
        self.showSkeleton = report == nil && stage != .wrongArchitecture

        // MARK: Process panel (at most one)

        var panel: HealthPanel?
        if let notice {
            let body = language.resolve(notice)
            switch notice.key {
            case "health.repairBusy", "health.repairUnknown", "health.mainInstallerMissing", "health.quitToInstall",
                 "health.installIncomplete", "health.awaitingService":
                // The summary card, row hint and primary action already say this in full;
                // a second panel would repeat the same instruction.
                panel = nil
            case "health.installerError":
                panel = HealthPanel(identifier: "health-process-panel", tone: .attention, icon: .error,
                                    spinner: false, title: language.text("health.panel.installFailed"),
                                    body: body, links: [])
            case "health.downloadError":
                panel = HealthPanel(identifier: "health-process-panel", tone: .attention, icon: .error,
                                    spinner: false, title: language.text("health.panel.downloadFailed"),
                                    body: body, links: [.macFUSEWebsite])
            case "health.verifyError":
                panel = HealthPanel(identifier: "health-process-panel", tone: .attention, icon: .error,
                                    spinner: false, title: language.text("health.panel.verifyFailed"),
                                    body: body, links: [.macFUSEWebsite])
            case "health.downloadingFuse", "health.downloadingFuseTsinghua", "health.downloadingFuseNanjing":
                panel = HealthPanel(identifier: "health-process-panel", tone: .accent, icon: .pending,
                                    spinner: true, title: language.text("health.panel.downloading"),
                                    body: body, links: [])
            case "health.awaitingFuse":
                var links: [HealthPanel.Link] = []
                if #unavailable(macOS 13.0) { links = [.extensionApproval] }
                panel = HealthPanel(identifier: "health-process-panel", tone: .accent, icon: .pending,
                                    spinner: false, title: language.text("health.panel.awaitingFuse"),
                                    body: body, links: links)
            case "health.awaitingInstaller":
                panel = HealthPanel(identifier: "health-process-panel", tone: .accent, icon: .pending,
                                    spinner: false, title: language.text("health.panel.awaitingInstaller"),
                                    body: body, links: [])
            case "setup.wrongArchitecture":
                panel = HealthPanel(identifier: "health-process-panel", tone: .problem, icon: .error,
                                    spinner: false, title: language.text("health.panel.wrongArch"),
                                    body: body, links: [])
            default:
                panel = HealthPanel(identifier: "health-process-panel", tone: .neutral, icon: .pending,
                                    spinner: false, title: language.text("health.panel.notice"),
                                    body: body, links: [])
            }
        } else if preparing {
            panel = HealthPanel(identifier: "health-process-panel", tone: .accent, icon: .pending,
                                spinner: true, title: language.text("health.hero.preparingTitle"),
                                body: language.text("health.hero.preparingDetail"), links: [])
        }
        self.panel = panel

        // MARK: Checklist rows

        let rows: [HealthRow]
        if let report {
            rows = Self.makeRows(report: report, environment: environment, model: model,
                                 language: language, checking: checking, setup: setup)
        } else {
            rows = []
        }
        self.rows = rows
        self.footnote = !setup && report?.canMountReadWrite == false && !checking
            ? language.text("health.blocked") : nil
    }

    // MARK: - Row construction

    private static func makeRows(report: DependencyReport, environment: SystemEnvironmentReport?,
                                 model: AppModel, language: AppLanguage, checking: Bool,
                                 setup: Bool) -> [HealthRow] {
        var rows: [HealthRow] = []
        let serviceAvailable = report.service.path != nil
        let setupDetails = !setup

        if let environment {
            rows.append(operatingSystemRow(environment.operatingSystem, language: language, checking: checking))
        }
        rows.append(macFUSERow(report: report.macFUSE, environment: environment, language: language,
                               checking: checking, showPath: setupDetails, showExtensionSteps: model.dependencyStep == nil))
        rows.append(ntfs3gRow(report.ntfs3g, language: language, checking: checking, showPath: setupDetails))
        rows.append(serviceRow(report.service, language: language, checking: checking, showPath: setupDetails))
        if let environment, !setup {
            rows.append(fullDiskAccessRow(environment.fullDiskAccess, serviceAvailable: serviceAvailable,
                                          language: language, checking: checking))
        }
        return rows
    }

    private static func operatingSystemRow(_ status: OperatingSystemStatus, language: AppLanguage,
                                           checking: Bool) -> HealthRow {
        let title = language.text("health.item.os")
        switch status {
        case .supported(let current, let required):
            return HealthRow(identifier: "health-row-os", title: title,
                             purpose: language.text("health.os.detail", current, required),
                             pill: language.text("health.pill.ready"), tone: .ready, icon: .checked,
                             step: nil, link: nil, detail: nil, isChecking: checking)
        case .unsupported(let current, let required):
            return HealthRow(identifier: "health-row-os", title: title,
                             purpose: language.text("health.os.detail", current, required),
                             pill: language.text("health.state.osUpdate"), tone: .problem, icon: .error,
                             step: language.text("health.os.step"), link: nil, detail: nil, isChecking: checking)
        }
    }

    private static func macFUSERow(report: DependencyStatus, environment: SystemEnvironmentReport?,
                                   language: AppLanguage, checking: Bool, showPath: Bool,
                                   showExtensionSteps: Bool) -> HealthRow {
        let title = language.text("health.item.fuse")
        let purpose = language.text("health.item.fuse.what")
        switch report {
        case .missing:
            return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                             pill: language.text("health.missing"), tone: .attention, icon: .error,
                             step: language.text("health.fuse.missingStep"), link: nil, detail: nil,
                             isChecking: checking)
        case .unavailable(let cause):
            return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                             pill: language.text("health.state.needsRepair"), tone: .attention, icon: .error,
                             step: language.text("health.fuse.repairStep"), link: .macFUSEWebsite,
                             detail: cause, isChecking: checking)
        case .disabled:
            return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                             pill: language.text("health.disabled"), tone: .attention, icon: .error,
                             step: language.text("health.fuse.repairStep"), link: .macFUSEWebsite,
                             detail: nil, isChecking: checking)
        case .ready(let path, let version):
            guard let environment else {
                return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                                 pill: language.text("health.pill.ready"), tone: .ready, icon: .checked,
                                 step: nil, link: nil,
                                 detail: ([language.text("health.readyVersion", version)] + (showPath ? [path] : []))
                                    .joined(separator: "\n"), isChecking: checking)
            }
            var detail = [language.text("health.readyVersion", version)]
            if showPath { detail.append(path) }
            switch environment.extensionApproval {
            case .loaded(let version):
                let loaded = version.map { language.text("health.loadedVersion", $0) } ?? language.text("health.loaded")
                detail.insert(language.text("health.extensionDetail", loaded), at: 0)
                return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                                 pill: language.text("health.pill.ready"), tone: .ready, icon: .checked,
                                 step: nil, link: nil, detail: detail.joined(separator: "\n"), isChecking: checking)
            case .awaitingApproval:
                detail.insert(language.text("health.extensionDetail", language.text("health.awaitingApproval")), at: 0)
                return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                                 pill: language.text("health.awaitingPill"), tone: .attention, icon: .error,
                                 step: showExtensionSteps ? language.text(Self.awaitingStepKey) : nil,
                                 link: showExtensionSteps ? .macFUSEWebsite : nil,
                                 detail: detail.joined(separator: "\n"), isChecking: checking)
            case .notLoaded:
                detail.insert(language.text("health.extensionDetail", language.text("health.notLoaded")), at: 0)
                return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                                 pill: language.text("health.notLoadedPill"), tone: .attention, icon: .error,
                                 step: showExtensionSteps ? language.text("health.fuse.notLoadedStep") : nil,
                                 link: showExtensionSteps ? .macFUSEWebsite : nil,
                                 detail: detail.joined(separator: "\n"), isChecking: checking)
            case .unavailable(let cause):
                detail.insert(language.text("health.extensionDetail", language.text("health.unavailable")), at: 0)
                detail.append(cause)
                return HealthRow(identifier: "health-row-fuse", title: title, purpose: purpose,
                                 pill: language.text("health.state.unknown"), tone: .neutral, icon: .pending,
                                 step: language.text("health.fuse.unknownStep"), link: .macFUSEWebsite,
                                 detail: detail.joined(separator: "\n"), isChecking: checking)
            }
        }
    }

    private static var awaitingStepKey: String {
        if #available(macOS 13.0, *) { return "health.fuse.awaitingStep" }
        return "health.fuse.awaitingStepLegacy"
    }

    private static var extensionPermissionDetailKey: String {
        if #available(macOS 13.0, *) { return "health.hero.allowExtensionDetail" }
        return "health.hero.allowExtensionDetailLegacy"
    }

    private static var extensionActionLabelKey: String {
        if #available(macOS 13.0, *) { return "health.action.openPrivacy" }
        return "health.securitySettings"
    }

    private static func ntfs3gRow(_ status: DependencyStatus, language: AppLanguage, checking: Bool,
                                  showPath: Bool) -> HealthRow {
        let title = language.text("health.item.ntfs3g")
        let purpose = language.text("health.item.ntfs3g.what")
        switch status {
        case .ready(let path, let version):
            let detail = [language.text("health.readyVersion", version), showPath ? path : nil]
                .compactMap { $0 }.joined(separator: "\n")
            return HealthRow(identifier: "health-row-ntfs3g", title: title, purpose: purpose,
                             pill: language.text("health.pill.ready"), tone: .ready, icon: .checked,
                             step: nil, link: nil, detail: detail, isChecking: checking)
        case .missing:
            return HealthRow(identifier: "health-row-ntfs3g", title: title, purpose: purpose,
                             pill: language.text("health.missing"), tone: .attention, icon: .error,
                             step: language.text("health.ntfs3g.missingStep"), link: nil, detail: nil,
                             isChecking: checking)
        case .unavailable(let cause):
            return HealthRow(identifier: "health-row-ntfs3g", title: title, purpose: purpose,
                             pill: language.text("health.state.needsRepair"), tone: .attention, icon: .error,
                             step: language.text("health.ntfs3g.repairStep"), link: nil, detail: cause,
                             isChecking: checking)
        case .disabled:
            return HealthRow(identifier: "health-row-ntfs3g", title: title, purpose: purpose,
                             pill: language.text("health.disabled"), tone: .attention, icon: .error,
                             step: language.text("health.ntfs3g.repairStep"), link: nil, detail: nil,
                             isChecking: checking)
        }
    }

    private static func serviceRow(_ status: DependencyStatus, language: AppLanguage, checking: Bool,
                                   showPath: Bool) -> HealthRow {
        let title = language.text("health.service")
        let purpose = language.text("health.serviceBundled")
        switch status {
        case .ready(let path, _):
            var detail = [language.text("health.connected")]
            if showPath { detail.append(path) }
            return HealthRow(identifier: "health-row-service", title: title, purpose: purpose,
                             pill: language.text("health.pill.ready"), tone: .ready, icon: .checked,
                             step: nil, link: nil, detail: detail.joined(separator: "\n"), isChecking: checking)
        case .missing:
            return HealthRow(identifier: "health-row-service", title: title, purpose: purpose,
                             pill: language.text("health.missing"), tone: .attention, icon: .error,
                             step: language.text("health.service.missingStep"), link: nil, detail: nil,
                             isChecking: checking)
        case .disabled:
            return HealthRow(identifier: "health-row-service", title: title, purpose: purpose,
                             pill: language.text("health.disabled"), tone: .attention, icon: .error,
                             step: language.text("health.service.disabledStep"), link: nil,
                             detail: showPath ? SystemDriver.serviceBundle.path : nil, isChecking: checking)
        case .unavailable(let cause):
            return HealthRow(identifier: "health-row-service", title: title, purpose: purpose,
                             pill: language.text("health.state.needsRepair"), tone: .attention, icon: .error,
                             step: language.text("health.service.unavailableStep"), link: nil,
                             detail: cause, isChecking: checking)
        }
    }

    private static func fullDiskAccessRow(_ status: FullDiskAccessStatus, serviceAvailable: Bool,
                                          language: AppLanguage, checking: Bool) -> HealthRow {
        let title = language.text("health.fullDiskAccess")
        let purpose = language.text("health.item.fda.what")
        if !serviceAvailable {
            let detail: String?
            if case .unavailable(let cause) = status { detail = cause } else { detail = nil }
            return HealthRow(identifier: "health-row-fda", title: title, purpose: purpose,
                             pill: language.text("health.state.waitService"), tone: .neutral, icon: .pending,
                             step: language.text("health.fda.waitStep"), link: nil, detail: detail,
                             isChecking: checking)
        }
        switch status {
        case .granted:
            return HealthRow(identifier: "health-row-fda", title: title, purpose: purpose,
                             pill: language.text("health.fullDiskAccessGranted"), tone: .ready, icon: .checked,
                             step: nil, link: .fullDiskAccessGuide, detail: nil, isChecking: checking)
        case .denied:
            return HealthRow(identifier: "health-row-fda", title: title, purpose: purpose,
                             pill: language.text("health.fullDiskAccessDenied"), tone: .attention, icon: .error,
                             step: language.text("health.fda.deniedStep"), link: .fullDiskAccessGuide,
                             detail: nil, isChecking: checking)
        case .unavailable(let cause):
            return HealthRow(identifier: "health-row-fda", title: title, purpose: purpose,
                             pill: language.text("health.state.unknown"), tone: .neutral, icon: .pending,
                             step: language.text("health.fda.unknownStep"), link: .fullDiskAccessGuide,
                             detail: cause, isChecking: checking)
        }
    }
}

private func isExtensionUnavailable(_ environment: SystemEnvironmentReport?) -> Bool {
    guard let environment else { return false }
    if case .unavailable = environment.extensionApproval { return true }
    return false
}

private func isFullDiskAccessUnavailable(_ environment: SystemEnvironmentReport?) -> Bool {
    guard let environment else { return false }
    if case .unavailable = environment.fullDiskAccess { return true }
    return false
}

extension DriverUsage {
    var repairBlockMessage: InterfaceMessage? {
        switch self {
        case .idle: nil
        case .inUse: "health.repairBusy"
        case .unavailable: "health.repairUnknown"
        }
    }
}

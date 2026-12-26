import AppKit
import EzNTFSCore
import SwiftUI

struct DependencyHealthView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showingDiskAccessGuide = false

    private var language: AppLanguage { model.language }

    private var blockedByDisk: Bool {
        model.dependencyNotice == "health.repairBusy" || model.dependencyNotice == "health.repairUnknown"
    }

    private var needsUpgrade: Bool {
        model.hasInstalledApp && model.needsMainInstall && model.dependencyReport?.canMountReadWrite == true
    }

    private var installTitle: String {
        if blockedByDisk || model.dependencyNotice == "health.installIncomplete" { return language.text("health.retry") }
        if model.setup && model.dependencyStep == .mainInstaller {
            return language.text(model.hasInstalledApp ? "setup.upgrade" : "setup.continueInstall")
        }
        return language.text("health.install")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(language.text("health.title")).font(.title3.bold())
                Spacer()
                Button {
                    Task { await model.checkDependencies() }
                } label: {
                    Label { Text(language.text("health.refresh")) } icon: { TablerIcon.refresh.view(size: 15) }
                }
                .disabled(model.checkingDependencies || model.preparingDependency || (model.setup && !model.setupArchitectureMatches))
            }

            if blockedByDisk, let notice = model.dependencyNotice {
                installationNotice(title: "health.waitingForEject", detail: language.resolve(notice), blocked: true)
                    .accessibilityIdentifier("setup-install-blocked")
            } else if model.dependencyNotice == "health.installIncomplete" {
                installationNotice(title: "health.installIncompleteTitle",
                                   detail: language.text("health.installIncomplete"), blocked: true)
                    .accessibilityIdentifier("setup-install-incomplete")
            } else if needsUpgrade && model.dependencyNotice == nil {
                installationNotice(title: "setup.upgradeTitle", detail: language.text("setup.upgradeHint"))
            }

            if model.checkingDependencies {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(language.text("health.checking"))
                        .foregroundStyle(.secondary)
                }
            }
            if let report = model.dependencyReport {
                VStack(alignment: .leading, spacing: 12) {
                    if let environment = model.systemReport {
                        operatingSystemRow(environment.operatingSystem)
                        row(language.text("health.fuseInstallation", MacFUSEInstaller.version), status: environment.macFUSE)
                        extensionRow(environment.extensionApproval)
                        fullDiskAccessRow(environment.fullDiskAccess, serviceAvailable: report.service.path != nil)
                    } else {
                        row(language.text("health.fuseInstallation", MacFUSEInstaller.version), status: report.macFUSE)
                    }
                    row("NTFS-3G", status: report.ntfs3g)
                    row(language.text("health.service"), status: report.service, service: true)
                }
                if !model.setup && !report.canMountReadWrite && !model.checkingDependencies {
                    Label {
                        Text(language.text("health.blocked"))
                    } icon: {
                        TablerIcon.error.view(size: 15).foregroundStyle(.red)
                    }
                    .font(.callout)
                }
                if let environment = model.systemReport, !model.checkingDependencies {
                    environmentGuidance(environment, report: report)
                }
            }
            if let notice = model.dependencyNotice, !blockedByDisk, notice != "health.installIncomplete" {
                HStack(alignment: .top, spacing: 8) {
                    if model.preparingDependency {
                        ProgressView().controlSize(.small)
                    }
                    Text(language.resolve(notice))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
                if notice.key == "health.downloadError" || notice.key == "health.verifyError" {
                    Button(language.text("health.fuseWebsite")) { openURL(MacFUSEInstaller.releasePage) }
                } else if notice.key == "health.mainInstallerMissing" || notice.key == "setup.wrongArchitecture" {
                    Button(language.text("health.releasePage")) { openURL(ReleaseCheck.projectPage.appendingPathComponent("releases")) }
                } else if #unavailable(macOS 13.0), notice.key == "health.awaitingFuse" {
                    Button(language.text("health.securitySettings"), action: model.openExtensionApproval)
                }
            } else if !blockedByDisk && model.dependencyStep == .macFUSE && !model.checkingDependencies {
                Text(language.text("health.fuseHint", MacFUSEInstaller.version))
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if !model.setup {
                    Button(language.text("health.diskPermissions"), action: model.openDiskPermission)
                } else if blockedByDisk && model.hasInstalledApp {
                    Button(language.text("setup.openCurrent")) { model.openInstalledApp(closeSetup: false) }
                }
                Spacer()
                if !model.setup {
                    Button(language.text("button.done")) { dismiss() }
                }
                if model.dependencyStep != nil {
                    Button(installTitle, action: model.installDependency)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.checkingDependencies || model.preparingDependency || model.activity != nil)
                        .keyboardShortcut(.defaultAction)
                } else if model.setup && model.dependencyReport != nil {
                    Button(language.text("setup.openApp")) { model.openInstalledApp() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 510)
        .sheet(isPresented: $showingDiskAccessGuide) {
            diskAccessGuide
        }
    }

    private enum HealthTone { case ready, problem, pending }

    private func toneIcon(_ tone: HealthTone) -> TablerIcon {
        if model.checkingDependencies { return .pending }
        switch tone {
        case .ready: return .checked
        case .problem: return .error
        case .pending: return .pending
        }
    }

    private func toneColor(_ tone: HealthTone) -> Color {
        if model.checkingDependencies { return .secondary }
        switch tone {
        case .ready: return .green
        case .problem: return .red
        case .pending: return .secondary
        }
    }

    private func environmentRow(_ name: String, tone: HealthTone, summary: String,
                                detail: String? = nil, caption: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 10) {
            toneIcon(tone).view(size: 17)
                .foregroundStyle(toneColor(tone))
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.callout.weight(.semibold))
                if let detail {
                    DisclosureGroup(summary) {
                        Text(detail).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func operatingSystemRow(_ status: OperatingSystemStatus) -> some View {
        let tone: HealthTone
        let current: String
        let required: String
        switch status {
        case .supported(let value, let minimum):
            tone = .ready
            current = value
            required = minimum
        case .unsupported(let value, let minimum):
            tone = .problem
            current = value
            required = minimum
        }
        return environmentRow("macOS", tone: tone,
                              summary: language.text("health.macOSVersion", current),
                              caption: language.text("health.macOSRequired", required))
    }

    private func extensionRow(_ status: MacFUSEExtensionStatus) -> some View {
        let tone: HealthTone
        let summary: String
        var detail: String?
        switch status {
        case .loaded(let version):
            tone = .ready
            summary = version.map { language.text("health.loadedVersion", $0) } ?? language.text("health.loaded")
        case .awaitingApproval:
            tone = .problem
            summary = language.text("health.awaitingApproval")
        case .notLoaded:
            tone = .problem
            summary = language.text("health.notLoaded")
        case .unavailable(let value):
            tone = .problem
            summary = language.text("health.unavailable")
            detail = value
        }
        return environmentRow(language.text("health.extension"), tone: tone, summary: summary, detail: detail)
    }

    private func fullDiskAccessRow(_ status: FullDiskAccessStatus, serviceAvailable: Bool) -> some View {
        let tone: HealthTone
        let summary: String
        var detail: String?
        switch status {
        case .granted:
            tone = .ready
            summary = language.text("health.fullDiskAccessGranted")
        case .denied:
            tone = .problem
            summary = language.text("health.fullDiskAccessDenied")
        case .unavailable(let value):
            tone = .problem
            summary = language.text("health.unavailable")
            detail = value
        }
        return VStack(alignment: .leading, spacing: 4) {
            environmentRow(language.text("health.fullDiskAccess"), tone: tone, summary: summary, detail: detail)
            if serviceAvailable {
                Button(language.text("health.fullDiskAccessGuide")) {
                    showingDiskAccessGuide.toggle()
                }
                .buttonStyle(.link)
                .font(.callout)
                .padding(.leading, 27)
                .accessibilityIdentifier("environment-full-disk-access-guide")
            }
        }
    }

    private var diskAccessGuide: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(language.text("health.fullDiskAccessGuide"))
                .font(.headline)
            Text(SystemDriver.serviceBundle.path)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(language.text("error.copyServicePath"), action: model.copyMountHelperPath)
                Button(language.text("error.revealService"), action: model.revealMountService)
            }
            Text(language.text("health.fullDiskAccessSteps"))
                .fixedSize(horizontal: false, vertical: true)
            if #available(macOS 27.3, *) {
                Text(language.text("health.fullDiskAccess27Hint"))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(language.text("health.fullDiskAccessFinish"))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(language.text("health.fullDiskAccessOpen"), action: model.openDiskPermission)
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button(language.text("button.done")) { showingDiskAccessGuide = false }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .font(.callout)
        .padding(18)
        .frame(width: 420, alignment: .leading)
        .accessibilityIdentifier("environment-full-disk-access-guide-content")
    }

    @ViewBuilder
    private func environmentGuidance(_ environment: SystemEnvironmentReport, report: DependencyReport) -> some View {
        if case .unsupported(let current, let required) = environment.operatingSystem {
            VStack(alignment: .leading, spacing: 8) {
                installationNotice(title: "health.osUnsupportedTitle",
                                   detail: language.text("health.osUnsupportedHint", current, required),
                                   blocked: true)
                Button(language.text("health.softwareUpdate"), action: model.openSoftwareUpdate)
            }
            .accessibilityIdentifier("environment-guidance-macos")
        }
        if environment.macFUSE.path != nil {
            switch environment.extensionApproval {
            case .awaitingApproval, .notLoaded:
                VStack(alignment: .leading, spacing: 8) {
                    installationNotice(title: "health.extensionTitle",
                                       detail: language.text("health.extensionHint", MacFUSEInstaller.version),
                                       blocked: true)
                    HStack(spacing: 8) {
                        Button(language.text("health.securitySettings"), action: model.openExtensionApproval)
                        Button(language.text("health.fuseWebsite")) { openURL(MacFUSEInstaller.releasePage) }
                    }
                }
                .accessibilityIdentifier("environment-guidance-extension")
            case .unavailable:
                VStack(alignment: .leading, spacing: 8) {
                    installationNotice(title: "health.checkIncompleteTitle",
                                       detail: language.text("health.extensionUnknownHint", MacFUSEInstaller.version),
                                       blocked: true)
                    HStack(spacing: 8) {
                        Button(language.text("health.refresh")) { Task { await model.checkDependencies() } }
                        Button(language.text("health.fuseWebsite")) { openURL(MacFUSEInstaller.releasePage) }
                    }
                }
                .accessibilityIdentifier("environment-guidance-extension")
            case .loaded:
                EmptyView()
            }
        }
        if report.service.path != nil {
            switch environment.fullDiskAccess {
            case .denied:
                VStack(alignment: .leading, spacing: 8) {
                    installationNotice(title: "health.fullDiskAccessTitle",
                                       detail: language.text("health.fullDiskAccessHint"),
                                       blocked: true)
                    HStack(spacing: 8) {
                        Button(language.text("health.fullDiskAccessOpen"), action: model.openDiskPermission)
                        Button(language.text("error.revealService"), action: model.revealMountService)
                    }
                }
                .accessibilityIdentifier("environment-guidance-full-disk-access")
            case .unavailable:
                VStack(alignment: .leading, spacing: 8) {
                    installationNotice(title: "health.checkIncompleteTitle",
                                       detail: language.text("health.fullDiskAccessUnknownHint"),
                                       blocked: true)
                    HStack(spacing: 8) {
                        Button(language.text("health.refresh")) { Task { await model.checkDependencies() } }
                        Button(language.text("health.fullDiskAccessOpen"), action: model.openDiskPermission)
                    }
                }
                .accessibilityIdentifier("environment-guidance-full-disk-access")
            case .granted:
                EmptyView()
            }
        }
    }

    private func installationNotice(title: String, detail: String, blocked: Bool = false) -> some View {
        let color = blocked ? Color.orange : WorkspaceView.tint
        return HStack(alignment: .top, spacing: 10) {
            (blocked ? TablerIcon.error : .information).view(size: 17)
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 4) {
                Text(language.text(title)).font(.callout.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(0.26)).allowsHitTesting(false) }
    }

    private func row(_ name: String, status: DependencyStatus, service: Bool = false) -> some View {
        let ready = status.path != nil
        return HStack(alignment: .top, spacing: 10) {
            (model.checkingDependencies ? .pending : (ready ? .checked : TablerIcon.error)).view(size: 17)
                .foregroundStyle(model.checkingDependencies ? Color.secondary : (ready ? .green : .red))
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.callout.weight(.semibold))
                if service {
                    Text(language.text("health.serviceBundled"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch status {
                case .ready(_, let version):
                    Text(service ? language.text(model.setup ? "setup.serviceInstalled" : "health.connected") :
                            language.text("health.readyVersion", version))
                        .font(.callout).foregroundStyle(.secondary)
                case .missing:
                    Text(language.text("health.missing")).font(.callout).foregroundStyle(.secondary)
                case .disabled:
                    Text(language.text("health.disabled")).font(.callout).foregroundStyle(.secondary)
                case .unavailable(let detail):
                    DisclosureGroup(language.text("health.unavailable")) {
                        Text(detail).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
                if !model.setup, let path = status.path {
                    Text(service ? SystemDriver.serviceBundle.path : path)
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }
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

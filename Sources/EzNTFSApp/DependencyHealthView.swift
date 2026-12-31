import AppKit
import EzNTFSCore
import SwiftUI

/// Snapshot rendering has no scroll view, so tests and screenshots can capture the full page.
private struct HealthSnapshotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var healthSnapshot: Bool {
        get { self[HealthSnapshotKey.self] }
        set { self[HealthSnapshotKey.self] = newValue }
    }
}

struct DependencyHealthView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @Environment(\.healthSnapshot) private var snapshot
    @State private var showingDiskAccessGuide = false
    @FocusState private var focusedRowControl: String?

    private var language: AppLanguage { model.language }

    var body: some View {
        let presentation = HealthPresentation(model: model)
        Group {
            if snapshot {
                content(presentation)
                    .frame(width: model.setup ? 600 : 560)
            } else if model.setup {
                content(presentation)
                    .frame(minWidth: 560, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity)
            } else {
                content(presentation)
                    .frame(width: 560, height: 560)
            }
        }
        .onExitCommand {
            if !model.setup { dismiss() }
        }
        .sheet(isPresented: $showingDiskAccessGuide) {
            DiskAccessGuideView(model: model)
        }
    }

    private func content(_ presentation: HealthPresentation) -> some View {
        VStack(spacing: 0) {
            header(presentation)
            if snapshot {
                scrollableContent(presentation)
            } else {
                ScrollViewReader { proxy in
                    Group {
                        if #available(macOS 13.0, *) {
                            ScrollView(.vertical) {
                                scrollableContent(presentation)
                            }
                            .focusSection()
                        } else {
                            ScrollView(.vertical) {
                                scrollableContent(presentation)
                            }
                        }
                    }.onChange(of: focusedRowControl) { focused in
                        if let focused { proxy.scrollTo(focused, anchor: .bottom) }
                    }
                }
            }
            Divider()
            footer(presentation)
        }
    }

    private func scrollableContent(_ presentation: HealthPresentation) -> some View {
        let running = model.preparingDependency || presentation.primary?.kind == .waiting
            || presentation.primary?.kind == .preparing
        // Row hints describe the direct install/repair actions; when the summary and primary
        // action already give the next step (retry, waiting, or fetching a release), repeating
        // “install it below” would point at a button that does not say Install.
        let hidesSteps = running || presentation.primary?.kind == .retryInstall
            || presentation.primary?.kind == .openReleasePage
        return VStack(alignment: .leading, spacing: 14) {
            summaryCard(presentation.hero)
            // Process instructions sit directly below the summary so they stay visible without scrolling.
            if let panel = presentation.panel {
                processPanel(panel)
            }
            if presentation.showChecklist {
                if presentation.showSkeleton {
                    skeletonChecklist
                } else {
                    checklist(presentation.rows, showsSteps: !hidesSteps)
                }
            }
            if let footnote = presentation.footnote {
                footnoteView(footnote)
            }
            Button(language.text("menu.copyReport"), action: model.copyDiagnosticReport)
                .buttonStyle(ConsoleButtonStyle(prominent: false))
                .accessibilityIdentifier("health-copy-report")
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: Header

    private func header(_ presentation: HealthPresentation) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(language.text(model.setup ? "setup.title" : "health.title"))
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(language.text(model.setup ? "setup.subtitle" : "health.subtitle"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            // The footer already offers the single primary Check Again action in unknown states,
            // and checking again cannot change an installer built for another architecture.
            let canRecheck = !(model.setup && !model.setupArchitectureMatches)
            if presentation.primary?.kind != .checkAgain, canRecheck {
                Button {
                    Task { await model.checkDependencies() }
                } label: {
                    HStack(spacing: 6) {
                        if model.checkingDependencies {
                            HealthSpinner(snapshot: snapshot)
                        } else {
                            TablerIcon.refresh.view(size: 14)
                        }
                        Text(language.text("health.refresh")).fixedSize(horizontal: true, vertical: false)
                    }
                }
                .buttonStyle(ConsoleButtonStyle(prominent: false))
                .disabled(model.checkingDependencies || model.preparingDependency)
                .accessibilityIdentifier("health-check-again")
                .help(language.text("health.refreshHint"))
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    // MARK: Summary

    private func summaryCard(_ hero: HealthHero) -> some View {
        let tone = hero.tone.color(scheme)
        return HStack(alignment: .top, spacing: 11) {
            Group {
                if hero.spinner {
                    HealthSpinner(snapshot: snapshot)
                } else {
                    hero.icon.tabler.view(size: 19).foregroundStyle(tone)
                }
            }
            .frame(width: 20, height: 21)
            VStack(alignment: .leading, spacing: 3) {
                Text(hero.title)
                    .font(.system(size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !hero.detail.isEmpty {
                    Text(hero.detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hero.tone.fill(scheme), in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(hero.tone.border(scheme))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("health-summary")
    }

    // MARK: Checklist

    private var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: 13) }

    private var cardFill: Color {
        WorkspaceView.tint.opacity(scheme == .dark ? 0.085 : 0.025)
    }

    private func sectionHeader(_ key: String) -> some View {
        Text(language.text(key))
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func checklist(_ rows: [HealthRow], showsSteps: Bool) -> some View {
        let systemRows = rows.filter { !$0.identifier.hasSuffix("service") && !$0.identifier.hasSuffix("fda") }
        let permissionRows = rows.filter { $0.identifier.hasSuffix("service") || $0.identifier.hasSuffix("fda") }
        return VStack(alignment: .leading, spacing: 8) {
            if !systemRows.isEmpty {
                sectionHeader("health.group.system")
                groupCard(systemRows, showsSteps: showsSteps)
            }
            if !permissionRows.isEmpty {
                sectionHeader("health.group.permissions")
                    .padding(.top, 4)
                groupCard(permissionRows, showsSteps: showsSteps)
            }
        }
    }

    private func groupCard(_ rows: [HealthRow], showsSteps: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.identifier) { index, row in
                if index > 0 {
                    Divider().padding(.leading, 14)
                }
                rowView(row, showsSteps: showsSteps)
            }
        }
        .background(cardFill, in: cardShape)
        .overlay {
            cardShape.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false)
        }
    }

    private func rowView(_ row: HealthRow, showsSteps: Bool) -> some View {
        let pillTone = row.isChecking ? HealthTone.neutral : row.tone
        let pillColor = pillTone.color(scheme)
        let stepColor: Color = row.tone == .attention || row.tone == .problem
            ? row.tone.color(scheme) : Color.primary.opacity(0.82)
        return HStack(alignment: .top, spacing: 10) {
            (row.isChecking ? HealthRow.Icon.pending : row.icon).tabler.view(size: 17)
                .foregroundStyle(pillTone.color(scheme))
                .frame(width: 18, height: 19)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(row.isChecking ? language.text("health.pill.checking") : row.pill)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(pillColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(pillColor.opacity(scheme == .dark ? 0.16 : 0.10), in: Capsule())
                        .fixedSize()
                }
                Text(row.purpose)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if showsSteps, !row.isChecking, let step = row.step {
                    Text(step)
                        .font(.system(size: 12.5))
                        .foregroundStyle(stepColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !row.isChecking, let link = row.link {
                    Button(linkTitle(link)) { perform(link) }
                        .buttonStyle(ConsoleLinkButtonStyle())
                        .font(.system(size: 12.5, weight: .medium))
                        .tint(WorkspaceView.linkColor(scheme))
                        .focused($focusedRowControl, equals: row.identifier + "-link")
                        .id(row.identifier + "-link")
                        .accessibilityIdentifier(link == .fullDiskAccessGuide
                                                 ? "health-fda-guide-link" : "health-fuse-website-link")
                }
                if !row.isChecking, let detail = row.detail, !detail.isEmpty {
                    DisclosureGroup {
                        Text(detail)
                            .font(.system(size: 11.5).monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 3)
                    } label: {
                        Text(language.text("health.details"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .tint(WorkspaceView.linkColor(scheme))
                    .focused($focusedRowControl, equals: row.identifier + "-detail")
                    .id(row.identifier + "-detail")
                    .padding(.top, 1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .opacity(row.isChecking ? 0.58 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(row.identifier)
    }

    private var skeletonChecklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("health.group.system")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<3, id: \.self) { index in
                    if index > 0 { Divider().padding(.leading, 14) }
                    skeletonRow(widths: (112, 248))
                }
            }
            .background(cardFill, in: cardShape)
            .overlay { cardShape.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false) }
            sectionHeader("health.group.permissions").padding(.top, 4)
            VStack(alignment: .leading, spacing: 0) {
                skeletonRow(widths: (132, 210))
                Divider().padding(.leading, 14)
                skeletonRow(widths: (150, 232))
            }
            .background(cardFill, in: cardShape)
            .overlay { cardShape.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false) }
        }
        .accessibilityHidden(true)
    }

    private func skeletonRow(widths: (CGFloat, CGFloat)) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(.primary.opacity(0.08)).frame(width: 17, height: 17)
            VStack(alignment: .leading, spacing: 7) {
                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.08))
                    .frame(width: widths.0, height: 11)
                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06))
                    .frame(width: widths.1, height: 9)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Process panel

    private func processPanel(_ panel: HealthPanel) -> some View {
        let tone = panel.tone.color(scheme)
        return HStack(alignment: .top, spacing: 10) {
            Group {
                if panel.spinner {
                    HealthSpinner(snapshot: snapshot)
                } else {
                    panel.icon.tabler.view(size: 18).foregroundStyle(tone)
                }
            }
            .frame(width: 19, height: 20)
            VStack(alignment: .leading, spacing: 5) {
                Text(panel.title)
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(panel.body)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                if !panel.links.isEmpty {
                    HStack(spacing: 14) {
                        ForEach(Array(panel.links.enumerated()), id: \.offset) { index, link in
                            Button(panelLinkTitle(link)) { perform(link) }
                                .buttonStyle(ConsoleLinkButtonStyle())
                                .font(.system(size: 12.5, weight: .medium))
                                .tint(WorkspaceView.linkColor(scheme))
                                .focused($focusedRowControl, equals: "health-panel-link-\(index)")
                                .id("health-panel-link-\(index)")
                                .accessibilityIdentifier(panelLinkIdentifier(link))
                        }
                    }
                    .padding(.top, 1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panel.tone.fill(scheme), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(panel.tone.border(scheme))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(panel.identifier)
    }

    private func footnoteView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            TablerIcon.information.view(size: 14)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private func footer(_ presentation: HealthPresentation) -> some View {
        HStack(spacing: 10) {
            if presentation.showOpenInstalled {
                Button(language.text("setup.openCurrent")) {
                    model.openInstalledApp(closeSetup: false)
                }
                .buttonStyle(ConsoleButtonStyle(prominent: false))
                .disabled(model.checkingDependencies || model.preparingDependency)
                .accessibilityIdentifier("health-open-installed")
            }
            Spacer(minLength: 8)
            doneButton(primary: presentation.primary)
            if let primary = presentation.primary {
                Button {
                    performPrimary(primary.kind)
                } label: {
                    Text(primary.label)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 132)
                }
                .buttonStyle(ConsoleButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!primary.enabled)
                .accessibilityIdentifier("health-primary-action")
                .accessibilityHint(primary.enabled ? "" : (primary.disabledHint ?? ""))
            }
        }
        .padding(.horizontal, 22)
        .frame(minHeight: 58)
    }

    @ViewBuilder
    private func doneButton(primary: HealthPrimary?) -> some View {
        let label = language.text(model.setup ? "setup.quit" : "button.done")
        let prominent = primary == nil
        if model.setup {
            Button(label) { NSApp.terminate(nil) }
                .buttonStyle(ConsoleButtonStyle(prominent: prominent))
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("health-cancel-action")
        } else {
            Button(label) { dismiss() }
                .buttonStyle(ConsoleButtonStyle(prominent: prominent))
                .keyboardShortcut(primary == nil ? .defaultAction : .cancelAction)
                .accessibilityIdentifier("health-cancel-action")
        }
    }

    // MARK: Actions

    private func linkTitle(_ link: HealthRow.Link) -> String {
        switch link {
        case .fullDiskAccessGuide: return language.text("health.fdaGuideLink")
        case .macFUSEWebsite: return language.text("health.fuseWebsite")
        }
    }

    private func panelLinkTitle(_ link: HealthPanel.Link) -> String {
        switch link {
        case .macFUSEWebsite: return language.text("health.fuseWebsite")
        case .releasePage: return language.text("health.releasePage")
        case .extensionApproval: return language.text("health.securitySettings")
        }
    }

    private func panelLinkIdentifier(_ link: HealthPanel.Link) -> String {
        switch link {
        case .macFUSEWebsite: return "health-panel-link-fuse"
        case .releasePage: return "health-panel-link-release"
        case .extensionApproval: return "health-panel-link-security"
        }
    }

    private func perform(_ link: HealthRow.Link) {
        switch link {
        case .fullDiskAccessGuide:
            showingDiskAccessGuide = true
        case .macFUSEWebsite:
            openURL(MacFUSEInstaller.releasePage)
        }
    }

    private func perform(_ link: HealthPanel.Link) {
        switch link {
        case .macFUSEWebsite:
            openURL(MacFUSEInstaller.releasePage)
        case .releasePage:
            openURL(ReleaseCheck.projectPage.appendingPathComponent("releases"))
        case .extensionApproval:
            model.openExtensionApproval()
        }
    }

    private func performPrimary(_ kind: HealthPrimaryKind) {
        switch kind {
        case .installFuse, .installComponents, .repairDriver, .enableService, .reopenService, .retryInstall:
            model.installDependency()
        case .openPrivacy:
            model.openExtensionApproval()
        case .openFullDiskAccess:
            model.openDiskPermission()
        case .checkAgain:
            Task { await model.checkDependencies() }
        case .softwareUpdate:
            model.openSoftwareUpdate()
        case .openReleasePage:
            openURL(ReleaseCheck.projectPage.appendingPathComponent("releases"))
        case .openInstalledApp:
            model.openInstalledApp()
        case .waiting, .preparing:
            break
        }
    }
}

// MARK: - Full Disk Access guide

/// Shared step-by-step guide for adding the mount service to Full Disk Access.
/// Opened from the environment check sheet and from the Full Disk Access error banner.
struct DiskAccessGuideView: View {
    @ObservedObject var model: AppModel
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.healthSnapshot) private var snapshot
    @State private var showingLatestSteps = false
    @State private var copiedPath = false

    private var language: AppLanguage { model.language }

    var body: some View {
        Group {
            if snapshot {
                guideContent
            } else {
                ScrollView(.vertical) {
                    guideContent
                }
                .frame(maxHeight: min(520, (NSScreen.main?.visibleFrame.height ?? 700) - 100))
            }
        }
        .frame(width: 440)
        .onChange(of: model.systemReport?.fullDiskAccess) { access in
            if access == .granted { close() }
        }
        .accessibilityIdentifier("environment-full-disk-access-guide-content")
    }

    private var guideContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(language.text("health.fullDiskAccessGuide"))
                .font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(language.text("health.fdaGuide.intro"))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: "app")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Service.app").font(.system(size: 13, weight: .semibold))
                        Text(language.text("health.fdaGuide.path"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onDrag { NSItemProvider(object: SystemDriver.serviceBundle as NSURL) }
                Text(SystemDriver.serviceBundle.path)
                    .font(.system(size: 11).monospaced())
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if #available(macOS 13.0, *) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { guidePathButtons }
                        VStack(alignment: .leading, spacing: 8) { guidePathButtons }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) { guidePathButtons }
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(scheme == .dark ? 0.07 : 0.04), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 9) {
                stepRow(number: 1, text: language.text("health.fdaGuide.step1"))
                stepRow(number: 2, text: language.text("health.fdaGuide.step2"))
                stepRow(number: 3, text: language.text("health.fdaGuide.step3"))
            }

            if #available(macOS 27.3, *) {
                Divider()
                DisclosureGroup(isExpanded: $showingLatestSteps) {
                    Text(language.text("health.fullDiskAccess27Hint"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                } label: {
                    Text(language.text("health.fdaGuide.latest"))
                        .font(.system(size: 12.5, weight: .medium))
                }
                .tint(WorkspaceView.linkColor(scheme))
            }

            if model.waitingForDiskPermission {
                HStack(alignment: .top, spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(language.text("error.permissionRetryHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(language.text("button.done")) { close() }
                    .buttonStyle(ConsoleButtonStyle(prominent: false))
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("environment-full-disk-access-guide-close")
                Button(language.text("health.fullDiskAccessOpen"), action: model.openDiskPermission)
                    .buttonStyle(ConsoleButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("health-fda-guide-open")
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var guidePathButtons: some View {
        Button(language.text(copiedPath ? "health.pathCopied" : "error.copyServicePath")) {
            model.copyMountHelperPath()
            copiedPath = true
            Task {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                copiedPath = false
            }
        }
        .buttonStyle(ConsoleButtonStyle(prominent: false))
        .accessibilityIdentifier("health-fda-guide-copy")
        Button(language.text("error.revealService"), action: model.revealMountService)
            .buttonStyle(ConsoleButtonStyle(prominent: false))
            .accessibilityIdentifier("health-fda-guide-reveal")
    }

    private func stepRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(verbatim: String(number))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(WorkspaceView.tint, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func close() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }
}

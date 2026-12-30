import AppKit
import Darwin
import EzNTFSCore
import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    var usesNativeToolbar = false
    @Environment(\.colorScheme) private var scheme
    @State private var settingsPresented = false
    @State private var errorDetailsPresented = false

    private var language: AppLanguage { model.language }

    static let tint = Color(red: 0.035, green: 0.36, blue: 0.80)

    static func readyColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.47, green: 0.83, blue: 0.63) : Color(red: 0.13, green: 0.42, blue: 0.28)
    }

    static func alertColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1.0, green: 0.74, blue: 0.35) : Color(red: 0.60, green: 0.32, blue: 0.02)
    }

    static func linkColor(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.45, green: 0.66, blue: 1.0) : tint
    }

    private var showsError: Bool { model.isError && model.message != nil }

    var body: some View {
        VStack(spacing: 0) {
            if let warning = model.driverWarnings.first, model.message?.key.hasPrefix("error.recovery") != true {
                errorBanner(language.resolve(warning.message), warning: warning)
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
            } else if showsError, let message = model.message.map(language.resolve) {
                errorBanner(message)
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    #if EZNTFS_MONTEREY_PREVIEW
                    if model.attachedTestImage == nil { testImageCard }
                    #endif
                    if model.disks.isEmpty {
                        volumeCard
                    } else {
                        ForEach(model.disks) { disk in
                            diskRow(disk)
                        }
                    }
                    if model.activity == .copying { copyProgress }
                    if model.activity == .verifying { recoveryProgress }
                    if let receipt = model.visibleReceipt { receiptRow(receipt) }
                    if !showsError, model.driverWarnings.isEmpty, let message = model.message.map(language.resolve),
                       model.activity != .copying || (model.progress != nil && model.cancellationRequested) {
                        notice(message)
                    }
                }
                .padding([.horizontal, .bottom], 22)
                .padding(.top, showsError ? 12 : 22)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .sheet(isPresented: $model.diskPermissionGuidePresented) { DiskAccessGuideView(model: model) }
        }
        .frame(minWidth: 565, idealWidth: 660, maxWidth: .infinity,
               minHeight: 368, maxHeight: .infinity, alignment: .topLeading)
        .background(scheme == .dark ? Color(nsColor: .windowBackgroundColor) : .white)
        .tint(Self.tint)
        .environment(\.locale, language.locale)
        .sheet(isPresented: $model.dependencySheetPresented) { DependencyHealthView(model: model) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !usesNativeToolbar { settingsButton }
            }
        }
    }

    private var settingsButton: some View {
        Button {
            settingsPresented.toggle()
        } label: {
            TablerIcon.settings.view()
        }
        .accessibilityLabel(language.text("settings.title"))
        .accessibilityIdentifier("workspace-settings")
        .help(language.text("settings.title"))
        .popover(isPresented: $settingsPresented, arrowEdge: .top) {
            WorkspaceSettingsView(model: model) { settingsPresented = false }
        }
    }

    private var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: 13) }

    private var cardFill: Color {
        Self.tint.opacity(scheme == .dark ? 0.085 : 0.025)
    }

    private var diskMark: some View {
        DriveMark(size: 26)
            .accessibilityHidden(true)
            .foregroundStyle(scheme == .dark ? Color(red: 0.48, green: 0.70, blue: 1) : Self.tint)
            .frame(width: 42, height: 42)
            .background(Self.tint.opacity(scheme == .dark ? 0.18 : 0.085),
                        in: RoundedRectangle(cornerRadius: 10))
    }

    #if EZNTFS_MONTEREY_PREVIEW
    private var testImageCard: some View {
        HStack(spacing: 14) {
            diskMark
            VStack(alignment: .leading, spacing: 4) {
                Text(language.text("testImage.title")).font(.callout.weight(.semibold))
                Text(language.text("testImage.intro")).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            action(language.text(model.testImageFingerprint == nil ? "testImage.connect" : "testImage.reconnect"),
                   icon: .mount, prominent: true, identifier: "connect-test-image", method: model.connectTestImage)
                .disabled(model.activity != nil || model.preparingDependency)
        }
        .padding(14)
        .background(cardFill, in: cardShape)
        .overlay { cardShape.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false) }
    }
    #endif

    private func diskRow(_ disk: ExternalVolume) -> some View {
        let busy = model.activity != nil
        let name = model.diskLabel(disk)
        let restriction = model.automaticMountRestriction(for: disk)
        let totalBytes = Int64(clamping: disk.fingerprint.partitionBytes)
        let capacity = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                diskMark
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle)
                        .help(name)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        Text("\(diskTransport(disk)) · NTFS · \(capacity) · \(disk.partition)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        statusBadge(diskState(disk))
                    }
                }
                Spacer(minLength: 10)
                Toggle(language.text("disk.autoMount"), isOn: automaticMountBinding(for: disk))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.callout)
                    .fixedSize()
                    .accessibilityLabel(language.text("disk.autoMountLabel", name))
                    .accessibilityIdentifier("auto-mount-\(disk.partition)")
                    .help(restriction ?? language.text("disk.autoMountHelp"))
                    .disabled(busy || restriction != nil)
            }

            if let available = disk.mount?.availableCapacity, available >= 0,
               totalBytes > 0, available <= totalBytes {
                capacityUsage(total: totalBytes, available: available)
            }

            if model.needsRecoveryVerification(disk), model.driverWarnings.first?.scope != .volume(disk.connection) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(language.text("disk.recoveryHelp"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(language.text("disk.recoverySourceHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    action(language.text("disk.verifyCopy"), icon: .checked,
                           identifier: "verify-copy-\(disk.partition)") {
                        model.verifyCopy()
                    }.disabled(busy)
                }
            }

            Divider()

            if #available(macOS 13.0, *) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { diskActions(disk, busy: busy, horizontal: true) }
                    VStack(alignment: .leading, spacing: 8) { diskActions(disk, busy: busy, horizontal: false) }
                }
            } else {
                HStack(spacing: 8) { diskActions(disk, busy: busy, horizontal: true) }
            }
            if model.activity == .copying, model.selection == disk.id {
                action(language.text("copy.cancel"), identifier: "copy-cancel", method: model.cancelCopy)
                    .disabled(model.cancellationRequested)
            }
        }
        .padding(14)
        .background(cardFill, in: cardShape)
        .overlay { cardShape.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false) }
        .contentShape(cardShape)
        .onTapGesture { model.select(disk.id) }
    }

    @ViewBuilder
    private func diskActions(_ disk: ExternalVolume, busy: Bool, horizontal: Bool) -> some View {
        let pendingRecovery = model.needsRecoveryVerification(disk)
        if !disk.isWritable {
            if pendingRecovery {
                action(language.text("disk.verifyRecover"), icon: .refresh, prominent: true,
                       identifier: "verify-recover-\(disk.partition)", minLabelWidth: 98) {
                    model.verifyAndRecover(diskID: disk.id)
                }.disabled(busy || !model.canVerifyAndRecover(disk))
            } else {
                action(language.text("disk.mount"), icon: .mount, prominent: true,
                       identifier: "mount-\(disk.partition)", minLabelWidth: 98) {
                    model.startMount(diskID: disk.id)
                }.disabled(busy || model.isPaused(disk) || !disk.canMountReadWrite)
            }
        }
        action(language.text("disk.finder"), icon: .folder, prominent: disk.isWritable,
               identifier: "finder-\(disk.partition)", minLabelWidth: disk.isWritable ? 98 : nil) {
            model.select(disk.id); model.showVolume()
        }.disabled(busy || !model.canOpenInFinder(disk))
        if disk.isWritable {
            writableDiskAction(disk, busy: busy || model.isPaused(disk))
        }
        if horizontal { Spacer(minLength: 8) }
        action(language.text("disk.eject"), icon: .eject, identifier: "eject-\(disk.partition)") {
            model.eject(diskID: disk.id)
        }.disabled(busy || model.isConfirmingMountOnDevice(disk)).help(language.text("disk.ejectHelp"))
    }

    private func diskTransport(_ disk: ExternalVolume) -> String {
        #if EZNTFS_MONTEREY_PREVIEW
        if model.isManagedTestImage(disk) { return language.text("testImage.title") }
        #endif
        return disk.transport
    }

    @ViewBuilder
    private func writableDiskAction(_ disk: ExternalVolume, busy: Bool) -> some View {
        #if EZNTFS_MONTEREY_PREVIEW
        if model.isManagedTestImage(disk) {
            action(language.text("testImage.verify"), icon: .checked, identifier: "verify-test-image") {
                model.verifyTestImage(disk)
            }.disabled(busy)
        } else {
            copyAction(disk, busy: busy)
        }
        #else
        copyAction(disk, busy: busy)
        #endif
    }

    private func copyAction(_ disk: ExternalVolume, busy: Bool) -> some View {
        action(language.text("copy.action"), icon: .copy, identifier: "copy-\(disk.partition)") {
            model.select(disk.id); model.chooseCopy()
        }
        .help(language.text("copy.help"))
        .disabled(busy)
    }

    private func capacityUsage(total: Int64, available: Int64) -> some View {
        let used = total - available
        let usedText = ByteCountFormatter.string(fromByteCount: used, countStyle: .file)
        let availableText = ByteCountFormatter.string(fromByteCount: available, countStyle: .file)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(language.text("disk.used", usedText))
                Spacer(minLength: 8)
                Text(language.text("disk.available", availableText))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            ProgressView(value: Double(used), total: Double(total))
                .progressViewStyle(ConsoleProgressStyle())
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func statusBadge(_ status: (label: String, color: Color)) -> some View {
        HStack(spacing: 4) {
            Circle()
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(status.label).font(.caption.weight(.medium))
        }
        .lineLimit(1)
        .foregroundStyle(status.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(status.color.opacity(scheme == .dark ? 0.14 : 0.085), in: Capsule())
        .fixedSize()
    }

    private func diskState(_ disk: ExternalVolume) -> (label: String, color: Color) {
        if model.activityVolume == disk.id, model.activity == .mounting { return (language.text("disk.mounting"), .secondary) }
        if model.activityVolume == disk.id, model.activity == .ejecting { return (language.text("disk.ejecting"), .secondary) }
        if model.needsRecoveryVerification(disk) { return (language.text("disk.recoveryPending"), .orange) }
        if model.isMountConfirmationPending(disk) { return (language.text("disk.mountConfirmationPending"), .orange) }
        if model.isPaused(disk) { return (language.text("disk.attention"), .red) }
        if model.isWaitingForMount(disk) { return (language.text("disk.waitingMount"), .secondary) }
        if disk.isWritable { return (language.text("disk.writable"), readyColor) }
        guard let mount = disk.mount else { return (language.text("disk.unmounted"), .secondary) }
        let caution = scheme == .dark ? Color.yellow : Color(red: 0.56, green: 0.32, blue: 0.04)
        return (mount.readOnly ? language.text("disk.readOnly") : language.text("disk.otherDriver"), caution)
    }

    private func errorBanner(_ message: String, warning: AppModel.DriverWarning? = nil) -> some View {
        HStack(alignment: .top, spacing: 10) {
            TablerIcon.error.view(size: 19)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                if let warning {
                    Text(language.text(warning.titleKey)).font(.headline).accessibilityAddTraits(.isHeader)
                } else if model.needsDiskPermission {
                    Text(language.text("error.permissionTitle"))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                Text(message)
                    .font(.callout)
                    .foregroundStyle(model.needsDiskPermission ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("console-message")
                if warning == nil, let recovery = mountRecoveryText {
                    Text(recovery)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let warning {
                    HStack(spacing: 8) {
                        if model.canRetryEjectWarning(warning) {
                            Button(language.text("error.retryEject"), action: model.retryFailedEject)
                                .buttonStyle(.borderedProminent)
                        }
                        Button(language.text(warning.needsVerification ? "button.dismissNotice" : "button.ok"),
                               action: model.acknowledgeDriverWarning)
                        technicalDetails(warning.detail, summary: message)
                    }
                    .controlSize(.small)
                } else if model.needsDiskPermission {
                    permissionActions(summary: message)
                } else {
                    if model.needsExtensionApproval {
                        Button(language.text(extensionApprovalLabel), action: model.openExtensionApproval)
                            .buttonStyle(.borderedProminent)
                    }
                    if isMountNotReadyMessage {
                        Button(language.text("error.openEnvironment")) { model.openDependencyHealth() }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("error-open-environment")
                    }
                    HStack(spacing: 12) {
                        if model.canRetryEject {
                            Button(language.text("error.retryEject"), action: model.retryFailedEject)
                                .buttonStyle(.borderedProminent)
                        }
                        if canRetryMount {
                            Button(language.text(retryMountLabel), action: model.retryFailedMount)
                                .buttonStyle(.bordered)
                                .disabled(model.activity != nil)
                        }
                        if !isMountNotReadyMessage {
                            Button(language.text("error.openEnvironment")) { model.openDependencyHealth() }
                                .buttonStyle(ConsoleLinkButtonStyle())
                                .tint(WorkspaceView.linkColor(scheme))
                                .accessibilityIdentifier("error-open-environment")
                        }
                        if let diagnostic = model.diagnostic {
                            technicalDetails(diagnostic, summary: message, status: mountRecoveryText)
                        }
                    }
                    .controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orange.opacity(scheme == .dark ? 0.11 : 0.07), in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11).strokeBorder(Color.orange.opacity(0.26))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("error-banner")
    }

    private var canRetryMount: Bool {
        guard let id = model.failedMountID, let disk = model.disks.first(where: { $0.id == id }) else { return false }
        return disk.canMountReadWrite || model.isMountConfirmationPending(disk)
    }

    private var retryMountLabel: String {
        if let id = model.failedMountID, let disk = model.disks.first(where: { $0.id == id }),
           model.isMountConfirmationPending(disk) {
            return "error.retryMountConfirmation"
        }
        return "error.retryMount"
    }

    private var isMountNotReadyMessage: Bool {
        model.message?.key == "health.mountNotReady"
    }

    private var extensionApprovalLabel: String {
        if #available(macOS 13.0, *) { return language.text("health.action.openPrivacy") }
        return language.text("health.securitySettings")
    }

    private var mountRecoveryText: String? {
        if let id = model.failedMountID, model.disks.first(where: { $0.id == id })?.mount?.readOnly == true {
            return language.text("error.mountReadOnlyAvailable")
        }
        guard let recovery = model.mountRecovery else { return nil }
        return language.text(recovery == .unconfirmed ? "error.mountReadOnlyUnconfirmed" : "error.mountReadOnlyAvailable")
    }

    private func permissionActions(summary: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if canRetryMount || model.waitingForDiskPermission {
                HStack(spacing: 6) {
                    if model.waitingForDiskPermission { ProgressView().controlSize(.small) }
                    Text(language.text("error.permissionRetryHint"))
                }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if #available(macOS 13.0, *) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { permissionButtons() }
                    VStack(alignment: .leading, spacing: 8) { permissionButtons() }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) { permissionButtons() }
            }
            HStack(spacing: 14) {
                Button(language.text("health.fdaGuideLink")) { model.diskPermissionGuidePresented = true }
                    .buttonStyle(ConsoleLinkButtonStyle())
                    .tint(WorkspaceView.linkColor(scheme))
                    .accessibilityIdentifier("permission-open-guide")
                if let diagnostic = model.diagnostic {
                    technicalDetails(diagnostic, summary: summary, status: mountRecoveryText)
                }
            }
            .font(.callout)
        }
        .padding(.top, 3)
    }

    @ViewBuilder
    private func permissionButtons() -> some View {
        action(language.text("health.fullDiskAccessOpen"), icon: .settings, prominent: true,
               identifier: "permission-open-settings", method: model.openDiskPermission)
        if canRetryMount && !model.waitingForDiskPermission {
            action(language.text("error.retryMount"), icon: .refresh,
                   identifier: "permission-retry-mount", method: model.retryFailedMount)
                .disabled(model.activity != nil)
        }
    }

    private func technicalDetails(_ diagnostic: String, summary: String, status: String? = nil) -> some View {
        let issue = Mounting.mountPointFailure(in: Mounting.failureParts(diagnostic).cause)
        return Button(language.text("error.technical")) { errorDetailsPresented.toggle() }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("error-technical-details")
            .popover(isPresented: $errorDetailsPresented) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(summary).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if let status { Text(status).foregroundStyle(.secondary) }
                    if let issue {
                        Text(language.text("error.mountPointPath", issue.path))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if let advice = mountPointAdvice(issue.conflict, code: issue.code) {
                            Text(advice).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    DisclosureGroup(language.text("error.rawDiagnostic")) {
                        ScrollView {
                            Text(diagnostic)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 90)
                    }
                    Button(language.text("error.copyDiagnostic")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(diagnostic, forType: .string)
                    }
                    if model.needsDiskPermission {
                        Button(language.text("error.copyServicePath"), action: model.copyMountHelperPath)
                    }
                }
                .frame(width: 340, alignment: .leading)
                .padding(14)
            }
    }

    private func mountPointAdvice(_ conflict: Mounting.MountPointConflict?, code: Int32) -> String? {
        switch (conflict, code) {
        case (.mountedVolume, _): return language.text("error.mountPointEjectOther")
        case (.symbolicLink, _), (.existingItem, _): return language.text("error.mountPointKeepItem")
        case (_, EEXIST), (_, EBUSY): return language.text("error.mountPointTryAgain")
        default: return nil
        }
    }

    private func notice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            TablerIcon.information.view(size: 17)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("console-message")
                if let diagnostic = model.diagnostic {
                    DisclosureGroup(language.text("error.technical")) {
                        ScrollView {
                            Text(diagnostic)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 84)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
    }

    private var volumeCard: some View {
        HStack(spacing: 12) {
            diskMark
            VStack(alignment: .leading, spacing: 4) {
                Text(model.waitingToDisconnect ? language.text("disk.ejected") : language.text("disk.connect"))
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("volume-status")
                if model.waitingToDisconnect {
                    Text(language.text("disk.disconnect")).font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(cardFill, in: cardShape)
        .overlay { cardShape.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false) }
    }

    private var copyProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.progress?.stage == .checking ? language.text("copy.checking") : language.text("copy.copying"))
                    .font(.system(size: 19, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if let progress = model.progress {
                    Text(language.text(
                        "copy.fileCount",
                        min(progress.filesCompleted + 1, progress.fileCount).formatted(.number.locale(language.locale)),
                        progress.fileCount.formatted(.number.locale(language.locale))
                    ))
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if let progress = model.progress {
                Text(progress.name).lineLimit(1).help(progress.name)
                    .font(.callout).foregroundStyle(.secondary)
                ProgressView(value: Double(progress.bytesDone), total: Double(max(1, progress.fileBytes)))
                    .progressViewStyle(ConsoleProgressStyle())
                    .accessibilityLabel(progress.stage == .checking ? language.text("copy.verifyProgress") : language.text("copy.writeProgress"))
            } else {
                Text(model.message.map(language.resolve) ?? language.text("copy.scanning")).font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("copy-progress")
    }

    private var recoveryProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language.text("recovery.title"))
                    .font(.system(size: 19, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            if let stage = model.verificationStage {
                Text(language.text(stage)).font(.callout).foregroundStyle(.secondary)
            }
            ProgressView()
                .progressViewStyle(ConsoleProgressStyle())
                .accessibilityLabel(language.text("recovery.progress"))
            action(language.text("recovery.cancel"), identifier: "recovery-cancel", minLabelWidth: 98) {
                model.cancelRecovery()
            }.disabled(model.verificationStage == "recovery.stageCancelling")
        }
        .accessibilityIdentifier("recovery-progress")
    }

    private func receiptRow(_ receipt: CopyReceipt) -> some View {
        HStack {
            Label { Text(language.text("copy.verified", receipt.files.formatted(.number.locale(language.locale)))) } icon: {
                TablerIcon.checked.view(size: 19).foregroundStyle(readyColor)
            }
            .font(.callout.weight(.medium))
            Spacer()
            action(language.text("copy.reveal"), identifier: "copy-reveal", method: model.revealReceipt)
        }
        .accessibilityIdentifier("copy-receipt")
    }

    private func automaticMountBinding(for disk: ExternalVolume) -> Binding<Bool> {
        Binding(get: { model.automaticMountEnabled(for: disk) },
                set: { model.setDiskAutomaticMount($0, diskID: disk.id) })
    }

    private var readyColor: Color {
        Self.readyColor(scheme)
    }
}

struct WorkspaceSettingsView: View {
    @ObservedObject var model: AppModel
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme
    private var language: AppLanguage { model.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionHeader("settings.section.mount")
            VStack(spacing: 11) {
                settingToggle(
                    language.text("settings.autoMount"), detail: language.text(
                        AppModel.automaticallyMountsNewDisks ? "settings.autoMountConnectedHint" : "settings.autoMountHint"
                    ), identifier: "auto-mount-global",
                    isOn: Binding(get: { model.autoMount }, set: { model.setAutomatic($0) })
                )
                .disabled(model.activity != nil)
                if #available(macOS 13.0, *) {
                    settingToggle(language.text("settings.login"), detail: model.loginStatus == .requiresApproval
                                  ? language.text("settings.loginHint") : nil,
                                  identifier: "login-open", isOn: Binding(
                                    get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                                    set: { model.setLogin($0) }
                                  ))
                    if model.loginStatus == .requiresApproval {
                        Button(language.text("health.action.reopenService"), action: model.openLoginItems)
                    }
                } else {
                    Button(language.text("settings.legacyLoginItems"), action: model.openLegacyLoginItems)
                        .help(language.text("settings.legacyLoginHint"))
                }
                if let disk = model.selected {
                    Divider()
                    let restriction = model.automaticMountRestriction(for: disk)
                    settingToggle(language.text("settings.diskAutoMount"), detail: restriction ?? disk.name,
                                  identifier: "disk-auto-mount", isOn: Binding(
                                    get: { model.automaticMountEnabled(for: disk) },
                                    set: { model.setDiskAutomaticMount($0, diskID: disk.id) }
                                  ))
                        .disabled(model.activity != nil || restriction != nil)
                }
            }
            Divider()
            sectionHeader("settings.section.transfer")
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(language.text("settings.transferSize"))
                        .font(.callout.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Picker(language.text("settings.transferSize"), selection: Binding(
                        get: { model.transferSize }, set: { model.setTransferSize($0) }
                    )) {
                        Text(language.text("settings.transferExtraLarge")).tag(TransferSize.extraLarge)
                        Text(language.text("settings.transferLarge")).tag(TransferSize.large)
                        Text(language.text("settings.transferStandard")).tag(TransferSize.standard)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("transfer-size")
                }
                .disabled(model.activity != nil)
                Text(language.text("settings.transferDifference"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(language.text("settings.transferApply"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            sectionHeader("settings.section.general")
            HStack(spacing: 12) {
                Text(language.text("settings.language"))
                    .font(.callout.weight(.medium))
                Spacer(minLength: 8)
                Picker(language.text("settings.language"), selection: Binding(
                    get: { model.language }, set: { model.setLanguage($0) }
                )) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(language.name(of: option)).tag(option)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("interface-language")
            }
            Divider()
            environmentRow
            Button {
                Task { await model.refresh() }
            } label: {
                HStack(spacing: 5) {
                    TablerIcon.refresh.view(size: 12)
                    Text(language.text("settings.refresh"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ConsoleLinkButtonStyle())
            .font(.system(size: 12, weight: .medium))
            .tint(WorkspaceView.linkColor(scheme))
            .disabled(model.activity != nil)
            .opacity(model.activity == nil ? 1 : 0.45)
            .accessibilityIdentifier("disk-refresh")
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .tint(WorkspaceView.tint)
        .environment(\.locale, language.locale)
    }

    private func sectionHeader(_ key: String) -> some View {
        Text(language.text(key))
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    /// Entry point to the environment check with a one-line overall status so problems are visible
    /// without opening the sheet first.
    private var environmentRow: some View {
        let presentation = HealthPresentation(model: model)
        let tone = presentation.hero.tone
        let toneColor = tone.color(scheme)
        let title = language.text("health.title")
        return Button {
            dismiss()
            model.openDependencyHealth()
        } label: {
            HStack(spacing: 10) {
                Group {
                    if presentation.hero.spinner {
                        ProgressView().controlSize(.small)
                    } else {
                        presentation.hero.icon.tabler.view(size: 17).foregroundStyle(toneColor)
                    }
                }
                .frame(width: 19, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(presentation.hero.title)
                        .font(.system(size: 11.5))
                        .foregroundStyle(toneColor)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone.fill(scheme), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(tone.border(scheme)).allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dependency-health")
        .accessibilityLabel("\(title), \(presentation.hero.title)")
    }

    private func settingToggle(_ title: String, detail: String?, identifier: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.medium))
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityHint(detail ?? "")
                .accessibilityIdentifier(identifier)
        }
    }
}

@MainActor
private func action(_ title: String, icon: TablerIcon? = nil, prominent: Bool = false,
                    identifier: String, fillsWidth: Bool = false, minLabelWidth: CGFloat? = nil,
                    method: @escaping () -> Void) -> some View {
    Button(action: method) {
        HStack(spacing: 6) {
            if let icon { icon.view(size: 16) }
            Text(title).fixedSize(horizontal: true, vertical: false)
        }
        .frame(minWidth: minLabelWidth, maxWidth: fillsWidth ? .infinity : nil)
    }
    .buttonStyle(ConsoleButtonStyle(prominent: prominent))
    .accessibilityIdentifier(identifier)
}

struct ConsoleProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geometry in
            Capsule().fill(.primary.opacity(0.09))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(WorkspaceView.tint)
                        .frame(width: geometry.size.width * (configuration.fractionCompleted ?? 0))
                }
        }
        .frame(height: 6)
    }
}

struct ConsoleButtonStyle: ButtonStyle {
    let prominent: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 11)
            .frame(minHeight: 34)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .background(prominent ? WorkspaceView.tint : Color.primary.opacity(scheme == .dark ? 0.06 : 0.018), in: shape)
            .overlay {
                if !prominent { shape.strokeBorder(.primary.opacity(0.16)).allowsHitTesting(false) }
            }
            .contentShape(shape)
            .opacity(enabled ? (configuration.isPressed ? 0.70 : 1) : 0.40)
    }
}

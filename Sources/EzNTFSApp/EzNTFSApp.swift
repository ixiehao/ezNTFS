import AppKit
import EzNTFSCore
import SwiftUI

@MainActor
class Lifecycle: NSObject, NSApplicationDelegate {
    private var aboutWindow: AboutWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if case .normal = LaunchMode.current { AppModel.shared.startMonitoring() }
        if LaunchMode.current.isSetup { AppModel.shared.startSetup() }
    }

    func showAboutPanel(model: AppModel) {
        let window = aboutWindow ?? AboutWindow(model: model)
        aboutWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if LaunchMode.current.isSetup { return true }
        sender.setActivationPolicy(.accessory)
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if LaunchMode.current.isPreview { return .terminateNow }
        return AppModel.shared.activity == nil ? .terminateNow : .terminateCancel
    }
}

@main
@MainActor
enum AppEntry {
    static func main() {
        #if !EZNTFS_MONTEREY_PREVIEW && !EZNTFS_MONTEREY
        if #available(macOS 13.0, *) {
            EzNTFSApp.main()
            return
        }
        #endif
        LegacyApplication.run()
    }
}

@available(macOS 13.0, *)
struct EzNTFSApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @StateObject private var model = LaunchMode.current.previewWindow.map { AppModel(preview: $0) }
        ?? LaunchMode.current.healthScenario.map { AppModel(health: $0) } ?? .shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var updates = AppUpdates()

    init() {
        switch LaunchMode.current {
        case .normal, .previewWindow, .healthPreview, .setup:
            return
        case .invalid:
            FileHandle.standardError.write(Data("ezNTFS: Invalid preview arguments.\n".utf8))
            exit(64)
        case let .render(path, sample, dark, narrow):
            Self.renderPreview(path: path, sample: sample, dark: dark, narrow: narrow)
        case let .renderHealth(path, scenario, dark, language):
            Self.renderHealth(path: path, scenario: scenario, dark: dark, language: language)
        case let .renderSettings(path, scenario, dark, language):
            Self.renderSettings(path: path, scenario: scenario, dark: dark, language: language)
        case let .renderGuide(path, dark, language):
            Self.renderGuide(path: path, dark: dark, language: language)
        }
    }

    private static func render(_ view: some View, width: CGFloat, height: CGFloat? = nil,
                               dark: Bool, to path: String) -> Never {
        let scheme: ColorScheme = dark ? .dark : .light
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        var rendered: Data?
        appearance?.performAsCurrentDrawingAppearance {
            let content = view
                .frame(width: width, height: height, alignment: .top)
                .environment(\.colorScheme, scheme)
                .background(scheme == .dark ? Color(red: 0.118, green: 0.118, blue: 0.125) : .white)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            if let image = renderer.cgImage {
                rendered = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            }
        }
        do {
            guard let rendered else { exit(1) }
            try rendered.write(to: URL(fileURLWithPath: path))
            exit(0)
        } catch {
            exit(1)
        }
    }

    static func renderHealth(path: String, scenario: HealthScenario, dark: Bool, language: AppLanguage?) -> Never {
        let model = AppModel(health: scenario)
        if let language { model.setLanguage(language) }
        return render(DependencyHealthView(model: model).environment(\.healthSnapshot, true),
                      width: scenario.opensInSetup ? 600 : 560, dark: dark, to: path)
    }

    /// Settings contains AppKit-backed switches and pop-up buttons, so it is captured through a real
    /// hosting view instead of ImageRenderer (which cannot draw those controls).
    static func renderSettings(path: String, scenario: HealthScenario, dark: Bool, language: AppLanguage?) -> Never {
        let model = AppModel(health: scenario)
        if let language { model.setLanguage(language) }
        _ = NSApplication.shared
        let scheme: ColorScheme = dark ? .dark : .light
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let view = WorkspaceSettingsView(model: model, dismiss: {})
            .environment(\.colorScheme, scheme)
            .background(scheme == .dark ? Color(red: 0.118, green: 0.118, blue: 0.125) : Color.white)
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = appearance
        let fitting = hosting.fittingSize
        hosting.frame = NSRect(x: 0, y: 0, width: max(340, fitting.width), height: fitting.height)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { exit(1) }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            exit(0)
        } catch {
            exit(1)
        }
    }

    static func renderGuide(path: String, dark: Bool, language: AppLanguage?) -> Never {
        let model = AppModel(health: .ready)
        if let language { model.setLanguage(language) }
        return render(DiskAccessGuideView(model: model).environment(\.healthSnapshot, true),
                      width: 480, dark: dark, to: path)
    }

    static func renderPreview(path: String, sample: AppModel.Preview, dark: Bool, narrow: Bool) -> Never {
        let scheme: ColorScheme = dark ? .dark : .light
        let width: CGFloat = narrow ? 565 : 660
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        var rendered: Data?
        appearance?.performAsCurrentDrawingAppearance {
            let view = WorkspaceView(model: AppModel(preview: sample))
                .frame(width: width, height: 368)
                .environment(\.colorScheme, scheme)
                .background(scheme == .dark ? Color(red: 0.118, green: 0.118, blue: 0.125) : .white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.cgImage {
                rendered = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            }
        }
        do {
            guard let rendered else { exit(1) }
            try rendered.write(to: URL(fileURLWithPath: path))
            exit(0)
        } catch {
            exit(1)
        }
    }

    var body: some Scene {
        workspace
        statusMenu
    }

    private var workspace: some Scene {
        Window(model.setup ? model.language.text("setup.title") : "ezNTFS", id: "workspace") {
            if model.setup {
                DependencyHealthView(model: model)
            } else {
                WorkspaceView(model: model)
                    .onAppear { NSApp.setActivationPolicy(.regular) }
            }
        }
        .defaultSize(width: model.setup ? 600 : 660, height: model.setup ? 640 : 560)
        .windowToolbarStyle(.unifiedCompact)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(model.language.text("menu.about")) { lifecycle.showAboutPanel(model: model) }
            }
            CommandMenu(model.language.text("settings.language")) {
                Picker(model.language.text("settings.language"), selection: Binding(
                    get: { model.language }, set: { model.setLanguage($0) }
                )) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(model.language.name(of: option)).tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            CommandGroup(replacing: .help) {
                checkUpdatesButton
                Button(model.language.text("menu.dependencies")) {
                    showWorkspace()
                    model.openDependencyHealth()
                }
                .disabled(model.setup)
                Button(model.language.text("menu.copyReport"), action: model.copyDiagnosticReport)
                viewReleaseButton
            }
        }
    }

    private var statusMenu: some Scene {
        MenuBarExtra(isInserted: .constant(!model.setup)) {
            Button(model.language.text("menu.open"), action: showWorkspace)
            Button(model.menuStatusTitle, action: showWorkspace)
            if let activity = model.menuActivityTitle {
                Text(activity)
            }
            Divider()
            if model.menuInventoryAvailable && model.disks.isEmpty && !model.waitingToDisconnect {
                Text(model.language.text("menu.noVolumes"))
            }
            ForEach(model.disks) { disk in
                Menu(model.menuDiskLabel(disk)) {
                    if model.needsRecoveryVerification(disk) {
                        Button(model.language.text("disk.verifyRecover")) {
                            showWorkspace()
                            model.verifyAndRecover(diskID: disk.id)
                        }
                        .disabled(!model.canVerifyAndRecover(disk))
                    } else if !disk.isWritable {
                        Button(model.language.text("disk.mount")) {
                            model.startMount(diskID: disk.id)
                            if model.activity == nil { showWorkspace() }
                        }
                        .disabled(!disk.canMountReadWrite || model.isPaused(disk) || model.activity != nil)
                    }
                    Button(model.language.text("disk.finder")) { model.showVolume(diskID: disk.id) }
                        .disabled(!model.canOpenInFinder(disk) || model.activity != nil)
                    Button(model.language.text("disk.eject")) { model.eject(diskID: disk.id) }
                        .disabled(model.activity != nil || model.isConfirmingMountOnDevice(disk))
                }
            }
            Divider()
            Button(model.language.text("menu.dependencies")) {
                showWorkspace()
                model.openDependencyHealth()
            }
            Button(model.language.text("menu.copyReport"), action: model.copyDiagnosticReport)
            checkUpdatesButton
            viewReleaseButton
            Button(model.language.text("menu.about")) { lifecycle.showAboutPanel(model: model) }
            Button(model.language.text("menu.quit")) { NSApp.terminate(nil) }
                .disabled(model.activity != nil)
        } label: {
            HStack(spacing: 3) {
                IconTemplate.view(named: model.menuStatusIcon, width: 19, height: 15)
                if !model.disks.isEmpty { Text(String(model.disks.count)).monospacedDigit() }
            }
            .accessibilityLabel(model.menuAccessibilityTitle)
        }
        .menuBarExtraStyle(.menu)
    }

    private func showWorkspace() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "workspace")
        NSApp.activate(ignoringOtherApps: true)
    }

    private var checkUpdatesButton: some View {
        Button(model.language.text("update.check")) {
            Task { await updates.check(language: model.language) }
        }
        .disabled(updates.checking)
    }

    @ViewBuilder private var viewReleaseButton: some View {
        if let availableRelease = updates.availableRelease {
            Button(model.language.text("update.releasePage")) { NSWorkspace.shared.open(availableRelease) }
        }
    }

}

@MainActor
final class AppUpdates: ObservableObject {
    @Published private(set) var checking = false
    @Published private(set) var availableRelease: URL?

    func check(language: AppLanguage) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let result = await ReleaseCheck.latest(installedVersion: installedVersion)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = language.text("update.title")
        let page: URL?
        switch result {
        case .updateAvailable(let version, let url):
            availableRelease = url
            alert.informativeText = language.text("update.available", version, installedVersion)
            alert.addButton(withTitle: language.text("update.releasePage"))
            alert.addButton(withTitle: language.text("update.later"))
            page = url
        case .upToDate:
            availableRelease = nil
            alert.informativeText = language.text("update.current", installedVersion)
            page = nil
        case .noPublicRelease:
            availableRelease = nil
            alert.informativeText = language.text("update.noRelease")
            page = nil
        case .rateLimited:
            alert.informativeText = language.text("update.rateLimited")
            page = nil
        case .offline:
            alert.informativeText = language.text("update.offline")
            page = nil
        case .unavailable:
            alert.informativeText = language.text("update.failed")
            page = nil
        }
        if page == nil { alert.addButton(withTitle: language.text("button.ok")) }
        let response: NSApplication.ModalResponse
        if let window = NSApp.mainWindow, window.isVisible, window.attachedSheet == nil {
            response = await alert.beginSheetModal(for: window)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            response = alert.runModal()
        }
        if response == .alertFirstButtonReturn, let page { NSWorkspace.shared.open(page) }
    }
}

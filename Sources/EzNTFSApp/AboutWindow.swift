import AppKit
import Combine
import EzNTFSCore
import SwiftUI

@MainActor
final class AboutWindow: NSWindow {
    private var languageObserver: AnyCancellable?

    init(model: AppModel) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        let hosting = NSHostingView(rootView: AboutView(model: model))
        contentView = hosting
        setContentSize(hosting.fittingSize)
        center()
        languageObserver = model.$language.sink { [weak self] language in
            self?.title = language.text("menu.about")
        }
    }
}

private struct AboutView: View {
    @ObservedObject var model: AppModel
    @State private var showingLicenses = false
    @State private var copied = false

    private var language: AppLanguage { model.language }
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

    private var website: URL {
        let home = URL(string: "https://ixiehao.github.io/ezNTFS/")!
        let path = switch language.locale.identifier {
        case "zh-Hans": "zh"
        case "zh-Hant": "zh-tw"
        case "fr", "ru", "es", "ja", "ko": language.locale.identifier
        default: ""
        }
        return path.isEmpty ? home : home.appendingPathComponent(path, isDirectory: true)
    }

    var body: some View {
        VStack(spacing: 15) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("ezNTFS")
                    .font(.system(size: 24, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let version = version ?? build {
                    versionRow(version)
                }
            }

            Text(language.text("about.description"))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Link(language.text("about.website"), destination: website)
                Link(language.text("about.source"), destination: ReleaseCheck.projectPage)
                Link(language.text("about.feedback"),
                     destination: ReleaseCheck.projectPage.appendingPathComponent("issues/new/choose"))
            }

            HStack(spacing: 8) {
                developerCredit
                Button(language.text("about.license")) { showingLicenses = true }
                    .buttonStyle(.link)
            }
            .font(.caption)
        }
        .font(.callout)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .frame(width: 352, height: 264)
        .sheet(isPresented: $showingLicenses) { AboutLicensesView(model: model) }
    }

    private var developerCredit: some View {
        let author = "ixiehao"
        let credit = language.text("about.developer", author)
        let profile = ReleaseCheck.projectPage.deletingLastPathComponent()
        return HStack(spacing: 0) {
            if let name = credit.range(of: author) {
                Text(credit[..<name.lowerBound]).foregroundStyle(.secondary)
                Link(author, destination: profile)
                Text(credit[name.upperBound...]).foregroundStyle(.secondary)
            } else {
                Link(credit, destination: profile)
            }
        }
    }

    private func versionRow(_ version: String) -> some View {
        let distinctBuild = build == version ? nil : build
        let displayVersion = distinctBuild.map { language.text("about.versionBuild", version, $0) }
            ?? language.text("about.version", version)
        return HStack(spacing: 8) {
            Text(displayVersion)
                .foregroundStyle(.secondary)
            Button(language.text(copied ? "about.versionCopied" : "about.copyVersion")) {
                let value = distinctBuild.map { "ezNTFS \(version) (\($0))" } ?? "ezNTFS \(version)"
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                copied = pasteboard.setString(value, forType: .string)
            }
            .controlSize(.small)
            .accessibilityLabel(language.text("about.copyVersion"))
            .accessibilityValue(copied ? language.text("about.versionCopied") : "")
        }
        .task(id: copied) {
            if copied, (try? await Task.sleep(nanoseconds: 1_800_000_000)) != nil {
                copied = false
            }
        }
    }
}

private struct AboutLicensesView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private var language: AppLanguage { model.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(language.text("about.license"))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Group {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ezNTFS").font(.headline)
                    license("MIT", resource: "ezNTFS-LICENSE.txt")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("NTFS-3G").font(.headline)
                    HStack(spacing: 12) {
                        license("GPL-2.0-or-later", resource: "NTFS-3G-COPYING.txt")
                        if let library = Bundle.main.url(forResource: "NTFS-3G-COPYING.LIB", withExtension: "txt") {
                            Button("libntfs-3g") { NSWorkspace.shared.open(library) }
                                .buttonStyle(.link)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tabler Icons").font(.headline)
                    license("MIT", resource: "Tabler-Icons-LICENSE.txt")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("macFUSE").font(.headline)
                    Text(language.text("about.macFUSE"))
                }
            }

            HStack {
                Link(language.text("about.componentDetails"),
                     destination: ReleaseCheck.projectPage.appendingPathComponent("blob/main/docs/THIRD_PARTY.md"))
                Spacer(minLength: 12)
                Button(language.text("about.close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .font(.callout)
        .padding(24)
        .frame(width: 352, alignment: .leading)
    }

    @ViewBuilder private func license(_ title: String, resource: String) -> some View {
        if let url = Bundle.main.url(forResource: resource, withExtension: nil) {
            Button(title) { NSWorkspace.shared.open(url) }
                .buttonStyle(.link)
        } else {
            Text(title)
        }
    }
}

import SwiftUI

@MainActor
extension HealthTone {
    /// Foreground tone that keeps at least 4.5:1 contrast on window and card backgrounds.
    func color(_ scheme: ColorScheme) -> Color {
        switch self {
        case .ready:
            return WorkspaceView.readyColor(scheme)
        case .attention:
            return scheme == .dark ? Color(red: 1.0, green: 0.74, blue: 0.35) : Color(red: 0.60, green: 0.32, blue: 0.02)
        case .problem:
            return scheme == .dark ? Color(red: 1.0, green: 0.48, blue: 0.43) : Color(red: 0.74, green: 0.15, blue: 0.11)
        case .accent:
            return WorkspaceView.linkColor(scheme)
        case .neutral:
            return Color.secondary
        }
    }

    func fill(_ scheme: ColorScheme) -> Color {
        color(scheme).opacity(scheme == .dark ? 0.13 : 0.06)
    }

    func border(_ scheme: ColorScheme) -> Color {
        color(scheme).opacity(scheme == .dark ? 0.30 : 0.24)
    }
}

extension HealthRow.Icon {
    var tabler: TablerIcon {
        switch self {
        case .checked: return .checked
        case .error: return .error
        case .pending: return .pending
        }
    }
}

/// Text-only link button used by the environment check and related prompts.
/// Unlike the system link style it renders in ImageRenderer snapshots and matches the console palette.
struct ConsoleLinkButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(WorkspaceView.linkColor(scheme).opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.45))
            .contentShape(Rectangle())
    }
}

/// Small indeterminate indicator. Uses the native control in the app and a static arc in snapshots,
/// because ImageRenderer cannot draw AppKit-backed progress views.
struct HealthSpinner: View {
    var snapshot: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if snapshot {
            Circle()
                .trim(from: 0.08, to: 0.72)
                .stroke(WorkspaceView.linkColor(scheme), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .frame(width: 14, height: 14)
                .accessibilityLabel("…")
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

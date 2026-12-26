import Foundation

enum LaunchMode {
    case normal
    case setup
    case previewWindow(AppModel.Preview)
    case healthPreview(HealthScenario)
    case render(path: String, AppModel.Preview, dark: Bool, narrow: Bool)
    case renderHealth(path: String, scenario: HealthScenario, dark: Bool, language: AppLanguage?)
    case renderSettings(path: String, scenario: HealthScenario, dark: Bool, language: AppLanguage?)
    case renderGuide(path: String, dark: Bool, language: AppLanguage?)
    case invalid

    static let current: LaunchMode = Bundle.main.object(forInfoDictionaryKey: "EZNTFSSetup") as? Bool == true
        ? .setup : parse(Array(CommandLine.arguments.dropFirst()))

    var isSetup: Bool {
        if case .setup = self { return true }
        return false
    }

    var isPreview: Bool {
        switch self {
        case .previewWindow, .healthPreview, .render, .renderHealth, .renderSettings, .renderGuide:
            return true
        default:
            return false
        }
    }

    var healthScenario: HealthScenario? {
        if case .healthPreview(let scenario) = self { return scenario }
        return nil
    }

    static func parse(_ arguments: [String]) -> LaunchMode {
        if arguments.contains(where: {
            $0.hasPrefix("--preview-window=") || $0.hasPrefix("--render-preview=")
                || $0.hasPrefix("--preview-health=") || $0.hasPrefix("--render-health=")
                || $0.hasPrefix("--render-settings=") || $0.hasPrefix("--render-guide=")
        }) {
            return .invalid
        }
        let commands = ["--preview-window", "--render-preview", "--preview-health",
                        "--render-health", "--render-settings", "--render-guide"]
        guard let index = arguments.firstIndex(where: { commands.contains($0) }) else {
            return .normal
        }
        let command = arguments[index]
        let options = Array(arguments.dropFirst(index + 1))
        switch command {
        case "--preview-window":
            guard options.count == 1, let sample = AppModel.Preview(rawValue: options[0]) else { return .invalid }
            return .previewWindow(sample)
        case "--render-preview":
            guard let path = options.first, !path.isEmpty, !path.hasPrefix("--") else { return .invalid }
            let sample = options.count > 1 ? AppModel.Preview(rawValue: options[1]) : .ready
            let flags = options.dropFirst(2)
            guard let sample, flags.allSatisfy({ $0 == "dark" || $0 == "narrow" }) else { return .invalid }
            return .render(path: path, sample, dark: flags.contains("dark"), narrow: flags.contains("narrow"))
        default:
            return parseStateCommand(command, options)
        }
    }

    private static func parseStateCommand(_ command: String, _ options: [String]) -> LaunchMode {
        if command == "--preview-health" {
            guard options.count == 1, let scenario = HealthScenario(rawValue: options[0]) else { return .invalid }
            return .healthPreview(scenario)
        }
        guard let path = options.first, !path.isEmpty, !path.hasPrefix("--") else { return .invalid }
        var scenario: HealthScenario = .ready
        var dark = false
        var language: AppLanguage?
        for option in options.dropFirst() {
            if option == "dark" {
                dark = true
            } else if let value = AppLanguage(rawValue: option), value != .system {
                language = value
            } else if command != "--render-guide", let value = HealthScenario(rawValue: option) {
                scenario = value
            } else {
                return .invalid
            }
        }
        switch command {
        case "--render-health":
            return .renderHealth(path: path, scenario: scenario, dark: dark, language: language)
        case "--render-settings":
            return .renderSettings(path: path, scenario: scenario, dark: dark, language: language)
        case "--render-guide":
            return .renderGuide(path: path, dark: dark, language: language)
        default:
            return .invalid
        }
    }

    var previewWindow: AppModel.Preview? {
        if case .previewWindow(let sample) = self { return sample }
        return nil
    }
}

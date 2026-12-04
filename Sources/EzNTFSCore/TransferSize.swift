import Foundation

public enum TransferSize: Int, Codable, CaseIterable, Sendable {
    case standard = 1_048_576
    case large = 4_194_304
    case extraLarge = 8_388_608

    public static func load(from defaults: UserDefaults) -> Self {
        Self(rawValue: defaults.integer(forKey: "transferSize")) ?? .large
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "transferSize")
    }
}

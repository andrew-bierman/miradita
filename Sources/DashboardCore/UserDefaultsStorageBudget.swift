import Foundation

/// Preflights the complete post-write preferences domain, not one layout or key.
/// tvOS warns at 512 KiB and terminates the app at 1 MiB. Keep headroom below
/// the warning; other platforms retain their existing model-level size limits.
public enum UserDefaultsStorageBudget {
    public static let tvOSMaximumBytes = 480 * 1_024
    public static var platformMaximumBytes: Int? {
        #if os(tvOS)
        tvOSMaximumBytes
        #else
        nil
        #endif
    }

    public static func validate(current: [String: Any], setting: [String: Any],
                                removing: [String] = [], maximumBytes: Int? = platformMaximumBytes) throws {
        guard let maximumBytes else { return }
        var proposed = current
        for key in removing { proposed.removeValue(forKey: key) }
        proposed.merge(setting) { _, replacement in replacement }
        guard maximumBytes >= 0,
              let data = try? PropertyListSerialization.data(fromPropertyList: proposed, format: .binary, options: 0),
              data.count <= maximumBytes else { throw UserDefaultsStorageBudgetError.exceeded }
    }
}

public enum UserDefaultsStorageBudgetError: LocalizedError {
    case exceeded
    public var errorDescription: String? {
        "This device's saved settings are full. No saved layouts or settings were changed. Remove an unused layout or reduce the imported configuration before trying again."
    }
}

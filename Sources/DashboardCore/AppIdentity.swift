import Foundation

/// All app targets use the display name generated from project.yml APP_DISPLAY_NAME.
public enum AppIdentity {
    public static var displayName: String {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "Dashboard" }
        return name
    }
}

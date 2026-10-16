import SwiftUI

private struct CapabilityPolicyKey: EnvironmentKey {
    static let defaultValue = CapabilityPolicy.release
}
extension EnvironmentValues {
    var capabilityPolicy: CapabilityPolicy {
        get { self[CapabilityPolicyKey.self] }
        set { self[CapabilityPolicyKey.self] = newValue }
    }
}

import SwiftUI

/// One focusable native control owns a passive live face; nested card links never capture Edit input.
struct DashboardEditingCard<Content: View>: View {
    let title: String
    let moving: Bool
    let locked: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.isFocused) private var focused

    var body: some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(moving ? Color.orange : Color.accentColor, style: StrokeStyle(lineWidth: moving || focused ? 4 : 2, dash: moving ? [8, 5] : []))
                }
        }
        #if os(tvOS)
        .buttonStyle(.card)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        #else
        .buttonStyle(.plain)
        #endif
        .disabled(locked)
        .accessibilityLabel(title)
        .accessibilityValue(moving ? "Moving" : "Editable widget")
        .accessibilityHint(moving ? "Use directional controls to move. Select to drop. Back cancels the move." : "Select for move, size and customization options.")
    }
}

import SwiftUI

extension DashboardAppearance {
    var accentColor: Color? {
        switch accent {
        case .system: nil
        case .blue: .blue
        case .teal: .teal
        case .purple: .purple
        }
    }
    var backgroundColor: Color {
        switch background {
        case .system: .clear
        case .midnight: .black
        case .slate: Color(red: 0.09, green: 0.12, blue: 0.17)
        }
    }
}

/// Colors belong to the layout draft; this screen never writes preferences itself.
struct DashboardAppearanceView: View {
    let appearance: DashboardAppearance
    let setAppearance: (DashboardAppearance) -> Void
    let reset: () -> Void
    var body: some View {
        #if os(tvOS)
        // A tvOS List can paint beyond its adjusted safe area, behind the transparent bar.
        options.clipped()
            .navigationTitle("Appearance")
            .toolbar {
                // Same as editorTitle, with an identifier for viewport checks.
                ToolbarItem(placement: .principal) {
                    Text("Appearance")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("appearance-title")
                }
            }
        #else
        options.navigationTitle("Appearance")
        #endif
    }
    private var options: some View {
        List {
            Section("Background") {
                ForEach(DashboardAppearance.Background.allCases, id: \.self) { background in
                    Button {
                        var updated = appearance
                        updated.background = background
                        setAppearance(updated)
                    } label: {
                        selectionRow(background.title, selected: appearance.background == background)
                    }
                    .accessibilityIdentifier("appearance-background-\(background.rawValue)")
                    .accessibilityValue(appearance.background == background ? "Selected" : "Not selected")
                }
            }
            Section("Accent") {
                ForEach(DashboardAppearance.Accent.allCases, id: \.self) { accent in
                    Button {
                        var updated = appearance
                        updated.accent = accent
                        setAppearance(updated)
                    } label: {
                        selectionRow(accent.title, selected: appearance.accent == accent)
                    }
                    .accessibilityIdentifier("appearance-accent-\(accent.rawValue)")
                    .accessibilityValue(appearance.accent == accent ? "Selected" : "Not selected")
                }
            }
            Section {
                Button("Reset Appearance to Defaults", action: reset)
                    .accessibilityIdentifier("appearance-reset")
            } footer: {
                Text("Resets background, accent, text and spacing. Cards, sizes, sources, columns and paging stay unchanged. Done in Edit saves; Cancel discards.")
            }
        }
    }
    private func selectionRow(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
        }
    }
}

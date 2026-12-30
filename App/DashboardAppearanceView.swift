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
                        selectionRow(background.title, selected: appearance.background == background) {
                            backgroundSwatch(for: background)
                        }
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
                        selectionRow(accent.title, selected: appearance.accent == accent) {
                            accentSwatch(for: accent)
                        }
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

    private func selectionRow<Swatch: View>(
        _ title: String,
        selected: Bool,
        @ViewBuilder swatch: () -> Swatch
    ) -> some View {
        HStack(spacing: 12) {
            swatch()
                .accessibilityHidden(true)
            Text(title)
            Spacer()
            if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
        }
    }

    @ViewBuilder
    private func backgroundSwatch(for background: DashboardAppearance.Background) -> some View {
        let size: CGFloat = swatchSize
        switch background {
        case .system:
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.92), Color(white: 0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1) }
        case .midnight:
            Circle()
                .fill(Color(red: 0.04, green: 0.04, blue: 0.05))
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.30), lineWidth: 1) }
        case .slate:
            Circle()
                .fill(Color(red: 0.09, green: 0.12, blue: 0.17))
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.30), lineWidth: 1) }
        }
    }

    @ViewBuilder
    private func accentSwatch(for accent: DashboardAppearance.Accent) -> some View {
        let size: CGFloat = swatchSize
        switch accent {
        case .system:
            Circle()
                .fill(Color.accentColor)
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1) }
        case .blue:
            Circle()
                .fill(Color.blue)
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1) }
        case .teal:
            Circle()
                .fill(Color.teal)
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1) }
        case .purple:
            Circle()
                .fill(Color.purple)
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1) }
        }
    }

    private var swatchSize: CGFloat {
        #if os(tvOS)
        26
        #else
        20
        #endif
    }
}

import SwiftUI

/// A retained native card never borrows healthy data from a replacement source.
struct ImportedLayoutPresentation: View {
    let card: DashboardConfiguration.Card
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(card.title ?? card.type, systemImage: "link.badge.plus").font(.headline)
            Text("Source item missing").font(.subheadline)
            Text("Your native customization is saved. Review a source import in Settings to rebind or remove this card.")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding()
            .dashboardGlassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("missing-source-\(card.id)")
    }
}

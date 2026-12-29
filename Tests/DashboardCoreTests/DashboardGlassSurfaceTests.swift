import SwiftUI
import Testing
@testable import DashboardCore

struct DashboardGlassSurfaceTests {
    @Test("DashboardGlassSurfaceModifier preserves shape, interactivity, and rim options")
    @MainActor
    func testGlassSurfaceModifierConfiguration() {
        let standard = DashboardGlassSurfaceModifier(in: Capsule())
        #expect(standard.isInteractive == false)
        #expect(standard.includeLegacyRim == false)
        #expect(standard.darkRim == true)

        let tvCard = DashboardGlassSurfaceModifier(
            in: RoundedRectangle(cornerRadius: 22, style: .continuous),
            isInteractive: true,
            includeLegacyRim: true,
            darkRim: false
        )
        #expect(tvCard.isInteractive == true)
        #expect(tvCard.includeLegacyRim == true)
        #expect(tvCard.darkRim == false)

        _ = Text("Status").dashboardGlassSurface(in: Capsule())
    }

    @Test("DashboardGlassContainer preserves custom spacing")
    @MainActor
    func testGlassContainerConfiguration() {
        let container = DashboardGlassContainer(spacing: 12) {
            Text("A")
            Text("B")
        }
        #expect(container.spacing == 12)
    }
}

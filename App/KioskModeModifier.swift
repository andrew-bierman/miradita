import SwiftUI
#if os(iOS) || os(tvOS)
import UIKit
#endif

/// Applies Kiosk / Wall-Display Mode behavior: idle timer lease, bounded burn-in
/// pixel shift, scheduled idle dimming with tap/remote wake, and auto-page cycling.
struct KioskModeModifier: ViewModifier {
    let configuration: KioskModeConfiguration
    let pageCount: Int
    var wakeOverrideDuration: TimeInterval = 30
    var onPageChange: ((Int) -> Void)?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sessionStart = Date()
    @State private var wakeOverrideUntil: Date?
    @State private var lastReportedPage: Int?

    #if os(iOS) || os(tvOS)
    @State private var idleLease = DashboardIdleTimerLease(
        read: { UIApplication.shared.isIdleTimerDisabled },
        write: { UIApplication.shared.isIdleTimerDisabled = $0 }
    )
    #else
    @State private var idleLease = DashboardIdleTimerLease(
        read: { false },
        write: { _ in }
    )
    #endif

    private var isActive: Bool {
        configuration.isEnabled && scenePhase == .active
    }

    private var tickInterval: TimeInterval {
        var interval: TimeInterval = 15
        if pageCount > 1 {
            let pageInterval = KioskModeConfiguration.clampPageCycleInterval(configuration.pageCycleInterval)
            interval = min(interval, max(1, pageInterval / 2))
        }
        if configuration.pixelShiftEnabled {
            let shiftInterval = KioskModeConfiguration.clampPixelShiftInterval(configuration.pixelShiftInterval)
            interval = min(interval, max(1, shiftInterval / 4))
        }
        return max(1, interval)
    }

    func body(content: Content) -> some View {
        Group {
            if isActive {
                TimelineView(.periodic(from: sessionStart, by: tickInterval)) { context in
                    let wakeActive = wakeOverrideUntil.map { context.date < $0 } ?? false
                    let state = KioskModeController.evaluate(
                        at: context.date,
                        startedAt: sessionStart,
                        pageCount: pageCount,
                        configuration: configuration,
                        isWakeOverrideActive: wakeActive
                    )

                    styledContent(content, state: state)
                        .onChange(of: state.pageIndex) { _, newPage in
                            reportPageIfNeeded(newPage)
                        }
                        .onAppear {
                            reportPageIfNeeded(state.pageIndex)
                        }
                }
            } else {
                content
            }
        }
        .onAppear {
            idleLease.update(active: isActive)
        }
        .onChange(of: isActive) { _, active in
            if active {
                sessionStart = Date()
                lastReportedPage = nil
                wakeOverrideUntil = nil
            } else {
                wakeOverrideUntil = nil
            }
            idleLease.update(active: active)
        }
        .onDisappear {
            wakeOverrideUntil = nil
            idleLease.update(active: false)
        }
    }

    @ViewBuilder
    private func styledContent(_ content: Content, state: KioskDisplayState) -> some View {
        let dimOverlayOpacity = state.isDimmed ? max(0, 1.0 - state.contentOpacity) : 0

        let shifted = content
            .offset(x: state.pixelOffset.x, y: state.pixelOffset.y)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: state.pixelOffset)
            .overlay {
                Color.black
                    .opacity(dimOverlayOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: state.isDimmed)

        #if os(tvOS)
        shifted
            .onPlayPauseCommand {
                wakeTemporarily()
            }
        #else
        shifted
            .simultaneousGesture(
                TapGesture().onEnded {
                    wakeTemporarily()
                }
            )
        #endif
    }

    private func wakeTemporarily() {
        guard configuration.isEnabled else { return }
        let duration = wakeOverrideDuration.isFinite ? max(1, wakeOverrideDuration) : 30
        wakeOverrideUntil = Date().addingTimeInterval(duration)
    }

    private func reportPageIfNeeded(_ page: Int) {
        guard isActive, pageCount > 1 else { return }
        guard lastReportedPage != page else { return }
        lastReportedPage = page
        onPageChange?(page)
    }
}

extension View {
    /// Enables Kiosk / Wall-Display Mode behaviors (keep-awake lease, burn-in pixel shift,
    /// scheduled idle dimming, and auto-page cycling) when `configuration.isEnabled` is true.
    func kioskMode(
        configuration: KioskModeConfiguration,
        pageCount: Int = 1,
        wakeOverrideDuration: TimeInterval = 30,
        onPageChange: ((Int) -> Void)? = nil
    ) -> some View {
        modifier(
            KioskModeModifier(
                configuration: configuration,
                pageCount: pageCount,
                wakeOverrideDuration: wakeOverrideDuration,
                onPageChange: onPageChange
            )
        )
    }
}

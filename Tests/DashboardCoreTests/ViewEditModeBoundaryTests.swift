import Foundation
import XCTest
@testable import DashboardCore

final class ViewEditModeBoundaryTests: XCTestCase {
    func testLaunchDefaultsToConfiguredIdleViewWithoutAdminChrome() {
        let policy = DashboardViewEditPolicy()

        XCTAssertEqual(policy.mode, .view)
        XCTAssertTrue(policy.isConfiguredIdleView)
        XCTAssertFalse(policy.showsNavigationToolbar)
        XCTAssertNil(policy.editEntry)
        XCTAssertTrue(policy.showsPassiveSurface)
        XCTAssertTrue(policy.preventsIdleSleep)
        XCTAssertFalse(policy.cardsInteractive)
        XCTAssertFalse(policy.exposesLayoutControls)
        XCTAssertFalse(policy.exposesDoneAction)
        XCTAssertFalse(policy.showsConfigurationNotices)
        XCTAssertTrue(policy.settingsOwnedControlsExposedInDashboard.isEmpty)
    }

    func testIdleAndEditChromeNeverExposeRefreshDisconnectPrivacySetupOrSourceCopy() {
        let requiredTitles = ["Refresh", "Disconnect", "Privacy policy", "Setup instructions", "Sources", "Sources configured"]
        let titles = DashboardSettingsOwnedControl.allCases.map(\.title)
        XCTAssertEqual(Set(titles), Set(requiredTitles))

        for mode in DashboardViewMode.allCases {
            for needsSetup in [false, true] {
                for voiceOverEnabled in [false, true] {
                    let policy = DashboardViewEditPolicy(
                        mode: mode,
                        needsSetup: needsSetup,
                        voiceOverEnabled: voiceOverEnabled
                    )
                    XCTAssertTrue(policy.settingsOwnedControlsExposedInDashboard.isEmpty)
                    for control in DashboardSettingsOwnedControl.allCases {
                        XCTAssertFalse(policy.exposes(control), "\(control.title) leaked into \(mode) mode")
                    }
                }
            }
        }
    }

    func testEditModeExposesLayoutSettingsAndDoneControls() {
        let policy = DashboardViewEditPolicy(mode: .edit)

        XCTAssertFalse(policy.isConfiguredIdleView)
        XCTAssertTrue(policy.showsNavigationToolbar)
        XCTAssertNil(policy.editEntry)
        XCTAssertFalse(policy.showsPassiveSurface)
        XCTAssertFalse(policy.preventsIdleSleep)
        XCTAssertTrue(policy.cardsInteractive)
        XCTAssertFalse(policy.exposesEditAction)
        XCTAssertTrue(policy.exposesLayoutControls)
        XCTAssertTrue(policy.exposesSettingsAction)
        XCTAssertTrue(policy.exposesDoneAction)
        XCTAssertTrue(policy.showsConfigurationNotices)
        XCTAssertEqual(policy.modeAfterDone, .view)
        XCTAssertEqual(policy.toggledOnExit, .view)
    }

    func testSetupAndVoiceOverKeepToolbarVisibleAndReleaseIdleLease() {
        let setup = DashboardViewEditPolicy(needsSetup: true)
        XCTAssertFalse(setup.isConfiguredIdleView)
        XCTAssertTrue(setup.showsNavigationToolbar)
        XCTAssertEqual(setup.editEntry, .setUp)
        XCTAssertFalse(setup.showsPassiveSurface)
        XCTAssertFalse(setup.preventsIdleSleep)
        XCTAssertFalse(setup.cardsInteractive)

        let voiceOver = DashboardViewEditPolicy(voiceOverEnabled: true)
        XCTAssertFalse(voiceOver.isConfiguredIdleView)
        XCTAssertTrue(voiceOver.showsNavigationToolbar)
        XCTAssertEqual(voiceOver.editEntry, .edit)
        XCTAssertFalse(voiceOver.showsPassiveSurface)
        XCTAssertFalse(voiceOver.preventsIdleSleep)
        XCTAssertTrue(voiceOver.cardsInteractive)

        let setupAndVoiceOver = DashboardViewEditPolicy(needsSetup: true, voiceOverEnabled: true)
        XCTAssertEqual(setupAndVoiceOver.editEntry, .setUp)

        let editWithVoiceOver = DashboardViewEditPolicy(mode: .edit, needsSetup: true, voiceOverEnabled: true)
        XCTAssertNil(editWithVoiceOver.editEntry)
        XCTAssertTrue(editWithVoiceOver.showsNavigationToolbar)
    }

    func testModalBackgroundHiddenAndRestoreStatesReleaseIdleLease() {
        let variants: [(String, DashboardViewEditPolicy)] = [
            ("settings or editor presented", DashboardViewEditPolicy(modalPresented: true)),
            ("dashboard not visible", DashboardViewEditPolicy(dashboardVisible: false)),
            ("scene inactive", DashboardViewEditPolicy(sceneActive: false)),
            ("restoring saved session", DashboardViewEditPolicy(restoringSession: true)),
        ]

        for (description, policy) in variants {
            XCTAssertFalse(policy.preventsIdleSleep, description)
        }
        XCTAssertFalse(DashboardViewEditPolicy(modalPresented: true).handlesRootExitCommand)
        XCTAssertFalse(DashboardViewEditPolicy(dashboardVisible: false).handlesRootExitCommand)
        XCTAssertTrue(DashboardViewEditPolicy(sceneActive: false).handlesRootExitCommand)
        XCTAssertTrue(DashboardViewEditPolicy(restoringSession: true).handlesRootExitCommand)
    }

    func testRootExitCommandTogglesModeOnlyWhenRootIsUnobstructed() {
        let view = DashboardViewEditPolicy(mode: .view)
        XCTAssertTrue(view.handlesRootExitCommand)
        XCTAssertEqual(view.toggledOnExit, .edit)

        let edit = DashboardViewEditPolicy(mode: .edit)
        XCTAssertTrue(edit.handlesRootExitCommand)
        XCTAssertEqual(edit.toggledOnExit, .view)

        let covered = DashboardViewEditPolicy(mode: .edit, modalPresented: true)
        XCTAssertFalse(covered.handlesRootExitCommand)
        XCTAssertEqual(DashboardViewEditPolicy(mode: .edit, dashboardVisible: false).handlesRootExitCommand, false)
    }

    @MainActor func testViewEditSettingsDoneCycleUpdatesIdleLeaseWithoutRedundantWrites() {
        var idleDisabled = false
        var writes: [Bool] = []
        let lease = DashboardIdleTimerLease(
            read: { idleDisabled },
            write: {
                idleDisabled = $0
                writes.append($0)
            }
        )
        let launch = DashboardViewEditPolicy(mode: .view)
        lease.update(active: launch.preventsIdleSleep)
        XCTAssertTrue(idleDisabled)

        var mode = launch.toggledOnExit
        lease.update(active: DashboardViewEditPolicy(mode: mode).preventsIdleSleep)
        XCTAssertFalse(idleDisabled)
        lease.update(active: DashboardViewEditPolicy(mode: mode).preventsIdleSleep)

        mode = DashboardViewEditPolicy(mode: mode).modeAfterDone
        lease.update(active: DashboardViewEditPolicy(mode: mode).preventsIdleSleep)
        XCTAssertTrue(idleDisabled)

        lease.update(active: DashboardViewEditPolicy(mode: mode, modalPresented: true).preventsIdleSleep)
        XCTAssertFalse(idleDisabled)
        lease.update(active: DashboardViewEditPolicy(mode: mode).preventsIdleSleep)
        XCTAssertTrue(idleDisabled)

        lease.update(active: DashboardViewEditPolicy(mode: mode, sceneActive: false).preventsIdleSleep)
        XCTAssertFalse(idleDisabled)

        XCTAssertEqual(writes, [true, false, true, false, true, false])
    }

    @MainActor func testViewEditCyclesPreserveBoardDeploymentAndNamedLayouts() throws {
        let suite = "ViewEditBoundary-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let configuration = ConfigurationStore(defaults: defaults, arguments: [])
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        let custom = try DashboardConfiguration(
            title: "All-day dashboard",
            columns: 3,
            cards: [
                .init(id: "hosts", type: "hosts", title: "Servers", binding: .init(source: "beszel")),
                .init(id: "stats", type: "statistics", title: "Queue", binding: .init(source: "custom:queue")),
            ],
            visualDensity: .comfortable
        ).validated()
        let boardData = try custom.encoded()
        let deploymentData = try DeploymentConfiguration.empty.encoded()
        XCTAssertTrue(configuration.apply(boardData))
        XCTAssertTrue(deployment.apply(deploymentData))
        let savedBoard = configuration.configuration
        let savedDeployment = deployment.configuration
        let savedBoardData = try savedBoard.encoded()
        let savedDeploymentData = try savedDeployment.encoded()
        let savedLayouts = configuration.layouts

        let launch = DashboardViewEditPolicy(mode: .view)
        let edit = DashboardViewEditPolicy(mode: launch.toggledOnExit)
        let failedExitCovered = DashboardViewEditPolicy(mode: edit.mode, modalPresented: true)
        XCTAssertFalse(failedExitCovered.handlesRootExitCommand)
        let done = DashboardViewEditPolicy(mode: edit.modeAfterDone)
        XCTAssertEqual(done, launch)

        let canonicalBoard = try configuration.configuration.encoded()
        let canonicalDeployment = try deployment.configuration.encoded()
        XCTAssertEqual(configuration.configuration, savedBoard)
        XCTAssertEqual(canonicalBoard, savedBoardData)
        XCTAssertEqual(configuration.layouts, savedLayouts)
        XCTAssertEqual(deployment.configuration, savedDeployment)
        XCTAssertEqual(canonicalDeployment, savedDeploymentData)
    }
}

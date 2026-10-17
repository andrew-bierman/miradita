import XCTest
@testable import DashboardCore

final class DashboardIdleTimerLeaseTests: XCTestCase {
    @MainActor func testPassiveViewAcquiresAndLeavingRestoresPriorFalse() {
        var disabled = false
        let lease = DashboardIdleTimerLease(read: { disabled }, write: { disabled = $0 })
        lease.update(active: true)
        XCTAssertTrue(disabled)
        lease.update(active: false)
        XCTAssertFalse(disabled)
    }

    @MainActor func testExistingKeepAwakeOwnerIsPreserved() {
        var disabled = true
        let lease = DashboardIdleTimerLease(read: { disabled }, write: { disabled = $0 })
        lease.update(active: true)
        lease.update(active: false)
        XCTAssertTrue(disabled)
    }

    @MainActor func testRepeatedActiveUpdatesDoNotReplaceOriginalValue() {
        var disabled = false
        var writes: [Bool] = []
        let lease = DashboardIdleTimerLease(read: { disabled }, write: { disabled = $0; writes.append($0) })
        lease.update(active: false)
        lease.update(active: true)
        lease.update(active: true)
        lease.update(active: false)
        lease.update(active: false)
        XCTAssertEqual(writes, [true, false])
    }

    @MainActor func testReentryCapturesNewPriorValueAfterOtherOwnerChangesIt() {
        var disabled = false
        let lease = DashboardIdleTimerLease(read: { disabled }, write: { disabled = $0 })
        lease.update(active: true)
        lease.update(active: false)
        disabled = true
        lease.update(active: true)
        lease.update(active: false)
        XCTAssertTrue(disabled)
    }
}

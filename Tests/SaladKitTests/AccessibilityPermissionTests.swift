// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import SaladKit

@MainActor
@Suite("AccessibilityPermission")
struct AccessibilityPermissionTests {
    /// A mutable stand-in for the system trust check.
    final class FakeTrust {
        var granted = false
    }

    @Test("reads the initial state from the check")
    func initialState() {
        let trust = FakeTrust()
        trust.granted = true
        let permission = AccessibilityPermission(check: { trust.granted })
        #expect(permission.isGranted)
    }

    @Test("refresh reports a change exactly once per flip")
    func refreshReportsChanges() {
        let trust = FakeTrust()
        let permission = AccessibilityPermission(check: { trust.granted })
        var reported: [Bool] = []
        permission.onChange = { reported.append($0) }

        permission.refresh()  // no change yet
        trust.granted = true
        permission.refresh()
        permission.refresh()  // still granted, no new report
        trust.granted = false
        permission.refresh()

        #expect(reported == [true, false])
        #expect(permission.isGranted == false)
    }

    @Test("monitoring can be started and stopped")
    func monitoringLifecycle() {
        let permission = AccessibilityPermission(check: { false })
        permission.startMonitoring(interval: 60)
        #expect(permission.isMonitoring)
        permission.stopMonitoring()
        #expect(!permission.isMonitoring)
    }
}

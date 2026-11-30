// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Testing

import SaladAX

@Test("A menu selection can finish while the opening press waits for the menu to close")
func selectWhileOpeningMenu() {
    let pool = AXWorkerPool()
    let menuClosed = DispatchSemaphore(value: 0)
    let selected = DispatchSemaphore(value: 0)
    defer { menuClosed.signal() }

    // Both actions target the same external app. No accessibility permission is needed.
    pool.perform(pid: 42) { menuClosed.wait() }
    pool.perform(pid: 42, selectingMenuItem: true) { selected.signal() }

    #expect(selected.wait(timeout: .now() + 2) == .success)
}

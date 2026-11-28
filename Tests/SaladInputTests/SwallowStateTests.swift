// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import SaladInput

@Suite("SwallowState")
struct SwallowStateTests {
    @Test("idle: nothing is swallowed")
    func idle() {
        var state = SwallowState()
        let r1 = state.shouldSwallow(keyCode: 3, isDown: true)
        #expect(!r1)
        let r2 = state.shouldSwallow(keyCode: 3, isDown: false)
        #expect(!r2)
    }

    @Test("capturing: a keyDown and its keyUp are both swallowed")
    func pairSwallowed() {
        var state = SwallowState()
        state.isCapturing = true
        let r3 = state.shouldSwallow(keyCode: 3, isDown: true)
        #expect(r3)
        let r4 = state.shouldSwallow(keyCode: 3, isDown: false)
        #expect(r4)
    }

    @Test("a keyUp whose keyDown went through is never swallowed (no stuck keys)")
    func strayKeyUpPasses() {
        var state = SwallowState()
        // The activation hotkey's Space goes down before capturing starts…
        let r5 = state.shouldSwallow(keyCode: 49, isDown: true)
        #expect(!r5)
        state.isCapturing = true
        // …so its keyUp must reach the app, or the app thinks Space is still held.
        let r6 = state.shouldSwallow(keyCode: 49, isDown: false)
        #expect(!r6)
    }

    @Test("a key held when the mode ends still has its keyUp swallowed")
    func keyUpAfterModeEnds() {
        var state = SwallowState()
        state.isCapturing = true
        let r7 = state.shouldSwallow(keyCode: 38, isDown: true)
        #expect(r7)
        state.isCapturing = false
        // The app never saw the keyDown, so it must not see a lone keyUp either.
        let r8 = state.shouldSwallow(keyCode: 38, isDown: false)
        #expect(r8)
        #expect(state.swallowedDowns.isEmpty)
    }

    @Test("auto-repeat downs are swallowed and one keyUp clears them")
    func repeats() {
        var state = SwallowState()
        state.isCapturing = true
        let r9 = state.shouldSwallow(keyCode: 2, isDown: true)
        #expect(r9)
        let r10 = state.shouldSwallow(keyCode: 2, isDown: true)
        #expect(r10)
        let r11 = state.shouldSwallow(keyCode: 2, isDown: false)
        #expect(r11)
        let r12 = state.shouldSwallow(keyCode: 2, isDown: false)
        #expect(!r12)
    }
}

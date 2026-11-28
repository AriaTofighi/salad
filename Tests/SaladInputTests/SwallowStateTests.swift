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

    @Test("an armed key is captured once while idle, before its deadline")
    func armedKey() {
        var state = SwallowState()
        state.arm(keyCode: 36, until: 1_000)
        let down = state.shouldSwallow(keyCode: 36, isDown: true, now: 500)
        let up = state.shouldSwallow(keyCode: 36, isDown: false, now: 600)
        let again = state.shouldSwallow(keyCode: 36, isDown: true, now: 700)
        #expect(down)
        #expect(up)
        #expect(!again)  // used up
    }

    @Test("an armed key past its deadline goes to the app")
    func armedExpired() {
        var state = SwallowState()
        state.arm(keyCode: 36, until: 1_000)
        let down = state.shouldSwallow(keyCode: 36, isDown: true, now: 2_000)
        #expect(!down)
        #expect(state.armed == nil)
    }

    @Test("pressing any other key cancels the armed key")
    func otherKeyDisarms() {
        var state = SwallowState()
        state.arm(keyCode: 36, until: 1_000)
        let other = state.shouldSwallow(keyCode: 0, isDown: true, now: 100)
        let armedLater = state.shouldSwallow(keyCode: 36, isDown: true, now: 200)
        #expect(!other)
        #expect(!armedLater)
    }

    @Test("a shortcut's repeats and keyUp are swallowed even while idle")
    func heldShortcut() {
        var state = SwallowState()
        state.markSwallowed(49)
        let repeatDown = state.shouldSwallow(keyCode: 49, isDown: true)
        let up = state.shouldSwallow(keyCode: 49, isDown: false)
        let next = state.shouldSwallow(keyCode: 49, isDown: true)
        #expect(repeatDown)
        #expect(up)
        #expect(!next)
    }
}

@Suite("HyperKeyMapping")
struct HyperKeyMappingTests {
    @Test("parses hidutil's output, including none")
    func parse() {
        #expect(HyperKeyMapping.parse("(null)").isEmpty)
        let output = """
            (
                    {
                    HIDKeyboardModifierMappingDst = 30064771181;
                    HIDKeyboardModifierMappingSrc = 30064771129;
                },
                    {
                    HIDKeyboardModifierMappingSrc = 30064771300;
                    HIDKeyboardModifierMappingDst = 30064771296;
                }
            )
            """
        let mappings = HyperKeyMapping.parse(output)
        #expect(mappings.count == 2)
        #expect(mappings[0] == HyperKeyMapping.ours)
        #expect(mappings[1].source == 30_064_771_300)
    }

    @Test("writes JSON hidutil accepts")
    func json() {
        let json = HyperKeyMapping.json(for: [HyperKeyMapping.ours])
        #expect(
            json
                == #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771181}]}"#
        )
    }
}

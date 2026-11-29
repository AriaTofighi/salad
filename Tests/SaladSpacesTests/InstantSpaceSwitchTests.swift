// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import SaladSpaces

@Suite("InstantSpaceSwitch")
struct InstantSpaceSwitchTests {
    @Test("the direction flag is the signed bit pattern of the smallest float")
    func directionFlag() {
        #expect(InstantSpaceSwitch.directionFlag(toRight: true) == 1)
        #expect(InstantSpaceSwitch.directionFlag(toRight: false) == -2_147_483_647)
    }

    @Test("a swipe is began, changed, ended")
    func phases() {
        #expect(InstantSpaceSwitch.phases == [1, 2, 4])
    }
}

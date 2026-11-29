// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import SaladMenus

@Suite("MenuIndexer")
struct MenuIndexerTests {
    @Test("menu shortcuts format with the standard modifier order")
    func shortcuts() {
        #expect(MenuIndexer.shortcut(character: "s", modifiers: 0, virtualKey: nil) == "⌘S")
        #expect(MenuIndexer.shortcut(character: "s", modifiers: 1, virtualKey: nil) == "⇧⌘S")
        #expect(MenuIndexer.shortcut(character: "f", modifiers: 4 | 2, virtualKey: nil) == "⌃⌥⌘F")
        #expect(MenuIndexer.shortcut(character: "x", modifiers: 8 | 4, virtualKey: nil) == "⌃X")
        #expect(MenuIndexer.shortcut(character: nil, modifiers: 0, virtualKey: 122) == "⌘F1")
        #expect(MenuIndexer.shortcut(character: nil, modifiers: 0, virtualKey: nil) == nil)
    }

    @Test("dynamic submenus are on the skip list")
    func skipList() {
        #expect(MenuIndexer.dynamicSubmenus.contains("Open Recent"))
        #expect(MenuIndexer.dynamicSubmenus.contains("Services"))
    }
}

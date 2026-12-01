// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Everything the user can change (PLAN.md §4.14). Saved as `~/.config/salad/config.json`.
///
/// Every field decodes with a default, so an older or hand-trimmed config file still loads,
/// and new settings appear with their defaults.
public struct AppSettings: Codable, Equatable, Sendable {
    public var version = 1
    public var shortcuts = Shortcuts()
    public var hyperKey = HyperKey()
    public var labels = Labels()
    public var appearance = Appearance()
    public var clicking = Clicking()
    public var scrolling = Scrolling()
    public var sounds = Sounds()
    public var apps = Apps()
    public var stats = Stats()
    public var missionControl = MissionControlSettings()
    public var vision = Vision()

    /// Show Salad's icon in the menu bar. With it hidden, opening Salad again (Spotlight,
    /// Finder, Launchpad) shows Settings.
    public var showMenuBarIcon = true

    public init() {}

    public struct Vision: Codable, Equatable, Sendable {
        /// Find controls apps don't expose to accessibility, on screen (PLAN.md F13). Needs Screen
        /// Recording permission.
        public var enabled = false
        /// Also use the downloaded detector, not just text recognition.
        public var useDetector = true
        public init() {}
    }

    public struct MissionControlSettings: Codable, Equatable, Sendable {
        /// Show labels on the thumbnails as soon as Mission Control opens (PLAN.md F11).
        public var autoActivate = true
        /// ⌃← and ⌃→ switch desktops without the slide animation (PLAN.md F12). Experimental.
        public var instantSpaceSwitching = false
        public init() {}
    }

    public struct Stats: Codable, Equatable, Sendable {
        /// Off until the user turns it on (PLAN.md F22).
        public var enabled = false
        /// Seconds a mouse trip takes, for the "time saved" estimate.
        public var secondsPerClick = 1.5
        public init() {}
    }

    public struct Shortcuts: Codable, Equatable, Sendable {
        /// Only label mode is bound out of the box; the others are opt-in, so Salad never
        /// takes over a shortcut another app relies on (PLAN.md §4.14).
        public var labels: Shortcut? = .shiftCommandSpace
        public var search: Shortcut?
        public var scroll: Shortcut?
        /// The menu command palette (PLAN.md X2).
        public var palette: Shortcut?
        /// Grid mode: click anywhere (PLAN.md X3).
        public var grid: Shortcut?
        public init() {}
    }

    public struct HyperKey: Codable, Equatable, Sendable {
        /// Caps Lock becomes ⌃⌥⇧⌘ (PLAN.md F17).
        public var enabled = false
        /// Tapping Caps Lock on its own sends Esc.
        public var tapSendsEscape = false
        public init() {}
    }

    public enum LabelPosition: String, Codable, Sendable, CaseIterable {
        case topLeft, leftCenter, center
    }

    /// The label letter presets.
    public enum LabelAlphabet {
        /// Keys under resting fingers first, then the rest by reach.
        public static let homeRow = "fjdkslaghrueiwoqptyvmcnxbz"
        public static let alphabetical = "abcdefghijklmnopqrstuvwxyz"
    }

    /// How label letters are ordered: a preset for `Labels.alphabet`, or the user's own.
    public enum LetterOrder: String, Sendable, CaseIterable {
        case homeRow
        case alphabetical
        case custom

        public var alphabet: String? {
            switch self {
            case .homeRow: LabelAlphabet.homeRow
            case .alphabetical: LabelAlphabet.alphabetical
            case .custom: nil
            }
        }
    }

    /// How long labels get when there are more controls than letters.
    public enum LabelLength: String, Codable, Sendable, CaseIterable {
        /// Every label the same length, grouped by first letter: `ff fj fd …`.
        case same
        /// One letter where possible; the last letters become two-letter prefixes.
        case shortest
    }

    public struct Labels: Codable, Equatable, Sendable {
        public var alphabet = LabelAlphabet.homeRow
        public var length = LabelLength.same
        /// Match keys by their US QWERTY position instead of the letter the layout types.
        public var matchPhysicalKeys = false
        public var position = LabelPosition.topLeft
        /// Clicked elements keep their label next time (PLAN.md F14). Off by default: pinned
        /// labels break the predictable order of fresh ones.
        public var stableLabels = false
        /// Label every visible window, not just the front one (PLAN.md X8).
        public var allWindows = false
        public init() {}
    }

    public enum Theme: String, Codable, Sendable, CaseIterable {
        case classic, dark, light, highContrast, glass
    }

    public enum LabelSize: String, Codable, Sendable, CaseIterable {
        case small, medium, large, extraLarge

        public var fontSize: Double {
            switch self {
            case .small: 10
            case .medium: 11.5
            case .large: 13.5
            case .extraLarge: 16
            }
        }
    }

    public struct Appearance: Codable, Equatable, Sendable {
        public var theme = Theme.classic
        public var size = LabelSize.medium
        public var cornerRadius = 3.0
        public var opacity = 1.0
        public init() {}
    }

    /// When labels come back by themselves after a click (PLAN.md F6).
    public enum ClickChain: String, Codable, Sendable, CaseIterable {
        case off
        /// Only when the click opened a menu: keep clicking through menus and submenus.
        case menus
        /// After every click, until Esc or a text field.
        case always
    }

    public struct Clicking: Codable, Equatable, Sendable {
        public var webDetection = DetectionMode.fast
        public var clickChain = ClickChain.menus
        /// Put the pointer back after a synthetic click.
        public var restoreCursor = true
        public init() {}
    }

    public struct Scrolling: Codable, Equatable, Sendable {
        public var speed = 1_100.0
        /// Shift's speed: set separately, and allowed to be slower than `speed`.
        public var dashSpeed = 3_300.0
        public init() {}
    }

    public struct Sounds: Codable, Equatable, Sendable {
        public var clicks = false
        public var warnings = true
        public init() {}
    }

    public struct AppOverride: Codable, Equatable, Sendable {
        public var webDetection: DetectionMode?
        public var preferMouseClicks: Bool?
        /// Vision in this app regardless of the global switch (on or off).
        public var vision: Bool?
        public init(webDetection: DetectionMode? = nil, preferMouseClicks: Bool? = nil, vision: Bool? = nil) {
            self.webDetection = webDetection
            self.preferMouseClicks = preferMouseClicks
            self.vision = vision
        }
    }

    public struct Apps: Codable, Equatable, Sendable {
        /// Bundle ids where Salad stays out of the way: no modes, shortcuts pass through.
        public var ignored: [String] = []
        /// Per-app settings, keyed by bundle id (PLAN.md X5).
        public var overrides: [String: AppOverride] = [:]
        public init() {}
    }
}

// MARK: Lenient decoding

private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, or fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

extension AppSettings {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        version = c.value(.version, or: d.version)
        shortcuts = c.value(.shortcuts, or: d.shortcuts)
        hyperKey = c.value(.hyperKey, or: d.hyperKey)
        labels = c.value(.labels, or: d.labels)
        appearance = c.value(.appearance, or: d.appearance)
        clicking = c.value(.clicking, or: d.clicking)
        scrolling = c.value(.scrolling, or: d.scrolling)
        sounds = c.value(.sounds, or: d.sounds)
        apps = c.value(.apps, or: d.apps)
        stats = c.value(.stats, or: d.stats)
        missionControl = c.value(.missionControl, or: d.missionControl)
        vision = c.value(.vision, or: d.vision)
        showMenuBarIcon = c.value(.showMenuBarIcon, or: d.showMenuBarIcon)
    }
}

extension AppSettings.Vision {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        enabled = c.value(.enabled, or: d.enabled)
        useDetector = c.value(.useDetector, or: d.useDetector)
    }
}

extension AppSettings.MissionControlSettings {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autoActivate = c.value(.autoActivate, or: Self().autoActivate)
        instantSpaceSwitching = c.value(.instantSpaceSwitching, or: Self().instantSpaceSwitching)
    }
}

extension AppSettings.Stats {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        enabled = c.value(.enabled, or: d.enabled)
        secondsPerClick = c.value(.secondsPerClick, or: d.secondsPerClick)
    }
}

extension AppSettings.Shortcuts {
    enum CodingKeys: String, CodingKey {
        case labels, search, scroll, palette, grid
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        // An explicit `null` unbinds a shortcut; a missing key keeps the default.
        labels = c.contains(.labels) ? (try? c.decode(Shortcut?.self, forKey: .labels)) ?? nil : d.labels
        search = c.value(.search, or: d.search)
        scroll = c.value(.scroll, or: d.scroll)
        palette = c.value(.palette, or: d.palette)
        grid = c.value(.grid, or: d.grid)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // Unbound shortcuts are written as null, so "unbound" survives a reload.
        try c.encode(labels, forKey: .labels)
        try c.encode(search, forKey: .search)
        try c.encode(scroll, forKey: .scroll)
        try c.encode(palette, forKey: .palette)
        try c.encode(grid, forKey: .grid)
    }
}

extension AppSettings.HyperKey {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        enabled = c.value(.enabled, or: d.enabled)
        tapSendsEscape = c.value(.tapSendsEscape, or: d.tapSendsEscape)
    }
}

extension AppSettings.Labels {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        alphabet = c.value(.alphabet, or: d.alphabet)
        length = c.value(.length, or: d.length)
        matchPhysicalKeys = c.value(.matchPhysicalKeys, or: d.matchPhysicalKeys)
        position = c.value(.position, or: d.position)
        stableLabels = c.value(.stableLabels, or: d.stableLabels)
        allWindows = c.value(.allWindows, or: d.allWindows)
    }
}

extension AppSettings.Appearance {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        theme = c.value(.theme, or: d.theme)
        size = c.value(.size, or: d.size)
        cornerRadius = c.value(.cornerRadius, or: d.cornerRadius)
        opacity = c.value(.opacity, or: d.opacity)
    }
}

extension AppSettings.Clicking {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        webDetection = c.value(.webDetection, or: d.webDetection)
        clickChain = c.value(.clickChain, or: d.clickChain)
        restoreCursor = c.value(.restoreCursor, or: d.restoreCursor)
    }
}

extension AppSettings.Scrolling {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        speed = c.value(.speed, or: d.speed)
        dashSpeed = c.value(.dashSpeed, or: d.dashSpeed)
    }
}

extension AppSettings.Sounds {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        clicks = c.value(.clicks, or: d.clicks)
        warnings = c.value(.warnings, or: d.warnings)
    }
}

extension AppSettings.Apps {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        ignored = c.value(.ignored, or: d.ignored)
        overrides = c.value(.overrides, or: d.overrides)
    }
}

// MARK: Validation

extension AppSettings.Labels {
    /// Characters a label alphabet may not use: they're mode keys (`/` search, `;` and `*` show
    /// everything, `?` inspect) or whitespace.
    public static let reservedCharacters: Set<Character> = ["/", ";", "*", "?", " "]

    /// The usable alphabet: lowercased, duplicates and reserved characters removed.
    public var cleanedAlphabet: [Character] {
        var seen = Set<Character>()
        return alphabet.lowercased().filter { character in
            !Self.reservedCharacters.contains(character) && !character.isWhitespace && seen.insert(character).inserted
        }
    }

    /// Which preset the alphabet matches, or `.custom`.
    public var letterOrder: AppSettings.LetterOrder {
        AppSettings.LetterOrder.allCases.first { $0.alphabet == alphabet } ?? .custom
    }

    /// A reason the alphabet can't be used, or `nil` if it's fine.
    public var alphabetProblem: String? {
        cleanedAlphabet.count < 2 ? "Use at least two different letters." : nil
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later

/// How Salad finds elements in web content (PLAN.md F7).
public enum DetectionMode: String, Codable, Sendable, CaseIterable {
    /// One predicate query per kind of control (links, buttons, fields…): fast on big pages.
    case fast
    /// A full tree walk: slower, but also finds clickable elements with no control role.
    case exhaustive
}

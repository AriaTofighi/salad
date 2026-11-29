// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

/// Module layout follows PLAN.md §3. Each library target owns one subsystem;
/// `SaladApp` is the menu bar agent that wires them together.
let package = Package(
    name: "Salad",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Salad", targets: ["SaladApp"])
    ],
    dependencies: [
        // In-app updates (PLAN.md §7.1). Pinned exactly; SwiftPM checks the framework's checksum.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        // Foundation layer: settings, permissions, logging, shared utilities.
        .target(name: "SaladKit"),

        // Subsystems (skeletons in Phase 0, filled in by later phases).
        .target(name: "SaladInput", dependencies: ["SaladKit"]),
        .target(name: "SaladAX", dependencies: ["SaladKit"]),
        .target(name: "SaladHints"),
        .target(name: "SaladSearch"),
        .target(name: "SaladOverlay", dependencies: ["SaladKit"]),
        .target(name: "SaladActions", dependencies: ["SaladKit", "SaladAX"]),
        .target(name: "SaladVision", dependencies: ["SaladKit", "SaladAX"]),
        .target(name: "SaladSpaces", dependencies: ["SaladKit", "SaladAX"]),
        .target(name: "SaladMenus", dependencies: ["SaladKit", "SaladAX", "SaladSearch"]),
        .target(name: "SaladUI", dependencies: ["SaladKit", "SaladAX", "SaladOverlay", "SaladVision"]),

        // The app itself.
        .executableTarget(
            name: "SaladApp",
            dependencies: [
                "SaladKit", "SaladInput", "SaladAX", "SaladHints", "SaladSearch",
                "SaladOverlay", "SaladActions", "SaladVision", "SaladSpaces",
                "SaladMenus", "SaladUI",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "App",
            // The app bundle keeps Sparkle.framework in Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),

        // Tests (Swift Testing; runs with Command Line Tools, no Xcode needed).
        .testTarget(name: "SaladKitTests", dependencies: ["SaladKit"]),
        .testTarget(name: "SaladInputTests", dependencies: ["SaladInput", "SaladKit"]),
        .testTarget(name: "SaladAXTests", dependencies: ["SaladAX", "SaladKit"]),
        .testTarget(name: "SaladHintsTests", dependencies: ["SaladHints"]),
        .testTarget(name: "SaladSearchTests", dependencies: ["SaladSearch"]),
        .testTarget(name: "SaladActionsTests", dependencies: ["SaladActions"]),
        .testTarget(name: "SaladSpacesTests", dependencies: ["SaladSpaces"]),
        .testTarget(name: "SaladVisionTests", dependencies: ["SaladVision"]),
        .testTarget(name: "SaladMenusTests", dependencies: ["SaladMenus"]),
    ]
)

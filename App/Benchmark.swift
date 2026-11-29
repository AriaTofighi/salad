// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladKit
import SaladMenus
import SaladVision
import os

/// `--bench <bundle-id>…`: measures element discovery in running apps without showing
/// anything, logs the results and quits (PLAN.md §9).
///
/// Launch it through `open` so macOS attributes it to Salad and its Accessibility grant:
///
///     open build/debug/Salad.app --args --bench com.apple.finder com.apple.Notes
///     log show --last 1m --info --predicate 'subsystem == "io.github.ariatofighi.salad" AND category == "bench"'
@MainActor
enum Benchmark {
    static let runs = 5

    /// The bundle ids passed after `--bench`, or `nil` if this isn't a benchmark launch.
    static var requestedBundleIDs: [String]? {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--bench") else { return nil }
        return Array(args[(flag + 1)...])
    }

    /// `--dump <bundle-id>`: logs the first levels of an app's focused window tree, for debugging.
    static var requestedDump: String? {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--dump"), flag + 1 < args.count else { return nil }
        return args[flag + 1]
    }

    static func dump(bundleID: String, pool: AXWorkerPool) async {
        let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "bench")
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        let pid = app.processIdentifier
        let lines = await pool.run(pid: pid) { () -> [String] in
            let root = AXElement.application(pid: pid)
            var out: [String] = []
            let windows = root.elements("AXWindows")
            out.append("windows: \(windows.count), focused: \(root.element("AXFocusedWindow") != nil)")
            func visit(_ e: AXElement, _ depth: Int) {
                guard depth <= 16, out.count < 400 else { return }
                let v = e.values(["AXRole", "AXSubrole", "AXTitle", "AXPosition", "AXSize"])
                let frame = AXDecode.size(v[4]).map { "\(Int($0.width))x\(Int($0.height))" } ?? "-"
                let kids = e.elements("AXChildren")
                out.append(
                    String(repeating: "  ", count: depth)
                        + "\(v[0] as? String ?? "?") \(v[1] as? String ?? "") '\((v[2] as? String ?? "").prefix(30))' \(frame) kids=\(kids.count) actions=\(e.actionNames().joined(separator: ","))"
                )
                for k in kids { visit(k, depth + 1) }
            }
            if let w = root.element("AXFocusedWindow") { visit(w, 0) } else { visit(root, 0) }
            return out
        }
        for line in lines { log.notice("dump \(line, privacy: .public)") }
    }

    static func run(bundleIDs: [String], discovery: ElementDiscovery, pool: AXWorkerPool) async {
        let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "bench")
        guard AXIsProcessTrusted() else {
            log.error("bench: no Accessibility permission")
            return
        }
        guard let area = ModeController.visibleArea() else { return }
        let enabler = AccessibilityEnabler(pool: pool)
        defer { enabler.restoreAll() }

        for bundleID in bundleIDs {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
                log.error("bench \(bundleID, privacy: .public): not running")
                continue
            }
            // Chromium and Electron apps need their accessibility switched on, as the app does
            // when they become active.
            let profile = AppProfiles.loadBundled().profile(for: app)
            if enabler.prepare(pid: app.processIdentifier, profile: profile) {
                try? await Task.sleep(for: .seconds(1.5))
            }
            log.notice(
                "bench \(bundleID, privacy: .public): engine \(profile.engine.rawValue, privacy: .public), detection \(profile.detection.rawValue, privacy: .public)"
            )

            var times: [Double] = []
            var last: ElementDiscovery.Result?
            for _ in 0..<runs {
                let result = await discovery.discover(
                    pid: app.processIdentifier, visibleArea: area, webDetection: profile.detection)
                times.append(Double(ModeController.ms(result.duration)) ?? 0)
                last = result
            }
            if let last, last.webAreasQueried + last.webAreasWalked > 0 {
                let exhaustive = await discovery.discover(
                    pid: app.processIdentifier, visibleArea: area, webDetection: .exhaustive)
                log.notice(
                    "bench \(bundleID, privacy: .public) web: fast query on \(last.webAreasQueried, privacy: .public) web areas (\(last.webAreasWalked, privacy: .public) walked instead); exhaustive walk finds \(exhaustive.elements.count, privacy: .public) labels from \(exhaustive.nodesVisited, privacy: .public) nodes in \(ModeController.ms(exhaustive.duration), privacy: .public) ms\(exhaustive.hitNodeLimit ? " (node limit hit)" : "", privacy: .public)"
                )
            }

            // Stable labels only apply to elements whose signature is unique on screen.
            if let last {
                var counts: [String: Int] = [:]
                for element in last.elements { counts[element.signature, default: 0] += 1 }
                let unique = last.elements.filter { counts[$0.signature] == 1 }.count
                log.notice(
                    "bench \(bundleID, privacy: .public) signatures: \(unique, privacy: .public)/\(last.elements.count, privacy: .public) unique"
                )
            }

            // Vision, if Salad may capture the screen.
            if let last, let windowID = last.windowID {
                if WindowCapture.hasPermission {
                    let engine = VisionEngine()
                    await engine.capture.refresh(force: true)
                    do {
                        let found = try await engine.run(windowID: windowID, axFrames: last.elements.map(\.frame))
                        log.notice(
                            "bench \(bundleID, privacy: .public) vision: \(found.detections.count, privacy: .public) extra elements in \(ModeController.ms(found.duration), privacy: .public) ms (text only)"
                        )
                    } catch {
                        log.notice(
                            "bench \(bundleID, privacy: .public) vision failed: \(String(describing: error), privacy: .public)"
                        )
                    }
                } else {
                    log.notice("bench \(bundleID, privacy: .public) vision: skipped, no Screen Recording permission")
                }
            }

            // The menu command palette's index.
            let menus = await pool.run(pid: app.processIdentifier) { MenuIndexer.index(pid: app.processIdentifier) }
            let enabled = menus.commands.filter(\.isEnabled).count
            let sample = menus.commands.prefix(4).map { $0.path.joined(separator: " › ") }.joined(separator: "; ")
            log.notice(
                "bench \(bundleID, privacy: .public) menus: \(menus.commands.count, privacy: .public) commands (\(enabled, privacy: .public) enabled) in \(ModeController.ms(menus.duration), privacy: .public) ms\(menus.partial ? " (budget hit)" : "", privacy: .public); \(sample, privacy: .public)"
            )

            // Scroll mode finds scroll areas instead.
            let finder = ScrollAreaFinder(pool: pool)
            let scroll = await finder.find(pid: app.processIdentifier, visibleArea: area, cursor: .zero)
            let sizes = scroll.areas.map {
                "\(Int($0.frame.width))x\(Int($0.frame.height))\($0.verticalBar == nil ? "" : "+bar")"
            }
            log.notice(
                "bench \(bundleID, privacy: .public) scroll: \(scroll.areas.count, privacy: .public) areas in \(ModeController.ms(scroll.duration), privacy: .public) ms: \(sizes.joined(separator: ", "), privacy: .public)"
            )

            // Search mode also reads each element's text.
            var searchTimes: [Double] = []
            var withText: ElementDiscovery.Result?
            for _ in 0..<runs {
                let result = await discovery.discover(pid: app.processIdentifier, visibleArea: area, collectText: true)
                searchTimes.append(Double(ModeController.ms(result.duration)) ?? 0)
                withText = result
            }
            let searchMedian = searchTimes.sorted()[searchTimes.count / 2]
            let named = withText?.elements.filter { $0.text.displayName != nil }.count ?? 0
            log.notice(
                "bench \(bundleID, privacy: .public) search: median \(searchMedian, format: .fixed(precision: 1), privacy: .public) ms, \(named, privacy: .public)/\(withText?.elements.count ?? 0, privacy: .public) elements have searchable text"
            )
            guard let last else { continue }
            let sorted = times.sorted()
            let roles = Dictionary(grouping: last.elements, by: \.role).mapValues(\.count)
                .sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)=\($0.value)" }.joined(separator: " ")
            log.notice(
                "bench \(bundleID, privacy: .public): \(last.elements.count, privacy: .public) labels, \(last.nodesVisited, privacy: .public) nodes, scope \(last.scope.rawValue, privacy: .public)\(last.hitNodeLimit ? " (node limit hit)" : "", privacy: .public); first \(times[0], format: .fixed(precision: 1), privacy: .public) ms, median \(sorted[sorted.count / 2], format: .fixed(precision: 1), privacy: .public) ms, max \(sorted.last ?? 0, format: .fixed(precision: 1), privacy: .public) ms; \(roles, privacy: .public)"
            )
        }
    }
}

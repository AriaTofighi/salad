// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladAX
import SaladKit
import os

/// `--bench <bundle-id>…`: measures element discovery in running apps without showing
/// anything, logs the results and quits (PLAN.md §9).
///
/// Launch it through `open` so macOS attributes it to Salad and its Accessibility grant:
///
///     open build/debug/Salad.app --args --bench com.apple.finder com.apple.Notes
///     log show --last 1m --info --predicate 'subsystem == "app.salad.Salad" AND category == "bench"'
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
                guard depth <= 6, out.count < 120 else { return }
                let v = e.values(["AXRole", "AXSubrole", "AXTitle", "AXPosition", "AXSize"])
                let frame = AXDecode.size(v[4]).map { "\(Int($0.width))x\(Int($0.height))" } ?? "-"
                let kids = e.elements("AXChildren")
                out.append(
                    String(repeating: "  ", count: depth)
                        + "\(v[0] as? String ?? "?") \(v[1] as? String ?? "") '\((v[2] as? String ?? "").prefix(30))' \(frame) kids=\(kids.count) actions=\(e.actionNames().joined(separator: ","))"
                )
                for k in kids { visit(k, depth + 1) }
            }
            if let w = root.element("AXFocusedWindow") { visit(w, 0) }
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

        for bundleID in bundleIDs {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
                log.error("bench \(bundleID, privacy: .public): not running")
                continue
            }
            var times: [Double] = []
            var last: ElementDiscovery.Result?
            for _ in 0..<runs {
                let result = await discovery.discover(pid: app.processIdentifier, visibleArea: area)
                times.append(Double(ModeController.ms(result.duration)) ?? 0)
                last = result
            }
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

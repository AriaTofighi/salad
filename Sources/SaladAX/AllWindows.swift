// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreGraphics
import SaladKit

/// Labels across every visible window, not just the front one (PLAN.md X8).
public enum AllWindows {
    /// An on-screen window, front to back.
    public struct Window: Sendable, Equatable {
        public let pid: pid_t
        public let frame: CGRect
        /// 0 is the frontmost.
        public let order: Int
    }

    /// Normal app windows on screen, front to back (PLAN.md §4.3, "Occlusion filtering"):
    /// Salad's own windows, invisible ones, tiny ones and system layers are left out.
    public static func visibleWindows(excluding excluded: Set<pid_t>) -> [Window] {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        var windows: [Window] = []
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != own,
                !excluded.contains(pid),
                ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05,
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds), frame.width >= 60, frame.height >= 40
            else { continue }
            windows.append(Window(pid: pid, frame: frame, order: windows.count))
        }
        return windows
    }

    /// Whether `point` is hidden by a window in front of the one at `order`.
    public static func isCovered(_ point: CGPoint, order: Int, in windows: [Window]) -> Bool {
        windows.contains { $0.order < order && $0.frame.contains(point) }
    }
}

extension ElementDiscovery {
    /// The elements of one app's windows that match `frames`, one list per frame.
    public func discover(
        pid: pid_t, windowFrames: [CGRect], visibleArea: CGRect, webDetection: DetectionMode = .fast
    ) async -> [[UIElementSnapshot]] {
        let options = TreeWalker.Options(webDetection: webDetection)
        return await pool.run(pid: pid) {
            let app = AXElement.application(pid: pid)
            app.setMessagingTimeout(0.15)
            let axWindows = app.elements("AXWindows").compactMap { window -> (AXElement, CGRect)? in
                let values = window.values(["AXPosition", "AXSize"])
                guard let origin = AXDecode.point(values[0]), let size = AXDecode.size(values[1]) else { return nil }
                return (window, CGRect(origin: origin, size: size))
            }
            return windowFrames.map { frame in
                // Match the window server's window to the app's own by frame.
                guard
                    let match = axWindows.first(where: {
                        abs($0.1.minX - frame.minX) < 3 && abs($0.1.minY - frame.minY) < 3
                            && abs($0.1.width - frame.width) < 3 && abs($0.1.height - frame.height) < 3
                    })
                else { return [] }
                var result = TreeWalker.Result()
                TreeWalker.walk(root: match.0, clip: visibleArea.intersection(frame), options: options, into: &result)
                return Deduplicator.deduplicate(result.elements)
            }
        }
    }
}

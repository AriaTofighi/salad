// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import ApplicationServices
import SaladAX
import SaladKit

/// Reads Mission Control from the Dock's accessibility tree (PLAN.md §4.9).
///
/// While Mission Control is open, the Dock exposes a screen-sized group holding one button per
/// window thumbnail, plus a strip of buttons for the desktops (Spaces). Nothing here relies on
/// the Dock's titles, which are localized: the layout is recognised by roles and sizes. This is
/// the part most likely to change between macOS versions, so it's kept in one place.
public enum MissionControl {
    public static let dockBundleID = "com.apple.dock"

    public enum TargetKind: String, Sendable {
        case window, space
    }

    public struct Target: Sendable {
        public let element: AXElement
        public let frame: CGRect
        public let title: String?
        public let kind: TargetKind
    }

    public static var dockPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: dockBundleID).first?.processIdentifier
    }

    /// Thumbnails smaller than this are part of the desktops strip, not windows.
    static let minimumThumbnail = CGSize(width: 90, height: 70)

    /// The Mission Control group, if Mission Control is open. Run on the Dock's AX queue.
    static func overview(dock: AXElement) -> (group: AXElement, frame: CGRect)? {
        for child in dock.elements("AXChildren") {
            let values = child.values(["AXRole", "AXPosition", "AXSize"])
            guard values[0] as? String == "AXGroup", let origin = AXDecode.point(values[1]),
                let size = AXDecode.size(values[2]), size.width >= 400, size.height >= 300
            else { continue }
            return (child, CGRect(origin: origin, size: size))
        }
        return nil
    }

    /// Whether Mission Control is open right now. Run on the Dock's AX queue.
    public static func isOpen(dockPID: pid_t) -> Bool {
        let dock = AXElement.application(pid: dockPID)
        dock.setMessagingTimeout(0.15)
        return overview(dock: dock) != nil
    }

    /// The window thumbnails and desktops shown, in reading order. Run on the Dock's AX queue.
    public static func targets(dockPID: pid_t) -> [Target] {
        let dock = AXElement.application(pid: dockPID)
        dock.setMessagingTimeout(0.15)
        guard let (group, _) = overview(dock: dock) else { return [] }

        var targets: [Target] = []
        var stack: [(AXElement, Int)] = [(group, 0)]
        while let (element, depth) = stack.popLast(), depth < 8, targets.count < 300 {
            let values = element.values(["AXRole", "AXPosition", "AXSize", "AXTitle"])
            guard let role = values[0] as? String else { continue }
            if role == "AXButton", let origin = AXDecode.point(values[1]), let size = AXDecode.size(values[2]) {
                let title = (values[3] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let isWindow = size.width >= minimumThumbnail.width && size.height >= minimumThumbnail.height
                // The strip's "add desktop" button is big but has no title; desktops have one.
                if isWindow, title == nil { continue }
                targets.append(
                    Target(
                        element: element, frame: CGRect(origin: origin, size: size), title: title,
                        kind: isWindow ? .window : .space))
                continue
            }
            for child in element.elements("AXChildren").reversed() { stack.append((child, depth + 1)) }
        }
        return targets
    }

    /// Which app owns each window title, from the apps' own accessibility windows. Window titles
    /// from the window server need Screen Recording permission; these don't. Run off the main thread.
    public static func owners(ofTitles titles: Set<String>, among pids: [pid_t]) -> [String: pid_t] {
        var owners: [String: pid_t] = [:]
        for pid in pids where owners.count < titles.count {
            let app = AXElement.application(pid: pid)
            app.setMessagingTimeout(0.08)
            for window in app.elements("AXWindows") {
                guard let title = window.string("AXTitle"), titles.contains(title), owners[title] == nil else {
                    continue
                }
                owners[title] = pid
            }
        }
        return owners
    }
}

/// Tells Salad when Mission Control opens and closes (PLAN.md §4.9, "Detecting Mission Control").
///
/// Opening Mission Control doesn't change the frontmost app, so this listens to the Dock's
/// Exposé notifications instead. Their names are undocumented; if a macOS version stops sending
/// them, the shortcut still works because each activation checks `MissionControl.isOpen`.
@MainActor
public final class MissionControlWatcher {
    public var onOpen: () -> Void = {}
    public var onClose: () -> Void = {}

    static let openNotifications = ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeShowDesktop"]
    static let closeNotifications = ["AXExposeExit"]

    private var observer: AXObserver?
    private var source: CFRunLoopSource?
    private var dockPID: pid_t?
    private var relaunchObserver: NSObjectProtocol?

    public init() {}

    public func start() {
        attach()
        // The Dock restarts now and then (and when settings change); re-attach when it does.
        relaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if app?.bundleIdentifier == MissionControl.dockBundleID { self?.attach() }
            }
        }
    }

    private func attach() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        observer = nil
        source = nil
        guard let pid = MissionControl.dockPID else { return }
        dockPID = pid

        var created: AXObserver?
        guard AXObserverCreate(pid, missionControlCallback, &created) == .success, let created else { return }
        let dock = AXElement.application(pid: pid)
        dock.setMessagingTimeout(0.2)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var registered = 0
        for name in Self.openNotifications + Self.closeNotifications
        where AXObserverAddNotification(created, dock.ref, name as CFString, refcon) == .success {
            registered += 1
        }
        let runLoopSource = AXObserverGetRunLoopSource(created)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        observer = created
        source = runLoopSource
        Log.modes.info("Watching Mission Control: \(registered, privacy: .public) Dock notifications registered")
    }

    fileprivate func received(_ name: String) {
        if Self.openNotifications.contains(name) {
            Log.modes.info("Mission Control opened (\(name, privacy: .public))")
            onOpen()
        } else if Self.closeNotifications.contains(name) {
            Log.modes.info("Mission Control closed")
            onClose()
        }
    }
}

private func missionControlCallback(
    _ observer: AXObserver, _ element: AXUIElement, _ name: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    // The run loop source is on the main run loop, so this runs on the main thread.
    let address = UInt(bitPattern: refcon)
    let notification = name as String
    MainActor.assumeIsolated {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
        Unmanaged<MissionControlWatcher>.fromOpaque(pointer).takeUnretainedValue().received(notification)
    }
}

/// Turns Mission Control's thumbnails into labelable elements (PLAN.md §4.9).
public final class MissionControlDiscovery: Sendable {
    public struct Result: Sendable {
        public let dockPID: pid_t
        public let elements: [UIElementSnapshot]
        /// The app owning each element's window, where known (nil for desktops).
        public let owners: [pid_t?]
        public let duration: Duration
    }

    private let pool: AXWorkerPool

    public init(pool: AXWorkerPool) {
        self.pool = pool
    }

    /// `nil` if Mission Control isn't open.
    /// - Parameter appPIDs: Running apps to look window titles up in, for app icons.
    public func discover(appPIDs: [pid_t]) async -> Result? {
        guard let dockPID = MissionControl.dockPID else { return nil }
        return await pool.run(pid: dockPID) { () -> Result? in
            let start = ContinuousClock.now
            let targets = MissionControl.targets(dockPID: dockPID)
            guard !targets.isEmpty else { return nil }
            let titles = Set(targets.filter { $0.kind == .window }.compactMap(\.title))
            let owners = MissionControl.owners(ofTitles: titles, among: appPIDs)
            let elements = targets.map { target in
                UIElementSnapshot(
                    element: target.element, role: "AXButton", subrole: target.kind.rawValue,
                    text: ElementText(title: target.title), frame: target.frame, canPress: true, depth: 0)
            }
            return Result(
                dockPID: dockPID, elements: elements,
                owners: targets.map { target in target.kind == .window ? target.title.flatMap { owners[$0] } : nil },
                duration: ContinuousClock.now - start)
        }
    }
}

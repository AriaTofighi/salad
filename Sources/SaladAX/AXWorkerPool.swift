// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Foundation
import os

/// Runs blocking AX calls off the Swift concurrency thread pool (PLAN.md §4.3, "Threading").
///
/// Each target app gets one serial queue: an app answers AX requests on its own main thread,
/// one at a time, so parallel requests to the same app gain nothing and can stall it.
/// Different apps are queried in parallel.
///
/// Actions (`AXPress`) go to a separate queue per app, because a press on a menu-opening
/// control can block until the menu closes and must not hold up discovery.
///
/// Salad's own windows (the welcome tour's practice controls, Settings) are the exception: AX calls
/// into your own process don't cross to another app's main thread but run AppKit and SwiftUI
/// code right on the calling thread, which must be the main thread. They go to the main queue.
public final class AXWorkerPool: Sendable {
    private let discoveryQueues = OSAllocatedUnfairLock(initialState: [pid_t: DispatchQueue]())
    private let actionQueues = OSAllocatedUnfairLock(initialState: [pid_t: DispatchQueue]())

    public init() {}

    /// Runs `work` on the app's discovery queue and returns its result.
    public func run<T: Sendable>(pid: pid_t, _ work: @escaping @Sendable () -> T) async -> T {
        let queue = Self.queue(for: pid, in: discoveryQueues, kind: "discovery")
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// A menu item can close a menu (or open a submenu) while an earlier press is still waiting.
    /// Dispatch each selection independently so nested menus can finish their opening presses.
    public func perform(pid: pid_t, selectingMenuItem: Bool = false, _ work: @escaping @Sendable () -> Void) {
        if selectingMenuItem {
            if pid == Self.ownPID {
                // AppKit can run this in its nested menu tracking loop on the main thread.
                RunLoop.main.perform(inModes: [.common], block: work)
            } else {
                DispatchQueue.global(qos: .userInteractive).async(execute: work)
            }
            return
        }
        Self.queue(for: pid, in: actionQueues, kind: "action").async(execute: work)
    }

    /// Drops the queues of an app that quit.
    public func forget(pid: pid_t) {
        _ = discoveryQueues.withLock { $0.removeValue(forKey: pid) }
        _ = actionQueues.withLock { $0.removeValue(forKey: pid) }
    }

    private static let ownPID = ProcessInfo.processInfo.processIdentifier

    private static func queue(
        for pid: pid_t, in queues: OSAllocatedUnfairLock<[pid_t: DispatchQueue]>, kind: String
    ) -> DispatchQueue {
        if pid == ownPID { return .main }
        return queues.withLock { map in
            if let queue = map[pid] { return queue }
            let queue = DispatchQueue(label: "io.github.ariatofighi.salad.ax.\(kind).\(pid)", qos: .userInteractive)
            map[pid] = queue
            return queue
        }
    }
}

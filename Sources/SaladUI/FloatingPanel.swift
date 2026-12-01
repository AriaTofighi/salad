// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// A borderless, non-activating panel that floats above everything and hosts a SwiftUI view
/// (PLAN.md §4.6). It never takes keyboard focus away from the app being controlled.
@MainActor
public final class FloatingPanel<Content: View> {
    private let panel: NSPanel
    private let hosting: NSHostingView<Content>

    public init(rootView: Content) {
        hosting = NSHostingView(rootView: rootView)
        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false  // the SwiftUI content draws its own
        panel.animationBehavior = .none  // appear instantly, like the labels
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = hosting
    }

    public var isVisible: Bool { panel.isVisible }

    /// Shows the panel with its top edge centred on `topCenter` (Cocoa coordinates),
    /// kept inside the screen that contains that point.
    public func show(topCenter: CGPoint) {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        var frame = CGRect(
            x: topCenter.x - size.width / 2, y: topCenter.y - size.height, width: size.width, height: size.height)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(topCenter, $0.frame, false) }) ?? NSScreen.main {
            let bounds = screen.visibleFrame
            frame.origin.x = min(max(frame.minX, bounds.minX + 8), bounds.maxX - size.width - 8)
            frame.origin.y = min(max(frame.minY, bounds.minY + 8), bounds.maxY - size.height - 8)
        }
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    /// Re-fits the panel to its content, keeping its top edge where it is.
    public func refit() {
        guard panel.isVisible else { return }
        let top = CGPoint(x: panel.frame.midX, y: panel.frame.maxY)
        show(topCenter: top)
    }

    public func hide() {
        panel.orderOut(nil)
    }
}

extension View {
    /// Liquid Glass on macOS 26 and later, a material background before that.
    ///
    /// `glassEffect` exists only in the macOS 26 SDK (Swift 6.2 toolchains), so builds with an
    /// older Xcode compile just the material path.
    @ViewBuilder
    func saladPanelBackground(cornerRadius: CGFloat) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                materialBackground(cornerRadius: cornerRadius)
            }
        #else
            materialBackground(cornerRadius: cornerRadius)
        #endif
    }

    private func materialBackground(cornerRadius: CGFloat) -> some View {
        self
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.15), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }
}

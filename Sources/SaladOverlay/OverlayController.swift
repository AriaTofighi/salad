// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import QuartzCore
import SaladKit

/// Draws labels above everything, on every screen (PLAN.md §4.6).
///
/// One transparent, click-through, non-activating panel per screen, kept alive between
/// activations. Labels are plain Core Animation layers, so hundreds render within a frame.
@MainActor
public final class OverlayController {
    /// One label to draw: its text and the element's frame in AX coordinates.
    public struct Item {
        public let label: String
        public let axFrame: CGRect
        /// Overrides `labelPosition` for this label (Mission Control centres them).
        public let position: AppSettings.LabelPosition?
        /// An app icon drawn under the label (Mission Control thumbnails).
        public let icon: NSImage?

        public init(label: String, axFrame: CGRect, position: AppSettings.LabelPosition? = nil, icon: NSImage? = nil) {
            self.label = label
            self.axFrame = axFrame
            self.position = position
            self.icon = icon
        }
    }

    public var theme: LabelTheme = .classic
    /// Where each label sits relative to its element.
    public var labelPosition = AppSettings.LabelPosition.topLeft

    private var panels: [(screen: NSScreen, panel: NSPanel)] = []
    private var labels: [(item: Item, layer: CALayer, text: CATextLayer)] = []
    private var focusRing: CALayer?
    private var screenObserver: NSObjectProtocol?

    /// Colour of the ring around the focused target in search mode.
    public var focusColor = NSColor.systemGreen

    public init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildPanels() }
        }
    }

    public private(set) var isVisible = false

    /// Shows labels for `items`, replacing any shown now. Returns `false` if there's no screen
    /// to draw on. Replacing doesn't hide the panels, so search can redraw on every keystroke
    /// without flicker.
    @discardableResult
    public func show(_ items: [Item]) -> Bool {
        guard let space = CoordinateSpace.current() else { return false }
        if panels.count != NSScreen.screens.count { rebuildPanels() }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeLabels()
        for item in items {
            let cocoa = space.cocoaRect(fromAX: item.axFrame)
            guard
                let host = panelIndex(containing: cocoa.center)
                    ?? panelIndex(containing: CGPoint(x: cocoa.minX, y: cocoa.maxY))
            else { continue }
            let (screen, panel) = panels[host]
            guard let root = panel.contentView?.layer else { continue }

            let (layer, text) = makeLabel(item.label, scale: screen.backingScaleFactor)
            let size = layer.bounds.size
            // Label's bottom-left corner, in global Cocoa coordinates.
            let corner: CGPoint
            switch item.position ?? labelPosition {
            case .topLeft: corner = CGPoint(x: cocoa.minX, y: cocoa.maxY - size.height)
            case .leftCenter: corner = CGPoint(x: cocoa.minX, y: cocoa.midY - size.height / 2)
            case .center: corner = CGPoint(x: cocoa.midX - size.width / 2, y: cocoa.midY - size.height / 2)
            }
            var origin = CGPoint(x: corner.x - screen.frame.minX, y: corner.y - screen.frame.minY)
            // Keep the whole label on its screen.
            origin.x = min(max(origin.x, 0), screen.frame.width - layer.bounds.width)
            origin.y = min(max(origin.y, 0), screen.frame.height - layer.bounds.height)
            layer.frame.origin = origin
            if let icon = item.icon, let image = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                // The app's icon, just below the label.
                let side: CGFloat = 32
                let iconLayer = CALayer()
                iconLayer.contents = image
                iconLayer.contentsGravity = .resizeAspect
                iconLayer.frame = CGRect(x: size.width / 2 - side / 2, y: -side - 4, width: side, height: side)
                iconLayer.shadowOpacity = 0.3
                iconLayer.shadowRadius = 3
                layer.addSublayer(iconLayer)
            }
            root.addSublayer(layer)
            labels.append((item, layer, text))
        }
        CATransaction.commit()

        if !isVisible {
            for (_, panel) in panels { panel.orderFrontRegardless() }
            isVisible = true
        }
        return true
    }

    /// Draws a ring around `axFrame` (or removes it for `nil`).
    public func setFocus(_ axFrame: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        focusRing?.removeFromSuperlayer()
        focusRing = nil

        guard let axFrame, let space = CoordinateSpace.current() else { return }
        let cocoa = space.cocoaRect(fromAX: axFrame).insetBy(dx: -3, dy: -3)
        guard let host = panelIndex(containing: cocoa.center), let root = panels[host].panel.contentView?.layer
        else { return }
        let screen = panels[host].screen

        let ring = CALayer()
        ring.frame = cocoa.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        ring.borderColor = focusColor.cgColor
        ring.borderWidth = 2.5
        ring.cornerRadius = 5
        ring.backgroundColor = focusColor.withAlphaComponent(0.08).cgColor
        ring.contentsScale = screen.backingScaleFactor
        // Under the labels, so the focused element's own label stays readable.
        root.insertSublayer(ring, at: 0)
        focusRing = ring
    }

    /// Hides labels that don't start with `typed`, and dims the typed letters on the rest.
    public func update(typed: String) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (item, layer, text) in labels {
            let matches = item.label.hasPrefix(typed)
            layer.isHidden = !matches
            if matches { text.string = attributed(item.label, typedCount: typed.count) }
        }
        CATransaction.commit()
    }

    /// Colour of the scroll-mode border and area numbers.
    public var scrollColor = NSColor.systemBlue
    private var scrollLayers: [CALayer] = []

    /// Scroll mode (PLAN.md F5): a border around the active area, numbers 0–9 on the first ten.
    public func showScrollAreas(_ frames: [CGRect], active: Int) {
        guard let space = CoordinateSpace.current() else { return }
        if panels.count != NSScreen.screens.count { rebuildPanels() }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeLabels()
        focusRing?.removeFromSuperlayer()
        focusRing = nil
        for layer in scrollLayers { layer.removeFromSuperlayer() }
        scrollLayers.removeAll()

        for (index, frame) in frames.enumerated() {
            let cocoa = space.cocoaRect(fromAX: frame)
            guard let host = panelIndex(containing: cocoa.center), let root = panels[host].panel.contentView?.layer
            else { continue }
            let screen = panels[host].screen
            let local = cocoa.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            let isActive = index == active

            if isActive {
                let border = CALayer()
                border.frame = local.insetBy(dx: 1.5, dy: 1.5)
                border.borderColor = scrollColor.cgColor
                border.borderWidth = 3
                border.cornerRadius = 6
                border.contentsScale = screen.backingScaleFactor
                root.addSublayer(border)
                scrollLayers.append(border)
            }
            guard index < 10 else { continue }

            let badge = CATextLayer()
            badge.string = NSAttributedString(
                string: "\(index)",
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: isActive ? NSColor.white : scrollColor,
                ])
            badge.alignmentMode = .center
            badge.contentsScale = screen.backingScaleFactor
            badge.backgroundColor = (isActive ? scrollColor : NSColor.white.withAlphaComponent(0.92)).cgColor
            badge.borderColor = scrollColor.cgColor
            badge.borderWidth = 1.5
            badge.cornerRadius = 4
            badge.frame = CGRect(x: local.minX + 8, y: local.maxY - 8 - 20, width: 20, height: 20)
            root.addSublayer(badge)
            scrollLayers.append(badge)
        }
        CATransaction.commit()

        if !isVisible {
            for (_, panel) in panels { panel.orderFrontRegardless() }
            isVisible = true
        }
    }

    private var gridLayers: [CALayer] = []

    /// Grid mode (PLAN.md §4.13): a 3×3 grid over `rect` (AX coordinates), each cell marked with
    /// its key, and a dot where a click would land.
    public func showGrid(_ rect: CGRect, keys: [String]) {
        guard let space = CoordinateSpace.current() else { return }
        if panels.count != NSScreen.screens.count { rebuildPanels() }
        let cocoa = space.cocoaRect(fromAX: rect)
        guard let host = panelIndex(containing: cocoa.center), let root = panels[host].panel.contentView?.layer
        else { return }
        let screen = panels[host].screen
        let local = cocoa.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let scale = screen.backingScaleFactor

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeLabels()
        for layer in gridLayers { layer.removeFromSuperlayer() }
        gridLayers.removeAll()

        let tint = NSColor.systemOrange
        let frame = CALayer()
        frame.frame = local
        frame.backgroundColor = tint.withAlphaComponent(0.06).cgColor
        frame.borderColor = tint.cgColor
        frame.borderWidth = 2
        root.addSublayer(frame)
        gridLayers.append(frame)

        let cellWidth = local.width / 3
        let cellHeight = local.height / 3
        for line in 1...2 {
            for vertical in [true, false] {
                let divider = CALayer()
                divider.backgroundColor = tint.withAlphaComponent(0.8).cgColor
                divider.frame =
                    vertical
                    ? CGRect(
                        x: local.minX + CGFloat(line) * cellWidth - 0.5, y: local.minY, width: 1, height: local.height)
                    : CGRect(
                        x: local.minX, y: local.minY + CGFloat(line) * cellHeight - 0.5, width: local.width, height: 1)
                root.addSublayer(divider)
                gridLayers.append(divider)
            }
        }

        // Keys in their cells; row 0 is the top row, and Cocoa's y grows upward.
        let fontSize = max(10, min(36, min(cellWidth, cellHeight) * 0.35))
        for (index, key) in keys.prefix(9).enumerated() {
            let text = CATextLayer()
            text.string = NSAttributedString(
                string: key,
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold),
                    .foregroundColor: tint.withAlphaComponent(0.9),
                ])
            text.alignmentMode = .center
            text.contentsScale = scale
            let column = CGFloat(index % 3)
            let row = CGFloat(index / 3)
            let cell = CGRect(
                x: local.minX + column * cellWidth, y: local.maxY - (row + 1) * cellHeight, width: cellWidth,
                height: cellHeight)
            text.frame = CGRect(x: cell.minX, y: cell.midY - fontSize * 0.65, width: cell.width, height: fontSize * 1.3)
            root.addSublayer(text)
            gridLayers.append(text)
        }

        let dot = CALayer()
        dot.frame = CGRect(x: local.midX - 4, y: local.midY - 4, width: 8, height: 8)
        dot.cornerRadius = 4
        dot.backgroundColor = tint.cgColor
        root.addSublayer(dot)
        gridLayers.append(dot)
        CATransaction.commit()

        if !isVisible {
            for (_, panel) in panels { panel.orderFrontRegardless() }
            isVisible = true
        }
    }

    public func hide() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeLabels()
        focusRing?.removeFromSuperlayer()
        focusRing = nil
        for layer in scrollLayers { layer.removeFromSuperlayer() }
        scrollLayers.removeAll()
        for layer in gridLayers { layer.removeFromSuperlayer() }
        gridLayers.removeAll()
        CATransaction.commit()
        for (_, panel) in panels { panel.orderOut(nil) }
        isVisible = false
    }

    private func removeLabels() {
        for (_, layer, _) in labels { layer.removeFromSuperlayer() }
        labels.removeAll()
    }

    // MARK: Building

    private func makeLabel(_ label: String, scale: CGFloat) -> (CALayer, CATextLayer) {
        let string = attributed(label, typedCount: 0)
        let textSize = string.size()
        let size = CGSize(
            width: ceil(textSize.width) + theme.horizontalPadding * 2,
            height: ceil(textSize.height) + theme.verticalPadding * 2)

        let layer = CALayer()
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.anchorPoint = .zero
        layer.backgroundColor = theme.background.cgColor
        layer.borderColor = theme.border.cgColor
        layer.borderWidth = theme.borderWidth
        layer.cornerRadius = theme.cornerRadius
        layer.opacity = theme.opacity
        layer.shadowOpacity = theme.shadowOpacity
        layer.shadowRadius = 1.5
        layer.shadowOffset = CGSize(width: 0, height: -0.5)
        layer.contentsScale = scale

        let text = CATextLayer()
        text.string = string
        text.contentsScale = scale
        text.alignmentMode = .center
        text.frame = CGRect(
            x: 0, y: theme.verticalPadding, width: size.width, height: ceil(textSize.height))
        layer.addSublayer(text)
        return (layer, text)
    }

    /// Labels are shown in capitals for legibility; matching is case-insensitive.
    private func attributed(_ label: String, typedCount: Int) -> NSAttributedString {
        let display = label.uppercased()
        let result = NSMutableAttributedString(
            string: display, attributes: [.font: theme.font, .foregroundColor: theme.text])
        if typedCount > 0 {
            let length = min(typedCount, (display as NSString).length)
            result.addAttribute(.foregroundColor, value: theme.typedText, range: NSRange(location: 0, length: length))
        }
        return result
    }

    private func panelIndex(containing point: CGPoint) -> Int? {
        panels.firstIndex { NSMouseInRect(point, $0.screen.frame, false) }
    }

    private func rebuildPanels() {
        let wasVisible = isVisible
        hide()
        for (_, panel) in panels { panel.close() }
        panels = NSScreen.screens.map { screen in (screen, Self.makePanel(for: screen)) }
        if wasVisible { Log.overlay.info("Screens changed while labels were showing; labels cleared") }
    }

    private static func makePanel(for screen: NSScreen) -> NSPanel {
        let panel = NSPanel(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // No appear animation: labels and scroll outlines should be there the instant they're
        // ordered in, not zoom in (newer macOS animates borderless panels by default).
        panel.animationBehavior = .none
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setFrame(screen.frame, display: false)

        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        panel.contentView = view
        return panel
    }
}

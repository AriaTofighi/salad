// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import SaladKit
import SwiftUI

/// Records a new shortcut from the keyboard (PLAN.md F16).
///
/// - A key with modifiers records a chord. Function keys may be used alone.
/// - Tapping a modifier on its own records a modifier tap; tapping it twice, a double tap.
/// - Esc cancels; Delete removes the shortcut.
/// With the Hyper key on, Caps Lock + a key arrives as ⌃⌥⇧⌘ + key and records as Hyper.
@MainActor
@Observable
public final class ShortcutRecorder {
    /// Which row is recording, if any.
    public private(set) var recording: String?
    /// What's held right now, shown while recording.
    public private(set) var preview = ""

    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var finish: ((Shortcut?) -> Void)?
    @ObservationIgnored private var onRecordingChanged: (Bool) -> Void = { _ in }
    @ObservationIgnored private var pressed: (key: ModifierKey, at: Date)?
    @ObservationIgnored private var lastTap: (key: ModifierKey, at: Date)?
    @ObservationIgnored private var pendingSingle: DispatchWorkItem?

    public init() {}

    /// - Parameter onRecordingChanged: Salad suspends its own shortcuts while recording.
    public func setRecordingHandler(_ handler: @escaping (Bool) -> Void) {
        onRecordingChanged = handler
    }

    public func start(_ row: String, completion: @escaping (Shortcut?) -> Void) {
        stop()
        recording = row
        preview = ""
        finish = completion
        onRecordingChanged(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            self?.handle(event)
            return nil
        }
    }

    /// Stops without changing anything.
    public func stop() {
        pendingSingle?.cancel()
        pendingSingle = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording != nil { onRecordingChanged(false) }
        recording = nil
        finish = nil
        pressed = nil
        lastTap = nil
    }

    private func complete(_ shortcut: Shortcut?) {
        let finish = finish
        stop()
        finish?(shortcut)
    }

    private func handle(_ event: NSEvent) {
        let modifiers = ModifierSet(cgFlags: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)))

        if event.type == .keyDown {
            pendingSingle?.cancel()
            pressed = nil
            if modifiers.isEmpty, event.keyCode == 53 { return stop() }  // Esc: cancel
            if modifiers.isEmpty, event.keyCode == 51 || event.keyCode == 117 {  // Delete: remove
                let finish = finish
                stop()
                finish?(nil)
                return
            }
            let isFunctionKey = KeyNames.special[event.keyCode]?.hasPrefix("F") == true
            guard !modifiers.isEmpty || isFunctionKey else {
                NSSound.beep()  // a bare letter can't be a system-wide shortcut
                return
            }
            return complete(.chord(keyCode: event.keyCode, modifiers: modifiers))
        }

        // flagsChanged: modifier-only shortcuts.
        preview = modifiers.symbols
        guard let key = ModifierKey(keyCode: event.keyCode) else { return }
        let isDown = event.modifierFlags.rawValue & UInt(key.deviceFlag) != 0
        if isDown {
            pressed = modifiers == key.modifier ? (key, Date()) : nil
            return
        }
        guard let start = pressed, start.key == key, Date().timeIntervalSince(start.at) < 0.4 else {
            pressed = nil
            return
        }
        pressed = nil
        if let last = lastTap, last.key == key, Date().timeIntervalSince(last.at) < 0.35 {
            pendingSingle?.cancel()
            return complete(.modifierTap(key: key, double: true))
        }
        lastTap = (key, Date())
        // Wait briefly for a second tap before settling on a single one.
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.complete(.modifierTap(key: key, double: false)) }
        }
        pendingSingle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: work)
    }
}

/// One shortcut row: shows the shortcut, records a new one, warns about conflicts.
struct ShortcutField: View {
    let title: String
    let id: String
    @Binding var shortcut: Shortcut?
    let recorder: ShortcutRecorder
    let keyName: (UInt16) -> String

    var body: some View {
        LabeledContent(title) {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    Button(action: toggleRecording) {
                        Text(label)
                            .frame(minWidth: 150)
                            .foregroundStyle(
                                isRecording ? Color.accentColor : (shortcut == nil ? .secondary : .primary))
                    }
                    if shortcut != nil, !isRecording {
                        Button {
                            shortcut = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove this shortcut")
                    }
                }
                if let shortcut, let conflict = ShortcutConflicts.conflict(for: shortcut) {
                    Label(conflict, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var isRecording: Bool { recorder.recording == id }

    private var label: String {
        if isRecording { return recorder.preview.isEmpty ? "Type a shortcut…" : recorder.preview }
        return shortcut?.displayName(keyName: keyName) ?? "Not set"
    }

    private func toggleRecording() {
        if isRecording { return recorder.stop() }
        recorder.start(id) { new in shortcut = new }
    }
}

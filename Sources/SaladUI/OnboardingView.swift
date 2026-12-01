// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import SaladKit
import SwiftUI

/// What the welcome tour needs from the app, and its progress (PLAN.md §4.15).
@MainActor
@Observable
public final class OnboardingModel {
    public enum Step: Int, CaseIterable {
        case welcome, access, shortcuts, practice, done
    }

    public var step = Step.welcome
    public var clickedTomato = false
    public var foundCucumber = false
    public var scrolledToBottom = false

    /// Label-mode shortcuts the tour offers.
    public enum ShortcutChoice: CaseIterable, Sendable {
        case shiftCommandSpace, rightCommandTap
        /// One the user recorded.
        case custom
    }

    /// The current label-mode shortcut, kept up to date by the app.
    public var labelShortcutText = "⇧⌘Space"
    /// Which option the current shortcut is.
    public var shortcutChoice = ShortcutChoice.shiftCommandSpace
    /// What the current shortcut conflicts with, if anything.
    public var labelShortcutConflict: String?
    /// Siri may use ⇧⌘Space on this Mac, so tapping Right ⌘ is suggested instead.
    public var siriMayUseShiftCommandSpace = false
    /// Picks one of the preset options (not `.custom`).
    @ObservationIgnored public var chooseShortcut: (ShortcutChoice) -> Void = { _ in }
    @ObservationIgnored public var recordShortcut: (Shortcut) -> Void = { _ in }
    @ObservationIgnored public var openSettings: () -> Void = {}
    @ObservationIgnored public var finish: () -> Void = {}

    public init() {}

    func next() {
        step = Step(rawValue: step.rawValue + 1) ?? .done
    }
}

/// The welcome tour: what Salad is, Accessibility access, shortcuts, a practice playground,
/// and a cheat sheet.
public struct OnboardingView: View {
    private let model: OnboardingModel
    private let permission: AccessibilityPermission
    private let recorder: ShortcutRecorder
    @FocusState private var shortcutListFocused: Bool

    public init(model: OnboardingModel, permission: AccessibilityPermission, recorder: ShortcutRecorder) {
        self.model = model
        self.permission = permission
        self.recorder = recorder
    }

    public var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.step {
                case .welcome: welcome
                case .access: access
                case .shortcuts: shortcuts
                case .practice: PracticeView(model: model)
                case .done: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)

            Divider()
            HStack {
                StepDots(current: model.step)
                Spacer()
                if model.step == .practice {
                    Button("Skip") { model.next() }
                }
                Button(model.step == .done ? "Start Using Salad" : "Continue") {
                    model.step == .done ? model.finish() : model.next()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.step == .access && !permission.isGranted)
            }
            .padding(16)
        }
        .frame(width: 540, height: 480)
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
            Text("Salad")
                .font(.system(size: 40, weight: .bold))
            Text("Click anything with your keyboard.")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private var access: some View {
        AccessibilityStepView(permission: permission, onContinue: { model.next() }, showsContinue: false)
    }

    private static let recorderID = "tour"

    private var shortcuts: some View {
        VStack(spacing: 18) {
            Text("How do you want to show labels?")
                .font(.title2.weight(.semibold))
            VStack(spacing: 8) {
                ForEach(OnboardingModel.ShortcutChoice.allCases, id: \.self) { choice in
                    ShortcutChoiceRow(
                        title: title(for: choice), detail: detail(for: choice),
                        detailIsWarning: choice == .custom && model.labelShortcutConflict != nil,
                        trailing: trailing(for: choice),
                        selected: isSelected(choice), recommended: choice == recommendedChoice
                    ) { select(choice) }
                }
            }
            .frame(width: 440)
            // ↑ and ↓ move the selection, like a radio group. The rows show the selection, so the
            // list itself needs no focus ring.
            .focusable()
            .focused($shortcutListFocused)
            .focusEffectDisabled()
            .onKeyPress(.upArrow) { moveShortcutChoice(by: -1) }
            .onKeyPress(.downArrow) { moveShortcutChoice(by: 1) }
            .onAppear { shortcutListFocused = true }
            .onDisappear { recorder.stop() }
            Text("You can change this any time in Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var isRecording: Bool { recorder.recording == Self.recorderID }

    private func isSelected(_ choice: OnboardingModel.ShortcutChoice) -> Bool {
        isRecording ? choice == .custom : model.shortcutChoice == choice
    }

    private func select(_ choice: OnboardingModel.ShortcutChoice) {
        guard choice == .custom else {
            recorder.stop()
            return model.chooseShortcut(choice)
        }
        if isRecording { return recorder.stop() }
        recorder.start(Self.recorderID) { shortcut in
            // Delete would clear it; the tour always leaves a shortcut set.
            if let shortcut { model.recordShortcut(shortcut) }
        }
    }

    private func moveShortcutChoice(by offset: Int) -> KeyPress.Result {
        let choices = OnboardingModel.ShortcutChoice.allCases
        let current = choices.firstIndex(of: model.shortcutChoice) ?? 0
        let next = choices[min(max(current + offset, 0), choices.count - 1)]
        if next != model.shortcutChoice { select(next) }
        return .handled
    }

    private var recommendedChoice: OnboardingModel.ShortcutChoice {
        model.siriMayUseShiftCommandSpace ? .rightCommandTap : .shiftCommandSpace
    }

    private func title(for choice: OnboardingModel.ShortcutChoice) -> String {
        switch choice {
        case .shiftCommandSpace: "⇧⌘Space"
        case .rightCommandTap: "Tap Right ⌘"
        case .custom: "Record your own"
        }
    }

    private func detail(for choice: OnboardingModel.ShortcutChoice) -> String? {
        switch choice {
        case .shiftCommandSpace: model.siriMayUseShiftCommandSpace ? "Siri may also use this." : nil
        case .rightCommandTap: "Your ⌘ shortcuts still work."
        case .custom: isRecording ? nil : model.shortcutChoice == .custom ? model.labelShortcutConflict : nil
        }
    }

    /// The recorded shortcut, or a prompt while recording.
    private func trailing(for choice: OnboardingModel.ShortcutChoice) -> String? {
        guard choice == .custom else { return nil }
        if isRecording { return recorder.preview.isEmpty ? "Press keys…" : recorder.preview }
        return model.shortcutChoice == .custom ? model.labelShortcutText : nil
    }

    private var done: some View {
        VStack(spacing: 28) {
            Text("You're all set.")
                .font(.title.weight(.semibold))
            VStack(spacing: 10) {
                Keycap(text: model.labelShortcutText, large: true)
                Text("Show labels").foregroundStyle(.secondary)
            }
            Divider().frame(width: 360)
            VStack(spacing: 14) {
                Text("Then")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                HStack(alignment: .top, spacing: 22) {
                    cheat("/", "Search")
                    cheat("Space", "Scroll")
                    cheat(",", "Menus")
                    cheat("Tab", "Grid")
                    cheat("Esc", "Cancel")
                }
            }
            Button("Open Settings") { model.openSettings() }
                .buttonStyle(.link)
                .font(.callout)
        }
    }

    private func cheat(_ key: String, _ meaning: String) -> some View {
        VStack(spacing: 8) {
            Keycap(text: key, large: false)
            Text(meaning)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 64)
    }
}

/// One shortcut option in the tour: a radio-style card.
private struct ShortcutChoiceRow: View {
    let title: String
    let detail: String?
    let detailIsWarning: Bool
    let trailing: String?
    let selected: Bool
    let recommended: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.6))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(title).font(.body.weight(.semibold))
                        if recommended {
                            Text("Recommended")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    if let detail {
                        Text(detail)
                            .font(.callout)
                            .foregroundStyle(detailIsWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    }
                }
                Spacer(minLength: 0)
                if let trailing {
                    Text(trailing)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.1),
                        lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// A key drawn as a rounded keycap.
private struct Keycap: View {
    let text: String
    let large: Bool

    var body: some View {
        Text(text)
            .font(.system(size: large ? 26 : 17, weight: .semibold, design: .rounded))
            .padding(.horizontal, large ? 20 : 12)
            .frame(minWidth: large ? 0 : 44, minHeight: large ? 56 : 40)
            .background(
                RoundedRectangle(cornerRadius: large ? 12 : 9, style: .continuous)
                    .fill(.quaternary)
                    .shadow(color: .black.opacity(0.25), radius: 0, y: 1.5)
            )
    }
}

/// Three small tasks to try Salad on safe, made-up controls.
private struct PracticeView: View {
    let model: OnboardingModel

    private static let vegetables = [
        "Artichoke", "Beetroot", "Broccoli", "Carrot", "Celery", "Chard", "Cucumber", "Fennel", "Kale", "Leek",
        "Lettuce", "Okra", "Onion", "Parsnip", "Pea", "Radish", "Rocket", "Shallot", "Spinach", "Turnip",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Try it")
                .font(.title2.weight(.semibold))
            task(done: model.clickedTomato, text: "Click Tomato: **\(model.labelShortcutText)**, then its label.")
            task(
                done: model.foundCucumber,
                text: "Find Cucumber: **\(model.labelShortcutText)**, **/**, type it, Return.")
            task(
                done: model.scrolledToBottom,
                text: "Scroll to the end: **\(model.labelShortcutText)**, **Space**, hold **J**.")

            HStack(alignment: .top, spacing: 16) {
                Button("🍅 Tomato") { model.clickedTomato = true }
                    .controlSize(.large)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Self.vegetables + Self.vegetables.map { "Baby \($0.lowercased())" }, id: \.self) {
                            name in
                            Button(name) { if name == "Cucumber" { model.foundCucumber = true } }
                                .buttonStyle(.link)
                        }
                        Text("You reached the end 🎉")
                            .font(.callout.weight(.semibold))
                            .padding(.vertical, 6)
                            .onAppear { model.scrolledToBottom = true }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 170)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }
            if model.clickedTomato, model.foundCucumber, model.scrolledToBottom {
                Label("Nice.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func task(done: Bool, text: LocalizedStringKey) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? .green : .secondary)
        }
    }
}

private struct StepDots: View {
    let current: OnboardingModel.Step

    var body: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingModel.Step.allCases, id: \.rawValue) { step in
                Circle()
                    .fill(step == current ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current.rawValue + 1) of \(OnboardingModel.Step.allCases.count)")
    }
}

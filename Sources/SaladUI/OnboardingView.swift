// SPDX-License-Identifier: GPL-3.0-or-later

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

    /// The current label-mode shortcut, kept up to date by the app.
    public var labelShortcutText = "⇧⌘Space"
    @ObservationIgnored public var useHyperSet: () -> Void = {}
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

    public init(model: OnboardingModel, permission: AccessibilityPermission) {
        self.model = model
        self.permission = permission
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
            .padding(28)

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
        .frame(width: 600, height: 560)
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 18) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text("Welcome to Salad")
                .font(.largeTitle.weight(.semibold))
            Text(
                "Salad gives every button, link and field on your Mac a keyboard shortcut. Press one shortcut, a short label appears on everything you can click, and typing a label clicks it. You can also search controls by name and scroll with the keyboard."
            )
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Text("Free and open source. Nothing you do leaves your Mac.")
                .font(.callout)
                .foregroundStyle(.tertiary)
        }
    }

    private var access: some View {
        AccessibilityStepView(permission: permission, onContinue: { model.next() }, showsContinue: false)
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your shortcut")
                .font(.title2.weight(.semibold))
            Text(
                "Press **\(model.labelShortcutText)** in any app to show labels. From there, **/** searches controls by name, **Space** scrolls, **,** searches menu commands and **Tab** opens a grid to click anywhere."
            )
            .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Prefer shortcuts that never clash with other apps?", systemImage: "capslock")
                        .font(.headline)
                    Text(
                        "Turn Caps Lock into a Hyper key (⌃⌥⇧⌘) and use Hyper F for labels, Hyper S for search and Hyper J for scrolling. You can change this any time in Settings, and Caps Lock goes back to normal when you turn it off."
                    )
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Use Caps Lock as Hyper") {
                        model.useHyperSet()
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You're set")
                .font(.title2.weight(.semibold))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                cheat(model.labelShortcutText, "Show labels; type one to click it")
                cheat("/", "Search controls by name, then Return")
                cheat("Space", "Scroll: h j k l, d u, gg G, Tab for the next area")
                cheat(",", "Search the app's menu commands")
                cheat("Tab", "Grid: click anywhere, even without a label")
                cheat("⇧ ⌘ ⌥ ⌃ + Return", "Right-click, ⌘-click, hover, focus")
                cheat("Return twice", "Double-click")
                cheat("Esc", "Cancel")
            }
            Button("Open Settings") { model.openSettings() }
                .buttonStyle(.link)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cheat(_ keys: String, _ meaning: String) -> some View {
        GridRow {
            Text(keys)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .gridColumnAlignment(.trailing)
            Text(meaning).foregroundStyle(.secondary)
        }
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
            task(
                done: model.clickedTomato,
                text: "Press **\(model.labelShortcutText)**, then type the label on the Tomato button.")
            task(
                done: model.foundCucumber,
                text: "Press **\(model.labelShortcutText)**, then **/**, type **cucumber**, and press Return.")
            task(
                done: model.scrolledToBottom,
                text:
                    "Press **\(model.labelShortcutText)**, then **Space**, and hold **J** to scroll to the end of the list."
            )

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
                .frame(height: 200)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }
            if model.clickedTomato, model.foundCucumber, model.scrolledToBottom {
                Label("All done. Nice!", systemImage: "checkmark.seal.fill")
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

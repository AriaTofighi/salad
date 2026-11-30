// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit
import SaladOverlay
import SaladVision
import SwiftUI

/// Things the Settings window needs from the app.
@MainActor
public struct SettingsContext {
    public var keyName: (UInt16) -> String
    public var isLaunchAtLoginEnabled: () -> Bool
    public var setLaunchAtLogin: (Bool) -> Void
    public var appName: (String) -> String
    public var version: String
    public var showTour: () -> Void
    public var instantSpacesSupported: Bool
    /// The detector model was installed or removed.
    public var modelChanged: () -> Void
    public var openInspector: () -> Void

    public init(
        keyName: @escaping (UInt16) -> String, isLaunchAtLoginEnabled: @escaping () -> Bool,
        setLaunchAtLogin: @escaping (Bool) -> Void, appName: @escaping (String) -> String, version: String,
        showTour: @escaping () -> Void = {}, instantSpacesSupported: Bool = true,
        modelChanged: @escaping () -> Void = {}, openInspector: @escaping () -> Void = {}
    ) {
        self.openInspector = openInspector
        self.modelChanged = modelChanged
        self.instantSpacesSupported = instantSpacesSupported
        self.showTour = showTour
        self.keyName = keyName
        self.isLaunchAtLoginEnabled = isLaunchAtLoginEnabled
        self.setLaunchAtLogin = setLaunchAtLogin
        self.appName = appName
        self.version = version
    }
}

/// The Settings window (PLAN.md §4.14). Every change applies immediately and is saved to the
/// config file.
public struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General"
        case shortcuts = "Shortcuts"
        case labels = "Labels & Clicking"
        case appearance = "Appearance"
        case scrolling = "Scrolling"
        case spaces = "Mission Control"
        case apps = "Apps"
        case vision = "Vision"
        case stats = "Stats"
        case advanced = "Advanced"
        case about = "About"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .shortcuts: "command"
            case .labels: "character.cursor.ibeam"
            case .appearance: "paintpalette"
            case .scrolling: "arrow.up.and.down"
            case .spaces: "rectangle.3.group"
            case .apps: "square.grid.2x2"
            case .vision: "eye"
            case .stats: "chart.bar"
            case .advanced: "wrench.and.screwdriver"
            case .about: "info.circle"
            }
        }
    }

    private let store: SettingsStore
    private let stableLabels: StableLabelStore
    private let stats: StatsStore
    private let models: ModelStore
    private let context: SettingsContext
    private let recorder: ShortcutRecorder
    @State private var pane: Pane? = .general
    @State private var launchAtLogin = false
    @State private var confirmingReset = false

    public init(
        store: SettingsStore, stableLabels: StableLabelStore, stats: StatsStore, models: ModelStore,
        context: SettingsContext, recorder: ShortcutRecorder
    ) {
        self.models = models
        self.store = store
        self.stableLabels = stableLabels
        self.stats = stats
        self.context = context
        self.recorder = recorder
    }

    public var body: some View {
        // A plain sidebar and detail side by side, split by one hairline, rather than a split view
        // with its floating inset sidebar. The window's tall, transparent title bar sits over both;
        // the page title shares that band with the window buttons.
        HStack(spacing: 0) {
            List(Pane.allCases, selection: $pane) { pane in
                Label(pane.rawValue, systemImage: pane.symbol).tag(pane)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .frame(width: 200)
            .background(SidebarMaterial().ignoresSafeArea())

            Divider().ignoresSafeArea()

            detail
                .modifier(PageTitleBar(title: (pane ?? .general).rawValue, height: Self.titleBandHeight))
                .ignoresSafeArea(edges: .top)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 680, minHeight: 480)
        .onDisappear { recorder.stop() }
        .onChange(of: pane) { _, _ in recorder.stop() }  // don't keep catching keys on another page
    }

    /// The height of a window title bar with a unified toolbar, where the window buttons sit.
    private static let titleBandHeight: CGFloat = 52

    private var detail: some View {
        Form {
            switch pane ?? .general {
            case .general: general
            case .shortcuts: shortcuts
            case .labels: labels
            case .appearance: appearance
            case .scrolling: scrolling
            case .spaces: spaces
            case .apps: apps
            case .vision: VisionSettingsView(settings: store, models: models, modelChanged: context.modelChanged)
            case .stats: StatsView(stats: stats, settings: store, appName: context.appName)
            case .advanced: advanced
            case .about: about
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    /// A binding into the settings that saves on every change.
    private func binding<T>(_ path: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { store.settings[keyPath: path] }, set: { value in store.update { $0[keyPath: path] = value } })
    }

    // MARK: Panes

    @ViewBuilder private var general: some View {
        Section {
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onAppear { launchAtLogin = context.isLaunchAtLoginEnabled() }
                .onChange(of: launchAtLogin) { _, enabled in
                    guard enabled != context.isLaunchAtLoginEnabled() else { return }
                    context.setLaunchAtLogin(enabled)
                    launchAtLogin = context.isLaunchAtLoginEnabled()  // macOS may need approval first
                }
        }
        Section {
            Button("Show Welcome Tour") { context.showTour() }
        }
        Section("Sounds") {
            Toggle("Play sound when Salad clicks", isOn: binding(\.sounds.clicks))
            Toggle("Play sound when a key does nothing", isOn: binding(\.sounds.warnings))
        }
    }

    @ViewBuilder private var shortcuts: some View {
        Section {
            ShortcutField(
                title: "Show labels", id: "labels", shortcut: binding(\.shortcuts.labels), recorder: recorder,
                keyName: context.keyName)
            ShortcutField(
                title: "Search", id: "search", shortcut: binding(\.shortcuts.search), recorder: recorder,
                keyName: context.keyName)
            ShortcutField(
                title: "Scroll", id: "scroll", shortcut: binding(\.shortcuts.scroll), recorder: recorder,
                keyName: context.keyName)
            ShortcutField(
                title: "Menus", id: "palette", shortcut: binding(\.shortcuts.palette), recorder: recorder,
                keyName: context.keyName)
            ShortcutField(
                title: "Grid (click anywhere)", id: "grid", shortcut: binding(\.shortcuts.grid), recorder: recorder,
                keyName: context.keyName)
        } footer: {
            Text(
                "Click a shortcut, then press the new keys. Tap a modifier once or twice to use it alone, Delete to clear, or Esc to cancel. In label mode, press / for Search, Space for Scroll, \",\" for Menus, or Tab for Grid, so these shortcuts are optional."
            )
            .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Use Caps Lock as Hyper (⌃⌥⇧⌘)", isOn: binding(\.hyperKey.enabled))
            Toggle("Tap Caps Lock for Esc", isOn: binding(\.hyperKey.tapSendsEscape))
                .disabled(!store.settings.hyperKey.enabled)
        } header: {
            Text("Hyper key")
        } footer: {
            Text(
                "Hyper shortcuts rarely conflict with other apps. Caps Lock returns to normal when this is off or when Salad quits."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var labels: some View {
        Section {
            TextField("Letters", text: binding(\.labels.alphabet))
                .font(.system(.body, design: .monospaced))
            if let problem = store.settings.labels.alphabetProblem {
                Text(problem).foregroundStyle(.red).font(.caption)
            }
            Toggle("Match physical key positions", isOn: binding(\.labels.matchPhysicalKeys))
            Toggle("Label all visible windows", isOn: binding(\.labels.allWindows))
            Picker("Label position", selection: binding(\.labels.position)) {
                Text("Top left").tag(AppSettings.LabelPosition.topLeft)
                Text("Left center").tag(AppSettings.LabelPosition.leftCenter)
                Text("Center").tag(AppSettings.LabelPosition.center)
            }
        } header: {
            Text("Labels")
        } footer: {
            Text(
                "Labels use these letters, favoring the first ones. With physical key positions on, labels stay on the same keys as US QWERTY in other layouts."
            )
            .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Clicked controls keep their label", isOn: binding(\.labels.stableLabels))
            if store.settings.labels.stableLabels {
                StableLabelsEditor(
                    store: stableLabels, alphabet: store.settings.labels.cleanedAlphabet, appName: context.appName)
            }
        } header: {
            Text("Stable labels")
        } footer: {
            Text(
                "After you click a control with a label of two or more letters, it keeps that label next time. Labels unused for 30 days are forgotten."
            )
            .foregroundStyle(.secondary)
        }
        Section {
            Picker("Web page detection", selection: binding(\.clicking.webDetection)) {
                Text("Fast").tag(DetectionMode.fast)
                Text("Thorough").tag(DetectionMode.exhaustive)
            }
            Picker("Show labels again after a click", selection: binding(\.clicking.clickChain)) {
                Text("Never").tag(AppSettings.ClickChain.off)
                Text("When a menu opens").tag(AppSettings.ClickChain.menus)
                Text("Always").tag(AppSettings.ClickChain.always)
            }
            Toggle("Restore pointer position", isOn: binding(\.clicking.restoreCursor))
        } header: {
            Text("Clicking")
        } footer: {
            Text(
                "Thorough also finds clickable controls that aren't marked as buttons or links, but is slower on large pages. You can override this per app under Apps. Showing labels again lets you click through menus and dialogs in one go; it stops at text fields or with Esc."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var appearance: some View {
        Section {
            LabelPreview(appearance: store.settings.appearance)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            Picker("Theme", selection: binding(\.appearance.theme)) {
                Text("Classic").tag(AppSettings.Theme.classic)
                Text("Dark").tag(AppSettings.Theme.dark)
                Text("Light").tag(AppSettings.Theme.light)
                Text("High contrast").tag(AppSettings.Theme.highContrast)
                Text("Glass").tag(AppSettings.Theme.glass)
            }
            Picker("Size", selection: binding(\.appearance.size)) {
                Text("Small").tag(AppSettings.LabelSize.small)
                Text("Medium").tag(AppSettings.LabelSize.medium)
                Text("Large").tag(AppSettings.LabelSize.large)
                Text("Extra large").tag(AppSettings.LabelSize.extraLarge)
            }
            LabeledContent("Corner radius") {
                SliderWithValue(
                    value: binding(\.appearance.cornerRadius), range: 0...9,
                    format: { "\(Int($0.rounded())) pt" })
            }
            LabeledContent("Opacity") {
                SliderWithValue(
                    value: binding(\.appearance.opacity), range: 0.4...1,
                    format: { $0.formatted(.percent.precision(.fractionLength(0))) })
            }
        }
    }

    @ViewBuilder private var scrolling: some View {
        Section {
            LabeledContent("Speed") {
                Slider(value: binding(\.scrolling.speed), in: 300...3_000) {
                    Text("Speed")
                } minimumValueLabel: {
                    Image(systemName: "tortoise")
                } maximumValueLabel: {
                    Image(systemName: "hare")
                }
                .labelsHidden()
            }
            LabeledContent("Speed with ⇧") {
                Slider(value: binding(\.scrolling.dashSpeed), in: 150...8_000) {
                    Text("Speed with Shift")
                } minimumValueLabel: {
                    Image(systemName: "tortoise")
                } maximumValueLabel: {
                    Image(systemName: "hare")
                }
                .labelsHidden()
            }
        } footer: {
            Text(
                "Hold ⇧ while scrolling to use the second speed. You can set it slower than normal for fine scrolling."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var spaces: some View {
        Section {
            Toggle("Show labels automatically", isOn: binding(\.missionControl.autoActivate))
        } footer: {
            Text(
                "Labels appear on every window and desktop, with each window's app icon. You can also press your label shortcut while Mission Control is open."
            )
            .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Instant desktop switching (⌃← / ⌃→)", isOn: binding(\.missionControl.instantSpaceSwitching))
                .disabled(!context.instantSpacesSupported)
        } header: {
            Text("Spaces (experimental)")
        } footer: {
            Text(
                context.instantSpacesSupported
                    ? "Skips the slide animation. If a macOS update breaks it, ⌃← / ⌃→ fall back to normal switching."
                    : "Not available on this version of macOS yet."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var apps: some View {
        Section {
            ForEach(store.settings.apps.ignored, id: \.self) { bundleID in
                HStack {
                    AppNameLabel(bundleID: bundleID, name: context.appName(bundleID))
                        .help(bundleID)
                    Spacer()
                    Button {
                        store.update { $0.apps.ignored.removeAll { $0 == bundleID } }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Stop ignoring this app")
                    .accessibilityLabel("Stop ignoring \(context.appName(bundleID))")
                }
            }
            Button("Add App…") {
                for bundleID in Self.chooseApps() where !store.settings.apps.ignored.contains(bundleID) {
                    store.update { $0.apps.ignored.append(bundleID) }
                }
            }
        } header: {
            Text("Ignored apps")
        } footer: {
            Text("Salad stays inactive in these apps and passes all shortcuts through.")
                .foregroundStyle(.secondary)
        }
        Section {
            ForEach(store.settings.apps.overrides.keys.sorted(), id: \.self) { bundleID in
                AppOverrideRow(store: store, bundleID: bundleID, name: context.appName(bundleID))
            }
            Button("Add App…") {
                for bundleID in Self.chooseApps() where store.settings.apps.overrides[bundleID] == nil {
                    store.update { $0.apps.overrides[bundleID] = AppSettings.AppOverride() }
                }
            }
        } header: {
            Text("Per-app settings")
        }
    }

    @ViewBuilder private var advanced: some View {
        Section {
            LabeledContent("Settings file") {
                Text(store.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            if let error = store.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
                Button("Export…", action: export)
                Button("Import…", action: importFile)
            }
        } footer: {
            Text("Changes apply as soon as the file is saved, so you can manage it in your dotfiles.")
                .foregroundStyle(.secondary)
        }
        Section {
            LabeledContent("Accessibility Inspector") {
                Button("Open…") { context.openInspector() }
            }
            LabeledContent("Reset all settings") {
                Button("Reset to Defaults…", role: .destructive) { confirmingReset = true }
            }
            .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmingReset) {
                Button("Reset to Defaults", role: .destructive) { store.resetToDefaults() }
            } message: {
                Text("Your shortcuts, labels, appearance and per-app settings go back to how Salad started.")
            }
        }
    }

    @ViewBuilder private var about: some View {
        Section {
            LabeledContent("Version", value: context.version)
            LabeledContent("License", value: "GPL-3.0-or-later")
            if let repository = URL(string: "https://github.com/AriaTofighi/salad") {
                Link("Source code and issues", destination: repository)
            }
        } footer: {
            Text("Salad is free and open source. No trial, no license key, no telemetry.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Files

    private static func chooseApps() -> [String] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "salad-config.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportData().write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't export settings."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        do {
            try store.importData(data)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't import settings."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

/// A slider with its current value shown in grey beside it.
private struct SliderWithValue: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: $value, in: range)
            Text(format(value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .trailing)
        }
    }
}

/// The page title in the title bar band. Scrolled content passes under it: on macOS 26 the system's
/// scroll edge effect fades and blurs it, as in System Settings; earlier, a bar material hides it.
private struct PageTitleBar: ViewModifier {
    let title: String
    let height: CGFloat

    func body(content: Content) -> some View {
        let label = Text(title)
            .font(.title3.weight(.semibold))
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        // These APIs exist only in the macOS 26 SDK; older SDKs (and so older CI images) get the
        // bar material on every macOS.
        #if compiler(>=6.2)
            if #available(macOS 26, *) {
                content
                    .safeAreaBar(edge: .top, spacing: 0) { label }
                    .scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                content.safeAreaInset(edge: .top, spacing: 0) { label.background(.bar) }
            }
        #else
            content.safeAreaInset(edge: .top, spacing: 0) { label.background(.bar) }
        #endif
    }
}

private struct AppOverrideRow: View {
    let store: SettingsStore
    let bundleID: String
    let name: String

    var body: some View {
        HStack {
            AppNameLabel(bundleID: bundleID, name: name)
            Spacer()
            Picker("Web pages", selection: detection) {
                Text("Default").tag(DetectionMode?.none)
                Text("Fast").tag(DetectionMode?.some(.fast))
                Text("Thorough").tag(DetectionMode?.some(.exhaustive))
            }
            .labelsHidden()
            .frame(width: 120)
            Toggle("Vision", isOn: visionBinding)
                .help("Use Vision in this app even when it's off globally")
            Toggle("Mouse clicks", isOn: mouse)
                .help("Send a mouse click instead of an accessibility action")
            Button {
                store.update { $0.apps.overrides[bundleID] = nil }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove this app's settings")
            .accessibilityLabel("Remove settings for \(name)")
        }
    }

    private var detection: Binding<DetectionMode?> {
        Binding(
            get: { store.settings.apps.overrides[bundleID]?.webDetection },
            set: { value in store.update { $0.apps.overrides[bundleID, default: .init()].webDetection = value } })
    }

    private var visionBinding: Binding<Bool> {
        Binding(
            get: { store.settings.apps.overrides[bundleID]?.vision ?? store.settings.vision.enabled },
            set: { value in store.update { $0.apps.overrides[bundleID, default: .init()].vision = value } })
    }

    private var mouse: Binding<Bool> {
        Binding(
            get: { store.settings.apps.overrides[bundleID]?.preferMouseClicks ?? false },
            set: { value in store.update { $0.apps.overrides[bundleID, default: .init()].preferMouseClicks = value } })
    }
}

/// A few sample labels in the chosen theme, on a light and a dark background.
private struct LabelPreview: View {
    let appearance: AppSettings.Appearance

    var body: some View {
        let theme = LabelTheme(appearance)
        HStack(spacing: 0) {
            ForEach([Color(white: 0.95), Color(white: 0.15)], id: \.self) { background in
                HStack(spacing: 10) {
                    ForEach(["F", "J", "DK"], id: \.self) { text in
                        Text(text)
                            .font(.system(size: theme.fontSize, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(nsColor: theme.text))
                            .padding(.horizontal, theme.horizontalPadding)
                            .padding(.vertical, theme.verticalPadding)
                            .background(
                                Color(nsColor: theme.background), in: RoundedRectangle(cornerRadius: theme.cornerRadius)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.cornerRadius)
                                    .strokeBorder(Color(nsColor: theme.border), lineWidth: theme.borderWidth)
                            )
                            .shadow(color: .black.opacity(Double(theme.shadowOpacity)), radius: 1.5, y: 0.5)
                            .opacity(Double(theme.opacity))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(background)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Lists remembered labels by app, for renaming or removing them (PLAN.md §4.4).
private struct StableLabelsEditor: View {
    let store: StableLabelStore
    let alphabet: [Character]
    let appName: (String) -> String
    @State private var expanded: Set<String> = []
    @State private var confirmingForget: ForgetTarget?

    private enum ForgetTarget: Identifiable {
        case all
        case app(String)
        var id: String {
            switch self {
            case .all: "*"
            case .app(let bundleID): bundleID
            }
        }
    }

    var body: some View {
        if store.apps.isEmpty {
            Text("No labels remembered yet.").foregroundStyle(.secondary)
        } else {
            ForEach(store.apps.keys.sorted { appName($0) < appName($1) }, id: \.self) { bundleID in
                DisclosureGroup(isExpanded: isExpanded(bundleID)) {
                    let entries = store.labels(for: bundleID).sorted { $0.value.label < $1.value.label }
                    ForEach(entries, id: \.key) { signature, entry in
                        StableLabelRow(
                            store: store, bundleID: bundleID, signature: signature, entry: entry, alphabet: alphabet
                        )
                        .padding(.top, signature == entries.first?.key ? 8 : 0)
                    }
                    Button("Forget All for \(appName(bundleID))…", role: .destructive) {
                        confirmingForget = .app(bundleID)
                    }
                    .buttonStyle(.link)
                } label: {
                    // The whole header row opens and closes the group, not just the chevron.
                    LabeledContent {
                        Text("\(store.labels(for: bundleID).count)")
                    } label: {
                        AppNameLabel(bundleID: bundleID, name: appName(bundleID))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation { isExpanded(bundleID).wrappedValue.toggle() }
                    }
                }
            }
            Button("Forget All Labels…", role: .destructive) { confirmingForget = .all }
                .confirmationDialog(
                    forgetTitle,
                    isPresented: Binding(get: { confirmingForget != nil }, set: { if !$0 { confirmingForget = nil } }),
                    presenting: confirmingForget
                ) { target in
                    Button("Forget", role: .destructive) {
                        switch target {
                        case .all: store.removeAll()
                        case .app(let bundleID): store.removeAll(bundleID: bundleID)
                        }
                    }
                } message: { _ in
                    Text(
                        "Controls get new labels the next time you show labels. Labels you typed yourself are lost too."
                    )
                }
        }
    }

    private var forgetTitle: String {
        switch confirmingForget {
        case .app(let bundleID): "Forget all labels for \(appName(bundleID))?"
        default: "Forget all remembered labels?"
        }
    }

    private func isExpanded(_ bundleID: String) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(bundleID) },
            set: { open in
                if open { expanded.insert(bundleID) } else { expanded.remove(bundleID) }
            })
    }
}

private struct StableLabelRow: View {
    let store: StableLabelStore
    let bundleID: String
    let signature: String
    let entry: StableLabel
    let alphabet: [Character]
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var isRecording: Bool

    private var current: String { entry.label.uppercased() }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                // Works like a shortcut recorder: click, type the letters, and it saves itself once the
                // label is as long as the old one. Return saves early, Escape puts the old label back.
                TextField("Label", text: $text, prompt: Text(current))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 56)
                    .focused($isRecording)
                    .onSubmit { save() }
                    .onExitCommand(perform: cancel)
                    .onAppear { text = current }
                    .onChange(of: isRecording) { _, recording in
                        if recording {
                            text = ""
                            problem = nil
                        } else if text.isEmpty || text == current || problem != nil {
                            text = current
                            problem = nil
                        } else {
                            save(endRecording: false)
                            if problem != nil { text = current }
                        }
                    }
                    .onChange(of: text) { _, newValue in typed(newValue) }
                    .onChange(of: entry.label) { _, _ in if !isRecording { text = current } }
                Text(entry.name ?? "Unnamed")
                Text(entry.role.replacingOccurrences(of: "AX", with: ""))
                    .foregroundStyle(.secondary)
                    .font(.caption)
                Spacer()
                Button {
                    store.remove(signature: signature, bundleID: bundleID)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Forget this label")
                .accessibilityLabel("Forget label \(current)")
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            } else if isRecording {
                Text("Type a new label. Esc cancels.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Keeps only label letters, uppercased, and saves once the label reaches its old length.
    private func typed(_ value: String) {
        guard isRecording else { return }
        let allowed = String(value.uppercased().filter { alphabet.contains(Character($0.lowercased())) })
            .prefix(max(current.count, 1))
        if allowed != value {
            if allowed.count < value.count { NSSound.beep() }
            text = String(allowed)
            return
        }
        problem = nil
        if allowed.count == current.count { save() }
    }

    private func save(endRecording: Bool = true) {
        guard !text.isEmpty else { return cancel() }
        guard text != current else { return finish(endRecording) }
        problem = store.setLabel(text, signature: signature, bundleID: bundleID, alphabet: alphabet)
        if problem == nil { finish(endRecording) } else if endRecording { NSSound.beep() }
    }

    private func cancel() {
        text = current
        problem = nil
        finish(true)
    }

    private func finish(_ endRecording: Bool) {
        guard endRecording, isRecording else { return }
        isRecording = false
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
}

/// The translucent sidebar material, drawn behind the window like Finder's sidebar.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

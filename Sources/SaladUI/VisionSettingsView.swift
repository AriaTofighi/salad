// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit
import SaladVision
import SwiftUI

/// Settings → Vision (PLAN.md F13, §4.11).
struct VisionSettingsView: View {
    let settings: SettingsStore
    let models: ModelStore
    let modelChanged: () -> Void

    @State private var hasPermission = WindowCapture.hasPermission

    var body: some View {
        Section {
            Toggle("Find controls visually", isOn: bind(\.vision.enabled))
            if settings.settings.vision.enabled {
                LabeledContent("Screen Recording") {
                    if hasPermission {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Allow…") {
                            WindowCapture.requestPermission()
                            if let url = URL(
                                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                            {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
        } footer: {
            Text(
                "Salad can find controls that apps don't expose to accessibility, adding labels for them a moment after the others. It needs Screen Recording, but captures only the front window, only while labels are showing. Images stay on your Mac."
            )
            .foregroundStyle(.secondary)
        }
        // Notice when Screen Recording is allowed in System Settings, but only while it matters.
        .task(id: settings.settings.vision.enabled && !hasPermission) {
            guard settings.settings.vision.enabled, !hasPermission else { return }
            while !Task.isCancelled, !hasPermission {
                try? await Task.sleep(for: .seconds(1))
                hasPermission = WindowCapture.hasPermission
            }
        }

        Section {
            Toggle("Also use the downloaded detector", isOn: bind(\.vision.useDetector))
                .disabled(!settings.settings.vision.enabled)
            LabeledContent("Detector") { modelStatus }
        } header: {
            Text("Icon and button detector")
        } footer: {
            Text(
                "Text recognition is built in. The optional detector also finds icon-only buttons, checkboxes, and toggles. It's a separate download (about 20 MB, AGPL-3.0), verified against its published checksum before installing."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var modelStatus: some View {
        switch models.state {
        case .installed(let version):
            HStack {
                Text("Installed (\(version))")
                Button("Remove") {
                    models.remove()
                    modelChanged()
                }
            }
        case .downloading:
            ProgressView().controlSize(.small)
        case .failed(let message):
            VStack(alignment: .trailing) {
                Text(message).foregroundStyle(.red).font(.caption)
                downloadButton
            }
        case .notInstalled:
            downloadButton
        }
    }

    @ViewBuilder private var downloadButton: some View {
        if let manifest = ModelManifest.published {
            Button("Download (\(manifest.license))") {
                Task {
                    await models.install(manifest)
                    modelChanged()
                }
            }
        } else {
            Text("Not available yet").foregroundStyle(.secondary)
        }
    }

    private func bind<T>(_ path: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings.settings[keyPath: path] }, set: { value in settings.update { $0[keyPath: path] = value } })
    }
}

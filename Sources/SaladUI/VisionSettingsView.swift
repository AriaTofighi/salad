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
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Section {
            Toggle("Find controls apps don't expose, on screen", isOn: bind(\.vision.enabled))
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
                "Some apps draw buttons that accessibility can't see (canvas tools, games, some web toolbars). Vision reads the window in front of you on this Mac, never sending images anywhere, and adds labels for what it finds a moment after the others. It needs Screen Recording permission; Salad captures only that one window, only while labels are showing."
            )
            .foregroundStyle(.secondary)
        }
        .onReceive(timer) { _ in hasPermission = WindowCapture.hasPermission }

        Section {
            Toggle("Also use the downloaded detector", isOn: bind(\.vision.useDetector))
                .disabled(!settings.settings.vision.enabled)
            LabeledContent("Detector") { modelStatus }
        } header: {
            Text("Icon and button detector")
        } footer: {
            Text(
                "Text recognition is built in. The detector (about 20 MB) also finds icon-only buttons, checkboxes and toggles. It's a separate download with its own license (AGPL-3.0), checked against its published checksum before installing."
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
            Text("Not published yet").foregroundStyle(.secondary)
        }
    }

    private func bind<T>(_ path: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings.settings[keyPath: path] }, set: { value in settings.update { $0[keyPath: path] = value } })
    }
}

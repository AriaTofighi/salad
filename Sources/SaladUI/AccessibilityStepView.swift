// SPDX-License-Identifier: GPL-3.0-or-later

import SaladKit
import SwiftUI

/// Onboarding step 2 (PLAN.md §4.15): explains why Salad needs Accessibility access
/// and shows the live grant state.
public struct AccessibilityStepView: View {
    private let permission: AccessibilityPermission
    private let onContinue: () -> Void
    /// The welcome tour has its own Continue button.
    private let showsContinue: Bool

    public init(permission: AccessibilityPermission, onContinue: @escaping () -> Void, showsContinue: Bool = true) {
        self.showsContinue = showsContinue
        self.permission = permission
        self.onContinue = onContinue
    }

    public var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "keyboard.badge.eye")
                .font(.system(size: 48, weight: .regular))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("Allow Salad to see and click on-screen controls")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(
                    "Salad reads the buttons, links and fields of the app you're using so it can put a keyboard label on each one, and clicks them when you type a label. macOS calls this Accessibility access. Salad never sends anything off your Mac."
                )
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            statusRow

            HStack(spacing: 12) {
                if !permission.isGranted {
                    Button("Open System Settings") {
                        permission.requestAccess()
                        permission.openSystemSettings()
                    }
                    .keyboardShortcut(.defaultAction)
                }
                if showsContinue {
                    Button("Continue", action: onContinue)
                        .disabled(!permission.isGranted)
                        .keyboardShortcut(permission.isGranted ? .defaultAction : nil)
                }
            }

            if !permission.isGranted {
                Text(
                    "In System Settings, turn on Salad under Privacy & Security → Accessibility. If Salad is already listed but this still says not allowed, remove it with the – button and add it again."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(32)
        .frame(width: 480)
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            Image(systemName: permission.isGranted ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(permission.isGranted ? Color.green : Color.orange)
            Text(permission.isGranted ? "Accessibility access is on" : "Waiting for Accessibility access…")
                .font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.quaternary, in: Capsule())
        .animation(.default, value: permission.isGranted)
    }
}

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
                Text("Allow Accessibility access")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(
                    "Salad needs it to see and click controls. Nothing leaves your Mac."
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
                    "Already on? Remove Salad from the list and add it again."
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
            Text(permission.isGranted ? "Allowed" : "Waiting…")
                .font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.quaternary, in: Capsule())
        .animation(.default, value: permission.isGranted)
    }
}

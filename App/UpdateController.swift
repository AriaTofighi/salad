// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SaladKit
import Sparkle

/// In-app updates through Sparkle (PLAN.md §7.1, F25).
///
/// Updates come from the appcast on GitHub Pages and are accepted only when signed with the
/// project's EdDSA key, and when the new app carries the same code signature as this one. Until
/// the public key is set in Info.plist (`SUPublicEDKey`), the updater doesn't start at all.
@MainActor
final class UpdateController {
    private let controller: SPUStandardUpdaterController?

    init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard AppInfo.isBundled, !key.isEmpty else {
            controller = nil
            Log.app.info("Updates off: no update signing key in this build")
            return
        }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

# Installing Salad

Salad is free and open source, distributed only through [GitHub Releases](https://github.com/AriaTofighi/salad/releases). It needs **macOS 14 Sonoma or later**.

## 1. Download

Get `Salad-<version>.dmg` (or `.zip`) from the latest release. Open the DMG and drag Salad to Applications.

To check the download is the one GitHub's CI built (optional, needs the [GitHub CLI](https://cli.github.com)):

```bash
gh attestation verify ~/Downloads/Salad-1.0.0.dmg --repo AriaTofighi/salad
```

Each release also lists SHA-256 checksums in `SHA256SUMS.txt`.

## 2. Open it the first time

Salad is signed with the project's own certificate, not notarized by Apple (that needs a paid Apple account), so macOS asks before opening it the first time. Either:

- Open Salad, then go to **System Settings → Privacy & Security**, scroll down to the message about Salad, and click **Open Anyway**; or
- run once in Terminal:

  ```bash
  xattr -dr com.apple.quarantine /Applications/Salad.app
  ```

## 3. Allow Accessibility access

Salad's welcome tour walks you through it: **System Settings → Privacy & Security → Accessibility → Salad**. Salad uses it to see and click on-screen controls; nothing leaves your Mac.

Updates keep this permission, because every release is signed with the same certificate. If it ever stops working after an update, remove Salad from the Accessibility list with **–** and add it again.

## Optional

- **Vision** (finding controls apps don't expose) needs **Screen Recording** permission: Settings → Vision.
- **Command line**: `ln -s /Applications/Salad.app/Contents/Resources/bin/salad /usr/local/bin/salad`

## Updates

Salad checks for updates itself (menu bar icon → Check for Updates…). Updates are accepted only when signed with the project's update key and the project's certificate.

## Uninstalling

Quit Salad (menu bar icon → Quit), then delete it from Applications. Your settings are in `~/.config/salad/` and its other data in `~/Library/Application Support/Salad/`; delete those too if you like.

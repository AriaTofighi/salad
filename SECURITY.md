# Security Policy

Salad holds Accessibility permission, so it can read and click anything on screen. Security reports are taken seriously.

## Reporting a vulnerability

Please **don't** open a public issue. Use GitHub's private vulnerability reporting instead: the repository's **Security** tab → **Report a vulnerability**. Include steps to reproduce and the Salad and macOS versions.

## What Salad does with its permissions

- **Accessibility:** reads on-screen controls (role, title, position) to place labels, and performs clicks and scrolls you ask for. It never reads secure text fields.
- **Screen Recording** (only if you turn on Vision): captures the focused window for on-device detection. Images never leave your Mac and are not stored.
- **Network:** only update checks, and the vision model download if you request it. Both can be turned off.

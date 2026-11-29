# Releasing Salad (maintainers)

A release is a version tag. CI builds, signs, packages and publishes it; see `.github/workflows/release.yml`.

## One-time setup

1. **Signing certificate** (already done if you've built Salad locally): `make cert`. Keep `~/salad-signing/salad-signing.p12` and its password backed up: losing it means every user re-grants Accessibility once.
2. **Update key**: `make update-keys`. It prints a public key and exports the private key to `~/salad-signing/sparkle-private-key.txt`.
3. **Repository settings → Secrets and variables → Actions**:
   - secret `SIGNING_CERT_P12`: `base64 -i ~/salad-signing/salad-signing.p12 | pbcopy`, then paste
   - secret `SIGNING_CERT_PASSWORD`: the `.p12` password
   - secret `SPARKLE_PRIVATE_KEY`: the contents of `sparkle-private-key.txt` (then delete that file; the key also lives in your login keychain)
   - variable `SALAD_UPDATE_PUBLIC_KEY`: the public key
4. **GitHub Pages**: Settings → Pages → deploy from the `gh-pages` branch (created by the first release). The appcast is then at `https://ariatofighi.github.io/salad/appcast.xml`.

## Each release

1. Make sure `main` is green in CI and the compatibility matrix is current.
2. Tag and push:

   ```bash
   git tag -s v1.0.0 -m "Salad 1.0.0"
   ```

   ```bash
   git push origin v1.0.0
   ```

3. The Release workflow publishes `Salad-<version>.zip`, `.dmg`, `SHA256SUMS.txt`, build attestations and an updated appcast.
4. Before announcing: install the DMG on a Mac that has never run Salad, following only [install.md](install.md), and check that an update from the previous release keeps Accessibility access.

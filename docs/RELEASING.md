# Release automation

Pushes and pull requests to `main` run the repository checks and Swift package tests on a GitHub-hosted macOS runner.

A tag matching the version in `Resources/Info.plist` creates the signed and notarized GitHub Release. For example, version `0.1.0` must be released with tag `v0.1.0`. The workflow uploads the Sparkle ZIP, signed `appcast.xml`, DMG, and both SHA-256 files. Do not push upstream product tags to this repository.

Create a GitHub Actions environment named `release` and add these secrets:

- `APPLE_CERTIFICATE_P12_BASE64`: base64-encoded Developer ID Application certificate and private key exported as `.p12`.
- `APPLE_CERTIFICATE_PASSWORD`: password protecting that `.p12` file.
- `APPLE_TEAM_ID`: Apple Developer team identifier.
- `APPLE_NOTARY_KEY_P8_BASE64`: base64-encoded App Store Connect team API key (`.p8`).
- `APPLE_NOTARY_KEY_ID`: App Store Connect API key ID.
- `APPLE_NOTARY_ISSUER_ID`: App Store Connect API issuer ID.
- `SPARKLE_PRIVATE_KEY`: exact text exported by Sparkle `generate_keys --account codex-wand-ed25519 -x <file>`.

Encode the two binary credential files without line wrapping before storing them:

```bash
base64 < developer-id.p12 | tr -d '\n'
base64 < AuthKey_KEYID.p8 | tr -d '\n'
```

Before tagging, update `CFBundleShortVersionString`, increment `CFBundleVersion`, and add `release-notes/v<version>.md`. Then run:

```bash
./scripts/test.sh
./scripts/swift-test.sh
git tag -a v0.1.0 -m "Codex Wand 0.1.0"
git push origin main v0.1.0
```

The `v0.1.0` tag should be created only after `main` has passed the Test workflow. The release job validates the tag/version match before accessing release credentials.

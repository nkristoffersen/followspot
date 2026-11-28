# Releasing

Push a version tag. CI (`.github/workflows/build.yml`) lints, tests, builds a universal app and
attaches `Followspot.zip` to a GitHub release:

```bash
# bump CFBundleShortVersionString / CFBundleVersion in Resources/Info.plist first
git tag v0.3.0
git push origin v0.3.0
```

Without the secrets below, releases are **ad-hoc signed**: users have to approve the app once
under System Settings → Privacy & Security → Open Anyway, and macOS may ask for permissions
again after each update. With them, releases are **signed with Developer ID, notarized and
stapled**, so the app opens normally and keeps its permissions across updates.

## One-time setup for notarized releases

Requires a paid Apple Developer Program membership. If the team is an organization, the
signature (and the "downloaded from the internet" prompt) shows the organization's name.

### 1. Developer ID Application certificate → `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`

1. In Xcode → Settings → Accounts → (team) → Manage Certificates…, click **+** →
   **Developer ID Application**. (Only the team's Account Holder can create one.)
2. In Keychain Access → login → My Certificates, right-click
   "Developer ID Application: … (TEAMID)" → Export… → `.p12`, with a strong password.
3. Encode it and store both as repository secrets:

```bash
base64 -i DeveloperID.p12 | pbcopy   # paste as DEVELOPER_ID_P12_BASE64
```

`DEVELOPER_ID_P12_PASSWORD` is the export password. Delete the `.p12` file afterwards.

### 2. Team ID → `APPLE_TEAM_ID`

The 10-character ID in parentheses in the certificate name, also shown under
developer.apple.com → Account → Membership details. CI uses it to pick the right identity.

### 3. App Store Connect API key → `NOTARY_API_KEY_BASE64`, `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER_ID`

1. App Store Connect → Users and Access → Integrations → **Team Keys** → **+**, access
   **Developer**.
2. Download `AuthKey_XXXXXXXXXX.p8` (only possible once).
3. Store:
   - `NOTARY_API_KEY_BASE64`: `base64 -i AuthKey_XXXXXXXXXX.p8 | pbcopy`
   - `NOTARY_API_KEY_ID`: the key's ID
   - `NOTARY_API_ISSUER_ID`: the Issuer ID shown above the keys list

Add all six with `gh secret set NAME -R nkristoffersen/followspot` (it prompts for the value) or
under GitHub → Settings → Secrets and variables → Actions.

## What CI does with them

- **Every build** (push to `main`, pull requests from this repo): imports the certificate into
  a temporary keychain and signs with Developer ID (hardened runtime, secure timestamp).
- **Tags `v*`**: also notarizes with `notarytool`, staples the ticket, checks it with
  `spctl`, and releases the stapled app. If the certificate is configured but the notary
  secrets are missing, the release fails instead of shipping un-notarized.
- Pull requests from forks get no secrets and stay ad-hoc signed.

## Notarizing locally

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ARCHS="arm64 x86_64" ./scripts/bundle.sh
NOTARY_KEY_PATH=~/keys/AuthKey_XXXXXXXXXX.p8 NOTARY_KEY_ID=XXXXXXXXXX NOTARY_ISSUER_ID=… \
  ./scripts/notarize.sh
```

## Troubleshooting

- `notarytool` rejected the upload: run
  `xcrun notarytool log <submission-id> --key … --key-id … --issuer …` for the reasons
  (usually a missing hardened runtime or timestamp, both of which `bundle.sh` sets).
- Users see "Followspot would like to receive keystrokes / control this computer" again after
  updating: the update was signed with a different identity (e.g. ad-hoc). Permissions follow
  the signing identity.

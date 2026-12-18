# Developing Teamute

This guide is for contributors and release maintainers. For normal
installation, use the [README](README.md).

## Local build and installation

Teamute’s local build requires a stable certificate-backed code-signing identity
so macOS can retain its Accessibility trust across rebuilds. `build-teamute.sh`
selects the first valid identity available in this order:

1. `TEAMUTE_SIGNING_IDENTITY` (if set, as an exact identity name or SHA-1 hash)
2. **Teamute Local Signing** (a local self-signed code-signing certificate in your login Keychain)
3. **Apple Development**
4. **Developer ID Application**

To create and trust a 10-year `Teamute Local Signing` certificate in your login
Keychain (no Apple Developer account required):

```sh
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
cat > "$tmpdir/cert.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no

[dn]
CN = Teamute Local Signing

[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:FALSE
subjectKeyIdentifier = hash
EOF
pass="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$tmpdir/key.pem" -out "$tmpdir/cert.pem" \
  -days 3650 -sha256 -config "$tmpdir/cert.cnf"
/usr/bin/openssl pkcs12 -export \
  -inkey "$tmpdir/key.pem" -in "$tmpdir/cert.pem" \
  -out "$tmpdir/cert.p12" -passout "pass:$pass"
security import "$tmpdir/cert.p12" \
  -k "$HOME/Library/Keychains/login.keychain-db" \
  -f pkcs12 -P "$pass" -T /usr/bin/codesign -T /usr/bin/security
security add-trusted-cert -r trustRoot -p codeSign \
  -k "$HOME/Library/Keychains/login.keychain-db" "$tmpdir/cert.pem"
```

The `security add-trusted-cert` step prompts for Touch ID or your macOS account
password. Confirm the identity is available with
`security find-identity -v -p codesigning`.

```sh
./build-teamute.sh
./install-teamute.sh
open /Applications/Teamute.app
```

`install-teamute.sh` stops only the running Teamute executable at the installed
path, validates the bundle identity, and replaces `/Applications/Teamute.app`.
It will not replace a different application.

Switching signing identities (for example, from an ad-hoc build or an Apple
Development certificate to `Teamute Local Signing`) changes the app’s designated
requirement once. Re-enable **Teamute** in **System Settings → Privacy &
Security → Accessibility** after installing; if macOS retains a stale entry, run
`tccutil reset Accessibility local.teamute.app` before re-enabling it.

## Verification and live-call diagnostics

Run the non-mutating checks after a local install:

```sh
/Applications/Teamute.app/Contents/MacOS/Teamute --self-test
/Applications/Teamute.app/Contents/MacOS/Teamute --probe
```

`--verify-camera` and `--verify-ptt` deliberately control and restore a live
Teams call. Run them only on a call you are authorized to control and confirm
the starting state before use. `--render-settings` writes a local settings-view
render for UI review.

### Shortcut compatibility

Teams can advertise call shortcuts through Accessibility as either symbols
(`⇧ ⌘ M`) or named modifiers (`Shift+Command+M`). Teamute accepts both forms
with exactly Shift and Command, for microphone M and camera O. The shortcut
regression checks are included in `--self-test`. A readable call toolbar can
otherwise appear inactive when a Teams update changes the shortcut format.

The repository retains its existing `main` branch for maintenance.

## Contributing

Keep changes focused and private by design. Do not add Teams credentials,
network integrations, private APIs, global keyboard injection, recordings, or
system-microphone control. Before opening a pull request, run the local build
and `--self-test`, and include the validation performed plus any macOS or Teams
limitation. See [CONTRIBUTING.md](CONTRIBUTING.md) for the short contribution
policy.

## GitHub release distribution

Pull requests and branch pushes build an ad-hoc-signed test DMG artifact. It
is not Developer ID signed and is not notarized.

To publish a versioned public release:

1. Set `CFBundleShortVersionString` in `Teamute/Info.plist`.
2. Commit and push that version, then create a matching `vX.Y.Z` tag.
3. Create and **publish** the GitHub Release for that exact tag. Publishing
   triggers the workflow, which verifies the tag/version match, builds
   `Teamute-X.Y.Z-macOS-unsigned.dmg`, creates its SHA-256 sidecar, and attaches
   both to the existing release.
4. Download both release assets and, in their folder, run
   `shasum -a 256 -c Teamute-X.Y.Z-macOS-unsigned.dmg.sha256`.

No Apple account, certificate, notarization credential, or repository secret
is needed. The release DMG has an ad-hoc local signature only: it is not
Developer ID signed and not notarized. Keep that distinction in release notes
and user-facing documentation.

For a retry, use **Actions → Build DMG → Run workflow**, select the exact tag
as the workflow ref, and enter that same tag. The workflow replaces the DMG
and checksum assets. Do not move or rewrite an existing release tag.

See [docs/distribution.md](docs/distribution.md) for a concise public
distribution summary.

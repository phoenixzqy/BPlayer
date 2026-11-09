# Signing and releasing BPlayer

This page documents human-operated signing and publishing. Repository
implementation and validation rules remain canonical in
[`copilot-instructions.md`](../.github/copilot-instructions.md) and the
repository's [skills](../.github/skills/).

## Local Windows development signing

`.github/scripts/sign-windows-dev.ps1` signs a separate copy of BPlayer's
`bplayer.exe`; it does not modify third-party DLLs or the original release:

```powershell
& .github/scripts/sign-windows-dev.ps1 `
  -ReleaseDirectory C:\path\to\runner\Release `
  -OutputDirectory "$env:USERPROFILE\Downloads\BPlayer-dev-signed\Release" `
  -CreateCertificate
```

The first invocation creates a one-year RSA-3072 code-signing certificate named
`BPlayer Development` in `Cert:\CurrentUser\My` with a non-exportable private
key. Save the printed thumbprint and use
`-CertificateThumbprint THUMBPRINT` for later builds. Every output directory
must be new, and Windows SDK x64 SignTool must be installed.

The output includes the public certificate and a `development-signing.json`
report; neither contains the private key. No PFX is exported or committed.
Signatures are not timestamped.

This process does not install a trusted root, change Defender policy, create an
exclusion, or launch the application. The self-signed identity is stable
development provenance, not public Windows trust. Public distribution requires
an approved trusted signing service or store distribution.

## Manual cross-platform release

Run the **Release** workflow from the remote default branch. An optional `automation_request_id` identifies scripted dispatches in the run
title. No version input or manual version edit
is required. The workflow reads release tags and releases in both publication
repositories, increments the latest semantic patch and highest build number,
and embeds the result in every native artifact. The `pubspec.yaml` version is
the minimum semantic version and build number.
The optional `skip_tests` input omits the release version allocation unit tests
for scheduled dispatches; package and publication checks still run.

A successful run creates matching `bplayer-v<version>` prereleases with:

- Android APK and AAB;
- iOS IPA;
- macOS app ZIP;
- Windows x64 ZIP;
- SHA-256 manifests.

It then validates and updates the public latest-release manifest. Dispatches from
other branches are rejected, releases are serialized, and publication is
rechecked immediately before writing. Collisions, stale retries, and history
lookup failures stop rather than overwrite or guess.

Re-running only failed jobs preserves the allocated version. If another release
has overtaken it, start a new workflow dispatch. Re-running every job allocates a
new version and rebuilds every package.

## Publishing credentials

Cross-repository publishing uses a GitHub App installed only on the public
download repository with Contents read/write access:

- Actions variable `PAGES_RELEASE_APP_CLIENT_ID`;
- Actions secret `PAGES_RELEASE_APP_PRIVATE_KEY` containing the complete PEM.

Native signing additionally requires:

- variable `ANDROID_KEY_ALIAS`;
- secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, and
  `ANDROID_KEY_PASSWORD`;
- secrets `WINDOWS_SIGNING_PFX_BASE64` and `WINDOWS_SIGNING_PASSWORD`.

Android and Windows use stable self-signed release identities. iOS and macOS are
ad-hoc signed; iOS still needs authorized signing and provisioning before
installation, and macOS is not notarized. These are development artifacts rather
than publicly trusted store distributions.

Transfer artifacts expire after one day. After the new releases and public
latest-release manifest are successfully published, automation retains only the
just-published `bplayer-v*` release in each publication repository. It deletes
older published BPlayer releases, their assets, and their tags, while preserving
unrelated releases and drafts. Cleanup verifies the new release is published
and stops on lookup or deletion failures. Old download links stop working after
cleanup; use the public latest-release page for the current build.

## Debug artifacts

Every final ZIP, APK, AAB and IPA is checked before uploading. Debug maps,
PDBs, dSYM bundles and separate symbol files are excluded from distribution.
Desktop companions are removed before signing. Android's embedded R8 map and
old JAR signatures are removed from a separate AAB, then that final bundle is
signed again with the configured Android key and verified. Checksums describe
these final signed bytes; private maps and original build outputs are not
release assets. `.github/scripts/release_artifacts.py` owns these checks.

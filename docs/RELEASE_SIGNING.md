# Release Signing and Key Provisioning

## Generate the release key once
On a trusted Windows/Linux machine with OpenSSL 1.1.1+ installed, run:

```powershell
python tools/sign_release.py init
```

This creates:
- `release-signing-private.pem` — private key; keep offline and back it up securely.
- `release-signing-public.pem` — public PEM file for your records.

The command prints the raw 32-byte Ed25519 public key as 64 hex characters. Copy only that public hex value into `settings.lua` as `release_public_key` on each BankOS computer. Never put the private key in GitHub, Minecraft, Discord, or a public release.

## Sign a release manifest
Build `release/manifest.json` from an explicit file list (the builder calculates exact byte sizes and SHA-256 hashes):\n\n```powershell\npython tools/build_manifest.py --tag v0.2.0 --version 0.2.0 --sequence 2 --files lib/crypto.lua lib/updater.lua lib/advanced_peripherals.lua nova.lua\n```\n\nReplace the example tag/version/sequence and include every runtime dependency required by that release. Its `tag` must exactly match the GitHub release tag, and `sequence` must increase for every release.

Run:

```powershell
python tools/sign_release.py sign
```

The script signs the exact bytes of `release/manifest.json`, verifies the signature locally with OpenSSL, and writes a 128-character hexadecimal signature plus newline to `release/manifest.sig`.

Publish both files at the same tag path:
- `release/manifest.json`
- `release/manifest.sig`

Also publish every file listed in the manifest at its repository path in that same tag.

## Manifest rules
- `format` must be `1`.
- `tag` must match the GitHub Release `tag_name`.
- `version` is a human-readable version string.
- `sequence` is a strictly increasing positive integer.
- `min_bootloader` is currently `1`.
- Each file has a relative path, exact byte `size`, and SHA-256 hex digest.
- The updater currently permits only `lib/*.lua`, `src/*.lua`, `vendor/ccryptolib/*.lua`, the vendored LICENSE, and the exact root path `nova.lua`. It never updates `startup.lua`, `settings.lua`, or `lib/updater.lua`.

Do not edit the manifest after signing. Any whitespace or newline change invalidates the signature.

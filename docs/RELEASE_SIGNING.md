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
Build `release/manifest.json` from an explicit file list (the builder calculates exact byte sizes and SHA-256 hashes):

```powershell
python tools/build_manifest.py --tag v0.2.0 --version 0.2.0 --sequence 2 --files lib/crypto.lua lib/advanced_peripherals.lua vendor/ccryptolib/LICENSE vendor/ccryptolib/ccryptolib/aead.lua vendor/ccryptolib/ccryptolib/blake3.lua vendor/ccryptolib/ccryptolib/chacha20.lua vendor/ccryptolib/ccryptolib/config.lua vendor/ccryptolib/ccryptolib/ed25519.lua vendor/ccryptolib/ccryptolib/poly1305.lua vendor/ccryptolib/ccryptolib/random.lua vendor/ccryptolib/ccryptolib/sha256.lua vendor/ccryptolib/ccryptolib/util.lua vendor/ccryptolib/ccryptolib/x25519.lua vendor/ccryptolib/ccryptolib/x25519c.lua vendor/ccryptolib/ccryptolib/internal/curve25519.lua vendor/ccryptolib/ccryptolib/internal/edwards25519.lua vendor/ccryptolib/ccryptolib/internal/fp.lua vendor/ccryptolib/ccryptolib/internal/fq.lua vendor/ccryptolib/ccryptolib/internal/hw.lua vendor/ccryptolib/ccryptolib/internal/mp.lua vendor/ccryptolib/ccryptolib/internal/packing.lua vendor/ccryptolib/ccryptolib/internal/sha512.lua vendor/ccryptolib/ccryptolib/internal/util.lua
```

Replace the example tag/version/sequence. This example includes the software crypto dependency tree. Do not list startup.lua, settings.lua, or lib/updater.lua: those are installed manually and are not ordinary application update targets. Its `tag` must exactly match the GitHub release tag, and `sequence` must increase for every release.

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

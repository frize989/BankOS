# Mandatory Boot-Time Update System

## Requirement
Every BankOS computer checks for updates on every startup before launching its role application. This is a mandatory boot behavior, not an optional user preference.

## Boot sequence
1. startup.lua starts the minimal bootloader.
2. Bootloader reads last known-good release metadata and local configuration.
3. It contacts the configured GitHub release endpoint using CC:Tweaked HTTP when enabled and available.
4. It downloads the signed manifest and compares release version with installed version.
5. It verifies the manifest signature against a pinned release public key.
6. It downloads changed files into a staging directory.
7. It verifies each file size and cryptographic hash against the signed manifest.
8. It checks compatibility and required free space.
9. It writes an update journal and preserves the last known-good application directory.
10. It activates the staged release and runs a self-check.
11. If self-check fails, it rolls back to the last known-good release.
12. It launches the selected device role.

## Offline and failure behavior
- GitHub unavailable, timeout, rate limit, or HTTP disabled: boot the last known-good release and show an update warning.
- Invalid signature, hash mismatch, unexpected path, downgrade, or incompatible schema: reject update and retain current version.
- Insufficient space or interrupted download: discard staging data only; never touch data, keys, or the active release.
- No verified local release: enter recovery/maintenance mode; do not initialize an empty bank database.

## Release format
A signed manifest must contain release version, minimum bootloader version, supported CC:Tweaked range, schema compatibility, release sequence, file paths, sizes, hashes, and migration metadata. Paths must be normalized and restricted to the application directory. No downloaded script executes before verification.

## Critical cryptographic dependency
CC:Tweaked does not supply a standard built-in public-key signature verifier or SHA-256 API. A vetted, Lua-compatible verifier/hash implementation with provenance, license, test vectors, and in-game tests is a release blocker. Until then, an unsigned GitHub download must never be treated as trusted. Do not substitute TLS alone for artifact signature verification.

## Data and migration safety
Updater never overwrites data/, keys/, device identity, local configuration, or backups. Schema migrations are separate signed migration steps with backup, preflight, journaling, and rollback/recovery plans. A software rollback must not blindly roll back financial data.

## GitHub workflow
Use versioned GitHub Releases and immutable release assets. The release-signing private key must remain offline/outside GitHub repository contents and game devices. CI may build/test artifacts but must not expose signing secrets in logs.

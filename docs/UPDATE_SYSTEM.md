# Mandatory Boot-Time Update System

## Implemented boot behavior
- startup.lua is the stable boot entrypoint.
- It attempts an update check before launching /nova.lua.
- Update failures are warnings; the last installed program remains available.
- If the role application is not installed, the machine remains in safe maintenance mode.
- The updater can recover an interrupted file replacement from its transaction journal.

## Release layout
Each GitHub release tag must contain:
- release/manifest.json — exact UTF-8 bytes signed with Ed25519.
- release/manifest.sig — 128 hexadecimal characters encoding the 64-byte Ed25519 signature.
- Each file listed in the manifest at its repository path.

Manifest example:
{
  "format": 1,
  "tag": "v0.2.0",
  "version": "0.2.0",
  "sequence": 2,
  "min_bootloader": 1,
  "files": [
    {
      "path": "lib/example.lua",
      "size": 1234,
      "sha256": "64 lowercase hex characters"
    }
  ]
}

The signature is over the exact bytes of manifest.json, including whitespace and final newline. Do not parse and re-serialize before signing.

## Trust and key provisioning
settings.lua contains only the release Ed25519 public key in hexadecimal. The matching private key must remain offline and must never be committed to GitHub or copied to Minecraft computers. An empty public key deliberately disables installation. There is no unsigned fallback.

The manifest is fetched from the immutable tag path under raw.githubusercontent.com. Its tag must match the GitHub latest-release tag. The manifest signature is verified before any listed source file is downloaded. Every file's byte count and SHA-256 are checked before staging.

## Path and resource policy
The updater accepts only Lua source under lib/, src/, vendor/ccryptolib/, the three exact files config/server.example.lua, config/client.example.lua, and config/role.example.lua, plus the upstream CCryptoLib license. Local runtime files such as /config/bankos-server.lua, /config/bankos-client.lua, /config/bankos-role.lua, private keys, and data remain outside the updater allowlist. It rejects absolute paths, traversal, backslashes, duplicate paths, oversized files, and releases over the configured total size. startup.lua, settings.lua, updater.lua, /data, /keys, and backups are never update targets.

## Installation and recovery
Files are downloaded into /.update/stage. A journal records the previous existence of every target before replacement. Existing files are moved to /.update/backup, then staged files are activated. If the computer reboots mid-installation, startup recovery restores the prior files from the journal before checking for another update.

This is a best-effort filesystem transaction, not a guarantee of hardware-level atomicity. It must be tested on the target CC:Tweaked version before production use. Financial databases and schema migrations are not part of this source updater.

## Offline behavior and limits
HTTP must be enabled in the CC:Tweaked server configuration. If GitHub is unreachable, the updater reports a warning and boots the last installed application. If the release key is unprovisioned, no release can be installed. The updater does not yet update its own stable bootloader; that requires a separately signed bootloader migration process.

## Recovery test
Run `lua tests/in_game/updater_recovery_smoke.lua` on a disposable computer to verify recovery from a simulated interrupted file replacement. The test refuses to run if `/.update` or its fixture paths already exist, and removes its fixtures afterward.

## Current status
The updater and boot entrypoint are implemented as an early version. No signed release or release public key is provisioned in this repository yet. In-game crash/recovery tests remain required. Do not treat this implementation as production-ready until those tests pass.

# NOVA Bank / BankOS

NOVA Bank is a distributed banking system for Minecraft 1.21.1, NeoForge, CC:Tweaked and optional Advanced Peripherals. Its operating system is BankOS; its currency is Marks; customer identifiers are NOVA IDs.

> Development status: early implementation. Architecture, software crypto, optional Advanced Peripherals discovery, and an early signed boot-time updater are present. They have not yet been validated in-game. No signed release or release public key is provisioned. An early append-only journal, integer-Mark ledger, idempotent transfer engine, and permission-checked internal bank-service boundary are now committed. Signed offline device enrollment and a pending/approve/disable/revoke registry are also present. Live Rednet authentication, customer login, and production RBAC remain incomplete. NOVA ADMIN now has early public-key registry, signed-command verification, replay checks, a cooperative service supervisor, and offline command-signing tooling; the admin modules and signed-envelope local console are not yet wired into a finished banking server.

## Invariants
- The central server is the sole authority for balances and financial mutations.
- Every device is individually provisioned and explicitly registered.
- Clients never authorize their own transactions or modify authoritative balances.
- Financial requests are idempotent and journaled.
- Privileged operations are authenticated, permission-checked, confirmed where destructive and audited.
- Every boot attempts a signed update check before launching the role application.
- Invalid signatures or hashes never install; offline boot retains the last installed version.
- No production private keys, PINs, customer data or live backups belong in Git.

## Target environment
- Minecraft 1.21.1 / NeoForge
- CC:Tweaked Lua runtime
- Rednet over wired or wireless modems
- Advanced Peripherals (optional; detected at runtime)
- GitHub Releases distribution
- Vendored CCryptoLib software primitives; no Classic Peripherals dependency

## Optional Advanced Peripherals
Chat Box for notices; Player Detector for proximity only; Geo Scanner for site diagnostics; Inventory Manager for explicit item/card workflows; ME/RS Bridge for stockroom integration; Environment Detector, Redstone Integrator and Colony Integrator for optional telemetry/automation.

## Cryptography status
CCryptoLib provides software primitives. Base CC:Tweaked has no documented secure entropy API, so key generation and signing are offline provisioning tasks and random byte generation is disabled in-game. Production banking is blocked until offline key provisioning, nonce/counter durability, replay protection and recovery are implemented and tested. See docs/CRYPTO_PROVIDER_AUDIT.md.

## Central server foundation
See `docs/CENTRAL_SERVER.md` for the current internal service boundary. The journal and ledger are early prototypes; the journal hash chain is not keyed authentication and has not been validated against power loss. No Rednet request is accepted as authenticated until the future device/session layer is implemented.

## Updating
startup.lua invokes lib/updater.lua on every boot. Updates require an Ed25519-signed release manifest and per-file SHA-256 checks. Configure only the public signing key in settings.lua. HTTP must be enabled in CC:Tweaked. An empty key disables installation. Generate and sign release manifests with tools/sign_release.py; see docs/RELEASE_SIGNING.md and docs/UPDATE_SYSTEM.md.

## Security honesty
CC:Tweaked is not a secure enclave. A world/server operator or anyone with filesystem access may inspect local files and runtime state. Rednet does not provide encryption by itself. Advanced Peripherals does not change these security boundaries.

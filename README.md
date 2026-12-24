# NOVA Bank / BankOS

NOVA Bank is a distributed banking system for Minecraft 1.21.1, NeoForge, CC:Tweaked and optional Advanced Peripherals. Its operating system is BankOS; its currency is Marks; customer identifiers are NOVA IDs.

> Development status: early implementation. Architecture documents, a software crypto adapter, an optional Advanced Peripherals adapter and in-game smoke tests are present. Adapters/tests have not yet been executed in Minecraft. Banking, updater, offline key provisioning and device enrollment are incomplete.

## Invariants
- The central server is the sole authority for balances and financial mutations.
- Every device is individually provisioned and explicitly registered.
- Clients never authorize their own transactions or modify authoritative balances.
- Financial requests are idempotent and journaled.
- Privileged operations are authenticated, permission-checked, confirmed where destructive and audited.
- Updates are checked at every boot, verified before installation, staged and rollback-capable.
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

## Security honesty
CC:Tweaked is not a secure enclave. A world/server operator or anyone with filesystem access may inspect local files and runtime state. Rednet does not provide encryption by itself. Advanced Peripherals does not change these security boundaries.

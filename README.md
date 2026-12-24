# NOVA Bank / BankOS

NOVA Bank is a distributed banking system for Minecraft 1.21.1, NeoForge, CC:Tweaked and optional Advanced Peripherals. Its operating system is BankOS; its currency is Marks; customer identifiers are NOVA IDs.

> Development status: early implementation. Architecture documents and a fail-closed crypto adapter have been committed. The adapter has an in-game smoke test, but it has not yet been executed in Minecraft. Banking, updater, and device-provisioning systems are not complete.

## Non-negotiable invariants

- The central server is the sole authority for balances and financial mutations.
- Every device is individually provisioned and explicitly registered.
- Clients never authorize their own transactions or modify authoritative balances.
- Financial requests are idempotent and journaled; duplicate requests cannot be applied twice.
- Privileged operations are authenticated, permission-checked, confirmed where destructive, and audited.
- Updates are checked at every boot, verified before installation, staged, and rollback-capable.
- An unavailable update service must not corrupt or erase a working installation.
- No production private keys, PINs, customer data, or live backups belong in Git.

## Target environment

- Minecraft 1.21.1 / NeoForge
- CC:Tweaked Lua runtime
- Rednet over wired or wireless modems
- Classic Peripherals Cryptographic Accelerator (required for production security)
- Advanced Peripherals when present (optional, detected at runtime)
- GitHub Releases as the distribution channel

## Repository map

- docs/ARCHITECTURE.md — components, trust boundaries, and data flows
- docs/THREAT_MODEL.md — assets, attackers, threats, and mitigations
- docs/CRYPTOGRAPHY.md — cryptographic requirements and runtime constraints
- docs/CRYPTO_PROVIDER_AUDIT.md — pinned provider audit and production gates
- docs/NETWORK.md — authenticated Rednet protocol design
- docs/DATABASE.md — schema, ledger, atomicity, and recovery
- docs/UPDATE_SYSTEM.md — mandatory boot-time updater design
- docs/ADMIN_PROCESS_CONTROL.md — NOVA ADMIN authority and process control
- docs/COMPATIBILITY.md — CC:Tweaked limitations and peripheral behavior
- docs/DEVELOPMENT_PLAN.md — phased implementation and acceptance gates

## Planned device roles

Central Server, Banker Workstation, ATM, Shop Terminal, Administrative Console, Backup Server, and Monitoring Terminal.

## Cryptography dependency

Production mode requires the Classic Peripherals Cryptographic Accelerator connected to each crypto-enabled computer. The vendored CCryptoLib source and provider limitations are documented in `docs/CRYPTO_PROVIDER_AUDIT.md`. Without the accelerator, crypto-dependent operations fail closed.

## Security honesty

CC:Tweaked is not a secure enclave. A world/server operator or anyone with filesystem access may inspect local files and extract locally stored secrets. Rednet does not provide encryption by itself. Base CC:Tweaked does not expose the complete preferred cryptographic suite as a standard API. Security claims will be limited to mechanisms that are implemented, tested, and documented for the actual runtime.

## Development policy

Implementation proceeds in phases. Each phase must include code review, tests that can actually run, documentation, and explicit separation between simulated tests and real in-game tests. No phase is considered complete merely because files compile or exist.

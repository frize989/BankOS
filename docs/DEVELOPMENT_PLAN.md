# Development Plan and Acceptance Gates

## Phase 1 — Architecture and threat model
Deliver architecture, threat model, crypto constraints, key hierarchy, admin lifecycle, enrollment flow, permission model, logical schema, protocol, file tree, implementation plan and compatibility limits. Current baseline: design documents and early adapters.

## Phase 2 — Software cryptographic provider
CCryptoLib is vendored at pinned commit 14489aa1ec408f8a07e1292be5ef91dfe8567c74 (MIT). The software adapter supports SHA-256, HMAC, HKDF, Ed25519 verification, X25519 with imported keys, ChaCha20-Poly1305 and PBKDF2. In-game random generation and signing/keypair creation are disabled because base CC:Tweaked has no documented secure entropy source. Phase remains OPEN until in-game vectors, offline key provisioning and independent source review pass.

## Phase 3 — Advanced Peripherals integration
Optional capability discovery for Chat Box, Player Detector, Geo Scanner, Inventory Manager, ME/RS Bridge, Environment Detector, Redstone Integrator and Colony Integrator. Missing peripherals must not prevent boot. Player/world data is never authentication.

## Phase 4 — Device identity and enrollment
Generate keys in a trusted offline environment, import per-device identity, enrollment request, server approval, registry and revocation. Test copied identity and revoked device behavior.

## Phase 5 — Authenticated network protocol
Implement handshake, session keys, AEAD, durable sequence/replay protection, expiry, schema validation, rate limiting and reconnect behavior. Prove nonce uniqueness across restarts.

## Phase 6 — Persistent storage and recovery
Implement versioned storage, write-ahead journal, integrity checks, migration, corruption handling and encrypted backups.

## Phase 7 — Ledger and transaction engine
Implement balanced ledger entries, idempotency, atomic commit/recovery, limits and duplicate-safe receipts.

## Phase 8 — NOVA ADMIN credential lifecycle
Early implementation committed: local primary public-key bootstrap, delegated admin grant/revoke, Ed25519 signed command verification, time-window checks, operation allowlist, persistent replay-ID consumption, destructive confirmation callback, execution-intent/result audit, and in-game smoke tests. Phase remains OPEN: the live admin key/signing workflow, secure command transport, key rotation/recovery ceremony, and actual CC:Tweaked tests are not complete.

## Phase 9 — Authorization
Early deny-by-default permission checks and a narrow delegated permission set are present in the admin verifier/registry. Full server-side RBAC, customer/banker/merchant permissions, session/device authorization, and two-person approval remain OPEN.

## Phase 10 — Central server
Integrate registry, sessions, customer/account services, ledger, audit, backup, monitoring and startup recovery.

## Phase 11 — Banker workstation
Implement banker authentication and permission-aware workflows.

## Phase 12 — ATM
Implement customer sessions, balance/history, transfers, card controls, receipts, timeout and cancellation.

## Phase 13 — Shop terminal
Implement merchant registration, customer-confirmed payments, limits, idempotency and authorized refunds.

## Phase 14 — Cards and provisioning
Implement minimal card data, server-side card status, issue/activate/block/revoke/replace and enrollment approval.

## Phase 15 — Backup and recovery
Implement scheduled/manual encrypted backups, integrity verification, restore preview, anti-rollback metadata and key recovery docs.

## Phase 16 — Mandatory updater
Early implementation committed: stable startup.lua, boot-time GitHub release check, Ed25519-signed manifest verification, allowlisted paths, per-file size/SHA-256 validation, staged downloads, journaled replacement, and interrupted-update rollback. Offline mode retains the installed application. Offline key generation/signing helpers are in tools/. Phase remains OPEN until a real release key is provisioned, a signed GitHub Release is published, and in-game success/failure/power-loss tests pass. Bootloader self-update and application health-check rollback remain future work.

## Phase 17 — Monitoring and reporting
Implement health, metrics, audit search, security events and reports with permission filters.

## Phase 18 — User interfaces
Implement terminal/monitor interfaces, keyboard navigation, pagination, status, confirmations and accessibility fallback.

## Phase 19 — Integration and security tests
Smoke-test scripts now cover software crypto, updater recovery, supervisor lifecycle, admin registry, admin signature/replay verification, and command dispatch. They are committed but have not been executed in Minecraft. Run unit, simulated integration and actual in-game tests; report each category separately. Never claim an in-game test based on a simulator.

## Phase 20 — Documentation and release
Finalize installation, admin, user, security, network, crypto, backup and recovery documentation. Publish signed GitHub release artifacts.

## Acceptance rule
A phase is complete only when code, tests, documentation, review and environment verification are present. A design document is not an implementation. No PR is merged without explicit owner approval.

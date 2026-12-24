# Development Plan and Acceptance Gates

## Phase 1 — Architecture and threat model
Deliver architecture, threat model, crypto constraints, key hierarchy, admin lifecycle, enrollment flow, permission model, logical schema, protocol, file tree, implementation plan, and compatibility limits. Current repository baseline: design documents only.

## Phase 2 — Cryptographic provider selection and adapter
Candidate selected and source vendored: CCryptoLib at pinned commit `14489aa1ec408f8a07e1292be5ef91dfe8567c74` (MIT) plus Classic Peripherals Cryptographic Accelerator. Added `lib/crypto.lua` with fail-closed hardware detection and smoke tests in `tests/in_game/crypto_smoke.lua`. This phase remains OPEN until in-game tests, RFC 5869 HKDF vectors, upstream AEAD vectors, hardware API compatibility, and independent source review pass. Production mode is not approved yet.

## Phase 3 — Device identity and enrollment
Generate/import per-device identity, enrollment request, server approval, registry, revocation. Test copied identity and revoked device behavior.

## Phase 4 — Authenticated network protocol
Implement handshake, session keys, AEAD, sequence/replay protection, expiry, schema validation, rate limiting, and reconnect behavior.

## Phase 5 — Persistent storage and recovery
Implement versioned storage, write-ahead journal, integrity checks, migration, corruption handling, and encrypted backups.

## Phase 6 — Ledger and transaction engine
Implement balanced ledger entries, idempotency, atomic commit/recovery, limits, and duplicate-safe receipts.

## Phase 7 — NOVA ADMIN credential lifecycle
Create/install/login/logout/status/rotate/revoke/recover, signed command envelopes, audit, and recovery procedure.

## Phase 8 — Authorization
Implement server-side RBAC, permission grants, scoped admin roles, confirmations, and optional two-person approval.

## Phase 9 — Central server
Integrate registry, sessions, customer/account services, ledger, audit, backup, monitoring, and startup recovery.

## Phase 10 — Banker workstation
Implement banker authentication and permission-aware workflows.

## Phase 11 — ATM
Implement customer sessions, balance/history, transfers, card controls, receipts, timeout, and cancellation.

## Phase 12 — Shop terminal
Implement merchant registration, customer-confirmed payments, limits, idempotency, and authorized refunds.

## Phase 13 — Cards and provisioning
Implement minimal card data, server-side card status, issue/activate/block/revoke/replace, and enrollment approval.

## Phase 14 — Backup and recovery
Implement scheduled/manual encrypted backups, integrity verification, restore preview, anti-rollback metadata, and key recovery docs.

## Phase 15 — Mandatory updater
Implement boot-time update check, signed manifest verification, staged download, hash validation, migration gates, rollback, and offline behavior.

## Phase 16 — Monitoring and reporting
Implement health, metrics, audit search, security events, and reports with permission filters.

## Phase 17 — User interfaces
Implement terminal/monitor interfaces, keyboard navigation, pagination, status, confirmations, and accessibility fallback.

## Phase 18 — Integration and security tests
Run unit, simulated integration, and actual in-game tests. Report each category separately. Never claim an in-game test based on a simulator.

## Phase 19 — Documentation and release
Finalize installation, admin, user, security, network, crypto, backup, and recovery documentation. Publish signed GitHub release artifacts.

## Acceptance rule
A phase is complete only when its code, tests, documentation, review, and stated environment verification are present. A design document is not an implementation. No PR is merged without explicit owner approval.

# Development Plan and Acceptance Gates

## Phase 1 — Architecture and threat model
Deliver architecture, threat model, crypto constraints, key hierarchy, admin lifecycle, enrollment flow, permission model, logical schema, protocol, file tree, implementation plan and compatibility limits. Current baseline: design documents and early adapters.

## Phase 2 — Software cryptographic provider
CCryptoLib is vendored at pinned commit 14489aa1ec408f8a07e1292be5ef91dfe8567c74 (MIT). The software adapter supports SHA-256, HMAC, HKDF, Ed25519 verification, X25519 with imported keys, ChaCha20-Poly1305 and PBKDF2. In-game random generation and signing/keypair creation are disabled because base CC:Tweaked has no documented secure entropy source. Phase remains OPEN until in-game vectors, offline key provisioning and independent source review pass.

## Phase 3 — Advanced Peripherals integration
Optional capability discovery for Chat Box, Player Detector, Geo Scanner, Inventory Manager, ME/RS Bridge, Environment Detector, Redstone Integrator and Colony Integrator. Missing peripherals must not prevent boot. Player/world data is never authentication.

## Phase 4 — Device identity and enrollment
Early implementation committed: signed offline enrollment request format/tool, local import to pending registry, primary-signed device approval through NOVA ADMIN, device ID derived from Ed25519 public-key fingerprint, disable/re-enable/revoke lifecycle, and atomic server replay-counter initialization with approval. Phase remains OPEN: network enrollment transport, copied-identity handling and recovery/rotation procedures are missing, and in-game tests have not run.

## Phase 5 — Authenticated network protocol
Early library implementation committed: static-X25519/HMAC handshake, pinned server proof, per-device monotonic client/server handshake counters, HKDF-derived directional ChaCha20-Poly1305 keys, sequence-bound nonces, exact in-order receive checks, session expiry, device status checks, and in-memory session invalidation on server restart. Client counters persist through a local journal. Phase remains OPEN: generic Rednet client/server adapters, a manual ping-only diagnostic server/client bootstrap, and strict per-device session expiry are committed. The example server handler rejects all operations except system.ping. Sessions are bound to the observed Rednet sender ID as a routing check, and device auth_epoch changes invalidate old sessions. The server validates device roles and bounds rate-limit bucket memory. There is no automatic role startup, financial application router, durable per-device rate limiter, customer/banker session, forward secrecy, anti-rollback guarantee, recovery/key-rotation ceremony, or in-game execution.

## Phase 6 — Persistent storage and recovery
Early implementation committed: append-only canonical JSON journal, sequence/hash-chain validation, multi-operation journal commits, startup replay, and fail-closed read-only mode on malformed/corrupt records. Phase remains OPEN: snapshots, compaction, schema migration, encrypted backups, restore, anti-rollback, and real power-loss/filesystem tests are missing. Hash chaining is not keyed authentication.

## Phase 7 — Ledger and transaction engine
Early implementation committed: account opening, integer-Mark balances derived from balanced ledger entries, transfer limits, deterministic transaction IDs, request-ID idempotency, conflict rejection, and transaction/idempotency/audit writes in one journal record. Phase remains OPEN: funding/cash operations, refunds, merchant settlement, account freeze/close, stronger reconciliation, and crash tests are missing.

## Phase 8 — NOVA ADMIN credential lifecycle
Early implementation committed: offline Ed25519 key provisioning, local primary public-key bootstrap, local signed-command console, Ed25519 verification, time-window checks, operation allowlist, replay-ID consumption, primary-signed device approval, and execution-intent/result audit. Destructive commands fail closed without a confirmation verifier. Phase remains OPEN: secure remote admin transport, destructive confirmation tokens, key rotation/recovery ceremony, rollback-resistant replay storage, and actual CC:Tweaked tests are not complete.

## Phase 9 — Authorization
Early implementation committed: SCRAM-style passphrase challenge-response with offline verifier provisioning, durable one-time challenge counters, five-proof lockout, in-memory user sessions, user auth_epoch invalidation, role/device compatibility, account ownership checks, strict bank request schemas, and bounded per-user rate limiting. Customer transfers are limited to owned source accounts; banker account opening requires an active customer owner; banker transfers and merchant payments are disabled. Phase remains OPEN: independent protocol review, stronger per-user rate limiting, MFA/card PIN, password reset/recovery, two-person approval, and in-game KDF performance tests are missing.

## Phase 10 — Central server
The manually launched src/server/main.lua now wires the authenticated device session, SCRAM-style user authentication, role/account authorization, bounded rate limiting, and lib/bank_service.lua. The user terminal supports role-scoped account lists, balance/history, customer-owned transfers, banker account opening, durable per-device request IDs, local pre-send pending records, and transaction-status reconciliation. Phase remains OPEN: initial funding/deposits, cash operations, user recovery, banker workflow polish, merchant settlement, automated role supervision, and actual in-game validation are missing.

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
Smoke-test scripts now cover software crypto, updater recovery, supervisor lifecycle, admin registry, admin signature/replay verification, command dispatch, journal/ledger idempotency, corruption fail-closed behavior, user registry lifecycle, SCRAM authentication, account authorization/ownership, durable network counters, authenticated protocol frames, and mocked Rednet transport. A GitHub Actions workflow parses every Lua source file with Lua 5.2 and compiles Python tools on pushes and pull requests. This checks syntax only; it does not execute CC:Tweaked APIs or the in-game smoke tests. The smoke tests are committed but have not been executed in Minecraft. Run static syntax, simulated integration and actual in-game tests; report each category separately. Never claim an in-game test based on a simulator.

## Phase 20 — Documentation and release
Finalize installation, admin, user, security, network, crypto, backup and recovery documentation. Publish signed GitHub release artifacts.

## Acceptance rule
A phase is complete only when code, tests, documentation, review and environment verification are present. A design document is not an implementation. No PR is merged without explicit owner approval.

# NOVA Bank / BankOS

NOVA Bank is a distributed banking system for Minecraft 1.21.1, NeoForge, CC:Tweaked and optional Advanced Peripherals. Its operating system is BankOS; its currency is Marks; customer identifiers are NOVA IDs.

> Development status: early implementation. Architecture, software crypto, optional Advanced Peripherals discovery, and an early signed boot-time updater are present. They have not yet been validated in-game. GitHub Actions checks Lua 5.2 syntax for all Lua files and compiles Python tools on pushes and pull requests; this is not an in-game runtime test. No signed release or release public key is provisioned. An early append-only journal, integer-Mark ledger, idempotent transfer engine, and permission-checked internal bank-service boundary are now committed. Signed offline device enrollment and a pending/approve/disable/revoke registry are also present. An early static-X25519 authenticated session protocol, ChaCha20-Poly1305 frame protection, replay counters, durable client counter storage, and generic Rednet client/server adapters are committed. A NOVA boot launcher now exposes setup, admin, optional-peripheral diagnostics, and manual network diagnostics after the updater check. A manually launched central server now connects the authenticated device session, SCRAM-style user login, role/account authorization, per-user rate limiting, and the bank service. User and device credentials are imported locally as pending and approved by primary-signed NOVA ADMIN commands. The customer/banker terminal supports role-scoped account lists, owned-account balance/history, customer-owned transfers with pre-send confirmation and durable request-ID reconciliation, and banker account opening. Deposits, funding, card/PIN login, merchant settlement, user recovery, and production hardening remain incomplete. NOVA ADMIN now has offline key provisioning, local primary bootstrap, signed-command verification, replay checks, and a local console that can approve pending device enrollment. Destructive commands remain disabled until a confirmation-token verifier is configured; the admin system is wired only to local device/user enrollment workflows, not a finished production operations suite.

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
CCryptoLib provides software primitives. Base CC:Tweaked has no documented secure entropy API, so key generation and Ed25519 signing are offline provisioning tasks and random byte generation is disabled in-game. The network uses provisioned static X25519 keys and durable monotonic counters; the X25519 private key must be imported to each endpoint, while the Ed25519 enrollment signing key stays offline. User login uses SCRAM-style challenge-response; passphrases are never sent over Rednet. The protocol has no forward secrecy and the journal has no rollback resistance. The early bank-service integration is implemented but remains unvalidated in Minecraft; deposits, recovery, anti-rollback, key rotation, independent protocol review, and in-game validation remain required. See docs/CRYPTO_PROVIDER_AUDIT.md.

## Central server foundation
See `docs/CENTRAL_SERVER.md` for the current internal service boundary. The journal and ledger are early prototypes; the journal hash chain is not keyed authentication and has not been validated against power loss. The early device/session cryptographic layer is in lib/network_protocol.lua, with generic adapters in lib/rednet_server.lua and lib/rednet_client.lua. The launcher can start the central server and user terminal. The server requires both device authentication and a separate user login before it routes banking requests to bank_service.lua. See docs/NETWORK_SETUP.md. The server constructs user principals internally; Rednet request JSON cannot provide or override user identity, role, or account ownership.

## Updating
startup.lua invokes lib/updater.lua on every boot. Updates require an Ed25519-signed release manifest and per-file SHA-256 checks. Configure only the public signing key in settings.lua. HTTP must be enabled in CC:Tweaked. An empty key disables installation. Generate and sign release manifests with tools/sign_release.py; see docs/RELEASE_SIGNING.md and docs/UPDATE_SYSTEM.md.

## Security honesty
CC:Tweaked is not a secure enclave. A world/server operator or anyone with filesystem access may inspect local files and runtime state. Rednet does not provide encryption by itself. Advanced Peripherals does not change these security boundaries.

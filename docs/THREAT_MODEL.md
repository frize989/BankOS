# Threat Model

## Assets
- Account balances and ledger history
- Customer identities and authentication verifiers
- Administrator signing credentials
- Device private credentials
- Session keys and replay counters
- Database encryption keys
- Backup encryption keys and snapshots
- Device registry, permission policy, audit history
- Release-signing public key and verified update artifacts

## Adversaries
- Unregistered or compromised in-game computer
- Malicious customer, merchant, or banker
- Player able to observe or inject Rednet traffic
- Player able to copy floppy/card contents
- Operator with filesystem access to a CC:Tweaked computer
- Attacker able to replace or replay backup/update files
- Compromised GitHub release account or distribution artifact

## Principal threats and controls

| Threat | Required control |
|---|---|
| Forged device identity | Per-device key pair; server-side registry and proof of possession |
| Role spoofing | Role is read from server registry, never trusted from client payload |
| Message interception/modification | Authenticated key exchange and AEAD session encryption |
| Replay of payment/transfer | Session sequence numbers, expiry, unique request IDs, idempotency table |
| Duplicate payment after timeout | Durable request outcome; retry returns same result |
| Client-side balance tampering | Server-owned ledger; client balance is display-only |
| Passphrase guessing | Offline PBKDF2 verifier provisioning, SCRAM-style challenge-response, five-proof lockout, Rednet throttling; still requires a strong passphrase and in-game KDF benchmarking |
| Administrator impersonation | Public-key signature verification and challenge-response |
| Privilege escalation | Server-side role policy, per-request user session validation, account ownership checks, strict request schemas, no client-supplied role/owner authority |
| Device theft/copy | Per-device revocation; no PIN or reusable master secret on cards |
| Database theft | Authenticated encryption at rest and separate key custody |
| Backup replacement/rollback | Authenticated backup envelope, monotonic generation metadata, restore preview |
| Malicious update | Pinned signing key, signed manifest, per-file hashes, staged install, rollback |
| Local secret extraction | Document as an unavoidable risk without secure hardware; minimize local secrets |
| Audit tampering | Append-only sequence/hash linkage where feasible; remote backup; disclose limits |

## High-impact compromise

A compromised central server can alter authoritative state and expose server-held keys. A person controlling the Minecraft world/server filesystem may inspect CC:Tweaked computer files. Cryptography can protect copied files and network traffic under stated assumptions, but it cannot protect a running endpoint from its operator.

## Security boundaries and non-goals

- This is an in-game economy, not a real-world banking system.
- No claim of bank-grade, military-grade, or unbreakable security.
- No protection against a malicious Minecraft server owner with full control of the runtime.
- No secure hardware identity is assumed.
- No offline transfer settlement is allowed.
- The current SCRAM-style user flow is an early custom protocol and has not received independent cryptographic review; it must not be presented as a production-reviewed PAKE.
- Static X25519 network identities do not provide forward secrecy, and CC:Tweaked filesystem storage is not a secure enclave.
- Availability is secondary to financial integrity: uncertain transactions must be reconciled, not guessed.

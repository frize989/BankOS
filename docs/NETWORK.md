# Network Protocol — nova_bank_v1

## Transport
Rednet is a message transport only. It does not provide confidentiality, authentication, integrity, authorization, or replay protection. All received payloads are untrusted.

## Logical envelope fields
- protocol: nova_bank_v1
- version: protocol version
- message_id: unique message identifier
- request_id: idempotency identifier for operations
- sender_device_id: claimed identifier, verified cryptographically
- recipient_id: intended server/device
- session_id: authenticated session identifier
- sequence: monotonic per-direction sequence
- issued_at and expires_at: bounded message lifetime
- message_type: allowlisted operation
- ciphertext and authentication tag: encrypted payload after session establishment

The outer envelope must reveal no PIN, private key, customer record, balance mutation, or other sensitive payload.

## Handshake
1. Client sends protocol version, device ID, and fresh challenge.
2. Server checks registration/revocation and responds with its challenge and pinned identity proof.
3. Client verifies the server identity.
4. Both sides authenticate ephemeral key agreement using registered identity credentials.
5. Derive separate directional keys with HKDF and explicit domain separation.
6. Establish short-lived session with sequence counters.
7. Reject unsupported versions, invalid signatures, repeated challenges, expired messages, and revoked devices.

Exact wire encoding and cryptographic transcript must be frozen only after the selected cryptographic library and test vectors are available.

## Request handling
- Validate size and schema before decoding expensive payloads.
- Allowlist message types; reject unknown operations.
- Authenticate device and session before authorization.
- Apply per-device and per-user rate limits.
- Bind every financial operation to request_id and persist its outcome.
- Never trust client-provided role, balance, permission, or approval flags.
- Return explicit committed/rejected/pending status; a timeout is not proof of failure.

## Reliability
Clients retry an uncertain financial request with the exact same request_id and payload digest. The server returns the stored outcome or resumes safe recovery. A changed payload under an existing request_id is rejected as an idempotency conflict.

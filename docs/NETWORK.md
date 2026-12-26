# Authenticated Rednet Session Protocol

## Transport boundary

Rednet is an untrusted message transport. It does not provide confidentiality, authentication, integrity, authorization, or replay protection. Generic transport adapters exist in lib/rednet_server.lua and lib/rednet_client.lua. The manually launched central server uses them for device authentication, user login, and the early bank_service handler. The device protocol remains a separate first layer; successful device authentication alone never grants a user or account permission.

## Implemented protocol: bankos_secure_v1

**lib/network_protocol.lua** implements a static-identity X25519 handshake and encrypted session frames. It deliberately does not generate random challenges because base CC:Tweaked has no documented cryptographically secure random source.

The client and server each have a provisioned X25519 keypair:
- The device's X25519 public key is included in its Ed25519-signed enrollment request and stored in the device registry.
- The server's X25519 public key is pinned on the client through an offline provisioning step. It must not be learned from an unauthenticated Rednet response.
- The corresponding X25519 private keys must be available to the endpoint runtime. The device's Ed25519 signing private key remains offline and is used only for enrollment provisioning.

The static X25519 shared secret is used to authenticate the handshake with HMAC-SHA256. The server verifies that the device is active and belongs to the same installation. The client verifies the server proof using its pinned server public key.

### Handshake sequence

1. The client obtains and persists its next client_counter before creating a hello.
2. The hello contains protocol, installation ID, device ID, and client counter. Its HMAC proof demonstrates possession of the registered X25519 private key.
3. The server validates the device record, computes the shared secret, verifies the proof, and checks that the client counter is strictly greater than the previously accepted value.
4. The server increments its per-device server_counter, derives a session identifier and directional keys, and commits both counters to its database before returning a welcome.
5. The welcome contains the server counter, expiry, session identifier, and an HMAC server proof. The client verifies it, persists the new server counter, and only then considers the session established.
6. The server keeps session keys in memory. Server restart drops all sessions; clients must perform a new handshake.

A lost welcome consumes the counters on the server. The client must begin a new handshake with a higher client counter; it must never resend an old hello.

### Key and frame derivation

- Handshake authentication key: HKDF-SHA256 over the static X25519 shared secret with installation/device domain separation.
- Session material: HKDF-SHA256 over the shared secret and authenticated welcome transcript.
- The 72-byte session material is split into client-to-server key (32 bytes), server-to-client key (32 bytes), and distinct 4-byte nonce prefixes for each direction.
- Each frame uses ChaCha20-Poly1305. Its 12-byte nonce is the directional 4-byte prefix followed by an 8-byte big-endian sequence number.
- Associated data binds the protocol, session ID, sequence, message type, and direction.
- Receive sequence must be exactly the next number. Replays, gaps, and out-of-order frames are rejected. The Rednet adapter binds each in-memory session to the Rednet sender ID observed during its authenticated hello and rejects later data frames from another sender. This transport binding is an additional routing/anti-misdirection check, not a cryptographic computer-ID identity. An authenticated frame consumes its sequence even if its JSON body is malformed.
- JSON payloads are limited to 64 KiB and message types must match the protocol's restricted identifier syntax. The application router must still allowlist actual operations.

The server validates the assigned device role against the supported device-role allowlist before accepting a handshake. The default server session lifetime is five minutes. Configurable lifetimes are restricted to 30 seconds through 15 minutes. A device is checked against the registry on every server-side frame. Its auth_epoch is captured at handshake; every disable, re-enable, or revoke transition increments the epoch, invalidating all earlier sessions even if no packet arrived while disabled. Only one live session per device identity is retained.

## Counter persistence

**lib/network_counter_store.lua** stores client/server handshake counters and a separate monotonically increasing request counter in a local append-only BankOS journal. Transfer request IDs are `req-` plus the device public-key fingerprint and the local request counter. They are unique per device while the local journal remains intact; they are not random tokens or proofs of identity. CounterStore.initialize(db) is an explicit first-time initialization operation. Normal boots must open the existing journal and call CounterStore.new(db); do not recreate a missing counter journal.

When an administrator approves a device, lib/device_registry.lua atomically creates its server-side counter record with both values set to zero in the same journal commit as activation and audit. The server refuses to handshake with an active device whose counter record is missing or malformed; it never silently recreates the record. The server stores each device's last accepted client counter and its own server counter in the central database in one commit before sending the welcome. Both stores must remain durable across restarts. New client journals initialize request_counter=0. Existing client journals can add this field with src/client/migrate_request_counter.lua; the migration preserves client/server handshake counters and never resets them. The journal's hash chain detects accidental corruption but is not keyed authentication and does not prevent filesystem rollback or a malicious operator from restoring an older copy.

If a counter database or per-device counter record is missing, corrupt, or unexpectedly rolled back, fail closed and use a documented recovery/key-rotation procedure. Devices approved by an earlier BankOS build before counter initialization was added need an explicit owner-controlled migration; do not make a first handshake auto-initialize their record. Never delete or recreate it just to make a device reconnect. If both sides' counter state is rolled back to matching old values, a session-key/nonce pair could be repeated.

## Provisioning

Generate device identity keys on a trusted workstation:

~~~powershell
python tools/provision_device_keys.py --output-dir device-keys
python tools/sign_device_enrollment.py --ed25519-private-key device-keys/device-ed25519-private.pem --ed25519-public-hex YOUR_ED25519_PUBLIC_HEX --x25519-public-hex YOUR_X25519_PUBLIC_HEX --installation-id YOUR_INSTALLATION_ID --requested-role atm --computer-id 42 --software-version 0.1.0-dev --provisioning-id atm-lobby-01 --output atm-lobby-01.enrollment.json
~~~

For a live network device, explicitly export the X25519 runtime key:

~~~powershell
python tools/provision_device_keys.py --output-dir device-keys --export-x25519-runtime-hex
~~~

Transfer device-x25519-runtime.hex securely to the device's /keys directory. Do not copy the Ed25519 signing private key into Minecraft. Generate the central server identity separately:

~~~powershell
python tools/provision_server_key.py --output-dir server-keys --export-runtime-hex
~~~

Pin the printed server public-key hex on every client through a trusted installation procedure. Transfer the server runtime private key securely to /keys on the central server. Keep both PEM backups offline and encrypted. The runtime X25519 private keys are secrets: anyone who reads one can impersonate that endpoint and derive that endpoint's recorded session traffic.

## User authentication layer

The device session is followed by a separate SCRAM-style challenge-response flow in lib/auth_service.lua and lib/auth_client.lua.

1. User passphrases are provisioned offline by tools/provision_user_credential.py. The bundle contains a random 16-byte salt, PBKDF2 iteration count, StoredKey, and ServerKey; it never contains the plaintext passphrase.
2. The credential bundle is imported locally as pending by src/server/import_user.lua and activated only by a primary-signed user.enroll.approve command.
3. auth.begin issues a challenge bound to installation ID, user ID, device ID, and the current network session. A durable, monotonic server counter makes each challenge unique without a runtime random generator.
4. The client derives the PBKDF2 salted password locally, sends a SCRAM-style proof, and verifies the server proof. The passphrase is never sent over Rednet.
5. The server consumes each challenge once, stores failed-attempt state, locks the user after five failed proofs for five minutes, and keeps a successful user session in RAM only.
6. Every financial request must include the current authenticated network frame and is converted into a user principal by Auth:principal. Authorization:authorize revalidates the user session, role, device binding, user auth_epoch, and account ownership on every operation.

Implemented roles and capabilities:
- customer on ATM or shop device: list only their own active accounts, read their balances/history, and transfer only from an owned account to an active destination.
- banker on banker device: list active accounts with owner IDs, read account/history data, and open an account for an active customer. Banker transfers are not enabled.
- merchant on shop device: authentication exists, but merchant payment operations are not implemented.

The client terminal is src/client/banking_terminal.lua. It supports login, balance, history, customer transfers, and banker account opening. Each device also has a durable request_counter used to generate unique request IDs. Before sending a transfer, the client stores the exact payload and request ID in /data/pending-transfer.json. After a timeout, the user must log in again and select Reconcile pending transfer. The server-side transaction.status operation checks the idempotency record for an account the user is authorized to access. If committed, the receipt is returned; if the database is read-only and no receipt is visible, the result is indeterminate and no new transfer should be created. If the healthy journal reports not_found, the exact same request ID and payload can be retried.

This is an early SCRAM-style design, not an independently reviewed PAKE. The server stores verifier material, not passphrases; database theft still leaks user metadata and verifier values. PBKDF2 is computed in CC:Tweaked Lua on login; test the configured cost on the target hardware. The current default is 20,000 iterations.

## Security limitations

This is static-static X25519; it does **not** provide forward secrecy. Later compromise of a device private key or the server private key can expose previously recorded sessions for that device. Rotating keys requires a coordinated reprovisioning procedure.

CC:Tweaked is not a secure enclave. Anyone with sufficient world/operator or filesystem access may inspect runtime keys, memory, or traffic. The database journal does not provide rollback resistance. There is no completed recovery ceremony, key rotation manager, automatic server bootstrap, per-device rate limiter, or live in-game validation yet. The basic Rednet rate limiter is keyed by Rednet sender ID, not a durable device identity, and caps its in-memory sender buckets (default 1,024) to limit memory growth. The central server also applies a bounded user/device authentication rate limiter (default 10 auth frames per 60 seconds) and a per-user/device/operation bank limiter. These are in-memory and reset on server restart; durable rate limiting is not implemented.

The network protocol authenticates a device; the separate Auth service authenticates a customer, banker, or merchant. The Rednet server passes only the device principal returned by Server.open to the application handler. The handler must call Auth:principal and must never construct user identity from request JSON. BankService then invokes the account/role authorization layer before calling the ledger.

## Reliability

A financial client generates a request_id from a durable per-device request counter, stores the exact transfer payload before sending, and keeps that ID stable when retrying an uncertain operation in a new authenticated frame with a new sequence number. A network timeout is not proof that a transaction failed. The Rednet client abandons the uncertain session after a request timeout; the user must authenticate again. The client preserves the pending transfer payload locally before sending. Reconciliation checks the central idempotency record; the transaction status endpoint returns committed, not_found, or indeterminate if the database is read-only. Retrying is permitted only with the same request_id and unchanged payload. The central ledger's idempotency outcome remains authoritative. Before sending, the terminal saves the exact payload and request ID to /data/pending-transfer.json. The transaction.status endpoint checks an idempotency receipt only after account ownership is verified. It returns indeterminate when the database is read-only and no committed receipt is visible; the client must preserve the pending record and must not generate a different request ID in that state.


For the device/user setup, credential provisioning, primary admin approvals, and client terminal instructions, see docs/NETWORK_SETUP.md.

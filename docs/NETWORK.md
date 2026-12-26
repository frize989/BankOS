# Authenticated Rednet Session Protocol

## Transport boundary

Rednet is an untrusted message transport. It does not provide confidentiality, authentication, integrity, authorization, or replay protection. Generic transport adapters now exist in lib/rednet_server.lua and lib/rednet_client.lua. They exchange JSON strings, open available modems, apply a raw-message size limit, and apply a basic per-Rednet-sender rate limit on the server. They are not started by the BankOS boot flow and are not yet wired to a finished application router or bank-service authorization layer.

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

**lib/network_counter_store.lua** stores client and server counters in a local append-only BankOS journal. CounterStore.initialize(db) is an explicit first-time initialization operation. Normal boots must open the existing journal and call CounterStore.new(db); do not recreate a missing counter journal.

When an administrator approves a device, lib/device_registry.lua atomically creates its server-side counter record with both values set to zero in the same journal commit as activation and audit. The server refuses to handshake with an active device whose counter record is missing or malformed; it never silently recreates the record. The server stores each device's last accepted client counter and its own server counter in the central database in one commit before sending the welcome. Both stores must remain durable across restarts. The journal's hash chain detects accidental corruption but is not keyed authentication and does not prevent filesystem rollback or a malicious operator from restoring an older copy.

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

## Security limitations

This is static-static X25519; it does **not** provide forward secrecy. Later compromise of a device private key or the server private key can expose previously recorded sessions for that device. Rotating keys requires a coordinated reprovisioning procedure.

CC:Tweaked is not a secure enclave. Anyone with sufficient world/operator or filesystem access may inspect runtime keys, memory, or traffic. The database journal does not provide rollback resistance. There is no completed recovery ceremony, key rotation manager, automatic server bootstrap, per-device rate limiter, or live in-game validation yet. The basic Rednet rate limiter is keyed by Rednet sender ID, not a durable device identity, and caps its in-memory sender buckets (default 1,024) to limit memory growth. A durable per-device rate limiter is not implemented.

This layer authenticates a device, not a customer or banker. Server.open returns a device principal containing device ID, assigned device role, session ID, and message type; it does not create the user_id principal required by lib/bank_service.lua. The Rednet server adapter requires an injected handler; that handler must explicitly allowlist message types and deny operations the device role cannot perform. Customer login, banker login, production RBAC, and account ownership checks must be implemented before routing frames to financial operations.

## Reliability

A financial client must keep its application request_id stable when retrying an uncertain operation, while transmitting the retry in a new authenticated frame with a new sequence number. A network timeout is not proof that a transaction failed. The Rednet client abandons the uncertain session after a request timeout; the next request establishes a fresh session. The caller must retry the same financial request with the exact same request_id and payload. The central ledger's idempotency outcome remains authoritative.


For the manual ping-only device/server setup, enrollment import, primary admin approval, and client configuration, see docs/NETWORK_SETUP.md.

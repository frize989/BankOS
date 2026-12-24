# NOVA Bank / BankOS — System Architecture

## 1. Goals and invariants

BankOS is a distributed application whose computers communicate over Rednet. The central server is the only authoritative writer of financial state. Every client is an untrusted request origin, including the Banker Workstation and Administrative Console.

Invariants:
1. A balance changes only through a committed server-side ledger transaction.
2. Every financial request has a unique request ID and an idempotency record.
3. A device is untrusted until explicitly enrolled by an authorized administrator.
4. Device role is a permission label, not proof of identity.
5. Every privileged action is authorized by the server and written to an append-only audit stream.
6. Updates never overwrite runtime data, credentials, or databases.
7. Update failure never triggers a factory reset or empty-database initialization.

## 2. Logical components

### Central Server
Owns the authoritative device registry, customer directory, account ledger, transaction journal, permission policy, session registry, audit log, security events, configuration, and backup catalog. It validates every request and commits every balance mutation.

### Banker Workstation
Provides staff workflows. It submits requests; it never writes the central database directly. Its operator permissions are checked server-side for every action.

### ATM
Provides customer authentication, balance inquiry, transfers, card actions, receipts, and session timeout. It has no database write interface.

### Shop Terminal
Creates payment requests and displays their status. The server verifies merchant status, customer approval, limits, and idempotency before posting a payment.

### Administrative Console
Provides NOVA ADMIN and delegated administrator workflows. It is a client of the central authorization service, not a privileged backdoor. The server verifies signed commands and permissions.

### Backup Server
Receives authenticated backup jobs and stores separately encrypted snapshots. A backup server cannot authorize restores unless explicitly granted that permission.

### Monitoring Terminal
Reads authorized health and metrics views. It cannot change balances or configuration by default.

### Device Agent / Supervisor
A small boot and service manager on each BankOS computer manages startup, update checks, service lifecycle, device identity, and authenticated control messages. It is not a secure enclave; local file access can compromise it.

## 3. Trust boundaries

- Local computer: local files and Lua programs may be inspected or modified by a world operator.
- Rednet: all received messages are untrusted until authenticated, freshness-checked, schema-validated, and authorized.
- Central server: authoritative state and keys are concentrated here; physical/server access is a high-impact compromise.
- GitHub release channel: downloaded artifacts are untrusted until a pinned release-signing key verifies the manifest and each artifact hash.
- Backup media: removable media may be copied, replaced, corrupted, or rolled back.

## 4. Core data flows

### Device enrollment
1. Installer creates a local device ID and enrollment request.
2. Device remains untrusted and receives no banking permissions.
3. Administrator reviews the device ID, requested role, and location.
4. Server registers the device and binds its public identity to a role and policy.
5. Device proves possession of its credential during subsequent handshakes.
6. Revocation invalidates sessions and rejects subsequent operations.

### Financial transaction
1. Client authenticates user and device.
2. Client submits a typed request with request ID, session ID, and expected constraints.
3. Server authenticates the device and session, checks user identity, role, permissions, account state, limits, and request freshness.
4. Server checks the idempotency table.
5. Server writes a durable transaction intent/journal record.
6. Server atomically commits ledger entries and resulting account state.
7. Server marks the request committed and returns an authenticated receipt.
8. Client displays the receipt; retrying the same request ID returns the original outcome.

### Administrative operation
1. Console creates a canonical command envelope.
2. Administrator credential signs the envelope.
3. Server verifies signature, administrator status, scope, session, expiry, nonce, and required approvals.
4. Server records the intent and audit event.
5. Server executes the operation and records the result.
6. Destructive operations require a preview and explicit confirmation token bound to the exact target and operation.

## 5. Service boundaries

Suggested modules:
- boot and supervisor
- updater and release verifier
- device identity and enrollment
- transport and session protocol
- authentication and permissions
- database and write-ahead journal
- ledger and transaction engine
- cards and merchants
- audit and security events
- backup and recovery
- role-specific user interfaces

UI modules cannot call database mutation functions directly.

## 6. Availability and failure policy

- Central server unavailable: no financial mutation is accepted offline.
- Rednet disconnect: client shows unknown/pending status and retries with the same request ID.
- Database corruption: server enters read-only/recovery mode; never initializes an empty replacement silently.
- Update service unavailable: boot the last verified installed release.
- Invalid update signature/hash: reject the update, retain current version, and log a security event.
- Revoked device: invalidate sessions and reject new requests.
- Missing optional peripheral: continue with terminal/keyboard fallback.

## 7. Deployment topology

A single central server is the initial authority. A backup server is a replica of encrypted backup artifacts, not a second active ledger writer. Multi-primary banking is out of scope until consensus, conflict resolution, and split-brain prevention can be demonstrated.

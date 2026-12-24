# Database and Ledger Design

## Logical entities
- customers
- accounts
- ledger_transactions
- ledger_entries
- idempotency_requests
- cards
- merchants
- devices
- administrators
- permission_grants
- sessions
- audit_events
- security_events
- configuration
- backup_catalog
- credential_metadata
- schema_migrations

## Ledger model
Every posted transaction has a unique transaction ID and at least two balanced entries. The sum of entries for a transaction must be zero in the bank accounting model. Account balance is derived from or transactionally reconciled with ledger entries; it is never trusted from a client.

Use integer Marks in the smallest configured unit. Do not use floating-point currency arithmetic.

## Transaction state machine
RECEIVED -> VALIDATED -> PREPARED -> COMMITTED
                         -> REJECTED

A crash after PREPARED is resolved by journal recovery. Recovery must determine whether the complete commit was durable and either finish it exactly once or safely abort it. It must never guess or create money.

## Atomicity and idempotency
- Persist request_id and canonical payload digest before mutation.
- Unique constraint on request_id prevents duplicate application.
- Write journal intent, ledger entries, account state, and final outcome with a recoverable commit protocol.
- Repeating same request_id and same digest returns the original result.
- Repeating same request_id with a different digest is rejected.
- No client has a direct database mutation API.

## Persistence
CC:Tweaked filesystem APIs do not provide a general transactional database. The implementation must use a journaled file format with explicit versioning, checksums/authentication, temporary files, flush/close discipline, atomic rename where supported, and startup recovery. The exact guarantees of rename and write durability must be tested in the target mod version.

Never replace a corrupt or missing database with an empty database automatically. Enter recovery mode and preserve all evidence.

## Deletion
Prefer tombstones and account closure. Physical deletion is allowed only for records that are eligible and not required for ledger integrity or audit.

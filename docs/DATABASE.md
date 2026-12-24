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

The early ledger implementation is in `lib/ledger.lua`. Transfers use integer Marks, balanced debit/credit entries, a deterministic transaction ID, and a request-ID idempotency record. The transaction, idempotency result, and audit event are written in one journal record. A duplicate request with the same payload returns the original receipt; a changed payload under the same request ID is rejected.
- Persist request_id and canonical payload digest before mutation.
- Unique constraint on request_id prevents duplicate application.
- Write journal intent, ledger entries, account state, and final outcome with a recoverable commit protocol.
- Repeating same request_id and same digest returns the original result.
- Repeating same request_id with a different digest is rejected.
- No client has a direct database mutation API.

## Current journal implementation

An early append-only implementation is committed in `lib/database.lua`. A missing journal is not initialized automatically: first installation must explicitly pass `create = true`; this writes an initialization marker. Ordinary boots must omit it and fail closed if the journal is missing. An existing zero-byte journal is treated as possible truncation/interrupted initialization and opens read-only.

Implementation details:
- Canonical JSON records are appended as one journal line.
- Each record carries a monotonically increasing sequence and previous-record hash.
- SHA-256 hashes detect accidental modification, truncation, or broken record ordering.
- One journal record can apply multiple key-value operations together, which is used for ledger transaction, idempotency, and audit-event writes.
- Startup replays records in sequence. A malformed record, invalid hash, or broken chain opens the database read-only and preserves the journal for recovery.
- Writes are rejected after uncertain append outcomes or recovery errors.

This hash chain is not a keyed MAC or signature. Anyone able to rewrite the complete journal can recompute it. It is not tamper-proof storage.

The current implementation has no snapshot compaction, bounded journal growth, backup restore, schema migration, authenticated encryption, or proven power-loss durability. CC:Tweaked filesystem APIs do not provide a general transactional database. The exact guarantees of append/close and filesystem behavior must be tested in the target mod version before production use.

Never replace a corrupt or missing database with an empty database automatically. Enter recovery mode and preserve all evidence.

## Deletion
Prefer tombstones and account closure. Physical deletion is allowed only for records that are eligible and not required for ledger integrity or audit.

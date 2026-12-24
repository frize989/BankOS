# Security

- Rednet messages use ChaCha20-Poly1305 authenticated encryption and persistent anti-replay counters.
- The central database and its rolling backup are stored as authenticated ChaCha20-Poly1305 ciphertext using a key derived from the central network secret. Legacy plaintext databases are migrated on server startup; the plaintext source is replaced by the encrypted database and retained as the normal rolling backup only during the save transition.
- Database encryption uses a separate persistent nonce counter in `data/vault.counter`; preserve this file and its backup when restoring or moving the database. Never roll the counter back while reusing the same network key.
- Customer PINs are stored as keyed BLAKE3-derived verifiers; three failures lock the account for five minutes.
- Banker login uses a separate six-digit PIN, a keyed verifier on the central server, a ten-minute server-side session, and a five-minute lock after three failed attempts; failed-attempt and lockout state is persisted on the central server.
- Every banker operation is rejected unless the registered banker computer presents a current session token.
- ATM balance, history and transfers require an active card and customer PIN.
- Shop payments require a card read from the shop terminal's disk drive and customer PIN. The merchant destination is fixed in central settings for the registered shop computer. Payment requires cashier-entered description/amount and explicit customer confirmation.
- Transaction request IDs are stored with ledger entries to reject repeated mutation requests after a committed transaction.
- Optional per-transaction and per-UTC-day transfer/payment limits are enforced by the central server.
- Closed accounts cannot be reopened through the normal account-unblock operation. Pending cards cannot be activated unless the linked account is active. Account closure requires all linked cards to be blocked.

Limitations: shared network secret across devices, copyable floppy card IDs, weak six-digit PIN entropy, no independent trusted PIN keypad, no device certificates, no cryptographic separation between terminal identities. Database encryption still depends on the shared network secret: compromise of any device holding that secret can expose the database if the attacker obtains its files. A terminal with the shared key can impersonate another registered computer. The software cannot defend against a malicious world operator or a player with filesystem access. Use only in a trusted private test world and never store real value.


Daily limits use UTC calendar days and count outgoing customer transfers or shop payments. Configure `limits.daily_transfer` and `limits.daily_payment` in `settings.local.lua`; zero or omission disables the corresponding limit. The current controls are per-account aggregate limits, not per-card or per-customer identity limits.

Idempotency protection is transaction-ledger based: once a mutation has committed with a request ID, a repeat using that same sender/request ID is rejected. This does not provide a retry receipt or replace end-to-end reconciliation. Keep backups and inspect transaction history if a terminal reports an uncertain result.


## Device installation

On first installation, `install.lua` prompts for the local device role (server, banker, shop, or ATM) and the central server computer ID. It stores this selection in `device.local.lua`, which is preserved by future updates. The central server still requires each client computer ID to be explicitly registered in its trusted `settings.lua` / `settings.local.lua` computer allowlist before privileged requests are accepted.

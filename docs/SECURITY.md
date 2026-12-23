# Security

- Rednet messages use ChaCha20-Poly1305 authenticated encryption and persistent anti-replay counters.
- Customer PINs are stored as keyed BLAKE3-derived verifiers; three failures lock the account for five minutes.
- Banker login uses a separate six-digit PIN, a keyed verifier on the central server, a ten-minute server-side session, and a five-minute lock after three failed attempts.
- Every banker operation is rejected unless the registered banker computer presents a current session token.
- ATM balance, history and transfers require an active card and customer PIN.
- Shop payments require a card read from the shop terminal's disk drive and customer PIN. The merchant destination is fixed in central settings for the registered shop computer. Payment requires cashier-entered description/amount and explicit customer confirmation.

Limitations: shared network secret across devices, copyable floppy card IDs, weak six-digit PIN entropy, no independent trusted PIN keypad, no device certificates, and no encrypted database or backups. A terminal with the shared key can impersonate another registered computer. The software cannot defend against a malicious world operator or a player with filesystem access. Use only in a trusted private test world and never store real value.

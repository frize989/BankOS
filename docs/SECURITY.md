# Security Status

This release is a network connectivity foundation only. It has no account database or money movement.

Before banking features are enabled, the project must define and test:
- Client authentication and authorization.
- Protection against replayed or forged Rednet messages.
- PIN handling without storing plaintext PINs.
- Encryption and integrity protection for database files and backups.
- Atomic ledger updates and crash recovery.
- Administrative audit logging and recovery procedures.

CC:Tweaked does not automatically provide these protections. Do not claim that the system is encrypted or secure until a compatible, reviewed cryptographic implementation has been integrated and tested.

Use this release only to verify that computers can communicate. Do not use it for valuable in-game assets.

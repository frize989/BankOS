# Security Status

NOVA uses ChaCha20-Poly1305 for authenticated Rednet message encryption and BLAKE3-derived directional keys. Persistent counters reject replayed messages. The local crypto self-test is not a physical network integration test.

Customer PINs are six decimal digits. The central server stores a keyed BLAKE3-derived verifier, not plaintext PINs. Three failed attempts lock the account for five minutes. PIN verification is performed by the central server over the encrypted Rednet transport.

Transfers and shop payments are recorded as paired ledger entries and persisted in the central database. ATM operations require an active card ID and PIN. Shop payments require a card ID, PIN, merchant NOVA ID, and amount.

Important limitations:
- All four computers share the same network secret. A compromised terminal can impersonate other terminals.
- Six-digit PINs are weak against a compromised terminal or malicious server.
- Shop terminal PIN entry is not a trusted customer keypad.
- Card files contain a copyable card identifier and have no cryptographic challenge-response.
- Counter files must never be rolled back or deleted while retaining the same network key.
- Database files and backups are not encrypted.
- No external audit, hardware security, or real-world banking compliance is provided.

Use only disposable test accounts and marks in a trusted private Minecraft world.

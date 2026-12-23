# NOVA Bank Core 0.4.0

## Implemented
- Central persistent account database at `data/bank.db`.
- Backup file at `data/bank.db.bak`.
- Banker-only account creation.
- Banker-only manual credit and debit operations.
- ATM, banker, and shop balance inquiry and recent transaction history.
- Transaction IDs and persistent ledger entries.
- Server-side role checks based on the computer ID and central `settings.lua`.
- Whole-number mark amounts and insufficient-funds checks.

## Current limitations
- Floppy card IDs are copyable and are not cryptographic credentials.
- All terminals share one network secret; a compromised terminal can impersonate another registered device.
- Six-digit PINs have limited entropy and use a keyed iterative BLAKE3 verifier, not a purpose-built password KDF.
- Database and backup files are not encrypted.
- Physical-item reserve verification is not implemented.

Transfers and shop payments are deliberately rejected until customer authentication is implemented and tested. Rednet computer IDs are not cryptographic authentication. Use a trusted private network and test marks only.

## First test
1. On the banker workstation, create a test account.
2. Credit a small test amount.
3. On the ATM, check the account balance and view its transaction history.
4. Restart the central server and confirm the account remains in the database.
5. On the server console, use `backup` to create an extra backup.

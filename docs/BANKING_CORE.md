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

## Not enabled yet
- Customer PIN authentication.
- Customer-authorized transfers.
- NOVA Pay payments.
- Floppy bank cards.
- Cryptographic protection for database files and network messages.
- Physical-item reserve verification.

Transfers and shop payments are deliberately rejected until customer authentication is implemented and tested. Rednet computer IDs are not cryptographic authentication. Use a trusted private network and test marks only.

## First test
1. On the banker workstation, create a test account.
2. Credit a small test amount.
3. On the ATM, check the account balance and view its transaction history.
4. Restart the central server and confirm the account remains in the database.
5. On the server console, use `backup` to create an extra backup.

# NOVA Bank

NOVA Bank is an in-game banking system for Minecraft 1.21.1 NeoForge and CC:Tweaked. All source code, terminal messages, comments, and documentation are in English.

## Device assignments
- Computer 251: Central Server
- Computer 250: Banker Workstation
- Computer 252: Shop Terminal
- Computer 253: ATM

Roles are centrally managed in `settings.lua`.

## Current release: Core 0.4.0
- Persistent account database on the central server.
- Banker-only account creation and manual mark credit/debit.
- Balance inquiry and transaction history on ATM, banker, and shop terminals.
- Transaction IDs and backup support.
- Server-side role checks using registered computer IDs.
- Automatic update and startup.

## Update all computers
Restart each computer. Its startup program downloads the latest files and settings, then launches its assigned role. The server should be restarted first, followed by the terminals.

Manual update command:

~~~lua
nova update
~~~

## First banking test
1. Open the banker workstation (computer 250).
2. Create a test customer account.
3. Credit a small test amount.
4. On the ATM (computer 253), check the account balance and transaction history.
5. Restart the server and verify the account is still present.
6. On the server console, type `backup`.

See [docs/BANKING_CORE.md](docs/BANKING_CORE.md) for details.

## Security limitations
This is an experimental in-game beta, not secure banking. Customer PIN authentication is not implemented. Transfers and shop payments are deliberately disabled until customer authentication is implemented and tested. Database and network encryption are not implemented. Rednet computer IDs are not cryptographic authentication. Use only a trusted private network and test marks, never valuable assets.

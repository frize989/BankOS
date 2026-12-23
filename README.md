# NOVA Bank

Experimental in-game banking for Minecraft 1.21.1 NeoForge and CC:Tweaked. All banking activity stays inside the Minecraft world.

## Devices
- 251: Central server and persistent database
- 250: Banker workstation
- 252: NOVA Pay shop terminal
- 253: ATM

## Features
- Persistent account database at `data/bank.db` with backup.
- Banker account creation, mark credit/debit, balance and transaction history.
- Six-digit customer PIN enrollment at account creation and banker PIN reset.
- PIN verification on the central server. Three consecutive failures lock the account for five minutes.
- Floppy card issuance and server-side card validation.
- ATM balance, history and account-to-account transfers using card ID plus PIN.
- Shop payments using customer card ID plus PIN, merchant NOVA ID and amount.
- ChaCha20-Poly1305 authenticated encryption for Rednet requests and responses.
- BLAKE3 directional key derivation and persistent anti-replay counters.

## Operating instructions
1. Keep the shared network key on all four trusted computers.
2. Keep `data/network.key` and `data/secure_live_*.dat` private and backed up securely.
3. Do not delete or roll back live counter files while reusing the same key.
4. Create customer accounts at the banker and issue each customer a floppy card.
5. The customer uses the card and six-digit PIN at the ATM for balance, history and transfers.
6. At a shop terminal, enter the card ID, PIN, merchant NOVA ID and amount to charge the account.

## Security limits
This is a test-world implementation, not real-world banking software. Six-digit PINs have limited entropy; rate limiting is enforced per account but a compromised device can still expose secrets. All terminals share one network secret, so a compromised terminal can impersonate another. The shop payment flow relies on an operator entering the customer's card ID and PIN at the shop terminal. There is no independent merchant identity certificate, no customer-facing trusted keypad, no card cryptographic challenge-response, and no external physical cash/item settlement. Test with disposable accounts and marks only.

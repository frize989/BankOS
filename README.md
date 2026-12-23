# NOVA Bank

In-game banking for Minecraft 1.21.1 NeoForge and CC:Tweaked.

## Devices
- 251: Central server
- 250: Banker workstation
- 252: NOVA Pay merchant terminal
- 253: ATM

## Setup
1. On computer 251, edit `settings.local.lua` and set `computers["252"].merchant_account` to the merchant NOVA ID. Updates preserve this file.
2. Keep the same network key and live secure counter files on all devices.
3. Run `nova update` on all devices and reboot.

## Banker access
The first launch on computer 250 asks the operator to create a six-digit banker PIN. Subsequent launches require this PIN. A successful login grants a ten-minute server-side session. Three failed attempts lock banker login for five minutes. Banker actions are rejected by the server without a valid session. The banker PIN verifier is stored locally on the central server, keyed by the network secret.

## Customer accounts and cards
Create customer accounts at the banker; set a six-digit customer PIN during account creation. Issue a NOVA floppy card using a blank disk. The server keeps a new card pending until the banker workstation writes the card file and confirms activation. Existing accounts can have their PIN reset from banker menu option 7.

## ATM
Insert the customer's floppy card and choose balance, history, transfer, or change PIN. Enter the current customer PIN when prompted. Transfers move marks between NOVA IDs and are recorded in the ledger.

## NOVA Pay terminal
Set the merchant NOVA ID in computer 252's `settings.lua`. At checkout:
1. Insert the customer's NOVA floppy card into the shop terminal's disk drive.
2. Choose New customer payment.
3. Enter the item/order description and amount.
4. The terminal shows a review screen.
5. The customer enters their PIN and confirms payment.
6. The server verifies the card and PIN, debits the customer, credits the configured merchant account, and records the payment.

The customer card ID is read directly from the floppy; staff no longer type it. The merchant account is configured on the server and is not supplied by the cashier during each transaction. Successful payments create a local text receipt in the terminal's `receipts/` folder. Additional shop computers can be registered with role `shop` and assigned their own `merchant_account` in `settings.local.lua`.

## Account and payment administration
The banker menu supports blocking/unblocking accounts and cards, and closing an account only after its balance is zero and all active cards are blocked. Customers can change their PIN at the ATM after verifying the current PIN. The banker audit view shows the latest ledger entries with the originating computer ID. Shop payments can be refunded by their original payment transaction ID; each payment can only be refunded once, and the merchant must still hold the refunded amount.

Configure limits in `settings.local.lua`:
- `limits.transfer`: maximum amount per transfer.
- `limits.payment`: default maximum amount per payment.
- `limits.daily_transfer`: maximum total outgoing transfers per account per UTC day.
- `limits.daily_payment`: maximum total shop payments per account per UTC day.
- `computers["252"].payment_limit`: per-terminal payment limit.
Set a limit to `0` or omit it to disable that limit. Set a limit to `0` or omit it to disable it. The daily limits use UTC calendar days and are calculated from the transaction ledger.

## Security limitations
This is an experimental Minecraft-world system, not real-world banking. All terminals share one network secret; a compromised device can impersonate another. Six-digit PINs have limited entropy. The shop terminal's keyboard is not a trusted customer keypad, so customers should enter their PIN themselves and shield it. Card files can be copied. Counter files must never be deleted or rolled back while reusing the same key. Database backups are not encrypted. Use disposable test accounts and marks only. Manual timestamped backups are stored in `data/backups/`; use `restore bank-<timestamp>.db` from the server console and type `RESTORE` to confirm.

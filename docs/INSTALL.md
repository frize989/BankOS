# NOVA Bank Installation

## Requirements
- Minecraft 1.21.1 with NeoForge.
- CC:Tweaked and a modem on every computer.
- HTTP enabled in CC:Tweaked.

## One-time installation
Run on each computer:

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

## Central device assignments
- 251: Central Server
- 250: Banker
- 252: Shop
- 253: ATM

Each computer downloads its role from GitHub `settings.lua` using its computer ID. The installer creates `settings.local.lua` once; updates never overwrite it. On computer 251, set `computers["252"].merchant_account` to the merchant NOVA ID.

## Update and launch
Restart the server computer first, then restart the other computers. Startup checks GitHub, downloads the current programs and settings, then launches the assigned role.

Manual update:

~~~lua
nova update
~~~

## First core test
1. On computer 250, create a customer account.
2. Credit a small test amount.
3. On computer 253, check the account balance and history.
4. Restart computer 251 and check the balance again.

The database is stored only on the central server in `data/bank.db`. Use the server console command `backup` to create a timestamped backup in `data/backups/`. Restore with `restore bank-<timestamp>.db`, then type `RESTORE` when prompted. The automatic `data/bank.db.bak` remains a one-generation recovery copy.

## Important security notice
This is experimental software for a trusted private Minecraft world, not real-world banking. Shared network keys allow a compromised terminal to impersonate another registered device. Floppy card IDs can be copied, six-digit PINs have limited entropy, the shop keyboard is not a trusted PIN pad, and backups are not encrypted. Use test marks only.

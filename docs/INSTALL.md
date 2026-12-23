# NOVA Bank Installation

## Requirements
- Minecraft 1.21.1 with NeoForge.
- CC:Tweaked and a modem on every computer.
- HTTP enabled in CC:Tweaked.

## One-time installation
Run on every bank computer:

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

## Central configuration
Roles are stored in GitHub file `settings.lua`:
- 251: server
- 250: banker
- 252: shop
- 253: atm

No local configuration editing is required. Each computer looks up its role using its own computer ID.

## Automatic operation
On every restart, startup checks GitHub, updates programs and settings, then launches the assigned role. Start the server before client terminals. If GitHub is unavailable, the computer uses its last installed files and settings.

Run `nova update` to update immediately.

## Current limitations
This release only tests network connectivity. Banking operations, accounts, payment processing, floppy cards, PINs, and cryptographic protection are not implemented.

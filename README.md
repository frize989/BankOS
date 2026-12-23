# NOVA Bank

NOVA Bank is an in-game banking system for Minecraft 1.21.1 NeoForge and CC:Tweaked. All source code, terminal messages, comments, and documentation are in English.

## Central configuration
All device roles and server IDs are stored in the public `settings.lua` file. Each computer identifies itself using its CC:Tweaked computer ID. No per-computer role editing is required.

Current assignments:
- Computer 251: Central Server
- Computer 250: Banker Workstation
- Computer 252: Shop Terminal
- Computer 253: ATM

## Automatic updates and startup
Install once on each computer:

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

On each reboot, `startup.lua` checks GitHub, updates programs and `settings.lua`, then starts the role assigned to that computer ID. Run `nova update` to update immediately.

## Foundation 0.3.0
Provides centralized role configuration, automatic updates, automatic role startup, and Rednet connectivity checks. Accounts, balances, transfers, card floppies, payments, PINs, and cryptographic security are not implemented yet.

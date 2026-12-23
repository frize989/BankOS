# NOVA Bank

NOVA Bank is an in-game banking system project for Minecraft 1.21.1 with NeoForge and CC:Tweaked.

**Language policy:** All source-code messages, terminal menus, comments, and documentation in this repository must be written in English.

## Current release: Foundation 0.2.0

This release provides:
- A CC:Tweaked installer.
- Automatic update checks on computer startup.
- Automatic launch of the configured server, ATM, banker, or shop role.
- A manual update command: `nova update`.
- A central server program and terminal launch commands.
- A Rednet connection test.
- English documentation.

The updater downloads the latest files from the repository's `main` branch. It preserves `config/local.lua` and does not replace local settings. If GitHub cannot be reached, the computer continues with its currently installed files.

This is not yet a functioning bank. Account creation, balances, transfers, card floppies, payments, PINs, and cryptographic security are not implemented in this release.

## Install on each computer

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

Configure `config/local.lua` on each computer. Set `role` to `server`, `atm`, `banker`, or `shop`. On client computers, set `server_id` to the central server computer ID.

Restarting a computer runs the updater and then starts its configured role. Run `nova update` to update immediately without rebooting.

See [docs/INSTALL.md](docs/INSTALL.md) and [docs/DEVICE_LAYOUT.md](docs/DEVICE_LAYOUT.md).

## Safety

Use this release only to test computer-to-computer communication. Do not use it to manage valuable items or currency. Security requirements are documented in [docs/SECURITY.md](docs/SECURITY.md).

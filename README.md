# NOVA Bank

NOVA Bank is an in-game banking system project for Minecraft 1.21.1 with NeoForge and CC:Tweaked.

**Language policy:** All source-code messages, terminal menus, comments, and documentation in this repository must be written in English.

## Current release: Foundation 0.1.0

This release provides:
- A CC:Tweaked installer.
- A central server program.
- ATM, banker, and shop terminal launch commands.
- A Rednet connection test.
- English installation, device-layout, roadmap, and security documentation.

This is not yet a functioning bank. Account creation, balances, transfers, card floppies, payments, PINs, and cryptographic security are not implemented in this release.

## Quick installation

On each CC:Tweaked computer:

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

Read [docs/INSTALL.md](docs/INSTALL.md) before starting the server and terminals.

## Project structure

- install.lua - downloads the program files
- nova.lua - command launcher
- startup.lua - safe startup notice
- src/server.lua - central server and Rednet test responder
- src/client.lua - ATM, banker, and shop connection test screens
- lib/common.lua - shared configuration and modem helpers
- config/config.example.lua - example configuration
- docs/ - English project documentation

## Safety

Use this release only to test computer-to-computer communication. Do not use it to manage valuable items or currency. Security requirements are documented in [docs/SECURITY.md](docs/SECURITY.md).

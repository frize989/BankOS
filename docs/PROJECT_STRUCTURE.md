# Planned Repository and Runtime Structure

This is the target layout. Directories will be populated phase by phase; an empty planned directory is not an implemented feature.

BankOS/
- startup.lua
- install.lua
- updater.lua
- nova.lua
- settings.lua
- crypto_setup.lua
- src/
  - server.lua
  - client.lua
  - atm.lua
  - banker.lua
  - shop.lua
  - admin.lua
  - backup.lua
  - monitoring.lua
  - supervisor.lua
- lib/
  - common.lua
  - database.lua
  - crypto.lua
  - vault.lua
  - network.lua
  - auth.lua
  - permissions.lua
  - audit.lua
  - transactions.lua
  - cards.lua
  - recovery.lua
  - ui.lua
  - updater_core.lua
- data/ (runtime only; never committed)
- keys/ (runtime only; never committed)
- docs/
  - ARCHITECTURE.md
  - THREAT_MODEL.md
  - CRYPTOGRAPHY.md
  - NETWORK.md
  - DATABASE.md
  - UPDATE_SYSTEM.md
  - ADMIN_PROCESS_CONTROL.md
  - IDENTITY_AND_PERMISSIONS.md
  - COMPATIBILITY.md
  - DEVELOPMENT_PLAN.md
  - PROJECT_STRUCTURE.md
- tests/
  - unit/
  - integration/
  - simulated/
  - in_game/

## Runtime data policy
The repository contains source, documentation, test fixtures, and public release metadata only. Customer databases, production credentials, private keys, live backups, device-local identity, and local configuration are generated or provisioned at runtime and excluded from version control.

## Boot ownership
startup.lua is the stable boot entrypoint. It delegates to a small updater/boot manager. The boot manager is updated only through a separately verified bootloader update path; an ordinary application update cannot replace the active bootloader before its signature and compatibility are checked.

## Module boundaries
- src contains role applications and service entrypoints.
- lib contains reusable implementation modules.
- tests separates pure unit tests from simulator and in-game validation.
- docs describes supported behavior and limitations.

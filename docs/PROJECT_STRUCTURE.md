# Planned Repository and Runtime Structure

BankOS/
- startup.lua — stable boot entrypoint
- settings.lua — public updater configuration; no private keys
- nova.lua — role launcher (planned)
- updater.lua — compatibility shim or future stable updater entrypoint (planned)
- lib/
  - crypto.lua
  - updater.lua — signed release verification, staging, rollback
  - advanced_peripherals.lua — optional peripheral capability adapter
  - database.lua — append-only journal and recovery
  - ledger.lua — account and transfer ledger
  - bank_service.lua — permission-checked central service boundary
  - device_registry.lua — signed device enrollment and lifecycle
  - network_protocol.lua — static-X25519 handshake and encrypted session frames
  - network_counter_store.lua — durable client handshake counters
  - rednet_server.lua — generic Rednet listener and injected application handler
  - rednet_client.lua — Rednet request/response transport for authenticated sessions
  - supervisor.lua — cooperative BankOS service lifecycle
  - admin.lua, admin_registry.lua, admin_dispatch.lua, admin_console.lua
  - common.lua, vault.lua, network.lua, auth.lua,
    permissions.lua, audit.lua, cards.lua, recovery.lua, ui.lua
- vendor/ccryptolib/ — pinned MIT software crypto library
- src/ — server, ATM, banker, shop, admin, backup, monitoring services (planned)
- data/ — runtime state; never committed
- keys/ — provisioned private device keys; never committed
- .update/ — staging, backup and recovery journal; never committed
- tools/ — offline device/server key provisioning and signed command/enrollment utilities
- docs/
- tests/

## Runtime data policy
The repository contains source, documentation, public release metadata and test fixtures only. Customer databases, production credentials, private keys, live backups, device-local identity and local configuration are runtime-only and excluded from version control.

## Boot ownership
startup.lua is the stable boot entrypoint. It checks for an interrupted update, then attempts a signed update check before launching nova.lua. The updater may update application modules only. It cannot replace startup.lua, settings.lua, or itself.

## Module boundaries
- src contains role applications and service entrypoints.
- lib contains reusable implementation modules.
- tests separates pure unit tests from simulator and in-game validation.
- docs describes supported behavior and limitations.

# Planned Repository and Runtime Structure

BankOS/
- startup.lua — stable boot entrypoint
- settings.lua — public updater configuration; no private keys
- nova.lua — interactive role/maintenance launcher; optional central-server/client auto-start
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
  - user_registry.lua — pending user credentials and primary-admin lifecycle
  - auth_service.lua — SCRAM-style server-side challenge/response and user sessions
  - auth_client.lua — local password-to-proof helper; never sends plaintext passphrases
  - authorization.lua — role permissions and account ownership policy
  - rate_limiter.lua — bounded per-user bank-operation rate limiter
- config/
  - server.example.lua — safe copyable server settings; local server config is never updated
  - client.example.lua — safe copyable device settings; local client config is never updated
  - role.example.lua — safe boot mode example; local role config is never updated
- src/
  - server/initialize_database.lua — owner-confirmed first database creation
  - server/bootstrap_admin.lua — owner-confirmed primary NOVA ADMIN public-key bootstrap
  - server/import_enrollment.lua — import signed device request as pending
  - server/pending_enrollments.lua — read-only pending device enrollment review
  - server/initialize_auth.lua — initialize one-time user challenge counter
  - server/import_user.lua — import offline user verifier as pending
  - server/pending_users.lua — read-only pending user credential review
  - server/admin_console.lua — local signed admin command console
  - server/main.lua — central server with device auth, user auth, RBAC, and bank service
  - client/initialize_counters.lua — explicit local counter journal initialization
  - client/migrate_request_counter.lua — preserve old handshake counters while adding request-ID counter
  - client/ping.lua — authenticated device network diagnostic
  - client/banking_terminal.lua — SCRAM user login and role-limited banking terminal
  - supervisor.lua — cooperative BankOS service lifecycle
  - admin.lua, admin_registry.lua, admin_dispatch.lua, admin_console.lua
  - common.lua, vault.lua, network.lua, auth.lua,
    permissions.lua, audit.lua, cards.lua, recovery.lua, ui.lua
- vendor/ccryptolib/ — pinned MIT software crypto library
- Remaining ATM, banker, shop, backup and monitoring applications — planned
- data/ — runtime state; never committed
- keys/ — provisioned private device keys; never committed
- .update/ — staging, backup and recovery journal; never committed
- tools/ — offline device/server/admin/user credential provisioning and signed command/enrollment utilities
- docs/
- tests/

## Runtime data policy
The repository contains source, documentation, public release metadata and test fixtures only. Customer databases, production credentials, private keys, live backups, device-local identity and local configuration are runtime-only and excluded from version control.

## Boot ownership
startup.lua is the stable boot entrypoint. It checks for an interrupted update, then attempts a signed update check before launching nova.lua. The launcher defaults to a menu and does not start financial services. A local /config/bankos-role.lua can optionally auto-start the central server or a single client ping. The updater may update application modules only. It cannot replace startup.lua, settings.lua, or itself.

## Module boundaries
- src contains role applications and service entrypoints.
- lib contains reusable implementation modules.
- tests separates pure unit tests from simulator and in-game validation.
- docs describes supported behavior and limitations.

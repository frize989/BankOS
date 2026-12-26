# Central NOVA Bank Service

## Implemented core boundary

`lib/bank_service.lua` is an internal server-side request router. It accepts a principal supplied by a trusted session layer and an application request. It does not read identity, role, owner, or permissions from the request body.

Current allowlisted request types:
- `account.open` — requires `account.open`.
- `account.balance` — requires `account.read`.
- `transaction.transfer` — requires `transaction.transfer`.
- `transaction.history` — requires `transaction.read`.

Every request is passed through the injected authorization callback. The callback must check current session validity, device status, user status, permission grants, account ownership/scope, account state, and any limits relevant to the operation. The optional rate-limit callback fails closed when it rejects or throws.

Generic Rednet transport adapters exist in lib/rednet_server.lua and lib/rednet_client.lua. The manually launched src/server/main.lua bootstrap uses them for system.ping only. The client diagnostic is src/client/ping.lua. Enrollment JSON can be imported locally with src/server/import_enrollment.lua and approved by a primary-signed command in src/server/admin_console.lua. These scripts are not launched by the BankOS boot flow and do not authenticate a customer or banker. A trusted application session layer and production authorization are still required before financial requests can be routed.

## Device enrollment registry

`lib/device_registry.lua` accepts a device-signed enrollment proof, derives a stable device ID from the Ed25519 public-key fingerprint, and stores the request as pending. An authenticated administrator can approve it with an assigned role, disable/re-enable it, or revoke it. Approval atomically initializes the server-side network replay counters alongside activation and audit state. Registry state changes share one journal commit.

The signed request can be created offline with tools/sign_device_enrollment.py, then imported with src/server/import_enrollment.lua. The Ed25519 signing private key stays offline. The live static-X25519 protocol requires the device's X25519 private key to be imported into protected endpoint storage, with the server public key pinned out-of-band. A primary-signed admin command approves the imported pending request. The handshake, directional session keys, replay counters, encrypted frames, and ping-only transport bootstrap exist; they are not connected to the banking handler.

## Journal and ledger

- `lib/database.lua` replays a SHA-256 hash-chained append-only journal.
- `lib/ledger.lua` records account opening and transfers.
- A transfer writes its transaction, idempotency outcome, and audit event in one database journal record.
- Each transfer uses integer Marks and balanced entries.
- Repeating the same request ID and payload returns the original receipt.
- Reusing a request ID with a different payload is rejected.
- Account balances are derived from ledger entries, not client-supplied values.

The hash chain detects accidental corruption but is not keyed authentication. The journal currently has no compaction, snapshotting, or proven power-loss durability. The implementation is an early development foundation, not a production banking database.

## Internal use

Create the crypto provider, open the database, create the ledger, and then construct the service with a real authorization provider:

```lua
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())

local Database = dofile("/lib/database.lua")
local Ledger = dofile("/lib/ledger.lua")
local BankService = dofile("/lib/bank_service.lua")

-- Use create = true only during an explicit first-install ceremony.
local db, recoveryError = Database.open({ crypto = Crypto })
if not db or db:isReadOnly() then
    error("BankOS database requires recovery: " .. tostring(recoveryError))
end

local ledger = Ledger.new({
    database = db,
    crypto = Crypto,
    installationId = "YOUR_INSTALLATION_ID",
})

local service = BankService.new({
    ledger = ledger,
    authorize = function(principal, permission, request)
        -- Replace with the real session registry and server-side RBAC.
        -- Never trust principal fields that came directly from Rednet.
        return false, "authorization provider not configured"
    end,
})
```

The example intentionally denies all requests until real authorization is installed. During a separate owner-controlled first-install ceremony only, initialize a new database with `Database.open({ crypto = Crypto, create = true })`. Normal boots must omit `create`; a missing journal must trigger recovery instead of an empty-bank initialization.

## Known gaps

- No automatic role bootstrap, finished application message router, customer/banker login, or bank-service integration. The diagnostic server accepts only system.ping; it is not a complete banking server.
- No customer login, PIN/card authentication, banker login, or session registry.
- No production RBAC policy or ownership implementation.
- No funding, cash deposit/withdrawal, fee, refund, or merchant settlement workflows.
- No database snapshots, compaction, restore, or anti-rollback.
- No power-loss guarantees until tested in the target Minecraft/mod version.
- No actual in-game test execution has been reported.

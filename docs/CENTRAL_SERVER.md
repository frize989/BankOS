# Central NOVA Bank Service

## Implemented core boundary

`lib/bank_service.lua` is an internal server-side request router. It accepts a principal supplied by a trusted session layer and an application request. It does not read identity, role, owner, or permissions from the request body.

Current allowlisted request types:
- `account.open` — requires `account.open`.
- `account.balance` — requires `account.read`.
- `account.list` — requires `account.list`; customer results are scoped to the current user, banker results include owner IDs.
- `transaction.transfer` — requires `transaction.transfer`.
- `transaction.history` — requires `transaction.read`.
- `transaction.status` — requires `transaction.read`; reconciles the idempotency result for an accessible account.

Every request is passed through the injected authorization callback. The callback must check current session validity, device status, user status, permission grants, account ownership/scope, account state, and any limits relevant to the operation. The optional rate-limit callback fails closed when it rejects or throws.

Generic Rednet adapters exist in lib/rednet_server.lua and lib/rednet_client.lua. The manually launched src/server/main.lua now connects them to user authentication and the internal bank service. A device must first establish the encrypted X25519 session, then complete a SCRAM-style user challenge-response. The Auth service issues one-time challenges from a durable monotonic counter, stores only StoredKey/ServerKey verifier material, consumes each proof challenge once, applies five-attempt lockout, and keeps authenticated user sessions in memory. Server restart invalidates both network and user sessions. The client terminal is src/client/banking_terminal.lua. Device and user enrollment remain local file imports approved by a primary-signed NOVA ADMIN command.

## Device enrollment registry

`lib/device_registry.lua` accepts a device-signed enrollment proof, derives a stable device ID from the Ed25519 public-key fingerprint, and stores the request as pending. An authenticated administrator can approve it with an assigned role, disable/re-enable it, or revoke it. Approval atomically initializes the server-side network replay counters alongside activation and audit state. Registry state changes share one journal commit.

Device enrollment is signed offline with tools/sign_device_enrollment.py, imported with src/server/import_enrollment.lua, and approved by NOVA ADMIN. User credentials are provisioned offline with tools/provision_user_credential.py; the passphrase is never stored, and only the SCRAM verifier bundle is imported into pending state with src/server/import_user.lua. A primary-signed user.enroll.approve command activates the credential. The server verifies each user proof after device authentication, then applies Authorization:authorize for every bank request.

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

- The current user authentication is an early SCRAM-style password implementation, not a reviewed production PAKE. It needs independent cryptographic review, performance testing, password reset/recovery, and stronger user rate limiting.
- PBKDF2 is performed in CC:Tweaked Lua at login; the configured iteration count must be benchmarked on actual computers. A high iteration count can make the terminal slow.
- Customer login is passphrase-based; card/PIN authentication, MFA, customer recovery, and banker second-person approval are not implemented.
- Merchant role can authenticate on shop devices, but merchant payment operations are not implemented.
- No funding, cash deposit/withdrawal, fee, refund, or merchant settlement workflows.
- No database snapshots, compaction, restore, or anti-rollback.
- No power-loss guarantees until tested in the target Minecraft/mod version.
- The client persists an uncertain transfer's exact payload and request ID; transaction.status can reconcile committed/not-found/indeterminate outcomes. The reconciliation protocol and UI have not been executed in Minecraft.
- Initial end-to-end auth/authorization smoke tests are committed but have not been executed in Minecraft.

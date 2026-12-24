-- Central service boundary smoke test. Disposable CC:Tweaked computer only.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Ledger = dofile("/lib/ledger.lua")
local BankService = dofile("/lib/bank_service.lua")
local path = "/data/bank_service_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end

local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
local ledger = Ledger.new({
    database = db, crypto = Crypto, installationId = "service-smoke",
    clock = function() return 1700000000000 end,
})
local service = BankService.new({
    ledger = ledger,
    authorize = function(principal, permission)
        return principal.grants and principal.grants[permission] == true
    end,
})
local admin = {
    user_id = "bank_admin", device_id = "server_01", session_id = "session_admin",
    grants = { ["account.open"] = true },
}
assert(service:handle(admin, { type = "account.open", account_id = "acct_a", owner_id = "customer_a" }))
assert(service:handle(admin, { type = "account.open", account_id = "acct_b", owner_id = "customer_b" }))
assert(service:handle(admin, { type = "account.open", account_id = "treasury", owner_id = "bank_system" }))

local customerA = {
    user_id = "customer_a", device_id = "atm_01", session_id = "session_a",
    grants = { ["account.read"] = true, ["transaction.transfer"] = true, ["transaction.read"] = true },
}
local denied = service:handle(customerA, { type = "account.open", account_id = "evil", owner_id = "customer_a" })
assert(not denied)

assert(db:commit({
    { op = "put", table = "transactions", key = "fixture-funding", value = {
        id = "fixture-funding",
        entries = {
            { account_id = "acct_a", delta = 500 },
            { account_id = "treasury", delta = -500 },
        },
        created_at = 1700000000000,
    } },
}, { type = "test_fixture" }))

local receipt = assert(service:handle(customerA, {
    type = "transaction.transfer", request_id = "svc-request-001",
    from_account = "acct_a", to_account = "acct_b", amount = 125, currency = "MARK",
}))
assert(receipt.status == "committed")
assert(service:handle(customerA, { type = "account.balance", account_id = "acct_a" }).balance == 375)
assert(service:handle(customerA, { type = "account.balance", account_id = "acct_b" }).balance == 125)
assert(service:handle(customerA, { type = "transaction.history", account_id = "acct_a", limit = 10 })[1].id == receipt.transaction_id)

local missingPrincipal = service:handle(nil, { type = "account.balance", account_id = "acct_a" })
assert(not missingPrincipal)
local unsupported = service:handle(customerA, { type = "account.delete", account_id = "acct_a" })
assert(not unsupported)

local audit = db:get("audit_events", "transaction-" .. receipt.transaction_id)
assert(audit and audit.actor.user_id == "customer_a")
fs.delete(path)
print("Central bank service smoke tests passed.")

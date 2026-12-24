-- Database + ledger smoke test. Use a disposable CC:Tweaked computer.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Ledger = dofile("/lib/ledger.lua")
local path = "/data/database_ledger_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end

local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
local ledger = Ledger.new({
    database = db, crypto = Crypto, installationId = "smoke-install",
    clock = function() return 1700000000000 end,
})
assert(ledger:createAccount("account_a", "customer_a"))
assert(ledger:createAccount("account_b", "customer_b"))
assert(ledger:createAccount("treasury", "bank_system"))
assert(db:commit({
    { op = "put", table = "test_flags", key = "feature_enabled", value = false },
    { op = "put", table = "test_values", key = "label", value = "NOVA" },
}, { type = "scalar_test" }))
assert(db:get("test_flags", "feature_enabled") == false)
assert(db:get("test_values", "label") == "NOVA")
local a0 = assert(ledger:getBalance("account_a"))
local b0 = assert(ledger:getBalance("account_b"))
assert(a0.balance == 0 and b0.balance == 0)

-- Seed test funds from the treasury. This fixture is not a production mint API.
assert(db:commit({
    { op = "put", table = "transactions", key = "test-funding-001", value = {
        id = "test-funding-001", entries = {
            { account_id = "account_a", delta = 1000 },
            { account_id = "treasury", delta = -1000 },
        }, created_at = 1700000000001,
    } },
}, { type = "test_fixture_only" }))

local receipt = assert(ledger:transfer({
    request_id = "request-0001", from_account = "account_a",
    to_account = "account_b", amount = 275, currency = "MARK",
}))
assert(receipt.status == "committed")
assert(ledger:getBalance("account_a").balance == 725)
assert(ledger:getBalance("account_b").balance == 275)

local duplicate, duplicateStatus = ledger:transfer({
    request_id = "request-0001", from_account = "account_a",
    to_account = "account_b", amount = 275, currency = "MARK",
})
assert(duplicate.transaction_id == receipt.transaction_id and duplicateStatus == "duplicate")
local conflict, conflictError = ledger:transfer({
    request_id = "request-0001", from_account = "account_a",
    to_account = "account_b", amount = 276, currency = "MARK",
})
assert(not conflict and conflictError:find("idempotency conflict"))

local before = ledger:getBalance("account_a").balance
local insufficient = ledger:transfer({
    request_id = "request-0002", from_account = "account_a",
    to_account = "account_b", amount = 9999, currency = "MARK",
})
assert(not insufficient)
assert(ledger:getBalance("account_a").balance == before)

local recovered = assert(Database.open({ crypto = Crypto, path = path }))
local recoveredLedger = Ledger.new({
    database = recovered, crypto = Crypto, installationId = "smoke-install",
    clock = function() return 1700000000000 end,
})
assert(recoveredLedger:getBalance("account_a").balance == 725)
assert(recoveredLedger:getBalance("account_b").balance == 275)
fs.delete(path)
print("Database and ledger smoke tests passed.")

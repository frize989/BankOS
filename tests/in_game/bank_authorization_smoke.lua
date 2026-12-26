-- Integrated user authentication and account ownership authorization smoke test.
-- Run only on a disposable CC:Tweaked computer.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Auth = dofile("/lib/auth_service.lua")
local AuthClient = dofile("/lib/auth_client.lua")
local UserRegistry = dofile("/lib/user_registry.lua")
local Authorization = dofile("/lib/authorization.lua")
local RateLimiter = dofile("/lib/rate_limiter.lua")
local Ledger = dofile("/lib/ledger.lua")
local BankService = dofile("/lib/bank_service.lua")

local path = "/data/bank_authorization_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end
local now = 1700000000000
local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
assert(Auth.initialize(db))

local registry = UserRegistry.new({
    database = db, crypto = Crypto, installationId = "bank-auth-smoke",
    clock = function() return now end,
})
local function addUser(userId, role, password)
    local salt = string.rep(string.char(#userId), 16)
    local salted = assert(Crypto.pbkdf2(password, salt, 10000))
    local clientKey = assert(Crypto.hmacSha256(salted, "NOVA Client Key"))
    local storedKey = assert(Crypto.sha256(clientKey))
    local serverKey = assert(Crypto.hmacSha256(salted, "NOVA Server Key"))
    local hex = function(value)
        return (value:gsub(".", function(ch) return string.format("%02x", string.byte(ch)) end))
    end
    assert(registry:submitCredential({
        user_id = userId,
        display_name = userId,
        requested_role = role,
        salt = hex(salt),
        iterations = 10000,
        stored_key = hex(storedKey),
        server_key = hex(serverKey),
    }))
    assert(registry:approve(userId, role, { primary = true, admin_id = "admin-smoke" }))
end

addUser("customer_a", "customer", "Customer A secure passphrase 01")
addUser("customer_b", "customer", "Customer B secure passphrase 02")
addUser("banker_01", "banker", "Banker secure passphrase 0001")

local auth = Auth.new({
    database = db, crypto = Crypto, installationId = "bank-auth-smoke",
    clock = function() return now end,
})
local function login(userId, password, deviceId, deviceRole, sessionByte)
    local device = {
        device_id = deviceId,
        device_role = deviceRole,
        session_id = string.rep(sessionByte, 64),
    }
    local client = AuthClient.new({ crypto = Crypto })
    assert(client:begin(userId, password))
    local challenge = assert(auth:begin(device, { user_id = userId }))
    local proof = assert(client:proof(challenge))
    local result = assert(auth:finish(device, proof))
    assert(client:verify(result))
    return device, assert(auth:principal(device))
end

local bankerDevice, banker = login("banker_01", "Banker secure passphrase 0001", "dev-banker", "banker", "b")
local customerDeviceA, customerA = login("customer_a", "Customer A secure passphrase 01", "dev-atm-a", "atm", "a")
local customerDeviceB, customerB = login("customer_b", "Customer B secure passphrase 02", "dev-atm-b", "atm", "c")

local ledger = Ledger.new({
    database = db, crypto = Crypto, installationId = "bank-auth-smoke",
    clock = function() return now end,
})
local authorization = Authorization.new({ database = db, authService = auth })
local rateLimiter = RateLimiter.new({ clock = function() return now end, windowMs = 10000, maxPerWindow = 20 })
local service = BankService.new({
    ledger = ledger,
    authorize = function(principal, permission, request)
        return authorization:authorize(principal, permission, request)
    end,
    rateLimit = function(principal, permission)
        return rateLimiter:allow(principal, permission)
    end,
})

assert(service:handle(banker, {
    type = "account.open", account_id = "acct_a", owner_id = "customer_a", currency = "MARK",
}))
assert(service:handle(banker, {
    type = "account.open", account_id = "acct_b", owner_id = "customer_b", currency = "MARK",
}))

local customerAccounts = assert(service:handle(customerA, { type = "account.list" }))
assert(#customerAccounts == 1 and customerAccounts[1].account_id == "acct_a")
assert(customerAccounts[1].owner_id == nil)

local bankerAccounts = assert(service:handle(banker, { type = "account.list", limit = 100 }))
assert(#bankerAccounts == 2)
assert(bankerAccounts[1].owner_id ~= nil and bankerAccounts[2].owner_id ~= nil)

local extraListField, extraListError = service:handle(customerA, {
    type = "account.list", owner_id = "customer_b",
})
assert(not extraListField and extraListError:find("unexpected request field"))

-- Fixture funding, performed directly by the trusted test harness.
assert(db:commit({
    { op = "put", table = "transactions", key = "funding-fixture", value = {
        id = "funding-fixture",
        entries = {
            { account_id = "acct_a", delta = 500 },
            { account_id = "bank_treasury", delta = -500 },
        },
        amount = 500,
        currency = "MARK",
        created_at = now,
    } },
}, { type = "smoke_test_funding" }))

assert(service:handle(customerA, { type = "account.balance", account_id = "acct_a" }).balance == 500)
local crossBalance, crossBalanceError = service:handle(customerA, {
    type = "account.balance", account_id = "acct_b",
})
assert(not crossBalance and crossBalanceError:find("unavailable"))

local cannotOpen, cannotOpenError = service:handle(customerA, {
    type = "account.open", account_id = "acct_evil", owner_id = "customer_a",
})
assert(not cannotOpen and cannotOpenError:find("role"))

local cannotTransferOther, transferOtherError = service:handle(customerA, {
    type = "transaction.transfer", request_id = "owner-check-0001",
    from_account = "acct_b", to_account = "acct_a", amount = 10, currency = "MARK",
})
assert(not cannotTransferOther and transferOtherError:find("source account"))

local receipt = assert(service:handle(customerA, {
    type = "transaction.transfer", request_id = "owner-check-0002",
    from_account = "acct_a", to_account = "acct_b", amount = 125, currency = "MARK",
}))
assert(receipt.status == "committed")

local committedStatus = assert(service:handle(customerA, {
    type = "transaction.status", account_id = "acct_a", request_id = "owner-check-0002",
}))
assert(committedStatus.status == "committed")
assert(committedStatus.receipt.transaction_id == receipt.transaction_id)

local missingStatus = assert(service:handle(customerA, {
    type = "transaction.status", account_id = "acct_a", request_id = "owner-check-0003",
}))
assert(missingStatus.status == "not_found")

local hiddenStatus, hiddenStatusError = service:handle(customerA, {
    type = "transaction.status", account_id = "acct_b", request_id = "owner-check-0002",
})
assert(not hiddenStatus and hiddenStatusError:find("unavailable"))
assert(service:handle(customerA, { type = "account.balance", account_id = "acct_a" }).balance == 375)
assert(service:handle(customerB, { type = "account.balance", account_id = "acct_b" }).balance == 125)

local hiddenHistory, hiddenHistoryError = service:handle(customerA, {
    type = "transaction.history", account_id = "acct_b", limit = 10,
})
assert(not hiddenHistory and hiddenHistoryError:find("unavailable"))

local extraField, extraFieldError = service:handle(customerA, {
    type = "account.balance", account_id = "acct_a", owner_id = "customer_b",
})
assert(not extraField and extraFieldError:find("unexpected request field"))

local bankerCannotTransfer = service:handle(banker, {
    type = "transaction.transfer", request_id = "banker-transfer-001",
    from_account = "acct_a", to_account = "acct_b", amount = 1, currency = "MARK",
})
assert(not bankerCannotTransfer)

assert(registry:setStatus("customer_a", "disabled", {
    primary = true, admin_id = "admin-smoke",
}, "disable test"))
local disabledBalance, disabledBalanceError = service:handle(customerA, {
    type = "account.balance", account_id = "acct_a",
})
assert(not disabledBalance and disabledBalanceError:find("session"))
local bankerAfterDisable = assert(service:handle(banker, { type = "account.list" }))
assert(#bankerAfterDisable == 1 and bankerAfterDisable[1].account_id == "acct_b")

assert(auth:logout(customerDeviceA))
assert(auth:logout(customerDeviceB))
assert(auth:logout(bankerDevice))
fs.delete(path)
print("Integrated user authorization smoke tests passed.")

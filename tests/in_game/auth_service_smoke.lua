-- User SCRAM authentication smoke test. Disposable CC:Tweaked computer only.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Auth = dofile("/lib/auth_service.lua")
local AuthClient = dofile("/lib/auth_client.lua")
local UserRegistry = dofile("/lib/user_registry.lua")

local path = "/data/auth_service_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end
local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
assert(Auth.initialize(db))

local password = "Correct Horse Battery 19"
local salt = string.rep("\17", 16)
local salted = assert(Crypto.pbkdf2(password, salt, 10000))
local yieldingSalted = assert(AuthClient.pbkdf2Yielding(Crypto, password, salt, 10000))
assert(yieldingSalted == salted)
local clientKey = assert(Crypto.hmacSha256(salted, "NOVA Client Key"))
local storedKey = assert(Crypto.sha256(clientKey))
local serverKey = assert(Crypto.hmacSha256(salted, "NOVA Server Key"))

local registry = UserRegistry.new({
    database = db,
    crypto = Crypto,
    installationId = "auth-smoke",
    clock = function() return 1700000000000 end,
})
local submitted = assert(registry:submitCredential({
    user_id = "customer_01",
    display_name = "Customer One",
    requested_role = "customer",
    salt = (salt:gsub(".", function(ch) return string.format("%02x", string.byte(ch)) end)),
    iterations = 10000,
    stored_key = (storedKey:gsub(".", function(ch) return string.format("%02x", string.byte(ch)) end)),
    server_key = (serverKey:gsub(".", function(ch) return string.format("%02x", string.byte(ch)) end)),
}))
assert(submitted.status == "pending")
local actor = { primary = true, admin_id = "admin-smoke" }
assert(registry:approve("customer_01", "customer", actor))

local now = 1700000000000
local auth = Auth.new({
    database = db,
    crypto = Crypto,
    installationId = "auth-smoke",
    clock = function() return now end,
    sessionTTL = 60000,
})
local device = {
    device_id = "dev-auth-smoke",
    device_role = "atm",
    session_id = string.rep("a", 64),
}
local client = AuthClient.new({ crypto = Crypto })
assert(client:begin("customer_01", password))
local challenge = assert(auth:begin(device, { user_id = "customer_01" }))
assert(challenge.protocol == Auth.PROTOCOL)
local proof = assert(client:proof(challenge))
local result = assert(auth:finish(device, proof))
assert(result.ok and result.user_id == "customer_01" and result.role == "customer")
assert(client:verify(result))
local principal = assert(auth:principal(device))
assert(principal.user_id == "customer_01" and principal.role == "customer")
assert(auth:validatePrincipal(principal))

-- A consumed challenge cannot be replayed.
local replayed, replayError = auth:finish(device, proof)
assert(not replayed and replayError:find("missing"))

-- A different passphrase produces a rejected proof and consumes that challenge.
assert(client:begin("customer_01", "Wrong passphrase 987654"))
local challenge2 = assert(auth:begin(device, { user_id = "customer_01" }))
local badProof = assert(client:proof(challenge2))
local badResult, badError = auth:finish(device, badProof)
assert(not badResult and badError == "authentication rejected")

-- The next successful login resets the failed-attempt counter.
client:clear()
assert(client:begin("customer_01", password))
local challenge3 = assert(auth:begin(device, { user_id = "customer_01" }))
local proof3 = assert(client:proof(challenge3))
local result3 = assert(auth:finish(device, proof3))
assert(client:verify(result3))
local principal3 = assert(auth:principal(device))
assert(auth:validatePrincipal(principal3))

-- Disabling the user invalidates the previously issued user principal.
assert(registry:setStatus("customer_01", "disabled", actor, "smoke test"))
local stillValid, disabledError = auth:validatePrincipal(principal3)
assert(not stillValid and disabledError:find("disabled"))

assert(auth:logout(device))
fs.delete(path)
print("User SCRAM authentication smoke tests passed.")

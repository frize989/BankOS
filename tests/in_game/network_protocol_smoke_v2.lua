-- Authenticated network protocol smoke test. RFC 7748 public test vectors only.
-- Run only on a disposable CC:Tweaked computer with BankOS installed.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Protocol = dofile("/lib/network_protocol.lua")

local function fromHex(value)
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local alicePrivate = fromHex("77076d0a7318a57d3c16c17251b26645" .. "df4c2f87ebc0992ab177fba51db92c2a")
local alicePublic = "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
local bobPrivate = fromHex("5dab087e624a8a4b79e17f8b83800ee66" .. "f3bb1292618b6fd1c2f8b27ff88e0eb")
local bobPublic = "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"
local deviceId = "dev-network-smoke"

local state = {
    network_device_counters = {
        ["dev-network-smoke"] = { last_client_counter = 0, server_counter = 0 },
    },
}
local database = {}
function database:get(tableName, key)
    local bucket = state[tableName]
    return bucket and bucket[key] or nil
end
function database:commit(operations)
    for _, operation in ipairs(operations) do
        state[operation.table] = state[operation.table] or {}
        if operation.op == "put" then
            state[operation.table][operation.key] = operation.value
        elseif operation.op == "delete" then
            state[operation.table][operation.key] = nil
        else
            error("unexpected mock database operation")
        end
    end
    return { sequence = 1 }
end

local device = {
    id = deviceId,
    installation_id = "network-smoke",
    status = "active",
    assigned_role = "atm",
    auth_epoch = 1,
    x25519_public_key = alicePublic,
}
local registry = {}
function registry:get(id)
    if id ~= deviceId then return nil end
    return device
end

local counterStore = { client = 0, server = 0 }
function counterStore:next()
    self.client = self.client + 1
    return self.client
end
function counterStore:acceptServer(counter)
    if type(counter) ~= "number" or counter <= self.server then return false end
    self.server = counter
    return true
end

local now = 1700000000000
local serverOptions = {
    crypto = Crypto,
    canonicalJSON = Database.canonicalJSON,
    database = database,
    deviceRegistry = registry,
    installationId = "network-smoke",
    serverPrivateKey = bobPrivate,
    clock = function() return now end,
    sessionTTL = 60000,
    maxSessions = 8,
}
local server = Protocol.newServer(serverOptions)
local client = Protocol.newClient({
    crypto = Crypto,
    canonicalJSON = Database.canonicalJSON,
    installationId = "network-smoke",
    deviceId = deviceId,
    devicePrivateKey = alicePrivate,
    serverPublicKey = fromHex(bobPublic),
    counterStore = counterStore,
    clock = function() return now end,
})

local hello = assert(client:begin())
local peerId = 42
local welcome = assert(server:acceptHello(hello, peerId))
local clientSession = assert(client:finish(welcome))
assert(server:sessionCount() == 1)

local first = assert(client:seal({ action = "ping", value = 7 }, "test.ping"))
local wrongPeerResult, wrongPeerError = server:open(first, 43)
assert(not wrongPeerResult and wrongPeerError:find("peer"))
local received, principal = assert(server:open(first, peerId))
assert(received.action == "ping" and received.value == 7)
assert(principal.device_id == deviceId and principal.device_role == "atm")

local reply = assert(server:seal(clientSession.session_id, { ok = true }, "test.pong"))
local replyPayload = assert(client:open(reply))
assert(replyPayload.ok == true)

local replay, replayError = server:open(first, peerId)
assert(not replay and replayError:find("replayed"))

local validFrame = assert(client:seal({ action = "tamper-check" }, "test.ping"))
local altered = {}
for key, value in pairs(validFrame) do altered[key] = value end
altered.tag = string.rep("0", 32)
assert(not server:open(altered, peerId))
local afterTamper = assert(server:open(validFrame, peerId))
assert(afterTamper.action == "tamper-check")

-- A restart drops RAM sessions but durable handshake counters continue.
local oldFrame = assert(client:seal({ action = "old-session" }, "test.ping"))
client:close()
local restartedServer = Protocol.newServer(serverOptions)
local oldAccepted, oldError = restartedServer:open(oldFrame)
assert(not oldAccepted and oldError:find("unknown"))

local hello2 = assert(client:begin())
local welcome2 = assert(restartedServer:acceptHello(hello2))
local session2 = assert(client:finish(welcome2))
assert(welcome2.server_counter == welcome.server_counter + 1)
local currentFrame = assert(client:seal({ action = "after-restart" }, "test.ping"))
assert(assert(restartedServer:open(currentFrame)).action == "after-restart")

-- A forged server proof cannot establish a session.
client:close()
local hello3 = assert(client:begin())
local welcome3 = assert(restartedServer:acceptHello(hello3))
local forged = {}
for key, value in pairs(welcome3) do forged[key] = value end
forged.proof = string.rep("0", 64)
assert(not client:finish(forged))

local hello4 = assert(client:begin())
local welcome4 = assert(restartedServer:acceptHello(hello4))
local session4 = assert(client:finish(welcome4))
assert(welcome4.server_counter == welcome3.server_counter + 1)
assert(session4.session_id == welcome4.session_id)

now = now + 60001
local expiredFrame, expiredError = client:seal({ action = "expired" }, "test.ping")
assert(not expiredFrame and expiredError:find("expired"))

client:close()
local hello5 = assert(client:begin())
local welcome5 = assert(restartedServer:acceptHello(hello5))
assert(client:finish(welcome5))

-- A disable/re-enable cycle must invalidate the old session even when
-- the device sent no packet while disabled.
local beforeToggle = assert(client:seal({ action = "before-toggle" }, "test.ping"))
device.status = "disabled"
device.auth_epoch = device.auth_epoch + 1
device.status = "active"
device.auth_epoch = device.auth_epoch + 1
local staleAfterToggle, staleToggleError = restartedServer:open(beforeToggle)
assert(not staleAfterToggle and staleToggleError:find("epoch"))

-- A fresh handshake works after reactivation; a later disable blocks it.
local hello6 = assert(client:begin())
local welcome6 = assert(restartedServer:acceptHello(hello6))
assert(client:finish(welcome6))
device.status = "disabled"
device.auth_epoch = device.auth_epoch + 1
local disabledFrame = assert(client:seal({ action = "must-not-pass" }, "test.ping"))
local disabledResult, disabledError = restartedServer:open(disabledFrame)
assert(not disabledResult and disabledError:find("disabled"))

client:close()
print("Network protocol smoke tests passed.")

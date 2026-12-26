-- BankOS authenticated network diagnostic client.
-- Sends only system.ping; this script does not access customer or account data.
local function stop(message)
    print("BANKOS CLIENT ERROR")
    print(tostring(message))
    return false
end

if not fs.exists("/config/bankos-client.lua") then
    stop("Missing /config/bankos-client.lua; copy config/client.example.lua and fill in the endpoint values.")
    return
end

local configOk, config = pcall(dofile, "/config/bankos-client.lua")
if not configOk or type(config) ~= "table" then
    stop("Client configuration could not be loaded: " .. tostring(config))
    return
end

if type(config.installation_id) ~= "string" or #config.installation_id < 8
    or type(config.device_id) ~= "string" or #config.device_id < 5
    or type(config.rednet_server_id) ~= "number" or config.rednet_server_id < 0
    or config.rednet_server_id % 1 ~= 0
    or type(config.pinned_server_x25519_public_key) ~= "string"
    or #config.pinned_server_x25519_public_key ~= 64
    or config.pinned_server_x25519_public_key:find("[^%x]") then
    stop("Invalid installation, device, server ID, or pinned server key in client configuration.")
    return
end

local function readPrivateKey(path)
    if type(path) ~= "string" or path == "" or not fs.exists(path) then
        return nil, "key file not found: " .. tostring(path)
    end
    local handle = fs.open(path, "r")
    if not handle then return nil, "cannot open key file: " .. path end
    local encoded = handle.readAll()
    handle.close()
    if type(encoded) ~= "string" then return nil, "cannot read key file" end
    encoded = encoded:gsub("%s", "")
    if #encoded ~= 64 or encoded:find("[^%x]") then
        return nil, "X25519 key file must contain exactly 64 hex characters"
    end
    return encoded
end

local Crypto = dofile("/lib/crypto.lua")
local cryptoReady, cryptoError = Crypto.init()
if not cryptoReady then
    stop("Software crypto self-test failed: " .. tostring(cryptoError))
    return
end

local Protocol = dofile("/lib/network_protocol.lua")
local deviceHex, keyError = readPrivateKey(
    config.device_x25519_key_path or "/keys/device-x25519-runtime.hex")
if not deviceHex then
    stop(keyError)
    return
end
local devicePrivateKey = Protocol.decodeHex(deviceHex, 32)
local pinnedServerKey = Protocol.decodeHex(config.pinned_server_x25519_public_key, 32)
if not devicePrivateKey or not pinnedServerKey then
    stop("Invalid X25519 key encoding.")
    return
end

local Database = dofile("/lib/database.lua")
local counterDatabase, databaseError = Database.open({
    crypto = Crypto,
    path = config.counter_database_path or "/data/network-counters.journal",
})
if not counterDatabase then
    stop("Network counter journal unavailable: " .. tostring(databaseError))
    return
end
local readOnly, recoveryError = counterDatabase:isReadOnly()
if readOnly then
    stop("Network counter journal is read-only: " .. tostring(recoveryError))
    return
end

local CounterStore = dofile("/lib/network_counter_store.lua")
local counterStore, counterError = CounterStore.new(counterDatabase)
if not counterStore then
    stop("Network counters unavailable: " .. tostring(counterError))
    return
end

local sessionClient = Protocol.newClient({
    crypto = Crypto,
    canonicalJSON = counterDatabase.canonicalJSON,
    installationId = config.installation_id,
    deviceId = config.device_id,
    devicePrivateKey = devicePrivateKey,
    serverPublicKey = pinnedServerKey,
    counterStore = counterStore,
})

local RednetClient = dofile("/lib/rednet_client.lua")
local client = RednetClient.new({
    sessionClient = sessionClient,
    serverId = config.rednet_server_id,
    timeout = config.request_timeout_seconds or 5,
})

print("NOVA BANKOS — NETWORK DIAGNOSTIC")
print("Device: " .. config.device_id)
print("Server computer: " .. tostring(config.rednet_server_id))
print("Connecting with bankos_secure_v1...")
local response, responseType = client:request({}, "system.ping")
client:close()

if not response then
    stop(responseType)
    return
end
if responseType ~= "system.pong" or response.ok ~= true
    or response.device_id ~= config.device_id then
    stop("Server rejected diagnostic ping or returned a mismatched device identity: "
        .. tostring(response.error or responseType))
    return
end

print("Authenticated connection: OK")
print("Server: " .. tostring(response.service))
print("Version: " .. tostring(response.version))
print("Assigned role: " .. tostring(response.device_role))
print("No banking operation was performed.")

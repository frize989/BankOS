-- BankOS diagnostic network server bootstrap.
-- Starts a device-authenticated Rednet endpoint. It only answers system.ping.
-- It deliberately does not route any request to the ledger or bank_service.
local function stop(message)
    print("BANKOS SERVER ERROR")
    print(tostring(message))
    return false
end

if not fs.exists("/config/bankos-server.lua") then
    stop("Missing /config/bankos-server.lua; copy config/server.example.lua and set the installation ID.")
    return
end

local configOk, config = pcall(dofile, "/config/bankos-server.lua")
if not configOk or type(config) ~= "table" then
    stop("Server configuration could not be loaded: " .. tostring(config))
    return
end
if type(config.installation_id) ~= "string" or #config.installation_id < 8
    or #config.installation_id > 96 or config.installation_id:find("[%z\r\n]")
    or config.installation_id:match("^REPLACE") then
    stop("Invalid installation_id in server configuration.")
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

local privateHex, keyError = readPrivateKey(config.server_key_path or "/keys/server-x25519-runtime.hex")
if not privateHex then
    stop(keyError)
    return
end
local ProtocolModule = dofile("/lib/network_protocol.lua")
local privateKey = ProtocolModule.decodeHex(privateHex, 32)
if not privateKey then
    stop("Invalid server private key encoding.")
    return
end

local Database = dofile("/lib/database.lua")
local database, databaseError = Database.open({
    crypto = Crypto,
    path = config.database_path or "/data/bankos.journal",
})
if not database then
    stop("BankOS database unavailable: " .. tostring(databaseError))
    return
end
local readOnly, recoveryError = database:isReadOnly()
if readOnly then
    stop("BankOS database is read-only: " .. tostring(recoveryError))
    return
end

local DeviceRegistry = dofile("/lib/device_registry.lua")
local registry = DeviceRegistry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
    authorize = function()
        return false, "diagnostic server does not authorize registry changes"
    end,
})

local Protocol = ProtocolModule
local sessionServer = Protocol.newServer({
    crypto = Crypto,
    canonicalJSON = database.canonicalJSON,
    database = database,
    deviceRegistry = registry,
    installationId = config.installation_id,
    serverPrivateKey = privateKey,
    sessionTTL = config.session_ttl_ms or 300000,
    maxSessions = config.max_sessions or 128,
})

local RednetServer = dofile("/lib/rednet_server.lua")
local transport = RednetServer.new({
    sessionServer = sessionServer,
    maxWireBytes = config.max_wire_bytes or 140000,
    maxHelloBytes = config.max_hello_bytes or 4096,
    rateWindowMs = config.rate_window_ms or 10000,
    maxMessagesPerWindow = config.max_messages_per_sender or 30,
    handler = function(request, principal)
        if principal.message_type == "system.ping" then
            if next(request) ~= nil then
                return { ok = false, error = "ping_payload_must_be_empty" }, "system.error"
            end
            return {
                ok = true,
                service = "NOVA BankOS",
                version = "0.1.0-dev",
                device_id = principal.device_id,
                device_role = principal.device_role,
            }, "system.pong"
        end
        return { ok = false, error = "operation_not_enabled" }, "system.error"
    end,
    onError = function(sender, message)
        print("[NETWORK] " .. tostring(sender) .. ": " .. tostring(message))
    end,
})

print("NOVA BANKOS — DIAGNOSTIC SERVER")
print("Installation: " .. config.installation_id)
print("Database: " .. (config.database_path or "/data/bankos.journal"))
print("Network: bankos_secure_v1")
print("Application mode: ping only; financial operations disabled")
print("Opening Rednet modems...")
local served, serveError = transport:serve()
if not served then
    stop("Rednet server stopped: " .. tostring(serveError))
end

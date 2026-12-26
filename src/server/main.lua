-- Central NOVA BankOS server.
-- Device sessions alone cannot perform financial operations; a separate user login is required.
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
if not privateHex then stop(keyError); return end
local ProtocolModule = dofile("/lib/network_protocol.lua")
local privateKey = ProtocolModule.decodeHex(privateHex, 32)
if not privateKey then stop("Invalid server private key encoding."); return end

local Database = dofile("/lib/database.lua")
local database, databaseError = Database.open({
    crypto = Crypto,
    path = config.database_path or "/data/bankos.journal",
})
if not database then stop("BankOS database unavailable: " .. tostring(databaseError)); return end
local readOnly, recoveryError = database:isReadOnly()
if readOnly then stop("BankOS database is read-only: " .. tostring(recoveryError)); return end

if database:get("auth_meta", "global") == nil then
    stop("User authentication is not initialized. Run lua src/server/initialize_auth.lua once.")
    return
end

local DeviceRegistry = dofile("/lib/device_registry.lua")
local deviceRegistry = DeviceRegistry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
    authorize = function() return false, "network server does not authorize registry changes" end,
})

local Protocol = ProtocolModule
local sessionServer = Protocol.newServer({
    crypto = Crypto,
    canonicalJSON = database.canonicalJSON,
    database = database,
    deviceRegistry = deviceRegistry,
    installationId = config.installation_id,
    serverPrivateKey = privateKey,
    sessionTTL = config.session_ttl_ms or 300000,
    maxSessions = config.max_sessions or 128,
})

local Auth = dofile("/lib/auth_service.lua")
local authService = Auth.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
    sessionTTL = config.user_session_ttl_ms or 300000,
    maxSessions = config.user_max_sessions or 128,
    maxPendingChallenges = config.auth_max_pending_challenges or 256,
})

local Ledger = dofile("/lib/ledger.lua")
local ledger = Ledger.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
})
local Authorization = dofile("/lib/authorization.lua")
local authorization = Authorization.new({
    database = database,
    authService = authService,
})
local RateLimiter = dofile("/lib/rate_limiter.lua")
local rateLimiter = RateLimiter.new({
    windowMs = config.bank_rate_window_ms or 10000,
    maxPerWindow = config.bank_requests_per_window or 20,
    maxBuckets = config.bank_rate_buckets or 1024,
})
local authRateLimiter = RateLimiter.new({
    windowMs = config.auth_rate_window_ms or 60000,
    maxPerWindow = config.auth_requests_per_window or 10,
    maxBuckets = config.auth_rate_buckets or 1024,
})
local BankService = dofile("/lib/bank_service.lua")
local bankService = BankService.new({
    ledger = ledger,
    authorize = function(principal, permission, request)
        return authorization:authorize(principal, permission, request)
    end,
    rateLimit = function(principal, permission)
        return rateLimiter:allow(principal, permission)
    end,
})

local function errorResponse(code, detail)
    return { ok = false, error = code, detail = tostring(detail or "") }, "system.error"
end

local RednetServer = dofile("/lib/rednet_server.lua")
local transport = RednetServer.new({
    sessionServer = sessionServer,
    maxWireBytes = config.max_wire_bytes or 140000,
    maxHelloBytes = config.max_hello_bytes or 4096,
    rateWindowMs = config.rate_window_ms or 10000,
    maxMessagesPerWindow = config.max_messages_per_sender or 30,
    handler = function(request, devicePrincipal)
        local messageType = devicePrincipal.message_type
        if messageType == "system.ping" then
            if next(request) ~= nil then
                return errorResponse("ping_payload_must_be_empty")
            end
            return {
                ok = true,
                service = "NOVA BankOS",
                version = "0.1.0-dev",
                device_id = devicePrincipal.device_id,
                device_role = devicePrincipal.device_role,
            }, "system.pong"
        end

        if messageType == "auth.begin" then
            for key in pairs(request) do
                if key ~= "user_id" then return errorResponse("invalid_auth_begin_request") end
            end
            local rateUserId = "invalid"
            if type(request.user_id) == "string" and #request.user_id <= 48
                and request.user_id:match("^[%w_%-]+$") then
                rateUserId = request.user_id
            end
            local authAllowed, authRateError = authRateLimiter:allow({
                user_id = rateUserId,
                device_id = devicePrincipal.device_id,
            }, "auth")
            if not authAllowed then return errorResponse("authentication_rate_limited", authRateError) end
            local challenge, authError = authService:begin(devicePrincipal, request)
            if not challenge then return errorResponse("authentication_rejected", authError) end
            return { ok = true, challenge = challenge }, "auth.challenge"
        elseif messageType == "auth.proof" then
            for key in pairs(request) do
                if key ~= "challenge_id" and key ~= "proof" then
                    return errorResponse("invalid_auth_proof_request")
                end
            end
            local pending = database:get("auth_challenges", devicePrincipal.session_id)
            local rateUserId = "invalid"
            if type(pending) == "table" and type(pending.user_id) == "string"
                and #pending.user_id <= 48 and pending.user_id:match("^[%w_%-]+$") then
                rateUserId = pending.user_id
            end
            local authAllowed, authRateError = authRateLimiter:allow({
                user_id = rateUserId,
                device_id = devicePrincipal.device_id,
            }, "auth")
            if not authAllowed then return errorResponse("authentication_rate_limited", authRateError) end
            local result, authError = authService:finish(devicePrincipal, request)
            if not result then return errorResponse("authentication_rejected", authError) end
            return { ok = true, result = result }, "auth.result"
        elseif messageType == "auth.logout" then
            if next(request) ~= nil then return errorResponse("invalid_logout_request") end
            local ok, logoutError = authService:logout(devicePrincipal)
            if not ok then return errorResponse("logout_failed", logoutError) end
            return { ok = true }, "auth.logged_out"
        end

        local userPrincipal, principalError = authService:principal(devicePrincipal)
        if not userPrincipal then return errorResponse("login_required", principalError) end
        if messageType ~= request.type then
            return errorResponse("message_type_mismatch")
        end

        local result, serviceError = bankService:handle(userPrincipal, request)
        if not result then return errorResponse("operation_denied", serviceError) end
        return { ok = true, data = result }, "bank.response"
    end,
    onError = function(sender, message)
        print("[NETWORK] " .. tostring(sender) .. ": " .. tostring(message))
    end,
})

print("NOVA BANKOS — CENTRAL SERVER")
print("Installation: " .. config.installation_id)
print("Database: " .. (config.database_path or "/data/bankos.journal"))
print("Network: bankos_secure_v1")
print("User authentication: SCRAM-style challenge-response")
print("Banking operations: account ownership and role authorization enabled")
print("Opening Rednet modems...")
local served, serveError = transport:serve()
if not served then stop("Rednet server stopped: " .. tostring(serveError)) end

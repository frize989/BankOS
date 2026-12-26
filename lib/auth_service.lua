-- NOVA customer/banker authentication service.
-- SCRAM-style challenge-response; plaintext passwords never enter server storage.
local Auth = {}
Auth.__index = Auth
Auth.PROTOCOL = "NOVA-AUTH-SCRAM-SHA256-V1"

local MAX_COUNTER = 9007199254740991
local CHALLENGE_TTL = 30000
local SESSION_TTL = 300000
local MAX_FAILURES = 5
local LOCKOUT_MS = 300000
local DEFAULT_MAX_SESSIONS = 128
local DEFAULT_MAX_PENDING_CHALLENGES = 256

local function fromHex(value, bytes)
    if type(value) ~= "string" or #value ~= bytes * 2 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end
local function toHex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end
local function validId(value, limit)
    return type(value) == "string" and #value >= 3 and #value <= limit
        and value:match("^[%w_%-]+$") ~= nil
end
local function constantTimeEqual(left, right)
    if type(left) ~= "string" or type(right) ~= "string" or #left ~= #right then return false end
    local difference = 0
    for index = 1, #left do
        difference = bit32.bor(difference, bit32.bxor(left:byte(index), right:byte(index)))
    end
    return difference == 0
end
local function xorBytes(left, right)
    if type(left) ~= "string" or type(right) ~= "string" or #left ~= #right then return nil end
    local output = {}
    for index = 1, #left do
        output[index] = string.char(bit32.bxor(left:byte(index), right:byte(index)))
    end
    return table.concat(output)
end
local function deviceCanUseRole(deviceRole, userRole)
    if userRole == "customer" then return deviceRole == "atm" or deviceRole == "shop" end
    if userRole == "banker" then return deviceRole == "banker" end
    if userRole == "merchant" then return deviceRole == "shop" end
    return false
end

function Auth.initialize(database)
    assert(type(database) == "table" and type(database.get) == "function"
        and type(database.commit) == "function", "database required")
    if database:get("auth_meta", "global") ~= nil then
        return nil, "authentication state already exists"
    end
    local committed, commitError = database:commit({
        { op = "put", table = "auth_meta", key = "global", value = { challenge_counter = 0 } },
    }, { type = "auth_initialize" })
    if not committed then return nil, commitError end
    return true
end

function Auth.new(options)
    options = options or {}
    assert(type(options.database) == "table" and type(options.database.get) == "function"
        and type(options.database.commit) == "function"
        and type(options.database.canonicalJSON) == "function", "database with canonical JSON required")
    assert(type(options.crypto) == "table" and options.crypto.isReady(), "ready crypto provider required")
    assert(type(options.installationId) == "string" and #options.installationId > 0, "installation ID required")
    local self = setmetatable({}, Auth)
    self.db = options.database
    self.crypto = options.crypto
    self.installationId = options.installationId
    self.clock = options.clock or function() return os.epoch("utc") end
    self.sessionTTL = options.sessionTTL or SESSION_TTL
    self.maxSessions = options.maxSessions or DEFAULT_MAX_SESSIONS
    self.maxPendingChallenges = options.maxPendingChallenges or DEFAULT_MAX_PENDING_CHALLENGES
    self.sessions = {}
    assert(self.sessionTTL >= 30000 and self.sessionTTL <= 900000, "auth session TTL must be 30 seconds..15 minutes")
    assert(self.maxSessions >= 1 and self.maxSessions <= 1024, "auth maxSessions must be 1..1024")
    assert(self.maxPendingChallenges >= 16 and self.maxPendingChallenges <= 2048,
        "maxPendingChallenges must be 16..2048")
    return self
end

function Auth:_pruneSessions()
    local now = self.clock()
    local count = 0
    for sessionId, session in pairs(self.sessions) do
        local user = self.db:get("users", session.user_id)
        if session.expires_at <= now or type(user) ~= "table" or user.status ~= "active"
            or user.auth_epoch ~= session.user_auth_epoch or user.role ~= session.role then
            self.sessions[sessionId] = nil
        else
            count = count + 1
        end
    end
    return count
end

function Auth:_pruneChallenges()
    local rows, scanError = self.db:scan("auth_challenges")
    if not rows then return nil, scanError end
    local now, active = self.clock(), 0
    local expired = {}
    for _, row in ipairs(rows) do
        local challenge = row.value
        if type(challenge) ~= "table" or type(challenge.expires_at) ~= "number"
            or challenge.expires_at < 0 then
            return nil, "authentication challenge table is malformed; maintenance required"
        end
        if challenge.expires_at <= now then
            expired[#expired + 1] = { op = "delete", table = "auth_challenges", key = row.key }
        else
            active = active + 1
        end
    end
    while #expired > 0 do
        local batch = {}
        for _ = 1, math.min(100, #expired) do
            batch[#batch + 1] = table.remove(expired)
        end
        local committed, commitError = self.db:commit(batch, { type = "auth_challenge_expiry_cleanup" })
        if not committed then return nil, commitError end
    end
    return active
end

function Auth:_audit(action, userId, device, detail)
    local sequence = self.db:integrity().sequence + 1
    return {
        op = "put",
        table = "audit_events",
        key = "auth-" .. tostring(userId) .. "-" .. tostring(sequence),
        value = {
            type = action, user_id = userId,
            actor = {
                user_id = userId,
                device_id = device and device.device_id or "unknown",
                session_id = device and device.session_id or "unknown",
            },
            detail = tostring(detail or ""),
            at = self.clock(),
        },
    }
end

function Auth:begin(device, request)
    local activeSessions = self:_pruneSessions()
    if activeSessions >= self.maxSessions then return nil, "user authentication session capacity reached" end
    local pendingChallenges, pruneError = self:_pruneChallenges()
    if pendingChallenges == nil then return nil, pruneError end
    if type(device) ~= "table" or type(device.device_id) ~= "string"
        or type(device.session_id) ~= "string" or type(device.device_role) ~= "string" then
        return nil, "authenticated device session required"
    end
    if type(request) ~= "table" or not validId(request.user_id, 48) then
        return nil, "invalid authentication request"
    end
    local previousChallenge = self.db:get("auth_challenges", device.session_id)
    if type(previousChallenge) == "table" and previousChallenge.expires_at > self.clock() then
        pendingChallenges = math.max(0, pendingChallenges - 1)
    end
    if pendingChallenges >= self.maxPendingChallenges then
        return nil, "pending authentication challenge capacity reached"
    end
    if self.sessions[device.session_id] then
        return nil, "already authenticated; log out before switching users"
    end
    local user = self.db:get("users", request.user_id)
    if type(user) ~= "table" or user.status ~= "active"
        or user.installation_id ~= self.installationId
        or not deviceCanUseRole(device.device_role, user.role) then
        return nil, "authentication rejected"
    end
    if user.locked_until ~= nil and (type(user.locked_until) ~= "number"
        or user.locked_until < 0 or user.locked_until % 1 ~= 0) then
        return nil, "user lockout state is malformed; administrator recovery required"
    end
    if type(user.locked_until) == "number" and user.locked_until > self.clock() then
        return nil, "authentication temporarily locked"
    end
    if type(user.auth_epoch) ~= "number" or user.auth_epoch < 1
        or user.auth_epoch % 1 ~= 0 or user.auth_epoch > MAX_COUNTER then
        return nil, "user authentication epoch is malformed; administrator recovery required"
    end
    if type(user.failed_attempts) ~= "number" or user.failed_attempts < 0
        or user.failed_attempts >= MAX_FAILURES or user.failed_attempts % 1 ~= 0 then
        return nil, "user authentication failure state is malformed; administrator recovery required"
    end
    if not fromHex(user.salt, 16) or not fromHex(user.stored_key, 32)
        or not fromHex(user.server_key, 32)
        or type(user.iterations) ~= "number" or user.iterations < 10000
        or user.iterations > 200000 or user.iterations % 1 ~= 0 then
        return nil, "credential record is malformed; administrator recovery required"
    end

    local meta = self.db:get("auth_meta", "global")
    if type(meta) ~= "table" or type(meta.challenge_counter) ~= "number"
        or meta.challenge_counter < 0 or meta.challenge_counter >= MAX_COUNTER
        or meta.challenge_counter % 1 ~= 0 then
        return nil, "authentication counter missing or malformed; maintenance required"
    end
    local counter = meta.challenge_counter + 1
    local expiresAt = self.clock() + CHALLENGE_TTL
    local base = {
        protocol = Auth.PROTOCOL,
        installation_id = self.installationId,
        user_id = user.user_id,
        device_id = device.device_id,
        network_session_id = device.session_id,
        user_role = user.role,
        challenge_counter = counter,
        expires_at = expiresAt,
    }
    local baseJson = self.db.canonicalJSON(base)
    local challengeId = toHex(self.crypto.sha256("NOVA-AUTH-CHALLENGE-ID-V1\0" .. baseJson))
    local authMessageObject = {
        protocol = Auth.PROTOCOL,
        installation_id = self.installationId,
        user_id = user.user_id,
        user_role = user.role,
        device_id = device.device_id,
        network_session_id = device.session_id,
        challenge_id = challengeId,
        challenge_counter = counter,
        expires_at = expiresAt,
        salt = user.salt,
        iterations = user.iterations,
    }
    local authMessage = self.db.canonicalJSON(authMessageObject)
    local challenge = {
        challenge_id = challengeId,
        user_id = user.user_id,
        device_id = device.device_id,
        device_role = device.device_role,
        network_session_id = device.session_id,
        user_auth_epoch = user.auth_epoch,
        user_role = user.role,
        expires_at = expiresAt,
        auth_message = authMessage,
    }
    local committed, commitError = self.db:commit({
        { op = "put", table = "auth_meta", key = "global", value = { challenge_counter = counter } },
        { op = "put", table = "auth_challenges", key = device.session_id, value = challenge },
        self:_audit("auth_challenge_issued", user.user_id, device, tostring(counter)),
    }, { type = "auth_challenge", user_id = user.user_id, device_id = device.device_id, counter = counter })
    if not committed then return nil, "cannot persist authentication challenge: " .. tostring(commitError) end

    return {
        protocol = Auth.PROTOCOL,
        challenge_id = challengeId,
        user_id = user.user_id,
        salt = user.salt,
        iterations = user.iterations,
        challenge_counter = counter,
        expires_at = expiresAt,
        auth_message = authMessage,
    }
end

function Auth:finish(device, request)
    self:_pruneSessions()
    if type(device) ~= "table" or type(device.device_id) ~= "string"
        or type(device.session_id) ~= "string" then
        return nil, "authenticated device session required"
    end
    if type(request) ~= "table" or type(request.challenge_id) ~= "string"
        or #request.challenge_id ~= 64 or request.challenge_id:find("[^%x]")
        or type(request.proof) ~= "string" then
        return nil, "invalid authentication proof"
    end
    local challenge = self.db:get("auth_challenges", device.session_id)
    if type(challenge) ~= "table" or challenge.challenge_id ~= request.challenge_id
        or challenge.device_id ~= device.device_id or challenge.device_role ~= device.device_role
        or challenge.network_session_id ~= device.session_id
        or type(challenge.auth_message) ~= "string" or #challenge.auth_message > 4096 then
        return nil, "authentication challenge is missing or does not match this device session"
    end
    local user = self.db:get("users", challenge.user_id)
    if type(user) ~= "table" or user.status ~= "active"
        or user.installation_id ~= self.installationId
        or type(user.auth_epoch) ~= "number" or user.auth_epoch < 1
        or user.auth_epoch % 1 ~= 0 or user.auth_epoch ~= challenge.user_auth_epoch
        or user.role ~= challenge.user_role
        or type(user.failed_attempts) ~= "number" or user.failed_attempts < 0
        or user.failed_attempts >= MAX_FAILURES or user.failed_attempts % 1 ~= 0 then
        return nil, "authentication credential changed; start again"
    end
    if type(challenge.expires_at) ~= "number" or challenge.expires_at < 0
        or challenge.expires_at % 1 ~= 0 then
        return nil, "authentication challenge expiry is malformed; maintenance required"
    end
    if challenge.expires_at <= self.clock() then
        local deleted, deleteError = self.db:commit({
            { op = "delete", table = "auth_challenges", key = device.session_id },
        }, { type = "auth_challenge_expired", user_id = user.user_id })
        if not deleted then return nil, deleteError end
        return nil, "authentication challenge expired"
    end
    if type(user.locked_until) ~= "number" or user.locked_until < 0
        or user.locked_until % 1 ~= 0 then
        return nil, "user lockout state is malformed; administrator recovery required"
    end
    if user.locked_until > self.clock() then
        local deleted, deleteError = self.db:commit({
            { op = "delete", table = "auth_challenges", key = device.session_id },
        }, { type = "auth_challenge_locked", user_id = user.user_id })
        if not deleted then return nil, deleteError end
        return nil, "authentication temporarily locked"
    end
    local suppliedProof = fromHex(request.proof, 32)
    if not suppliedProof then return nil, "authentication proof encoding rejected" end
    local storedKey = fromHex(user.stored_key, 32)
    local serverKey = fromHex(user.server_key, 32)
    if not storedKey or not serverKey then
        return nil, "credential verifier is malformed; administrator recovery required"
    end
    local signature = self.crypto.hmacSha256(storedKey,
        "NOVA-AUTH-CLIENT-SIGNATURE-V1\0" .. challenge.auth_message)
    local clientKey = xorBytes(suppliedProof, signature)
    local calculatedStoredKey = self.crypto.sha256(clientKey or "")
    local valid = clientKey ~= nil and constantTimeEqual(calculatedStoredKey, storedKey)

    if not valid then
        local failures = (type(user.failed_attempts) == "number" and user.failed_attempts or 0) + 1
        user.failed_attempts = failures
        if failures >= MAX_FAILURES then
            user.failed_attempts = 0
            user.locked_until = self.clock() + LOCKOUT_MS
        end
        local committed, commitError = self.db:commit({
            { op = "delete", table = "auth_challenges", key = device.session_id },
            { op = "put", table = "users", key = user.user_id, value = user },
            self:_audit("auth_failed", user.user_id, device, tostring(failures)),
        }, { type = "auth_failed", user_id = user.user_id, device_id = device.device_id })
        if not committed then return nil, "authentication failure could not be recorded: " .. tostring(commitError) end
        return nil, "authentication rejected"
    end

    local activeSessions = self:_pruneSessions()
    if activeSessions >= self.maxSessions then
        local deleted, deleteError = self.db:commit({
            { op = "delete", table = "auth_challenges", key = device.session_id },
            self:_audit("auth_session_capacity_rejected", user.user_id, device, "session limit reached"),
        }, { type = "auth_session_capacity_rejected", user_id = user.user_id })
        if not deleted then return nil, deleteError end
        return nil, "user authentication session capacity reached"
    end

    user.failed_attempts = 0
    user.locked_until = 0
    user.last_login_at = self.clock()
    local committed, commitError = self.db:commit({
        { op = "delete", table = "auth_challenges", key = device.session_id },
        { op = "put", table = "users", key = user.user_id, value = user },
        self:_audit("auth_succeeded", user.user_id, device, user.role),
    }, { type = "auth_succeeded", user_id = user.user_id, device_id = device.device_id })
    if not committed then return nil, "authentication success could not be recorded: " .. tostring(commitError) end

    local serverProof = self.crypto.hmacSha256(serverKey,
        "NOVA-AUTH-SERVER-SIGNATURE-V1\0" .. challenge.auth_message)
    local authSession = {
        user_id = user.user_id,
        role = user.role,
        device_id = device.device_id,
        device_role = device.device_role,
        network_session_id = device.session_id,
        user_auth_epoch = user.auth_epoch,
        expires_at = math.min(self.clock() + self.sessionTTL, self.clock() + 300000),
    }
    self.sessions[device.session_id] = authSession
    return {
        ok = true,
        user_id = user.user_id,
        role = user.role,
        display_name = user.display_name,
        expires_at = authSession.expires_at,
        server_proof = toHex(serverProof),
    }
end

function Auth:principal(device)
    self:_pruneSessions()
    if type(device) ~= "table" or type(device.device_id) ~= "string"
        or type(device.session_id) ~= "string" then
        return nil, "authenticated device session required"
    end
    local session = self.sessions[device.session_id]
    if not session or session.device_id ~= device.device_id
        or session.device_role ~= device.device_role
        or session.expires_at <= self.clock() then
        self.sessions[device.session_id] = nil
        return nil, "user authentication required or expired"
    end
    local user = self.db:get("users", session.user_id)
    if type(user) ~= "table" or user.status ~= "active"
        or user.installation_id ~= self.installationId
        or user.auth_epoch ~= session.user_auth_epoch
        or user.role ~= session.role
        or not deviceCanUseRole(device.device_role, user.role) then
        self.sessions[device.session_id] = nil
        return nil, "user credential is disabled or changed"
    end
    return {
        user_id = session.user_id,
        role = session.role,
        device_id = device.device_id,
        session_id = device.session_id,
        device_role = device.device_role,
        display_name = user.display_name,
    }
end

function Auth:validatePrincipal(principal)
    self:_pruneSessions()
    if type(principal) ~= "table" or type(principal.session_id) ~= "string"
        or type(principal.user_id) ~= "string" or type(principal.device_id) ~= "string"
        or type(principal.role) ~= "string" then
        return nil, "authenticated user principal required"
    end
    local session = self.sessions[principal.session_id]
    if not session or session.user_id ~= principal.user_id
        or session.device_id ~= principal.device_id or session.role ~= principal.role
        or session.device_role ~= principal.device_role
        or session.expires_at <= self.clock() then
        self.sessions[principal.session_id] = nil
        return nil, "user authentication session is missing, expired, or mismatched"
    end
    local user = self.db:get("users", session.user_id)
    if type(user) ~= "table" or user.status ~= "active"
        or user.installation_id ~= self.installationId
        or user.auth_epoch ~= session.user_auth_epoch
        or user.role ~= session.role then
        self.sessions[principal.session_id] = nil
        return nil, "user account is disabled or its credentials changed"
    end
    return true
end

function Auth:logout(device)
    if type(device) ~= "table" or type(device.session_id) ~= "string"
        or type(device.device_id) ~= "string" then return false end
    local session = self.sessions[device.session_id]
    if session and (session.device_id ~= device.device_id or session.device_role ~= device.device_role) then
        return nil, "user session does not belong to this device"
    end
    self.sessions[device.session_id] = nil
    local operations = {
        { op = "delete", table = "auth_challenges", key = device.session_id },
    }
    if session then
        operations[#operations + 1] = {
            op = "put",
            table = "audit_events",
            key = "auth-logout-" .. session.user_id .. "-" .. tostring(self.db:integrity().sequence + 1),
            value = {
                type = "auth_logout", user_id = session.user_id,
                device_id = device.device_id, at = self.clock(),
            },
        }
    end
    local committed, commitError = self.db:commit(operations, { type = "auth_logout" })
    if not committed then return nil, commitError end
    return true
end

return Auth

-- NOVA Bank user registry. Credentials are verifier material, never plaintext passwords.
local Registry = {}
Registry.__index = Registry

local roles = { customer = true, banker = true, merchant = true }
local function validId(value, limit)
    return type(value) == "string" and #value >= 3 and #value <= limit
        and value:match("^[%w_%-]+$") ~= nil
end
local function fromHex(value, bytes)
    if type(value) ~= "string" or #value ~= bytes * 2 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end
local function toHex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

function Registry.new(options)
    options = options or {}
    assert(type(options.database) == "table", "database required")
    assert(type(options.crypto) == "table", "crypto adapter required")
    assert(type(options.installationId) == "string", "installationId required")
    local self = setmetatable({}, Registry)
    self.db = options.database
    self.crypto = options.crypto
    self.installationId = options.installationId
    self.clock = options.clock or function() return os.epoch("utc") end
    return self
end

function Registry:_audit(action, userId, actor, detail)
    local integrity = self.db:integrity()
    local sequence = integrity.sequence + 1
    return {
        op = "put",
        table = "audit_events",
        key = "user-" .. userId .. "-" .. tostring(sequence),
        value = {
            type = action,
            user_id = userId,
            actor = {
                user_id = actor and actor.admin_id or "local_import",
                device_id = actor and actor.device_id or "local",
                session_id = actor and actor.command_id or "local",
            },
            detail = tostring(detail or ""),
            at = self.clock(),
        },
    }
end

function Registry:submitCredential(record)
    if type(record) ~= "table" then return nil, "invalid user credential record" end
    if not validId(record.user_id, 48) then return nil, "user_id must be 3..48 safe characters" end
    if type(record.display_name) ~= "string" or #record.display_name < 1
        or #record.display_name > 64 or record.display_name:find("[%z\r\n]") then
        return nil, "invalid display_name"
    end
    if not roles[record.requested_role] then return nil, "unsupported requested role" end
    if not fromHex(record.salt, 16) or not fromHex(record.stored_key, 32)
        or not fromHex(record.server_key, 32) then
        return nil, "credential salt or verifier encoding is invalid"
    end
    if type(record.iterations) ~= "number" or record.iterations % 1 ~= 0
        or record.iterations < 10000 or record.iterations > 200000 then
        return nil, "PBKDF2 iterations must be between 10000 and 200000"
    end

    local existing = self.db:get("users", record.user_id)
    if existing then return nil, "user ID already exists" end
    local user = {
        user_id = record.user_id,
        display_name = record.display_name,
        installation_id = self.installationId,
        requested_role = record.requested_role,
        role = nil,
        salt = record.salt:lower(),
        iterations = record.iterations,
        stored_key = record.stored_key:lower(),
        server_key = record.server_key:lower(),
        status = "pending",
        auth_epoch = 0,
        failed_attempts = 0,
        locked_until = 0,
        submitted_at = self.clock(),
    }
    local committed, commitError = self.db:commit({
        { op = "put", table = "users", key = record.user_id, value = user },
        self:_audit("user_credential_submitted", record.user_id, nil, record.requested_role),
    }, {
        type = "user_credential_submitted",
        user_id = record.user_id,
        requested_role = record.requested_role,
    })
    if not committed then return nil, commitError end
    return { user_id = record.user_id, status = "pending", requested_role = record.requested_role }
end

function Registry:approve(userId, assignedRole, actor)
    if type(actor) ~= "table" or actor.primary ~= true or type(actor.admin_id) ~= "string" then
        return nil, "only the primary NOVA ADMIN may approve a user credential"
    end
    if not validId(userId, 48) or not roles[assignedRole] then
        return nil, "invalid user ID or assigned role"
    end
    local user = self.db:get("users", userId)
    if not user then return nil, "unknown user" end
    if user.status ~= "pending" then return nil, "user is not pending approval" end
    if user.requested_role ~= assignedRole then return nil, "assigned role must match the requested role" end
    user.status = "active"
    user.role = assignedRole
    user.auth_epoch = 1
    user.approved_by = actor.admin_id
    user.approved_at = self.clock()
    local committed, commitError = self.db:commit({
        { op = "put", table = "users", key = userId, value = user },
        self:_audit("user_credential_approved", userId, actor, assignedRole),
    }, {
        type = "user_credential_approved",
        user_id = userId,
        assigned_role = assignedRole,
    })
    if not committed then return nil, commitError end
    return { user_id = userId, status = "active", role = assignedRole }
end

function Registry:setStatus(userId, status, actor, reason)
    local permissions = { disabled = "user.disable", active = "user.enable", revoked = "user.revoke" }
    if not permissions[status] then return nil, "invalid user status" end
    if type(actor) ~= "table" or actor.primary ~= true or type(actor.admin_id) ~= "string" then
        return nil, "only the primary NOVA ADMIN may change user status"
    end
    if not validId(userId, 48) then return nil, "invalid user ID" end
    local user = self.db:get("users", userId)
    if not user then return nil, "unknown user" end
    if user.status == "revoked" then return nil, "revoked users cannot be reactivated" end
    if status == "disabled" and user.status ~= "active" then return nil, "only active users can be disabled" end
    if status == "active" and user.status ~= "disabled" then return nil, "only disabled users can be re-enabled" end
    if status == "revoked" and user.status ~= "active" and user.status ~= "disabled" then
        return nil, "only active or disabled users can be revoked"
    end
    if type(user.auth_epoch) ~= "number" or user.auth_epoch < 0
        or user.auth_epoch % 1 ~= 0 or user.auth_epoch >= 9007199254740991 then
        return nil, "user authentication epoch is invalid; recovery required"
    end
    user.auth_epoch = user.auth_epoch + 1
    user.status = status
    user.status_changed_at = self.clock()
    user.status_changed_by = actor.admin_id
    user.status_reason = tostring(reason or ""):sub(1, 160)
    local committed, commitError = self.db:commit({
        { op = "put", table = "users", key = userId, value = user },
        self:_audit("user_" .. status, userId, actor, user.status_reason),
    }, { type = "user_status", user_id = userId, status = status })
    if not committed then return nil, commitError end
    return { user_id = userId, status = status }
end

function Registry:get(userId)
    return self.db:get("users", userId)
end

function Registry:listPending()
    local rows, err = self.db:scan("users")
    if not rows then return nil, err end
    local pending = {}
    for _, row in ipairs(rows) do
        if row.value.status == "pending" then pending[#pending + 1] = row.value end
    end
    return pending
end

return Registry

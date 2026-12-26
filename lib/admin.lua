-- NOVA ADMIN signed-command verifier and deny-by-default authorization.
-- This module verifies commands; it does not create signatures or private keys.
local Admin = {}
Admin.__index = Admin

local function readAll(path)
    local h = fs.open(path, "r")
    if not h then return nil end
    local data = h.readAll()
    h.close()
    return data
end

local function writeAll(path, data)
    local parent = fs.getDir(path)
    if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
    local h = fs.open(path, "w")
    if not h then return nil, "cannot write admin state" end
    h.write(data)
    h.close()
    return true
end

local function decode(data)
    local ok, result = pcall(textutils.unserializeJSON, data or "")
    if not ok or type(result) ~= "table" then return nil end
    return result
end

local function fromHex(value, bytes)
    if type(value) ~= "string" or #value ~= bytes * 2 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function clean(value, maxLength)
    return type(value) == "string" and #value > 0 and #value <= maxLength
        and not value:find("[\r\n\0]")
end

local operationPolicy = {
    ["process.list"] = { destructive = false },
    ["process.status"] = { destructive = false },
    ["process.stop"] = { destructive = true },
    ["process.force_stop"] = { destructive = true },
    ["process.restart"] = { destructive = true },
    ["device.enroll.approve"] = { destructive = false, primary_only = true },
    ["device.disable"] = { destructive = true },
    ["device.enable"] = { destructive = false },
    ["device.revoke"] = { destructive = true },
    ["user.enroll.approve"] = { destructive = false, primary_only = true },
    ["user.disable"] = { destructive = true, primary_only = true },
    ["user.enable"] = { destructive = false, primary_only = true },
    ["user.revoke"] = { destructive = true, primary_only = true },
    ["session.terminate"] = { destructive = true },
    ["system.shutdown"] = { destructive = true, primary_only = true },
    ["system.reboot"] = { destructive = true, primary_only = true },
    ["admin.credential.grant"] = { destructive = true, primary_only = true },
    ["admin.credential.revoke"] = { destructive = true, primary_only = true },
}

local function canonical(command)
    local fields = {
        "NOVA-ADMIN-COMMAND-V1",
        command.installation_id,
        command.admin_id,
        command.command_id,
        tostring(command.issued_at),
        tostring(command.expires_at),
        command.operation,
        command.target,
        command.params_json or "{}",
        command.confirmation or "",
    }
    for _, field in ipairs(fields) do
        if not clean(field, 8192) and field ~= "" then return nil, "invalid canonical field" end
    end
    return table.concat(fields, "\n")
end

function Admin.new(options)
    options = options or {}
    assert(type(options.crypto) == "table", "crypto adapter required")
    assert(type(options.installationId) == "string", "installationId required")
    local self = setmetatable({}, Admin)
    self.crypto = options.crypto
    self.installationId = options.installationId
    self.registryPath = options.registryPath or "/data/admin_registry.json"
    self.replayPath = options.replayPath or "/data/admin_replay.json"
    self.auditPath = options.auditPath or "/data/admin_audit.jsonl"
    self.clock = options.clock or function() return os.epoch("utc") end
    self.maxLifetimeMs = options.maxLifetimeMs or 60000
    self.maxClockSkewMs = options.maxClockSkewMs or 15000
    self.maxReplayEntries = options.maxReplayEntries or 4096
    self.verifyConfirmation = options.verifyConfirmation
    return self
end

function Admin:_audit(event)
    local ok, err = pcall(function()
        local h = fs.open(self.auditPath, "a")
        if not h then error("cannot open admin audit log") end
        h.writeLine(textutils.serializeJSON(event))
        h.close()
    end)
    if not ok then return nil, tostring(err) end
    return true
end

function Admin:_loadReplay()
    if not fs.exists(self.replayPath) then return { ids = {} } end
    local state = decode(readAll(self.replayPath))
    if not state or type(state.ids) ~= "table" then return nil, "replay database is corrupt" end
    return state
end

function Admin:_saveReplay(state)
    return writeAll(self.replayPath, textutils.serializeJSON(state))
end

function Admin:authorize(command)
    if type(command) ~= "table" then return nil, "invalid command envelope" end
    if command.installation_id ~= self.installationId then return nil, "wrong installation" end
    local targetValid = type(command.target) == "string" and #command.target <= 128
        and not command.target:find("[\r\n\0]")
    if not clean(command.admin_id, 64) or not clean(command.command_id, 96)
        or not clean(command.operation, 64) or not targetValid then
        return nil, "invalid command identity or target"
    end
    if type(command.issued_at) ~= "number" or type(command.expires_at) ~= "number"
        or command.issued_at % 1 ~= 0 or command.expires_at % 1 ~= 0 then
        return nil, "invalid command timestamps"
    end
    local now = self.clock()
    if command.issued_at > now + self.maxClockSkewMs or command.expires_at < now
        or command.expires_at <= command.issued_at
        or command.expires_at - command.issued_at > self.maxLifetimeMs then
        return nil, "command expired or outside allowed time window"
    end
    if type(command.params_json) ~= "string" or #command.params_json > 8192 then
        return nil, "invalid command parameters"
    end
    if command.params_json:sub(1, 1) ~= "{" then return nil, "parameters must be a JSON object" end
    local params = decode(command.params_json)
    if not params then return nil, "parameters must be a JSON object" end
    local policy = operationPolicy[command.operation]
    if not policy then return nil, "unsupported administrative operation" end

    local registry = decode(readAll(self.registryPath))
    if not registry or type(registry.admins) ~= "table" then return nil, "administrator registry unavailable" end
    if registry.installation_id ~= self.installationId then
        return nil, "administrator registry belongs to another installation"
    end
    local credential = registry.admins[command.admin_id]
    if not credential or credential.revoked == true then return nil, "administrator credential is not active" end
    local publicKey = fromHex(credential.public_key, 32)
    local signature = fromHex(command.signature, 64)
    if not publicKey or not signature then return nil, "invalid signature encoding" end

    local payload, canonicalError = canonical(command)
    if not payload then return nil, canonicalError end
    local valid, verifyError = self.crypto.ed25519Verify(publicKey, payload, signature)
    if valid ~= true then return nil, "signature rejected: " .. tostring(verifyError or "invalid") end

    local permission = credential.permissions and credential.permissions[command.operation]
    if credential.primary ~= true and permission ~= true then
        return nil, "permission denied: " .. command.operation
    end
    if policy.primary_only and credential.primary ~= true then
        return nil, "operation requires the primary NOVA ADMIN identity"
    end
    if policy.destructive then
        if not clean(command.confirmation, 256) then return nil, "destructive command requires a confirmation token" end
        if type(self.verifyConfirmation) ~= "function" then
            return nil, "server confirmation verifier is not configured"
        end
        local confirmed, confirmationError = self.verifyConfirmation(command, params)
        if confirmed ~= true then return nil, "confirmation rejected: " .. tostring(confirmationError or "invalid token") end
    elseif command.confirmation ~= nil and command.confirmation ~= "" then
        return nil, "unexpected confirmation token on non-destructive command"
    end

    local replay, replayError = self:_loadReplay()
    if not replay then return nil, replayError end
    for _, used in ipairs(replay.ids) do
        if used == command.command_id then return nil, "replayed command" end
    end
    if #replay.ids >= self.maxReplayEntries then
        return nil, "replay database capacity reached; maintenance required"
    end

    -- Persist consumption before returning authorization. A crash may burn a
    -- command ID, but must never make an already accepted command reusable.
    replay.ids[#replay.ids + 1] = command.command_id
    local saved, saveError = self:_saveReplay(replay)
    if not saved then return nil, saveError end

    local logged, logError = self:_audit({
        at = now, admin_id = command.admin_id, command_id = command.command_id,
        operation = command.operation, target = command.target, result = "authorized",
    })
    if not logged then return nil, "audit failed; command not released: " .. tostring(logError) end
    return {
        admin_id = command.admin_id,
        primary = credential.primary == true,
        operation = command.operation,
        target = command.target,
        params = params,
        command_id = command.command_id,
    }
end

return Admin

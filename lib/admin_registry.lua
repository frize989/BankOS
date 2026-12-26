-- NOVA ADMIN public-key registry.
-- This module stores public keys only; private signing keys never enter BankOS.
local Registry = {}
Registry.__index = Registry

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
    local temp = path .. ".tmp"
    local h = fs.open(temp, "w")
    if not h then return nil, "cannot write temporary registry" end
    h.write(data)
    h.close()
    if fs.exists(path) then fs.delete(path) end
    fs.move(temp, path)
    return true
end

local function decode(data)
    local ok, value = pcall(textutils.unserializeJSON, data or "")
    if not ok or type(value) ~= "table" then return nil end
    return value
end

local function fromHex(value)
    if type(value) ~= "string" or #value ~= 64 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function toHex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function fingerprint(crypto, publicKey)
    return toHex(crypto.sha256(publicKey)):sub(1, 24)
end

function Registry.new(options)
    options = options or {}
    assert(type(options.crypto) == "table", "crypto adapter required")
    local self = setmetatable({}, Registry)
    self.crypto = options.crypto
    self.path = options.path or "/data/admin_registry.json"
    self.auditPath = options.auditPath or "/data/admin_registry_audit.jsonl"
    self.installationId = options.installationId or "unconfigured"
    self.clock = options.clock or function() return os.epoch("utc") end
    return self
end

function Registry:_audit(action, adminId, detail)
    local ok, err = pcall(function()
        local parent = fs.getDir(self.auditPath)
        if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
        local h = fs.open(self.auditPath, "a")
        if not h then error("cannot open registry audit log") end
        h.writeLine(textutils.serializeJSON({
            at = self.clock(), installation_id = self.installationId,
            action = action, admin_id = adminId, detail = tostring(detail or ""),
        }))
        h.close()
    end)
    if not ok then return nil, tostring(err) end
    return true
end

function Registry:_load()
    if not fs.exists(self.path) then return nil end
    local value = decode(readAll(self.path))
    if not value or type(value.admins) ~= "table" then return nil, "administrator registry is corrupt" end
    if value.installation_id ~= self.installationId then
        return nil, "administrator registry belongs to another installation"
    end
    return value
end

function Registry:status()
    local state, err = self:_load()
    if not state and err then return nil, err end
    if not state then return { initialized = false, administrators = 0 } end
    local count, primary = 0, false
    for _, credential in pairs(state.admins) do
        if credential.revoked ~= true then
            count = count + 1
            if credential.primary == true then primary = true end
        end
    end
    return { initialized = primary, administrators = count }
end

function Registry:bootstrapPrimary(publicKeyHex, ownerConfirmation)
    if ownerConfirmation ~= "INITIALIZE NOVA ADMIN ON THIS COMPUTER" then
        return nil, "local owner confirmation did not match"
    end
    local state, err = self:_load()
    if state then return nil, "administrator registry is already initialized" end
    if err then return nil, err end

    local publicKey = fromHex(publicKeyHex)
    if not publicKey then return nil, "public key must be 64 hexadecimal characters" end
    local cryptoOk, cryptoError = self.crypto.isReady()
    if not cryptoOk then return nil, cryptoError or "cryptography unavailable" end
    local id = "admin-" .. fingerprint(self.crypto, publicKey)
    local registry = {
        format = 1,
        installation_id = self.installationId,
        admins = {
            [id] = {
                public_key = toHex(publicKey),
                primary = true,
                revoked = false,
                created_at = self.clock(),
                permissions = {},
            },
        },
    }
    local saved, saveError = writeAll(self.path, textutils.serializeJSON(registry))
    if not saved then return nil, saveError end
    local logged, logError = self:_audit("primary_bootstrap", id, "public key fingerprint " .. fingerprint(self.crypto, publicKey))
    if not logged then return nil, "registry saved but audit failed: " .. tostring(logError) end
    return { admin_id = id, fingerprint = fingerprint(self.crypto, publicKey) }
end

function Registry:grant(actor, adminId, publicKeyHex, permissions)
    if type(actor) ~= "table" or actor.primary ~= true or type(actor.admin_id) ~= "string" then
        return nil, "only an authenticated primary NOVA ADMIN may grant administrators"
    end
    if type(adminId) ~= "string" or not adminId:match("^[%w_%-]+$") or #adminId > 64 then
        return nil, "invalid administrator ID"
    end
    local publicKey = fromHex(publicKeyHex)
    if not publicKey then return nil, "public key must be 64 hexadecimal characters" end
    if type(permissions) ~= "table" then return nil, "permissions must be a table" end
    local allowed = {
        ["process.list"] = true, ["process.status"] = true,
        ["process.stop"] = true, ["process.force_stop"] = true,
        ["process.restart"] = true, ["session.terminate"] = true,
        ["device.disable"] = true, ["device.enable"] = true, ["device.revoke"] = true,
    }
    local cleanPermissions = {}
    for permission, enabled in pairs(permissions) do
        if not allowed[permission] or enabled ~= true then return nil, "permission is not delegable: " .. tostring(permission) end
        cleanPermissions[permission] = true
    end
    local state, err = self:_load()
    if not state then return nil, err or "administrator registry is not initialized" end
    if state.admins[adminId] then return nil, "administrator ID already exists" end
    state.admins[adminId] = {
        public_key = toHex(publicKey), primary = false, revoked = false,
        created_at = self.clock(), permissions = cleanPermissions,
    }
    local saved, saveError = writeAll(self.path, textutils.serializeJSON(state))
    if not saved then return nil, saveError end
    local logged, logError = self:_audit("delegated_admin_granted", adminId)
    if not logged then return nil, "grant saved but audit failed: " .. tostring(logError) end
    return true
end

function Registry:revoke(actor, adminId, reason)
    if type(actor) ~= "table" or actor.primary ~= true or type(actor.admin_id) ~= "string" then
        return nil, "only an authenticated primary NOVA ADMIN may revoke administrators"
    end
    local state, err = self:_load()
    if not state then return nil, err or "administrator registry is not initialized" end
    local credential = state.admins[adminId]
    if not credential then return nil, "unknown administrator" end
    if credential.primary == true then return nil, "primary NOVA ADMIN requires the separate recovery ceremony" end
    if credential.revoked == true then return true, "already revoked" end
    credential.revoked = true
    credential.revoked_at = self.clock()
    credential.revoke_reason = tostring(reason or "revoked by primary administrator"):sub(1, 160)
    local saved, saveError = writeAll(self.path, textutils.serializeJSON(state))
    if not saved then return nil, saveError end
    local logged, logError = self:_audit("delegated_admin_revoked", adminId, credential.revoke_reason)
    if not logged then return nil, "revocation saved but audit failed: " .. tostring(logError) end
    return true
end

function Registry:handleCommand(operation, params, actor)
    if type(params) ~= "table" then return nil, "invalid administrator command parameters" end
    if operation == "admin.credential.grant" then
        return self:grant(actor, params.admin_id, params.public_key, params.permissions)
    elseif operation == "admin.credential.revoke" then
        return self:revoke(actor, params.admin_id, params.reason)
    end
    return nil, "unsupported administrator registry operation"
end

return Registry

-- NOVA Bank device enrollment and registry.
-- Enrollment proves possession of an offline-provisioned Ed25519 identity key.
-- It does NOT establish an authenticated network session by itself.
local DeviceRegistry = {}
DeviceRegistry.__index = DeviceRegistry

local roles = {
    atm = true, banker = true, shop = true,
    backup = true, monitoring = true,
}

local function clean(value, maxLength, allowEmpty)
    return type(value) == "string" and (allowEmpty or #value > 0)
        and #value <= maxLength and not value:find("[\r\n\0]")
end

local function fromHex(value, bytes)
    if type(value) ~= "string" or #value ~= bytes * 2 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function toHex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function fingerprint(crypto, publicKey)
    return toHex(crypto.sha256(publicKey)):sub(1, 24)
end

function DeviceRegistry.new(options)
    options = options or {}
    assert(type(options.database) == "table", "database required")
    assert(type(options.crypto) == "table", "crypto adapter required")
    assert(type(options.authorize) == "function", "server-side authorization callback required")
    local self = setmetatable({}, DeviceRegistry)
    self.db = options.database
    self.crypto = options.crypto
    self.installationId = options.installationId or "unconfigured"
    self.authorize = options.authorize
    self.clock = options.clock or function() return os.epoch("utc") end
    return self
end

function DeviceRegistry:_audit(action, deviceId, actor, detail)
    local sequence = self.db:integrity().sequence + 1
    local actorInfo = {
        user_id = actor and actor.user_id or "enrollment",
        device_id = actor and actor.device_id or "untrusted",
        session_id = actor and actor.session_id or "none",
    }
    return {
        op = "put", table = "audit_events",
        key = "device-" .. deviceId .. "-" .. tostring(sequence),
        value = {
            type = action, device_id = deviceId, actor = actorInfo,
            detail = tostring(detail or ""), at = self.clock(),
        },
    }
end

function DeviceRegistry:_require(actor, permission, target)
    if type(actor) ~= "table" or type(actor.user_id) ~= "string"
        or type(actor.device_id) ~= "string" or type(actor.session_id) ~= "string" then
        return nil, "authenticated administrator principal required"
    end
    local ok, allowed, reason = pcall(self.authorize, actor, permission, { device_id = target })
    if not ok then return nil, "authorization service error: " .. tostring(allowed) end
    if allowed ~= true then return nil, reason or "permission denied" end
    return true
end

function DeviceRegistry:submitEnrollment(request)
    if type(request) ~= "table" then return nil, "invalid enrollment request" end
    if request.installation_id ~= self.installationId then return nil, "wrong installation" end
    if not roles[request.requested_role] then return nil, "unsupported requested role" end
    if not clean(request.computer_id, 64, true)
        or not clean(request.software_version, 64)
        or not clean(request.provisioning_id, 96) then
        return nil, "invalid enrollment metadata"
    end
    local edPublic = fromHex(request.ed25519_public_key, 32)
    local xPublic = fromHex(request.x25519_public_key, 32)
    local signature = fromHex(request.signature, 64)
    if not edPublic or not xPublic or not signature then return nil, "invalid public key or signature encoding" end

    local proof = {
        protocol = "NOVA-DEVICE-ENROLL-V1",
        installation_id = request.installation_id,
        ed25519_public_key = request.ed25519_public_key:lower(),
        x25519_public_key = request.x25519_public_key:lower(),
        requested_role = request.requested_role,
        computer_id = request.computer_id,
        software_version = request.software_version,
        provisioning_id = request.provisioning_id,
    }
    local proofJson = self.db.canonicalJSON(proof)
    local verified, verifyError = self.crypto.ed25519Verify(edPublic, proofJson, signature)
    if verified ~= true then return nil, "enrollment proof rejected: " .. tostring(verifyError or "invalid signature") end

    local deviceId = "dev-" .. fingerprint(self.crypto, edPublic)
    if request.device_id ~= nil and request.device_id ~= deviceId then return nil, "device ID does not match public-key fingerprint" end
    local requestDigest = toHex(self.crypto.sha256(proofJson))
    local existing = self.db:get("devices", deviceId)
    if existing then
        if existing.enrollment_digest == requestDigest and existing.status == "pending" then
            return { device_id = deviceId, status = "pending", duplicate = true }
        end
        return nil, "device identity already exists with status " .. tostring(existing.status)
    end

    local record = {
        id = deviceId,
        installation_id = self.installationId,
        ed25519_public_key = proof.ed25519_public_key,
        x25519_public_key = proof.x25519_public_key,
        requested_role = proof.requested_role,
        assigned_role = nil,
        computer_id = proof.computer_id,
        software_version = proof.software_version,
        provisioning_id = proof.provisioning_id,
        enrollment_digest = requestDigest,
        status = "pending",
        submitted_at = self.clock(),
    }
    local committed, commitError = self.db:commit({
        { op = "put", table = "devices", key = deviceId, value = record },
        self:_audit("device_enrollment_submitted", deviceId, nil, proof.requested_role),
    }, { type = "device_enrollment", device_id = deviceId })
    if not committed then return nil, commitError end
    return { device_id = deviceId, status = "pending", duplicate = false }
end

function DeviceRegistry:approve(deviceId, assignedRole, actor)
    local allowed, reason = self:_require(actor, "device.enroll.approve", deviceId)
    if not allowed then return nil, reason end
    if not clean(deviceId, 32) or not roles[assignedRole] then return nil, "invalid device ID or assigned role" end
    local device = self.db:get("devices", deviceId)
    if not device then return nil, "unknown device" end
    if device.status ~= "pending" then return nil, "device is not pending approval" end
    if self.db:get("network_device_counters", deviceId) ~= nil then
        return nil, "network counter state already exists; manual recovery review required"
    end
    device.status = "active"
    device.auth_epoch = 1
    device.assigned_role = assignedRole
    device.approved_by = actor.user_id
    device.approved_at = self.clock()
    local committed, commitError = self.db:commit({
        { op = "put", table = "devices", key = deviceId, value = device },
        {
            op = "put", table = "network_device_counters", key = deviceId,
            value = { last_client_counter = 0, server_counter = 0 },
        },
        self:_audit("device_enrollment_approved", deviceId, actor, assignedRole),
    }, { type = "device_approved", device_id = deviceId, assigned_role = assignedRole })
    if not committed then return nil, commitError end
    return { device_id = deviceId, status = "active", assigned_role = assignedRole }
end

function DeviceRegistry:setStatus(deviceId, status, actor, reason)
    local permissionByStatus = { disabled = "device.disable", revoked = "device.revoke", active = "device.enable" }
    local permission = permissionByStatus[status]
    if not permission then return nil, "invalid device status transition" end
    local allowed, authError = self:_require(actor, permission, deviceId)
    if not allowed then return nil, authError end
    if not clean(deviceId, 32) then return nil, "invalid device ID" end
    local device = self.db:get("devices", deviceId)
    if not device then return nil, "unknown device" end
    if device.status == "revoked" then return nil, "revoked devices cannot be reactivated" end
    if status == "active" and device.status ~= "disabled" then return nil, "only disabled devices can be re-enabled" end
    if status == "disabled" and device.status ~= "active" then return nil, "only active devices can be disabled" end
    if status == "revoked" and device.status ~= "active" and device.status ~= "disabled" then
        return nil, "only registered devices can be revoked"
    end
    local currentEpoch = device.auth_epoch or 0
    if type(currentEpoch) ~= "number" or currentEpoch < 0
        or currentEpoch % 1 ~= 0 or currentEpoch >= 9007199254740991 then
        return nil, "device authentication epoch is invalid; manual recovery required"
    end
    device.auth_epoch = currentEpoch + 1
    device.status = status
    device.status_changed_at = self.clock()
    device.status_changed_by = actor.user_id
    device.status_reason = tostring(reason or ""):sub(1, 160)
    local committed, commitError = self.db:commit({
        { op = "put", table = "devices", key = deviceId, value = device },
        self:_audit("device_" .. status, deviceId, actor, device.status_reason),
    }, { type = "device_status", device_id = deviceId, status = status })
    if not committed then return nil, commitError end
    return { device_id = deviceId, status = status }
end

function DeviceRegistry:get(deviceId)
    return self.db:get("devices", deviceId)
end

function DeviceRegistry:listPending()
    local rows, err = self.db:scan("devices")
    if not rows then return nil, err end
    local pending = {}
    for _, row in ipairs(rows) do
        if row.value.status == "pending" then pending[#pending + 1] = row.value end
    end
    return pending
end

return DeviceRegistry

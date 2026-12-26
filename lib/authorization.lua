-- Server-side authorization policy for NOVA Bank user sessions.
-- The caller must pass a principal returned by Auth:principal for the current network frame.
local Authorization = {}
Authorization.__index = Authorization

local rolePermissions = {
    customer = {
        ["account.read"] = true,
        ["account.list"] = true,
        ["transaction.read"] = true,
        ["transaction.transfer"] = true,
    },
    banker = {
        ["account.open"] = true,
        ["account.read"] = true,
        ["account.list"] = true,
        ["transaction.read"] = true,
    },
    merchant = {},
}

local function validId(value, maximum)
    return type(value) == "string" and #value > 0 and #value <= maximum
        and value:match("^[%w_%-]+$") ~= nil
end

function Authorization.new(options)
    options = options or {}
    assert(type(options.database) == "table" and type(options.database.get) == "function",
        "database required")
    assert(type(options.authService) == "table"
        and type(options.authService.validatePrincipal) == "function",
        "authentication service required")
    local self = setmetatable({}, Authorization)
    self.db = options.database
    self.auth = options.authService
    return self
end

function Authorization:authorize(principal, permission, request)
    local valid, sessionError = self.auth:validatePrincipal(principal)
    if not valid then return false, sessionError end
    if type(request) ~= "table" or type(permission) ~= "string" then
        return false, "invalid authorization request"
    end
    local permissions = rolePermissions[principal.role]
    if not permissions or permissions[permission] ~= true then
        return false, "role does not grant " .. tostring(permission)
    end

    if permission == "account.list" then
        return principal.role == "customer" or principal.role == "banker",
            "role cannot list accounts"
    end

    if permission == "account.read" or permission == "transaction.read" then
        local accountId = request.account_id
        if not validId(accountId, 48) then return false, "valid account_id required" end
        local account = self.db:get("accounts", accountId)
        if not account or account.status ~= "active"
            or (principal.role == "customer" and account.owner_id ~= principal.user_id) then
            return false, "account is unavailable"
        end
        local owner = self.db:get("users", account.owner_id)
        if type(owner) ~= "table" or owner.status ~= "active"
            or owner.role ~= "customer" or owner.installation_id ~= self.auth.installationId then
            return false, "account is unavailable"
        end
        return true
    end

    if permission == "transaction.transfer" then
        if principal.role ~= "customer" then return false, "customer session required" end
        if not validId(request.from_account, 48) or not validId(request.to_account, 48) then
            return false, "valid source and destination account IDs required"
        end
        local source = self.db:get("accounts", request.from_account)
        if not source or source.status ~= "active" or source.owner_id ~= principal.user_id then
            return false, "source account access denied"
        end
        local destination = self.db:get("accounts", request.to_account)
        if not destination or destination.status ~= "active" then
            return false, "destination account is unavailable"
        end
        local destinationOwner = self.db:get("users", destination.owner_id)
        if type(destinationOwner) ~= "table" or destinationOwner.status ~= "active"
            or destinationOwner.role ~= "customer"
            or destinationOwner.installation_id ~= self.auth.installationId then
            return false, "destination account is unavailable"
        end
        return true
    end

    if permission == "account.open" then
        if principal.role ~= "banker" then return false, "banker session required" end
        if not validId(request.account_id, 48) or not validId(request.owner_id, 48) then
            return false, "valid account_id and owner_id required"
        end
        local owner = self.db:get("users", request.owner_id)
        if not owner or owner.status ~= "active" or owner.role ~= "customer"
            or owner.installation_id ~= self.auth.installationId then
            return false, "account owner must be an active customer in this installation"
        end
        if request.currency ~= nil and request.currency ~= "MARK" then
            return false, "only MARK accounts are enabled"
        end
        return true
    end

    return false, "permission has no authorization policy"
end

return Authorization

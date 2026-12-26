-- Central NOVA Bank service boundary.
-- principal MUST be created by a trusted authenticated-session layer, never copied
-- from fields in a Rednet request. Every operation is permission checked here.
local BankService = {}
BankService.__index = BankService

local function validRequestId(value)
    return type(value) == "string" and #value >= 8 and #value <= 96
        and value:match("^[%w_%-]+$") ~= nil
end

local function onlyFields(request, allowed)
    for key in pairs(request) do
        if type(key) ~= "string" or not allowed[key] then
            return false, "unexpected request field: " .. tostring(key)
        end
    end
    return true
end

function BankService.new(options)
    options = options or {}
    assert(type(options.ledger) == "table", "ledger required")
    assert(type(options.authorize) == "function", "server-side authorize callback required")
    local self = setmetatable({}, BankService)
    self.ledger = options.ledger
    self.authorize = options.authorize
    self.rateLimit = options.rateLimit
    return self
end

function BankService:_authorize(principal, permission, request)
    if type(principal) ~= "table" or type(principal.user_id) ~= "string"
        or type(principal.device_id) ~= "string" or type(principal.session_id) ~= "string" then
        return nil, "authenticated principal required"
    end
    if self.rateLimit then
        local rateOk, allowed, reason = pcall(self.rateLimit, principal, permission)
        if not rateOk then return nil, "rate limiter error: " .. tostring(allowed) end
        if allowed ~= true then return nil, reason or "rate limit exceeded" end
    end
    local ok, allowed, reason = pcall(self.authorize, principal, permission, request)
    if not ok then return nil, "authorization service error: " .. tostring(allowed) end
    if allowed ~= true then return nil, reason or "permission denied" end
    return true
end

function BankService:handle(principal, request)
    if type(request) ~= "table" or type(request.type) ~= "string" then
        return nil, "invalid request"
    end

    if request.type == "account.list" then
        local fieldsOk, fieldsError = onlyFields(request, { type = true, limit = true })
        if not fieldsOk then return nil, fieldsError end
        local allowed, reason = self:_authorize(principal, "account.list", request)
        if not allowed then return nil, reason end
        local ownerId = principal.role == "customer" and principal.user_id or nil
        return self.ledger:listAccounts(ownerId, request.limit)

    elseif request.type == "account.balance" then
        local fieldsOk, fieldsError = onlyFields(request, { type = true, account_id = true })
        if not fieldsOk then return nil, fieldsError end
        local allowed, reason = self:_authorize(principal, "account.read", request)
        if not allowed then return nil, reason end
        if type(request.account_id) ~= "string" then return nil, "account_id required" end
        return self.ledger:getBalance(request.account_id)

    elseif request.type == "account.open" then
        local fieldsOk, fieldsError = onlyFields(request, {
            type = true, account_id = true, owner_id = true, currency = true,
        })
        if not fieldsOk then return nil, fieldsError end
        local allowed, reason = self:_authorize(principal, "account.open", request)
        if not allowed then return nil, reason end
        if type(request.account_id) ~= "string" or type(request.owner_id) ~= "string" then
            return nil, "account_id and owner_id required"
        end
        return self.ledger:createAccount(request.account_id, request.owner_id, request.currency, principal)

    elseif request.type == "transaction.transfer" then
        local fieldsOk, fieldsError = onlyFields(request, {
            type = true, request_id = true, from_account = true,
            to_account = true, amount = true, currency = true,
        })
        if not fieldsOk then return nil, fieldsError end
        local allowed, reason = self:_authorize(principal, "transaction.transfer", request)
        if not allowed then return nil, reason end
        if not validRequestId(request.request_id) then return nil, "request_id must be 8..96 safe characters" end
        return self.ledger:transfer(request, principal)

    elseif request.type == "transaction.history" then
        local fieldsOk, fieldsError = onlyFields(request, { type = true, account_id = true, limit = true })
        if not fieldsOk then return nil, fieldsError end
        local allowed, reason = self:_authorize(principal, "transaction.read", request)
        if not allowed then return nil, reason end
        if type(request.account_id) ~= "string" then return nil, "account_id required" end
        return self.ledger:listTransactions(request.account_id, request.limit)

    elseif request.type == "transaction.status" then
        local fieldsOk, fieldsError = onlyFields(request, {
            type = true, account_id = true, request_id = true,
        })
        if not fieldsOk then return nil, fieldsError end
        local allowed, reason = self:_authorize(principal, "transaction.read", request)
        if not allowed then return nil, reason end
        if type(request.account_id) ~= "string" or not validRequestId(request.request_id) then
            return nil, "account_id and valid request_id required"
        end
        return self.ledger:getRequestStatus(request.account_id, request.request_id)
    end

    return nil, "unsupported request type"
end

return BankService

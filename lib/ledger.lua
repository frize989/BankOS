-- NOVA Bank ledger prototype.
-- Call only from an authenticated, permission-checked central server service.
local Ledger = {}
Ledger.__index = Ledger

local function validId(value, limit)
    return type(value) == "string" and #value > 0 and #value <= limit
        and value:match("^[%w_%-]+$") ~= nil
end

local function hex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

function Ledger.new(options)
    options = options or {}
    assert(type(options.database) == "table", "database required")
    assert(type(options.crypto) == "table", "crypto adapter required")
    local self = setmetatable({}, Ledger)
    self.db = options.database
    self.crypto = options.crypto
    assert(type(self.db.canonicalJSON) == "function", "database canonical JSON encoder required")
    self.installationId = options.installationId or "unconfigured"
    self.maxTransfer = options.maxTransfer or 1000000000
    self.clock = options.clock or function() return os.epoch("utc") end
    return self
end

local function actorFields(actor)
    actor = actor or {}
    return {
        user_id = type(actor.user_id) == "string" and actor.user_id or "system",
        device_id = type(actor.device_id) == "string" and actor.device_id or "local",
        session_id = type(actor.session_id) == "string" and actor.session_id or "local",
    }
end

function Ledger:createAccount(accountId, ownerId, currency, actor)
    if not validId(accountId, 48) or not validId(ownerId, 64) then return nil, "invalid account or owner ID" end
    currency = currency or "MARK"
    if not validId(currency, 12) then return nil, "invalid currency code" end
    if self.db:isReadOnly() then return nil, "database is read-only" end
    if self.db:get("accounts", accountId) then return nil, "account already exists" end
    local actorInfo = actorFields(actor)
    local result, err = self.db:commit({
        { op = "put", table = "accounts", key = accountId, value = {
            id = accountId, owner_id = ownerId, currency = currency,
            status = "active", opened_at = self.clock(),
        } },
        { op = "put", table = "audit_events", key = "account-open-" .. accountId, value = {
            type = "account_open", account_id = accountId, actor = actorInfo, at = self.clock(),
        } },
    }, { type = "account_open", account_id = accountId, actor = actorInfo })
    if not result then return nil, err end
    return { account_id = accountId, owner_id = ownerId, currency = currency, status = "active" }
end

function Ledger:getBalance(accountId)
    if not validId(accountId, 48) then return nil, "invalid account ID" end
    local account, accountError = self.db:get("accounts", accountId)
    if not account then return nil, accountError or "account not found" end
    local transactions, scanError = self.db:scan("transactions")
    if not transactions then return nil, scanError end
    local balance = 0
    for _, item in ipairs(transactions) do
        for _, entry in ipairs(item.value.entries or {}) do
            if entry.account_id == accountId then balance = balance + entry.delta end
        end
    end
    return { account_id = accountId, balance = balance, currency = account.currency, status = account.status }
end

function Ledger:transfer(request, actor)
    if type(request) ~= "table" then return nil, "invalid transfer request" end
    local requestId = request.request_id
    local fromId, toId, amount = request.from_account, request.to_account, request.amount
    if not validId(requestId, 96) then return nil, "invalid request ID" end
    if not validId(fromId, 48) or not validId(toId, 48) or fromId == toId then return nil, "invalid account pair" end
    if type(amount) ~= "number" or amount % 1 ~= 0 or amount < 1 or amount > self.maxTransfer then
        return nil, "amount must be a positive whole number of Marks within the configured limit"
    end
    if self.db:isReadOnly() then return nil, "database is read-only" end

    local payload = {
        installation_id = self.installationId,
        from_account = fromId,
        to_account = toId,
        amount = amount,
        currency = request.currency or "MARK",
    }
    local payloadJson = self.db.canonicalJSON(payload)
    local payloadDigest = hex(self.crypto.sha256(payloadJson))
    local existing = self.db:get("idempotency", requestId)
    if existing then
        if existing.payload_digest ~= payloadDigest then return nil, "idempotency conflict: request ID was used with different data" end
        return existing.receipt, "duplicate"
    end

    local fromAccount = self.db:get("accounts", fromId)
    local toAccount = self.db:get("accounts", toId)
    if not fromAccount or not toAccount then return nil, "account not found" end
    if fromAccount.status ~= "active" or toAccount.status ~= "active" then return nil, "account is not active" end
    if fromAccount.currency ~= payload.currency or toAccount.currency ~= payload.currency then return nil, "currency mismatch" end

    local fromBalance, balanceError = self:getBalance(fromId)
    if not fromBalance then return nil, balanceError end
    if fromBalance.balance < amount then return nil, "insufficient funds" end

    local transactionId = hex(self.crypto.sha256(
        "NOVA-LEDGER-TRANSACTION-V1\n" .. self.installationId .. "\n" .. requestId .. "\n" .. payloadDigest
    ))
    local receipt = {
        transaction_id = transactionId,
        request_id = requestId,
        from_account = fromId,
        to_account = toId,
        amount = amount,
        currency = payload.currency,
        status = "committed",
    }
    local actorInfo = actorFields(actor)
    local transaction = {
        id = transactionId,
        actor = actorInfo,
        request_id = requestId,
        payload_digest = payloadDigest,
        entries = {
            { account_id = fromId, delta = -amount },
            { account_id = toId, delta = amount },
        },
        amount = amount,
        currency = payload.currency,
        created_at = self.clock(),
    }
    local committed, commitError = self.db:commit({
        { op = "put", table = "transactions", key = transactionId, value = transaction },
        { op = "put", table = "idempotency", key = requestId, value = {
            payload_digest = payloadDigest,
            transaction_id = transactionId,
            receipt = receipt,
        } },
        { op = "put", table = "audit_events", key = "transaction-" .. transactionId, value = {
            type = "transfer_committed", request_id = requestId,
            transaction_id = transactionId, actor = actorInfo, at = self.clock(),
        } },
    }, { type = "transfer", request_id = requestId, transaction_id = transactionId, actor = actorInfo })
    if not committed then return nil, commitError end
    return receipt
end

function Ledger:getAccount(accountId)
    return self.db:get("accounts", accountId)
end


function Ledger:getRequestStatus(accountId, requestId)
    if not validId(accountId, 48) or not validId(requestId, 96) then
        return nil, "invalid account or request ID"
    end
    local existing, lookupError = self.db:get("idempotency", requestId)
    if existing ~= nil then
        if type(existing) ~= "table" or type(existing.receipt) ~= "table" then
            return nil, "stored idempotency receipt is malformed"
        end
        local receipt = existing.receipt
        if receipt.request_id ~= requestId or receipt.status ~= "committed"
            or not validId(receipt.transaction_id, 64)
            or not validId(receipt.from_account, 48)
            or not validId(receipt.to_account, 48)
            or type(receipt.amount) ~= "number" or receipt.amount < 1
            or receipt.amount % 1 ~= 0 or type(receipt.currency) ~= "string" then
            return nil, "stored idempotency receipt fields are malformed"
        end
        local transaction, transactionError = self.db:get("transactions", receipt.transaction_id)
        if type(transaction) ~= "table" or transaction.id ~= receipt.transaction_id
            or transaction.request_id ~= requestId
            or transaction.amount ~= receipt.amount
            or transaction.currency ~= receipt.currency then
            return nil, "idempotency receipt and transaction journal record do not match: "
                .. tostring(transactionError or "integrity review required")
        end
        if receipt.from_account ~= accountId and receipt.to_account ~= accountId then
            return nil, "request is not associated with this account"
        end
        return {
            status = "committed",
            request_id = requestId,
            receipt = receipt,
        }
    end
    local readOnly, recoveryError = self.db:isReadOnly()
    if readOnly then
        return {
            status = "indeterminate",
            reason = tostring(recoveryError or "database is in read-only recovery mode"),
            request_id = requestId,
        }
    end
    return { status = "not_found", request_id = requestId }, lookupError
end


function Ledger:listAccounts(ownerId, limit)
    if ownerId ~= nil and not validId(ownerId, 48) then
        return nil, "invalid owner ID"
    end
    limit = limit or 100
    if type(limit) ~= "number" or limit % 1 ~= 0 or limit < 1 or limit > 100 then
        return nil, "limit must be between 1 and 100"
    end

    local accounts, accountError = self.db:scan("accounts")
    if not accounts then return nil, accountError end
    local transactions, transactionError = self.db:scan("transactions")
    if not transactions then return nil, transactionError end

    local balances = {}
    for _, row in ipairs(transactions) do
        if type(row.value) ~= "table" or type(row.value.entries) ~= "table" then
            return nil, "transaction ledger entry is malformed"
        end
        for _, entry in ipairs(row.value.entries) do
            if type(entry) ~= "table" or not validId(entry.account_id, 48)
                or type(entry.delta) ~= "number" or entry.delta % 1 ~= 0 then
                return nil, "transaction balance entry is malformed"
            end
            balances[entry.account_id] = (balances[entry.account_id] or 0) + entry.delta
        end
    end

    local result = {}
    for _, row in ipairs(accounts) do
        local account = row.value
        if type(account) ~= "table" or not validId(account.id, 48)
            or not validId(account.owner_id, 64) or type(account.currency) ~= "string"
            or type(account.status) ~= "string" then
            return nil, "account registry entry is malformed"
        end
        local owner = self.db:get("users", account.owner_id)
        local ownerActive = type(owner) == "table" and owner.status == "active"
            and owner.role == "customer" and owner.installation_id == self.installationId
        if account.status == "active" and ownerActive
            and (ownerId == nil or account.owner_id == ownerId) then
            local item = {
                account_id = account.id,
                balance = balances[account.id] or 0,
                currency = account.currency,
                status = account.status,
            }
            if ownerId == nil then item.owner_id = account.owner_id end
            result[#result + 1] = item
        end
    end

    table.sort(result, function(left, right) return left.account_id < right.account_id end)
    while #result > limit do table.remove(result) end
    return result
end

function Ledger:listTransactions(accountId, limit)
    if not validId(accountId, 48) then return nil, "invalid account ID" end
    limit = limit or 50
    if type(limit) ~= "number" or limit % 1 ~= 0 or limit < 1 or limit > 200 then
        return nil, "limit must be between 1 and 200"
    end
    local rows, err = self.db:scan("transactions")
    if not rows then return nil, err end
    local result = {}
    for _, row in ipairs(rows) do
        local tx = row.value
        local matches = false
        for _, entry in ipairs(tx.entries or {}) do
            if entry.account_id == accountId then matches = true; break end
        end
        if matches then
            if type(tx.id) ~= "string" or type(tx.entries) ~= "table"
                or type(tx.amount) ~= "number" or tx.amount % 1 ~= 0
                or type(tx.currency) ~= "string" or type(tx.created_at) ~= "number" then
                return nil, "transaction history record is malformed"
            end
            result[#result + 1] = {
                id = tx.id,
                request_id = tx.request_id,
                from_account = tx.entries[1] and tx.entries[1].account_id or nil,
                to_account = tx.entries[2] and tx.entries[2].account_id or nil,
                amount = tx.amount,
                currency = tx.currency,
                created_at = tx.created_at,
            }
        end
    end
    table.sort(result, function(a, b)
        if a.created_at == b.created_at then return a.id < b.id end
        return a.created_at > b.created_at
    end)
    while #result > limit do table.remove(result) end
    return result
end

return Ledger

-- BankOS append-only journal database.
-- Hash chaining detects accidental corruption but is NOT keyed authentication.
local Database = {}
Database.__index = Database

local function isArray(value)
    local count, maximum = 0, 0
    for key in pairs(value) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return false end
        count = count + 1
        if key > maximum then maximum = key end
    end
    return count > 0 and count == maximum
end

local function jsonString(value)
    local ok, encoded = pcall(textutils.serializeJSON, value)
    if not ok or type(encoded) ~= "string" then error("cannot encode JSON string") end
    return encoded
end

local function canonical(value, seen)
    local kind = type(value)
    if kind == "nil" then return "null" end
    if kind == "boolean" then return value and "true" or "false" end
    if kind == "string" then return jsonString(value) end
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then error("non-finite number") end
        return string.format("%.17g", value)
    end
    if kind ~= "table" then error("unsupported JSON value: " .. kind) end
    seen = seen or {}
    if seen[value] then error("cyclic table") end
    seen[value] = true
    local output = {}
    if isArray(value) then
        for i = 1, #value do output[#output + 1] = canonical(value[i], seen) end
        seen[value] = nil
        return "[" .. table.concat(output, ",") .. "]"
    end
    local keys = {}
    for key in pairs(value) do
        if type(key) ~= "string" then error("JSON object keys must be strings") end
        keys[#keys + 1] = key
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        output[#output + 1] = jsonString(key) .. ":" .. canonical(value[key], seen)
    end
    seen[value] = nil
    return "{" .. table.concat(output, ",") .. "}"
end

local function decode(value)
    local ok, result = pcall(textutils.unserializeJSON, value or "")
    if not ok or type(result) ~= "table" then return nil end
    return result
end

local function clone(value)
    local ok, encoded = pcall(canonical, value)
    if not ok then return nil, tostring(encoded) end
    local decodedOk, copied = pcall(textutils.unserializeJSON, encoded)
    if not decodedOk then return nil, tostring(copied) end
    return copied
end

local function validName(value, limit)
    return type(value) == "string" and #value > 0 and #value <= limit
        and value:match("^[%w_%-]+$") ~= nil
end

local function hex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function apply(state, operations)
    for index, operation in ipairs(operations) do
        if type(operation) ~= "table" or not validName(operation.table, 48)
            or type(operation.key) ~= "string" or #operation.key < 1 or #operation.key > 128 then
            return nil, "invalid journal operation fields at index " .. index
        end
        local bucket = state[operation.table]
        if not bucket then bucket = {}; state[operation.table] = bucket end
        if operation.op == "put" then
            if operation.value == nil then return nil, "put operation has no value" end
            local copied, err = clone(operation.value)
            if copied == nil then return nil, err or "journal value decoded to null" end
            bucket[operation.key] = copied
        elseif operation.op == "delete" then
            bucket[operation.key] = nil
        else
            return nil, "unknown journal operation"
        end
    end
    return true
end

function Database.open(options)
    options = options or {}
    assert(type(options.crypto) == "table", "crypto adapter required")
    assert(type(options.path or "/data/bankos.journal") == "string", "journal path required")
    local ready, cryptoError = options.crypto.isReady()
    if not ready then return nil, cryptoError or "crypto provider unavailable" end

    local self = setmetatable({}, Database)
    self.crypto = options.crypto
    self.canonicalJSON = canonical
    self.path = options.path or "/data/bankos.journal"
    self.state = {}
    self.sequence = 0
    self.lastHash = string.rep("0", 64)
    self.readOnly = false
    self.recoveryError = nil

    local parent = fs.getDir(self.path)
    if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
    if not fs.exists(self.path) then
        if options.create ~= true then
            return nil, "journal is missing; explicit first-install initialization is required"
        end
        local initial = fs.open(self.path, "w")
        if not initial then return nil, "cannot create initial journal" end
        initial.close()
        local initialized, initializeError = self:commit({
            { op = "put", table = "system_meta", key = "format", value = {
                version = 1, created_at = os.epoch("utc"),
            } },
        }, { type = "database_initialize" })
        if not initialized then return nil, initializeError end
        return self
    end

    if fs.getSize(self.path) == 0 then
        self.readOnly = true
        self.recoveryError = "journal is empty; possible truncation or interrupted initialization"
        return self, self.recoveryError
    end

    local handle = fs.open(self.path, "r")
    if not handle then return nil, "cannot open journal for recovery" end
    local lineNumber = 0
    while true do
        local line = handle.readLine()
        if line == nil then break end
        lineNumber = lineNumber + 1
        if #line > 262144 then
            self.readOnly = true
            self.recoveryError = "journal record exceeds size limit at line " .. lineNumber
            break
        end
        local envelope = decode(line)
        if not envelope or type(envelope.body) ~= "string" or type(envelope.hash) ~= "string" then
            self.readOnly = true
            self.recoveryError = "malformed journal record at line " .. lineNumber
            break
        end
        local expectedHash = hex(self.crypto.sha256(envelope.body))
        if expectedHash ~= envelope.hash then
            self.readOnly = true
            self.recoveryError = "journal hash mismatch at line " .. lineNumber
            break
        end
        local body = decode(envelope.body)
        if not body or body.sequence ~= self.sequence + 1 or body.previous_hash ~= self.lastHash
            or type(body.operations) ~= "table" or not isArray(body.operations) or #body.operations < 1 or #body.operations > 128 then
            self.readOnly = true
            self.recoveryError = "journal sequence or chain mismatch at line " .. lineNumber
            break
        end
        local applied, applyError = apply(self.state, body.operations)
        if not applied then
            self.readOnly = true
            self.recoveryError = "invalid journal operation at line " .. lineNumber .. ": " .. tostring(applyError)
            break
        end
        self.sequence = body.sequence
        self.lastHash = envelope.hash
    end
    handle.close()
    if self.readOnly then return self, self.recoveryError end
    return self
end

function Database:isReadOnly()
    return self.readOnly, self.recoveryError
end

function Database:get(tableName, key)
    if not validName(tableName, 48) or type(key) ~= "string" then return nil, "invalid lookup" end
    local bucket = self.state[tableName]
    if not bucket or bucket[key] == nil then return nil end
    return clone(bucket[key])
end

function Database:scan(tableName)
    if not validName(tableName, 48) then return nil, "invalid table name" end
    local bucket = self.state[tableName] or {}
    local result = {}
    for key, value in pairs(bucket) do
        local copied, err = clone(value)
        if copied == nil then return nil, err or "stored value is null" end
        result[#result + 1] = { key = key, value = copied }
    end
    table.sort(result, function(a, b) return a.key < b.key end)
    return result
end

function Database:commit(operations, metadata)
    if self.readOnly then return nil, "database is in read-only recovery mode: " .. tostring(self.recoveryError) end
    if type(operations) ~= "table" or not isArray(operations) or #operations < 1 or #operations > 128 then
        return nil, "transaction requires 1..128 operations"
    end
    local safeOperations = {}
    for index, operation in ipairs(operations) do
        if type(operation) ~= "table" or not validName(operation.table, 48)
            or type(operation.key) ~= "string" or #operation.key < 1 or #operation.key > 128
            or (operation.op ~= "put" and operation.op ~= "delete") then
            return nil, "invalid operation at index " .. index
        end
        if operation.op == "put" and operation.value == nil then return nil, "put operation requires a value" end
        local copied, err = clone(operation.value)
        if operation.op == "put" and copied == nil then return nil, err or "put value cannot be null" end
        local safeOperation = { op = operation.op, table = operation.table, key = operation.key }
        if operation.op == "put" then safeOperation.value = copied end
        safeOperations[#safeOperations + 1] = safeOperation
    end
    local safeMetadata, metadataError = clone(metadata or {})
    if not safeMetadata then return nil, metadataError end

    local body = {
        sequence = self.sequence + 1,
        previous_hash = self.lastHash,
        operations = safeOperations,
        metadata = safeMetadata,
    }
    local ok, bodyJson = pcall(canonical, body)
    if not ok then return nil, tostring(bodyJson) end
    local digest = hex(self.crypto.sha256(bodyJson))
    local line = canonical({ body = bodyJson, hash = digest })
    if #line > 262144 then return nil, "journal record exceeds 256 KiB limit" end

    local handle = fs.open(self.path, "a")
    if not handle then self.readOnly = true; self.recoveryError = "cannot append journal"; return nil, self.recoveryError end
    local writeOk, writeError = pcall(function() handle.writeLine(line); handle.close() end)
    if not writeOk then
        pcall(function() handle.close() end)
        self.readOnly = true
        self.recoveryError = "journal append outcome uncertain: " .. tostring(writeError)
        return nil, self.recoveryError
    end

    local applied, applyError = apply(self.state, safeOperations)
    if not applied then
        self.readOnly = true
        self.recoveryError = "committed journal record could not be applied: " .. tostring(applyError)
        return nil, self.recoveryError
    end
    self.sequence = body.sequence
    self.lastHash = digest
    return { sequence = self.sequence, hash = digest }
end

function Database:integrity()
    return {
        sequence = self.sequence,
        last_hash = self.lastHash,
        read_only = self.readOnly,
        recovery_error = self.recoveryError,
    }
end

Database.canonicalJSON = canonical
return Database

-- Client half of NOVA's SCRAM-style password challenge-response.
-- The password is held only in memory and is never sent over Rednet.
local Client = {}
Client.__index = Client

local function fromHex(value, bytes)
    if type(value) ~= "string" or #value ~= bytes * 2 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end
local function toHex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end
local function xorBytes(left, right)
    if type(left) ~= "string" or type(right) ~= "string" or #left ~= #right then return nil end
    local output = {}
    for index = 1, #left do
        output[index] = string.char(bit32.bxor(left:byte(index), right:byte(index)))
    end
    return table.concat(output)
end
local function pbkdf2Yielding(crypto, password, salt, iterations)
    if type(password) ~= "string" or type(salt) ~= "string" or #salt < 16
        or type(iterations) ~= "number" or iterations < 1
        or iterations > 200000 or iterations % 1 ~= 0 then
        return nil, "invalid PBKDF2 arguments"
    end
    -- PBKDF2-HMAC-SHA256, one 32-byte output block. Yield periodically so the
    -- pure-Lua hash loop does not monopolize a CC:Tweaked computer.
    local u, err = crypto.hmacSha256(password, salt .. string.char(0, 0, 0, 1))
    if not u then return nil, err end
    local output = u
    for index = 2, iterations do
        u, err = crypto.hmacSha256(password, u)
        if not u then return nil, err end
        output = xorBytes(output, u)
        if not output then return nil, "PBKDF2 accumulator failure" end
        if index % 64 == 0 and os and type(os.queueEvent) == "function"
            and type(os.pullEvent) == "function" then
            os.queueEvent("bankos_auth_kdf_yield")
            os.pullEvent("bankos_auth_kdf_yield")
        end
    end
    return output
end

Client.pbkdf2Yielding = pbkdf2Yielding

local function constantTimeEqual(left, right)
    if type(left) ~= "string" or type(right) ~= "string" or #left ~= #right then return false end
    local difference = 0
    for index = 1, #left do
        difference = bit32.bor(difference, bit32.bxor(left:byte(index), right:byte(index)))
    end
    return difference == 0
end

function Client.new(options)
    options = options or {}
    assert(type(options.crypto) == "table" and options.crypto.isReady(), "ready crypto provider required")
    local self = setmetatable({}, Client)
    self.crypto = options.crypto
    self.userId = nil
    self.password = nil
    self.serverKey = nil
    self.authMessage = nil
    return self
end

function Client:begin(userId, password)
    if type(userId) ~= "string" or #userId < 3 or #userId > 48
        or not userId:match("^[%w_%-]+$") then return nil, "invalid user ID" end
    if type(password) ~= "string" or #password < 16 or #password > 256 then
        return nil, "passphrase must be 16..256 characters"
    end
    self:clear()
    self.userId = userId
    self.password = password
    return { user_id = userId }
end

function Client:proof(challenge)
    if not self.userId or not self.password then return nil, "no pending local login" end
    if type(challenge) ~= "table" or challenge.protocol ~= "NOVA-AUTH-SCRAM-SHA256-V1"
        or challenge.user_id ~= self.userId
        or type(challenge.challenge_id) ~= "string" or #challenge.challenge_id ~= 64
        or challenge.challenge_id:find("[^%x]")
        or type(challenge.auth_message) ~= "string" or #challenge.auth_message > 4096
        or type(challenge.expires_at) ~= "number"
        or challenge.expires_at <= 0
        or type(challenge.salt) ~= "string" or type(challenge.iterations) ~= "number"
        or challenge.iterations < 10000 or challenge.iterations > 200000
        or challenge.iterations % 1 ~= 0 then
        return nil, "invalid server authentication challenge"
    end
    local salt = fromHex(challenge.salt, 16)
    if not salt then return nil, "invalid challenge salt" end
    local saltedPassword, deriveError = pbkdf2Yielding(self.crypto, self.password, salt, challenge.iterations)
    if not saltedPassword then return nil, deriveError end
    local clientKey = self.crypto.hmacSha256(saltedPassword, "NOVA Client Key")
    local storedKey = self.crypto.sha256(clientKey)
    local serverKey = self.crypto.hmacSha256(saltedPassword, "NOVA Server Key")
    local clientSignature = self.crypto.hmacSha256(storedKey,
        "NOVA-AUTH-CLIENT-SIGNATURE-V1\0" .. challenge.auth_message)
    local proof = xorBytes(clientKey, clientSignature)
    if not proof then return nil, "cannot construct authentication proof" end
    self.serverKey = serverKey
    self.authMessage = challenge.auth_message
    return {
        challenge_id = challenge.challenge_id,
        proof = toHex(proof),
    }
end

function Client:verify(result)
    if type(result) ~= "table" or result.ok ~= true or result.user_id ~= self.userId
        or type(result.server_proof) ~= "string" then
        self:clear()
        return nil, "server authentication confirmation rejected"
    end
    local supplied = fromHex(result.server_proof, 32)
    if not supplied then self:clear(); return nil, "invalid server proof encoding" end
    local expected = self.crypto.hmacSha256(self.serverKey,
        "NOVA-AUTH-SERVER-SIGNATURE-V1\0" .. self.authMessage)
    local valid = constantTimeEqual(expected, supplied)
    self:clear()
    if not valid then return nil, "server authentication proof rejected" end
    return true
end

function Client:clear()
    self.userId = nil
    self.password = nil
    self.serverKey = nil
    self.authMessage = nil
end

return Client

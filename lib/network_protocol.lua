-- BankOS authenticated Rednet session protocol.
-- Uses provisioned static X25519 identities plus durable monotonic counters.
-- This protocol has NO forward secrecy. See docs/NETWORK.md before deployment.

local Protocol = {}
Protocol.VERSION = "bankos_secure_v1"

local MAX_COUNTER = 9007199254740991
local MAX_FRAME_HEX = 131072
local DEVICE_ROLES = {
    atm = true, banker = true, shop = true,
    backup = true, monitoring = true,
}

local function toHex(value)
    return (value:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function fromHex(value, exactBytes)
    if type(value) ~= "string" or #value % 2 ~= 0 or value:find("[^%x]") then return nil end
    if exactBytes and #value ~= exactBytes * 2 then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function validText(value, maxLength, pattern)
    return type(value) == "string" and #value > 0 and #value <= maxLength
        and not value:find("[%z\1-\31\127]") and (not pattern or value:match(pattern) ~= nil)
end

local function validCounter(value, allowZero)
    return type(value) == "number" and value == value and value % 1 == 0
        and value <= MAX_COUNTER and value >= (allowZero and 0 or 1)
end

local function encodeUint64(value)
    if not validCounter(value, true) then return nil end
    local bytes = {}
    for index = 8, 1, -1 do
        local byte = value % 256
        bytes[index] = string.char(byte)
        value = math.floor(value / 256)
    end
    return table.concat(bytes)
end

local function constantTimeEqual(left, right)
    if type(left) ~= "string" or type(right) ~= "string" or #left ~= #right then return false end
    local difference = 0
    for index = 1, #left do
        difference = bit32.bor(difference, bit32.bxor(left:byte(index), right:byte(index)))
    end
    return difference == 0
end

local function canonical(options, value)
    local ok, encoded = pcall(options.canonicalJSON, value)
    if not ok or type(encoded) ~= "string" then return nil, "canonical JSON encoding failed" end
    return encoded
end

local function getSharedSecret(crypto, privateKey, publicKey)
    local shared, err = crypto.x25519(privateKey, publicKey)
    if type(shared) ~= "string" or #shared ~= 32 or shared == string.rep("\0", 32) then
        return nil, "invalid or low-order X25519 shared secret: " .. tostring(err or "rejected")
    end
    return shared
end

local function deriveProofKey(crypto, shared, installationId, deviceId)
    local context = "BankOS handshake salt v1\0" .. installationId .. "\0" .. deviceId
    local salt, saltError = crypto.sha256(context)
    if not salt then return nil, saltError end
    return crypto.hkdf(shared, salt, "BankOS handshake authentication v1", 32)
end

local function deriveSession(crypto, shared, welcomeJson)
    local salt, saltError = crypto.sha256(welcomeJson)
    if not salt then return nil, saltError end
    local material, deriveError = crypto.hkdf(shared, salt, "BankOS directional session keys v1", 72)
    if not material then return nil, deriveError end
    return {
        clientToServerKey = material:sub(1, 32),
        serverToClientKey = material:sub(33, 64),
        clientToServerPrefix = material:sub(65, 68),
        serverToClientPrefix = material:sub(69, 72),
    }
end

local function frameNonce(prefix, sequence)
    local encoded = encodeUint64(sequence)
    if not encoded then return nil end
    return prefix .. encoded
end

local function frameAAD(options, sessionId, sequence, messageType, direction)
    return canonical(options, {
        protocol = Protocol.VERSION,
        type = "data",
        session_id = sessionId,
        sequence = sequence,
        message_type = messageType,
        direction = direction,
    })
end

local function validMessageType(value)
    return validText(value, 64, "^[a-z][a-z0-9_.%-]*$")
end

local function isJsonObject(value)
    if type(value) ~= "table" then return false end
    for key in pairs(value) do
        if type(key) ~= "string" then return false end
    end
    return true
end

local function sealFrame(options, session, direction, payload, messageType)
    if not isJsonObject(payload) then return nil, "payload must be a JSON object" end
    if not validMessageType(messageType) then return nil, "invalid message type" end
    if session.sendSequence >= MAX_COUNTER then return nil, "session send sequence exhausted" end

    local sequence = session.sendSequence + 1

    local key, prefix
    if direction == "client_to_server" then
        key, prefix = session.clientToServerKey, session.clientToServerPrefix
    else
        key, prefix = session.serverToClientKey, session.serverToClientPrefix
    end
    local plaintext, encodeError = canonical(options, payload)
    if not plaintext then return nil, encodeError end
    if #plaintext > 65536 then return nil, "payload exceeds 64 KiB limit" end

    local aad, aadError = frameAAD(options, session.id, sequence, messageType, direction)
    if not aad then return nil, aadError end
    local nonce = frameNonce(prefix, sequence)
    local sealed, sealError = options.crypto.seal(key, nonce, plaintext, aad)
    if not sealed then return nil, sealError end
    -- A failed local encode/encryption must not create a gap at the remote receiver.
    session.sendSequence = sequence

    return {
        protocol = Protocol.VERSION,
        type = "data",
        session_id = session.id,
        sequence = sequence,
        message_type = messageType,
        ciphertext = toHex(sealed.ciphertext),
        tag = toHex(sealed.tag),
    }
end

local function openFrame(options, session, direction, frame)
    if type(frame) ~= "table" or frame.protocol ~= Protocol.VERSION or frame.type ~= "data"
        or frame.session_id ~= session.id or not validMessageType(frame.message_type)
        or not validCounter(frame.sequence, false) or frame.sequence ~= session.receiveSequence + 1
        or type(frame.ciphertext) ~= "string" or #frame.ciphertext > MAX_FRAME_HEX
        or #frame.ciphertext % 2 ~= 0 then
        return nil, "invalid frame or out-of-order/replayed sequence"
    end

    local ciphertext = fromHex(frame.ciphertext)
    local tag = fromHex(frame.tag, 16)
    if not ciphertext or not tag then return nil, "invalid ciphertext or tag encoding" end

    local key, prefix
    if direction == "client_to_server" then
        key, prefix = session.clientToServerKey, session.clientToServerPrefix
    else
        key, prefix = session.serverToClientKey, session.serverToClientPrefix
    end
    local aad, aadError = frameAAD(options, session.id, frame.sequence, frame.message_type, direction)
    if not aad then return nil, aadError end
    local nonce = frameNonce(prefix, frame.sequence)
    local plaintext, decryptError = options.crypto.open(key, nonce, ciphertext, tag, aad)
    if type(plaintext) ~= "string" then return nil, decryptError or "frame authentication failed" end

    -- An authenticated frame consumes its sequence even if its JSON body is malformed.
    session.receiveSequence = frame.sequence
    local ok, payload = pcall(textutils.unserializeJSON, plaintext)
    if not ok or not isJsonObject(payload) then return nil, "authenticated payload is not a JSON object" end
    return payload, frame.message_type
end

local Client = {}
Client.__index = Client

function Protocol.newClient(options)
    options = options or {}
    assert(type(options.crypto) == "table" and options.crypto.isReady(), "ready crypto provider required")
    assert(type(options.canonicalJSON) == "function", "canonicalJSON function required")
    assert(type(options.installationId) == "string" and #options.installationId > 0, "installationId required")
    assert(validText(options.deviceId, 64, "^[%w%-]+$"), "valid deviceId required")
    assert(type(options.devicePrivateKey) == "string" and #options.devicePrivateKey == 32, "32-byte device X25519 private key required")
    assert(type(options.serverPublicKey) == "string" and #options.serverPublicKey == 32, "32-byte pinned server X25519 public key required")
    assert(type(options.counterStore) == "table"
        and type(options.counterStore.next) == "function"
        and type(options.counterStore.acceptServer) == "function",
        "durable counterStore with next() and acceptServer() required")

    local self = setmetatable({}, Client)
    self.crypto = options.crypto
    self.canonicalJSON = options.canonicalJSON
    self.installationId = options.installationId
    self.deviceId = options.deviceId
    self.devicePrivateKey = options.devicePrivateKey
    self.serverPublicKey = options.serverPublicKey
    self.counterStore = options.counterStore
    self.clock = options.clock or function() return os.epoch("utc") end
    self.pending = nil
    self.session = nil
    return self
end

function Client:begin()
    self.session = nil
    local ok, counter, storeError = pcall(self.counterStore.next, self.counterStore)
    if not ok or not validCounter(counter, false) then
        return nil, "durable client counter allocation failed: " .. tostring(ok and storeError or counter)
    end

    local shared, sharedError = getSharedSecret(self.crypto, self.devicePrivateKey, self.serverPublicKey)
    if not shared then return nil, sharedError end
    local proofKey, proofKeyError = deriveProofKey(self.crypto, shared, self.installationId, self.deviceId)
    if not proofKey then return nil, proofKeyError end

    local hello = {
        protocol = Protocol.VERSION,
        type = "hello",
        installation_id = self.installationId,
        device_id = self.deviceId,
        client_counter = counter,
    }
    local helloJson, encodeError = canonical(self, hello)
    if not helloJson then return nil, encodeError end
    local proof, proofError = self.crypto.hmacSha256(proofKey, "BankOS client proof v1\0" .. helloJson)
    if not proof then return nil, proofError end
    hello.proof = toHex(proof)
    self.pending = { counter = counter, shared = shared, proofKey = proofKey }
    return hello
end

function Client:finish(welcome)
    local pending = self.pending
    if not pending then return nil, "no pending handshake" end
    if type(welcome) ~= "table" or welcome.protocol ~= Protocol.VERSION or welcome.type ~= "welcome"
        or welcome.installation_id ~= self.installationId or welcome.device_id ~= self.deviceId
        or welcome.client_counter ~= pending.counter or not validCounter(welcome.server_counter, false)
        or not validCounter(welcome.expires_at, false)
        or not validText(welcome.session_id, 64, "^[%x]+$") or #welcome.session_id ~= 64 then
        self.pending = nil
        return nil, "invalid server welcome"
    end
    for key in pairs(welcome) do
        if key ~= "protocol" and key ~= "type" and key ~= "installation_id"
            and key ~= "device_id" and key ~= "client_counter" and key ~= "server_counter"
            and key ~= "expires_at" and key ~= "session_id" and key ~= "proof" then
            self.pending = nil
            return nil, "unexpected server welcome field"
        end
    end

    local base = {
        protocol = welcome.protocol,
        type = welcome.type,
        installation_id = welcome.installation_id,
        device_id = welcome.device_id,
        client_counter = welcome.client_counter,
        server_counter = welcome.server_counter,
        expires_at = welcome.expires_at,
        session_id = welcome.session_id,
    }
    local transcript = canonical(self, {
        protocol = Protocol.VERSION,
        installation_id = self.installationId,
        device_id = self.deviceId,
        client_counter = pending.counter,
        server_counter = welcome.server_counter,
        expires_at = welcome.expires_at,
    })
    if not transcript then self.pending = nil; return nil, "cannot encode server transcript" end
    local expectedId = toHex(self.crypto.sha256("BankOS session id v1\0" .. transcript))
    if not constantTimeEqual(expectedId, welcome.session_id:lower()) then
        self.pending = nil
        return nil, "server session identifier mismatch"
    end

    local welcomeJson, encodeError = canonical(self, base)
    if not welcomeJson then self.pending = nil; return nil, encodeError end
    local expectedProof, proofError = self.crypto.hmacSha256(
        pending.proofKey, "BankOS server proof v1\0" .. welcomeJson)
    local suppliedProof = fromHex(welcome.proof, 32)
    if not expectedProof or not suppliedProof or not constantTimeEqual(expectedProof, suppliedProof) then
        self.pending = nil
        return nil, proofError or "server identity proof rejected"
    end

    if welcome.expires_at <= self.clock() then
        self.pending = nil
        return nil, "server welcome already expired"
    end

    local accepted, acceptResult, acceptError = pcall(
        self.counterStore.acceptServer, self.counterStore, welcome.server_counter)
    if not accepted or acceptResult ~= true then
        self.pending = nil
        return nil, "durable server counter update failed: " .. tostring(accepted and acceptError or acceptResult)
    end

    local keys, deriveError = deriveSession(self.crypto, pending.shared, welcomeJson)
    if not keys then self.pending = nil; return nil, deriveError end
    self.session = {
        id = welcome.session_id:lower(),
        clientToServerKey = keys.clientToServerKey,
        serverToClientKey = keys.serverToClientKey,
        clientToServerPrefix = keys.clientToServerPrefix,
        serverToClientPrefix = keys.serverToClientPrefix,
        sendSequence = 0,
        receiveSequence = 0,
        expiresAt = welcome.expires_at,
    }
    self.pending = nil
    return { session_id = self.session.id, expires_at = welcome.expires_at }
end

function Client:_activeSession()
    if not self.session then return nil, "no authenticated session" end
    if self.session.expiresAt <= self.clock() then
        self.session = nil
        return nil, "session expired"
    end
    return self.session
end

function Client:seal(payload, messageType)
    local session, sessionError = self:_activeSession()
    if not session then return nil, sessionError end
    return sealFrame(self, session, "client_to_server", payload, messageType)
end

function Client:open(frame)
    local session, sessionError = self:_activeSession()
    if not session then return nil, sessionError end
    return openFrame(self, session, "server_to_client", frame)
end

function Client:close()
    self.pending = nil
    self.session = nil
    return true
end

local Server = {}
Server.__index = Server

function Protocol.newServer(options)
    options = options or {}
    assert(type(options.crypto) == "table" and options.crypto.isReady(), "ready crypto provider required")
    assert(type(options.canonicalJSON) == "function", "canonicalJSON function required")
    assert(type(options.database) == "table" and type(options.database.get) == "function"
        and type(options.database.commit) == "function", "persistent database required")
    assert(type(options.deviceRegistry) == "table" and type(options.deviceRegistry.get) == "function",
        "device registry required")
    assert(type(options.installationId) == "string" and #options.installationId > 0, "installationId required")
    assert(type(options.serverPrivateKey) == "string" and #options.serverPrivateKey == 32,
        "32-byte server X25519 private key required")

    local self = setmetatable({}, Server)
    self.crypto = options.crypto
    self.canonicalJSON = options.canonicalJSON
    self.database = options.database
    self.deviceRegistry = options.deviceRegistry
    self.installationId = options.installationId
    self.serverPrivateKey = options.serverPrivateKey
    self.clock = options.clock or function() return os.epoch("utc") end
    self.sessionTTL = options.sessionTTL or 300000
    self.maxSessions = options.maxSessions or 128
    assert(type(self.sessionTTL) == "number" and self.sessionTTL >= 30000 and self.sessionTTL <= 900000,
        "sessionTTL must be between 30 seconds and 15 minutes")
    assert(type(self.maxSessions) == "number" and self.maxSessions >= 1 and self.maxSessions <= 1024,
        "maxSessions must be between 1 and 1024")
    self.sessions = {}
    return self
end

function Server:_prune()
    local now = self.clock()
    for sessionId, session in pairs(self.sessions) do
        if session.expiresAt <= now then self.sessions[sessionId] = nil end
    end
end

function Server:acceptHello(hello, transportPeerId)
    if transportPeerId ~= nil and (type(transportPeerId) ~= "number"
        or transportPeerId < 0 or transportPeerId > 65535 or transportPeerId % 1 ~= 0) then
        return nil, "invalid Rednet transport peer ID"
    end
    if type(hello) ~= "table" or hello.protocol ~= Protocol.VERSION or hello.type ~= "hello"
        or not validText(hello.installation_id, 96) or hello.installation_id ~= self.installationId
        or not validText(hello.device_id, 64, "^[%w%-]+$")
        or not validCounter(hello.client_counter, false) then
        return nil, "invalid handshake hello"
    end
    for key in pairs(hello) do
        if key ~= "protocol" and key ~= "type" and key ~= "installation_id"
            and key ~= "device_id" and key ~= "client_counter" and key ~= "proof" then
            return nil, "unexpected handshake field"
        end
    end

    local device, deviceError = self.deviceRegistry:get(hello.device_id)
    if type(device) ~= "table" or device.status ~= "active"
        or device.installation_id ~= self.installationId
        or not DEVICE_ROLES[device.assigned_role]
        or type(device.x25519_public_key) ~= "string" then
        return nil, "device is inactive, unassigned, or outside this installation: "
            .. tostring(deviceError or "unknown or disabled")
    end
    local deviceEpoch = device.auth_epoch or 0
    if type(deviceEpoch) ~= "number" or deviceEpoch < 0
        or deviceEpoch % 1 ~= 0 or deviceEpoch > MAX_COUNTER then
        return nil, "device authentication epoch is invalid; recovery required"
    end
    local devicePublic = fromHex(device.x25519_public_key, 32)
    if not devicePublic then return nil, "registered X25519 public key is malformed" end

    local shared, sharedError = getSharedSecret(self.crypto, self.serverPrivateKey, devicePublic)
    if not shared then return nil, sharedError end
    local proofKey, proofKeyError = deriveProofKey(self.crypto, shared, self.installationId, hello.device_id)
    if not proofKey then return nil, proofKeyError end

    local helloBase = {
        protocol = Protocol.VERSION,
        type = "hello",
        installation_id = self.installationId,
        device_id = hello.device_id,
        client_counter = hello.client_counter,
    }
    local helloJson, encodeError = canonical(self, helloBase)
    if not helloJson then return nil, encodeError end
    local expectedProof, expectedError = self.crypto.hmacSha256(
        proofKey, "BankOS client proof v1\0" .. helloJson)
    local suppliedProof = fromHex(hello.proof, 32)
    if not expectedProof or not suppliedProof or not constantTimeEqual(expectedProof, suppliedProof) then
        return nil, expectedError or "device possession proof rejected"
    end

    self:_prune()
    local activeCount = 0
    for _, existingSession in pairs(self.sessions) do
        if existingSession.deviceId ~= hello.device_id then activeCount = activeCount + 1 end
    end
    if activeCount >= self.maxSessions then return nil, "server session capacity reached" end

    local state = self.database:get("network_device_counters", hello.device_id)
    if type(state) ~= "table" or not validCounter(state.last_client_counter, true)
        or not validCounter(state.server_counter, true) then
        return nil, "persistent device counter state is missing or malformed; recovery required"
    end
    if hello.client_counter <= state.last_client_counter then
        return nil, "replayed or stale client handshake counter"
    end
    if state.server_counter >= MAX_COUNTER then return nil, "server handshake counter exhausted" end

    local serverCounter = state.server_counter + 1
    local expiresAt = self.clock() + self.sessionTTL
    local transcriptFields = {
        protocol = Protocol.VERSION,
        installation_id = self.installationId,
        device_id = hello.device_id,
        client_counter = hello.client_counter,
        server_counter = serverCounter,
        expires_at = expiresAt,
    }
    local transcript, transcriptError = canonical(self, transcriptFields)
    if not transcript then return nil, transcriptError end
    local sessionId = toHex(self.crypto.sha256("BankOS session id v1\0" .. transcript))
    local welcomeBase = {
        protocol = Protocol.VERSION,
        type = "welcome",
        installation_id = self.installationId,
        device_id = hello.device_id,
        client_counter = hello.client_counter,
        server_counter = serverCounter,
        expires_at = expiresAt,
        session_id = sessionId,
    }
    local welcomeJson, welcomeError = canonical(self, welcomeBase)
    if not welcomeJson then return nil, welcomeError end
    local serverProof, serverProofError = self.crypto.hmacSha256(
        proofKey, "BankOS server proof v1\0" .. welcomeJson)
    if not serverProof then return nil, serverProofError end
    local keys, deriveError = deriveSession(self.crypto, shared, welcomeJson)
    if not keys then return nil, deriveError end

    -- Persist both replay counters before returning a welcome. A lost response
    -- consumes the counters; the client must start a fresh handshake.
    local committed, commitError = self.database:commit({
        {
            op = "put",
            table = "network_device_counters",
            key = hello.device_id,
            value = { last_client_counter = hello.client_counter, server_counter = serverCounter },
        },
    }, {
        type = "network_handshake",
        device_id = hello.device_id,
        client_counter = hello.client_counter,
        server_counter = serverCounter,
    })
    if not committed then return nil, "cannot persist handshake counters: " .. tostring(commitError) end

    -- Keep at most one live session per provisioned device identity.
    for oldSessionId, oldSession in pairs(self.sessions) do
        if oldSession.deviceId == hello.device_id then self.sessions[oldSessionId] = nil end
    end
    self.sessions[sessionId] = {
        id = sessionId,
        deviceId = hello.device_id,
        deviceRole = device.assigned_role,
        deviceEpoch = deviceEpoch,
        transportPeerId = transportPeerId,
        expiresAt = expiresAt,
        clientToServerKey = keys.clientToServerKey,
        serverToClientKey = keys.serverToClientKey,
        clientToServerPrefix = keys.clientToServerPrefix,
        serverToClientPrefix = keys.serverToClientPrefix,
        sendSequence = 0,
        receiveSequence = 0,
    }
    welcomeBase.proof = toHex(serverProof)
    return welcomeBase
end

function Server:_getActiveSession(sessionId)
    if not validText(sessionId, 64, "^[%x]+$") then return nil, "invalid session ID" end
    self:_prune()
    local session = self.sessions[sessionId:lower()]
    if not session then return nil, "session expired, unknown, or server restarted" end
    local device = self.deviceRegistry:get(session.deviceId)
    if type(device) ~= "table" or device.status ~= "active"
        or device.installation_id ~= self.installationId
        or (device.auth_epoch or 0) ~= session.deviceEpoch then
        self.sessions[session.id] = nil
        return nil, "device is disabled, revoked, outside this installation, or its authorization epoch changed"
    end
    return session, device
end

function Server:open(frame, transportPeerId)
    if type(frame) ~= "table" then return nil, "invalid frame" end
    local session, deviceOrError = self:_getActiveSession(frame.session_id)
    if not session then return nil, deviceOrError end
    if session.transportPeerId ~= nil and transportPeerId ~= session.transportPeerId then
        return nil, "Rednet transport peer does not own this authenticated session"
    end
    local payload, messageType = openFrame(self, session, "client_to_server", frame)
    if not payload then return nil, messageType end
    return payload, {
        device_id = session.deviceId,
        device_role = deviceOrError.assigned_role,
        session_id = session.id,
        transport_peer_id = session.transportPeerId,
        message_type = messageType,
    }
end

function Server:seal(sessionId, payload, messageType)
    local session, sessionError = self:_getActiveSession(sessionId)
    if not session then return nil, sessionError end
    return sealFrame(self, session, "server_to_client", payload, messageType)
end

function Server:close(sessionId)
    if type(sessionId) ~= "string" then return false end
    self.sessions[sessionId] = nil
    return true
end

function Server:sessionCount()
    self:_prune()
    local count = 0
    for _ in pairs(self.sessions) do count = count + 1 end
    return count
end

Protocol.decodeHex = fromHex
Protocol.encodeHex = toHex
Protocol.Client = Client
Protocol.Server = Server
return Protocol

-- Rednet transport adapter for the authenticated BankOS session protocol.
-- This module does not implement customer login or financial authorization.
local RednetServer = {}
RednetServer.__index = RednetServer

local PROTOCOL = "bankos_secure_v1"

local function hasModem(side)
    if type(peripheral.hasType) == "function" then
        return peripheral.hasType(side, "modem")
    end
    local types = { peripheral.getType(side) }
    for _, peripheralType in ipairs(types) do
        if peripheralType == "modem" then return true end
    end
    return false
end

function RednetServer.new(options)
    options = options or {}
    assert(type(options.sessionServer) == "table"
        and type(options.sessionServer.acceptHello) == "function"
        and type(options.sessionServer.open) == "function"
        and type(options.sessionServer.seal) == "function",
        "authenticated session server required")
    assert(type(options.handler) == "function", "application message handler required")

    local self = setmetatable({}, RednetServer)
    self.sessionServer = options.sessionServer
    self.handler = options.handler
    self.clock = options.clock or function() return os.epoch("utc") end
    self.maxWireBytes = options.maxWireBytes or 140000
    self.maxHelloBytes = options.maxHelloBytes or 4096
    self.rateWindowMs = options.rateWindowMs or 10000
    self.maxMessagesPerWindow = options.maxMessagesPerWindow or 30
    self.maxRateBuckets = options.maxRateBuckets or 1024
    self.rateBuckets = {}
    self.rateBucketCount = 0
    self.lastSweep = 0
    self.running = false
    assert(self.maxWireBytes >= 4096 and self.maxWireBytes <= 262144, "invalid maxWireBytes")
    assert(self.maxHelloBytes >= 512 and self.maxHelloBytes <= self.maxWireBytes, "invalid maxHelloBytes")
    assert(self.rateWindowMs >= 1000 and self.rateWindowMs <= 60000, "invalid rateWindowMs")
    assert(self.maxMessagesPerWindow >= 1 and self.maxMessagesPerWindow <= 1000,
        "invalid maxMessagesPerWindow")
    self.onError = options.onError
    return self
end

function RednetServer:openModems()
    if type(peripheral) ~= "table" or type(peripheral.getNames) ~= "function"
        or type(peripheral.getType) ~= "function" then
        return nil, "peripheral API unavailable"
    end
    if type(rednet) ~= "table" or type(rednet.open) ~= "function" then
        return nil, "Rednet API unavailable"
    end
    local opened = 0
    for _, side in ipairs(peripheral.getNames()) do
        if hasModem(side) then
            local alreadyOpen = type(rednet.isOpen) == "function" and rednet.isOpen(side)
            if not alreadyOpen then
                local ok, err = pcall(rednet.open, side)
                if not ok then return nil, "cannot open modem " .. tostring(side) .. ": " .. tostring(err) end
            end
            opened = opened + 1
        end
    end
    if opened == 0 then return nil, "no modem peripheral found" end
    return opened
end

function RednetServer:_allowSender(sender)
    if type(sender) ~= "number" or sender < 0 or sender > 65535 or sender % 1 ~= 0 then return false end
    local now = self.clock()
    if now - self.lastSweep >= 30000 then
        for senderId, bucket in pairs(self.rateBuckets) do
            if now - bucket.startedAt > self.rateWindowMs * 2 then
                self.rateBuckets[senderId] = nil
                self.rateBucketCount = math.max(0, self.rateBucketCount - 1)
            end
        end
        self.lastSweep = now
    end
    local bucket = self.rateBuckets[sender]
    if not bucket then
        if self.rateBucketCount >= self.maxRateBuckets then return false end
        bucket = { startedAt = now, count = 0 }
        self.rateBuckets[sender] = bucket
        self.rateBucketCount = self.rateBucketCount + 1
    elseif now - bucket.startedAt >= self.rateWindowMs then
        bucket = { startedAt = now, count = 0 }
        self.rateBuckets[sender] = bucket
    end
    bucket.count = bucket.count + 1
    return bucket.count <= self.maxMessagesPerWindow
end

function RednetServer:_report(sender, reason)
    if type(self.onError) == "function" then
        pcall(self.onError, sender, tostring(reason))
    end
end

function RednetServer:_send(sender, envelope)
    local ok, encoded = pcall(textutils.serializeJSON, envelope)
    if not ok or type(encoded) ~= "string" or #encoded > self.maxWireBytes then
        return nil, "cannot encode or send oversized response"
    end
    local callOk, sent, sendError = pcall(rednet.send, sender, encoded, PROTOCOL)
    if not callOk then return nil, tostring(sent) end
    if sent ~= true then return nil, tostring(sendError or "Rednet send failed") end
    return true
end

function RednetServer:handle(sender, rawMessage)
    if not self:_allowSender(sender) then
        self:_report(sender, "sender rate limit exceeded")
        return nil, "sender rate limit exceeded"
    end
    if type(rawMessage) ~= "string" or #rawMessage > self.maxWireBytes then
        self:_report(sender, "invalid or oversized wire message")
        return nil, "invalid or oversized wire message"
    end

    local decodedOk, envelope = pcall(textutils.unserializeJSON, rawMessage)
    if not decodedOk or type(envelope) ~= "table" or envelope.protocol ~= PROTOCOL then
        self:_report(sender, "malformed or unsupported protocol envelope")
        return nil, "malformed or unsupported protocol envelope"
    end

    if envelope.type == "hello" then
        if #rawMessage > self.maxHelloBytes then return nil, "handshake message too large" end
        local ok, welcome, handshakeError = pcall(self.sessionServer.acceptHello,
            self.sessionServer, envelope, sender)
        if not ok or not welcome then
            self:_report(sender, ok and handshakeError or welcome)
            return nil, ok and handshakeError or tostring(welcome)
        end
        local sent, sendError = self:_send(sender, welcome)
        if not sent and type(self.sessionServer.close) == "function" then
            self.sessionServer:close(welcome.session_id)
        end
        return sent, sendError
    end

    if envelope.type ~= "data" then
        self:_report(sender, "unsupported message type")
        return nil, "unsupported message type"
    end

    local ok, request, principalOrError = pcall(self.sessionServer.open,
        self.sessionServer, envelope, sender)
    if not ok or not request then
        self:_report(sender, ok and principalOrError or request)
        return nil, ok and principalOrError or tostring(request)
    end
    local principal = principalOrError

    local handlerOk, response, responseType = pcall(self.handler, request, principal)
    if not handlerOk then
        self:_report(sender, "application handler raised an error")
        response = { ok = false, error = "internal_error" }
        responseType = "system.error"
    elseif response == nil then
        return true, "request accepted without response"
    elseif type(response) ~= "table" or type(responseType) ~= "string" then
        self:_report(sender, "application handler returned an invalid response")
        response = { ok = false, error = "invalid_handler_response" }
        responseType = "system.error"
    end

    local frame, sealError = self.sessionServer:seal(principal.session_id, response, responseType)
    if not frame then
        self:_report(sender, sealError)
        return nil, sealError
    end
    local responseTarget = principal.transport_peer_id or sender
    local sent, sendError = self:_send(responseTarget, frame)
    if not sent and type(self.sessionServer.close) == "function" then
        self.sessionServer:close(principal.session_id)
    end
    return sent, sendError
end

function RednetServer:serve()
    if type(rednet) ~= "table" or type(rednet.receive) ~= "function" then
        return nil, "Rednet receive API unavailable"
    end
    local opened, openError = self:openModems()
    if not opened then return nil, openError end
    self.running = true
    while self.running do
        local receiveOk, sender, message = pcall(rednet.receive, PROTOCOL, 1)
        if not receiveOk then
            self:_report(nil, "Rednet receive failed: " .. tostring(sender))
            self.running = false
            return nil, tostring(sender)
        end
        if sender ~= nil then self:handle(sender, message) end
    end
    return true
end

function RednetServer:stop()
    self.running = false
    return true
end

return RednetServer

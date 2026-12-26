-- Rednet client transport for BankOS authenticated device sessions.
local RednetClient = {}
RednetClient.__index = RednetClient

local PROTOCOL = "bankos_secure_v1"

function RednetClient.new(options)
    options = options or {}
    assert(type(options.sessionClient) == "table"
        and type(options.sessionClient.begin) == "function"
        and type(options.sessionClient.finish) == "function"
        and type(options.sessionClient.seal) == "function"
        and type(options.sessionClient.open) == "function",
        "authenticated session client required")
    assert(type(options.serverId) == "number" and options.serverId >= 0
        and options.serverId <= 65535 and options.serverId % 1 == 0,
        "valid Rednet server computer ID required")
    local self = setmetatable({}, RednetClient)
    self.sessionClient = options.sessionClient
    self.serverId = options.serverId
    self.timeout = options.timeout or 5
    self.maxHelloBytes = options.maxHelloBytes or 4096
    self.maxWireBytes = options.maxWireBytes or 140000
    self.clock = options.clock or function() return os.epoch("utc") end
    self.connected = false
    assert(self.timeout >= 1 and self.timeout <= 60, "timeout must be 1..60 seconds")
    return self
end

function RednetClient:openModems()
    if type(peripheral) ~= "table" or type(peripheral.getNames) ~= "function"
        or type(peripheral.getType) ~= "function" then
        return nil, "peripheral API unavailable"
    end
    local found = 0
    for _, side in ipairs(peripheral.getNames()) do
        local isModem = false
        if type(peripheral.hasType) == "function" then
            isModem = peripheral.hasType(side, "modem")
        else
            local peripheralTypes = { peripheral.getType(side) }
            for _, item in ipairs(peripheralTypes) do
                if item == "modem" then isModem = true end
            end
        end
        if isModem then
            local alreadyOpen = type(rednet.isOpen) == "function" and rednet.isOpen(side)
            if not alreadyOpen then
                local ok, err = pcall(rednet.open, side)
                if not ok then return nil, "cannot open modem " .. tostring(side) .. ": " .. tostring(err) end
            end
            found = found + 1
        end
    end
    if found == 0 then return nil, "no modem peripheral found" end
    return found
end

function RednetClient:_send(envelope, maximum)
    local ok, encoded = pcall(textutils.serializeJSON, envelope)
    if not ok or type(encoded) ~= "string" or #encoded > maximum then
        return nil, "cannot encode or send oversized message"
    end
    local callOk, sent, sendError = pcall(rednet.send, self.serverId, encoded, PROTOCOL)
    if not callOk then return nil, tostring(sent) end
    if sent ~= true then return nil, tostring(sendError or "Rednet send failed") end
    return true
end

function RednetClient:_receive(timeout, maximum)
    local deadline = self.clock() + timeout * 1000
    while true do
        local remaining = (deadline - self.clock()) / 1000
        if remaining <= 0 then return nil, "timeout waiting for server response" end
        local callOk, sender, rawMessage = pcall(rednet.receive, PROTOCOL, remaining)
        if not callOk then return nil, "Rednet receive failed: " .. tostring(sender) end
        if sender == nil then return nil, "timeout waiting for server response" end
        if sender == self.serverId then
            if type(rawMessage) ~= "string" or #rawMessage > maximum then
                return nil, "invalid or oversized server response"
            end
            local ok, envelope = pcall(textutils.unserializeJSON, rawMessage)
            if not ok or type(envelope) ~= "table" or envelope.protocol ~= PROTOCOL then
                return nil, "malformed server response"
            end
            return envelope
        end
    end
end

function RednetClient:connect(timeout)
    if type(rednet) ~= "table" or type(rednet.send) ~= "function"
        or type(rednet.receive) ~= "function" or type(rednet.open) ~= "function" then
        return nil, "Rednet API unavailable"
    end
    local opened, openError = self:openModems()
    if not opened then return nil, openError end
    local hello, helloError = self.sessionClient:begin()
    if not hello then self.connected = false; return nil, helloError end
    local sent, sendError = self:_send(hello, self.maxHelloBytes)
    if not sent then
        self.connected = false
        self.sessionClient:close()
        return nil, sendError
    end

    local welcome, receiveError = self:_receive(timeout or self.timeout, self.maxHelloBytes)
    if not welcome then
        self.connected = false
        self.sessionClient:close()
        return nil, receiveError
    end
    local session, finishError = self.sessionClient:finish(welcome)
    if not session then self.connected = false; return nil, finishError end
    self.connected = true
    return session
end

function RednetClient:request(payload, messageType, timeout)
    if not self.connected then
        local session, connectError = self:connect(timeout)
        if not session then return nil, connectError end
    end
    local frame, sealError = self.sessionClient:seal(payload, messageType)
    if not frame then
        self.connected = false
        self.sessionClient:close()
        return nil, sealError
    end
    local sent, sendError = self:_send(frame, self.maxWireBytes)
    if not sent then
        self.connected = false
        self.sessionClient:close()
        return nil, sendError
    end

    local responseFrame, receiveError = self:_receive(timeout or self.timeout, self.maxWireBytes)
    if not responseFrame then
        -- The server may or may not have consumed this sequence. Abandon the
        -- session; an application retry must reuse request_id in a new session.
        self.connected = false
        self.sessionClient:close()
        return nil, "request outcome unknown: " .. tostring(receiveError)
    end
    local response, responseType = self.sessionClient:open(responseFrame)
    if not response then
        self.connected = false
        self.sessionClient:close()
        return nil, responseType or "server response authentication failed"
    end
    return response, responseType
end

function RednetClient:reconnect(timeout)
    self.connected = false
    self.sessionClient:close()
    return self:connect(timeout)
end

function RednetClient:close()
    self.connected = false
    if type(self.sessionClient.close) == "function" then
        self.sessionClient:close()
    end
    return true
end

return RednetClient

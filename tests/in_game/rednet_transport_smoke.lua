-- Rednet adapter smoke test with mocked transport and peripheral APIs.
-- Run individually on a disposable CC:Tweaked computer.
local RednetServer = dofile("/lib/rednet_server.lua")
local RednetClient = dofile("/lib/rednet_client.lua")

local savedRednet, savedPeripheral = rednet, peripheral
local sentMessages, receiveQueue, openedSides = {}, {}, {}
local answerDataRequests = true

peripheral = {
    getNames = function() return { "top" } end,
    getType = function(side) if side == "top" then return "modem" end end,
}

rednet = {
    isOpen = function(side) return openedSides[side] == true end,
    open = function(side) openedSides[side] = true; return true end,
    send = function(target, raw, protocol)
        sentMessages[#sentMessages + 1] = { target = target, raw = raw, protocol = protocol }
        if target == 99 then
            local envelope = textutils.unserializeJSON(raw)
            if envelope.type == "hello" then
                receiveQueue[#receiveQueue + 1] = { sender = 12, message = "not-json" }
                receiveQueue[#receiveQueue + 1] = {
                    sender = 99,
                    message = textutils.serializeJSON({
                        protocol = "bankos_secure_v1",
                        type = "welcome",
                        accepted = true,
                    }),
                }
            elseif envelope.type == "data" and answerDataRequests then
                receiveQueue[#receiveQueue + 1] = {
                    sender = 99,
                    message = textutils.serializeJSON({
                        protocol = "bankos_secure_v1",
                        type = "data",
                        session_id = "client-session",
                        sequence = 1,
                        message_type = "test.reply",
                    }),
                }
            end
        end
        return true
    end,
    receive = function()
        if #receiveQueue == 0 then return nil end
        local item = table.remove(receiveQueue, 1)
        return item.sender, item.message, "bankos_secure_v1"
    end,
}

local fakeSessionServer = {}
function fakeSessionServer:acceptHello()
    return {
        protocol = "bankos_secure_v1",
        type = "welcome",
        session_id = "server-session",
    }
end
function fakeSessionServer:open()
    return { operation = "ping" }, {
        device_id = "dev-rednet-smoke",
        device_role = "atm",
        session_id = "server-session",
    }
end
function fakeSessionServer:seal(sessionId, payload, messageType)
    return {
        protocol = "bankos_secure_v1",
        type = "data",
        session_id = sessionId,
        sequence = 1,
        message_type = messageType,
        result = payload.result,
    }
end
function fakeSessionServer:close() return true end

local server = RednetServer.new({
    sessionServer = fakeSessionServer,
    handler = function(request, principal)
        assert(request.operation == "ping")
        assert(principal.device_role == "atm")
        return { result = "pong" }, "test.pong"
    end,
})
assert(server:openModems() == 1)
assert(server:handle(42, textutils.serializeJSON({
    protocol = "bankos_secure_v1",
    type = "hello",
})))
local welcome = textutils.unserializeJSON(sentMessages[#sentMessages].raw)
assert(welcome.type == "welcome")

assert(server:handle(42, textutils.serializeJSON({
    protocol = "bankos_secure_v1",
    type = "data",
    session_id = "server-session",
})))
local serverReply = textutils.unserializeJSON(sentMessages[#sentMessages].raw)
assert(serverReply.result == "pong" and serverReply.message_type == "test.pong")

local oversizedOk = server:handle(42, string.rep("x", 140001))
assert(not oversizedOk)

local fakeSessionClient = { closeCount = 0 }
function fakeSessionClient:begin()
    return { protocol = "bankos_secure_v1", type = "hello", counter = 1 }
end
function fakeSessionClient:finish(welcome)
    assert(welcome.accepted == true)
    return { session_id = "client-session" }
end
function fakeSessionClient:seal(payload, messageType)
    return {
        protocol = "bankos_secure_v1",
        type = "data",
        message_type = messageType,
        payload = payload,
    }
end
function fakeSessionClient:open(frame)
    if frame.session_id ~= "client-session" or frame.message_type ~= "test.reply" then
        return nil, "bad response fixture"
    end
    return { ok = true }, frame.message_type
end
function fakeSessionClient:close()
    self.closeCount = self.closeCount + 1
    return true
end

local client = RednetClient.new({
    sessionClient = fakeSessionClient,
    serverId = 99,
    timeout = 1,
})
local response, responseType = assert(client:request({ action = "ping" }, "test.request"))
assert(response.ok == true and responseType == "test.reply")
assert(client.connected == true)

answerDataRequests = false
local uncertain, uncertainError = client:request({ request_id = "stable-id-0001" }, "test.request")
assert(not uncertain and uncertainError:find("outcome unknown"))
assert(client.connected == false and fakeSessionClient.closeCount > 0)

client:close()
rednet, peripheral = savedRednet, savedPeripheral
print("Rednet transport smoke tests passed.")

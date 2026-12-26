-- NOVA ADMIN command dispatcher.
-- Authorization must succeed before any service-control operation is executed.
local Dispatcher = {}
Dispatcher.__index = Dispatcher

local function appendAudit(path, entry)
    local ok, err = pcall(function()
        local parent = fs.getDir(path)
        if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
        local h = fs.open(path, "a")
        if not h then error("cannot open dispatcher audit log") end
        h.writeLine(textutils.serializeJSON(entry))
        h.close()
    end)
    if not ok then return nil, tostring(err) end
    return true
end

function Dispatcher.new(options)
    options = options or {}
    assert(type(options.admin) == "table", "admin verifier required")
    assert(type(options.supervisor) == "table", "service supervisor required")
    local self = setmetatable({}, Dispatcher)
    self.admin = options.admin
    self.supervisor = options.supervisor
    self.auditPath = options.auditPath or "/data/admin_execution_audit.jsonl"
    self.clock = options.clock or function() return os.epoch("utc") end
    self.callbacks = options.callbacks or {}
    return self
end

function Dispatcher:execute(envelope)
    local authorized, authError = self.admin:authorize(envelope)
    if not authorized then
        appendAudit(self.auditPath, {
            at = self.clock(), command_id = type(envelope) == "table" and envelope.command_id or "unknown",
            result = "denied", reason = tostring(authError),
        })
        return nil, authError
    end

    local operation, target = authorized.operation, authorized.target
    local intentLogged, intentError = appendAudit(self.auditPath, {
        at = self.clock(), admin_id = authorized.admin_id,
        command_id = authorized.command_id, operation = operation,
        target = target, result = "intent",
    })
    if not intentLogged then return nil, "execution intent could not be audited: " .. tostring(intentError) end

    local result, detail

    if operation == "process.list" then
        result = self.supervisor:status()
    elseif operation == "process.status" then
        result, detail = self.supervisor:status(target)
    elseif operation == "process.stop" then
        result, detail = self.supervisor:stop(target, "NOVA ADMIN command " .. authorized.command_id)
    elseif operation == "process.force_stop" then
        result, detail = self.supervisor:forceStop(target, "NOVA ADMIN command " .. authorized.command_id)
    elseif operation == "process.restart" then
        result, detail = self.supervisor:restart(target)
    elseif operation == "session.terminate" then
        if type(self.callbacks.terminateSession) ~= "function" then
            result, detail = nil, "session termination service is not configured"
        else
            result, detail = self.callbacks.terminateSession(target, authorized.params)
        end
    elseif operation == "user.enroll.approve" or operation == "user.disable"
        or operation == "user.enable" or operation == "user.revoke" then
        if type(self.callbacks.userRegistry) ~= "function" then
            result, detail = nil, "user registry is not configured"
        else
            result, detail = self.callbacks.userRegistry(operation, target, authorized.params, authorized)
        end
    elseif operation == "device.enroll.approve" or operation == "device.disable"
        or operation == "device.enable" or operation == "device.revoke" then
        if type(self.callbacks.deviceRegistry) ~= "function" then
            result, detail = nil, "device registry is not configured"
        else
            result, detail = self.callbacks.deviceRegistry(operation, target, authorized.params, authorized)
        end
    elseif operation == "system.shutdown" or operation == "system.reboot" then
        if type(self.callbacks.systemControl) ~= "function" then
            result, detail = nil, "system control callback is not configured"
        else
            result, detail = self.callbacks.systemControl(operation, authorized.params)
        end
    elseif operation == "admin.credential.grant" or operation == "admin.credential.revoke" then
        if type(self.callbacks.adminRegistry) ~= "function" then
            result, detail = nil, "administrator registry callback is not configured"
        else
            result, detail = self.callbacks.adminRegistry(operation, authorized.params, authorized)
        end
    else
        result, detail = nil, "operation is not implemented by dispatcher"
    end

    local succeeded = result ~= nil and result ~= false
    local logged, logError = appendAudit(self.auditPath, {
        at = self.clock(), admin_id = authorized.admin_id,
        command_id = authorized.command_id, operation = operation,
        target = target, result = succeeded and "executed" or "failed",
        detail = tostring(detail or ""),
    })
    if not logged then return nil, "execution audit failed: " .. tostring(logError) end
    if not succeeded then return nil, detail or "operation failed" end
    return result, detail
end

return Dispatcher

-- BankOS cooperative service supervisor.
-- Manages only handlers registered and started by BankOS. It cannot kill arbitrary Lua programs.
local Supervisor = {}
Supervisor.__index = Supervisor

local function now()
    return os.epoch and os.epoch("utc") or math.floor(os.clock() * 1000)
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return true end
    return pcall(fn, ...)
end

local function audit(path, event)
    if not path then return end
    local ok, err = pcall(function()
        local parent = fs.getDir(path)
        if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
        local h = fs.open(path, "a")
        if not h then error("cannot open audit log") end
        h.writeLine(textutils.serializeJSON(event))
        h.close()
    end)
    if not ok then return nil, tostring(err) end
    return true
end

function Supervisor.new(options)
    options = options or {}
    local self = setmetatable({}, Supervisor)
    self.services = {}
    self.auditPath = options.auditPath or "/data/service_audit.jsonl"
    self.maxEventsPerTick = options.maxEventsPerTick or 64
    self.running = false
    self.stopping = false
    self.installationId = options.installationId or "unconfigured"
    return self
end

function Supervisor:_record(action, service, detail)
    local result, err = audit(self.auditPath, {
        at = now(),
        installation_id = self.installationId,
        action = action,
        service_id = service and service.id or "system",
        state = service and service.state or "unknown",
        detail = tostring(detail or ""),
    })
    if not result then return nil, "audit write failed: " .. tostring(err) end
    return true
end

function Supervisor:register(id, definition)
    if type(id) ~= "string" or not id:match("^[%w_%-]+$") or #id > 48 then
        return nil, "invalid service id"
    end
    if self.services[id] then return nil, "service already registered" end
    if type(definition) ~= "table" or type(definition.start) ~= "function" then
        return nil, "service definition requires a start function"
    end
    if definition.critical == true and (id == "updater" or id == "bootloader") then
        return nil, "boot and updater services cannot be managed as ordinary workers"
    end
    self.services[id] = {
        id = id,
        start = definition.start,
        enabled = definition.enabled ~= false,
        critical = definition.critical == true,
        state = "stopped",
        started_at = nil,
        heartbeat_at = nil,
        restart_count = 0,
        last_error = nil,
        handler = nil,
        onStop = definition.onStop,
        generation = 0,
    }
    return true
end

function Supervisor:start(id)
    local service = self.services[id]
    if not service then return nil, "unknown service" end
    if service.critical then return nil, "critical boot services are outside supervisor control" end
    if not service.enabled then return nil, "service is disabled" end
    if service.state == "running" then return true, "already running" end

    local ok, handler = pcall(service.start, {
        service_id = id,
        generation = service.generation + 1,
        heartbeat = function() service.heartbeat_at = now() end,
        isStopping = function() return self.stopping or service.state ~= "running" end,
    })
    if not ok then
        service.state = "failed"
        service.last_error = tostring(handler)
        self:_record("start_failed", service, service.last_error)
        return nil, service.last_error
    end
    if type(handler) ~= "function" then
        service.state = "failed"
        service.last_error = "start() must return an event handler function"
        self:_record("start_failed", service, service.last_error)
        return nil, service.last_error
    end

    service.handler = handler
    service.state = "running"
    service.started_at = now()
    service.heartbeat_at = service.started_at
    service.last_error = nil
    service.generation = service.generation + 1
    local logged, logError = self:_record("started", service)
    if not logged then
        service.state = "failed"
        service.handler = nil
        return nil, logError
    end
    return true
end

function Supervisor:stop(id, reason)
    local service = self.services[id]
    if not service then return nil, "unknown service" end
    if service.critical then return nil, "critical boot services cannot be stopped remotely" end
    if service.state ~= "running" then return true, "not running" end
    service.state = "stopping"
    local ok, err = safeCall(service.onStop, reason or "administrative stop")
    service.handler = nil
    service.state = "stopped"
    service.heartbeat_at = nil
    local logged, logError = self:_record("stopped", service, ok and reason or err)
    if not logged then return nil, logError end
    if not ok then return nil, "service stop hook failed: " .. tostring(err) end
    return true
end

function Supervisor:forceStop(id, reason)
    local service = self.services[id]
    if not service then return nil, "unknown service" end
    if service.critical then return nil, "critical boot services cannot be force-stopped" end
    -- This discards only BankOS' registered event handler. It cannot interrupt
    -- a handler while it is executing; handlers must never block on pullEvent.
    service.handler = nil
    service.state = "stopped"
    service.heartbeat_at = nil
    local logged, logError = self:_record("force_stopped", service, reason or "administrative force stop")
    if not logged then return nil, logError end
    return true, "handler detached; no arbitrary process was killed"
end

function Supervisor:restart(id)
    local service = self.services[id]
    if not service then return nil, "unknown service" end
    if service.critical then return nil, "critical boot services cannot be restarted remotely" end
    if service.state == "running" then
        local ok, err = self:stop(id, "restart")
        if not ok then return nil, err end
    end
    service.restart_count = service.restart_count + 1
    return self:start(id)
end

function Supervisor:setEnabled(id, enabled)
    local service = self.services[id]
    if not service then return nil, "unknown service" end
    if service.critical then return nil, "critical boot services cannot be disabled" end
    if type(enabled) ~= "boolean" then return nil, "enabled must be boolean" end
    if not enabled and service.state == "running" then
        local ok, err = self:stop(id, "disabled")
        if not ok then return nil, err end
    end
    service.enabled = enabled
    return self:_record(enabled and "enabled" or "disabled", service)
end

function Supervisor:status(id)
    local function snapshot(s)
        return {
            id = s.id, state = s.state, enabled = s.enabled, critical = s.critical,
            started_at = s.started_at, heartbeat_at = s.heartbeat_at,
            restart_count = s.restart_count, last_error = s.last_error,
            generation = s.generation,
        }
    end
    if id then
        local service = self.services[id]
        if not service then return nil, "unknown service" end
        return snapshot(service)
    end
    local result = {}
    for name, service in pairs(self.services) do result[#result + 1] = snapshot(service) end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

function Supervisor:dispatch(event, ...)
    if type(event) ~= "string" then return nil, "invalid event" end
    local args = {...}
    local handled = 0
    for _, service in pairs(self.services) do
        if service.state == "running" and service.handler then
            local ok, result = pcall(service.handler, event, table.unpack(args))
            service.heartbeat_at = now()
            handled = handled + 1
            if not ok then
                service.last_error = tostring(result)
                service.handler = nil
                service.state = "failed"
                self:_record("runtime_failed", service, service.last_error)
            elseif result == "stop" then
                self:stop(service.id, "handler requested stop")
            end
        end
    end
    return handled
end

function Supervisor:run()
    if self.running then return nil, "supervisor already running" end
    self.running = true
    self.stopping = false
    while self.running and not self.stopping do
        local event = { os.pullEventRaw() }
        self:dispatch(table.unpack(event))
        if event[1] == "terminate" then
            self.stopping = true
        end
    end
    for id, service in pairs(self.services) do
        if service.state == "running" then self:stop(id, "supervisor shutdown") end
    end
    self.running = false
    return true
end

function Supervisor:shutdown()
    self.stopping = true
    self.running = false
    return true
end

return Supervisor

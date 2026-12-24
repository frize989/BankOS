-- Supervisor in-game smoke test. Run on a disposable CC:Tweaked computer.
local Supervisor = dofile("/lib/supervisor.lua")
local path = "/data/supervisor_smoke_audit.jsonl"
if fs.exists(path) then fs.delete(path) end
local manager = Supervisor.new({ auditPath = path, installationId = "test-install" })
local calls = { started = 0, events = 0, stopped = 0 }

assert(manager:register("test_worker", {
    start = function(ctx)
        calls.started = calls.started + 1
        return function(event, value)
            calls.events = calls.events + 1
            if event == "test_stop" then return "stop" end
            if event == "test_value" then assert(value == 42) end
        end
    end,
    onStop = function() calls.stopped = calls.stopped + 1 end,
}))
assert(manager:register("critical_worker", {
    critical = true,
    start = function() return function() end end,
}))
assert(manager:start("test_worker"))
assert(manager:dispatch("test_value", 42) == 1)
assert(manager:status("test_worker").state == "running")
assert(manager:stop("test_worker", "test complete"))
assert(calls.started == 1 and calls.events == 1 and calls.stopped == 1)
local blocked, reason = manager:stop("critical_worker")
assert(not blocked and reason:find("critical"))
assert(manager:restart("test_worker"))
assert(calls.started == 2)
assert(manager:forceStop("test_worker", "test force stop"))
assert(manager:status("test_worker").state == "stopped")
fs.delete(path)
print("Supervisor smoke tests passed.")

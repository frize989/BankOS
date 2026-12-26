-- Dispatcher smoke test with a deliberately fake verifier.
local Supervisor = dofile("/lib/supervisor.lua")
local Dispatcher = dofile("/lib/admin_dispatch.lua")
local auditPath = "/data/admin_dispatch_smoke.jsonl"
if fs.exists(auditPath) then fs.delete(auditPath) end

local supervisor = Supervisor.new({ auditPath = auditPath, installationId = "dispatch-test" })
assert(supervisor:register("worker_a", {
    start = function() return function() end end,
}))
assert(supervisor:start("worker_a"))

local verifier = {
    authorize = function(_, envelope)
        if envelope.valid ~= true then return nil, "denied in test" end
        return {
            admin_id = "admin-test", command_id = "cmd-test",
            operation = envelope.operation, target = envelope.target or "",
            params = envelope.params or {},
        }
    end,
}
local deviceOperation
local dispatcher = Dispatcher.new({
    admin = verifier,
    supervisor = supervisor,
    auditPath = auditPath,
    callbacks = {
        deviceRegistry = function(operation, target, params, authorized)
            deviceOperation = {
                operation = operation, target = target,
                assigned_role = params.assigned_role,
                admin_id = authorized.admin_id,
            }
            return { device_id = target, status = "active" }
        end,
    },
})

local denied = dispatcher:execute({ valid = false, operation = "process.stop", target = "worker_a" })
assert(not denied and supervisor:status("worker_a").state == "running")
local stopped = dispatcher:execute({ valid = true, operation = "process.stop", target = "worker_a" })
assert(stopped and supervisor:status("worker_a").state == "stopped")
local missing = dispatcher:execute({ valid = true, operation = "process.force_stop", target = "missing" })
assert(not missing)

local approved = dispatcher:execute({
    valid = true,
    operation = "device.enroll.approve",
    target = "dev-test-device",
    params = { assigned_role = "atm" },
})
assert(approved and deviceOperation.operation == "device.enroll.approve")
assert(deviceOperation.target == "dev-test-device" and deviceOperation.assigned_role == "atm")
assert(deviceOperation.admin_id == "admin-test")

fs.delete(auditPath)
print("Admin dispatcher smoke tests passed.")

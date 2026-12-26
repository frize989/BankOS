-- Device registry smoke test. Uses public RFC 8032 / RFC 7748 test-vector keys.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Registry = dofile("/lib/device_registry.lua")
local path = "/data/device_registry_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end

local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
local registry = Registry.new({
    database = db, crypto = Crypto, installationId = "enroll-smoke",
    clock = function() return 1700000000000 end,
    authorize = function(actor, permission)
        return actor.grants and actor.grants[permission] == true
    end,
})
local request = {
    installation_id = "enroll-smoke",
    ed25519_public_key = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
    x25519_public_key = "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381f4eba4a98eaa9b4e6a",
    requested_role = "atm",
    computer_id = "42",
    software_version = "smoke",
    provisioning_id = "offline-provision-001",
    signature = "93b4d3057507d8b4e365b698855a1076c0e11704468c3ddf79e57aa9b11242203eceecc44cb4925650c7da4cac461266563cda4a8167b86b6ff3240ed4ea8f0a",
}
local submitted = assert(registry:submitEnrollment(request))
assert(submitted.status == "pending" and submitted.duplicate == false)
local duplicate = assert(registry:submitEnrollment(request))
assert(duplicate.status == "pending" and duplicate.duplicate == true)

local device = assert(registry:get(submitted.device_id))
assert(device.status == "pending" and device.assigned_role == nil)
local actor = {
    user_id = "primary_admin", device_id = "server", session_id = "admin-session",
    grants = { ["device.enroll.approve"] = true, ["device.disable"] = true,
        ["device.enable"] = true, ["device.revoke"] = true },
}
local approved = assert(registry:approve(submitted.device_id, "atm", actor))
assert(approved.status == "active" and approved.assigned_role == "atm")
assert(registry:get(submitted.device_id).auth_epoch == 1)
local networkCounters = assert(db:get("network_device_counters", submitted.device_id))
assert(networkCounters.last_client_counter == 0 and networkCounters.server_counter == 0)
assert(registry:setStatus(submitted.device_id, "disabled", actor, "test"))
assert(registry:get(submitted.device_id).auth_epoch == 2)
assert(registry:setStatus(submitted.device_id, "active", actor, "test enable"))
assert(registry:get(submitted.device_id).auth_epoch == 3)
assert(registry:setStatus(submitted.device_id, "revoked", actor, "test revoke"))
assert(registry:get(submitted.device_id).auth_epoch == 4)
local reenable, reenableError = registry:setStatus(submitted.device_id, "active", actor)
assert(not reenable and reenableError:find("revoked"))
local pending = assert(registry:listPending())
assert(#pending == 0)

fs.delete(path)
print("Device registry smoke tests passed.")

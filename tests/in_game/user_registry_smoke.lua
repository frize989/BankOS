-- User registry lifecycle smoke test. Disposable CC:Tweaked computer only.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local Registry = dofile("/lib/user_registry.lua")
local path = "/data/user_registry_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end
local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
local registry = Registry.new({
    database = db, crypto = Crypto, installationId = "user-registry-smoke",
    clock = function() return 1700000000000 end,
})
local credential = {
    user_id = "customer_smoke",
    display_name = "Smoke Customer",
    requested_role = "customer",
    salt = string.rep("1", 32),
    iterations = 10000,
    stored_key = string.rep("2", 64),
    server_key = string.rep("3", 64),
}
local pending = assert(registry:submitCredential(credential))
assert(pending.status == "pending")
assert(#assert(registry:listPending()) == 1)

local nonPrimary, nonPrimaryError = registry:approve("customer_smoke", "customer", {
    primary = false, admin_id = "delegated-admin",
})
assert(not nonPrimary and nonPrimaryError:find("primary"))

local mismatch, mismatchError = registry:approve("customer_smoke", "banker", {
    primary = true, admin_id = "primary-admin",
})
assert(not mismatch and mismatchError:find("match"))

local approved = assert(registry:approve("customer_smoke", "customer", {
    primary = true, admin_id = "primary-admin",
}))
assert(approved.status == "active" and approved.role == "customer")
assert(#assert(registry:listPending()) == 0)
assert(registry:get("customer_smoke").auth_epoch == 1)

assert(registry:setStatus("customer_smoke", "disabled", {
    primary = true, admin_id = "primary-admin",
}, "test disable"))
assert(registry:get("customer_smoke").auth_epoch == 2)
assert(registry:setStatus("customer_smoke", "active", {
    primary = true, admin_id = "primary-admin",
}, "test enable"))
assert(registry:get("customer_smoke").auth_epoch == 3)
assert(registry:setStatus("customer_smoke", "revoked", {
    primary = true, admin_id = "primary-admin",
}, "test revoke"))
assert(registry:get("customer_smoke").auth_epoch == 4)
local revived, revivedError = registry:setStatus("customer_smoke", "active", {
    primary = true, admin_id = "primary-admin",
}, "must fail")
assert(not revived and revivedError:find("revoked"))

fs.delete(path)
print("User registry lifecycle smoke tests passed.")

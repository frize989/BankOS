-- Registry bootstrap smoke test. Uses only public RFC 8032 test vector material.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Registry = dofile("/lib/admin_registry.lua")
local path = "/data/admin_registry_smoke.json"
local audit = "/data/admin_registry_smoke_audit.jsonl"
if fs.exists(path) then fs.delete(path) end
if fs.exists(audit) then fs.delete(audit) end

local registry = Registry.new({
    crypto = Crypto, path = path, auditPath = audit,
    installationId = "smoke-install", clock = function() return 1700000000000 end,
})
assert(registry:status().initialized == false)

local publicKey = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
local rejected = registry:bootstrapPrimary(publicKey, "wrong phrase")
assert(not rejected)
local primary = assert(registry:bootstrapPrimary(publicKey, "INITIALIZE NOVA ADMIN ON THIS COMPUTER"))
assert(primary.admin_id:match("^admin%-"))
assert(registry:status().initialized == true)

local delegatedKey = "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"
local forgedGrant = registry:grant({ primary = false, admin_id = "helper" }, "helper01", delegatedKey, { ["process.list"] = true })
assert(not forgedGrant)
local primaryActor = { primary = true, admin_id = primary.admin_id }
assert(registry:grant(primaryActor, "helper01", delegatedKey, { ["process.list"] = true, ["process.status"] = true }))
assert(registry:revoke(primaryActor, "helper01", "test revoke"))
assert(registry:revoke(primaryActor, "helper01", "repeat revoke"))
local cannotRevokePrimary = registry:revoke(primaryActor, primary.admin_id, "must require recovery")
assert(not cannotRevokePrimary)

fs.delete(path)
fs.delete(audit)
print("Admin registry smoke tests passed.")

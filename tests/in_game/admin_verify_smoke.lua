-- NOVA ADMIN signature/replay smoke test.
-- The RFC 8032 private seed below is PUBLIC TEST VECTOR MATERIAL ONLY.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Admin = dofile("/lib/admin.lua")

local registryPath = "/data/admin_verify_smoke_registry.json"
local replayPath = "/data/admin_verify_smoke_replay.json"
local auditPath = "/data/admin_verify_smoke_audit.jsonl"
for _, path in ipairs({registryPath, replayPath, auditPath}) do
    if fs.exists(path) then fs.delete(path) end
end

local publicKey = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
local registry = {
    format = 1,
    installation_id = "smoke-install",
    admins = {
        ["admin-test"] = {
            public_key = publicKey,
            primary = true,
            revoked = false,
            permissions = {},
        },
    },
}
local h = fs.open(registryPath, "w")
h.write(textutils.serializeJSON(registry))
h.close()

local admin = Admin.new({
    crypto = Crypto,
    installationId = "smoke-install",
    registryPath = registryPath,
    replayPath = replayPath,
    auditPath = auditPath,
    clock = function() return 1700000001000 end,
})

local command = {
    installation_id = "smoke-install",
    admin_id = "admin-test",
    command_id = "smoke-command-0001",
    issued_at = 1700000000000,
    expires_at = 1700000005000,
    operation = "process.list",
    target = "",
    params_json = "{}",
    confirmation = "",
    signature = "e30b19d6dd96f315c35c4daf349c818d303bef227843c408dcea0827f7ec099f651e89133be1821f069d662b729827fe21c5c53589f2b7ecfd7107d71be1280f",
}
local authorized = assert(admin:authorize(command))
assert(authorized.admin_id == "admin-test")
assert(authorized.operation == "process.list")


local approvalCommand = {
    installation_id = "smoke-install",
    admin_id = "admin-test",
    command_id = "device-approve-smoke",
    issued_at = 1700000000000,
    expires_at = 1700000005000,
    operation = "device.enroll.approve",
    target = "dev-test-device",
    params_json = '{"assigned_role":"atm"}',
    confirmation = "",
    signature = "fd909801d2080c2a4c77adb285f14bb4cec8eec60eb4437c3ae6a10a86deb4c9a0d04823e9f8577606903ad9c9fee1e6f59a466c22879668bd436a7deac0260e",
}
local approval = assert(admin:authorize(approvalCommand))
assert(approval.primary == true)
assert(approval.operation == "device.enroll.approve")
assert(approval.params.assigned_role == "atm")

local replayed, replayError = admin:authorize(command)
assert(not replayed and replayError:find("replayed"))

local expired = {}
for key, value in pairs(command) do expired[key] = value end
expired.command_id = "another-command"
expired.issued_at = 1699999900000
expired.expires_at = 1699999950000
local expiredResult, expiredError = admin:authorize(expired)
assert(not expiredResult and expiredError:find("expired"))

local unsupported = {}
for key, value in pairs(command) do unsupported[key] = value end
unsupported.command_id = "unsupported-command"
unsupported.operation = "process.delete_everything"
local unsupportedResult, unsupportedError = admin:authorize(unsupported)
assert(not unsupportedResult and unsupportedError:find("unsupported"))

for _, path in ipairs({registryPath, replayPath, auditPath}) do
    if fs.exists(path) then fs.delete(path) end
end
print("NOVA ADMIN signature/replay smoke tests passed.")

-- Read-only view of pending user credentials.
if not fs.exists("/config/bankos-server.lua") then error("Missing /config/bankos-server.lua.") end
local config = dofile("/config/bankos-server.lua")
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local database, err = Database.open({ crypto = Crypto, path = config.database_path or "/data/bankos.journal" })
if not database then error(tostring(err)) end
local Registry = dofile("/lib/user_registry.lua")
local registry = Registry.new({ database = database, crypto = Crypto, installationId = config.installation_id })
local rows, listError = registry:listPending()
if not rows then error(tostring(listError)) end
table.sort(rows, function(a, b) return a.user_id < b.user_id end)
print("NOVA BANKOS — PENDING USER CREDENTIALS")
print("Pending: " .. tostring(#rows))
for index, user in ipairs(rows) do
    print("")
    print("[" .. tostring(index) .. "] " .. tostring(user.user_id))
    print("Display name: " .. tostring(user.display_name))
    print("Requested role: " .. tostring(user.requested_role))
    print("PBKDF2 iterations: " .. tostring(user.iterations))
    print("Status: " .. tostring(user.status))
end
print("")
print("Verifier records are secret authentication material. Do not copy or publish this output.")

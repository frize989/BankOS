-- Read-only view of pending device enrollment requests.
if not fs.exists("/config/bankos-server.lua") then
    error("Missing /config/bankos-server.lua; configure the installation first.")
end
local config = dofile("/config/bankos-server.lua")
if type(config) ~= "table" or type(config.installation_id) ~= "string" then
    error("Invalid server installation configuration.")
end

local Crypto = dofile("/lib/crypto.lua")
local ready, cryptoError = Crypto.init()
if not ready then error("Crypto provider unavailable: " .. tostring(cryptoError)) end

local Database = dofile("/lib/database.lua")
local database, databaseError = Database.open({
    crypto = Crypto,
    path = config.database_path or "/data/bankos.journal",
})
if not database then error("BankOS database unavailable: " .. tostring(databaseError)) end

local Registry = dofile("/lib/device_registry.lua")
local registry = Registry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
    authorize = function() return false, "read-only view does not authorize actions" end,
})
local rows, listError = registry:listPending()
if not rows then error("Cannot list pending requests: " .. tostring(listError)) end

table.sort(rows, function(a, b) return a.id < b.id end)
print("NOVA BANKOS — PENDING DEVICE ENROLLMENTS")
print("Pending requests: " .. tostring(#rows))
for index, device in ipairs(rows) do
    print("")
    print("[" .. tostring(index) .. "] " .. tostring(device.id))
    print("Requested role: " .. tostring(device.requested_role))
    print("Computer ID (metadata only): " .. tostring(device.computer_id))
    print("Software version: " .. tostring(device.software_version))
    print("Provisioning ID: " .. tostring(device.provisioning_id))
    print("Submitted at (epoch ms): " .. tostring(device.submitted_at))
    print("State: " .. tostring(device.status))
end
print("")
print("This command is read-only. Approve only after independently checking the device request.")

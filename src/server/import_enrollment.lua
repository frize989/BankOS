-- Import an offline-signed device enrollment request into the pending registry.
-- This never approves or activates a device.
-- Copy the request JSON into /data/enrollments/ before running this script.
if not fs.exists("/config/bankos-server.lua") then
    error("Missing /config/bankos-server.lua; configure the installation first.")
end
local config = dofile("/config/bankos-server.lua")
if type(config) ~= "table" or type(config.installation_id) ~= "string" then
    error("Invalid server installation configuration.")
end

fs.makeDir("/data/enrollments")
write("Enrollment filename (for example atm-lobby-01.json): ")
local filename = read()
if type(filename) ~= "string" or not filename:match("^[%w_%-]+%.json$") then
    error("Use a simple filename containing only letters, numbers, underscore, or hyphen.")
end
local path = "/data/enrollments/" .. filename
if not fs.exists(path) then error("Enrollment file not found: " .. path) end

local file = fs.open(path, "r")
if not file then error("Cannot open enrollment file.") end
local encoded = file.readAll()
file.close()
if type(encoded) ~= "string" or #encoded > 16384 then
    error("Enrollment request is empty or too large.")
end
local decodedOk, request = pcall(textutils.unserializeJSON, encoded)
if not decodedOk or type(request) ~= "table" then
    error("Enrollment file is not valid JSON.")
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
local readOnly, recoveryError = database:isReadOnly()
if readOnly then error("BankOS database is read-only: " .. tostring(recoveryError)) end

local DeviceRegistry = dofile("/lib/device_registry.lua")
local registry = DeviceRegistry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
    authorize = function() return false, "local import tool cannot approve devices" end,
})
local result, submitError = registry:submitEnrollment(request)
if not result then error("Enrollment rejected: " .. tostring(submitError)) end

print("Enrollment request accepted.")
print("Device ID: " .. result.device_id)
print("Status: " .. result.status)
print("Duplicate: " .. tostring(result.duplicate))
print("The device is NOT active. Use a primary-signed NOVA ADMIN approval command.")

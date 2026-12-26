-- Import an offline-provisioned user verifier into pending state.
-- This is a local file operation and never activates the user.
if not fs.exists("/config/bankos-server.lua") then
    error("Missing /config/bankos-server.lua; configure the installation first.")
end
local config = dofile("/config/bankos-server.lua")
if type(config) ~= "table" or type(config.installation_id) ~= "string" then
    error("Invalid server installation configuration.")
end

fs.makeDir("/data/user-enrollments")
write("Credential bundle filename (for example customer-001.json): ")
local filename = read()
if type(filename) ~= "string" or not filename:match("^[%w_%-]+%.json$") then
    error("Use a simple filename containing only letters, numbers, underscore, or hyphen.")
end
local path = "/data/user-enrollments/" .. filename
if not fs.exists(path) then error("Credential bundle not found: " .. path) end
local file = fs.open(path, "r")
if not file then error("Cannot open credential bundle.") end
local encoded = file.readAll()
file.close()
if type(encoded) ~= "string" or #encoded > 8192 then error("Credential bundle is empty or too large.") end
local decodedOk, record = pcall(textutils.unserializeJSON, encoded)
if not decodedOk or type(record) ~= "table" or record.format ~= 1 then
    error("Invalid NOVA credential bundle.")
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
if database:isReadOnly() then error("BankOS database is read-only; import stopped.") end

local Registry = dofile("/lib/user_registry.lua")
local registry = Registry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
})
local result, importError = registry:submitCredential(record)
if not result then error("User credential import rejected: " .. tostring(importError)) end
print("User credential imported.")
print("User ID: " .. result.user_id)
print("Requested role: " .. result.requested_role)
print("Status: " .. result.status)
print("It is NOT active. Review it and approve it with a primary-signed NOVA ADMIN command.")

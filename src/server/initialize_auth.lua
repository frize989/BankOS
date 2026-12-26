-- Explicit first-install initialization for the user authentication counter.
-- Run once on a new BankOS server: lua src/server/initialize_auth.lua
if not fs.exists("/config/bankos-server.lua") then
    error("Missing /config/bankos-server.lua; configure the installation first.")
end
local config = dofile("/config/bankos-server.lua")
if type(config) ~= "table" or type(config.installation_id) ~= "string"
    or config.installation_id:match("^REPLACE") then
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
if database:isReadOnly() then error("BankOS database is read-only; authentication setup stopped.") end

local Auth = dofile("/lib/auth_service.lua")
local initialized, initializeError = Auth.initialize(database)
if not initialized then error("Authentication initialization failed: " .. tostring(initializeError)) end
print("NOVA user authentication initialized.")
print("A durable one-time challenge counter is now stored in the central journal.")

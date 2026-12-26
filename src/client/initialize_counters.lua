-- Explicit first-install initializer for device-local network counters.
-- Run once on a new endpoint: lua src/client/initialize_counters.lua
if not fs.exists("/config/bankos-client.lua") then
    error("Missing /config/bankos-client.lua; configure the device first.")
end
local configOk, config = pcall(dofile, "/config/bankos-client.lua")
if not configOk or type(config) ~= "table" then error("Invalid client configuration: " .. tostring(config)) end
local path = config.counter_database_path or "/data/network-counters.journal"

if type(path) ~= "string" or path == "" or path:sub(1, 1) ~= "/" then
    error("counter_database_path must be an absolute CC:Tweaked path")
end

if fs.exists(path) then
    print("Refusing to overwrite an existing counter journal.")
    print("If this is an existing device, inspect its journal; never reset counters to reconnect.")
    return
end

print("This creates a NEW empty network counter journal for this device.")
write("Type INITIALIZE NETWORK COUNTERS to continue: ")
local confirmation = read()
if confirmation ~= "INITIALIZE NETWORK COUNTERS" then
    print("Initialization cancelled.")
    return
end

local Crypto = dofile("/lib/crypto.lua")
local ready, cryptoError = Crypto.init()
if not ready then error("Crypto provider unavailable: " .. tostring(cryptoError)) end

local Database = dofile("/lib/database.lua")
local CounterStore = dofile("/lib/network_counter_store.lua")

local database, databaseError = Database.open({
    crypto = Crypto,
    path = path,
    create = true,
})
if not database then error("Cannot initialize counter journal: " .. tostring(databaseError)) end

local initialized, initializeError = CounterStore.initialize(database)
if not initialized then error("Cannot initialize network counters: " .. tostring(initializeError)) end

print("Network counter journal initialized.")
print("Path: " .. path)
print("Do not delete, restore, or copy this journal to another device.")

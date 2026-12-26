-- Explicit migration adding a durable idempotency request counter.
-- Preserves existing handshake counters; does not reset or replace the journal.
-- Run once on a client that was installed before request ID generation was added.
if not fs.exists("/config/bankos-client.lua") then
    error("Missing /config/bankos-client.lua; configure the device first.")
end
local configOk, config = pcall(dofile, "/config/bankos-client.lua")
if not configOk or type(config) ~= "table" then error("Invalid client configuration: " .. tostring(config)) end
local path = config.counter_database_path or "/data/network-counters.journal"
if type(path) ~= "string" or path == "" or path:sub(1, 1) ~= "/" then
    error("counter_database_path must be an absolute CC:Tweaked path")
end
if not fs.exists(path) then error("Network counter journal is missing; do not create or reset it here.") end

local Crypto = dofile("/lib/crypto.lua")
local ready, cryptoError = Crypto.init()
if not ready then error("Crypto provider unavailable: " .. tostring(cryptoError)) end

local Database = dofile("/lib/database.lua")
local database, databaseError = Database.open({ crypto = Crypto, path = path })
if not database then error("Cannot open existing counter journal: " .. tostring(databaseError)) end
if database:isReadOnly() then error("Counter journal is read-only; migration refused.") end

local CounterStore = dofile("/lib/network_counter_store.lua")
local store, storeError = CounterStore.new(database)
if not store then error("Counter store unavailable: " .. tostring(storeError)) end
local before = assert(store:status())
if before.request_counter ~= nil then
    print("Request counter already exists; no changes made.")
    return
end

print("This migration adds request_counter=0 and preserves both handshake counters.")
print("It does not reset device identity or existing client/server counters.")
write("Type MIGRATE REQUEST COUNTER to continue: ")
if read() ~= "MIGRATE REQUEST COUNTER" then
    print("Migration cancelled.")
    return
end

local migrated, migrationError = store:migrateRequestCounter()
if not migrated then error("Counter migration failed: " .. tostring(migrationError)) end
local after = assert(store:status())
print("Request counter migration completed.")
print("Client handshake counter: " .. tostring(after.client_counter))
print("Server handshake counter: " .. tostring(after.server_counter))
print("Request counter: " .. tostring(after.request_counter))

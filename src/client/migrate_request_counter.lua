-- Explicit migration adding a durable idempotency request counter.
-- Preserves existing handshake counters; does not reset or replace the journal.
-- Run once on a client that was installed before request ID generation was added.
local path = "/data/network-counters.journal"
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

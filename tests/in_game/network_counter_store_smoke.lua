-- Durable network counter store smoke test. Uses a disposable journal.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local CounterStore = dofile("/lib/network_counter_store.lua")
local path = "/data/network_counter_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end

local database = assert(Database.open({ crypto = Crypto, path = path, create = true }))
assert(CounterStore.initialize(database))
local store = assert(CounterStore.new(database))
assert(store:next() == 1)
assert(store:next() == 2)
assert(store:acceptServer(4) == true)

local status = assert(store:status())
assert(status.client_counter == 2 and status.server_counter == 4)
assert(status.request_counter == 0)
assert(store:nextRequestId("dev-0123456789abcdef01234567") == "req-0123456789abcdef01234567-1")
assert(store:nextRequestId("dev-0123456789abcdef01234567") == "req-0123456789abcdef01234567-2")

local reopened = assert(Database.open({ crypto = Crypto, path = path }))
local reopenedStore = assert(CounterStore.new(reopened))
assert(reopenedStore:next() == 3)
local replayed, replayError = reopenedStore:acceptServer(4)
assert(not replayed and replayError:find("replayed"))
assert(reopenedStore:acceptServer(5) == true)
assert(reopenedStore:nextRequestId("dev-0123456789abcdef01234567") == "req-0123456789abcdef01234567-3")

-- Simulate a legacy journal record lacking request_counter, then migrate
-- without resetting either handshake counter.
assert(reopened:commit({
    { op = "put", table = "network_counters", key = "local",
      value = { client_counter = 3, server_counter = 5 } },
}, { type = "legacy_counter_fixture" }))
local legacyStore = assert(CounterStore.new(reopened))
local missingId, missingIdError = legacyStore:nextRequestId("dev-0123456789abcdef01234567")
assert(not missingId and missingIdError:find("migration"))
assert(legacyStore:migrateRequestCounter())
local migratedStatus = assert(legacyStore:status())
assert(migratedStatus.client_counter == 3 and migratedStatus.server_counter == 5)
assert(migratedStatus.request_counter == 0)
assert(legacyStore:nextRequestId("dev-0123456789abcdef01234567") == "req-0123456789abcdef01234567-1")

fs.delete(path)
print("Network counter store smoke tests passed.")

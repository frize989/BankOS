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

local reopened = assert(Database.open({ crypto = Crypto, path = path }))
local reopenedStore = assert(CounterStore.new(reopened))
assert(reopenedStore:next() == 3)
local replayed, replayError = reopenedStore:acceptServer(4)
assert(not replayed and replayError:find("replayed"))
assert(reopenedStore:acceptServer(5) == true)

fs.delete(path)
print("Network counter store smoke tests passed.")

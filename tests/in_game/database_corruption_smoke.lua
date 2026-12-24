-- Journal corruption recovery test. Disposable CC:Tweaked computer only.
local Crypto = dofile("/lib/crypto.lua")
assert(Crypto.init())
local Database = dofile("/lib/database.lua")
local path = "/data/database_corruption_smoke.journal"
if fs.exists(path) then error("test journal already exists; refusing to overwrite it") end

local missing, missingError = Database.open({ crypto = Crypto, path = path })
assert(not missing and missingError:find("explicit first%-install"))
assert(not fs.exists(path))

local empty = fs.open(path, "w")
assert(empty)
empty.close()
local emptyDb, emptyError = Database.open({ crypto = Crypto, path = path })
assert(emptyDb and emptyDb:isReadOnly())
assert(emptyError and emptyError:find("journal is empty"))
fs.delete(path)

local db = assert(Database.open({ crypto = Crypto, path = path, create = true }))
assert(db:commit({
    { op = "put", table = "test_records", key = "safe", value = { value = 123 } },
}, { type = "test_fixture" }))

local handle = fs.open(path, "a")
assert(handle)
handle.writeLine("{ definitely not valid json")
handle.close()

local recovered, recoveryError = Database.open({ crypto = Crypto, path = path })
assert(recovered)
assert(recovered:isReadOnly() == true)
assert(recoveryError and recoveryError:find("malformed journal record"))
assert(recovered:get("test_records", "safe").value == 123)
local blocked, blockedError = recovered:commit({
    { op = "put", table = "test_records", key = "unsafe", value = { value = 999 } },
}, { type = "must_not_commit" })
assert(not blocked and blockedError:find("read%-only recovery"))
assert(recovered:get("test_records", "unsafe") == nil)

fs.delete(path)
print("Database corruption recovery tests passed.")

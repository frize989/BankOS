-- Explicit first-install initialization for the central BankOS journal.
-- Run only once on a new server: lua src/server/initialize_database.lua
local path = "/data/bankos.journal"

if fs.exists(path) then
    print("Refusing to overwrite an existing BankOS database.")
    print("Use the documented recovery procedure; never initialize over existing data.")
    return
end

print("This creates a NEW empty central BankOS journal.")
print("It does not create administrator credentials, devices, accounts, or funds.")
write("Type CREATE NOVA BANK DATABASE to continue: ")
local confirmation = read()
if confirmation ~= "CREATE NOVA BANK DATABASE" then
    print("Initialization cancelled.")
    return
end

local Crypto = dofile("/lib/crypto.lua")
local ready, cryptoError = Crypto.init()
if not ready then error("Crypto provider unavailable: " .. tostring(cryptoError)) end

local Database = dofile("/lib/database.lua")
local database, databaseError = Database.open({
    crypto = Crypto,
    path = path,
    create = true,
})
if not database then error("Database initialization failed: " .. tostring(databaseError)) end

local readOnly, recoveryError = database:isReadOnly()
if readOnly then error("New database unexpectedly opened read-only: " .. tostring(recoveryError)) end

print("Empty BankOS database initialized at " .. path)
print("Keep this journal and its backups. Do not copy it between installations.")

-- In-game updater recovery smoke test.
-- Run only on a disposable test computer: it creates and removes two fixture files.

local originalPath = "/lib/bankos_recovery_fixture.lua"
local newPath = "/lib/bankos_new_fixture.lua"
local updateRoot = "/.update"

if fs.exists(updateRoot) then error("Refusing to run: /.update already exists", 0) end
if fs.exists(originalPath) or fs.exists(newPath) then
    error("Refusing to run: updater fixture path already exists", 0)
end

local function write(path, value)
    local handle = fs.open(path, "w")
    if not handle then error("Cannot create " .. path, 0) end
    handle.write(value)
    handle.close()
end

fs.makeDir("/.update/backup/lib")
write("/.update/backup" .. originalPath, "old-known-good")
write(originalPath, "partially-installed-new-version")
write(newPath, "new-file-from-interrupted-update")

local journal = {
    tag = "test-interrupted-release",
    files = {
        { path = "lib/bankos_recovery_fixture.lua", had_old = true },
        { path = "lib/bankos_new_fixture.lua", had_old = false },
    },
}
write("/.update/journal.json", textutils.serializeJSON(journal))

local updater = dofile("/lib/updater.lua")
local ok, err = updater.recover()
if not ok then error("Updater recovery failed: " .. tostring(err), 0) end

local restored = fs.open(originalPath, "r")
local restoredValue = restored.readAll()
restored.close()
if restoredValue ~= "old-known-good" then error("Original file was not restored", 0) end
if fs.exists(newPath) then error("New file was not removed during rollback", 0) end

fs.delete(originalPath)
if fs.exists(updateRoot) then fs.delete(updateRoot) end

print("Updater recovery smoke test passed.")
print("This verifies journal rollback only; run on a disposable test computer.")

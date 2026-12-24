-- Stable BankOS boot entrypoint. This file is not an ordinary update target.
term.clear()
term.setCursorPos(1, 1)
print("NOVA BANKOS")
print("Bootloader v1")
print("------------------------------")

local function report(label, message)
    term.setTextColor(colors.yellow)
    print(label .. ": " .. tostring(message))
    term.setTextColor(colors.white)
end

if fs.exists("/lib/updater.lua") then
    local ok, updater = pcall(dofile, "/lib/updater.lua")
    if ok and type(updater) == "table" and type(updater.run) == "function" then
        local runOk, result, detail = pcall(updater.run)
        if runOk and result then
            print("Updater: " .. tostring(detail or "checked"))
        else
            report("Update warning", runOk and detail or result)
        end
    else
        report("Updater unavailable", updater)
    end
else
    report("Updater missing", "install lib/updater.lua")
end

local recoveryRequired = fs.exists("/.update/journal.json")
if recoveryRequired then
    report("Recovery required", "an interrupted update could not be rolled back")
end

if fs.exists("/nova.lua") and not recoveryRequired then
    print("Starting NOVA...")
    dofile("/nova.lua")
else
    print("")
    if recoveryRequired then
        print("BankOS stopped to protect the installation.")
        print("Do not delete /.update/journal.json or its backup files.")
    else
        print("BankOS core is not installed yet.")
    end
    print("This computer is in safe maintenance mode.")
    print("No new bank database will be initialized.")
    print("")
    print("Press any key to shut down.")
    os.pullEvent("key")
end

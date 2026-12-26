-- NOVA BankOS role launcher.
-- The stable startup.lua runs the signed updater before reaching this file.
-- No financial service is started by this launcher.

local VERSION = "0.1.0-dev"

local function color(value)
    if term and term.setTextColor and colors then
        pcall(term.setTextColor, colors[value] or colors.white)
    end
end

local function line(message, tone)
    if tone then color(tone) end
    print(tostring(message))
    color("white")
end

local function pause()
    print("")
    write("Press Enter to return to the menu...")
    read()
end

local function runScript(path, title)
    term.clear()
    term.setCursorPos(1, 1)
    color("cyan")
    print("NOVA BANKOS")
    color("white")
    print(title)
    print(string.rep("-", 32))
    if not fs.exists("/" .. path) then
        line("Program file not found: /" .. path, "red")
        pause()
        return false
    end

    local ok, result = pcall(dofile, "/" .. path)
    if not ok then
        line("Program stopped with an error:", "red")
        line(result, "red")
    else
        line("Program returned to the launcher.", "green")
    end
    pause()
    return ok
end

local function showPeripheralCapabilities()
    term.clear()
    term.setCursorPos(1, 1)
    color("cyan")
    print("NOVA BANKOS — OPTIONAL PERIPHERALS")
    color("white")
    print("Advanced Peripherals is optional. Classic Peripherals is not used.")
    print("")

    local ok, AP = pcall(dofile, "/lib/advanced_peripherals.lua")
    if not ok then
        line("Could not load optional capability adapter: " .. tostring(AP), "red")
        pause()
        return
    end
    local scanOk, found = pcall(AP.scan)
    if not scanOk then
        line("Peripheral scan failed: " .. tostring(found), "red")
        pause()
        return
    end

    local names = {}
    for capability in pairs(found) do names[#names + 1] = capability end
    table.sort(names)
    if #names == 0 then
        line("No supported Advanced Peripherals capabilities detected.", "yellow")
    else
        for _, capability in ipairs(names) do
            print("- " .. capability)
            for _, item in ipairs(found[capability]) do
                print("    " .. item.name .. " (" .. item.type .. ")")
            end
        end
    end
    print("")
    print("Peripheral data is not an authentication credential.")
    pause()
end

local function loadBootConfig()
    local path = "/config/bankos-role.lua"
    if not fs.exists(path) then return nil end
    local ok, config = pcall(dofile, path)
    if not ok or type(config) ~= "table" then
        line("Ignoring invalid local role config: " .. tostring(config), "yellow")
        return nil
    end
    return config
end

local bootConfig = loadBootConfig()
if bootConfig and bootConfig.auto_start == true then
    if bootConfig.role == "central_server" then
        runScript("src/server/main.lua", "AUTO-START — CENTRAL BANKOS SERVER")
        return
    elseif bootConfig.role == "diagnostic_client" then
        runScript("src/client/ping.lua", "AUTO-START — NETWORK PING")
        return
    else
        line("Auto-start ignored: unsupported or unsafe role value.", "yellow")
    end
end

while true do
    term.clear()
    term.setCursorPos(1, 1)
    color("cyan")
    print("NOVA BANKOS")
    color("white")
    print("Version " .. VERSION .. " | CC:Tweaked")
    print("Updater check runs before this launcher on every boot.")
    print(string.rep("-", 40))
    print("1. Start central BankOS server")
    print("2. Run authenticated device ping")
    print("3. NOVA ADMIN signed-command console")
    print("4. Import signed device enrollment (pending)")
    print("5. Review pending device enrollments")
    print("6. Initialize central database (first install)")
    print("7. Bootstrap primary NOVA ADMIN (first install)")
    print("8. Initialize this device's network counters")
    print("9. Scan optional Advanced Peripherals")
    print("10. Start customer/banker terminal")
    print("11. Initialize user authentication (first setup)")
    print("12. Import pending user credential")
    print("13. Review pending user credentials")
    print("14. Migrate existing device request counter")
    print("0. Exit to shell")
    print("")
    write("Select: ")
    local choice = read()

    if choice == "1" then
        runScript("src/server/main.lua", "CENTRAL BANKOS SERVER")
    elseif choice == "2" then
        runScript("src/client/ping.lua", "AUTHENTICATED DEVICE PING")
    elseif choice == "3" then
        runScript("src/server/admin_console.lua", "NOVA ADMIN")
    elseif choice == "4" then
        runScript("src/server/import_enrollment.lua", "IMPORT DEVICE ENROLLMENT")
    elseif choice == "5" then
        runScript("src/server/pending_enrollments.lua", "PENDING DEVICE ENROLLMENTS")
    elseif choice == "6" then
        runScript("src/server/initialize_database.lua", "INITIALIZE CENTRAL DATABASE")
    elseif choice == "7" then
        runScript("src/server/bootstrap_admin.lua", "BOOTSTRAP NOVA ADMIN")
    elseif choice == "8" then
        runScript("src/client/initialize_counters.lua", "INITIALIZE CLIENT COUNTERS")
    elseif choice == "9" then
        showPeripheralCapabilities()
    elseif choice == "10" then
        runScript("src/client/banking_terminal.lua", "USER BANKING TERMINAL")
    elseif choice == "11" then
        runScript("src/server/initialize_auth.lua", "INITIALIZE USER AUTHENTICATION")
    elseif choice == "12" then
        runScript("src/server/import_user.lua", "IMPORT USER CREDENTIAL")
    elseif choice == "13" then
        runScript("src/server/pending_users.lua", "PENDING USER CREDENTIALS")
    elseif choice == "14" then
        runScript("src/client/migrate_request_counter.lua", "MIGRATE CLIENT REQUEST COUNTER")
    elseif choice == "0" then
        term.clear()
        term.setCursorPos(1, 1)
        line("NOVA BankOS launcher closed.")
        return
    else
        line("Unknown menu option.", "red")
        pause()
    end
end

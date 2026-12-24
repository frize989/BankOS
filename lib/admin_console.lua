-- NOVA ADMIN local console.
-- Accepts signed JSON command envelopes; it never accepts unsigned text commands.
local Console = {}

local function printValue(value, depth)
    depth = depth or 0
    if type(value) ~= "table" then print(tostring(value)); return end
    for key, item in pairs(value) do
        if type(item) == "table" then
            print(string.rep(" ", depth) .. tostring(key) .. ":")
            printValue(item, depth + 2)
        else
            print(string.rep(" ", depth) .. tostring(key) .. ": " .. tostring(item))
        end
    end
end

function Console.run(dispatcher)
    if type(dispatcher) ~= "table" or type(dispatcher.execute) ~= "function" then
        return nil, "admin dispatcher is not configured"
    end
    while true do
        term.setTextColor(colors.cyan)
        write("NOVA ADMIN")
        term.setTextColor(colors.white)
        print(" | paste signed command JSON, or type exit")
        write("> ")
        local line = read()
        if line == "exit" then return true end
        if not line or line == "" then
            print("No command supplied.")
        else
            local ok, envelope = pcall(textutils.unserializeJSON, line)
            if not ok or type(envelope) ~= "table" then
                term.setTextColor(colors.red)
                print("Rejected: invalid JSON envelope.")
                term.setTextColor(colors.white)
            else
                local result, err = dispatcher:execute(envelope)
                if result == nil or result == false then
                    term.setTextColor(colors.red)
                    print("Command failed: " .. tostring(err))
                    term.setTextColor(colors.white)
                else
                    term.setTextColor(colors.green)
                    print("Command accepted.")
                    term.setTextColor(colors.white)
                    printValue(result)
                    if err then print(tostring(err)) end
                end
            end
        end
    end
end

return Console

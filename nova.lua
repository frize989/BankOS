local args = {...}
local command = args[1]
if command == "server" then shell.run("src/server.lua")
elseif command == "atm" or command == "banker" or command == "shop" then shell.run("src/client.lua", command)
elseif command == "test" then shell.run("src/client.lua", "atm")
elseif command == "update" then shell.run("updater.lua")
elseif command == "help" or command == nil then
  print("NOVA Bank commands")
  print("  nova server  - Start the central bank server")
  print("  nova atm     - Start an ATM terminal")
  print("  nova banker  - Start the banker workstation")
  print("  nova shop    - Start a shop terminal")
  print("  nova update  - Install the latest programs and central settings")
else printError("Unknown command: " .. tostring(command)); print("Run: nova help") end

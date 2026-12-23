local common = dofile("lib/common.lua")
local ok, config = pcall(common.loadConfig)
if not ok then printError(config); return end
local modemOk = pcall(common.openModem)
if not modemOk then printError("No modem found. Attach a modem."); return end
local role = ({...})[1] or config.role
if role ~= config.role then printError("Role mismatch. Assigned role: " .. tostring(config.role)); return end
local serverId = tonumber(config.server_id) or 0
if serverId <= 0 then printError("Central server ID is missing from settings.lua."); return end
local protocol = config.protocol or common.PROTOCOL
print("NOVA BANK / " .. string.upper(role))
print("Computer ID: " .. os.getComputerID())
print("Central server ID: " .. serverId)
local function testConnection()
  rednet.send(serverId, {type="PING"}, protocol)
  local sender, response = rednet.receive(protocol, 5)
  if sender ~= serverId or type(response) ~= "table" or response.type ~= "PONG" then
    printError("The central server did not respond.")
    print("Check the server ID, modem connection, and wireless range.")
    return
  end
  print("Connection successful.")
  print("Bank: " .. tostring(response.bank))
  print("Server ID: " .. tostring(response.server_id))
  print("Server status: " .. tostring(response.status))
  print("Server version: " .. tostring(response.version))
end
if role == "atm" then
  print("1. Test connection"); print("0. Exit"); write("> "); if read() == "1" then testConnection() end
elseif role == "banker" then
  print("BANKER WORKSTATION"); print("Account management will be enabled in a later tested release.")
  print("1. Test connection"); print("0. Exit"); write("> "); if read() == "1" then testConnection() end
elseif role == "shop" then
  print("NOVA PAY SHOP TERMINAL"); print("Payment processing will be enabled in a later tested release.")
  print("1. Test connection"); print("0. Exit"); write("> "); if read() == "1" then testConnection() end
end

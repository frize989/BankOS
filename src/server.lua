local common = dofile("lib/common.lua")
local ok, config = pcall(common.loadConfig)
if not ok then printError(config); return end
if config.role ~= "server" then printError("This computer is not assigned the server role."); return end
local modemOk, modem = pcall(common.openModem)
if not modemOk then printError(modem); return end
local protocol = config.protocol or common.PROTOCOL
local running = true
print("NOVA BANK CENTRAL SERVER")
print("Server computer ID: " .. os.getComputerID())
print("Network protocol: " .. protocol)
print("Status: ONLINE")
print("Waiting for terminal checks. Type help for commands.")
local function networkLoop()
  while running do
    local sender, message = rednet.receive(protocol)
    if type(message) == "table" and message.type == "PING" then
      rednet.send(sender, {type="PONG",bank=config.bank_name or "NOVA Bank",server_id=os.getComputerID(),status="ONLINE",version="0.3.0"}, protocol)
      print("Connection test from computer " .. sender)
    else rednet.send(sender, {type="ERROR",message="Banking services are not enabled in this foundation build."}, protocol) end
  end
end
local function consoleLoop()
  while running do
    write("NOVA SERVER> "); local command = read()
    if command == "help" then print("Commands: help, status, stop")
    elseif command == "status" then print("Status: ONLINE"); print("Computer ID: " .. os.getComputerID()); print("Protocol: " .. protocol)
    elseif command == "stop" then running = false; print("Server stopping."); return
    else print("Unknown command. Type help.") end
  end
end
parallel.waitForAny(networkLoop, consoleLoop)

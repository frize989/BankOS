print("NOVA Bank secure startup")
if fs.exists("updater.lua") then
 local ok, result = pcall(shell.run, "updater.lua")
 if not ok or result == false then printError("Startup update failed; continuing with installed version.") end
end
local function ensureNetworkKey()
 if fs.exists("data/network.key") then return true end
 printError("NOVA network key is missing.")
 print("Insert the NOVA KEY floppy into this computer's disk drive.")
 print("The key will be installed automatically.")
 while not fs.exists("data/network.key") do
  if fs.exists("crypto_setup.lua") then
   local ok, result = pcall(shell.run, "crypto_setup.lua", "install")
   if ok and result and fs.exists("data/network.key") then return true end
  end
  print("Waiting for NOVA KEY floppy. Press Enter to retry.")
  read()
 end
 return true
end
ensureNetworkKey()
local common = dofile("lib/common.lua")
while true do
 local ok, config = pcall(common.loadConfig)
 if ok then
  local role = config.role
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
  term.clear()
  term.setCursorPos(1,1)
  print("NOVA BANK / "..string.upper(role))
  print("Computer ID: "..os.getComputerID())
  local ran, result = pcall(function()
   if role == "server" then return shell.run("src/server.lua")
   elseif role == "banker" or role == "atm" or role == "shop" then return shell.run("src/client.lua", role)
   else error("Unsupported assigned role: "..tostring(role)) end
  end)
  if not ran then printError("NOVA process recovered: "..tostring(result))
  elseif result == false then printError("NOVA process exited unexpectedly.") end
  if role == "server" and fs.exists("data/server.exit") then
   fs.delete("data/server.exit")
   print("NOVA server stopped. Returned to the computer shell.")
   break
  end
 else
  printError("NOVA configuration error: "..tostring(config))
 end
 print("NOVA is restarting in 3 seconds. Use the physical computer controls to service this device.")
 sleep(3)
end

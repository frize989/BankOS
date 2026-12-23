local M = {}
M.PROTOCOL = "nova_bank_v1"
function M.loadConfig()
  if not fs.exists("config/local.lua") then error("Missing config/local.lua. Run the installer again.") end
  local ok, config = pcall(dofile, "config/local.lua")
  if not ok or type(config) ~= "table" then error("config/local.lua must return a Lua table.") end
  return config
end
function M.openModem()
  local modem = peripheral.find("modem")
  if not modem then error("No modem found. Attach a wired or wireless modem.") end
  rednet.open(peripheral.getName(modem))
  return modem
end
return M

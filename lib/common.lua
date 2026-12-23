local M = {}
M.PROTOCOL = "nova_bank_v1"
function M.loadConfig()
  if not fs.exists("settings.lua") then error("Central settings file is missing. Restart this computer or run nova update.") end
  local ok, settings = pcall(dofile, "settings.lua")
  if not ok or type(settings) ~= "table" then error("settings.lua is invalid. Check the GitHub configuration.") end
  local id = tostring(os.getComputerID())
  local device = settings.computers and settings.computers[id]
  if type(device) ~= "table" then error("This computer ID is not registered in NOVA settings: " .. id) end
  return {role=device.role,server_id=tonumber(device.server_id) or 0,bank_name=settings.bank_name or "NOVA Bank",protocol=settings.protocol or M.PROTOCOL}
end
function M.openModem()
  local modem = peripheral.find("modem")
  if not modem then error("No modem found. Attach a wired or wireless modem.") end
  rednet.open(peripheral.getName(modem))
  return modem
end
return M

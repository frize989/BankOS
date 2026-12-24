local M = {}
M.PROTOCOL = "nova_bank_v1"
function M.loadConfig()
  if not fs.exists("settings.lua") then error("Central settings file is missing. Restart this computer or run nova update.") end
  local ok, settings = pcall(dofile, "settings.lua")
  if not ok or type(settings) ~= "table" then error("settings.lua is invalid. Check the GitHub configuration.") end
  if fs.exists("settings.local.lua") then
    local localOk, localSettings = pcall(dofile, "settings.local.lua")
    if not localOk or type(localSettings) ~= "table" then error("settings.local.lua is invalid.") end
    if type(localSettings.computers) == "table" then
      for computerId, overrides in pairs(localSettings.computers) do
        if type(overrides) == "table" then
          settings.computers = settings.computers or {}
          settings.computers[tostring(computerId)] = settings.computers[tostring(computerId)] or {}
          for key, value in pairs(overrides) do settings.computers[tostring(computerId)][key] = value end
        end
      end
    end
    if localSettings.bank_name then settings.bank_name = localSettings.bank_name end
    if localSettings.protocol then settings.protocol = localSettings.protocol end
  end
  local id = tostring(os.getComputerID())
  local device = settings.computers and settings.computers[id] or {}
  if fs.exists("device.local.lua") then
    local deviceOk, localDevice = pcall(dofile, "device.local.lua")
    if not deviceOk or type(localDevice) ~= "table" then error("device.local.lua is invalid.") end
    if localDevice.role then device.role = localDevice.role end
    if localDevice.server_id then device.server_id = localDevice.server_id end
  end
  if type(device) ~= "table" or not ({server=true,banker=true,shop=true,atm=true})[device.role] then
    error("This computer is not configured. Run install.lua and select a device role.")
  end
  local serverId = device.role == "server" and (tonumber(device.server_id) or tonumber(id)) or tonumber(device.server_id)
  if not serverId or serverId < 1 then error("Central server computer ID is missing in device.local.lua.") end
  return {role=device.role,server_id=serverId,bank_name=settings.bank_name or "NOVA Bank",protocol=settings.protocol or M.PROTOCOL}
end
function M.openModem()
  local modem = peripheral.find("modem")
  if not modem then error("No modem found. Attach a wired or wireless modem.") end
  rednet.open(peripheral.getName(modem))
  return modem
end
return M

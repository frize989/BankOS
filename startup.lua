-- NOVA Bank startup: update first, then launch the configured computer role.
print("NOVA Bank startup")
if fs.exists("updater.lua") then
  shell.run("updater.lua")
else
  print("Updater is missing. Run the installation command.")
end
if not fs.exists("config/local.lua") then
  printError("Missing config/local.lua. Run install, then configure this computer.")
  return
end
local ok, config = pcall(dofile, "config/local.lua")
if not ok or type(config) ~= "table" then
  printError("Invalid config/local.lua. The computer will not start a bank service.")
  return
end
local role = config.role
if role == "server" then
  print("Starting the NOVA Bank central server...")
  shell.run("src/server.lua")
elseif role == "atm" or role == "banker" or role == "shop" then
  print("Starting NOVA Bank terminal: " .. string.upper(role))
  shell.run("src/client.lua", role)
else
  print("Automatic startup is not configured.")
  print("Set role to server, atm, banker, or shop in config/local.lua.")
  print("Then restart this computer.")
end

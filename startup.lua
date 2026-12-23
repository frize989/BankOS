print("NOVA Bank startup")
if fs.exists("updater.lua") then shell.run("updater.lua") else print("Updater is missing. Run the installer.") end
if not fs.exists("lib/common.lua") then printError("NOVA files are missing. Run the installer."); return end
local ok, common = pcall(dofile, "lib/common.lua")
if not ok then printError(common); return end
local configOk, config = pcall(common.loadConfig)
if not configOk then printError(config); return end
local role = config.role
print("Registered computer ID: " .. os.getComputerID())
print("Assigned role: " .. string.upper(role))
if role == "server" then shell.run("src/server.lua")
elseif role == "atm" or role == "banker" or role == "shop" then shell.run("src/client.lua", role)
else printError("Unsupported role in central settings: " .. tostring(role)) end

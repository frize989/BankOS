local URL = "https://raw.githubusercontent.com/frize989/BankOS/main/install.lua"
if not http then print("NOVA updater: HTTP unavailable; using installed files."); return false end
print("NOVA updater: checking GitHub...")
local response, err = http.get(URL)
if not response then print("NOVA updater: check failed (" .. tostring(err) .. "). Using installed files."); return false end
local content = response.readAll(); response.close()
local handle = fs.open(".nova_installer.lua", "w")
if not handle then printError("Cannot create temporary installer."); return false end
handle.write(content); handle.close()
local ok = shell.run(".nova_installer.lua")
if fs.exists(".nova_installer.lua") then fs.delete(".nova_installer.lua") end
if ok then print("NOVA updater: update complete.") end
return ok

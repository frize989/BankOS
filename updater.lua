local URL = "https://raw.githubusercontent.com/frize989/BankOS/eccda604efdac2a7bcb62118e5b943f084b81706/install.lua"
if not http then printError("NOVA updater: HTTP unavailable."); return false end
print("NOVA updater: checking GitHub...")
local response, err = http.get(URL)
if not response then printError("NOVA updater: download failed (" .. tostring(err) .. ")."); return false end
local content = response.readAll()
response.close()
local handle = fs.open(".nova_installer.lua", "w")
if not handle then printError("Cannot create temporary installer."); return false end
handle.write(content)
handle.close()
local ok = shell.run(".nova_installer.lua")
if fs.exists(".nova_installer.lua") then fs.delete(".nova_installer.lua") end
if not ok then printError("NOVA updater: installation failed."); return false end
print("NOVA updater: update complete.")
return true

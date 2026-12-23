-- NOVA Bank self-updater.
-- Downloads the latest installer from the repository's main branch.
local URL = "https://raw.githubusercontent.com/frize989/BankOS/main/install.lua"
if not http then
  print("NOVA updater: HTTP is unavailable; using the installed version.")
  return false
end
print("NOVA updater: checking for updates...")
local response, err = http.get(URL)
if not response then
  print("NOVA updater: update check failed (" .. tostring(err) .. ").")
  print("Continuing with the installed version.")
  return false
end
local content = response.readAll()
response.close()
local handle = fs.open(".nova_installer.lua", "w")
if not handle then
  printError("NOVA updater: cannot create temporary installer.")
  return false
end
handle.write(content)
handle.close()
print("NOVA updater: downloading the latest release files...")
local ok = shell.run(".nova_installer.lua")
if fs.exists(".nova_installer.lua") then fs.delete(".nova_installer.lua") end
if ok then print("NOVA updater: update check complete.") end
return ok

local BASE = "https://raw.githubusercontent.com/frize989/BankOS/feature/complete-bank-features/"
local VERSION = "01cbcc317916425efaf8c8eae55a5529a040bd52"
local files = {
  "install.lua", "updater.lua", "startup.lua", "nova.lua", "settings.lua", "settings.local.example.lua",
  "src/server.lua", "src/client.lua", "config/config.example.lua", "lib/common.lua", "lib/vault.lua",
  "ccryptolib/aead.lua", "ccryptolib/chacha20.lua", "ccryptolib/poly1305.lua",
  "ccryptolib/internal/packing.lua", "ccryptolib/internal/util.lua",
  "ccryptolib/random.lua", "ccryptolib/blake3.lua", "ccryptolib/config.lua",
  "ccryptolib/internal/hw.lua", "crypto_setup.lua", "lib/secure.lua", "crypto_test.lua"
}
if not http then printError("HTTP is disabled. Enable HTTP in CC:Tweaked settings."); return false end
local staged = {}
local function cleanup()
  for _, path in ipairs(staged) do if fs.exists(path) then fs.delete(path) end end
end
for index, path in ipairs(files) do
  local response, err = http.get(BASE .. path .. "?v=" .. VERSION)
  if not response then
    cleanup()
    printError("Download failed: " .. path .. " (" .. tostring(err) .. ")")
    print("The installed programs were not replaced.")
    return false
  end
  local content = response.readAll()
  response.close()
  local temp = ".nova_stage_" .. index
  local handle = fs.open(temp, "w")
  if not handle then cleanup(); printError("Cannot stage " .. path); return false end
  handle.write(content)
  handle.close()
  staged[#staged + 1] = temp
  print("Downloaded " .. path .. " (" .. index .. "/" .. #files .. ")")
end
local backups = {}
for index, path in ipairs(files) do
  local directory = fs.getDir(path)
  if directory ~= "" and not fs.exists(directory) then fs.makeDir(directory) end
  local backup = ".nova_backup_" .. index
  if fs.exists(backup) then fs.delete(backup) end
  if fs.exists(path) then
    local ok, err = pcall(fs.move, path, backup)
    if not ok then
      for j = 1, index - 1 do
        local old = files[j]
        if fs.exists(old) then fs.delete(old) end
        if fs.exists(backups[j]) then fs.move(backups[j], old) end
      end
      cleanup()
      printError("Could not back up " .. path .. ": " .. tostring(err))
      return false
    end
    backups[index] = backup
  end
  local ok, err = pcall(fs.move, staged[index], path)
  if not ok then
    if fs.exists(path) then fs.delete(path) end
    for j = 1, index do
      local old = files[j]
      if fs.exists(old) then fs.delete(old) end
      if backups[j] and fs.exists(backups[j]) then fs.move(backups[j], old) end
    end
    for j = index + 1, #files do
      if backups[j] and fs.exists(backups[j]) then fs.move(backups[j], files[j]) end
    end
    cleanup()
    printError("Could not install " .. path .. ": " .. tostring(err))
    return false
  end
  print("Updated " .. path)
end
for _, backup in pairs(backups) do if fs.exists(backup) then fs.delete(backup) end end
if not fs.exists("settings.local.lua") then
  local ok, err = pcall(fs.copy, "settings.local.example.lua", "settings.local.lua")
  if not ok then printError("Could not create local settings: " .. tostring(err)); return false end
  print("Created settings.local.lua. Configure the merchant NOVA ID there.")
end
if not fs.exists("device.local.lua") then
  local id = os.getComputerID()
  print("")
  print("NOVA FIRST-TIME DEVICE SETUP")
  print("Computer ID: " .. id)
  print("Select this device role:")
  print("1. Central server")
  print("2. Banker workstation")
  print("3. Shop terminal")
  print("4. ATM")
  write("Role [1-4]: ")
  local choice = read()
  local roles = { [ "1" ] = "server", [ "2" ] = "banker", [ "3" ] = "shop", [ "4" ] = "atm" }
  local role = roles[choice]
  if not role then printError("Invalid role. Run install again to retry setup."); return false end
  local serverId = id
  if role ~= "server" then
    write("Central server computer ID: ")
    serverId = tonumber(read())
    if not serverId or serverId < 1 or serverId % 1 ~= 0 then printError("Invalid server computer ID."); return false end
  end
  local device = "return {\n  role = \"" .. role .. "\",\n  server_id = " .. serverId .. "\n}\n"
  local h = fs.open("device.local.lua", "w")
  if not h then printError("Cannot save device.local.lua."); return false end
  h.write(device); h.close()
  print("Device configured: " .. role .. " | Server ID: " .. serverId)
else
  print("Existing device.local.lua preserved.")
end
print("NOVA Bank installation/update completed successfully.")
return true

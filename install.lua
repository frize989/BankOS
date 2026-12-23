-- NOVA Bank installer and updater payload.
local BASE = "https://raw.githubusercontent.com/frize989/BankOS/main/"
local files = {
  "install.lua",
  "updater.lua",
  "startup.lua",
  "nova.lua",
  "src/server.lua",
  "src/client.lua",
  "config/config.example.lua",
  "lib/common.lua"
}
if not http then
  printError("HTTP is disabled. Enable HTTP in the CC:Tweaked server configuration and restart Minecraft.")
  return false
end
local staged = {}
for index, path in ipairs(files) do
  local response, err = http.get(BASE .. path)
  if not response then
    for _, temp in ipairs(staged) do if fs.exists(temp) then fs.delete(temp) end end
    printError("Download failed: " .. path .. " (" .. tostring(err) .. ")")
    print("The installed programs were not replaced.")
    return false
  end
  local content = response.readAll()
  response.close()
  local temp = "." .. path:gsub("/", "_") .. ".update"
  local handle = fs.open(temp, "w")
  if not handle then
    for _, oldTemp in ipairs(staged) do if fs.exists(oldTemp) then fs.delete(oldTemp) end end
    printError("Cannot stage " .. path)
    return false
  end
  handle.write(content)
  handle.close()
  staged[#staged + 1] = temp
  print("Downloaded " .. path .. " (" .. index .. "/" .. #files .. ")")
end
for index, path in ipairs(files) do
  local temp = staged[index]
  local directory = fs.getDir(path)
  if directory ~= "" and not fs.exists(directory) then fs.makeDir(directory) end
  if fs.exists(path) then fs.delete(path) end
  fs.move(temp, path)
  print("Updated " .. path)
end
if not fs.exists("config/local.lua") then
  local handle = fs.open("config/local.lua", "w")
  handle.write('return { role = "unconfigured", bank_name = "NOVA Bank", server_id = 0, protocol = "nova_bank_v1", auto_update = true }\n')
  handle.close()
  print("Created config/local.lua")
end
print("NOVA Bank files are up to date.")
return true

local BASE = "https://raw.githubusercontent.com/frize989/BankOS/main/"
local files = {"install.lua","updater.lua","startup.lua","nova.lua","settings.lua","src/server.lua","src/client.lua","config/config.example.lua","lib/common.lua","lib/crypto/aead.lua","lib/crypto/chacha20.lua","lib/crypto/poly1305.lua","lib/crypto/internal/packing.lua","lib/crypto/internal/util.lua","lib/crypto/LICENSE"}
if not http then printError("HTTP is disabled. Enable HTTP in CC:Tweaked settings."); return false end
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
  if not handle then printError("Cannot stage " .. path); return false end
  handle.write(content); handle.close()
  staged[#staged + 1] = temp
  print("Downloaded " .. path .. " (" .. index .. "/" .. #files .. ")")
end
for index, path in ipairs(files) do
  local temp = staged[index]
  local directory = fs.getDir(path)
  if directory ~= "" and not fs.exists(directory) then fs.makeDir(directory) end
  local backup = path .. ".nova_backup"
  if fs.exists(backup) then fs.delete(backup) end
  if fs.exists(path) then fs.move(path, backup) end
  fs.move(temp, path)
  if fs.exists(backup) then fs.delete(backup) end
  print("Updated " .. path)
end
print("NOVA Bank programs and central settings are up to date.")
return true

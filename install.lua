local BASE = "https://raw.githubusercontent.com/frize989/BankOS/main/"
local files = {"nova.lua","startup.lua","src/server.lua","src/client.lua","config/config.example.lua","lib/common.lua"}
if not http then printError("HTTP is disabled. Enable HTTP in the CC:Tweaked server configuration and restart Minecraft."); return end
for _, path in ipairs(files) do
  local response, err = http.get(BASE .. path)
  if not response then printError("Download failed: " .. path .. " (" .. tostring(err) .. ")"); return end
  local content = response.readAll()
  response.close()
  local directory = fs.getDir(path)
  if directory ~= "" and not fs.exists(directory) then fs.makeDir(directory) end
  local handle = fs.open(path, "w")
  if not handle then printError("Cannot write " .. path); return end
  handle.write(content)
  handle.close()
  print("Installed " .. path)
end
if not fs.exists("config/local.lua") then
  local handle = fs.open("config/local.lua", "w")
  handle.write('return { role = "unconfigured", server_id = 0, protocol = "nova_bank_v1" }\n')
  handle.close()
  print("Created config/local.lua")
end
print("")
print("NOVA Bank installation complete.")
print("Next: edit config/local.lua, then run: nova help")

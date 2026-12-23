local args={...}
local command=args[1]
if command=="update" then shell.run("updater.lua")
elseif command=="help" or command==nil then
 print("NOVA Bank")
 print("The assigned NOVA service starts automatically at boot.")
 print("Use 'nova update' to update the installation.")
else
 printError("Manual service launch is disabled. NOVA runs from startup.")
end

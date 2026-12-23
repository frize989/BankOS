local function fail(message) printError(message); return false end
local function fingerprint(key)
 local hash=require("ccryptolib.blake3").digest(key,8)
 return (hash:gsub(".",function(c) return string.format("%02x",string.byte(c)) end))
end
local function getDrive()
 for _, side in ipairs(peripheral.getNames()) do
  if peripheral.getType(side)=="drive" then local mount=disk.getMountPath(side); if mount then return side,mount end end
 end
end
local mode=({...})[1] or "create"
if not fs.exists("data") then fs.makeDir("data") end
if mode=="create" then
 if os.getComputerID()~=251 then return fail("Run key generation on central server computer 251 only.") end
 if fs.exists("data/network.key") then return fail("A network key already exists. Refusing to overwrite it.") end
 local side,mount=getDrive()
 if not side or not disk.isPresent(side) or not disk.hasData(side) then return fail("Attach a disk drive and insert a blank writable floppy.") end
 if fs.exists(mount.."/nova_network.key") then return fail("The floppy already contains a NOVA network key.") end
 local ok,rng=pcall(require,"ccryptolib.random")
 if not ok then return fail("Crypto random module is missing: "..tostring(rng)) end
 local initialized,err=pcall(rng.initAuto)
 if not initialized then return fail("Random generator initialization failed: "..tostring(err)) end
 local generated,key=pcall(rng.random,32)
 if not generated or type(key)~="string" or #key~=32 then return fail("Key generation failed.") end
 local h=fs.open("data/network.key","w"); if not h then return fail("Cannot save server key.") end; h.write(key); h.close()
 local d=fs.open(mount.."/nova_network.key","w")
 if not d then fs.delete("data/network.key"); return fail("Could not write floppy. Server key rolled back.") end
 d.write(key); d.close(); disk.setLabel(side,"NOVA KEY")
 print("NOVA network key generated and copied to floppy.")
 print("Without a cryptographic accelerator, upstream timing entropy is used; it is not hardware-certified.")
 print("Keep the floppy secure. Never upload or share the key.")
 return true
elseif mode=="install" then
 local side,mount=getDrive()
 if not side or not disk.isPresent(side) or not disk.hasData(side) then return fail("Insert the NOVA key floppy.") end
 local source=mount.."/nova_network.key"
 if not fs.exists(source) then return fail("NOVA key file not found on floppy.") end
 local h=fs.open(source,"r"); local key=h.readAll(); h.close()
 if #key~=32 then return fail("Invalid NOVA network key file.") end
 if fs.exists("data/network.key") then return fail("A local key already exists. Refusing to overwrite it.") end
 local out=fs.open("data/network.key","w"); if not out then return fail("Cannot save local key.") end
 out.write(key); out.close(); print("NOVA network key installed locally."); return true
elseif mode=="verify" then
 if not fs.exists("data/network.key") then return fail("Local network key is missing.") end
 local h=fs.open("data/network.key","r"); local key=h.readAll(); h.close()
 if #key~=32 then return fail("Local network key has an invalid length.") end
 print("NOVA key fingerprint: "..fingerprint(key))
 print("Compare this fingerprint on computers 251, 250, 252, and 253.")
 return true
else
 print("Usage: crypto_setup create")
 print("       crypto_setup install")
 print("       crypto_setup verify")
 return false
end

local loaded = {}
local function modulePath(name)
 if name == "cc.expect" then return "/rom/modules/main/cc/expect.lua" end
 return "/" .. name:gsub("%.", "/") .. ".lua"
end
local function loadModule(name)
 if loaded[name] ~= nil then return loaded[name] end
 local path = modulePath(name)
 if not fs.exists(path) then error("NOVA module file missing: " .. path, 2) end
 local result = dofile(path)
 if result == nil then result = true end
 loaded[name] = result
 return result
end
_G.require = loadModule
local blake3 = loadModule("ccryptolib.blake3")
local aead = loadModule("ccryptolib.aead")
local M = {}
local function readKey()
 local h=fs.open("data/network.key","r")
 if not h then error("Network key is missing.") end
 local key=h.readAll(); h.close()
 if #key~=32 then error("Network key must be exactly 32 bytes.") end
 return blake3.deriveKey("NOVA Bank database encryption v1")(key,32)
end
local function readCounter()
 local path="data/vault.counter"
 local backup=path..".bak"
 if not fs.exists(path) and fs.exists(backup) then fs.move(backup,path) end
 if not fs.exists(path) then return 0 end
 local h=fs.open(path,"r"); if not h then error("Cannot read vault counter.") end
 local n=tonumber(h.readAll()); h.close()
 if not n or n<0 or n%1~=0 then error("Invalid vault counter; refusing database access.") end
 return n
end
local function nextCounter()
 local n=readCounter()+1
 if n>9007199254740991 then error("Vault counter exhausted.") end
 local path="data/vault.counter"
 local backup=path..".bak"
 local tmp=path..".tmp"
 local h=fs.open(tmp,"w"); if not h then error("Cannot write vault counter.") end
 h.write(tostring(n)); h.close()
 if fs.exists(backup) then fs.delete(backup) end
 if fs.exists(path) then fs.move(path,backup) end
 local ok,err=pcall(fs.move,tmp,path)
 if not ok then
  if fs.exists(backup) and not fs.exists(path) then fs.move(backup,path) end
  error("Cannot commit vault counter: "..tostring(err))
 end
 if fs.exists(backup) then fs.delete(backup) end
 return n
end
local function u64(n)
 local out={}
 for i=1,8 do local b=n%256; out[i]=string.char(b); n=math.floor(n/256) end
 return table.concat(out)
end
function M.encrypt(plain)
 local key=readKey(); local count=nextCounter()
 local nonce=string.char(78,79,86,65)..u64(count)
 local aad="NOVA-DB-V1|"..tostring(count)
 local cipher,tag=aead.encrypt(key,nonce,plain,aad)
 return textutils.serialize({nova_encrypted=1,counter=count,ciphertext=cipher,tag=tag})
end
function M.decrypt(raw)
 local ok,env=pcall(textutils.unserialize,raw)
 if not ok or type(env)~="table" or env.nova_encrypted~=1 then return nil,"legacy" end
 if type(env.counter)~="number" or env.counter<1 or env.counter%1~=0 or type(env.ciphertext)~="string" or type(env.tag)~="string" then return nil,"Invalid encrypted database envelope." end
 local key=readKey()
 local nonce=string.char(78,79,86,65)..u64(env.counter)
 local aad="NOVA-DB-V1|"..tostring(env.counter)
 local plain=aead.decrypt(key,nonce,env.tag,env.ciphertext,aad)
 if not plain then return nil,"Database authentication failed." end
 return plain
end
return M

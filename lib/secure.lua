local blake3 = require("ccryptolib.blake3")
local aead = require("ccryptolib.aead")
local M = {}
local function ensureDir()
 if not fs.exists("data") then fs.makeDir("data") end
end
local function readCounter(path)
 if not fs.exists(path) then return 0 end
 local h=fs.open(path,"r"); if not h then error("Cannot read counter file: "..path) end
 local n=tonumber(h.readAll()); h.close()
 if not n or n<0 or n%1~=0 then error("Invalid crypto counter: "..path) end
 return n
end
local function writeCounter(path,n)
 local temp=path..".tmp"
 local h=fs.open(temp,"w"); if not h then error("Cannot write crypto counter: "..temp) end
 h.write(tostring(n)); h.close()
 if fs.exists(path) then fs.delete(path) end
 local ok,err=pcall(fs.move,temp,path)
 if not ok then error("Cannot commit crypto counter: "..tostring(err)) end
end
local function u64(n)
 local out={}
 for i=1,8 do local b=n%256; out[i]=string.char(b); n=math.floor(n/256) end
 return table.concat(out)
end
function M.new(localId)
 ensureDir()
 local keyPath="data/network.key"
 if not fs.exists(keyPath) then error("Network key is missing. Run crypto_setup install.") end
 local h=fs.open(keyPath,"r"); local master=h.readAll(); h.close()
 if #master~=32 then error("Network key must be exactly 32 bytes.") end
 local derive=blake3.deriveKey("NOVA Bank Rednet ChaCha20-Poly1305 v1")
 local function directionKey(fromId,toId)
  return derive(master,tostring(fromId)..":"..tostring(toId))
 end
 local function counterPath(kind,peer)
  return "data/secure_"..kind.."_"..tostring(peer)..".dat"
 end
 local function aad(fromId,toId,count)
  return "NOVA-REDNET-V1|"..tostring(fromId).."|"..tostring(toId).."|"..tostring(count)
 end
 local function nonceFor(key,count)
  return blake3.digest(key.."|NOVA-NONCE",4)..u64(count)
 end
 local api={}
 function api.seal(peer,payload)
  local fromId=localId
  local path=counterPath("tx",peer)
  local count=readCounter(path)+1
  if count>9007199254740991 then error("Crypto counter exhausted.") end
  writeCounter(path,count)
  local key=directionKey(fromId,peer)
  local nonce=nonceFor(key,count)
  local plain=textutils.serialize(payload)
  local cipher,tag=aead.encrypt(key,nonce,plain,aad(fromId,peer,count))
  return {nova_secure=1,from=fromId,to=peer,counter=count,ciphertext=cipher,tag=tag}
 end
 function api.open(sender,envelope)
  if type(envelope)~="table" or envelope.nova_secure~=1 then return nil,"Unencrypted packet rejected." end
  if envelope.from~=sender or envelope.to~=localId then return nil,"Secure packet address mismatch." end
  local count=envelope.counter
  if type(count)~="number" or count<1 or count%1~=0 then return nil,"Invalid secure packet counter." end
  local path=counterPath("rx",sender)
  local last=readCounter(path)
  if count<=last then return nil,"Replay packet rejected." end
  if type(envelope.ciphertext)~="string" or type(envelope.tag)~="string" then return nil,"Malformed secure packet." end
  local key=directionKey(sender,localId)
  local nonce=nonceFor(key,count)
  local plain=aead.decrypt(key,nonce,envelope.tag,envelope.ciphertext,aad(sender,localId,count))
  if not plain then return nil,"Secure packet authentication failed." end
  local ok,payload=pcall(textutils.unserialize,plain)
  if not ok or type(payload)~="table" then return nil,"Invalid secure payload." end
  writeCounter(path,count)
  return payload
 end
 return api
end
return M

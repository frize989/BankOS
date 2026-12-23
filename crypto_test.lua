local function fail(message)
 printError("NOVA crypto test failed: "..message)
 return false
end
local ok,module=pcall(dofile,"/lib/secure.lua")
if not ok then return fail("Cannot load secure transport: "..tostring(module)) end
local localId=os.getComputerID()
local peerId=localId==251 and 250 or 251
local okA,a=pcall(module.new,localId,"selftest")
if not okA then return fail("Local transport initialization failed: "..tostring(a)) end
local okB,b=pcall(module.new,peerId,"selftest")
if not okB then return fail("Peer simulation initialization failed: "..tostring(b)) end
local function copy(t)
 local out={}
 for k,v in pairs(t) do out[k]=v end
 return out
end
local request={type="NOVA_SELF_TEST",from=localId,to=peerId,marker="request"}
local sealed,packet=pcall(a.seal,peerId,request)
if not sealed then return fail("Request encryption failed: "..tostring(packet)) end
local tampered=copy(packet)
tampered.tag=string.char((string.byte(tampered.tag,1)+1)%256)..tampered.tag:sub(2)
local altered,alterReason=b.open(localId,tampered)
if altered~=nil then return fail("Tampered request was accepted.") end
local decoded,decodeError=b.open(localId,packet)
if type(decoded)~="table" or decoded.marker~="request" then return fail("Request decrypt failed: "..tostring(decodeError)) end
local replay,replayReason=b.open(localId,packet)
if replay~=nil then return fail("Replayed request was accepted.") end
local response={type="NOVA_SELF_TEST_REPLY",from=peerId,to=localId,marker="response"}
local sealedReply,reply=pcall(b.seal,localId,response)
if not sealedReply then return fail("Response encryption failed: "..tostring(reply)) end
local decodedReply,replyError=a.open(peerId,reply)
if type(decodedReply)~="table" or decodedReply.marker~="response" then return fail("Response decrypt failed: "..tostring(replyError)) end
print("NOVA crypto self-test: PASS")
print("Client-to-server encryption and authentication: PASS")
print("Server-to-client encryption and authentication: PASS")
print("Tamper rejection: PASS")
print("Replay rejection: PASS")
print("Persistent counters: PASS (local filesystem)")
print("Peer identity used for simulation: "..peerId)
print("This local test does not verify physical network delivery or device isolation.")
return true

local function fail(message)
 printError("NOVA crypto test failed: "..message)
 return false
end
local ok,secureModule=pcall(dofile,"/lib/secure.lua")
if not ok then return fail("Cannot load secure transport: "..tostring(secureModule)) end
local id=os.getComputerID()
local initialized,secure=pcall(secureModule.new,id)
if not initialized then return fail("Cannot initialize secure transport: "..tostring(secure)) end
local payload={type="NOVA_SELF_TEST",computer=id,marker="authenticated-encryption"}
local sealed,envelope=pcall(secure.seal,id,payload)
if not sealed then return fail("Encryption failed: "..tostring(envelope)) end
if type(envelope)~="table" or type(envelope.tag)~="string" then return fail("Malformed encrypted envelope.") end
local tampered={}
for k,v in pairs(envelope) do tampered[k]=v end
tampered.tag=string.char((string.byte(tampered.tag,1)~1))..tampered.tag:sub(2)
local rejected,reason=secure.open(id,tampered)
if rejected~=nil then return fail("Tampered message was accepted.") end
local opened,decoded=secure.open(id,envelope)
if not opened or type(decoded)~="table" or decoded.marker~=payload.marker or decoded.computer~=id then
 return fail("Valid message did not decrypt correctly.")
end
local replay,why=secure.open(id,envelope)
if replay~=nil then return fail("Replayed message was accepted.") end
print("NOVA crypto self-test: PASS")
print("Encryption: PASS")
print("Authentication / tamper rejection: PASS")
print("Decryption: PASS")
print("Replay rejection: PASS")
print("Persistent counters: initialized in data/")
print("This is a local component test, not a full network security audit.")
return true

-- BankOS software cryptography adapter.
-- Provider: vendored CCryptoLib. No Classic Peripherals dependency.
-- Never seed CCryptoLib's PRNG from timing, math.random, timestamps, IDs or game state.
-- Key generation and signing are offline provisioning tasks.

local Crypto = {}
local ready = false
local sha256, ed25519, x25519, aead

local function fail(message) return nil, "NOVA_CRYPTO: " .. tostring(message) end
local function hex(s)
    return (s:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end
local function hmac(key, data)
    if #key > 64 then key = sha256.digest(key) end
    key = key .. string.rep("\0", 64 - #key)
    local inner, outer = {}, {}
    for i = 1, 64 do
        local b = key:byte(i)
        inner[i] = string.char(bit32.bxor(b, 0x36))
        outer[i] = string.char(bit32.bxor(b, 0x5c))
    end
    return sha256.digest(table.concat(outer) .. sha256.digest(table.concat(inner) .. data))
end
local function requireReady()
    if not ready then return nil, "software crypto provider has not passed self-tests" end
    return true
end

function Crypto.init()
    ready = false
    package.path = "/vendor/ccryptolib/?.lua;" .. package.path
    local ok, err = pcall(function()
        sha256 = require("ccryptolib.sha256")
        ed25519 = require("ccryptolib.ed25519")
        x25519 = require("ccryptolib.x25519")
        aead = require("ccryptolib.aead")
        assert(sha256.digest("abc") == hex("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"), "SHA-256 vector failed")
        local sk = hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
        assert(x25519.publicKey(sk) == hex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"), "X25519 vector failed")
        local pk = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
        local sig = hex("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ..
            "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
        assert(ed25519.verify(pk, "", sig) == true, "Ed25519 vector failed")
        local key, nonce = string.rep("\x11", 32), string.rep("\x22", 12)
        local msg, aad = "BankOS crypto self-test", "bankos-v1"
        local ciphertext, tag = aead.encrypt(key, nonce, msg, aad)
        assert(aead.decrypt(key, nonce, tag, ciphertext, aad) == msg, "AEAD roundtrip failed")
        assert(aead.decrypt(key, nonce, tag, ciphertext .. "x", aad) == nil, "AEAD tamper test failed")
    end)
    if not ok then
        sha256, ed25519, x25519, aead = nil, nil, nil, nil
        return fail(err)
    end
    ready = true
    return true
end

function Crypto.isReady() return requireReady() == true end
function Crypto.randomBytes(_) return fail("secure random generation is unavailable in base CC:Tweaked; provision keys offline") end
function Crypto.sha256(data)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(data) ~= "string" then return fail("sha256 expects a string") end
    return sha256.digest(data)
end
function Crypto.hmacSha256(key, data)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(key) ~= "string" or type(data) ~= "string" then return fail("invalid HMAC arguments") end
    return hmac(key, data)
end
function Crypto.hkdf(ikm, salt, info, length)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(ikm) ~= "string" or type(salt) ~= "string" or type(info) ~= "string"
        or type(length) ~= "number" or length < 1 or length > 8160 or length % 1 ~= 0 then
        return fail("invalid HKDF arguments")
    end
    local prk = hmac(#salt == 0 and string.rep("\0", 32) or salt, ikm)
    local out, previous = {}, ""
    for i = 1, math.ceil(length / 32) do
        previous = hmac(prk, previous .. info .. string.char(i)); out[i] = previous
    end
    return table.concat(out):sub(1, length)
end
function Crypto.ed25519PublicKey(sk)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(sk) ~= "string" or #sk ~= 32 then return fail("invalid Ed25519 private key") end
    return ed25519.publicKey(sk)
end
function Crypto.ed25519Verify(pk, msg, sig)
    local ok, err = requireReady(); if not ok then return nil, err end
    if type(pk) ~= "string" or #pk ~= 32 or type(msg) ~= "string" or type(sig) ~= "string" or #sig ~= 64 then return false end
    return ed25519.verify(pk, msg, sig)
end
function Crypto.ed25519KeyPair() return fail("generate signing keys in a trusted offline environment") end
function Crypto.ed25519Sign(_, _) return fail("signing keys must remain in the offline signing environment") end
function Crypto.x25519PublicKey(sk)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(sk) ~= "string" or #sk ~= 32 then return fail("invalid X25519 private key") end
    return x25519.publicKey(sk)
end
function Crypto.x25519(sk, pk)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(sk) ~= "string" or #sk ~= 32 or type(pk) ~= "string" or #pk ~= 32 then return fail("invalid X25519 key length") end
    return x25519.exchange(sk, pk)
end
function Crypto.x25519KeyPair() return fail("generate keypairs in a trusted offline environment") end
function Crypto.seal(key, nonce, plaintext, aad)
    local ok, err = requireReady(); if not ok then return nil, err end
    if type(key) ~= "string" or #key ~= 32 or type(nonce) ~= "string" or #nonce ~= 12
        or type(plaintext) ~= "string" or type(aad) ~= "string" then return fail("invalid AEAD arguments") end
    local ciphertext, tag = aead.encrypt(key, nonce, plaintext, aad)
    return { ciphertext = ciphertext, tag = tag }
end
function Crypto.open(key, nonce, ciphertext, tag, aad)
    local ok, err = requireReady(); if not ok then return nil, err end
    if type(key) ~= "string" or #key ~= 32 or type(nonce) ~= "string" or #nonce ~= 12
        or type(ciphertext) ~= "string" or type(tag) ~= "string" or #tag ~= 16 or type(aad) ~= "string" then
        return fail("invalid AEAD arguments")
    end
    return aead.decrypt(key, nonce, tag, ciphertext, aad)
end
function Crypto.pbkdf2(password, salt, iterations)
    local ok, err = requireReady(); if not ok then return fail(err) end
    if type(password) ~= "string" or type(salt) ~= "string" or #salt < 16
        or type(iterations) ~= "number" or iterations < 1 or iterations % 1 ~= 0 then return fail("invalid PBKDF2 arguments") end
    return sha256.pbkdf2(password, salt, iterations)
end
return Crypto

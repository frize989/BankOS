-- Run in-game with: lua tests/in_game/crypto_smoke.lua
-- Uses only vendored CCryptoLib; no Classic Peripherals or random seed required.

local crypto = dofile("/lib/crypto.lua")
local ok, err = crypto.init()
if not ok then error("Crypto provider unavailable: " .. tostring(err), 0) end

local function expect(condition, message)
    if not condition then error("FAIL: " .. message, 0) end
end
local function hex(data)
    return (data:gsub(".", function(byte) return string.format("%02x", string.byte(byte)) end))
end
local function unhex(data)
    data = data:gsub("[^%x]", "")
    return (data:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

expect(hex(crypto.sha256("abc")) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "SHA-256 vector")

-- RFC 5869, test case 1.
local ikm = string.rep(string.char(0x0b), 22)
local salt, info = "", ""
for i = 0x00, 0x0c do salt = salt .. string.char(i) end
for i = 0xf0, 0xf9 do info = info .. string.char(i) end
local okm, hkdfErr = crypto.hkdf(ikm, salt, info, 42)
expect(okm ~= nil, hkdfErr or "HKDF")
expect(hex(okm) == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865", "HKDF RFC 5869 vector")

local pbkdf, pbkdfErr = crypto.pbkdf2("password", "salt", 1)
expect(pbkdf ~= nil, pbkdfErr or "PBKDF2")
expect(hex(pbkdf) == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b", "PBKDF2 vector")

-- RFC 8032 Ed25519 test vector 1.
local edPublic = unhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
local edSignature = unhex("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ..
    "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
expect(crypto.ed25519Verify(edPublic, "", edSignature) == true, "Ed25519 valid signature")
expect(crypto.ed25519Verify(edPublic, "modified", edSignature) == false, "Ed25519 altered message rejection")

-- RFC 7748 X25519 public-key vector.
local alicePrivate = unhex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
local alicePublic = unhex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
expect(crypto.x25519PublicKey(alicePrivate) == alicePublic, "X25519 public-key vector")

-- X25519 agreement using two fixed test-only private keys.
local bobPrivate = unhex("5dab087e624a8a4b79e17f8b83800ee6f3bb1292618b6fd1c2f8b27ff88e0eb")
local bobPublic = crypto.x25519PublicKey(bobPrivate)
local sharedAB = crypto.x25519(alicePrivate, bobPublic)
local sharedBA = crypto.x25519(bobPrivate, alicePublic)
expect(sharedAB ~= nil and sharedAB == sharedBA, "X25519 shared-secret agreement")

-- RFC 7539 section 2.8.2 ChaCha20-Poly1305 known-answer vector.
local plain = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
local aad = unhex("50515253c0c1c2c3c4c5c6c7")
local key = unhex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
local nonce = unhex("070000004041424344454647")
local expectedCipher = unhex(
    "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6" ..
    "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36" ..
    "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc" ..
    "3ff4def08e4b7a9de576d26586cec64b6116")
local expectedTag = unhex("1ae10b594f09e26a7e902ecbd0600691")
local sealed, sealErr = crypto.seal(key, nonce, plain, aad)
expect(sealed ~= nil, sealErr or "AEAD")
expect(sealed.ciphertext == expectedCipher, "ChaCha20-Poly1305 ciphertext vector")
expect(sealed.tag == expectedTag, "ChaCha20-Poly1305 tag vector")
expect(crypto.open(key, nonce, sealed.ciphertext, sealed.tag, aad) == plain, "AEAD decrypt")
expect(crypto.open(key, nonce, sealed.ciphertext .. "x", sealed.tag, aad) == nil, "AEAD tamper rejection")

-- Explicitly verify that unsafe in-game key generation is disabled.
expect(crypto.randomBytes(32) == nil, "randomBytes must remain disabled")
expect(crypto.ed25519KeyPair() == nil, "Ed25519 key generation must remain offline-only")
expect(crypto.x25519KeyPair() == nil, "X25519 key generation must remain offline-only")

print("NOVA Bank software crypto smoke tests passed.")
print("This is an in-game smoke test, not a complete security audit.")

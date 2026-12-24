-- Run in-game with: lua tests/in_game/crypto_smoke.lua
-- Requires Classic Peripherals Cryptographic Accelerator connected to this computer.

local crypto = dofile("/lib/crypto.lua")

local ok, err = crypto.init()
if not ok then
    error("Crypto provider unavailable: " .. tostring(err), 0)
end

local function expect(condition, message)
    if not condition then error("FAIL: " .. message, 0) end
end

local function hex(data)
    return (data:gsub(".", function(byte)
        return string.format("%02x", string.byte(byte))
    end))
end

expect(hex(crypto.sha256("abc")) ==
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "SHA-256 known-answer vector")

-- RFC 5869, test case 1 (HKDF-HMAC-SHA-256).
local ikmVector = string.rep(string.char(0x0b), 22)
local saltVector = ""
for value = 0x00, 0x0c do saltVector = saltVector .. string.char(value) end
local infoVector = ""
for value = 0xf0, 0xf9 do infoVector = infoVector .. string.char(value) end
local okmVector, hkdfVectorError = crypto.hkdf(ikmVector, saltVector, infoVector, 42)
expect(okmVector ~= nil, hkdfVectorError or "HKDF RFC 5869 vector")
expect(hex(okmVector) ==
    "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865",
    "HKDF RFC 5869 test case 1")

local ed, edErr = crypto.ed25519KeyPair()
expect(ed ~= nil, edErr or "Ed25519 key generation")

local message = "NOVA Bank integration test"
local signature, signErr = crypto.ed25519Sign(ed.privateKey, message)
expect(signature ~= nil, signErr or "Ed25519 signing")
expect(crypto.ed25519Verify(ed.publicKey, message, signature) == true, "Ed25519 valid signature")
expect(crypto.ed25519Verify(ed.publicKey, message .. "!", signature) == false, "Ed25519 altered message rejection")

local xA, xAErr = crypto.x25519KeyPair()
local xB, xBErr = crypto.x25519KeyPair()
expect(xA ~= nil and xB ~= nil, xAErr or xBErr or "X25519 key generation")

local sharedA, sharedAErr = crypto.x25519(xA.privateKey, xB.publicKey)
local sharedB, sharedBErr = crypto.x25519(xB.privateKey, xA.publicKey)
expect(sharedA ~= nil and sharedB ~= nil, sharedAErr or sharedBErr or "X25519 exchange")
expect(sharedA == sharedB, "X25519 shared-secret agreement")

local ikm = crypto.randomBytes(32)
local salt = crypto.randomBytes(32)
local keyA, keyAErr = crypto.hkdf(ikm, salt, "nova_bank_v1/test/a", 32)
local keyB, keyBErr = crypto.hkdf(ikm, salt, "nova_bank_v1/test/b", 32)
expect(keyA ~= nil and keyB ~= nil, keyAErr or keyBErr or "HKDF")
expect(keyA ~= keyB, "HKDF domain separation")

local aeadKey = crypto.randomBytes(32)
local nonce = crypto.randomBytes(12)
local aad = "nova_bank_v1/test"
local plaintext = "authenticated payload"
local sealed, sealErr = crypto.seal(aeadKey, nonce, plaintext, aad)
expect(sealed ~= nil, sealErr or "AEAD encryption")

local opened = crypto.open(aeadKey, nonce, sealed.ciphertext, sealed.tag, aad)
expect(opened == plaintext, "AEAD decrypt")

local tampered = sealed.ciphertext .. "x"
expect(crypto.open(aeadKey, nonce, tampered, sealed.tag, aad) == nil, "AEAD ciphertext tamper rejection")
expect(crypto.open(aeadKey, nonce, sealed.ciphertext, sealed.tag, aad .. "!") == nil, "AEAD AAD tamper rejection")

print("NOVA Bank cryptographic smoke tests passed.")
print("This is an in-game smoke test, not a complete security audit.")

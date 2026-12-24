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

local function unhex(data)
    data = data:gsub("[^%x]", "")
    return (data:gsub("..", function(pair)
        return string.char(tonumber(pair, 16))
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

local pbkdfVector, pbkdfError = crypto.pbkdf2("password", "salt", 1)
expect(pbkdfVector ~= nil, pbkdfError or "PBKDF2")
expect(hex(pbkdfVector) ==
    "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b",
    "PBKDF2-HMAC-SHA-256 known-answer vector")

-- RFC 8032 Ed25519 test vector 1.
local edVectorSecret = unhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
local edVectorPublic = unhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
local edVectorSignature = unhex(
    "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ..
    "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
expect(crypto.ed25519PublicKey(edVectorSecret) == edVectorPublic, "Ed25519 RFC 8032 public-key vector")
expect(crypto.ed25519Verify(edVectorPublic, "", edVectorSignature) == true, "Ed25519 RFC 8032 signature vector")

-- RFC 7748 X25519 Alice public-key vector.
local xVectorSecret = unhex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
local xVectorPublic = unhex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
expect(crypto.x25519PublicKey(xVectorSecret) == xVectorPublic, "X25519 RFC 7748 public-key vector")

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

-- RFC 7539 section 2.8.2 ChaCha20-Poly1305 known-answer vector.
local vectorPlaintext = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
local vectorAAD = unhex("50515253c0c1c2c3c4c5c6c7")
local vectorKey = unhex(
    "808182838485868788898a8b8c8d8e8f" ..
    "909192939495969798999a9b9c9d9e9f")
local vectorNonce = unhex("070000004041424344454647")
local vectorCiphertext = unhex(
    "d31a8d34648e60db7b86afbc53ef7ec2" ..
    "a4aded51296e08fea9e2b5a736ee62d6" ..
    "3dbea45e8ca9671282fafb69da92728b" ..
    "1a71de0a9e060b2905d6a5b67ecd3b36" ..
    "92ddbd7f2d778b8c9803aee328091b58" ..
    "fab324e4fad675945585808b4831d7bc" ..
    "3ff4def08e4b7a9de576d26586cec64b" ..
    "6116")
local vectorTag = unhex("1ae10b594f09e26a7e902ecbd0600691")
local vectorResult, vectorError = crypto.seal(vectorKey, vectorNonce, vectorPlaintext, vectorAAD)
expect(vectorResult ~= nil, vectorError or "ChaCha20-Poly1305 RFC vector")
expect(vectorResult.ciphertext == vectorCiphertext, "ChaCha20-Poly1305 RFC ciphertext")
expect(vectorResult.tag == vectorTag, "ChaCha20-Poly1305 RFC tag")

print("NOVA Bank cryptographic smoke tests passed.")
print("This is an in-game smoke test, not a complete security audit.")

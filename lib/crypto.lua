-- NOVA Bank cryptographic provider adapter.
-- Production mode requires Classic Peripherals Cryptographic Accelerator.
-- No insecure software-randomness fallback is permitted here.

local Crypto = {}

local acceleratorName
local acceleratorMethods = {}
local aead
local sha256Module
local ready = false

local REQUIRED_METHODS = {
    "randomBytes",
    "generatePrivateKey",
    "sha256",
    "hmacSha256",
    "derivePublicKey",
    "sign",
    "verify",
    "deriveEcdhPublicKey",
    "computeSharedSecret",
}

local function fail(message)
    return nil, "NOVA_CRYPTO: " .. message
end

local function findAccelerator()
    if not peripheral or type(peripheral.getNames) ~= "function" then
        return nil, "Peripheral API unavailable"
    end

    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType and peripheral.hasType(name, "cryptographic_accelerator") then
                local methods = peripheral.getMethods(name) or {}
                local available = {}
                for _, method in ipairs(methods) do
                    available[method] = true
                end

                local missing = {}
                for _, method in ipairs(REQUIRED_METHODS) do
                    if not available[method] then
                        missing[#missing + 1] = method
                    end
                end

                if #missing == 0 then
                    return name, available
                end
        end
    end

    return nil, "No compatible cryptographic_accelerator peripheral found"
end

local function acceleratorCall(method, ...)
    if not acceleratorName then
        return nil, "Cryptographic accelerator is not initialized"
    end

    if not peripheral.isPresent(acceleratorName) then
        ready = false
        acceleratorName = nil
        return nil, "Cryptographic accelerator disconnected"
    end

    if not acceleratorMethods[method] then
        return nil, "Unsupported accelerator method: " .. method
    end

    local ok, result = pcall(peripheral.call, acceleratorName, method, ...)
    if not ok then
        ready = false
        return nil, "Accelerator call failed: " .. tostring(result)
    end

    if result == nil then
        return nil, "Accelerator returned no result: " .. method
    end

    return result
end

local function requireReady()
    if not ready then
        return nil, "Cryptographic provider is not ready"
    end
    if not acceleratorName or not peripheral.isPresent(acceleratorName) then
        ready = false
        acceleratorName = nil
        return nil, "Cryptographic accelerator disconnected"
    end
    return true
end

function Crypto.init()
    ready = false
    acceleratorName = nil
    acceleratorMethods = {}

    local name, methodsOrError = findAccelerator()
    if not name then
        return fail(methodsOrError)
    end

    acceleratorName = name
    acceleratorMethods = methodsOrError

    local ok, result = pcall(function()
        local randomProbe = assert(acceleratorCall("randomBytes", 32))
        assert(type(randomProbe) == "string" and #randomProbe == 32, "randomBytes must return 32 raw bytes")

        local hashProbe = assert(acceleratorCall("sha256", "NOVA Bank crypto self-test", false))
        assert(type(hashProbe) == "string" and #hashProbe == 32, "sha256(binary) must return 32 raw bytes")

        local macProbe = assert(acceleratorCall("hmacSha256", string.rep("\0", 32), "NOVA Bank crypto self-test", false))
        assert(type(macProbe) == "string" and #macProbe == 32, "hmacSha256(binary) must return 32 raw bytes")

        local edSecret = assert(acceleratorCall("generatePrivateKey"))
        local edPublic = assert(acceleratorCall("derivePublicKey", edSecret))
        local signature = assert(acceleratorCall("sign", "NOVA-ED25519-SELF-TEST", edSecret))
        assert(acceleratorCall("verify", "NOVA-ED25519-SELF-TEST", signature, edPublic) == true, "Ed25519 self-test failed")

        local xSecretA = assert(acceleratorCall("generatePrivateKey"))
        local xSecretB = assert(acceleratorCall("generatePrivateKey"))
        local xPublicA = assert(acceleratorCall("deriveEcdhPublicKey", xSecretA))
        local xPublicB = assert(acceleratorCall("deriveEcdhPublicKey", xSecretB))
        local sharedA = assert(acceleratorCall("computeSharedSecret", xSecretA, xPublicB))
        local sharedB = assert(acceleratorCall("computeSharedSecret", xSecretB, xPublicA))
        assert(type(sharedA) == "string" and #sharedA == 32, "X25519 shared secret has invalid length")
        assert(sharedA == sharedB, "X25519 agreement self-test failed")

        package.path = "/vendor/ccryptolib/?.lua;" .. package.path
        aead = require("ccryptolib.aead")
        sha256Module = require("ccryptolib.sha256")

        local aeadKey = assert(acceleratorCall("randomBytes", 32))
        local aeadNonce = assert(acceleratorCall("randomBytes", 12))
        local plaintext = "NOVA-AEAD-SELF-TEST"
        local aad = "nova_bank_v1"
        local ciphertext, tag = aead.encrypt(aeadKey, aeadNonce, plaintext, aad)
        assert(aead.decrypt(aeadKey, aeadNonce, tag, ciphertext, aad) == plaintext, "ChaCha20-Poly1305 self-test failed")
        assert(aead.decrypt(aeadKey, aeadNonce, tag, ciphertext .. "x", aad) == nil, "AEAD tamper test failed")
    end)

    if not ok then
        acceleratorName = nil
        acceleratorMethods = {}
        aead = nil
        sha256Module = nil
        return fail(tostring(result))
    end

    ready = true
    return true
end

function Crypto.isReady()
    return requireReady() == true
end

function Crypto.randomBytes(length)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(length) ~= "number" or length < 1 or length % 1 ~= 0 or length > 65536 then
        return fail("Invalid random byte count")
    end
    local bytes, callError = acceleratorCall("randomBytes", length)
    if not bytes then return fail(callError) end
    if type(bytes) ~= "string" or #bytes ~= length then
        ready = false
        return fail("Invalid random byte response")
    end
    return bytes
end

function Crypto.sha256(data)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(data) ~= "string" then return fail("sha256 expects a string") end
    local digest, callError = acceleratorCall("sha256", data, false)
    if not digest then return fail(callError) end
    if #digest ~= 32 then return fail("Invalid SHA-256 response") end
    return digest
end

function Crypto.hmacSha256(key, data)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(key) ~= "string" or type(data) ~= "string" then
        return fail("hmacSha256 expects string key and data")
    end
    local mac, callError = acceleratorCall("hmacSha256", key, data, false)
    if not mac then return fail(callError) end
    if #mac ~= 32 then return fail("Invalid HMAC-SHA-256 response") end
    return mac
end

-- RFC 5869 HKDF using the accelerator's HMAC-SHA-256 implementation.
function Crypto.hkdf(ikm, salt, info, outputLength)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(ikm) ~= "string" or type(salt) ~= "string" or type(info) ~= "string" then
        return fail("hkdf expects string inputs")
    end
    if type(outputLength) ~= "number" or outputLength < 1 or outputLength > 8160 or outputLength % 1 ~= 0 then
        return fail("HKDF output length must be between 1 and 8160 bytes")
    end

    local actualSalt = (#salt == 0) and string.rep("\0", 32) or salt
    local prk, extractError = Crypto.hmacSha256(actualSalt, ikm)
    if not prk then return fail(extractError) end

    local output, previous = {}, ""
    local blocks = math.ceil(outputLength / 32)
    for index = 1, blocks do
        previous, err = Crypto.hmacSha256(prk, previous .. info .. string.char(index))
        if not previous then return fail(err) end
        output[index] = previous
    end
    return table.concat(output):sub(1, outputLength)
end

function Crypto.ed25519PublicKey(privateKey)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(privateKey) ~= "string" or #privateKey ~= 32 then
        return fail("Invalid Ed25519 private key length")
    end
    local public, callError = acceleratorCall("derivePublicKey", privateKey)
    if not public then return fail(callError) end
    if #public ~= 32 then return fail("Invalid Ed25519 public key length") end
    return public
end

function Crypto.ed25519KeyPair()
    local secret, callError = acceleratorCall("generatePrivateKey")
    if not secret then return fail(callError) end
    if type(secret) ~= "string" or #secret ~= 32 then return fail("Invalid Ed25519 private key length") end
    local public, publicError = acceleratorCall("derivePublicKey", secret)
    if not public then return fail(publicError) end
    return { publicKey = public, privateKey = secret }
end

function Crypto.ed25519Sign(privateKey, message)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(privateKey) ~= "string" or #privateKey ~= 32 or type(message) ~= "string" then
        return fail("Invalid Ed25519 signing arguments")
    end
    local signature, callError = acceleratorCall("sign", message, privateKey)
    if not signature then return fail(callError) end
    if #signature ~= 64 then return fail("Invalid Ed25519 signature length") end
    return signature
end

function Crypto.ed25519Verify(publicKey, message, signature)
    local ok, err = requireReady()
    if not ok then return nil, err end
    if type(publicKey) ~= "string" or #publicKey ~= 32 or type(message) ~= "string"
        or type(signature) ~= "string" or #signature ~= 64 then
        return false
    end
    local result, callError = acceleratorCall("verify", message, signature, publicKey)
    if result == nil then return fail(callError) end
    return result == true
end

function Crypto.x25519PublicKey(privateKey)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(privateKey) ~= "string" or #privateKey ~= 32 then
        return fail("Invalid X25519 private key length")
    end
    local public, callError = acceleratorCall("deriveEcdhPublicKey", privateKey)
    if not public then return fail(callError) end
    if #public ~= 32 then return fail("Invalid X25519 public key length") end
    return public
end

function Crypto.x25519KeyPair()
    local secret, callError = acceleratorCall("generatePrivateKey")
    if not secret then return fail(callError) end
    if type(secret) ~= "string" or #secret ~= 32 then return fail("Invalid X25519 private key length") end
    local public, publicError = acceleratorCall("deriveEcdhPublicKey", secret)
    if not public then return fail(publicError) end
    return { publicKey = public, privateKey = secret }
end

function Crypto.x25519(privateKey, peerPublicKey)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(privateKey) ~= "string" or #privateKey ~= 32
        or type(peerPublicKey) ~= "string" or #peerPublicKey ~= 32 then
        return fail("Invalid X25519 key length")
    end
    local secret, callError = acceleratorCall("computeSharedSecret", privateKey, peerPublicKey)
    if not secret then return fail(callError) end
    if #secret ~= 32 then return fail("Invalid X25519 shared-secret length") end
    return secret
end

-- Nonces are supplied by the caller. The caller must guarantee uniqueness per key.
function Crypto.seal(key, nonce, plaintext, associatedData)
    local ok, err = requireReady()
    if not ok then return nil, err end
    if type(key) ~= "string" or #key ~= 32 or type(nonce) ~= "string" or #nonce ~= 12
        or type(plaintext) ~= "string" or type(associatedData) ~= "string" then
        return fail("Invalid ChaCha20-Poly1305 arguments")
    end
    local ciphertext, tag = aead.encrypt(key, nonce, plaintext, associatedData)
    return { ciphertext = ciphertext, tag = tag }
end

function Crypto.open(key, nonce, ciphertext, tag, associatedData)
    local ok, err = requireReady()
    if not ok then return nil, err end
    if type(key) ~= "string" or #key ~= 32 or type(nonce) ~= "string" or #nonce ~= 12
        or type(ciphertext) ~= "string" or type(tag) ~= "string" or #tag ~= 16
        or type(associatedData) ~= "string" then
        return fail("Invalid ChaCha20-Poly1305 arguments")
    end
    return aead.decrypt(key, nonce, tag, ciphertext, associatedData)
end

function Crypto.pbkdf2(password, salt, iterations)
    local ok, err = requireReady()
    if not ok then return fail(err) end
    if type(password) ~= "string" or type(salt) ~= "string" or #salt < 16
        or type(iterations) ~= "number" or iterations < 1 or iterations % 1 ~= 0 then
        return fail("Invalid PBKDF2 arguments")
    end
    return sha256Module.pbkdf2(password, salt, iterations)
end

return Crypto

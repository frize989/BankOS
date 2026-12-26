-- Owner-controlled primary NOVA ADMIN bootstrap.
-- Run once on the central server: lua src/server/bootstrap_admin.lua
if not fs.exists("/config/bankos-server.lua") then
    error("Missing /config/bankos-server.lua; configure the installation first.")
end
local config = dofile("/config/bankos-server.lua")
if type(config) ~= "table" or type(config.installation_id) ~= "string"
    or #config.installation_id < 8 or config.installation_id:match("^REPLACE") then
    error("Invalid server installation configuration.")
end

local Crypto = dofile("/lib/crypto.lua")
local ready, cryptoError = Crypto.init()
if not ready then error("Crypto provider unavailable: " .. tostring(cryptoError)) end

local Registry = dofile("/lib/admin_registry.lua")
local registry = Registry.new({
    crypto = Crypto,
    installationId = config.installation_id,
})
local status, statusError = registry:status()
if not status then error("Cannot read administrator registry: " .. tostring(statusError)) end
if status.initialized then
    error("Primary NOVA ADMIN is already initialized. Recovery requires the separate recovery procedure.")
end

print("NOVA ADMIN FIRST-BOOT")
print("This imports one Ed25519 public key. The private key must stay offline.")
write("Public Ed25519 key hex (64 characters): ")
local publicKey = read()
write("Type INITIALIZE NOVA ADMIN ON THIS COMPUTER: ")
local confirmation = read()

local result, bootstrapError = registry:bootstrapPrimary(publicKey, confirmation)
if not result then error("NOVA ADMIN bootstrap failed: " .. tostring(bootstrapError)) end

print("Primary NOVA ADMIN initialized.")
print("Admin ID: " .. result.admin_id)
print("Fingerprint: " .. result.fingerprint)
print("Keep the matching private signing PEM offline.")

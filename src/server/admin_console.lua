-- Local NOVA ADMIN console for signed commands.
-- Destructive actions remain disabled until a real confirmation-token verifier is configured.
if not fs.exists("/config/bankos-server.lua") then
    error("Missing /config/bankos-server.lua; configure the installation first.")
end
local config = dofile("/config/bankos-server.lua")
if type(config) ~= "table" or type(config.installation_id) ~= "string" then
    error("Invalid server installation configuration.")
end

local Crypto = dofile("/lib/crypto.lua")
local ready, cryptoError = Crypto.init()
if not ready then error("Crypto provider unavailable: " .. tostring(cryptoError)) end

local Database = dofile("/lib/database.lua")
local database, databaseError = Database.open({
    crypto = Crypto,
    path = config.database_path or "/data/bankos.journal",
})
if not database then error("BankOS database unavailable: " .. tostring(databaseError)) end
local readOnly, recoveryError = database:isReadOnly()
if readOnly then error("BankOS database is read-only: " .. tostring(recoveryError)) end

local AdminRegistry = dofile("/lib/admin_registry.lua")
local adminRegistry = AdminRegistry.new({
    crypto = Crypto,
    installationId = config.installation_id,
})
local registryStatus, registryError = adminRegistry:status()
if not registryStatus then error("NOVA ADMIN registry is corrupt: " .. tostring(registryError)) end
if not registryStatus.initialized then
    error("Primary NOVA ADMIN is not initialized. Run src/server/bootstrap_admin.lua first.")
end

local Admin = dofile("/lib/admin.lua")
local verifier = Admin.new({
    crypto = Crypto,
    installationId = config.installation_id,
    registryPath = "/data/admin_registry.json",
    replayPath = "/data/admin_replay.json",
    auditPath = "/data/admin_audit.jsonl",
    verifyConfirmation = function()
        return false, "destructive confirmation verifier is not configured"
    end,
})

local DeviceRegistry = dofile("/lib/device_registry.lua")
local deviceRegistry = DeviceRegistry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
    authorize = function(actor, permission)
        if type(actor) ~= "table" or type(actor.grants) ~= "table" then
            return false, "verified local admin command required"
        end
        return actor.grants[permission] == true, "signed command does not grant " .. permission
    end,
})

local UserRegistry = dofile("/lib/user_registry.lua")
local userRegistry = UserRegistry.new({
    database = database,
    crypto = Crypto,
    installationId = config.installation_id,
})

local Supervisor = dofile("/lib/supervisor.lua")
local supervisor = Supervisor.new({
    installationId = config.installation_id,
})
local Dispatcher = dofile("/lib/admin_dispatch.lua")
local dispatcher = Dispatcher.new({
    admin = verifier,
    supervisor = supervisor,
    callbacks = {
        userRegistry = function(operation, target, params, authorized)
            local actor = {
                admin_id = authorized.admin_id,
                device_id = "local-admin-console",
                command_id = authorized.command_id,
                primary = authorized.primary == true,
            }
            if operation == "user.enroll.approve" then
                return userRegistry:approve(target, params.assigned_role, actor)
            elseif operation == "user.disable" then
                return userRegistry:setStatus(target, "disabled", actor, params.reason)
            elseif operation == "user.enable" then
                return userRegistry:setStatus(target, "active", actor, params.reason)
            elseif operation == "user.revoke" then
                return userRegistry:setStatus(target, "revoked", actor, params.reason)
            end
            return nil, "unsupported user operation"
        end,
        deviceRegistry = function(operation, target, params, authorized)
            local actor = {
                user_id = authorized.admin_id,
                device_id = "local-admin-console",
                session_id = authorized.command_id,
                primary = authorized.primary == true,
                grants = { [operation] = true },
            }
            if operation == "device.enroll.approve" then
                return deviceRegistry:approve(target, params.assigned_role, actor)
            elseif operation == "device.disable" then
                return deviceRegistry:setStatus(target, "disabled", actor, params.reason)
            elseif operation == "device.enable" then
                return deviceRegistry:setStatus(target, "active", actor, params.reason)
            elseif operation == "device.revoke" then
                return deviceRegistry:setStatus(target, "revoked", actor, params.reason)
            end
            return nil, "unsupported device operation"
        end,
    },
})

print("NOVA ADMIN — LOCAL SIGNED COMMAND CONSOLE")
print("Paste one signed JSON envelope per command.")
print("Device enrollment approval requires the primary identity.")
print("Destructive commands fail closed until confirmation-token verification is configured.")
local Console = dofile("/lib/admin_console.lua")
Console.run(dispatcher)

-- BankOS boot-time updater.
-- Only signed manifests and hash-verified files are eligible for installation.
-- The stable bootloader and local data/configuration are never update targets.

local Updater = {}
local SETTINGS_PATH = "/settings.lua"
local STATE_PATH = "/data/update_state.json"
local JOURNAL_PATH = "/.update/journal.json"
local STAGE_ROOT = "/.update/stage"
local BACKUP_ROOT = "/.update/backup"
local MAX_FILE_SIZE = 262144
local MAX_TOTAL_SIZE = 2097152
local MAX_FILES = 128

local function readAll(path, binary)
    local h = fs.open(path, binary and "rb" or "r")
    if not h then return nil end
    local data = h.readAll()
    h.close()
    return data
end

local function writeAll(path, data, binary)
    local parent = fs.getDir(path)
    if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
    local h = fs.open(path, binary and "wb" or "w")
    if not h then return nil, "cannot open " .. path end
    h.write(data)
    h.close()
    return true
end

local function jsonDecode(data)
    local ok, value = pcall(textutils.unserializeJSON, data)
    if not ok or type(value) ~= "table" then return nil, "invalid JSON" end
    return value
end

local function jsonEncode(value)
    return textutils.serializeJSON(value)
end

local function getSettings()
    if not fs.exists(SETTINGS_PATH) then return nil, "settings.lua is missing" end
    local ok, value = pcall(dofile, SETTINGS_PATH)
    if not ok or type(value) ~= "table" then return nil, "settings.lua is invalid" end
    return value
end

local function request(url, binary)
    if not http or not http.get then return nil, "HTTP API unavailable or disabled" end
    local ok, response = pcall(http.get, url, {
        ["User-Agent"] = "NOVA-BankOS-Updater",
        ["Accept"] = "application/vnd.github+json",
    }, binary == true)
    if not ok or not response then return nil, "HTTP request failed: " .. tostring(response) end
    local success, body = pcall(function()
        local result = response.readAll()
        response.close()
        return result
    end)
    if not success then
        pcall(function() response.close() end)
        return nil, "could not read HTTP response"
    end
    return body
end

local function toHex(data)
    return (data:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function fromHex(value)
    if type(value) ~= "string" or #value % 2 ~= 0 or value:find("[^%x]") then return nil end
    return (value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function validTag(tag)
    return type(tag) == "string" and #tag > 0 and #tag <= 80 and tag:match("^[%w%._%-]+$") ~= nil
end

local function validPath(path)
    if type(path) ~= "string" or #path < 3 or #path > 180 then return false end
    if path:sub(1, 1) == "/" or path:find("\\", 1, true) or path:find(":", 1, true) then return false end
    if path:find("..", 1, true) or path:find("//", 1, true) then return false end
    if path == "lib/updater.lua" then return false end
    if path == "nova.lua" then return true end
    if path == "config/server.example.lua" or path == "config/client.example.lua"
        or path == "config/role.example.lua" then return true end
    if path:match("^lib/") or path:match("^src/") or path:match("^vendor/ccryptolib/") then
        return path:match("%.lua$") ~= nil or path:match("^vendor/ccryptolib/LICENSE$") ~= nil
    end
    return false
end

local function ensureCrypto()
    local crypto = dofile("/lib/crypto.lua")
    local ok, err = crypto.init()
    if not ok then return nil, err end
    return crypto
end

local function loadState()
    if not fs.exists(STATE_PATH) then
        return { sequence = 0, version = "unknown", tag = "" }
    end
    local decoded, err = jsonDecode(readAll(STATE_PATH) or "")
    if not decoded or type(decoded.sequence) ~= "number" or decoded.sequence < 0 then
        return nil, "update state is corrupt: " .. tostring(err or "invalid sequence")
    end
    return decoded
end

local function saveState(state)
    return writeAll(STATE_PATH, jsonEncode(state))
end

local function rollback()
    if not fs.exists(JOURNAL_PATH) then return true end
    local journal, err = jsonDecode(readAll(JOURNAL_PATH) or "")
    if not journal or type(journal.files) ~= "table" then
        return nil, "update journal is corrupt; manual recovery required"
    end
    for i = #journal.files, 1, -1 do
        local item = journal.files[i]
        if type(item.path) ~= "string" or not validPath(item.path) then
            return nil, "unsafe path in update journal"
        end
        local target = "/" .. item.path
        local backup = BACKUP_ROOT .. "/" .. item.path
        if item.had_old then
            if fs.exists(backup) then
                if fs.exists(target) then fs.delete(target) end
                local parent = fs.getDir(target)
                if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
                fs.move(backup, target)
            elseif not fs.exists(target) then
                return nil, "missing both original and backup for " .. item.path
            end
        else
            if fs.exists(target) then fs.delete(target) end
        end
    end
    if journal.old_state then
        local stateOk, stateError = saveState(journal.old_state)
        if not stateOk then return nil, "could not restore update state: " .. tostring(stateError) end
    end
    fs.delete(JOURNAL_PATH)
    if fs.exists(STAGE_ROOT) then fs.delete(STAGE_ROOT) end
    if fs.exists(BACKUP_ROOT) then fs.delete(BACKUP_ROOT) end
    return true
end

local function applyFiles(manifest, tag, oldState)
    local plan = {}
    for _, item in ipairs(manifest.files) do
        plan[#plan + 1] = {
            path = item.path,
            had_old = fs.exists("/" .. item.path),
        }
    end
    if fs.exists(BACKUP_ROOT) then fs.delete(BACKUP_ROOT) end
    fs.makeDir(BACKUP_ROOT)
    local ok, err = writeAll(JOURNAL_PATH, jsonEncode({
        tag = tag,
        files = plan,
        old_state = oldState,
    }))
    if not ok then return nil, err end

    for _, item in ipairs(manifest.files) do
        local target = "/" .. item.path
        local staged = STAGE_ROOT .. "/" .. item.path
        local backup = BACKUP_ROOT .. "/" .. item.path
        local parent = fs.getDir(target)
        if parent ~= "" and not fs.exists(parent) then fs.makeDir(parent) end
        if fs.exists(target) then
            local backupParent = fs.getDir(backup)
            if backupParent ~= "" and not fs.exists(backupParent) then fs.makeDir(backupParent) end
            fs.move(target, backup)
        end
        fs.move(staged, target)
    end

    local stateOk, stateError = saveState({
        sequence = manifest.sequence,
        version = manifest.version,
        tag = tag,
    })
    if not stateOk then return nil, "could not persist update state: " .. tostring(stateError) end

    fs.delete(JOURNAL_PATH)
    if fs.exists("/.update") then fs.delete("/.update") end
    return true
end

local function validateManifest(manifest, tag, settings)
    if manifest.format ~= 1 or manifest.tag ~= tag then return nil, "manifest format/tag mismatch" end
    if type(manifest.version) ~= "string" or #manifest.version > 40 then return nil, "invalid version" end
    if type(manifest.sequence) ~= "number" or manifest.sequence < 1 or manifest.sequence % 1 ~= 0 then return nil, "invalid sequence" end
    if type(manifest.files) ~= "table" or #manifest.files < 1 or #manifest.files > MAX_FILES then return nil, "invalid file list" end
    local total, seen = 0, {}
    for _, item in ipairs(manifest.files) do
        if type(item) ~= "table" or not validPath(item.path) then return nil, "manifest contains a forbidden path" end
        if seen[item.path] then return nil, "duplicate manifest path" end
        seen[item.path] = true
        if type(item.size) ~= "number" or item.size < 1 or item.size > MAX_FILE_SIZE or item.size % 1 ~= 0 then
            return nil, "invalid size for " .. item.path
        end
        if type(item.sha256) ~= "string" or #item.sha256 ~= 64 or item.sha256:find("[^%x]") then
            return nil, "invalid SHA-256 for " .. item.path
        end
        total = total + item.size
        if total > MAX_TOTAL_SIZE then return nil, "release exceeds download size limit" end
    end
    if manifest.min_bootloader and manifest.min_bootloader ~= 1 then
        return nil, "release requires an unsupported bootloader version"
    end
    return true
end

function Updater.recover()
    return rollback()
end

function Updater.run()
    if not fs.exists("/lib/crypto.lua") then return nil, "crypto module missing; updater skipped" end
    local recovered, recoveryError = rollback()
    if not recovered then return nil, recoveryError end

    local settings, settingsError = getSettings()
    if not settings then return nil, settingsError end
    local state, stateError = loadState()
    if not state then return nil, stateError end

    local releaseInfo, httpError = request(settings.github_api or "", false)
    if not releaseInfo then return nil, "update check unavailable: " .. tostring(httpError) end
    local release, decodeError = jsonDecode(releaseInfo)
    if not release then return nil, "GitHub release response invalid: " .. tostring(decodeError) end
    local tag = release.tag_name
    if not validTag(tag) then return nil, "GitHub returned an invalid release tag" end

    local rawBase = settings.github_raw or ""
    if rawBase == "" then return nil, "GitHub raw URL is not configured" end
    local manifestRaw, manifestError = request(rawBase .. "/" .. tag .. "/release/manifest.json", false)
    if not manifestRaw then return nil, "manifest unavailable: " .. tostring(manifestError) end
    local signatureHex, signatureError = request(rawBase .. "/" .. tag .. "/release/manifest.sig", false)
    if not signatureHex then return nil, "manifest signature unavailable: " .. tostring(signatureError) end

    local publicKey = fromHex(settings.release_public_key or "")
    local signature = fromHex(signatureHex:gsub("%s", ""))
    if not publicKey or #publicKey ~= 32 or not signature or #signature ~= 64 then
        return nil, "release public key is not provisioned or signature encoding is invalid"
    end
    local crypto, cryptoError = ensureCrypto()
    if not crypto then return nil, "cryptography unavailable: " .. tostring(cryptoError) end
    local valid, verifyError = crypto.ed25519Verify(publicKey, manifestRaw, signature)
    if valid ~= true then return nil, "manifest signature verification failed: " .. tostring(verifyError or "invalid signature") end

    local manifest, manifestError2 = jsonDecode(manifestRaw)
    if not manifest then return nil, "signed manifest JSON invalid: " .. tostring(manifestError2) end
    local validManifest, validationError = validateManifest(manifest, tag, settings)
    if not validManifest then return nil, validationError end
    if manifest.sequence <= math.max(state.sequence or 0, settings.release_sequence or 0) then
        return true, "already current or release rollback rejected"
    end

    if fs.getFreeSpace("/") < MAX_TOTAL_SIZE * 2 then return nil, "insufficient free space for staged update and rollback" end

    if fs.exists(STAGE_ROOT) then fs.delete(STAGE_ROOT) end
    fs.makeDir(STAGE_ROOT)
    for _, item in ipairs(manifest.files) do
        local url = rawBase .. "/" .. tag .. "/" .. item.path
        local data, downloadError = request(url, true)
        if not data then
            fs.delete(STAGE_ROOT)
            return nil, "download failed for " .. item.path .. ": " .. tostring(downloadError)
        end
        if #data ~= item.size then
            fs.delete(STAGE_ROOT)
            return nil, "size mismatch for " .. item.path
        end
        if toHex(crypto.sha256(data)) ~= item.sha256:lower() then
            fs.delete(STAGE_ROOT)
            return nil, "hash mismatch for " .. item.path
        end
        local writeOk, writeError = writeAll(STAGE_ROOT .. "/" .. item.path, data, true)
        if not writeOk then
            fs.delete(STAGE_ROOT)
            return nil, writeError
        end
    end

    local applied, applyError = applyFiles(manifest, tag, state)
    if not applied then
        local restored, restoreError = rollback()
        if not restored then return nil, "update failed and rollback failed: " .. tostring(restoreError) end
        return nil, "update installation failed: " .. tostring(applyError)
    end
    return true, "updated to " .. manifest.version
end

return Updater

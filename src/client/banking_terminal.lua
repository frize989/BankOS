-- NOVA customer/banker terminal.
-- The user passphrase is used only for local SCRAM proof derivation and is never sent.
local function stop(message)
    print("BANKOS CLIENT ERROR")
    print(tostring(message))
    return false
end

if not fs.exists("/config/bankos-client.lua") then
    stop("Missing /config/bankos-client.lua; copy config/client.example.lua and fill in the endpoint values.")
    return
end
local configOk, config = pcall(dofile, "/config/bankos-client.lua")
if not configOk or type(config) ~= "table" then stop("Invalid client configuration: " .. tostring(config)); return end
if type(config.installation_id) ~= "string" or #config.installation_id < 8
    or type(config.device_id) ~= "string" or #config.device_id < 5
    or type(config.rednet_server_id) ~= "number" or config.rednet_server_id < 0
    or config.rednet_server_id > 65535 or config.rednet_server_id % 1 ~= 0
    or type(config.pinned_server_x25519_public_key) ~= "string"
    or #config.pinned_server_x25519_public_key ~= 64
    or config.pinned_server_x25519_public_key:find("[^%x]") then
    stop("Invalid installation, device, server ID, or pinned server key.")
    return
end

local function readPrivateKey(path)
    if type(path) ~= "string" or path == "" or not fs.exists(path) then return nil, "key file not found: " .. tostring(path) end
    local handle = fs.open(path, "r")
    if not handle then return nil, "cannot open key file: " .. path end
    local encoded = handle.readAll()
    handle.close()
    if type(encoded) ~= "string" then return nil, "cannot read key file" end
    encoded = encoded:gsub("%s", "")
    if #encoded ~= 64 or encoded:find("[^%x]") then return nil, "X25519 key file must contain 64 hex characters" end
    return encoded
end

local Crypto = dofile("/lib/crypto.lua")
local cryptoReady, cryptoError = Crypto.init()
if not cryptoReady then stop("Crypto self-test failed: " .. tostring(cryptoError)); return end
local Protocol = dofile("/lib/network_protocol.lua")
local deviceHex, keyError = readPrivateKey(config.device_x25519_key_path or "/keys/device-x25519-runtime.hex")
if not deviceHex then stop(keyError); return end
local devicePrivateKey = Protocol.decodeHex(deviceHex, 32)
local pinnedServerKey = Protocol.decodeHex(config.pinned_server_x25519_public_key, 32)
if not devicePrivateKey or not pinnedServerKey then stop("Invalid X25519 key encoding."); return end

local Database = dofile("/lib/database.lua")
local counterDatabase, databaseError = Database.open({
    crypto = Crypto,
    path = config.counter_database_path or "/data/network-counters.journal",
})
if not counterDatabase then stop("Network counter journal unavailable: " .. tostring(databaseError)); return end
if counterDatabase:isReadOnly() then stop("Network counter journal is read-only."); return end
local CounterStore = dofile("/lib/network_counter_store.lua")
local counterStore, counterError = CounterStore.new(counterDatabase)
if not counterStore then stop("Network counters unavailable: " .. tostring(counterError)); return end

local sessionClient = Protocol.newClient({
    crypto = Crypto,
    canonicalJSON = counterDatabase.canonicalJSON,
    installationId = config.installation_id,
    deviceId = config.device_id,
    devicePrivateKey = devicePrivateKey,
    serverPublicKey = pinnedServerKey,
    counterStore = counterStore,
})
local RednetClient = dofile("/lib/rednet_client.lua")
local client = RednetClient.new({
    sessionClient = sessionClient,
    serverId = config.rednet_server_id,
    timeout = config.request_timeout_seconds or 5,
})
local AuthClient = dofile("/lib/auth_client.lua")
local authClient = AuthClient.new({ crypto = Crypto })

local loggedIn = false
local loggedInRole = nil

local function request(payload, messageType)
    local response, responseType = client:request(payload, messageType)
    if not response then
        print("Network outcome: " .. tostring(responseType))
        print("For a transfer, check transaction history using the same request ID before attempting another transfer.")
        loggedIn = false
        client:close()
        return nil, responseType
    end
    if response.ok ~= true then
        print("Server rejected request: " .. tostring(response.error))
        if response.detail and response.detail ~= "" then print(tostring(response.detail)) end
        if response.error == "login_required" then
            loggedIn = false
            client:close()
        end
        return nil, response.error
    end
    return response, responseType
end

local function login()
    term.clear()
    term.setCursorPos(1, 1)
    print("NOVA BANKOS — USER LOGIN")
    write("NOVA ID: ")
    local userId = read()
    write("Passphrase: ")
    local password = read("*")
    local start, startError = authClient:begin(userId, password)
    if not start then print(tostring(startError)); sleep(2); return false end

    local challengeResponse, challengeType = request(start, "auth.begin")
    if not challengeResponse or challengeType ~= "auth.challenge" or type(challengeResponse.challenge) ~= "table" then
        authClient:clear()
        sleep(2)
        return false
    end
    local proof, proofError = authClient:proof(challengeResponse.challenge)
    if not proof then
        authClient:clear()
        print(tostring(proofError))
        sleep(2)
        return false
    end
    local resultResponse, resultType = request(proof, "auth.proof")
    if not resultResponse or resultType ~= "auth.result" or type(resultResponse.result) ~= "table" then
        authClient:clear()
        sleep(2)
        return false
    end
    local verified, verifyError = authClient:verify(resultResponse.result)
    if not verified then print(tostring(verifyError)); sleep(2); return false end

    print("")
    print("Authenticated as " .. tostring(resultResponse.result.display_name))
    print("Role: " .. tostring(resultResponse.result.role))
    print("Session expires at (epoch ms): " .. tostring(resultResponse.result.expires_at))
    loggedInRole = resultResponse.result.role
    sleep(2)
    return true
end

local function pause()
    print("")
    write("Press Enter...")
    read()
end

local function printBalance()
    write("Account ID: ")
    local accountId = read()
    local response, responseType = request({ type = "account.balance", account_id = accountId }, "account.balance")
    if response and responseType == "bank.response" and type(response.data) == "table" then
        print("Balance: " .. tostring(response.data.balance) .. " " .. tostring(response.data.currency))
        print("Status: " .. tostring(response.data.status))
    end
    pause()
end

local function showHistory()
    write("Account ID: ")
    local accountId = read()
    local response, responseType = request({
        type = "transaction.history", account_id = accountId, limit = 20,
    }, "transaction.history")
    if response and responseType == "bank.response" and type(response.data) == "table" then
        for index, transaction in ipairs(response.data) do
            print(tostring(index) .. ". " .. tostring(transaction.id))
            print("   " .. tostring(transaction.amount) .. " " .. tostring(transaction.currency))
            print("   " .. tostring(transaction.from_account) .. " -> " .. tostring(transaction.to_account))
        end
        if #response.data == 0 then print("No transactions.") end
    end
    pause()
end

local function openAccount()
    write("New account ID: ")
    local accountId = read()
    write("Customer NOVA ID: ")
    local ownerId = read()
    local response, responseType = request({
        type = "account.open",
        account_id = accountId,
        owner_id = ownerId,
        currency = "MARK",
    }, "account.open")
    if response and responseType == "bank.response" and type(response.data) == "table" then
        print("Account opened: " .. tostring(response.data.account_id))
        print("Owner: " .. tostring(response.data.owner_id))
    end
    pause()
end

local function transfer()
    write("Source account: ")
    local fromAccount = read()
    write("Destination account: ")
    local toAccount = read()
    write("Amount in whole Marks: ")
    local amount = tonumber(read())
    write("Request ID (8..96 safe characters; keep it for retries): ")
    local requestId = read()
    local response, responseType = request({
        type = "transaction.transfer",
        request_id = requestId,
        from_account = fromAccount,
        to_account = toAccount,
        amount = amount,
        currency = "MARK",
    }, "transaction.transfer")
    if response and responseType == "bank.response" and type(response.data) == "table" then
        print("Transfer committed.")
        print("Transaction: " .. tostring(response.data.transaction_id))
        print("Amount: " .. tostring(response.data.amount) .. " MARK")
        print("Request ID: " .. tostring(response.data.request_id))
    elseif not response then
        print("Do not invent a new request ID when retrying an uncertain transfer.")
        print("First check transaction history or retry the exact same request ID and payload.")
    end
    pause()
end

while true do
    term.clear()
    term.setCursorPos(1, 1)
    print("NOVA BANKOS — CUSTOMER TERMINAL")
    print("Device: " .. config.device_id)
    print(string.rep("-", 36))
    if not loggedIn then
        print("1. Log in")
        print("0. Exit")
    else
        print("1. Account balance")
        print("2. Transaction history")
        if loggedInRole == "customer" then
            print("3. Transfer Marks")
            print("4. Log out")
        elseif loggedInRole == "banker" then
            print("3. Open customer account")
            print("4. Log out")
        else
            print("3. No merchant operations are enabled yet")
            print("4. Log out")
        end
        print("0. Exit")
    end
    write("Select: ")
    local choice = read()
    if not loggedIn then
        if choice == "1" then loggedIn = login()
        elseif choice == "0" then break
        else print("Unknown option."); sleep(1) end
    else
        if choice == "1" then printBalance()
        elseif choice == "2" then showHistory()
        elseif choice == "3" then
            if loggedInRole == "customer" then
                transfer()
            elseif loggedInRole == "banker" then
                openAccount()
            else
                print("Merchant operations are not implemented.")
                sleep(2)
            end
        elseif choice == "4" then
            local response = client:request({}, "auth.logout")
            if response and response.ok then print("Logged out.") end
            client:close()
            loggedIn = false
            loggedInRole = nil
            sleep(1)
        elseif choice == "0" then
            client:request({}, "auth.logout")
            client:close()
            loggedInRole = nil
            break
        else print("Unknown option."); sleep(1) end
    end
end

authClient:clear()
client:close()
term.clear()
term.setCursorPos(1, 1)
print("NOVA user terminal closed.")

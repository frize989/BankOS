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
local loggedInUserId = nil
local PENDING_TRANSFER_PATH = "/data/pending-transfer.json"

local function loadPendingTransfer()
    if not fs.exists(PENDING_TRANSFER_PATH) then return nil end
    local handle = fs.open(PENDING_TRANSFER_PATH, "r")
    if not handle then return nil, "cannot open pending transfer record" end
    local encoded = handle.readAll()
    handle.close()
    if type(encoded) ~= "string" or #encoded > 8192 then
        return nil, "pending transfer record is invalid or too large"
    end
    local ok, record = pcall(textutils.unserializeJSON, encoded)
    if not ok or type(record) ~= "table" or record.format ~= 1
        or record.device_id ~= config.device_id
        or type(record.user_id) ~= "string"
        or not record.user_id:match("^[%w_%-]+$")
        or type(record.request_id) ~= "string"
        or type(record.payload) ~= "table"
        or record.payload.type ~= "transaction.transfer"
        or record.payload.request_id ~= record.request_id then
        return nil, "pending transfer record is malformed or belongs to another device; preserve it for manual review"
    end
    local expectedPrefix = "req-" .. config.device_id:sub(5):lower() .. "-"
    if record.request_id:sub(1, #expectedPrefix) ~= expectedPrefix then
        return nil, "pending transfer request ID does not match this device"
    end
    local counterText = record.request_id:sub(#expectedPrefix + 1)
    local counterValue = tonumber(counterText)
    if not counterValue or counterValue < 1 or counterValue % 1 ~= 0
        or string.format("%.0f", counterValue) ~= counterText then
        return nil, "pending transfer request counter is malformed"
    end
    for key in pairs(record.payload) do
        if key ~= "type" and key ~= "request_id" and key ~= "from_account"
            and key ~= "to_account" and key ~= "amount" and key ~= "currency" then
            return nil, "pending transfer contains unexpected fields"
        end
    end
    if type(record.payload.from_account) ~= "string"
        or #record.payload.from_account < 1 or #record.payload.from_account > 48
        or not record.payload.from_account:match("^[%w_%-]+$")
        or type(record.payload.to_account) ~= "string"
        or #record.payload.to_account < 1 or #record.payload.to_account > 48
        or not record.payload.to_account:match("^[%w_%-]+$")
        or record.payload.from_account == record.payload.to_account
        or type(record.payload.amount) ~= "number" or record.payload.amount < 1
        or record.payload.amount > 1000000000 or record.payload.amount % 1 ~= 0
        or record.payload.currency ~= "MARK" then
        return nil, "pending transfer payload is invalid"
    end
    return record
end

local function savePendingTransfer(record)
    fs.makeDir("/data")
    local temporary = PENDING_TRANSFER_PATH .. ".tmp"
    if fs.exists(temporary) then fs.delete(temporary) end
    local handle = fs.open(temporary, "w")
    if not handle then return nil, "cannot create pending transfer record" end
    local ok, encoded = pcall(textutils.serializeJSON, record)
    if not ok or type(encoded) ~= "string" then
        handle.close()
        fs.delete(temporary)
        return nil, "cannot encode pending transfer record"
    end
    local wrote, writeError = pcall(handle.write, encoded)
    handle.close()
    if not wrote then
        fs.delete(temporary)
        return nil, tostring(writeError)
    end
    if fs.exists(PENDING_TRANSFER_PATH) then
        fs.delete(temporary)
        return nil, "a pending transfer already exists"
    end
    local moved, moveError = pcall(fs.move, temporary, PENDING_TRANSFER_PATH)
    if not moved then
        if fs.exists(temporary) then fs.delete(temporary) end
        return nil, tostring(moveError)
    end
    return true
end

local function clearPendingTransfer()
    if fs.exists(PENDING_TRANSFER_PATH) then fs.delete(PENDING_TRANSFER_PATH) end
    local temporary = PENDING_TRANSFER_PATH .. ".tmp"
    if fs.exists(temporary) then fs.delete(temporary) end
    return true
end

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
    loggedInUserId = userId
    sleep(2)
    return true
end

local function pause()
    print("")
    write("Press Enter...")
    read()
end

local function showAccounts()
    local response, responseType = request({ type = "account.list", limit = 100 }, "account.list")
    if response and responseType == "bank.response" and type(response.data) == "table" then
        if #response.data == 0 then
            print("No active accounts.")
        else
            for index, account in ipairs(response.data) do
                print(tostring(index) .. ". " .. tostring(account.account_id))
                print("   Balance: " .. tostring(account.balance) .. " " .. tostring(account.currency))
                if account.owner_id then print("   Owner: " .. tostring(account.owner_id)) end
                print("   Status: " .. tostring(account.status))
            end
        end
    end
    pause()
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

local function showReceipt(receipt)
    print("Transfer committed.")
    print("Transaction: " .. tostring(receipt.transaction_id))
    print("Amount: " .. tostring(receipt.amount) .. " " .. tostring(receipt.currency))
    print("Request ID: " .. tostring(receipt.request_id))
end

local function reconcilePendingTransfer()
    local pending, pendingError = loadPendingTransfer()
    if not pending then
        if pendingError then print(pendingError) else print("No pending transfer.") end
        pause()
        return
    end

    local payload = pending.payload
    if pending.user_id ~= loggedInUserId then
        print("This pending transfer belongs to NOVA ID " .. tostring(pending.user_id) .. ".")
        print("Log in as that user to reconcile it. The record has been preserved.")
        pause()
        return
    end

    print("PENDING TRANSFER")
    print("Source: " .. tostring(payload.from_account))
    print("Destination: " .. tostring(payload.to_account))
    print("Amount: " .. tostring(payload.amount) .. " " .. tostring(payload.currency))
    print("Request ID: " .. tostring(pending.request_id))
    print("")
    print("Checking the central idempotency record...")
    local statusResponse, statusType = request({
        type = "transaction.status",
        account_id = payload.from_account,
        request_id = pending.request_id,
    }, "transaction.status")

    if not statusResponse or statusType ~= "bank.response" or type(statusResponse.data) ~= "table" then
        print("The transfer state could not be verified. The pending record was preserved.")
        pause()
        return
    end

    local status = statusResponse.data
    if status.status == "committed" and type(status.receipt) == "table" then
        showReceipt(status.receipt)
        clearPendingTransfer()
        print("Local pending record cleared.")
    elseif status.status == "indeterminate" then
        print("The central database is in recovery mode; the outcome is indeterminate.")
        print("Do not create a new transfer or discard this request.")
        print(tostring(status.reason))
    elseif status.status == "not_found" then
        print("No committed result exists for this request ID in the healthy central journal.")
        print("You can safely retry the exact same payload and request ID.")
        write("Type RETRY to send the same transfer again: ")
        if read() == "RETRY" then
            local response, responseType = request(payload, "transaction.transfer")
            if response and responseType == "bank.response" and type(response.data) == "table"
                and response.data.status == "committed" then
                showReceipt(response.data)
                clearPendingTransfer()
                print("Local pending record cleared.")
            else
                print("Retry did not return a committed receipt. The pending record was preserved.")
            end
        else
            print("No request sent. Pending record preserved.")
        end
    else
        print("Unknown transfer status. The pending record was preserved.")
    end
    pause()
end

local function transfer()
    local existing, existingError = loadPendingTransfer()
    if existing then
        print("A previous transfer is still pending. Reconcile it before starting another.")
        pause()
        return
    elseif existingError then
        print(existingError)
        pause()
        return
    end

    write("Source account: ")
    local fromAccount = read()
    write("Destination account: ")
    local toAccount = read()
    write("Amount in whole Marks: ")
    local amount = tonumber(read())
    if type(fromAccount) ~= "string" or #fromAccount < 1 or #fromAccount > 48
        or not fromAccount:match("^[%w_%-]+$")
        or type(toAccount) ~= "string" or #toAccount < 1 or #toAccount > 48
        or not toAccount:match("^[%w_%-]+$") or fromAccount == toAccount then
        print("Enter two different valid account IDs.")
        pause()
        return
    end
    if type(amount) ~= "number" or amount ~= amount or amount % 1 ~= 0
        or amount < 1 or amount > 1000000000 then
        print("Amount must be a positive whole number of Marks within the limit.")
        pause()
        return
    end

    local requestId, counterError = counterStore:nextRequestId(config.device_id)
    if not requestId then
        print(tostring(counterError))
        print("For an existing installation, run lua src/client/migrate_request_counter.lua once.")
        pause()
        return
    end

    local payload = {
        type = "transaction.transfer",
        request_id = requestId,
        from_account = fromAccount,
        to_account = toAccount,
        amount = amount,
        currency = "MARK",
    }
    print("")
    print("TRANSFER PREVIEW")
    print(tostring(amount) .. " MARK")
    print("From: " .. fromAccount)
    print("To: " .. toAccount)
    print("Request ID: " .. requestId)
    write("Type TRANSFER to authorize: ")
    if read() ~= "TRANSFER" then
        print("Transfer cancelled. No network request was sent.")
        pause()
        return
    end

    local saved, saveError = savePendingTransfer({
        format = 1,
        device_id = config.device_id,
        user_id = loggedInUserId,
        request_id = requestId,
        payload = payload,
        created_at = os.epoch("utc"),
    })
    if not saved then
        print("Transfer was not sent: " .. tostring(saveError))
        pause()
        return
    end

    local response, responseType = request(payload, "transaction.transfer")
    if response and responseType == "bank.response" and type(response.data) == "table"
        and response.data.status == "committed" then
        showReceipt(response.data)
        clearPendingTransfer()
    else
        print("The pending transfer record was kept.")
        print("After reconnecting and logging in, use Reconcile pending transfer.")
        print("Never create a new request ID for this same intended transfer.")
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
        if loggedInRole == "customer" then
            print("1. List my accounts")
            print("2. Account balance")
            print("3. Transaction history")
            print("4. Transfer Marks")
            print("5. Reconcile pending transfer")
            print("6. Log out")
        elseif loggedInRole == "banker" then
            print("1. List active accounts")
            print("2. Account balance")
            print("3. Transaction history")
            print("4. Open customer account")
            print("5. Log out")
        else
            print("Merchant payment operations are not enabled yet.")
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
        if loggedInRole == "merchant" then
            if choice == "4" then
                local response = client:request({}, "auth.logout")
                if response and response.ok then print("Logged out.") end
                client:close()
                loggedIn = false
                loggedInRole = nil
                sleep(1)
            else
                print("Merchant payment operations are not implemented.")
                sleep(2)
            end
        elseif choice == "1" then showAccounts()
        elseif choice == "2" then printBalance()
        elseif choice == "3" then showHistory()
        elseif choice == "4" then
            if loggedInRole == "customer" then
                transfer()
            elseif loggedInRole == "banker" then
                openAccount()
            end
        elseif choice == "5" and loggedInRole == "customer" then
            reconcilePendingTransfer()
        elseif choice == "5" or choice == "6" then
            local response = client:request({}, "auth.logout")
            if response and response.ok then print("Logged out.") end
            client:close()
            loggedIn = false
            loggedInRole = nil
            loggedInUserId = nil
            sleep(1)
        elseif choice == "0" then
            client:request({}, "auth.logout")
            client:close()
            loggedInRole = nil
            loggedInUserId = nil
            break
        else print("Unknown option."); sleep(1) end
    end
end

authClient:clear()
client:close()
term.clear()
term.setCursorPos(1, 1)
print("NOVA user terminal closed.")

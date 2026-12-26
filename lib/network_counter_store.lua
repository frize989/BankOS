-- Durable client-side handshake counters backed by the BankOS journal.
-- The database must live on this device and must not be reset or rolled back.
local CounterStore = {}
CounterStore.__index = CounterStore

local MAX_COUNTER = 9007199254740991
local TABLE_NAME = "network_counters"
local RECORD_KEY = "local"

local function validCounter(value)
    return type(value) == "number" and value == value and value % 1 == 0
        and value >= 0 and value <= MAX_COUNTER
end

function CounterStore.initialize(database)
    assert(type(database) == "table" and type(database.get) == "function"
        and type(database.commit) == "function", "database required")
    if database:get(TABLE_NAME, RECORD_KEY) ~= nil then
        return nil, "network counter record already exists"
    end
    local committed, commitError = database:commit({
        {
            op = "put",
            table = TABLE_NAME,
            key = RECORD_KEY,
            value = { client_counter = 0, server_counter = 0 },
        },
    }, { type = "network_counter_initialize" })
    if not committed then return nil, commitError end
    return true
end

function CounterStore.new(database)
    assert(type(database) == "table" and type(database.get) == "function"
        and type(database.commit) == "function", "database required")
    local state = database:get(TABLE_NAME, RECORD_KEY)
    if type(state) ~= "table" or not validCounter(state.client_counter)
        or not validCounter(state.server_counter) then
        return nil, "network counter record missing or malformed; do not reset it"
    end
    local self = setmetatable({}, CounterStore)
    self.database = database
    return self
end

function CounterStore:_load()
    local state = self.database:get(TABLE_NAME, RECORD_KEY)
    if type(state) ~= "table" or not validCounter(state.client_counter)
        or not validCounter(state.server_counter) then
        return nil, "network counter record missing or malformed"
    end
    return state
end

function CounterStore:next()
    local state, loadError = self:_load()
    if not state then return nil, loadError end
    if state.client_counter >= MAX_COUNTER then return nil, "client handshake counter exhausted" end
    local nextValue = state.client_counter + 1
    state.client_counter = nextValue
    local committed, commitError = self.database:commit({
        { op = "put", table = TABLE_NAME, key = RECORD_KEY, value = state },
    }, { type = "network_client_counter", counter = nextValue })
    if not committed then return nil, commitError end
    return nextValue
end

function CounterStore:acceptServer(counter)
    if not validCounter(counter) or counter < 1 then return nil, "invalid server counter" end
    local state, loadError = self:_load()
    if not state then return nil, loadError end
    if counter <= state.server_counter then return nil, "server handshake counter replayed" end
    state.server_counter = counter
    local committed, commitError = self.database:commit({
        { op = "put", table = TABLE_NAME, key = RECORD_KEY, value = state },
    }, { type = "network_server_counter", counter = counter })
    if not committed then return nil, commitError end
    return true
end

function CounterStore:status()
    local state, loadError = self:_load()
    if not state then return nil, loadError end
    return {
        client_counter = state.client_counter,
        server_counter = state.server_counter,
    }
end

return CounterStore

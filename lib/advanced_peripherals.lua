-- Optional Advanced Peripherals capability registry for BankOS.
-- Missing peripherals never prevent boot. Player/world data is not authentication.
local AP = {}
local knownTypes = {
    chat_box = "chat", player_detector = "players", geo_scanner = "world_scan",
    inventory_manager = "player_inventory", me_bridge = "ae2", rs_bridge = "refined_storage",
    environment_detector = "environment", redstone_integrator = "redstone",
    colony_integrator = "colony", colony_integrator_turtle = "colony_turtle",
}
local function methodsFor(name)
    local ok, methods = pcall(peripheral.getMethods, name)
    local out = {}
    if ok and type(methods) == "table" then for _, method in ipairs(methods) do out[method] = true end end
    return out
end
function AP.scan()
    local found = {}
    if not peripheral or type(peripheral.getNames) ~= "function" then return found end
    for _, name in ipairs(peripheral.getNames()) do
        local types = {}
        if peripheral.getType then
            local ok, result = pcall(peripheral.getType, name)
            if ok then
                if type(result) == "table" then for _, value in ipairs(result) do types[value] = true end
                elseif type(result) == "string" then types[result] = true end
            end
        end
        if peripheral.hasType then
            for peripheralType in pairs(knownTypes) do
                local ok, matches = pcall(peripheral.hasType, name, peripheralType)
                if ok and matches then types[peripheralType] = true end
            end
        end
        for peripheralType, capability in pairs(knownTypes) do
            if types[peripheralType] then
                found[capability] = found[capability] or {}
                table.insert(found[capability], {name=name, type=peripheralType, methods=methodsFor(name)})
            end
        end
    end
    return found
end
function AP.get(capability)
    local entries = AP.scan()[capability]
    if not entries or #entries == 0 then return nil end
    local entry = entries[1]
    local ok, wrapped = pcall(peripheral.wrap, entry.name)
    if not ok then return nil end
    return wrapped, entry
end
function AP.call(capability, method, ...)
    local wrapped, entry = AP.get(capability)
    if not wrapped then return nil, "Advanced Peripherals capability unavailable: " .. tostring(capability) end
    if not entry.methods[method] or type(wrapped[method]) ~= "function" then return nil, "Peripheral method unavailable: " .. tostring(method) end
    local args = {...}
    local result = table.pack(pcall(function() return wrapped[method](table.unpack(args)) end))
    if not result[1] then return nil, tostring(result[2]) end
    return table.unpack(result, 2, result.n)
end
function AP.has(capability) return AP.get(capability) ~= nil end
return AP

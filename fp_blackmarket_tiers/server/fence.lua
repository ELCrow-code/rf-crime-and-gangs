--[[
    FiveM Project: 2026-12-04 fp_blackmarket_tiers - "Sell to the dealer"
    The Black Market dealer buys STOLEN goods only (ox_inventory metadata.stolen = true,
    from house robberies and pickpocketing) for about 30% of the Jewel Buyer price, paid in
    dirty money. Clean (crafted or legit) items are never bought here and never touched.
    Prices and spots: Config.Fence in config.lua.
]]

if not (Config.Fence and Config.Fence.Enabled) then return end

local busy = {} -- [src] = true while a sale is running

local function itemLabel(name)
    local ok, item = pcall(function() return exports.ox_inventory:Items(name) end)
    if ok and type(item) == 'table' and item.label then return item.label end
    return name
end

local function nearSpot(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local coords = GetEntityCoords(ped)
    for _, spot in ipairs(Config.Fence.Spots) do
        if #(coords - spot.coords) <= (Config.Fence.ServerDistance or 5.0) then return true end
    end
    return false
end

local function stolenSlots(src, name)
    local slots = exports.ox_inventory:GetSlotsWithItem(src, name) or {}
    local out, count = {}, 0
    for _, slot in pairs(slots) do
        if slot.metadata and slot.metadata.stolen then
            out[#out + 1] = slot
            count = count + slot.count
        end
    end
    return out, count
end

lib.callback.register('fp_blackmarket_tiers:fenceList', function(src)
    if not nearSpot(src) then return nil end
    local rows = {}
    for name, price in pairs(Config.Fence.Prices) do
        local _, count = stolenSlots(src, name)
        if count > 0 then
            rows[#rows + 1] = { name = name, label = 'Stolen ' .. itemLabel(name), count = count, price = price }
        end
    end
    table.sort(rows, function(a, b) return a.label < b.label end)
    return rows
end)

lib.callback.register('fp_blackmarket_tiers:fenceSell', function(src, name)
    if type(name) ~= 'string' then return { ok = false, msg = 'Invalid item.' } end
    local price = Config.Fence.Prices[name]
    if not price then return { ok = false, msg = 'The dealer is not interested in that.' } end
    if not nearSpot(src) then return { ok = false, msg = 'You are too far from the dealer.' } end
    if busy[src] then return { ok = false, msg = 'One deal at a time.' } end
    busy[src] = true

    local slots, count = stolenSlots(src, name)
    if count == 0 then
        busy[src] = nil
        return { ok = false, msg = ('You have no stolen %s.'):format(itemLabel(name)) }
    end

    local sold = 0
    for _, slot in ipairs(slots) do
        if exports.ox_inventory:RemoveItem(src, name, slot.count, nil, slot.slot) then
            sold = sold + slot.count
        end
    end

    local total = sold * price
    if sold > 0 then
        local paid = exports.ox_inventory:AddItem(src, Config.Fence.Currency, total)
        if not paid then
            print(('^1[fp_blackmarket_tiers] fence: could not pay %s x%d (%s) to %s - check inventory space^7'):format(Config.Fence.Currency, total, name, src))
        end
    end
    busy[src] = nil
    return { ok = sold > 0, msg = ('Sold %dx stolen %s for $%d dirty money.'):format(sold, itemLabel(name), total) }
end)

AddEventHandler('playerDropped', function()
    busy[source] = nil
end)

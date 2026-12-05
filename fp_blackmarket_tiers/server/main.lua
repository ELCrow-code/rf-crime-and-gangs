--[[
    fp_blackmarket_tiers - server side
    ==================================

    Uses an ox_inventory "buyItem" hook. The hook runs when someone buys from the Black Market,
    AFTER ox_inventory has checked their money, and BEFORE the item is handed over. If the
    player's level is too low we say no (the hook returns false) and tell them why.

    If anything in this file errors, ox_inventory lets the purchase through. So the worst
    case is "the shop works like it did before", never "the shop is broken".

    Exports:
        exports.fp_blackmarket_tiers:GetUnlocks('HUSTLER') -> { { level, label, desc }, ... }  (used by /progress)
        exports.fp_blackmarket_tiers:GetRequirement('weapon_tint_gold', 3000) -> track, level  (nil if open)
]]

local bypassOff = {}     -- [src] = true when an admin chose to be treated like a normal customer
local lastOpenNote = {}  -- [src] = os.time()

---------------------------------------------------------------------------
-- Matching an item to a rule
---------------------------------------------------------------------------

-- Fast lookup for the exact item names
local exactRules = {} -- [itemName] = rule

for _, rule in ipairs(Config.Tiers) do
    for _, name in ipairs(rule.items or {}) do
        if not exactRules[name] then
            exactRules[name] = rule -- first rule wins
        end
    end
end

local function startsWith(text, prefix)
    return text:sub(1, #prefix) == prefix
end

---@return table|nil rule
local function findRule(itemName, price)
    if exactRules[itemName] then return exactRules[itemName] end

    for _, rule in ipairs(Config.Tiers) do
        if rule.prefix and startsWith(itemName, rule.prefix) then
            local priceOk = true
            if rule.minPrice and (price or 0) < rule.minPrice then priceOk = false end
            if rule.maxPrice and (price or 0) > rule.maxPrice then priceOk = false end
            if priceOk then return rule end
        end
    end
    return nil
end

local TRACK_LABELS = { WHEELMAN = 'Wheelman', OUTDOORS = 'Outdoors', HUSTLER = 'Hustler', LAWMAN = 'Lawman' }

local function trackLabel(track)
    return TRACK_LABELS[track] or track
end

local function getLevel(src, track)
    local ok, level = pcall(function() return exports.fp_progression:GetLevel(src, track) end)
    if ok and level then return level end
    return 1
end

local function isBypassed(src)
    if not Config.AdminBypass then return false end
    if bypassOff[src] then return false end
    return IsPlayerAceAllowed(src, Config.BypassAce)
end

---------------------------------------------------------------------------
-- The ox_inventory hooks
---------------------------------------------------------------------------

local function buyHook(payload)
    if not Config.Enabled then return true end

    local rule = findRule(payload.itemName, payload.price)
    if not rule then return true end -- not gated

    local src = payload.source
    if isBypassed(src) then return true end

    local level = getLevel(src, rule.track)
    if level >= rule.level then return true end

    TriggerClientEvent('ox_lib:notify', src, {
        title = Config.ServerName .. ' - Black Market',
        description = Config.Messages.locked:format(trackLabel(rule.track), rule.level, level),
        type = 'error',
        duration = 7000,
        icon = 'lock',
    })
    return false
end

local function openHook(payload)
    if not (Config.Enabled and Config.NotifyOnOpen) then return true end
    local src = payload.source
    local now = os.time()
    if lastOpenNote[src] and now - lastOpenNote[src] < 60 then return true end
    lastOpenNote[src] = now

    TriggerClientEvent('ox_lib:notify', src, {
        title = Config.ServerName .. ' - Black Market',
        description = Config.Messages.opened:format(getLevel(src, 'HUSTLER'), getLevel(src, 'WHEELMAN')),
        type = 'inform',
        duration = 6000,
        icon = 'store',
    })
    return true
end

-- FiveM Project: 2026-12-01 - only register once per ox_inventory run (it was registering twice at boot, which doubled the messages).
local hooksRegistered = false

AddEventHandler('onServerResourceStop', function(resource)
    if resource == 'ox_inventory' then hooksRegistered = false end -- ox_inventory forgets hooks when it stops
end)

local function registerHooks()
    if hooksRegistered then return end
    hooksRegistered = true
    exports.ox_inventory:registerHook('buyItem', buyHook, { typeFilter = { [Config.Shop] = true } })
    exports.ox_inventory:registerHook('openShop', openHook, { typeFilter = { [Config.Shop] = true } })
    print(('^2[fp_blackmarket_tiers] Black Market tiers are on for shop "%s"^7'):format(Config.Shop))
end

CreateThread(function()
    -- wait for ox_inventory, then hook in
    local waited = 0
    while GetResourceState('ox_inventory') ~= 'started' and waited < 60 do
        Wait(1000)
        waited = waited + 1
    end
    registerHooks()
end)

-- If ox_inventory is restarted it forgets our hooks, so add them again.
AddEventHandler('onServerResourceStart', function(resource)
    if resource == 'ox_inventory' then
        CreateThread(function()
            Wait(2000)
            registerHooks()
        end)
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    bypassOff[src] = nil
    lastOpenNote[src] = nil
end)

---------------------------------------------------------------------------
-- Admin: act like a normal customer while testing
---------------------------------------------------------------------------

RegisterCommand('markettiers', function(src)
    if src == 0 then return print('[fp_blackmarket_tiers] Use this command in game.') end
    if not IsPlayerAceAllowed(src, Config.BypassAce) then return end
    bypassOff[src] = not bypassOff[src]
    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Black Market tiers',
        description = bypassOff[src] and 'Testing: you are treated like a normal customer now.' or 'Admin bypass is back on.',
        type = 'inform',
    })
end, false)

---------------------------------------------------------------------------
-- Exports + menu data
---------------------------------------------------------------------------

local function itemLabel(name)
    local ok, item = pcall(function() return exports.ox_inventory:Items(name) end)
    if ok and type(item) == 'table' and item.label then return item.label end
    return name
end

local function describeRule(rule)
    if rule.label then return rule.label, rule.label end
    local names = {}
    for _, name in ipairs(rule.items or {}) do names[#names + 1] = itemLabel(name) end
    local short = {}
    for i = 1, math.min(3, #names) do short[#short + 1] = names[i] end
    local label = table.concat(short, ', ')
    if #names > 3 then label = label .. (' +%d more'):format(#names - 3) end
    return label, table.concat(names, ', ')
end

exports('GetUnlocks', function(track)
    track = tostring(track):upper()
    local out = {}
    for _, rule in ipairs(Config.Tiers) do
        if rule.track == track then
            local label, desc = describeRule(rule)
            out[#out + 1] = { level = rule.level, label = 'Black Market: ' .. label, desc = desc }
        end
    end
    return out
end)

exports('GetRequirement', function(itemName, price)
    local rule = findRule(itemName, price)
    if not rule then return nil end
    return rule.track, rule.level
end)

lib.callback.register('fp_blackmarket_tiers:getTiers', function(src)
    local rows = {}
    for _, rule in ipairs(Config.Tiers) do
        local label, desc = describeRule(rule)
        rows[#rows + 1] = { track = rule.track, trackLabel = trackLabel(rule.track), level = rule.level, label = label, desc = desc }
    end
    return {
        rows = rows,
        levels = { HUSTLER = getLevel(src, 'HUSTLER'), WHEELMAN = getLevel(src, 'WHEELMAN'), OUTDOORS = getLevel(src, 'OUTDOORS'), LAWMAN = getLevel(src, 'LAWMAN') },
    }
end)

--[[
    fp_launder - server side
    ========================
    The server makes every decision. The client only asks "can I wash
    $X of this item?" and the server re-checks everything itself:
      * is the player standing at a spot?
      * are they on cooldown, or already washing?
      * does the amount fit the min / max, and do they actually have it?
      * did they wait the full progress bar time?
    Items are only taken away (and clean money paid) at the very end.

    Flow:  client 'begin' callback  ->  progress bar on the client
           ->  client 'finish' callback  (or 'cancel' event if they moved)
]]

local cooldowns = {}  -- [citizenid] = os.time() when they may wash again
local active = {}     -- [source]    = { item, amount, startedAt, duration } for a wash in progress
local validItems = {} -- [item name] = label, only items that really exist in ox_inventory

-- FiveM Project: every configured laundering spot, with street name for dispatch
local spots = {}
for _, location in ipairs(Config.Locations) do
    spots[#spots + 1] = {
        pos = vec3(location.coords.x, location.coords.y, location.coords.z),
        street = location.street,
    }
end

local function debug(...)
    if Config.Debug then print('^5[fp_launder]^7', ...) end
end

local function notify(src, text, kind)
    exports.qbx_core:Notify(src, text, kind or 'inform')
end

-- Check which dirty items exist once ox_inventory is ready
CreateThread(function()
    while GetResourceState('ox_inventory') ~= 'started' do Wait(500) end
    for _, entry in ipairs(Config.DirtyItems) do
        local data = exports.ox_inventory:Items(entry.item)
        if data then
            validItems[entry.item] = entry.label or data.label or entry.item
        else
            print(('^3[fp_launder] item "%s" does not exist in ox_inventory, skipping it^7'):format(entry.item))
        end
    end
end)

-- FiveM Project: true if the player is within MaxDistance of any laundering spot
local function nearestSpot(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    local coords = GetEntityCoords(ped)
    local best, bestDist
    for _, s in ipairs(spots) do
        local d = #(coords - s.pos)
        if d <= Config.MaxDistance and (not bestDist or d < bestDist) then
            best, bestDist = s, d
        end
    end
    return best
end

local function isNearSpot(src)
    return nearestSpot(src) ~= nil
end

local function getOnDutyCops()
    local ok, _, sources = pcall(function()
        return exports.qbx_core:GetDutyCountType(Config.Dispatch.PoliceJobType)
    end)
    if ok and type(sources) == 'table' then return sources end
    return {}
end

-- How long a wash of `amount` takes, in seconds
local function durationFor(amount)
    local p = Config.Progress
    -- FiveM Project: scale duration up to ScaleAmount (or MaxAmount if a cap is set)
    local cap = p.ScaleAmount
    if type(Config.MaxAmount) == 'number' then
        cap = Config.MaxAmount
    end
    if type(cap) ~= 'number' or cap <= Config.MinAmount then
        cap = Config.MinAmount
    end
    local range = cap - Config.MinAmount
    local t = range > 0 and (amount - Config.MinAmount) / range or 0
    t = math.max(0, math.min(1, t))
    return math.floor(p.MinSeconds + (p.MaxSeconds - p.MinSeconds) * t + 0.5)
end

-- Send the tip-off to every on-duty cop (same pattern as fp_aicrime)
local function sendDispatch(spot)
    local d = Config.Dispatch
    local cops = getOnDutyCops()
    if #cops == 0 then return end

    local alert = {
        message = d.message,
        code = d.code,
        codeName = d.codeName,
        icon = d.icon,
        priority = d.priority or 2,
        coords = vec3(spot.pos.x, spot.pos.y, spot.pos.z),
        street = spot.street,
        information = d.information,
        jobs = { d.PoliceJobType },
        addToList = true,
    }

    local ok, sent = pcall(function()
        return exports['ps-dispatch']:SendTargetedAlert(cops, alert)
    end)
    if ok and sent then debug('dispatch alert sent') return end

    -- fallback if ps-dispatch's server export is missing
    pcall(function()
        exports.fp_dispatch_bridge:Custom(cops[1], {
            message = alert.message,
            code = alert.code,
            dispatchCode = alert.codeName,
            icon = alert.icon,
            priority = alert.priority,
            coords = alert.coords,
            information = alert.information,
            jobs = alert.jobs,
        })
    end)
end

-- Shared checks for opening the menu and for starting a wash.
-- Returns player or nil, errorMessage
local function basicChecks(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return nil, 'Something went wrong.' end
    if active[src] then return nil, 'You are already washing money.' end
    if not isNearSpot(src) then return nil, 'You are too far away.' end

    local cid = player.PlayerData.citizenid
    local readyAt = cooldowns[cid]
    if readyAt and os.time() < readyAt then
        local left = readyAt - os.time()
        return nil, ('Come back later. (%d:%02d)'):format(left // 60, left % 60)
    end

    if (Config.MinCopsOnDuty or 0) > 0 and #getOnDutyCops() < Config.MinCopsOnDuty then
        return nil, 'Not now. It is too quiet out there.'
    end
    return player
end

-- Client opens the menu: tell it which dirty items they carry and how much
lib.callback.register('fp_launder:server:getOptions', function(src)
    local player, err = basicChecks(src)
    if not player then return { ok = false, msg = err } end

    local options = {}
    for _, entry in ipairs(Config.DirtyItems) do
        local label = validItems[entry.item]
        if label then
            local count = exports.ox_inventory:GetItemCount(src, entry.item) or 0
            if count >= Config.MinAmount then
                options[#options + 1] = { item = entry.item, label = label, count = count }
            end
        end
    end
    if #options == 0 then
        return { ok = false, msg = ('You need at least $%d in dirty money.'):format(Config.MinAmount) }
    end
    -- FiveM Project: max is false when there is no per-visit cap
    return { ok = true, options = options, min = Config.MinAmount, max = Config.MaxAmount }
end)

-- Client picked an amount: validate and start the timer
lib.callback.register('fp_launder:server:begin', function(src, item, amount)
    local player, err = basicChecks(src)
    if not player then return { ok = false, msg = err } end

    if type(item) ~= 'string' or not validItems[item] then
        return { ok = false, msg = 'They do not take that.' }
    end
    amount = math.floor(tonumber(amount) or 0)
    if amount < Config.MinAmount then
        return { ok = false, msg = ('Amount must be at least $%d.'):format(Config.MinAmount) }
    end
    -- FiveM Project: only enforce a ceiling when a numeric cap is configured
    if type(Config.MaxAmount) == 'number' and amount > Config.MaxAmount then
        return { ok = false, msg = ('Amount must be between $%d and $%d.'):format(Config.MinAmount, Config.MaxAmount) }
    end
    local count = exports.ox_inventory:GetItemCount(src, item) or 0
    if count < amount then
        return { ok = false, msg = 'You do not have that much on you.' }
    end

    local duration = durationFor(amount)
    active[src] = { item = item, amount = amount, startedAt = os.time(), duration = duration }
    debug(('%s started washing %d %s (%ds)'):format(src, amount, item, duration))

    -- roll for a police tip-off as the deal starts
    if Config.Dispatch.Enabled and math.random(1, 100) <= (Config.Dispatch.Chance or 0) then
        local spot = nearestSpot(src)
        if spot then sendDispatch(spot) end
    end

    -- forget the wash if the client never reports back
    local thisWash = active[src]
    SetTimeout((duration + 30) * 1000, function()
        if active[src] == thisWash then active[src] = nil end
    end)

    return { ok = true, duration = duration }
end)

-- Progress bar finished: re-check everything, then swap the money
lib.callback.register('fp_launder:server:finish', function(src)
    local a = active[src]
    active[src] = nil
    if not a then return { ok = false, msg = 'No deal in progress.' } end

    -- 1 second of slack for network lag
    if os.time() - a.startedAt < a.duration - 1 then
        return { ok = false, msg = 'The deal fell through.' }
    end
    if not isNearSpot(src) then return { ok = false, msg = 'You walked away from the deal.' } end

    local player = exports.qbx_core:GetPlayer(src)
    if not player then return { ok = false, msg = 'Something went wrong.' } end

    if (exports.ox_inventory:GetItemCount(src, a.item) or 0) < a.amount then
        return { ok = false, msg = 'You do not have that much on you anymore.' }
    end
    if not exports.ox_inventory:RemoveItem(src, a.item, a.amount) then
        return { ok = false, msg = 'The deal fell through.' }
    end

    local clean = math.floor(a.amount * Config.Rate)
    player.Functions.AddMoney(Config.PayAccount, clean, 'fp_launder: laundered money')
    -- FiveM Project: leveling
    if GetResourceState('fp_leveling') == 'started' then
        exports.fp_leveling:Award(src, 'launder')
    end
    -- FiveM Project: gang XP
    if GetResourceState('fp_gangs') == 'started' then
        exports.fp_gangs:Award(src, 'launder')
    end
    cooldowns[player.PlayerData.citizenid] = os.time() + Config.CooldownMinutes * 60

    print(('[fp_launder] %s (%s) laundered %d %s into $%d %s'):format(
        GetPlayerName(src), player.PlayerData.citizenid, a.amount, a.item, clean, Config.PayAccount))
    return { ok = true, clean = clean, dirty = a.amount }
end)

-- Client cancelled (moved away, died, pressed cancel)
RegisterNetEvent('fp_launder:server:cancel', function()
    active[source] = nil
end)

AddEventHandler('playerDropped', function()
    active[source] = nil
end)

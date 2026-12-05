--[[
    fp_druglabs - server side  (FiveM Project: drugs)
    ==================================================
    The server makes every decision (same pattern as fp_launder):
      client 'begin' callback  ->  skill check + progress bar on the client
      ->  client 'finish' callback (or 'cancel' event if they walked off)
    Ingredients are only taken (and products given) in 'finish', after the
    server re-checks distance, timing, and that the player still has everything.
]]

local stations = {}   -- [id] = station config
local active = {}     -- [source] = { id, startedAt, duration }
local cooldowns = {}  -- [citizenid .. ':' .. stationId] = os.time() when usable again

for _, st in ipairs(Config.Stations) do
    stations[st.id] = st
end

local function debug(...)
    if Config.Debug then print('^5[fp_druglabs]^7', ...) end
end

-- Warn in the console about any item that is missing from ox_inventory
CreateThread(function()
    while GetResourceState('ox_inventory') ~= 'started' do Wait(500) end
    local missing = {}
    for _, st in ipairs(Config.Stations) do
        for _, list in ipairs({ st.inputs or {}, st.outputs or {}, st.randomOutputs or {}, st.failLose or {} }) do
            for item in pairs(list) do
                if not exports.ox_inventory:Items(item) and not missing[item] then
                    missing[item] = true
                    print(('^1[fp_druglabs] item "%s" (station %s) is not in ox_inventory/data/items.lua^7'):format(item, st.id))
                end
            end
        end
    end
end)

local function getOnDutyCops()
    local ok, _, sources = pcall(function()
        return exports.qbx_core:GetDutyCountType(Config.PoliceJobType)
    end)
    if ok and type(sources) == 'table' then return sources end
    return {}
end

local function isNear(src, coords, dist)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - vec3(coords.x, coords.y, coords.z)) <= dist
end

-- Where the police alert should point: the lab's street door, or the station itself
local function alertPlace(st)
    local lab = st.lab and Config.Labs[st.lab]
    if lab then
        return vec3(lab.outside.x, lab.outside.y, lab.outside.z), lab.street
    end
    return vec3(st.coords.x, st.coords.y, st.coords.z), st.street
end

-- Send a tip-off to every on-duty cop (same pattern as fp_launder / fp_aicrime)
local function sendDispatch(st, styleName, src)
    local style = Config.Alerts[styleName]
    if not style then return end
    -- FiveM Project: fp_aicops gives the player wanted stars while AI cops are on (runs even with 0 cops on duty)
    if src and GetResourceState('fp_aicops') == 'started' then
        pcall(function() exports.fp_aicops:ReportCrime(src, styleName == 'theft' and 'humanelabs' or 'lab') end)
    end
    local cops = getOnDutyCops()
    if #cops == 0 then debug('no cops on duty, alert skipped') return end

    local coords, street = alertPlace(st)
    local alert = {
        message = style.message,
        code = style.code,
        codeName = style.codeName,
        icon = style.icon,
        priority = style.priority or 2,
        coords = coords,
        street = street,
        information = style.information,
        jobs = { Config.PoliceJobType },
        addToList = true,
    }

    local ok, sent = pcall(function()
        return exports['ps-dispatch']:SendTargetedAlert(cops, alert)
    end)
    if ok and sent then debug('dispatch alert sent', st.id, styleName) return end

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

local function roll(percent)
    return (percent or 0) > 0 and math.random(1, 100) <= percent
end

local function inGang(player)
    if not Config.AllowedGangs then return true end
    local gang = player.PlayerData.gang and player.PlayerData.gang.name
    for _, name in ipairs(Config.AllowedGangs) do
        if name == gang then return true end
    end
    return false
end

local function itemLabel(item)
    local data = exports.ox_inventory:Items(item)
    return data and data.label or item
end

-- Returns nil if they have everything, otherwise a "You need ..." message
local function missingInputs(src, inputs)
    local need = {}
    for item, amount in pairs(inputs) do
        local have = exports.ox_inventory:GetItemCount(src, item) or 0
        if have < amount then
            need[#need + 1] = ('%dx %s'):format(amount - have, itemLabel(item))
        end
    end
    if #need == 0 then return nil end
    return 'You still need: ' .. table.concat(need, ', ')
end

local function cooldownKey(player, st)
    return player.PlayerData.citizenid .. ':' .. st.id
end

local function basicChecks(src, id)
    local st = type(id) == 'string' and stations[id]
    if not st then return nil, nil, 'Nothing to do here.' end
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return nil, nil, 'Something went wrong.' end
    if active[src] then return nil, nil, 'You are already busy.' end
    if not isNear(src, st.coords, Config.MaxDistance) then return nil, nil, 'You are too far away.' end
    if not inGang(player) then return nil, nil, 'This is not your operation.' end

    local readyAt = cooldowns[cooldownKey(player, st)]
    if readyAt and os.time() < readyAt then
        local left = readyAt - os.time()
        return nil, nil, ('Too hot right now. Come back later. (%d:%02d)'):format(left // 60, left % 60)
    end

    if (Config.MinCopsOnDuty or 0) > 0 and #getOnDutyCops() < Config.MinCopsOnDuty then
        return nil, nil, 'Not now. It is too quiet out there.'
    end
    return player, st
end

lib.callback.register('fp_druglabs:server:begin', function(src, id)
    local player, st, err = basicChecks(src, id)
    if not player then return { ok = false, msg = err } end

    local msg = missingInputs(src, st.inputs or {})
    if msg then return { ok = false, msg = msg } end

    active[src] = { id = st.id, startedAt = os.time(), duration = st.duration }
    local thisJob = active[src]
    SetTimeout((st.duration + 60) * 1000, function()
        if active[src] == thisJob then active[src] = nil end
    end)

    debug(('%s started %s'):format(src, st.id))
    return { ok = true, duration = st.duration, skill = st.skill }
end)

local function takeItems(src, list)
    local taken = {}
    for item, amount in pairs(list) do
        if not exports.ox_inventory:RemoveItem(src, item, amount) then
            for t, a in pairs(taken) do exports.ox_inventory:AddItem(src, t, a) end
            return false
        end
        taken[item] = amount
    end
    return true
end

lib.callback.register('fp_druglabs:server:finish', function(src, id, passed)
    local a = active[src]
    active[src] = nil
    if not a or a.id ~= id then return { ok = false, msg = 'Nothing in progress.' } end
    local st = stations[a.id]
    local player = exports.qbx_core:GetPlayer(src)
    if not st or not player then return { ok = false, msg = 'Something went wrong.' } end
    if not isNear(src, st.coords, Config.MaxDistance + 2.0) then
        return { ok = false, msg = 'You walked away.' }
    end

    -- Failed skill check: lose some ingredients, maybe get hurt, maybe get reported
    if passed ~= true then
        for item, amount in pairs(st.failLose or {}) do
            local have = exports.ox_inventory:GetItemCount(src, item) or 0
            if have > 0 then exports.ox_inventory:RemoveItem(src, item, math.min(have, amount)) end
        end
        if roll(st.failAlert) then sendDispatch(st, st.alertStyle == 'theft' and 'theft' or 'labFail', src) end -- FiveM Project: src for fp_aicops
        print(('[fp_druglabs] %s (%s) failed %s'):format(GetPlayerName(src), player.PlayerData.citizenid, st.id))
        return { ok = false, failed = true, damage = st.failDamage or 0, msg = 'You messed it up.' }
    end

    -- 1 second of slack for network lag
    if os.time() - a.startedAt < st.duration - 1 then
        return { ok = false, msg = 'That was too quick. Try again.' }
    end

    local msg = missingInputs(src, st.inputs or {})
    if msg then return { ok = false, msg = msg } end

    -- Work out what they get
    local give = {}
    for item, amount in pairs(st.outputs or {}) do give[item] = amount end
    for item, range in pairs(st.randomOutputs or {}) do
        local n = math.random(range[1], range[2])
        if n > 0 then give[item] = (give[item] or 0) + n end
    end

    for item, amount in pairs(give) do
        if not exports.ox_inventory:CanCarryItem(src, item, amount) then
            return { ok = false, msg = 'Your pockets are full.' }
        end
    end

    if not takeItems(src, st.inputs or {}) then
        return { ok = false, msg = 'Something went wrong.' }
    end

    local got = {}
    for item, amount in pairs(give) do
        exports.ox_inventory:AddItem(src, item, amount)
        got[#got + 1] = ('%dx %s'):format(amount, itemLabel(item))
    end

    if st.cooldown then
        cooldowns[cooldownKey(player, st)] = os.time() + st.cooldown * 60
    end

    if roll(st.alert) then sendDispatch(st, st.alertStyle or 'lab', src) end -- FiveM Project: src for fp_aicops

    print(('[fp_druglabs] %s (%s) did %s -> %s'):format(GetPlayerName(src), player.PlayerData.citizenid, st.id, table.concat(got, ', ')))
    -- FiveM Project: leveling
    if GetResourceState('fp_leveling') == 'started' then
        exports.fp_leveling:Award(src, 'drug_lab')
    end
    -- FiveM Project: gang XP
    if GetResourceState('fp_gangs') == 'started' then
        exports.fp_gangs:Award(src, 'drug_lab')
    end
    return { ok = true, msg = #got > 0 and ('You got ' .. table.concat(got, ', ')) or 'Nothing useful this time.' }
end)

RegisterNetEvent('fp_druglabs:server:cancel', function()
    active[source] = nil
end)

AddEventHandler('playerDropped', function()
    active[source] = nil
end)

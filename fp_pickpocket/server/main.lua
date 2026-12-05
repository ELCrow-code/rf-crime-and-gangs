-- FiveM Project: fp_pickpocket server. All rolls and cooldowns are server-side.
local playerCooldown = {}   -- [src] = os.time() when allowed again
local pedLocks = {}         -- [netId] = os.time() when lock expires
local active = {}           -- [src] = { netId, started }

local function weighted(list)
    local total = 0
    for _, v in ipairs(list) do total = total + v.weight end
    local r = math.random() * total
    for _, v in ipairs(list) do
        r = r - v.weight
        if r <= 0 then return v end
    end
    return list[#list]
end

local function validPed(src, netId)
    local ped = NetworkGetEntityFromNetworkId(netId)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return nil end
    if GetEntityType(ped) ~= 1 or IsPedAPlayer(ped) then return nil end
    local pc, ec = GetEntityCoords(GetPlayerPed(src)), GetEntityCoords(ped)
    if #(pc - ec) > Config.MaxServerDistance then return nil end
    return ped
end

lib.callback.register('fp_pickpocket:begin', function(src, netId)
    if type(netId) ~= 'number' then return { ok = false, msg = 'Invalid target.' } end
    local t = os.time()
    if (playerCooldown[src] or 0) > t then
        return { ok = false, msg = ('You need to lay low for %d more seconds.'):format(playerCooldown[src] - t) }
    end
    local ped = validPed(src, netId)
    if not ped then return { ok = false, msg = 'Too far away.' } end
    if (pedLocks[netId] or 0) > t or Entity(ped).state.fpPickpocketed then
        return { ok = false, msg = 'You already tried this person.' }
    end
    -- Lock immediately so the same ped (or a spammed start) cannot be hit again.
    pedLocks[netId] = t + Config.PedLockSeconds
    Entity(ped).state:set('fpPickpocketed', true, true)
    playerCooldown[src] = t + Config.PlayerCooldown
    active[src] = { netId = netId, started = GetGameTimer() }
    return { ok = true }
end)

lib.callback.register('fp_pickpocket:finish', function(src, success)
    local a = active[src]
    active[src] = nil
    if not a then return { reaction = 'none' } end
    local elapsed = GetGameTimer() - a.started
    -- A "success" faster than a human could react, or long after the time limit, is treated as a fail.
    if success and (elapsed < 600 or elapsed > Config.Minigame.TimeLimit + 4000) then success = false end

    if success then
        if math.random(100) <= Config.CashChance then
            local amt = math.random(Config.Cash.min, Config.Cash.max)
            if exports.ox_inventory:CanCarryItem(src, 'money', amt) and exports.ox_inventory:AddItem(src, 'money', amt) then
                return { reaction = 'none', msg = ('You lifted $%d.'):format(amt) }
            end
            return { reaction = 'none', msg = 'You grabbed something but could not carry it.' }
        end
        local it = weighted(Config.Items)
        local n = math.random(it.count[1], it.count[2])
        local label = exports.ox_inventory:Items(it.name)
        local labelText = label and label.label or it.name
        -- FiveM Project: 2026-12-04 jewelry can come out Stolen (see Config.Stolen)
        local metadata
        if Config.Stolen and Config.Stolen.items[it.name] and math.random(100) <= (Config.Stolen.chance or 50) then
            labelText = ('Stolen %s'):format(labelText)
            metadata = { stolen = true, label = labelText, description = Config.Stolen.description }
        end
        if exports.ox_inventory:CanCarryItem(src, it.name, n, metadata) and exports.ox_inventory:AddItem(src, it.name, n, metadata) then
            return { reaction = 'none', msg = ('You lifted %dx %s.'):format(n, labelText) }
        end
        return { reaction = 'none', msg = 'You grabbed something but could not carry it.' }
    end

    local f = weighted(Config.Fail)
    local alert = f.reaction == 'police' and math.random(100) <= Config.PoliceAlertChance
    return { reaction = f.reaction, alert = alert, msg = 'They noticed you!' }
end)

AddEventHandler('playerDropped', function()
    playerCooldown[source] = nil
    active[source] = nil
end)

CreateThread(function()
    while true do
        Wait(600000)
        local t = os.time()
        for k, v in pairs(pedLocks) do if v < t then pedLocks[k] = nil end end
        for k, v in pairs(playerCooldown) do if v < t then playerCooldown[k] = nil end end
    end
end)
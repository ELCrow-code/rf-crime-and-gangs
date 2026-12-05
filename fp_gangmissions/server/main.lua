-- FiveM Project: gang missions (server)
local Missions = {} -- [src] = mission
local Cooldown = {} -- [citizenid] = os.time() when cooldown ends

local function debug(msg)
    if Config.Debug then print('[fp_gangmissions] ' .. msg) end
end

local function notify(src, msg, typ)
    if src and src > 0 then
        TriggerClientEvent('ox_lib:notify', src, { description = msg, type = typ or 'inform' })
    end
end

local function getPlayer(src)
    return exports.qbx_core:GetPlayer(src)
end

local function playerGang(player)
    local gang = player and player.PlayerData and player.PlayerData.gang
    if not gang or not gang.name or gang.name == 'none' then return nil end
    return gang
end

local function isAdmin(src)
    return src == 0 or IsPlayerAceAllowed(src, Config.Admin.Ace or 'admin')
end

local function waitForEntity(entity)
    local tries = 0
    while entity and entity ~= 0 and not DoesEntityExist(entity) and tries < 50 do
        Wait(20)
        tries = tries + 1
    end
    return entity and entity ~= 0 and DoesEntityExist(entity)
end

local function keepEntity(entity)
    if SetEntityOrphanMode then SetEntityOrphanMode(entity, 2) end
end

local function deleteIfExists(entity)
    if entity and entity ~= 0 and DoesEntityExist(entity) then
        DeleteEntity(entity)
    end
end

local function cleanup(src, reason)
    local m = Missions[src]
    if not m then return end
    if m.entities then
        for _, ent in ipairs(m.entities) do
            deleteIfExists(ent)
        end
    end
    Missions[src] = nil
    TriggerClientEvent('fp_gangmissions:client:end', src, reason or 'done')
    debug(('ended mission for %s (%s)'):format(tostring(src), reason or 'done'))
end

local function fail(src, reason)
    cleanup(src, 'fail')
    notify(src, reason or 'Mission failed.', 'error')
end

local function payAndXP(src, kind)
    local reward = Config.Rewards[kind]
    if not reward then return 0 end
    local amount = math.random(reward.min, reward.max)
    local player = getPlayer(src)
    if not player then return 0 end
    player.Functions.AddMoney(Config.Rewards.account or 'cash', amount, 'fp_gangmissions: ' .. kind)
    if reward.xp then
        pcall(function()
            exports.fp_gangs:Award(src, reward.xp)
        end)
    end
    return amount
end

local function pick(list, avoid)
    if #list == 0 then return nil end
    local tries = 0
    while tries < 10 do
        local item = list[math.random(1, #list)]
        if not avoid then return item end
        local a = vec3(avoid.x, avoid.y, avoid.z)
        local b = vec3(item.x or item.coords.x, item.y or item.coords.y, item.z or item.coords.z)
        if #(a - b) > 80.0 then return item end
        tries = tries + 1
    end
    return list[math.random(1, #list)]
end

local function startDelivery(src, gang)
    local pickup = pick(Config.Delivery.pickups)
    local drop = pick(Config.Delivery.drops, pickup)
    if not pickup or not drop then return nil, 'no delivery spots' end
    local m = {
        kind = 'delivery',
        gang = gang.name,
        stage = 'pickup',
        pickup = pickup,
        drop = drop,
        deadline = os.time() + (Config.Timeout.delivery or 720),
        entities = {},
    }
    Missions[src] = m
    TriggerClientEvent('fp_gangmissions:client:start', src, {
        kind = 'delivery',
        stage = 'pickup',
        pickup = pickup,
        drop = drop,
        deadline = m.deadline,
    })
    return m
end

local function startTurf(src, gang)
    local spot = pick(Config.TurfSpots)
    if not spot then return nil, 'no turf spots' end
    local m = {
        kind = 'turf',
        gang = gang.name,
        stage = 'goto',
        spot = spot,
        deadline = os.time() + (Config.Timeout.turf or 480),
        entities = {},
        pedsSpawned = false,
    }
    Missions[src] = m
    TriggerClientEvent('fp_gangmissions:client:start', src, {
        kind = 'turf',
        stage = 'goto',
        spot = spot,
        holdSeconds = Config.TurfHoldSeconds,
        radius = Config.TurfRadius,
        leaveGrace = Config.TurfLeaveGrace,
        deadline = m.deadline,
    })
    return m
end

local function startSteal(src, gang)
    local spawn = pick(Config.Steal.spawns)
    if not spawn then return nil, 'no van spawns' end
    local garage = Config.Steal.garages[gang.name] or Config.Steal.garages.shared
    local veh = CreateVehicleServerSetter(GetHashKey(Config.Steal.vanModel or 'burrito3'), 'automobile', spawn.x, spawn.y, spawn.z, spawn.w or 0.0)
    if not waitForEntity(veh) then
        return nil, 'could not spawn the van'
    end
    keepEntity(veh)
    SetVehicleDoorsLocked(veh, 1)
    local netId = NetworkGetNetworkIdFromEntity(veh)
    local m = {
        kind = 'steal',
        gang = gang.name,
        stage = 'steal',
        spawn = spawn,
        garage = garage,
        vehicle = veh,
        netId = netId,
        deadline = os.time() + (Config.Timeout.steal or 720),
        entities = { veh },
    }
    Missions[src] = m
    TriggerClientEvent('fp_gangmissions:client:start', src, {
        kind = 'steal',
        stage = 'steal',
        spawn = spawn,
        garage = garage,
        netId = netId,
        deadline = m.deadline,
    })
    return m
end

local starters = {
    delivery = startDelivery,
    turf = startTurf,
    steal = startSteal,
}

local function startMission(src, kind)
    if not Config.Enabled then return nil, 'Gang missions are turned off.' end
    if Missions[src] then return nil, 'Finish your current mission first.' end
    local player = getPlayer(src)
    if not player then return nil, 'Could not find your character.' end
    local gang = playerGang(player)
    if not gang then return nil, 'You have to be in a gang to start a mission.' end
    local cid = player.PlayerData.citizenid
    local untilT = Cooldown[cid]
    if untilT and os.time() < untilT then
        local left = untilT - os.time()
        return nil, ('Wait %d more seconds before another mission.'):format(left)
    end
    local types = { 'delivery', 'turf', 'steal' }
    if kind and kind ~= '' and kind ~= 'random' then
        if not starters[kind] then return nil, 'Unknown mission. Use delivery, turf or steal.' end
    else
        kind = types[math.random(1, #types)]
    end
    local m, err = starters[kind](src, gang)
    if not m then return nil, err or 'Could not start the mission.' end
    print(('[fp_gangmissions] %s started a %s mission for %s'):format(GetPlayerName(src) or src, kind, gang.label or gang.name))
    return m
end

lib.callback.register('fp_gangmissions:server:start', function(source, kind)
    local m, err = startMission(source, kind)
    if not m then return false, err end
    return true, m.kind
end)

lib.callback.register('fp_gangmissions:server:pickedUp', function(source)
    local m = Missions[source]
    if not m or m.kind ~= 'delivery' or m.stage ~= 'pickup' then
        return false, 'No package to pick up.'
    end
    local ped = GetPlayerPed(source)
    if not ped or ped == 0 then return false end
    local p = vec3(m.pickup.x, m.pickup.y, m.pickup.z)
    if #(GetEntityCoords(ped) - p) > 8.0 then return false, 'You are too far from the package.' end
    m.stage = 'drop'
    return true
end)

lib.callback.register('fp_gangmissions:server:deliver', function(source)
    local m = Missions[source]
    if not m or m.kind ~= 'delivery' or m.stage ~= 'drop' then
        return false, 'You do not have a package to drop off.'
    end
    local ped = GetPlayerPed(source)
    if not ped or ped == 0 then return false end
    local p = vec3(m.drop.x, m.drop.y, m.drop.z)
    if #(GetEntityCoords(ped) - p) > 8.0 then return false, 'You are too far from the drop.' end
    local amount = payAndXP(source, 'delivery')
    local cid = getPlayer(source) and getPlayer(source).PlayerData.citizenid
    if cid then Cooldown[cid] = os.time() + (Config.CooldownSeconds or 180) end
    cleanup(source, 'success')
    return true, amount
end)

lib.callback.register('fp_gangmissions:server:spawnTurfPeds', function(source)
    local m = Missions[source]
    if not m or m.kind ~= 'turf' or m.pedsSpawned then return false end
    local origin = m.spot.coords
    local models = Config.TurfModels
    local netIds = {}
    for i = 1, (Config.TurfPeds or 3) do
        local angle = (i / (Config.TurfPeds or 3)) * 6.28318
        local x = origin.x + math.cos(angle) * (Config.TurfRadius - 4.0)
        local y = origin.y + math.sin(angle) * (Config.TurfRadius - 4.0)
        local model = models[((i - 1) % #models) + 1]
        local ped = CreatePed(4, GetHashKey(model), x, y, origin.z, origin.w or 0.0, true, true)
        if waitForEntity(ped) then
            keepEntity(ped)
            GiveWeaponToPed(ped, `WEAPON_PISTOL`, 60, false, true)
            SetPedArmour(ped, 20)
            m.entities[#m.entities + 1] = ped
            netIds[#netIds + 1] = NetworkGetNetworkIdFromEntity(ped)
        end
    end
    m.pedsSpawned = true
    m.stage = 'hold'
    return true, netIds
end)

lib.callback.register('fp_gangmissions:server:turfDone', function(source)
    local m = Missions[source]
    if not m or m.kind ~= 'turf' then return false, 'No turf mission is running.' end
    local ped = GetPlayerPed(source)
    if not ped or ped == 0 then return false end
    local c = m.spot.coords
    if #(GetEntityCoords(ped) - vec3(c.x, c.y, c.z)) > (Config.TurfRadius + 8.0) then
        return false, 'You left the turf.'
    end
    local amount = payAndXP(source, 'turf')
    local player = getPlayer(source)
    if player then Cooldown[player.PlayerData.citizenid] = os.time() + (Config.CooldownSeconds or 180) end
    cleanup(source, 'success')
    return true, amount
end)

lib.callback.register('fp_gangmissions:server:stealDone', function(source)
    local m = Missions[source]
    if not m or m.kind ~= 'steal' then return false, 'No steal mission is running.' end
    local ped = GetPlayerPed(source)
    if not ped or ped == 0 then return false end
    local g = m.garage
    if #(GetEntityCoords(ped) - vec3(g.x, g.y, g.z)) > 15.0 then
        return false, 'Bring the van to the garage.'
    end
    -- Prefer that they arrive in the van, but accept being next to it
    local veh = m.vehicle
    if veh and DoesEntityExist(veh) then
        if #(GetEntityCoords(veh) - vec3(g.x, g.y, g.z)) > 18.0 then
            return false, 'The van is not at the garage.'
        end
    end
    local amount = payAndXP(source, 'steal')
    local player = getPlayer(source)
    if player then Cooldown[player.PlayerData.citizenid] = os.time() + (Config.CooldownSeconds or 180) end
    cleanup(source, 'success')
    return true, amount
end)

RegisterNetEvent('fp_gangmissions:server:fail', function(reason)
    local src = source
    if not Missions[src] then return end
    local player = getPlayer(src)
    if player then Cooldown[player.PlayerData.citizenid] = os.time() + (Config.CooldownSeconds or 180) end
    fail(src, reason or 'Mission failed.')
end)

AddEventHandler('playerDropped', function()
    cleanup(source, 'dropped')
end)

-- Timeout + death watch
CreateThread(function()
    while true do
        Wait(2000)
        local now = os.time()
        for src, m in pairs(Missions) do
            if now >= m.deadline then
                local player = getPlayer(src)
                if player then Cooldown[player.PlayerData.citizenid] = now + (Config.CooldownSeconds or 180) end
                fail(src, 'You ran out of time.')
            else
                local ped = GetPlayerPed(src)
                if ped and ped ~= 0 and GetEntityHealth(ped) <= 0 then -- FiveM Project: client already reports death; avoid failing on low HP
                    local player = getPlayer(src)
                    if player then Cooldown[player.PlayerData.citizenid] = now + (Config.CooldownSeconds or 180) end
                    fail(src, 'You died. Mission failed.')
                end
            end
        end
    end
end)

RegisterCommand('gangmission', function(source, args)
    if source == 0 then return end
    local kind = args[1] and args[1]:lower() or 'random'
    local m, err = startMission(source, kind)
    if not m then
        notify(source, err or 'Could not start a mission.', 'error')
    else
        local labels = { delivery = 'a delivery', turf = 'a turf hold', steal = 'a steal' }
        notify(source, ('Started %s mission. Check your map.'):format(labels[m.kind] or m.kind), 'success')
    end
end, false)

RegisterCommand('gangmissionclear', function(source)
    if not isAdmin(source) then return end
    if source > 0 then
        cleanup(source, 'admin')
        notify(source, 'Your gang mission was cleared.', 'inform')
    end
end, false)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for src in pairs(Missions) do
        cleanup(src, 'stop')
    end
end)

--[[
    fp_aicrime - server side
    ========================

    HOW IT WORKS (the short version)
    --------------------------------
    1. The SERVER is the boss. It decides when a call happens, picks a spot,
       and creates the AI peds and cars itself (OneSync server-side
       CreatePed / CreateVehicleServerSetter). Because the server created
       them, they don't vanish when a player walks away or disconnects, and
       the server can always find and delete them.

    2. GTA's AI (shooting, running, driving) can only be "told what to do" by
       the game client that currently OWNS the ped. Ownership moves between
       players automatically (usually to whoever is closest). So instead of
       sending tasks to one fixed player, the server writes each suspect's
       orders onto the ped itself using a state bag (`fpAi`), e.g.
       { behaviour = 'fight', phase = 'alerted' }.
       Every client checks the AI peds it owns twice a second, reads those
       orders and applies them. When ownership moves to another player, the
       new owner sees the same orders and carries on. That is how ownership
       migration is handled without the server having to track it.

    3. The server watches every incident every couple of seconds: who is
       dead, detained or escaped, which officers have shown up, and whether
       the call has timed out. When it's over it pays the responders and
       deletes the leftover peds and cars.
]]

local Incidents = {}      -- [id] = incident table (see newIncident)
local nextIncidentId = 0
local enabled = Config.Enabled
local nextCallAt = 0      -- os.time() when the scheduler may start the next call

local TICK_MS = 2000      -- how often incidents are checked
local lastCopKey = nil    -- last cop list sent to clients
local waitingForCops = false
local waitingForPlayers = false -- FiveM Project: 2026-11-29 MaxPlayers gate
local hostageCooldown = {}      -- FiveM Project: [src] = os.time() when they can be prompted again
-- FiveM Project: 2026-12-04 — police raid state (see Config.Raid)
local Raids = {}                -- [incident id] = stash that can be searched once the hideout is clear
local raidGlobalCooldownUntil = 0
local raidHideoutCooldown = {}  -- [hideout key] = os.time() when that hideout can be raided again

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

local function debug(...)
    if Config.Debug then print('^5[fp_aicrime]^7', ...) end
end

local function dist(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, (a.z or 0.0) - (b.z or 0.0)
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function randomFrom(list)
    return list[math.random(1, #list)]
end

-- Pick a key from a { key = weight } table, e.g. { fight = 45, flee = 35 }
local function weightedPick(weights)
    local total = 0
    for _, w in pairs(weights) do total = total + math.max(0, w) end
    if total <= 0 then return nil end
    local roll = math.random() * total
    -- iterate in a fixed order so results are predictable to read
    local keys = {}
    for k in pairs(weights) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        roll = roll - math.max(0, weights[k])
        if roll <= 0 then return k end
    end
    return keys[#keys]
end

-- Random point within `radius` metres of a vec4, keeping its heading
local function jitter(pos, radius)
    local a = math.random() * math.pi * 2
    local r = math.random() * radius
    return vec4(pos.x + math.cos(a) * r, pos.y + math.sin(a) * r, pos.z, pos.w)
end

local function randomPlate()
    local chars = 'ABCDEFGHJKLMNPRSTUVWXYZ'
    local plate = ''
    for i = 1, 8 do
        if i <= 2 or i >= 6 then
            local n = math.random(1, #chars)
            plate = plate .. chars:sub(n, n)
        else
            plate = plate .. tostring(math.random(0, 9))
        end
    end
    return plate
end

local function notify(src, text, kind)
    exports.qbx_core:Notify(src, text, kind or 'inform')
end

---------------------------------------------------------------------------
-- Police helpers
---------------------------------------------------------------------------

-- Returns a list of server ids of on-duty police officers.
local function getOnDutyCops()
    local ok, _, sources = pcall(function()
        return exports.qbx_core:GetDutyCountType(Config.PoliceJobType)
    end)
    if ok and type(sources) == 'table' then return sources end
    return {}
end

local function isOnDutyCop(src)
    local player = exports.qbx_core:GetPlayer(src)
    local job = player and player.PlayerData and player.PlayerData.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

-- Returns { { src = id, coords = vector3 }, ... } for on-duty cops
local function getCopPositions(copList)
    local out = {}
    for _, src in ipairs(copList) do
        local ped = GetPlayerPed(src)
        if ped and ped ~= 0 then
            out[#out + 1] = { src = src, coords = GetEntityCoords(ped) }
        end
    end
    return out
end

local function getAllPlayerPositions()
    local out = {}
    for _, id in ipairs(GetPlayers()) do
        local ped = GetPlayerPed(id)
        if ped and ped ~= 0 then out[#out + 1] = GetEntityCoords(ped) end
    end
    return out
end

-- FiveM Project: 2026-11-29 — world-event population gate and helpers
local function playerCount()
    return GetNumPlayerIndices() or 0
end

local function worldEventsBlocked()
    local cap = Config.MaxPlayers or 30
    return cap > 0 and playerCount() >= cap
end

local function typeRequiresCops(kind)
    local t = Config.Types[kind]
    return t and t.requireCops == true
end

local function pickKind(allowRequireCops, copCount)
    local weights = {}
    for k, w in pairs(Config.TypeWeights or {}) do
        if (w or 0) > 0 and Config.Types[k] and (allowRequireCops or not typeRequiresCops(k)) then
            if not typeRequiresCops(k) or copCount >= (Config.Scheduler.MinCops or 0) then
                weights[k] = w
            end
        end
    end
    return weightedPick(weights)
end

---------------------------------------------------------------------------
-- Dispatch (ps-dispatch)
---------------------------------------------------------------------------
-- We use ps-dispatch's server export SendTargetedAlert, which sends the
-- alert straight from the server to the officers we list. addToList = true
-- puts it on the dispatch board so officers can press E to respond.
-- If that export is ever missing (e.g. ps-dispatch got updated), we fall
-- back to fp_dispatch_bridge, which raises a normal custom alert through
-- one officer's client.

local function sendDispatch(copList, data)
    if #copList == 0 then return end
    local alert = {
        message = '[AI] ' .. tostring(data.message), -- FiveM Project 2026-12-04: tell police this is an AI crime
        code = data.code,
        codeName = data.codeName,
        icon = data.icon,
        priority = data.priority or 2,
        coords = vec3(data.coords.x, data.coords.y, data.coords.z),
        street = data.street,
        information = data.information,
        vehicle = data.vehicle,
        plate = data.plate,
        jobs = { Config.PoliceJobType },
        addToList = data.addToList ~= false,
    }

    local ok, sent = pcall(function()
        return exports['ps-dispatch']:SendTargetedAlert(copList, alert)
    end)
    if ok and sent then return end

    debug('SendTargetedAlert unavailable, using fp_dispatch_bridge fallback')
    pcall(function()
        exports.fp_dispatch_bridge:Custom(copList[1], {
            message = alert.message,
            code = alert.code,
            dispatchCode = alert.codeName,
            icon = alert.icon,
            priority = alert.priority,
            coords = alert.coords,
            information = alert.information,
            model = alert.vehicle,
            plate = alert.plate,
            jobs = alert.jobs,
        })
    end)
end

---------------------------------------------------------------------------
-- Entity creation
---------------------------------------------------------------------------

-- Server-created entities exist instantly on the server, but give them a
-- moment so the handle is valid before we touch them.
local function waitForEntity(entity)
    local tries = 0
    while entity and entity ~= 0 and not DoesEntityExist(entity) and tries < 50 do
        Wait(20)
        tries = tries + 1
    end
    return entity and entity ~= 0 and DoesEntityExist(entity)
end

-- Make sure the game doesn't delete our entities on its own, and let
-- players see them from further away (handy for chases).
local function keepEntity(entity, cullRadius)
    if SetEntityOrphanMode then SetEntityOrphanMode(entity, 2) end -- 2 = keep entity
    if cullRadius and SetEntityDistanceCullingRadius then
        SetEntityDistanceCullingRadius(entity, cullRadius)
    end
end

local function newIncident(kind, loc, origin)
    nextIncidentId = nextIncidentId + 1
    local inc = {
        id = nextIncidentId,
        kind = kind,
        loc = loc,
        origin = vec3(origin.x, origin.y, origin.z),
        startedAt = os.time(),
        deadline = os.time() + Config.Incident.TimeoutMinutes * 60,
        extended = false,
        alerted = false,
        suspects = {},    -- list of suspect tables
        vehicles = {},    -- list of vehicle entities
        responders = {},  -- [src] = true
        resolved = false,
        lastUpdateAt = 0, -- chase position updates
        seen = false,     -- chase: an officer has eyes on the car
    }
    Incidents[inc.id] = inc
    return inc
end

-- Writes the orders for one suspect onto its state bag (replicated to
-- every client that has the ped). Clients read this to drive the AI.
local function pushState(s)
    if not DoesEntityExist(s.ped) then return end
    Entity(s.ped).state:set('fpAi', {
        id = s.incident.id,
        kind = s.incident.kind,
        role = s.role,
        behaviour = s.behaviour,
        phase = s.incident.alerted and 'alerted' or 'idle',
        group = s.group,
        weapon = s.weapon,
        armour = s.armour,
        health = s.health,
        accuracy = s.accuracy,
        vehicle = s.vehicleNet,
        seat = s.seat,
        origin = s.incident.origin,
        init = s.init,     -- health/armour already applied once
        snap = s.snap,     -- still needs to be nudged onto the ground
        -- FiveM Project: 2026-11-29
        driveTo = s.driveTo,
        focus = s.focusNet,
    }, true)
end

-- Create one suspect ped. `opts` = { model, pos (vec4), behaviour, group,
-- weapon, armour, health, accuracy, role, vehicle, seat }
local function spawnSuspect(inc, opts)
    local model = GetHashKey(opts.model)
    local ped
    if opts.vehicle then
        ped = CreatePedInsideVehicle(opts.vehicle, 4, model, opts.seat or -1, true, true)
    else
        ped = CreatePed(4, model, opts.pos.x, opts.pos.y, opts.pos.z, opts.pos.w or 0.0, true, true)
    end
    -- FiveM Project: CreatePedInsideVehicle on the server sometimes fails (the model
    -- names were fine - e.g. a_m_y_beachvesp_01 / a_m_y_stbla_02 are real peds).
    -- Fall back to spawning the ped next to the car and warping it into the seat.
    if opts.vehicle and not waitForEntity(ped) then
        if ped and ped ~= 0 and DoesEntityExist(ped) then DeleteEntity(ped) end
        local vc = GetEntityCoords(opts.vehicle)
        ped = CreatePed(4, model, vc.x, vc.y, vc.z + 1.0, GetEntityHeading(opts.vehicle), true, true)
        if waitForEntity(ped) then
            SetPedIntoVehicle(ped, opts.vehicle, opts.seat or -1)
        end
    end
    -- FiveM Project: last resort - try a known-good fallback model once
    if not waitForEntity(ped) and opts.model ~= 'g_m_y_famfor_01' then
        print(('^3[fp_aicrime] Could not create ped %s, retrying with g_m_y_famfor_01^7'):format(opts.model))
        local retry = {}
        for k, v in pairs(opts) do retry[k] = v end
        retry.model = 'g_m_y_famfor_01'
        return spawnSuspect(inc, retry)
    end
    if not waitForEntity(ped) then
        print(('^1[fp_aicrime] Could not create ped %s (bad model name?)^7'):format(opts.model))
        return nil
    end
    keepEntity(ped, (inc.kind == 'chase' or inc.kind == 'truck' or inc.kind == 'carjack') and 600.0 or nil)

    local s = {
        incident = inc,
        ped = ped,
        netId = NetworkGetNetworkIdFromEntity(ped),
        role = opts.role or 'suspect',
        behaviour = opts.behaviour,
        group = opts.group or 'robbers',
        weapon = opts.weapon,
        armour = opts.armour or 0,
        health = opts.health or 200,
        accuracy = opts.accuracy or 30,
        vehicleNet = opts.vehicle and NetworkGetNetworkIdFromEntity(opts.vehicle) or nil,
        seat = opts.seat,
        status = 'alive',   -- alive | dead | arrested | escaped | gone
        everOwned = false,  -- becomes true once a player's game has simulated it
        init = false,
        snap = opts.vehicle == nil, -- peds in cars don't need ground snapping
        civilian = opts.civilian == true, -- FiveM Project: victims are not "suspects"
        driveTo = opts.driveTo,
        focusNet = opts.focusNet,
    }
    -- surrendering suspects go in the passive group so they never shoot first
    if s.behaviour == 'surrender' then s.group = 'passive' end
    inc.suspects[#inc.suspects + 1] = s
    pushState(s)
    return s
end

local function spawnVehicle(inc, modelName, pos, cullRadius)
    local veh = CreateVehicleServerSetter(GetHashKey(modelName), 'automobile', pos.x, pos.y, pos.z, pos.w or 0.0)
    if not waitForEntity(veh) then
        print(('^1[fp_aicrime] Could not create vehicle %s^7'):format(modelName))
        return nil
    end
    keepEntity(veh, cullRadius)
    local plate = randomPlate()
    SetVehicleNumberPlateText(veh, plate)
    inc.vehicles[#inc.vehicles + 1] = veh
    -- ask the owning client to put the car on the nearest road
    Entity(veh).state:set('fpAiVeh', { id = inc.id, snap = true }, true)
    return veh, plate
end

-- Rolls fight / flee / surrender using the type's weights
local function rollBehaviour(typeCfg)
    return weightedPick(typeCfg.behaviour or Config.DefaultBehaviour) or 'fight'
end

local function baseOpts(typeCfg, model, pos, behaviour)
    return {
        model = model,
        pos = pos,
        behaviour = behaviour,
        weapon = randomFrom(typeCfg.weapons),
        armour = typeCfg.armour,
        health = typeCfg.health,
        accuracy = typeCfg.accuracy,
    }
end

---------------------------------------------------------------------------
-- The five call types. Each builder spawns everything and returns the
-- dispatch details, or nil if it failed.
---------------------------------------------------------------------------
local Builders = {}

-- 1) Armed store robbery: 1-3 robbers by the register and at the door
function Builders.store(inc, loc)
    local cfg = Config.Types.store
    local count = math.random(cfg.suspects.min, cfg.suspects.max)
    for i = 1, count do
        local spot = (i % 2 == 1) and loc.inside or loc.outside
        local pos = (i <= 2) and spot or jitter(spot, 1.5)
        spawnSuspect(inc, baseOpts(cfg, randomFrom(cfg.models), pos, rollBehaviour(cfg)))
    end
    return {
        coords = loc.inside,
        information = ('%d armed suspect(s) reported inside the store.'):format(count),
    }
end

-- 2) Stolen car chase: a fast car, a reckless driver, maybe an armed passenger
function Builders.chase(inc, loc)
    local cfg = Config.Types.chase
    local modelName = randomFrom(cfg.vehicles)
    local veh, plate = spawnVehicle(inc, modelName, loc.start, 600.0)
    if not veh then return nil end
    inc.chaseVehicle = veh

    local driver = baseOpts(cfg, randomFrom(cfg.models), loc.start, 'driver')
    driver.vehicle, driver.seat, driver.role = veh, -1, 'driver'
    -- FiveM Project: no driver, no chase. The caller deletes the car so we never
    -- leave a driverless "ghost car" on the road.
    if not spawnSuspect(inc, driver) then
        print('^1[fp_aicrime] Chase driver could not be created; removing the car^7')
        return nil
    end

    local armedPassenger = math.random(1, 100) <= cfg.passengerChance
    if armedPassenger then
        local pass = baseOpts(cfg, randomFrom(cfg.models), loc.start, 'fight')
        pass.vehicle, pass.seat, pass.role = veh, 0, 'passenger'
        spawnSuspect(inc, pass)
    end
    return {
        coords = loc.start,
        vehicle = modelName:upper(),
        plate = plate,
        information = armedPassenger and 'Driving recklessly. Possible armed passenger.' or 'Driving recklessly.',
    }
end

-- 3) Gang shootout: two crews face off (Ballas, Families and/or Vagos)
function Builders.gang(inc, loc)
    local cfg = Config.Types.gang
    local c = loc.center
    local h = math.rad(c.w or 0.0)
    -- the two sides stand `spread` metres either side of the centre
    local offX, offY = math.cos(h) * loc.spread, math.sin(h) * loc.spread
    local sideA = vec4(c.x - offX, c.y - offY, c.z, (c.w or 0.0) - 90.0)
    local sideB = vec4(c.x + offX, c.y + offY, c.z, (c.w or 0.0) + 90.0)
    -- FiveM Project: 2026-11-29 — location.sides picks the two gangs
    local names = loc.sides or { 'ballas', 'vagos' }
    local modelsFor = {
        ballas = cfg.ballasModels,
        vagos = cfg.vagosModels,
        families = cfg.familiesModels,
    }
    local labels = { ballas = 'Ballas', vagos = 'Vagos', families = 'Families' }
    local spots = { sideA, sideB }
    local total = 0
    local used = {}
    for i, name in ipairs(names) do
        if i > 2 then break end
        local models = modelsFor[name]
        if models and #models > 0 then
            used[#used + 1] = labels[name] or name
            local n = math.random(cfg.perSide.min, cfg.perSide.max)
            for _ = 1, n do
                local opts = baseOpts(cfg, randomFrom(models), jitter(spots[i], 3.0), rollBehaviour(cfg))
                opts.group = name
                spawnSuspect(inc, opts)
                total = total + 1
            end
        end
    end
    -- the two gangs fight each other straight away (see client), police or not
    local vs = (#used >= 2) and (used[1] .. ' vs ' .. used[2]) or (used[1] or 'gangs')
    return {
        coords = c,
        information = ('Shots fired. Around %d gang members involved, %s.'):format(total, vs),
    }
end

-- 4) Bank heist: 3-5 heavily armed robbers inside plus a getaway van
function Builders.bank(inc, loc)
    local cfg = Config.Types.bank
    local count = math.random(cfg.suspects.min, cfg.suspects.max)
    for _ = 1, count do
        spawnSuspect(inc, baseOpts(cfg, randomFrom(cfg.models), jitter(loc.lobby, 2.5), rollBehaviour(cfg)))
    end
    local vanModel = randomFrom(cfg.vanModels)
    local van, plate = spawnVehicle(inc, vanModel, loc.van, 500.0)
    if van then
        local d = baseOpts(cfg, cfg.driverModel, loc.van, 'driver')
        d.vehicle, d.seat, d.role = van, -1, 'getaway'
        -- FiveM Project: an empty getaway van is just a ghost car, remove it
        if not spawnSuspect(inc, d) and DoesEntityExist(van) then DeleteEntity(van) end
    end
    return {
        coords = loc.lobby,
        vehicle = vanModel:upper(),
        plate = plate,
        information = ('Alarm triggered. %d heavily armed robbers inside, getaway van outside.'):format(count),
    }
end

-- 5) Drug deal: one dealer and 1-3 buyers hanging around
function Builders.drugs(inc, loc)
    local cfg = Config.Types.drugs
    spawnSuspect(inc, baseOpts(cfg, randomFrom(cfg.dealerModels), loc.center, rollBehaviour(cfg)))
    local buyers = math.random(cfg.buyers.min, cfg.buyers.max)
    for _ = 1, buyers do
        local b = baseOpts(cfg, randomFrom(cfg.buyerModels), jitter(loc.center, 3.0), rollBehaviour(cfg))
        b.role = 'buyer'
        spawnSuspect(inc, b)
    end
    return {
        coords = loc.center,
        information = ('Caller reports a hand-to-hand deal, %d people.'):format(buyers + 1),
    }
end

-- FiveM Project: 2026-11-29 — street mugging, or a store hold-up (no extra clerk)
function Builders.mug(inc, loc)
    local cfg = Config.Types.mug
    local count = math.random(cfg.suspects.min, cfg.suspects.max)
    if loc.style == 'store' and loc.inside then
        for i = 1, count do
            local spot = (i % 2 == 1) and loc.inside or (loc.outside or loc.inside)
            local pos = (i <= 2) and spot or jitter(spot, 1.5)
            spawnSuspect(inc, baseOpts(cfg, randomFrom(cfg.models), pos, rollBehaviour(cfg)))
        end
        return {
            coords = loc.inside,
            information = ('%d armed suspect(s) holding up the store.'):format(count),
            dispatch = cfg.storeDispatch or cfg.dispatch,
        }
    end

    local center = loc.center or loc.inside
    local victim
    local vPos = jitter(center, 1.0)
    local vOpts = {
        model = randomFrom(cfg.victimModels),
        pos = vPos,
        behaviour = 'victim',
        group = 'passive',
        role = 'victim',
        civilian = true,
        armour = 0,
        health = 150,
        accuracy = 0,
    }
    victim = spawnSuspect(inc, vOpts)
    for i = 1, count do
        local opts = baseOpts(cfg, randomFrom(cfg.models), jitter(center, 2.5), rollBehaviour(cfg))
        if victim then opts.focusNet = victim.netId end
        spawnSuspect(inc, opts)
    end
    return {
        coords = center,
        information = ('A civilian is being robbed. %d suspect(s) on scene.'):format(count),
        dispatch = cfg.dispatch,
    }
end

-- FiveM Project: 2026-11-29 — AI robbers ambush a Stockade. Not qbx_truckrobbery.
function Builders.truck(inc, loc)
    local cfg = Config.Types.truck
    local truck, plate = spawnVehicle(inc, cfg.truckModel, loc.start, 600.0)
    if not truck then return nil end
    inc.truckVehicle = truck
    inc.ambush = loc.ambush
    inc.origin = vec3(loc.ambush.x, loc.ambush.y, loc.ambush.z)
    local dest = { x = loc.ambush.x, y = loc.ambush.y, z = loc.ambush.z }

    local guardCount = math.random(cfg.guards.min, cfg.guards.max)
    local driverOpts = {
        model = randomFrom(cfg.guardModels),
        pos = loc.start,
        behaviour = 'driver',
        group = 'guards',
        role = 'truck',
        weapon = randomFrom(cfg.guardWeapons),
        armour = cfg.armour,
        health = cfg.health,
        accuracy = cfg.accuracy,
        vehicle = truck,
        seat = -1,
        driveTo = dest,
    }
    if not spawnSuspect(inc, driverOpts) then
        print('^1[fp_aicrime] Truck driver could not be created; removing the truck^7')
        return nil
    end
    local seats = { 0, 1, 2 }
    for i = 2, guardCount do
        local g = {
            model = randomFrom(cfg.guardModels),
            pos = loc.start,
            behaviour = 'fight',
            group = 'guards',
            role = 'guard',
            weapon = randomFrom(cfg.guardWeapons),
            armour = cfg.armour,
            health = cfg.health,
            accuracy = cfg.accuracy,
            vehicle = truck,
            seat = seats[i - 1] or 0,
        }
        spawnSuspect(inc, g)
    end

    local getawayModel = randomFrom(cfg.getawayModels)
    local getaway, gPlate = spawnVehicle(inc, getawayModel, loc.ambush, 600.0)
    local robberCount = math.random(cfg.robbers.min, cfg.robbers.max)
    if getaway then
        inc.getawayVehicle = getaway
        local rd = baseOpts(cfg, randomFrom(cfg.robberModels), loc.ambush, 'driver')
        rd.vehicle, rd.seat, rd.role, rd.group = getaway, -1, 'getaway', 'robbers'
        -- wait at the ambush; the drive task is applied when we want them to move
        if not spawnSuspect(inc, rd) and DoesEntityExist(getaway) then
            print('^1[fp_aicrime] Getaway driver could not be created; removing the car^7')
            DeleteEntity(getaway)
            inc.getawayVehicle = nil
        end
        robberCount = robberCount - 1
    end
    for _ = 1, math.max(0, robberCount) do
        local r = baseOpts(cfg, randomFrom(cfg.robberModels), jitter(loc.ambush, 4.0), rollBehaviour(cfg))
        r.group, r.role = 'robbers', 'robber'
        spawnSuspect(inc, r)
    end

    local actualRobbers = 0
    for _, s in ipairs(inc.suspects) do
        if s.group == 'robbers' then actualRobbers = actualRobbers + 1 end
    end
    return {
        coords = loc.ambush,
        vehicle = cfg.truckModel:upper(),
        plate = plate,
        information = ('An armored truck is being ambushed. About %d armed robbers.'):format(actualRobbers),
        dispatch = cfg.dispatch,
    }
end

-- FiveM Project: 2026-11-29 — threaten a player in a car, or steal an unowned decoy.
-- Never takes, locks, or deletes a player's vehicle.
local function findCarjackTarget()
    local cfg = Config.Types.carjack
    local candidates = {}
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        if src then
            local ped = GetPlayerPed(src)
            if ped and ped ~= 0 then
                local veh = GetVehiclePedIsIn(ped, false)
                if veh and veh ~= 0 then
                    -- skip emergency vehicles (class 18)
                    local classOk = true
                    if GetVehicleClass then
                        local ok, class = pcall(GetVehicleClass, veh)
                        if ok and class == 18 then classOk = false end
                    end
                    local speed = 0.0
                    if GetEntitySpeed then speed = GetEntitySpeed(veh) or 0.0 end
                    if classOk and speed >= (cfg.minTargetSpeed or 0.0) and speed <= (cfg.maxTargetSpeed or 35.0) then
                        -- do not use a vehicle we already spawned for an incident
                        local ours = false
                        for _, inc in pairs(Incidents) do
                            for _, v in ipairs(inc.vehicles) do
                                if v == veh then ours = true break end
                            end
                            if ours then break end
                        end
                        if not ours then
                            candidates[#candidates + 1] = { src = src, ped = ped, veh = veh }
                        end
                    end
                end
            end
        end
    end
    if #candidates == 0 then return nil end
    return randomFrom(candidates)
end

function Builders.carjack(inc, loc)
    local cfg = Config.Types.carjack
    local target = findCarjackTarget()
    if target then
        inc.carjackMode = 'threat'
        inc.carjackSrc = target.src
        -- NEVER add the player's vehicle to inc.vehicles (cleanup would delete it)
        local spawnPos
        if GetOffsetFromEntityInWorldCoords then
            local off = GetOffsetFromEntityInWorldCoords(target.veh, 0.0, cfg.spawnAhead or 90.0, 0.0)
            spawnPos = vec4(off.x, off.y, off.z, GetEntityHeading(target.veh) + 180.0)
        else
            local c = GetEntityCoords(target.veh)
            spawnPos = vec4(c.x, c.y, c.z, GetEntityHeading(target.veh))
        end
        inc.origin = vec3(spawnPos.x, spawnPos.y, spawnPos.z)
        local n = math.random(cfg.jackers.min, cfg.jackers.max)
        for i = 1, n do
            local opts = baseOpts(cfg, randomFrom(cfg.models), jitter(spawnPos, 2.0), (i == 1) and 'fight' or rollBehaviour(cfg))
            opts.role, opts.group = 'jacker', 'robbers'
            spawnSuspect(inc, opts)
        end
        -- prompt the target: they can fight or drive off; we never take the car
        SetTimeout(1500, function()
            if Incidents[inc.id] == inc and not inc.resolved then
                TriggerClientEvent('fp_aicrime:client:carjackThreat', target.src, cfg.threatTimeoutSeconds or 10)
            end
        end)
        return {
            coords = spawnPos,
            street = 'Nearby',
            information = 'A carjacking is in progress. The driver is being threatened.',
            dispatch = cfg.dispatch,
        }
    end

    -- Unowned decoy car, parked, that the jackers try to steal. Safe: we spawned it.
    inc.carjackMode = 'steal'
    local modelName = randomFrom(cfg.vehicles)
    local start = loc.start or loc.center
    local veh, plate = spawnVehicle(inc, modelName, start, 600.0)
    if not veh then return nil end
    inc.chaseVehicle = veh
    local n = math.random(cfg.jackers.min, cfg.jackers.max)
    local driver = baseOpts(cfg, randomFrom(cfg.models), start, 'driver')
    driver.vehicle, driver.seat, driver.role, driver.group = veh, -1, 'driver', 'robbers'
    if not spawnSuspect(inc, driver) then
        print('^1[fp_aicrime] Carjack driver could not be created; removing the car^7')
        return nil
    end
    for i = 2, n do
        local p = baseOpts(cfg, randomFrom(cfg.models), jitter(start, 2.5), rollBehaviour(cfg))
        p.role, p.group = 'jacker', 'robbers'
        spawnSuspect(inc, p)
    end
    return {
        coords = start,
        vehicle = modelName:upper(),
        plate = plate,
        information = 'Suspects are stealing an unattended vehicle.',
        dispatch = cfg.stealDispatch or cfg.dispatch,
    }
end

-- FiveM Project: 2026-12-04 — police raid: an armed crew guards a gang hideout. Only a
-- Sergeant+ starts one (startRaid below), or an admin with /aicall raid for testing.
function Builders.raid(inc, loc)
    local cfg = Config.Types.raid
    local models = cfg.models[loc.gang] or cfg.models.default
    local group = (cfg.groups and cfg.groups[loc.gang]) or 'robbers'
    local count = math.random(cfg.suspects.min, cfg.suspects.max)
    for _ = 1, count do
        local opts = baseOpts(cfg, randomFrom(models), jitter(loc.center, loc.radius or 6.0), rollBehaviour(cfg))
        opts.group = group
        spawnSuspect(inc, opts)
    end
    return {
        coords = loc.center,
        message = ('Police Raid: %s'):format(loc.label),
        information = ('Planned raid on the %s. About %d armed gang members. Clear the area, then search the stash.'):format(loc.label, count),
    }
end

-- Where an incident's location "is" (used for distance checks)
local function locationPoint(kind, loc)
    return loc.inside or loc.start or loc.center or loc.lobby
end

---------------------------------------------------------------------------
-- Cleanup
---------------------------------------------------------------------------

local function deleteIfExists(entity)
    if entity and entity ~= 0 and DoesEntityExist(entity) then DeleteEntity(entity) end
end

-- FiveM Project: true if a player is close enough to get stuck when this
-- entity is deleted (standing at the trunk or against the car).
local function playerCloseTo(entity, range)
    if not entity or entity == 0 or not DoesEntityExist(entity) then return false end
    local pos = GetEntityCoords(entity)
    for _, id in ipairs(GetPlayers()) do
        local p = GetPlayerPed(id)
        if p and p ~= 0 and dist(GetEntityCoords(p), pos) < range then
            return true
        end
    end
    return false
end

local function playerInVehicle(veh)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return false end
    for seat = -1, 6 do
        local p = GetPedInVehicleSeat(veh, seat)
        if p and p ~= 0 and IsPedAPlayer(p) then return true end
    end
    return false
end

-- Returns true if the car is gone (or was already gone). Returns false if a
-- player is in or at the car, so cleanup can try again later.
local function removeVehicleSafe(veh)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return true end
    if playerInVehicle(veh) or playerCloseTo(veh, 8.0) then
        return false
    end
    DeleteEntity(veh)
    return true
end

local function cleanupIncident(inc)
    local pedBlocked = false
    for _, s in ipairs(inc.suspects) do
        -- leave the ped if an officer is right on them; retry below
        if s.ped and s.ped ~= 0 and DoesEntityExist(s.ped) then
            if playerCloseTo(s.ped, 3.0) then
                pedBlocked = true
            else
                deleteIfExists(s.ped)
            end
        end
    end
    local leftover = {}
    for _, v in ipairs(inc.vehicles) do
        if not removeVehicleSafe(v) then leftover[#leftover + 1] = v end
    end
    if #leftover == 0 and not pedBlocked then
        Incidents[inc.id] = nil
        debug(('incident #%d (%s) cleaned up'):format(inc.id, inc.kind))
        return
    end
    -- FiveM Project: a player is at a leftover car (often checking the trunk
    -- after jailing the driver). Deleting it now would stick them in place.
    inc.vehicles = leftover
    inc.cleanupStarted = inc.cleanupStarted or os.time()
    if os.time() - inc.cleanupStarted >= 600 then
        -- long enough: hand the cars back to the game rather than deleting on top of someone
        for _, v in ipairs(leftover) do
            if v and v ~= 0 and DoesEntityExist(v) and SetEntityOrphanMode then
                SetEntityOrphanMode(v, 0)
            end
        end
        Incidents[inc.id] = nil
        debug(('incident #%d (%s) leftover cars orphaned; a player was still at them'):format(inc.id, inc.kind))
        return
    end
    SetTimeout(15000, function()
        if Incidents[inc.id] == inc then cleanupIncident(inc) end
    end)
end

local function clearAll()
    local n = 0
    for _, inc in pairs(Incidents) do
        cleanupIncident(inc)
        n = n + 1
    end
    return n
end

---------------------------------------------------------------------------
-- Starting an incident
---------------------------------------------------------------------------

local function activeCount()
    local n = 0
    for _, inc in pairs(Incidents) do
        if not inc.resolved then n = n + 1 end
    end
    return n
end

-- Picks a location of `kind` that is safe to spawn at.
-- adminPos (optional): pick the nearest spot to this position instead.
local function pickLocation(kind, adminPos)
    local list = Config.Locations[kind]
    if not list or #list == 0 then return nil end

    if adminPos then
        local best, bestDist
        for _, loc in ipairs(list) do
            local d = dist(locationPoint(kind, loc), adminPos)
            if d >= Config.Admin.MinDistance and (not bestDist or d < bestDist) then
                best, bestDist = loc, d
            end
        end
        return best
    end

    local players = getAllPlayerPositions()
    local cops = getCopPositions(getOnDutyCops())
    local safe, preferred = {}, {}
    for _, loc in ipairs(list) do
        local p = locationPoint(kind, loc)
        local ok = true
        for _, pos in ipairs(players) do
            if dist(p, pos) < Config.Spawning.MinPlayerDistance then ok = false break end
        end
        if ok then
            for _, inc in pairs(Incidents) do
                if dist(p, inc.origin) < Config.Spawning.MinIncidentSpacing then ok = false break end
            end
        end
        if ok then
            safe[#safe + 1] = loc
            local preferRange = Config.Spawning.PreferCopRange
            local preferList = cops
            -- FiveM Project: 2026-11-29 — if no cops are on, prefer a spot near any player
            if #cops == 0 then
                preferRange = Config.Spawning.PreferPlayerRange or preferRange
                preferList = {}
                for _, pos in ipairs(players) do
                    preferList[#preferList + 1] = { coords = pos }
                end
            end
            for _, c in ipairs(preferList) do
                if dist(p, c.coords) <= preferRange then
                    preferred[#preferred + 1] = loc
                    break
                end
            end
        end
    end
    if #preferred > 0 then return randomFrom(preferred) end
    if #safe > 0 then return randomFrom(safe) end
    return nil
end

-- Starts an incident. Returns the incident or nil + reason.
local function startIncident(kind, adminPos, forcedLoc) -- FiveM Project: 2026-12-04 forcedLoc = a raid hideout picked by the Sergeant
    kind = kind or weightedPick(Config.TypeWeights)
    if not kind or not Builders[kind] or not Config.Types[kind] then
        return nil, 'unknown call type'
    end
    local loc = forcedLoc or pickLocation(kind, adminPos)
    if not loc then return nil, 'no safe location free right now' end

    local inc = newIncident(kind, loc, locationPoint(kind, loc))
    -- FiveM Project: 2026-12-04 — raids get their own, longer time limit
    if kind == 'raid' and Config.Raid then
        inc.deadline = os.time() + (Config.Raid.TimeoutMinutes or Config.Incident.TimeoutMinutes) * 60
    end
    local ok, info = pcall(Builders[kind], inc, loc)
    if not ok or not info or #inc.suspects == 0 then
        print(('^1[fp_aicrime] Failed to start %s call: %s^7'):format(kind, tostring(info)))
        cleanupIncident(inc)
        return nil, 'spawn failed (see server console)'
    end

    local typeCfg = Config.Types[kind]
    local d = info.dispatch or typeCfg.dispatch
    -- FiveM Project: 2026-11-29 — only alert if someone is on duty; events still start with 0 cops
    sendDispatch(getOnDutyCops(), {
        message = (info.message or typeCfg.label),
        code = d.code, codeName = d.codeName, icon = d.icon, priority = d.priority,
        coords = info.coords,
        street = info.street or loc.street,
        information = info.information,
        vehicle = info.vehicle,
        plate = info.plate,
    })
    print(('[fp_aicrime] Started %s call #%d at %s with %d suspect(s)'):format(kind, inc.id, loc.street, #inc.suspects))
    -- FiveM Project: 2026-12-03 — local server event so other resources (fp_phoneevents) can react to a world event starting
    TriggerEvent('fp_aicrime:eventStarted', {
        id = inc.id, kind = kind, label = typeCfg.label, street = info.street or loc.street,
        coords = { x = inc.origin.x, y = inc.origin.y, z = inc.origin.z },
        startedAt = inc.startedAt, deadline = inc.deadline,
    })
    return inc
end

---------------------------------------------------------------------------
-- Watching incidents
---------------------------------------------------------------------------

-- FiveM Project: 2026-12-04 — raid stash. Once every gang member is down, detained or gone, the
-- hideout stash can be searched by an on-duty officer for a one-time bank payout.
local function raidStashEnd(id)
    if not Raids[id] then return end
    Raids[id] = nil
    TriggerClientEvent('fp_aicrime:client:raidStashEnd', -1, id)
end

local function raidStashPayload(r)
    return { id = r.id, label = r.label, coords = { x = r.stash.x, y = r.stash.y, z = r.stash.z } }
end

local function raidResolved(inc, reason)
    if inc.kind ~= 'raid' or reason == 'timeout' then return end
    local loc = inc.loc
    if not loc or not loc.stash then return end
    local detained = 0
    for _, s in ipairs(inc.suspects) do
        if s.status == 'arrested' then detained = detained + 1 end
    end
    local r = {
        id = inc.id, label = loc.label, stash = loc.stash, detained = detained,
        searched = false, expires = os.time() + (Config.Raid.StashMinutes or 10) * 60,
    }
    Raids[inc.id] = r
    for _, src in ipairs(getOnDutyCops()) do
        TriggerClientEvent('fp_aicrime:client:raidStash', src, raidStashPayload(r))
        notify(src, ('%s is clear. Search the stash within %d minutes for the payout.'):format(
            loc.label, Config.Raid.StashMinutes or 10), 'success')
    end
    SetTimeout((Config.Raid.StashMinutes or 10) * 60 * 1000, function()
        if Raids[inc.id] == r then raidStashEnd(inc.id) end
    end)
end

local function payResponders(inc)
    if not Config.Rewards.Enabled then return end
    local amount = Config.Rewards.PerIncident[inc.kind] or 0
    if amount <= 0 then return end
    for src in pairs(inc.responders) do
        local player = exports.qbx_core:GetPlayer(src)
        if player and isOnDutyCop(src) then
            player.Functions.AddMoney(Config.Rewards.Account, amount, 'fp_aicrime: ' .. inc.kind .. ' call')
            notify(src, ('Call cleared: %s. You earned $%d.'):format(Config.Types[inc.kind].label, amount), 'success')
        end
    end
end

local function resolveIncident(inc, reason)
    if inc.resolved then return end
    inc.resolved = true
    TriggerEvent('fp_aicrime:eventEnded', { id = inc.id, kind = inc.kind, reason = reason }) -- FiveM Project: 2026-12-03 phone events hook
    -- FiveM Project: 2026-12-04 — open the raid stash if the hideout was cleared
    local okRaid, errRaid = pcall(raidResolved, inc, reason)
    if not okRaid then print('^1[fp_aicrime] raid stash error: ' .. tostring(errRaid) .. '^7') end

    local neutralised, escaped = 0, 0
    for _, s in ipairs(inc.suspects) do
        if s.status == 'dead' or s.status == 'arrested' then neutralised = neutralised + 1 end
        if s.status == 'escaped' or s.status == 'gone' then escaped = escaped + 1 end
    end
    print(('[fp_aicrime] Call #%d (%s) ended: %s. %d down/detained, %d escaped.'):format(
        inc.id, inc.kind, reason, neutralised, escaped))

    if reason == 'resolved' and neutralised > 0 then
        payResponders(inc)
        -- FiveM Project: leveling
        if GetResourceState('fp_leveling') == 'started' then
            for rSrc in pairs(inc.responders) do
                exports.fp_leveling:Award(rSrc, 'ai_call', 'ai_call:' .. tostring(inc.id))
            end
        end
    else
        for src in pairs(inc.responders) do
            notify(src, ('Call ended: %s (%s).'):format(Config.Types[inc.kind].label,
                reason == 'timeout' and 'timed out' or 'suspects got away'), 'error')
        end
    end

    -- leave bodies and cars for a bit, then remove everything
    SetTimeout(Config.Incident.CleanupDelaySeconds * 1000, function()
        if Incidents[inc.id] == inc then cleanupIncident(inc) end
    end)
end

local function setAlerted(inc)
    if inc.alerted then return end
    inc.alerted = true
    inc.alertedAt = os.time() -- FiveM Project: the chase watchdog counts from here
    for _, s in ipairs(inc.suspects) do
        if s.status == 'alive' then pushState(s) end
    end
    debug(('incident #%d alerted'):format(inc.id))
end

-- Checks one suspect and updates its status
local function updateSuspect(s, cops, now)
    if s.status ~= 'alive' then return end
    local inc = s.incident
    if not DoesEntityExist(s.ped) then
        s.status = 'gone'
        return
    end
    -- Until a player's game has actually simulated the ped, the server's
    -- copy has no real health data, so don't judge it yet.
    -- We wait until a player has owned it for two checks in a row (~4s).
    local owner = NetworkGetEntityOwner(s.ped)
    if owner and owner > 0 then
        s.ownedTicks = (s.ownedTicks or 0) + 1
        if s.ownedTicks >= 2 then s.everOwned = true end
    end
    if not s.everOwned then return end

    if GetEntityHealth(s.ped) <= Config.Incident.DeadHealth then
        -- FiveM Project: taser / stun ragdoll must not count as a kill
        local ok, stunned = pcall(IsPedBeingStunned, s.ped, 0)
        if ok and stunned then return end
        local cause
        ok, cause = pcall(GetPedCauseOfDeath, s.ped)
        if ok and (cause == GetHashKey('WEAPON_STUNGUN') or cause == GetHashKey('WEAPON_STUNGUN_MP')) then
            return
        end
        s.status = 'dead'
        return
    end
    local pos = GetEntityCoords(s.ped)
    local nearestCop = math.huge
    for _, c in ipairs(cops) do
        local d = dist(pos, c.coords)
        if d < nearestCop then nearestCop = d end
        if d <= Config.Incident.ResponderRadius then inc.responders[c.src] = true end
    end
    s.lastPos = pos
    s.nearestCop = nearestCop

    -- FiveM Project: 2026-11-29 — civilian victims don't "escape" and get deleted mid-event
    if s.civilian then return end

    if inc.alerted and dist(pos, inc.origin) > Config.Incident.EscapeFromScene
        and nearestCop > Config.Incident.EscapeFromCops then
        s.status = 'escaped'
        -- FiveM Project: when a driver gets away, the car and anyone still riding in
        -- it go too. Before, only the driver was deleted and the empty car kept
        -- rolling down the road (a "ghost car").
        local veh = (s.role == 'driver' or s.role == 'getaway') and s.vehicleNet
            and NetworkGetEntityFromNetworkId(s.vehicleNet) or nil
        if veh and veh ~= 0 then
            for _, other in ipairs(inc.suspects) do
                if other ~= s and other.status == 'alive' and DoesEntityExist(other.ped)
                    and GetVehiclePedIsIn(other.ped, false) == veh then
                    other.status = 'escaped'
                    deleteIfExists(other.ped)
                end
            end
            deleteIfExists(veh)
        end
        deleteIfExists(s.ped)
    end
end

-- Chase calls: keep officers updated with the car's position until they find it
local function chaseUpdates(inc, cops, now)
    local cfg = Config.Types.chase
    local veh = inc.chaseVehicle
    if not veh or not DoesEntityExist(veh) then return end
    local pos = GetEntityCoords(veh)
    local nearest = math.huge
    for _, c in ipairs(cops) do
        local d = dist(pos, c.coords)
        if d < nearest then nearest = d end
    end
    if nearest <= cfg.updateUntilSeen then inc.seen = true end
    if inc.seen and nearest > cfg.lostDistance then inc.seen = false end
    if inc.seen or now - inc.lastUpdateAt < cfg.updateSeconds then return end
    if now - inc.startedAt < cfg.updateSeconds then return end
    inc.lastUpdateAt = now
    local list = {}
    for _, c in ipairs(cops) do list[#list + 1] = c.src end
    sendDispatch(list, {
        message = 'Pursuit update: stolen vehicle',
        code = cfg.dispatch.code, codeName = cfg.dispatch.codeName, icon = cfg.dispatch.icon,
        priority = 2, coords = pos, street = 'Last seen here',
        information = 'Updated position of the stolen vehicle.',
        addToList = false,
    })
end

-- FiveM Project: vehicle safety net (chases, truck ambush, carjack decoy).
-- Ends the incident and removes the cars when:
--   * it has been running too long after being noticed,
--   * a driver is missing from the seat (a driverless "ghost car"), or
--   * it was noticed but no player has been anywhere near for a while.
-- Returns true when it ended the incident. Player vehicles are never watched
-- (they are not in inc.vehicles / inc.chaseVehicle / inc.truckVehicle).
local function driverForVehicle(inc, veh)
    for _, s in ipairs(inc.suspects) do
        if (s.role == 'driver' or s.role == 'truck' or s.role == 'getaway')
            and s.vehicleNet and NetworkGetEntityFromNetworkId(s.vehicleNet) == veh then
            return s
        end
    end
    return nil
end

local function vehicleWatchdog(inc, now)
    local cfg = Config.Types[inc.kind] or {}
    local grace = cfg.ghostGraceSeconds
    if not grace then return false end
    local maxSeconds = cfg.maxSeconds or cfg.maxChaseSeconds
    local abandonDistance = cfg.abandonDistance or 800.0
    local abandonSeconds = cfg.abandonSeconds or 60

    local watched = {}
    local function add(veh)
        if veh and DoesEntityExist(veh) then watched[#watched + 1] = veh end
    end
    add(inc.chaseVehicle)
    add(inc.truckVehicle)
    add(inc.getawayVehicle)
    if #watched == 0 then return false end

    local reason, outcome
    if inc.alerted and inc.alertedAt and maxSeconds and now - inc.alertedAt > maxSeconds then
        reason, outcome = inc.kind .. ' ran too long', 'timeout'
    end

    if not reason and inc.alerted then
        local anyoneNear = false
        local players = getAllPlayerPositions()
        for _, veh in ipairs(watched) do
            local vpos = GetEntityCoords(veh)
            for _, pos in ipairs(players) do
                if dist(vpos, pos) <= abandonDistance then anyoneNear = true break end
            end
            if anyoneNear then break end
        end
        if anyoneNear then
            inc.lonelySince = nil
        else
            inc.lonelySince = inc.lonelySince or now
            if now - inc.lonelySince > abandonSeconds then
                reason, outcome = 'nobody near the vehicles', 'escaped'
            end
        end
    end

    if not reason then
        inc.ghostTicks = inc.ghostTicks or {}
        inc.ghostSinceVeh = inc.ghostSinceVeh or {}
        inc.carOwnedTicks = inc.carOwnedTicks or {}
        for _, veh in ipairs(watched) do
            local driver = driverForVehicle(inc, veh)
            if driver and driver.behaviour == 'driver' and driver.status ~= 'dead' and driver.status ~= 'arrested' then
                local owner = NetworkGetEntityOwner(veh)
                if owner and owner > 0 then
                    inc.carOwnedTicks[veh] = (inc.carOwnedTicks[veh] or 0) + 1
                end
                local seated = false
                if DoesEntityExist(driver.ped) then
                    seated = GetPedInVehicleSeat(veh, -1) == driver.ped or GetVehiclePedIsIn(driver.ped, false) == veh
                end
                if seated or (inc.carOwnedTicks[veh] or 0) < 3 or now - inc.startedAt < grace then
                    inc.ghostSinceVeh[veh] = nil
                else
                    inc.ghostSinceVeh[veh] = inc.ghostSinceVeh[veh] or now
                    if now - inc.ghostSinceVeh[veh] >= grace then
                        reason, outcome = 'car has no driver', 'escaped'
                        break
                    end
                end
            end
        end
    end

    if not reason then return false end
    print(('[fp_aicrime] Call #%d (%s) ended early: %s. Removing the cars and suspects.'):format(inc.id, inc.kind, reason))
    resolveIncident(inc, outcome)
    cleanupIncident(inc) -- remove immediately, no waiting around
    return true
end

local function pointsOfInterest(inc)
    local pts = { inc.origin }
    for _, key in ipairs({ 'chaseVehicle', 'truckVehicle', 'getawayVehicle' }) do
        local veh = inc[key]
        if veh and DoesEntityExist(veh) then pts[#pts + 1] = GetEntityCoords(veh) end
    end
    return pts
end

-- FiveM Project: 2026-11-29 — world events notice any nearby player, not only cops
local function maybeAlertFromPlayers(inc, players)
    if inc.alerted then return end
    local range = Config.Incident.EngageDistance
    for _, pos in ipairs(players) do
        for _, p in ipairs(pointsOfInterest(inc)) do
            if dist(p, pos) <= range then
                setAlerted(inc)
                return
            end
        end
    end
end

local function nearestPlayerTo(inc, players)
    local best = math.huge
    for _, pos in ipairs(players) do
        for _, p in ipairs(pointsOfInterest(inc)) do
            local d = dist(p, pos)
            if d < best then best = d end
        end
    end
    return best
end

-- FiveM Project: 2026-11-29 — one "held at gunpoint" roll per player per gang fight
local function tickHostage(inc, now)
    local cfg = Config.Hostage
    if not cfg or not cfg.Enabled or inc.kind ~= 'gang' or inc.resolved then return end
    inc.hostaged = inc.hostaged or {}
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        if src and not inc.hostaged[src] then
            if hostageCooldown[src] and now < hostageCooldown[src] then
                inc.hostaged[src] = true
            else
                local ped = GetPlayerPed(src)
                if ped and ped ~= 0 then
                    local veh = GetVehiclePedIsIn(ped, false)
                    local moving = veh and veh ~= 0 and (GetEntitySpeed(veh) or 0.0) > 3.0
                    if not moving then
                        local pos = GetEntityCoords(ped)
                        local near = false
                        for _, s in ipairs(inc.suspects) do
                            if s.status == 'alive' and not s.civilian and DoesEntityExist(s.ped)
                                and dist(GetEntityCoords(s.ped), pos) <= (cfg.Radius or 8.0) then
                                near = true
                                break
                            end
                        end
                        if near then
                            inc.hostaged[src] = true
                            hostageCooldown[src] = now + (cfg.CooldownSeconds or 60)
                            if math.random(1, 100) <= (cfg.Chance or 25) then
                                TriggerClientEvent('fp_aicrime:client:hostage', src, inc.id, cfg.TimeoutSeconds or 8)
                            end
                        end
                    end
                end
            end
        end
    end
end

local function maybeOpenTruckLoot(inc, now)
    if inc.kind ~= 'truck' or inc.lootOpen or inc.resolved then return end
    local truck = inc.truckVehicle
    if not truck or not DoesEntityExist(truck) then return end
    local guardsAlive = 0
    for _, s in ipairs(inc.suspects) do
        if s.group == 'guards' and s.status == 'alive' then guardsAlive = guardsAlive + 1 end
    end
    local open = guardsAlive == 0
    if not open and inc.alerted and inc.alertedAt and now - inc.alertedAt >= 45 then
        open = true
    end
    if open then
        inc.lootOpen = true
        Entity(truck).state:set('fpAiLoot', { id = inc.id, open = true }, true)
        debug(('incident #%d truck loot is open'):format(inc.id))
    end
end

local function tickIncident(inc, cops, now)
    if inc.resolved then return end

    local players = getAllPlayerPositions()

    -- officers near the scene count as responders and alert the suspects
    for _, c in ipairs(cops) do
        local d = dist(inc.origin, c.coords)
        if d <= Config.Incident.ResponderRadius then inc.responders[c.src] = true end
        if d <= Config.Incident.EngageDistance then setAlerted(inc) end
    end
    maybeAlertFromPlayers(inc, players)
    tickHostage(inc, now)
    maybeOpenTruckLoot(inc, now)

    local alive = 0
    for _, s in ipairs(inc.suspects) do
        updateSuspect(s, cops, now)
        -- FiveM Project: civilian victims do not keep the call open
        if s.status == 'alive' and not s.civilian then
            alive = alive + 1
            if not inc.alerted and s.nearestCop and s.nearestCop <= Config.Incident.EngageDistance then
                setAlerted(inc)
            end
        end
    end

    -- FiveM Project: end runaway / driverless chases, trucks and carjack cars
    if vehicleWatchdog(inc, now) then return end

    if inc.kind == 'chase' then chaseUpdates(inc, cops, now) end

    if alive == 0 then
        local anyCaught = false
        for _, s in ipairs(inc.suspects) do
            if s.status == 'dead' or s.status == 'arrested' then anyCaught = true break end
        end
        resolveIncident(inc, anyCaught and 'resolved' or 'escaped')
        return
    end

    if now >= inc.deadline then
        -- give extra time if officers (or any player, for world events) are on top of it
        local engaged = false
        for _, s in ipairs(inc.suspects) do
            if s.status == 'alive' and s.nearestCop and s.nearestCop <= Config.Incident.ResponderRadius then
                engaged = true break
            end
        end
        if not engaged and nearestPlayerTo(inc, players) <= Config.Incident.ResponderRadius then
            engaged = true
        end
        if engaged and not inc.extended then
            inc.extended = true
            inc.deadline = now + Config.Incident.ExtendMinutes * 60
            debug(('incident #%d extended'):format(inc.id))
        else
            resolveIncident(inc, 'timeout')
            cleanupIncident(inc) -- timed out: remove straight away
        end
    end
end

---------------------------------------------------------------------------
-- Main loops
---------------------------------------------------------------------------

local function scheduleNext(seconds)
    if seconds then
        nextCallAt = os.time() + seconds
    else
        local s = Config.Scheduler
        nextCallAt = os.time() + math.random(s.MinMinutes * 60, s.MaxMinutes * 60)
    end
    debug(('next call in %ds'):format(nextCallAt - os.time()))
end

CreateThread(function()
    math.randomseed(os.time())
    scheduleNext()
    while true do
        Wait(TICK_MS)
        local now = os.time()
        local copList = getOnDutyCops()
        local cops = getCopPositions(copList)

        -- clients use this list to aim at officers first (only re-sent when it changes)
        local copKey = table.concat(copList, ',')
        if copKey ~= lastCopKey then
            lastCopKey = copKey
            GlobalState.fpAiCops = copList
        end

        for _, inc in pairs(Incidents) do
            local ok, err = pcall(tickIncident, inc, cops, now)
            if not ok then print('^1[fp_aicrime] tick error: ' .. tostring(err) .. '^7') end
        end

        -- scheduler: start a random call when it's time
        -- FiveM Project: 2026-11-29 — pause new world events at MaxPlayers; resume below it
        if waitingForPlayers and not worldEventsBlocked() then
            waitingForPlayers = false
            print(('[fp_aicrime] World events resumed (%d players, cap %d)'):format(playerCount(), Config.MaxPlayers or 30))
            scheduleNext()
        end
        if waitingForCops and #copList >= Config.Scheduler.MinCops then
            waitingForCops = false
            scheduleNext()
        end
        if enabled and not waitingForCops and not waitingForPlayers and now >= nextCallAt then
            if worldEventsBlocked() then
                if not waitingForPlayers then
                    waitingForPlayers = true
                    print(('[fp_aicrime] World events paused: %d players (cap %d). Running calls will finish.'):format(
                        playerCount(), Config.MaxPlayers or 30))
                end
                scheduleNext(Config.Scheduler.RetrySeconds)
            elseif activeCount() >= Config.Scheduler.MaxActive then
                scheduleNext(Config.Scheduler.RetrySeconds)
            else
                local kind = pickKind(true, #copList)
                if not kind then
                    -- only remaining types need cops, and none are on duty
                    waitingForCops = true
                else
                    local inc = startIncident(kind, nil)
                    if inc then scheduleNext() else scheduleNext(Config.Scheduler.RetrySeconds) end
                end
            end
        end
    end
end)

---------------------------------------------------------------------------
-- Events from clients
---------------------------------------------------------------------------

-- Find our suspect record from a network id
local function findSuspect(netId)
    netId = tonumber(netId)
    if not netId then return nil end
    for _, inc in pairs(Incidents) do
        for _, s in ipairs(inc.suspects) do
            if s.netId == netId then return s end
        end
    end
    return nil
end

local function isOwner(src, entity)
    return DoesEntityExist(entity) and NetworkGetEntityOwner(entity) == src
end

-- The owning client finished the one-time setup (health/armour) or ground snap
RegisterNetEvent('fp_aicrime:server:pedReady', function(netId, what)
    local src = source
    local s = findSuspect(netId)
    if not s or not isOwner(src, s.ped) then return end
    if what == 'init' then s.init = true elseif what == 'snap' then s.snap = false end
    pushState(s)
end)

RegisterNetEvent('fp_aicrime:server:vehReady', function(netId)
    local src = source
    local veh = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if not veh or veh == 0 or not isOwner(src, veh) then return end
    local st = Entity(veh).state.fpAiVeh
    if st then Entity(veh).state:set('fpAiVeh', { id = st.id, snap = false }, true) end
end)

-- The owning client saw the ped die (backup for the server health check)
RegisterNetEvent('fp_aicrime:server:pedDown', function(netId)
    local src = source
    local s = findSuspect(netId)
    if not s or s.status ~= 'alive' or not isOwner(src, s.ped) then return end
    s.status = 'dead'
end)

-- The owning client asks to change a suspect's behaviour, e.g. a driver
-- bailing out of a wrecked car, or a runner giving up. Only these changes
-- are allowed, so a client can't do anything strange with it.
local allowedChanges = {
    driver = { flee = true, fight = true, surrender = true },
    flee = { surrender = true },
    fight = { surrender = true },
}
RegisterNetEvent('fp_aicrime:server:setBehaviour', function(netId, newBehaviour)
    local src = source
    local s = findSuspect(netId)
    if not s or s.status ~= 'alive' or not isOwner(src, s.ped) then return end
    local allowed = allowedChanges[s.behaviour]
    if not allowed or not allowed[newBehaviour] then return end
    s.behaviour = newBehaviour
    if newBehaviour == 'surrender' then s.group = 'passive' end
    pushState(s)
end)

-- An officer detains a surrendered suspect (ox_target option on the client)
RegisterNetEvent('fp_aicrime:server:detain', function(netId)
    local src = source
    local s = findSuspect(netId)
    if not s or s.status ~= 'alive' or s.behaviour ~= 'surrender' then return end
    if not isOnDutyCop(src) then return end

    local copPed = GetPlayerPed(src)
    if not copPed or copPed == 0 or dist(GetEntityCoords(copPed), GetEntityCoords(s.ped)) > Config.Arrest.Distance + 2.0 then
        return
    end
    if Config.Arrest.RequireHandcuffs then
        local count = exports.ox_inventory:GetItemCount(src, Config.Arrest.HandcuffItem) or 0
        if count < 1 then
            notify(src, 'You need handcuffs to detain this suspect.', 'error')
            return
        end
    end

    s.status = 'arrested'
    s.behaviour = 'arrested'
    s.incident.responders[src] = true
    pushState(s)
    -- FiveM Project: show the crime-call type as the recorded arrest cause
    local kind = s.incident and s.incident.kind
    local cause = (kind and Config.Types[kind] and Config.Types[kind].label) or 'crime in progress'
    notify(src, ('Arrest cause: %s. Suspect detained. They will be transported shortly.'):format(cause), 'success')
    -- FiveM Project: leveling
    if GetResourceState('fp_leveling') == 'started' then
        exports.fp_leveling:Award(src, 'ai_takedown')
    end

    if Config.Rewards.Enabled and (Config.Rewards.ArrestBonus or 0) > 0 then
        local player = exports.qbx_core:GetPlayer(src)
        if player then
            player.Functions.AddMoney(Config.Rewards.Account, Config.Rewards.ArrestBonus, 'fp_aicrime: arrest bonus')
            notify(src, ('Arrest bonus: $%d'):format(Config.Rewards.ArrestBonus), 'success')
        end
    end

    local ped = s.ped
    SetTimeout(Config.Arrest.DespawnSeconds * 1000, function() deleteIfExists(ped) end)
end)

-- FiveM Project: 2026-11-29 — take cash bags from an ambushed Stockade (once)
RegisterNetEvent('fp_aicrime:server:lootTruck', function(netId)
    local src = source
    local incId
    local veh = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    local st = Entity(veh).state.fpAiLoot
    if not st or not st.open then return end
    local inc = Incidents[st.id]
    if not inc or inc.kind ~= 'truck' or inc.looted then return end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or dist(GetEntityCoords(ped), GetEntityCoords(veh)) > 8.0 then
        notify(src, 'You are too far from the truck.', 'error')
        return
    end
    inc.looted = true
    Entity(veh).state:set('fpAiLoot', { id = inc.id, open = false }, true)
    local loot = Config.Types.truck.loot or { item = 'black_money', min = 1500, max = 3000 }
    local amount = math.random(loot.min, loot.max)
    local given = false
    if GetResourceState('ox_inventory') == 'started' then
        given = exports.ox_inventory:AddItem(src, loot.item, amount) and true or false
    end
    if not given then
        -- if the item could not be added, let someone else try
        inc.looted = false
        Entity(veh).state:set('fpAiLoot', { id = inc.id, open = true }, true)
        notify(src, 'You could not carry the cash bags.', 'error')
        return
    end
    notify(src, ('You grabbed the cash bags ($%d dirty).'):format(amount), 'success')
    print(('[fp_aicrime] %s looted truck call #%d for %d %s'):format(GetPlayerName(src) or src, inc.id, amount, loot.item))
end)

---------------------------------------------------------------------------
-- FiveM Project: 2026-12-04 — police raid (Sergeant+ starts it, anyone on duty can join)
---------------------------------------------------------------------------

-- Returns true, or false + the reason the player may not start a raid.
local function canStartRaid(src)
    local cfg = Config.Raid
    if not cfg or cfg.Enabled == false then return false, 'Raids are switched off.' end
    local player = exports.qbx_core:GetPlayer(src)
    local job = player and player.PlayerData and player.PlayerData.job
    if not job or job.type ~= Config.PoliceJobType or (cfg.Jobs and not cfg.Jobs[job.name]) then
        return false, 'Only LSPD, BCSO and SASP can plan a raid.'
    end
    if job.onduty ~= true then return false, 'You must be on duty to plan a raid.' end
    local level = tonumber(job.grade and job.grade.level) or 0
    if level < (cfg.MinGrade or 2) then
        return false, 'Only a Sergeant or higher can start a raid. You can still join one.'
    end
    return true
end

local function findRaidHideout(key)
    key = tostring(key or ''):lower()
    for _, loc in ipairs(Config.Locations.raid or {}) do
        if loc.key == key or loc.gang == key then return loc end
    end
    return nil
end

local function startRaid(src, key)
    local ok, why = canStartRaid(src)
    if not ok then return nil, why end
    local loc = findRaidHideout(key)
    if not loc then return nil, 'Unknown hideout. Use: ballas, families, vagos, lostmc, cartel or triads.' end
    local now = os.time()
    if now < raidGlobalCooldownUntil then
        return nil, ('A raid was planned recently. Try again in about %d min.'):format(math.ceil((raidGlobalCooldownUntil - now) / 60))
    end
    if now < (raidHideoutCooldown[loc.key] or 0) then
        return nil, ('%s was raided recently. Try again in about %d min.'):format(loc.label, math.ceil((raidHideoutCooldown[loc.key] - now) / 60))
    end
    if activeCount() >= Config.Scheduler.MaxActive then
        return nil, 'Too many incidents are active right now. Try again when one clears.'
    end
    local origin = locationPoint('raid', loc)
    for _, inc in pairs(Incidents) do
        if not inc.resolved and dist(origin, inc.origin) < Config.Spawning.MinIncidentSpacing then
            return nil, 'Another incident is already active near that hideout.'
        end
    end
    local inc, reason = startIncident('raid', nil, loc)
    if not inc then return nil, reason or 'Could not start the raid.' end
    raidGlobalCooldownUntil = now + (Config.Raid.CooldownMinutes or 20) * 60
    raidHideoutCooldown[loc.key] = now + (Config.Raid.HideoutCooldownMinutes or 45) * 60
    inc.startedBy = src
    inc.responders[src] = true
    print(('[fp_aicrime] %s (id %d) started a raid on %s (call #%d)'):format(GetPlayerName(src) or 'player', src, loc.label, inc.id))
    return inc
end

local function doStartRaid(src, key)
    local inc, reason = startRaid(src, key)
    if not inc then
        notify(src, reason or 'Could not start the raid.', 'error')
        return
    end
    notify(src, ('Raid started on the %s. Dispatch sent to all on-duty officers. Waypoint set.'):format(inc.loc.label), 'success')
    TriggerClientEvent('fp_aicrime:client:waypoint', src, inc.origin)
end

-- /raid [hideout]  (no name = menu)
lib.addCommand(Config.Raid and Config.Raid.Command or 'raid', {
    help = 'Sergeant+ on duty: plan a police raid on an AI gang hideout (no name opens a menu)',
    params = { { name = 'hideout', type = 'string', help = 'ballas | families | vagos | lostmc | cartel | triads (blank = menu)', optional = true } },
}, function(source, args)
    if source <= 0 then return end
    local ok, why = canStartRaid(source)
    if not ok then notify(source, why, 'error') return end
    if args.hideout and args.hideout ~= '' then
        doStartRaid(source, args.hideout)
        return
    end
    local now = os.time()
    local list = {}
    for _, loc in ipairs(Config.Locations.raid or {}) do
        local wait = math.max(raidGlobalCooldownUntil, raidHideoutCooldown[loc.key] or 0) - now
        list[#list + 1] = { key = loc.key, label = loc.label, street = loc.street, waitMinutes = wait > 0 and math.ceil(wait / 60) or 0 }
    end
    TriggerClientEvent('fp_aicrime:client:raidMenu', source, list)
end)

-- menu pick (same checks as the command)
RegisterNetEvent('fp_aicrime:server:raidStart', function(key)
    doStartRaid(source, key)
end)

-- stashes an on-duty officer can currently search (client syncs this every so often)
lib.callback.register('fp_aicrime:server:raidStashes', function(src)
    local out = {}
    if not isOnDutyCop(src) then return out end
    for _, r in pairs(Raids) do
        if not r.searched and os.time() < r.expires then out[#out + 1] = raidStashPayload(r) end
    end
    return out
end)

-- an officer finished searching the stash
RegisterNetEvent('fp_aicrime:server:raidSearch', function(id)
    local src = source
    local r = Raids[tonumber(id) or -1]
    if not r or r.searched or os.time() >= r.expires then
        notify(src, 'There is nothing left to search here.', 'error')
        return
    end
    if not isOnDutyCop(src) then
        notify(src, 'Only on-duty officers can search the stash.', 'error')
        return
    end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or dist(GetEntityCoords(ped), r.stash) > (Config.Raid.SearchDistance or 6.0) then
        notify(src, 'You are too far from the stash.', 'error')
        return
    end
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end
    r.searched = true -- set before paying so a second officer cannot claim it too
    local bonus = r.detained > 0 and (Config.Raid.DetentionBonus or 0) or 0
    local total = (Config.Raid.Payout or 0) + bonus
    if total > 0 then
        player.Functions.AddMoney(Config.Raid.Account or 'bank', total, 'fp_aicrime: raid stash search')
    end
    if bonus > 0 then
        notify(src, ('Stash searched: $%d payout plus $%d detention bonus.'):format(Config.Raid.Payout or 0, bonus), 'success')
    else
        notify(src, ('Stash searched: $%d payout.'):format(total), 'success')
    end
    print(('[fp_aicrime] %s (id %d) searched the %s stash for $%d (call #%d)'):format(
        GetPlayerName(src) or 'player', src, r.label, total, r.id))
    raidStashEnd(r.id)
end)

RegisterNetEvent('fp_aicrime:server:hostageResult', function(incId, result)
    -- client-only feedback; no freeze is applied on either side
    if Config.Debug then
        print(('[fp_aicrime] hostage result from %s on call #%s: %s'):format(source, tostring(incId), tostring(result)))
    end
end)

---------------------------------------------------------------------------
-- Admin commands (ox_lib, restricted to group.admin)
---------------------------------------------------------------------------

lib.addCommand('aicall', {
    help = 'Force an AI criminal call (store, chase, gang, bank, drugs, mug, truck, carjack)',
    params = { { name = 'type', type = 'string', help = 'store | chase | gang | bank | drugs | mug | truck | carjack (blank = random)', optional = true } },
    restricted = Config.Admin.Ace,
}, function(source, args)
    local kind = args.type and args.type:lower() or weightedPick(Config.TypeWeights)
    if not Config.Types[kind] then
        notify(source, 'Unknown type. Use: store, chase, gang, bank, drugs, mug, truck or carjack.', 'error')
        return
    end
    local ped = source > 0 and GetPlayerPed(source) or nil
    local pos = (ped and ped ~= 0) and GetEntityCoords(ped) or vec3(0.0, 0.0, 0.0)
    local inc, reason = startIncident(kind, pos)
    if not inc then
        if source > 0 then notify(source, 'Could not start call: ' .. reason, 'error') end
        print('[fp_aicrime] /aicall failed: ' .. tostring(reason))
        return
    end
    if source > 0 then
        notify(source, ('Started %s at %s. Waypoint set.'):format(Config.Types[kind].label, inc.loc.street), 'success')
        TriggerClientEvent('fp_aicrime:client:waypoint', source, inc.origin)
        if not isOnDutyCop(source) then
            notify(source, 'You are not an on-duty cop, so you will not get the dispatch alert.', 'inform')
        end
    end
end)

lib.addCommand('aiclear', {
    help = 'Remove all AI criminal calls',
    restricted = Config.Admin.Ace,
}, function(source)
    local n = clearAll()
    if source > 0 then notify(source, ('Cleared %d AI call(s).'):format(n), 'success') end
    print(('[fp_aicrime] /aiclear removed %d call(s)'):format(n))
end)

lib.addCommand('aicrime', {
    help = 'Turn random AI criminal calls on or off',
    params = { { name = 'state', type = 'string', help = 'on | off (blank = show status)', optional = true } },
    restricted = Config.Admin.Ace,
}, function(source, args)
    local arg = args.state and args.state:lower()
    if arg == 'on' then
        enabled = true
        scheduleNext()
    elseif arg == 'off' then
        enabled = false
    end
    local gated = worldEventsBlocked()
    local msg = ('AI calls are %s. Active calls: %d. Next call in about %d min. Players: %d/%d%s.'):format(
        enabled and 'ON' or 'OFF', activeCount(), math.max(0, math.floor((nextCallAt - os.time()) / 60)),
        playerCount(), Config.MaxPlayers or 30, gated and ' (world events paused)' or '')
    if source > 0 then notify(source, msg, 'inform') end
    print('[fp_aicrime] ' .. msg)
end)

lib.addCommand('aicoords', {
    help = 'Print your position as a vec4 for fp_aicrime/config.lua',
    restricted = Config.Admin.Ace,
}, function(source)
    if source > 0 then TriggerClientEvent('fp_aicrime:client:coords', source) end
end)

---------------------------------------------------------------------------
-- Tidy up when the resource stops so no AI peds are left behind
---------------------------------------------------------------------------
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearAll()
    GlobalState.fpAiCops = nil
end)

-- Expose a couple of helpers for other resources (optional)
exports('StartCall', function(kind) return startIncident(kind, nil) ~= nil end)
exports('ClearCalls', clearAll)

-- FiveM Project: 2026-12-03 — live position of an incident (first suspect still on scene, else the start point).
-- Used by fp_phoneevents to see whether a gang member or reporter has reached the event. Returns a table or nil.
exports('GetIncidentPosition', function(id)
    local inc = Incidents[id]
    if not inc then return nil end
    for _, s in ipairs(inc.suspects) do
        if s.ped and s.ped ~= 0 and DoesEntityExist(s.ped) and s.status ~= 'dead' and s.status ~= 'arrested'
            and s.status ~= 'escaped' and s.status ~= 'gone' then
            local c = GetEntityCoords(s.ped)
            return { x = c.x, y = c.y, z = c.z }
        end
    end
    return { x = inc.origin.x, y = inc.origin.y, z = inc.origin.z }
end)

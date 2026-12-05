--[[
    fp_aicrime - client side
    ========================

    The server creates the AI criminals and writes their orders onto each
    ped in a state bag called `fpAi` (behaviour + phase). This file:

      * sets up the relationship groups (who hates whom) on every client,
      * twice a second, looks at the AI peds THIS client currently owns and
        applies their orders (GTA only lets the owner give AI tasks),
      * re-applies orders when ownership moves here from another player,
      * adds the "Detain suspect" third-eye option for on-duty police.
]]

local LOOP_MS = 500

local applied = {}     -- [ped] = 'behaviour:phase' last applied by THIS client
local lastTask = {}    -- [ped] = GetGameTimer() of the last (re)task
local rolled = {}      -- [ped] = true once a give-up chance was rolled
local aimReady, aimSince, aimLast = {}, {}, {} -- FiveM Project: surrender only after being aimed at
local reportedDead = {}-- [netId] = true
local requested = {}   -- [netId..what] = GetGameTimer(), avoid spamming the server
local bailTimer = {}   -- [ped] = time the car got stuck

local groupHashes = {}


-- FiveM Project: foot-chase stamina. Fleeing NPCs sprint for a short time,
-- then drop to a jog so officers can catch up. They do not surrender from
-- this; tackle and aim surrender stay as they were.
local footStamina = {} -- [ped] = { sprintMs, limit, tired, lastGasp, gaspingUntil }
local tireLoopRunning = false

local function footStaminaConfig()
    local cfg = Config.FootStamina
    if not cfg or cfg.Enabled == false then return nil end
    return cfg
end

local function resetFootMove(ped)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    SetPedMoveRateOverride(ped, 1.0)
    SetPedMaxMoveBlendRatio(ped, 3.0)
end

local function clearFootStamina(ped)
    if not ped then return end
    if footStamina[ped] then
        resetFootMove(ped)
        footStamina[ped] = nil
    end
end

local function applyTiredRates(ped, info, now)
    local cfg = footStaminaConfig()
    if not cfg then return end
    local blend = cfg.TiredBlend or 1.8
    local rate = cfg.TiredRate or 0.75
    if info.gaspingUntil and now < info.gaspingUntil then
        blend = cfg.GaspBlend or 1.15
        rate = cfg.GaspRate or 0.55
    end
    SetPedMaxMoveBlendRatio(ped, blend)
    SetPedDesiredMoveBlendRatio(ped, blend)
    SetPedMoveRateOverride(ped, rate)
end

local function ensureTireLoop()
    if tireLoopRunning then return end
    tireLoopRunning = true
    CreateThread(function()
        while true do
            local any = false
            local now = GetGameTimer()
            for ped, info in pairs(footStamina) do
                if not DoesEntityExist(ped) then
                    footStamina[ped] = nil
                elseif info.tired and not IsPedInAnyVehicle(ped, false) then
                    any = true
                    applyTiredRates(ped, info, now)
                end
            end
            if not any then
                tireLoopRunning = false
                return
            end
            Wait(0)
        end
    end)
end

local function maybeGasp(info, cfg, now)
    if not info.tired then return end
    if info.gaspingUntil and now < info.gaspingUntil then return end
    if info.gaspingUntil and now >= info.gaspingUntil then
        info.gaspingUntil = 0
        info.lastGasp = now
    end
    local cooldown = (cfg.GaspCooldownSeconds or 8) * 1000
    if now - (info.lastGasp or 0) < cooldown then return end
    if math.random(1, 100) <= (cfg.GaspChance or 25) then
        info.gaspingUntil = now + (cfg.GaspSeconds or 2.5) * 1000
    else
        info.lastGasp = now
    end
end

local function updateFootStamina(ped, now)
    local cfg = footStaminaConfig()
    if not cfg then return end
    if not DoesEntityExist(ped) or IsPedInAnyVehicle(ped, false) then return end

    local info = footStamina[ped]
    if not info then
        local minS = cfg.SprintMinSeconds or 15
        local maxS = cfg.SprintMaxSeconds or 25
        if maxS < minS then maxS = minS end
        local span = maxS - minS
        local limit = (minS + (span > 0 and math.random() * span or 0)) * 1000
        info = { sprintMs = 0, limit = limit, tired = false, lastGasp = now, gaspingUntil = 0 }
        footStamina[ped] = info
    end

    local stunned = IsPedRagdoll(ped) or IsPedBeingStunned(ped, 0)
    if not info.tired and not stunned then
        info.sprintMs = (info.sprintMs or 0) + LOOP_MS
        if info.sprintMs >= info.limit then
            info.tired = true
            info.lastGasp = now
            ensureTireLoop()
        end
    end

    if info.tired then
        maybeGasp(info, cfg, now)
        applyTiredRates(ped, info, now)
        ensureTireLoop()
    end
end

-- FiveM Project: path distance a runner has covered on foot since they
-- started fleeing (not distance from the officer).
local footTravel = {} -- [ped] = { last = vec3, dist = number }

local function clearFootTravel(ped)
    if ped and footTravel[ped] then
        footTravel[ped] = nil
    end
end

local function updateFootTravel(ped)
    if not DoesEntityExist(ped) or IsPedInAnyVehicle(ped, false) then return 0.0 end
    local pos = GetEntityCoords(ped)
    local info = footTravel[ped]
    if not info then
        footTravel[ped] = { last = pos, dist = 0.0 }
        return 0.0
    end
    local step = #(pos - info.last)
    -- ignore teleports / ownership pops; a ped can't cover this in one tick
    if step > 0.05 and step < 20.0 then
        info.dist = (info.dist or 0.0) + step
    end
    info.last = pos
    return info.dist
end

local function shouldGiveUpOnFoot(ped)
    local limit = Config.FootGiveUpDistance or 200.0
    if not limit or limit <= 0 then return false end
    return updateFootTravel(ped) >= limit
end


---------------------------------------------------------------------------
-- Relationship groups
---------------------------------------------------------------------------
-- Relationships are stored per game client, so every client sets them up.
-- 5 = hate, 4 = dislike, 3 = neutral, 1 = respect, 0 = companion.
local function setupRelationships()
    for key, name in pairs(Config.Groups) do
        AddRelationshipGroup(name)
        groupHashes[key] = GetHashKey(name)
    end
    local PLAYER, COP = GetHashKey('PLAYER'), GetHashKey('COP')
    -- FiveM Project: 2026-11-29 — Families and truck guards added
    local gangs = { groupHashes.ballas, groupHashes.vagos, groupHashes.families }
    local hostile = { groupHashes.robbers, groupHashes.ballas, groupHashes.vagos, groupHashes.families }
    for _, g in ipairs(hostile) do
        if g then
            SetRelationshipBetweenGroups(0, g, g)                                -- friendly with their own crew
            SetRelationshipBetweenGroups(Config.HatePlayers and 5 or 4, g, PLAYER)
            SetRelationshipBetweenGroups(5, g, COP)                              -- hate the game's AI police too
            SetRelationshipBetweenGroups(3, g, groupHashes.passive)
        end
    end
    -- every gang hates every other gang
    for i = 1, #gangs do
        for j = 1, #gangs do
            if i ~= j and gangs[i] and gangs[j] then
                SetRelationshipBetweenGroups(5, gangs[i], gangs[j])
            end
        end
    end
    -- robbers leave the gangs alone (and the other way round)
    for _, g in ipairs(gangs) do
        if g then
            SetRelationshipBetweenGroups(3, groupHashes.robbers, g)
            SetRelationshipBetweenGroups(3, g, groupHashes.robbers)
        end
    end
    -- armored-truck guards: fight the robbers, do not hunt players or cops
    local guards = groupHashes.guards
    if guards then
        SetRelationshipBetweenGroups(0, guards, guards)
        SetRelationshipBetweenGroups(5, guards, groupHashes.robbers)
        SetRelationshipBetweenGroups(5, groupHashes.robbers, guards)
        SetRelationshipBetweenGroups(3, guards, PLAYER)
        SetRelationshipBetweenGroups(1, guards, COP)
        SetRelationshipBetweenGroups(3, guards, groupHashes.passive)
        for _, g in ipairs(gangs) do
            if g then
                SetRelationshipBetweenGroups(3, guards, g)
                SetRelationshipBetweenGroups(3, g, guards)
            end
        end
    end
    -- surrendering suspects never pick fights
    SetRelationshipBetweenGroups(3, groupHashes.passive, PLAYER)
    SetRelationshipBetweenGroups(3, groupHashes.passive, COP)
end

CreateThread(function()
    -- re-apply now and then in case another script resets relationships
    while true do
        setupRelationships()
        Wait(30000)
    end
end)

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function ask(netId, what, eventName, ...)
    local key = netId .. what
    local now = GetGameTimer()
    if requested[key] and now - requested[key] < 3000 then return end
    requested[key] = now
    TriggerServerEvent(eventName, netId, ...)
end

-- FiveM Project: laststand/dead players are resurrected, so IsPedDeadOrDying
-- is often false. qbx_medical sets state.isDead for both laststand and death.
local function isPlayerDowned(player)
    if not player or player == -1 then return false end
    local ped = GetPlayerPed(player)
    if ped == 0 then return false end
    if IsPedDeadOrDying(ped, true) or IsEntityDead(ped) then return true end
    local ok, st = pcall(function()
        return Player(GetPlayerServerId(player)).state
    end)
    if not ok or not st then return false end
    if st.isDead == true then return true end
    local ds = st['qbx_medical:deathState']
    return ds == 2 or ds == 3
end

-- Nearest player ped to `ped`. If copsOnly, only on-duty police count.
local function nearestPlayerPed(ped, copsOnly, maxDist)
    local pos = GetEntityCoords(ped)
    local best, bestDist = nil, maxDist or 9999.0
    if copsOnly then
        for _, serverId in ipairs(GlobalState.fpAiCops or {}) do
            local player = GetPlayerFromServerId(serverId)
            if player ~= -1 then
                local p = GetPlayerPed(player)
                if p ~= 0 and not isPlayerDowned(player) then
                    local d = #(GetEntityCoords(p) - pos)
                    if d < bestDist then best, bestDist = p, d end
                end
            end
        end
    else
        for _, player in ipairs(GetActivePlayers()) do
            local p = GetPlayerPed(player)
            if p ~= 0 and not isPlayerDowned(player) then
                local d = #(GetEntityCoords(p) - pos)
                if d < bestDist then best, bestDist = p, d end
            end
        end
    end
    return best, bestDist
end

local function playLoopAnim(ped, dict, clip, flag)
    lib.requestAnimDict(dict)
    TaskPlayAnim(ped, dict, clip, 8.0, -8.0, -1, flag, 0.0, false, false, false)
    RemoveAnimDict(dict)
end

local function getVehicle(st)
    if not st.vehicle then return 0 end
    if not NetworkDoesEntityExistWithNetworkId(st.vehicle) then return 0 end
    return NetToVeh(st.vehicle)
end

-- FiveM Project: a taser must never kill scripted suspects. GTA's stun gun
-- can be lethal on NPCs via headshots (critical hits stay on for NPCs) and
-- sprint-ragdoll falls. Players are not changed. Health is kept above the
-- server's DeadHealth threshold (100).
local STUN_GUNS = {
    [GetHashKey('WEAPON_STUNGUN')] = true,
    [GetHashKey('WEAPON_STUNGUN_MP')] = true,
}
local TASER_GUARD_MS = 5000
local TASER_MIN_HEALTH = 150
local taserGuardUntil = {} -- [ped] = GetGameTimer() until when we keep them alive
local taserGuarding = {}   -- [ped] = true while a short guard thread is running

local function isStunGunHash(hash)
    return hash and STUN_GUNS[hash] == true
end

local function damageEventIsStun(data)
    if not data then return false end
    for i = 1, #data do
        if STUN_GUNS[data[i]] then return true end
    end
    return false
end

local function hardenPedAgainstTaser(ped)
    SetPedSuffersCriticalHits(ped, false)
    SetPedDiesWhenInjured(ped, false)
    SetPedConfigFlag(ped, 33, false) -- DieWhenRagdoll
end

local function keepAliveFromTaser(ped)
    if not DoesEntityExist(ped) or IsPedAPlayer(ped) then return end
    hardenPedAgainstTaser(ped)
    local maxh = GetEntityMaxHealth(ped)
    if maxh < 200 then
        SetEntityMaxHealth(ped, 200)
        maxh = 200
    end
    local down = IsPedFatallyInjured(ped) or IsEntityDead(ped) or IsPedDeadOrDying(ped, true)
        or GetEntityHealth(ped) <= 100
    if down then
        local inVeh = IsPedInAnyVehicle(ped, false)
        ResurrectPed(ped)
        ClearPedBloodDamage(ped)
        SetEntityHealth(ped, math.min(maxh, TASER_MIN_HEALTH))
        -- Keep the stun look: ragdoll on foot after a lethal dart / fall
        if not inVeh then
            SetPedCanRagdoll(ped, true)
            SetPedToRagdoll(ped, 4000, 4000, 0, false, false, false)
        end
    elseif GetEntityHealth(ped) < TASER_MIN_HEALTH then
        SetEntityHealth(ped, math.min(maxh, TASER_MIN_HEALTH))
    end
end

local function startTaserGuard(ped)
    local now = GetGameTimer()
    if (taserGuardUntil[ped] or 0) < now then
        taserGuardUntil[ped] = now + TASER_GUARD_MS
    end
    if taserGuarding[ped] then return end
    taserGuarding[ped] = true
    CreateThread(function()
        while DoesEntityExist(ped) and GetGameTimer() < (taserGuardUntil[ped] or 0) do
            keepAliveFromTaser(ped)
            Wait(0)
        end
        taserGuarding[ped] = nil
        if DoesEntityExist(ped) then
            ClearPedLastWeaponDamage(ped)
        end
    end)
end

local function isTaserProtected(ped)
    if (taserGuardUntil[ped] or 0) > GetGameTimer() then return true end
    if IsPedBeingStunned(ped, 0) then return true end
    if IsPedDeadOrDying(ped, true) or IsEntityDead(ped) or IsPedFatallyInjured(ped) then
        if isStunGunHash(GetPedCauseOfDeath(ped)) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- One-time setup each time this client becomes the owner
---------------------------------------------------------------------------
local function baseSetup(ped, st)
    SetEntityAsMissionEntity(ped, true, true)
    SetPedRelationshipGroupHash(ped, groupHashes[st.group] or groupHashes.robbers)

    -- health and armour only once per ped (the server remembers via `init`),
    -- otherwise every ownership change would heal them
    if not st.init then
        SetEntityMaxHealth(ped, st.health or 200)
        SetEntityHealth(ped, st.health or 200)
        SetPedArmour(ped, st.armour or 0)
        ask(PedToNet(ped), 'init', 'fp_aicrime:server:pedReady', 'init')
    end

    -- weapon (only if missing; weapons aren't always kept on ownership change)
    if st.weapon and st.behaviour ~= 'surrender' and st.behaviour ~= 'arrested' then
        local hash = GetHashKey(st.weapon)
        if not HasPedGotWeapon(ped, hash, false) then
            GiveWeaponToPed(ped, hash, 500, false, false)
        end
    end

    SetPedAccuracy(ped, st.accuracy or 30)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedCombatAbility(ped, 2)          -- professional
    SetPedCombatRange(ped, 2)            -- medium/far
    SetPedCombatMovement(ped, 2)         -- will advance
    SetPedCombatAttributes(ped, 0, true) -- can use cover
    SetPedCombatAttributes(ped, 1, true) -- can use vehicles
    SetPedCombatAttributes(ped, 2, true) -- can shoot from vehicles (drive-bys)
    SetPedCombatAttributes(ped, 5, true) -- will fight armed peds even when unarmed
    SetPedCombatAttributes(ped, 3, st.role ~= 'passenger') -- passengers stay in the car and shoot
    SetPedKeepTask(ped, true)
    SetPedCanRagdollFromPlayerImpact(ped, true)
    -- FiveM Project: taser must never kill these NPCs
    hardenPedAgainstTaser(ped)
end

---------------------------------------------------------------------------
-- Behaviours
---------------------------------------------------------------------------
-- st.behaviour: fight | flee | surrender | driver | arrested
-- st.phase:     idle (police not here yet) | alerted (police arrived)

local Behaviours = {}

function Behaviours.fight(ped, st)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 46, true) -- always fight, never flee
    SetBlockingOfNonTemporaryEvents(ped, false)

    if st.phase == 'idle' then
        if st.kind == 'gang' then
            -- gang members fight the other gang before police even show up
            TaskCombatHatedTargetsAroundPed(ped, 80.0, 0)
        elseif st.kind == 'mug' then
            -- FiveM Project: 2026-11-29 — hold the victim at gunpoint until someone intervenes
            if st.focus and NetworkDoesEntityExistWithNetworkId(st.focus) then
                local focus = NetToPed(st.focus)
                if focus ~= 0 then
                    TaskAimGunAtEntity(ped, focus, -1, true)
                    return
                end
            end
            TaskGuardCurrentPosition(ped, 6.0, 6.0, true)
        elseif not IsPedInAnyVehicle(ped, false) then
            -- stand watch; they'll still react to anyone they hate
            TaskGuardCurrentPosition(ped, 8.0, 8.0, true)
        end
        return
    end

    -- alerted: go after the nearest officer, otherwise anyone they hate
    local cop = nearestPlayerPed(ped, true, 200.0)
    if cop then
        TaskCombatPed(ped, cop, 0, 16)
    else
        TaskCombatHatedTargetsAroundPed(ped, 150.0, 0)
    end
end

function Behaviours.flee(ped, st)
    SetPedCombatAttributes(ped, 46, false)
    SetPedFleeAttributes(ped, 0, true)

    if st.phase == 'idle' then
        if st.kind == 'gang' then
            TaskCombatHatedTargetsAroundPed(ped, 60.0, 0) -- trade shots until cops arrive
        elseif st.kind == 'drugs' then
            TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_DRUG_DEALER', 0, true)
        else
            TaskGuardCurrentPosition(ped, 5.0, 5.0, true)
        end
        return
    end

    SetBlockingOfNonTemporaryEvents(ped, true) -- keep running, don't stop to react
    local threat = nearestPlayerPed(ped, true, 300.0) or nearestPlayerPed(ped, false, 300.0)
    if threat then
        TaskSmartFleePed(ped, threat, 600.0, -1, false, false)
    else
        local o = st.origin or GetEntityCoords(ped)
        TaskSmartFleeCoord(ped, o.x, o.y, o.z, 600.0, -1, false, false)
    end
end

function Behaviours.surrender(ped, st)
    SetPedCombatAttributes(ped, 46, false)
    if st.phase == 'idle' then
        -- not caught yet: hang around like a lookout / customer
        if st.kind == 'drugs' then
            TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
        else
            TaskGuardCurrentPosition(ped, 5.0, 5.0, true)
        end
        return
    end
    -- FiveM Project: wait to be aimed at before giving up (see maintain)
    if not aimReady[ped] then
        if not IsPedInAnyVehicle(ped, false) then TaskGuardCurrentPosition(ped, 3.0, 3.0, true) end
        return
    end
    -- police are here: drop the gun, get on the knees, hands on the head
    SetBlockingOfNonTemporaryEvents(ped, true)
    RemoveAllPedWeapons(ped, true)
    if IsPedInAnyVehicle(ped, false) then
        TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 256)
        return -- the kneel anim is applied on the next check once out
    end
    ClearPedTasks(ped)
    playLoopAnim(ped, 'random@arrests@busted', 'idle_a', 1)
end

-- FiveM Project: turn on real collision, engine and tyre damage so officers
-- can PIT these cars the same way they would a player-driven car.
local function enableVehicleDamage(veh)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    SetEntityInvincible(veh, false)
    SetEntityCanBeDamaged(veh, true)
    SetVehicleCanBeVisiblyDamaged(veh, true)
    SetVehicleEngineCanDegrade(veh, true)
    SetVehicleTyresCanBurst(veh, true)
    SetVehicleWheelsCanBreak(veh, true)
    SetVehicleCanBreak(veh, true)
    SetVehicleStrong(veh, false)
    SetVehicleHasStrongAxles(veh, false)
    SetDisableVehiclePetrolTankDamage(veh, false)
end

function Behaviours.driver(ped, st)
    local veh = getVehicle(st)
    if veh == 0 or not DoesEntityExist(veh) then return end
    SetPedCombatAttributes(ped, 46, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    enableVehicleDamage(veh) -- FiveM Project: the car can always be damaged and stopped
    SetVehicleEngineOn(veh, true, true, false)

    local cfg = Config.Types[st.kind] or Config.Types.chase
    local idleSpeed = cfg.idleSpeed or Config.Types.chase.idleSpeed
    local fleeSpeed = cfg.fleeSpeed or Config.Types.chase.fleeSpeed
    local fleeStyle = cfg.fleeDrivingStyle or Config.Types.chase.fleeDrivingStyle
    if st.phase == 'idle' then
        -- bank vans and the truck ambush getaway wait in place
        if st.role == 'getaway' then return end
        if st.driveTo then
            local d = st.driveTo
            TaskVehicleDriveToCoord(ped, veh, d.x, d.y, d.z, idleSpeed, 0, GetEntityModel(veh), 786603, 20.0, 0.0)
            return
        end
        TaskVehicleDriveWander(ped, veh, idleSpeed, 786603) -- normal driving
        return
    end
    -- noticed: floor it, or keep heading for the ambush if we have a destination
    SetDriverAbility(ped, 1.0)
    SetDriverAggressiveness(ped, 1.0)
    if st.driveTo and st.role == 'truck' then
        local d = st.driveTo
        TaskVehicleDriveToCoord(ped, veh, d.x, d.y, d.z, fleeSpeed, 0, GetEntityModel(veh), fleeStyle, 20.0, 0.0)
        return
    end
    TaskVehicleDriveWander(ped, veh, fleeSpeed, fleeStyle)
end

-- FiveM Project: 2026-11-29 — civilian victim of a street mugging
function Behaviours.victim(ped, st)
    SetPedCombatAttributes(ped, 46, false)
    SetPedFleeAttributes(ped, 0, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    RemoveAllPedWeapons(ped, true)
    if IsPedInAnyVehicle(ped, false) then
        TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 256)
        return
    end
    -- hands up the whole time; if the robbery has been interrupted they still cower
    playLoopAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 49)
end

function Behaviours.arrested(ped, st)
    SetBlockingOfNonTemporaryEvents(ped, true)
    RemoveAllPedWeapons(ped, true)
    ClearPedTasksImmediately(ped)
    playLoopAnim(ped, 'mp_arresting', 'idle', 49)
    FreezeEntityPosition(ped, true) -- stays put until transported
end

---------------------------------------------------------------------------
-- Keeping behaviours going (called every loop for owned peds)
---------------------------------------------------------------------------
-- FiveM Project: someone is aiming at this ped, or an on-duty officer has closed in.
-- Used so surrender actually happens when police stop them, without giving up
-- as soon as the call is alerted (cops may still be across town).
local function officerIsStopping(ped)
    local range = Config.GiveUp.AimRange or 40.0
    local approach = Config.GiveUp.ApproachDistance or 10.0
    local pos = GetEntityCoords(ped)
    for _, pl in ipairs(GetActivePlayers()) do
        local pp = GetPlayerPed(pl)
        if pp ~= 0 then
            local dist = #(GetEntityCoords(pp) - pos)
            if dist <= range then
                if IsPlayerFreeAimingAtEntity(pl, ped) or IsPlayerTargettingEntity(pl, ped) then
                    return true
                end
                if IsPlayerFreeAiming(pl) then
                    local ok, ent = GetEntityPlayerIsFreeAimingAt(pl)
                    if ok and ent == ped then return true end
                end
            end
        end
    end
    local _, d = nearestPlayerPed(ped, true, approach)
    if d and d <= approach then return true end
    return false
end

local function maintain(ped, st, now)
    local netId = PedToNet(ped)
    local since = now - (lastTask[ped] or 0)

    -- FiveM Project: only fleeing NPCs on foot use chase stamina
    local fleeingOnFoot = st.behaviour == 'flee' and st.phase == 'alerted' and not IsPedInAnyVehicle(ped, false)
    if not fleeingOnFoot then
        clearFootStamina(ped)
        clearFootTravel(ped)
    end

    if st.behaviour == 'surrender' and st.phase == 'alerted' then
        -- FiveM Project: hold until aimed at, or an officer has reached them, for AimSeconds
        if not aimReady[ped] then
            local aimed = officerIsStopping(ped)
            if aimed then
                aimSince[ped] = aimSince[ped] or now
                aimLast[ped] = now
                if now - aimSince[ped] >= Config.GiveUp.AimSeconds * 1000 then
                    aimReady[ped] = true
                    Behaviours.surrender(ped, st)
                end
            elseif aimSince[ped] and now - (aimLast[ped] or 0) > 1500 then
                aimSince[ped] = nil
            end
            return
        end
        if not IsPedInAnyVehicle(ped, false)
            and not IsEntityPlayingAnim(ped, 'random@arrests@busted', 'idle_a', 3) then
            ClearPedTasks(ped)
            playLoopAnim(ped, 'random@arrests@busted', 'idle_a', 1)
        end
        return
    end

    if st.behaviour == 'arrested' then
        if not IsEntityPlayingAnim(ped, 'mp_arresting', 'idle', 3) then
            playLoopAnim(ped, 'mp_arresting', 'idle', 49)
        end
        return
    end

    if st.behaviour == 'victim' then
        if not IsEntityPlayingAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 3) then
            playLoopAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 49)
        end
        return
    end

    if st.phase ~= 'alerted' then return end

    if st.behaviour == 'driver' then
        -- bail out if the car is wrecked or stuck
        local veh = GetVehiclePedIsIn(ped, false)
        if veh == 0 then
            ask(netId, 'bail', 'fp_aicrime:server:setBehaviour', 'flee')
            return
        end
        local stuck = GetEntitySpeed(veh) < 1.0
        -- FiveM Project: shot-out tyres or a badly damaged engine also stop the chase,
        -- so officers can always end it (spikes, shooting tyres, ramming).
        local burst = 0
        for _, tyre in ipairs({ 0, 1, 4, 5 }) do
            if IsVehicleTyreBurst(veh, tyre, false) then burst = burst + 1 end
        end
        if not IsVehicleDriveable(veh, false) or GetVehicleEngineHealth(veh) < 300.0 or burst >= 2 then
            stuck = true
            bailTimer[ped] = 0 -- bail right away
        end
        if stuck then
            bailTimer[ped] = bailTimer[ped] or now
            if now - bailTimer[ped] > 6000 or bailTimer[ped] == 0 then
                -- roll what the driver does on foot
                local w = (Config.Types[st.kind] and Config.Types[st.kind].bailout) or Config.Types.chase.bailout
                local total = w.fight + w.flee + w.surrender
                local r = math.random(1, math.max(1, total))
                local choice = (r <= w.fight and 'fight') or (r <= w.fight + w.flee and 'flee') or 'surrender'
                if choice == 'surrender' then aimReady[ped] = true end -- FiveM Project
                TaskLeaveVehicle(ped, veh, 4160) -- jump out
                ask(netId, 'bail', 'fp_aicrime:server:setBehaviour', choice)
                bailTimer[ped] = nil
            end
        else
            bailTimer[ped] = nil
        end
        return
    end

    if st.behaviour == 'flee' and not IsPedInAnyVehicle(ped, false) then
        -- a runner who gets caught up with may give up
        if not rolled[ped] then
            local _, d = nearestPlayerPed(ped, false, Config.GiveUp.FleeDistance)
            if d and d <= Config.GiveUp.FleeDistance then
                rolled[ped] = true
                if math.random(1, 100) <= Config.GiveUp.FleeChance then
                    aimReady[ped] = true -- FiveM Project: caught runner, no aim needed
                    ask(netId, 'giveup', 'fp_aicrime:server:setBehaviour', 'surrender')
                    return
                end
            end
        end
        -- keep running if they've stopped (the flee task ended)
        if since > 8000 and GetEntitySpeed(ped) < 0.5 then
            Behaviours.flee(ped, st)
            lastTask[ped] = now
        end
        updateFootStamina(ped, now)
        -- FiveM Project: give up after covering FootGiveUpDistance on foot
        if shouldGiveUpOnFoot(ped) then
            aimReady[ped] = true -- kneel immediately; no extra aim wait
            ask(netId, 'givedist', 'fp_aicrime:server:setBehaviour', 'surrender')
            return
        end
        return
    end

    if st.behaviour == 'fight' then
        -- FiveM Project: drop combat with a downed/dead player so we don't
        -- flood NETWORK_RESPONDED_TO_THREAT_EVENT against an invincible ped.
        for _, player in ipairs(GetActivePlayers()) do
            if isPlayerDowned(player) then
                local tped = GetPlayerPed(player)
                if tped ~= 0 and IsPedInCombat(ped, tped) then
                    ClearPedTasksImmediately(ped)
                    lastTask[ped] = 0
                end
            end
        end

        -- a badly hurt fighter may give up
        if not rolled[ped] and GetEntityHealth(ped) < Config.GiveUp.WoundedHealth and GetPedArmour(ped) <= 0 then
            rolled[ped] = true
            if math.random(1, 100) <= Config.GiveUp.WoundedChance then
                aimReady[ped] = true -- FiveM Project
                ask(netId, 'giveup', 'fp_aicrime:server:setBehaviour', 'surrender')
                return
            end
        end
        -- re-target every few seconds if they've stopped fighting
        if since > 5000 and not IsPedInCombat(ped, 0) then
            Behaviours.fight(ped, st)
            lastTask[ped] = now
        end
    end
end

---------------------------------------------------------------------------
-- Nudging spawned peds/cars onto valid ground
---------------------------------------------------------------------------
-- Config coordinates are hand-picked and may be a little off. The first
-- owner, once the world around the ped has loaded, moves it onto the nearest
-- walkable spot (peds) or the nearest road (cars). Until then it's frozen so
-- it can't fall through the map.
local function settlePed(ped, st)
    if not st.snap or IsPedInAnyVehicle(ped, false) then return true end
    if not HasCollisionLoadedAroundEntity(ped) then
        FreezeEntityPosition(ped, true)
        return false
    end
    local pos = GetEntityCoords(ped)
    local found, safe = GetSafeCoordForPed(pos.x, pos.y, pos.z + 1.0, true, 0)
    if found and #(safe - pos) < 6.0 then
        SetEntityCoordsNoOffset(ped, safe.x, safe.y, safe.z, false, false, false)
    end
    FreezeEntityPosition(ped, false)
    ask(PedToNet(ped), 'snap', 'fp_aicrime:server:pedReady', 'snap')
    return true
end

local frozenSince = {} -- [veh] = time we started holding the car frozen
local function settleVehicle(veh)
    if not HasCollisionLoadedAroundEntity(veh) then
        -- FiveM Project: never hold a car frozen for more than 10 s, otherwise it sits
        -- there unstoppable. After that, carry on and let it drop onto the road.
        frozenSince[veh] = frozenSince[veh] or GetGameTimer()
        if GetGameTimer() - frozenSince[veh] < 10000 then
            FreezeEntityPosition(veh, true)
            return
        end
    end
    frozenSince[veh] = nil
    local pos = GetEntityCoords(veh)
    local found, node, heading = GetClosestVehicleNodeWithHeading(pos.x, pos.y, pos.z, 1, 3.0, 0)
    if found and #(node - pos) < 40.0 then
        SetEntityCoords(veh, node.x, node.y, node.z, false, false, false, false)
        SetEntityHeading(veh, heading)
    end
    SetVehicleOnGroundProperly(veh)
    FreezeEntityPosition(veh, false)
    enableVehicleDamage(veh) -- FiveM Project: damageable as soon as the car is settled
    ask(VehToNet(veh), 'vsnap', 'fp_aicrime:server:vehReady')
end

---------------------------------------------------------------------------
-- Main loop: find the AI peds/cars this client owns and run them
---------------------------------------------------------------------------
-- FiveM Project: a driver that is not really in the seat leaves a car with nobody
-- inside. If the driver ped is near its car but outside it, put it back in the seat
-- and re-apply its orders (the drive task is lost when the ped is not in the car).
local seatTries = {} -- [ped] = how many times we tried to seat it
local lastSeat = {}  -- [ped] = GetGameTimer() of the last try
local function ensureInSeat(ped, st, now)
    if st.behaviour ~= 'driver' or not st.vehicle then return false end
    local veh = getVehicle(st)
    if veh == 0 or not DoesEntityExist(veh) then return false end
    if IsPedInVehicle(ped, veh, false) then
        seatTries[ped] = nil
        return false
    end
    if (seatTries[ped] or 0) >= 5 or now - (lastSeat[ped] or 0) < 2000 then return false end
    if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > 40.0 then return false end
    lastSeat[ped] = now
    seatTries[ped] = (seatTries[ped] or 0) + 1
    enableVehicleDamage(veh) -- FiveM Project: the chase car must always be stoppable
    SetPedIntoVehicle(ped, veh, st.seat or -1)
    applied[ped] = nil -- run the setup and drive orders again next loop
    return true
end

local function handlePed(ped, st, now)
    local netId = PedToNet(ped)

    -- FiveM Project: taser / stun ragdoll must never be reported as a kill
    if isTaserProtected(ped) then
        keepAliveFromTaser(ped)
        if (taserGuardUntil[ped] or 0) <= GetGameTimer() then
            startTaserGuard(ped)
        end
        if not st.civilian and not IsPedInAnyVehicle(ped, false)
            and (st.behaviour == 'flee' or st.behaviour == 'fight' or st.behaviour == 'driver') then
            ask(netId, 'giveup', 'fp_aicrime:server:setBehaviour', 'surrender')
        end
        return
    end

    if IsPedDeadOrDying(ped, true) then
        if not reportedDead[netId] then
            reportedDead[netId] = true
            TriggerServerEvent('fp_aicrime:server:pedDown', netId)
        end
        return
    end

    if not applied[ped] then
        baseSetup(ped, st)
        applied[ped] = 'setup'
    end

    if not settlePed(ped, st) then return end

    -- FiveM Project: keep drivers in their seats (no driverless "ghost" cars)
    if ensureInSeat(ped, st, now) then return end

    local sig = st.behaviour .. ':' .. st.phase
    if applied[ped] ~= sig then
        -- a driver who bailed out (now fight/flee) has to get out of the car
        -- first; passengers stay in to shoot, surrenderers get out themselves
        if st.role == 'driver' or st.role == 'getaway' then
            if st.behaviour ~= 'driver' and st.behaviour ~= 'surrender' and IsPedInAnyVehicle(ped, false) then
                if now - (lastTask[ped] or 0) > 3000 then
                    TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 4160)
                    lastTask[ped] = now
                end
                return
            end
        end
        -- re-run the setup when the role changes (e.g. surrender -> passive group)
        baseSetup(ped, st)
        local fn = Behaviours[st.behaviour]
        if fn then fn(ped, st) end
        applied[ped] = sig
        lastTask[ped] = now
        if Config.Debug then print(('[fp_aicrime] ped %s -> %s'):format(netId, sig)) end
        return
    end

    maintain(ped, st, now)
end

CreateThread(function()
    while true do
        Wait(LOOP_MS)
        local me = PlayerId()
        local now = GetGameTimer()
        local owned = {}

        for _, ped in ipairs(GetGamePool('CPed')) do
            if not IsPedAPlayer(ped) and NetworkGetEntityIsNetworked(ped)
                and NetworkGetEntityOwner(ped) == me then
                local st = Entity(ped).state.fpAi
                if st then
                    owned[ped] = true
                    local ok, err = pcall(handlePed, ped, st, now)
                    if not ok and Config.Debug then print('[fp_aicrime] ' .. tostring(err)) end
                end
            end
        end

        for _, veh in ipairs(GetGamePool('CVehicle')) do
            if NetworkGetEntityIsNetworked(veh) and NetworkGetEntityOwner(veh) == me then
                local st = Entity(veh).state.fpAiVeh
                if st and st.snap then settleVehicle(veh) end
            end
        end

        -- forget peds we no longer own; the new owner takes over from here
        for ped in pairs(applied) do
            if not owned[ped] then
                clearFootStamina(ped)
                clearFootTravel(ped)
                applied[ped], lastTask[ped], rolled[ped], bailTimer[ped] = nil, nil, nil, nil
                seatTries[ped], lastSeat[ped] = nil, nil -- FiveM Project
            end
        end
    end
end)

---------------------------------------------------------------------------
-- Third-eye option: detain a surrendered suspect (on-duty police only)
---------------------------------------------------------------------------
local function isOnDutyCop()
    local job = QBX and QBX.PlayerData and QBX.PlayerData.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

exports.ox_target:addGlobalPed({
    {
        name = 'fp_aicrime_detain',
        icon = 'fas fa-handcuffs',
        label = 'Detain suspect',
        distance = Config.Arrest.Distance,
        canInteract = function(entity)
            if IsPedAPlayer(entity) or IsPedDeadOrDying(entity, true) then return false end
            if not isOnDutyCop() then return false end
            local st = Entity(entity).state.fpAi
            return st ~= nil and st.behaviour == 'surrender'
        end,
        onSelect = function(data)
            local entity = data.entity
            local ok = lib.progressBar({
                duration = Config.Arrest.DurationMs,
                label = 'Detaining suspect...',
                useWhileDead = false,
                canCancel = true,
                disable = { move = true, car = true, combat = true },
                anim = { dict = 'mp_arresting', clip = 'a_uncuff' },
            })
            if ok and DoesEntityExist(entity) then
                TriggerServerEvent('fp_aicrime:server:detain', NetworkGetNetworkIdFromEntity(entity))
            end
        end,
    },
})

---------------------------------------------------------------------------
-- FiveM Project: 2026-11-29 — hostage prompt and carjack warning
-- The player is never frozen or control-locked. They can walk, drive, shoot,
-- press E to resist, or just wait the timeout out.
---------------------------------------------------------------------------
local hostageActive = false

local function hidePrompt()
    lib.hideTextUI()
end

RegisterNetEvent('fp_aicrime:client:hostage', function(incId, timeout)
    if hostageActive then return end
    hostageActive = true
    timeout = tonumber(timeout) or 8
    local deadline = GetGameTimer() + (timeout * 1000)
    local startPos = GetEntityCoords(PlayerPedId())
    lib.notify({ title = 'Held at gunpoint', description = 'Press E to resist, or walk away. You can still move.', type = 'error', duration = 5000 })
    CreateThread(function()
        while hostageActive do
            local left = math.max(0, math.ceil((deadline - GetGameTimer()) / 1000))
            lib.showTextUI(('Held at gunpoint  [E] Resist    walks off in %ds'):format(left), { position = 'top-center' })
            -- never freeze, never disable controls
            if IsControlJustReleased(0, 38) then -- E
                hostageActive = false
                hidePrompt()
                lib.notify({ description = 'You broke free.', type = 'success' })
                TriggerServerEvent('fp_aicrime:server:hostageResult', incId, 'resist')
                return
            end
            local pos = GetEntityCoords(PlayerPedId())
            if #(pos - startPos) > 12.0 then
                hostageActive = false
                hidePrompt()
                lib.notify({ description = 'You got clear of the gunpoint.', type = 'inform' })
                TriggerServerEvent('fp_aicrime:server:hostageResult', incId, 'ran')
                return
            end
            if GetGameTimer() >= deadline then
                hostageActive = false
                hidePrompt()
                lib.notify({ description = 'You slipped away from the gunpoint.', type = 'inform' })
                TriggerServerEvent('fp_aicrime:server:hostageResult', incId, 'timeout')
                return
            end
            Wait(0)
        end
        hidePrompt()
    end)
end)

RegisterNetEvent('fp_aicrime:client:carjackThreat', function(timeout)
    timeout = tonumber(timeout) or 10
    lib.notify({
        title = 'Carjacking',
        description = 'A carjacker is after your car — fight or drive away. Your car will not be taken from you.',
        type = 'error',
        duration = math.max(4000, timeout * 1000),
    })
    lib.showTextUI('Carjacker!  Fight or drive away — your car stays yours', { position = 'top-center' })
    CreateThread(function()
        local deadline = GetGameTimer() + (timeout * 1000)
        while GetGameTimer() < deadline do
            -- if they already sped off, drop the prompt early
            local ped = PlayerPedId()
            local veh = GetVehiclePedIsIn(ped, false)
            if veh ~= 0 and GetEntitySpeed(veh) > 20.0 then break end
            Wait(200)
        end
        hidePrompt()
    end)
end)

---------------------------------------------------------------------------
-- FiveM Project: 2026-11-29 — loot an ambushed Stockade
---------------------------------------------------------------------------
exports.ox_target:addGlobalVehicle({
    {
        name = 'fp_aicrime_loot_truck',
        icon = 'fas fa-sack-dollar',
        label = 'Take the cash bags',
        distance = 3.0,
        canInteract = function(entity)
            if entity == 0 or not DoesEntityExist(entity) then return false end
            local st = Entity(entity).state.fpAiLoot
            return st ~= nil and st.open == true
        end,
        onSelect = function(data)
            local entity = data and (data.entity or data) or nil
            if type(entity) == 'table' then entity = entity.entity end
            if not entity or entity == 0 then return end
            local loot = Config.Types.truck and Config.Types.truck.loot or { durationMs = 6000 }
            local ok = lib.progressCircle({
                duration = loot.durationMs or 6000,
                label = 'Grabbing cash bags...',
                position = 'bottom',
                useWhileDead = false,
                canCancel = true,
                disable = { car = true, combat = true },
            })
            if ok then
                TriggerServerEvent('fp_aicrime:server:lootTruck', VehToNet(entity))
            end
        end,
    },
})

---------------------------------------------------------------------------
-- FiveM Project: 2026-12-04 — police raid: planning menu and stash search
-- Only on-duty officers see the "Search stash" third-eye option, and only
-- after the server says the hideout is clear. The server checks everything again.
---------------------------------------------------------------------------
local raidStashes = {}      -- [id] = { zone = ox_target zone id, blip = blip handle }
local raidSearching = false

local function removeRaidStash(id)
    local entry = raidStashes[id]
    if not entry then return end
    raidStashes[id] = nil
    pcall(function() exports.ox_target:removeZone(entry.zone) end)
    if entry.blip and DoesBlipExist(entry.blip) then RemoveBlip(entry.blip) end
end

local function addRaidStash(data)
    if not data or not data.id or not data.coords or raidStashes[data.id] then return end
    local id = data.id
    local pos = vec3(data.coords.x, data.coords.y, data.coords.z)
    local zone = exports.ox_target:addSphereZone({
        coords = pos,
        radius = 1.8,
        debug = Config.Debug,
        options = {
            {
                name = 'fp_aicrime_raid_stash_' .. id,
                icon = 'fas fa-box-open',
                label = 'Search stash',
                distance = 2.5,
                canInteract = function()
                    return raidStashes[id] ~= nil and not raidSearching and isOnDutyCop()
                end,
                onSelect = function()
                    if raidSearching then return end
                    raidSearching = true
                    local ok = lib.progressBar({
                        duration = (Config.Raid and Config.Raid.SearchMs) or 8000,
                        label = 'Searching the stash...',
                        useWhileDead = false,
                        canCancel = true,
                        disable = { move = true, car = true, combat = true },
                        anim = { dict = 'amb@prop_human_bum_bin@base', clip = 'base' },
                    })
                    raidSearching = false
                    if ok then TriggerServerEvent('fp_aicrime:server:raidSearch', id) end
                end,
            },
        },
    })
    local blip = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(blip, 478)
    SetBlipColour(blip, 3)
    SetBlipScale(blip, 0.8)
    SetBlipAsShortRange(blip, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName((data.label or 'Raid') .. ' stash')
    EndTextCommandSetBlipName(blip)
    raidStashes[id] = { zone = zone, blip = blip }
end

RegisterNetEvent('fp_aicrime:client:raidStash', function(data)
    if isOnDutyCop() then addRaidStash(data) end
end)

RegisterNetEvent('fp_aicrime:client:raidStashEnd', function(id)
    removeRaidStash(id)
end)

-- Catch up on stashes opened before this officer went on duty, and drop ones that are gone.
CreateThread(function()
    Wait(5000)
    while true do
        if isOnDutyCop() then
            local ok, list = pcall(lib.callback.await, 'fp_aicrime:server:raidStashes', false)
            if ok and type(list) == 'table' then
                local live = {}
                for _, data in ipairs(list) do
                    live[data.id] = true
                    addRaidStash(data)
                end
                for id in pairs(raidStashes) do
                    if not live[id] then removeRaidStash(id) end
                end
            end
        else
            for id in pairs(raidStashes) do removeRaidStash(id) end
        end
        Wait(20000)
    end
end)

-- Planning menu (opened by the `raid` command with no hideout name)
RegisterNetEvent('fp_aicrime:client:raidMenu', function(list)
    local options = {}
    for _, h in ipairs(list or {}) do
        local waiting = (h.waitMinutes or 0) > 0
        options[#options + 1] = {
            title = h.label,
            description = waiting and ('On cooldown: about %d min'):format(h.waitMinutes) or (h.street or ''),
            icon = 'fas fa-shield-halved',
            disabled = waiting,
            onSelect = function()
                TriggerServerEvent('fp_aicrime:server:raidStart', h.key)
            end,
        }
    end
    lib.registerContext({ id = 'fp_aicrime_raid_menu', title = 'Plan a raid', options = options })
    lib.showContext('fp_aicrime_raid_menu')
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for id in pairs(raidStashes) do removeRaidStash(id) end
end)

---------------------------------------------------------------------------
-- Admin helpers
---------------------------------------------------------------------------
RegisterNetEvent('fp_aicrime:client:waypoint', function(coords)
    if coords then SetNewWaypoint(coords.x, coords.y) end
end)

RegisterNetEvent('fp_aicrime:client:coords', function()
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    local text = ('vec4(%.2f, %.2f, %.2f, %.1f)'):format(c.x, c.y, c.z, GetEntityHeading(ped))
    print('[fp_aicrime] ' .. text)
    lib.setClipboard(text)
    exports.qbx_core:Notify('Copied to clipboard: ' .. text, 'inform')
end)

-- FiveM Project: tell ambient and AI peds to ignore a downed player.
-- Laststand peds are alive (and death makes them invincible), so without
-- this, hated criminals keep generating NETWORK_RESPONDED_TO_THREAT_EVENT
-- until the client's netGameEvent pool overflows and the game crashes.
local ignoredPlayers = {}

local function setPlayerIgnored(player, on)
    if not player or player == -1 then return end
    if ignoredPlayers[player] == on then return end
    SetEveryoneIgnorePlayer(player, on)
    SetPoliceIgnorePlayer(player, on)
    ignoredPlayers[player] = on
end

AddStateBagChangeHandler('isDead', nil, function(bagName, _, value)
    local serverId = tonumber(string.match(bagName, 'player:(%d+)'))
    if not serverId then return end
    setPlayerIgnored(GetPlayerFromServerId(serverId), value == true)
end)

CreateThread(function()
    while true do
        for _, player in ipairs(GetActivePlayers()) do
            setPlayerIgnored(player, isPlayerDowned(player))
        end
        Wait(1000)
    end
end)


-- FiveM Project: catch stun-gun damage immediately (the 500 ms loop is too
-- slow to stop a headshot or ragdoll fall from reaching 0 health).
AddEventHandler('gameEventTriggered', function(event, data)
    if event ~= 'CEventNetworkEntityDamage' then return end
    local victim = data and data[1]
    if not victim or victim == 0 or not DoesEntityExist(victim) then return end
    if not IsEntityAPed(victim) or IsPedAPlayer(victim) then return end
    if NetworkGetEntityOwner(victim) ~= PlayerId() then return end
    local st = Entity(victim).state.fpAi
    if not st then return end
    if not damageEventIsStun(data) then return end
    keepAliveFromTaser(victim)
    startTaserGuard(victim)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    hostageActive = false
    lib.hideTextUI()
    exports.ox_target:removeGlobalPed('fp_aicrime_detain')
    pcall(function()
        exports.ox_target:removeGlobalVehicle('fp_aicrime_loot_truck')
    end)
end)

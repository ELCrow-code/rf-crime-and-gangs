-- FiveM Project: fp_pickpocket client. ox_target on ambient NPCs + native-drawn timing bar (no NUI).
local busy = false

local function notify(desc, typ)
    lib.notify({ title = 'Pickpocket', description = desc, type = typ or 'inform' })
end

local function drawTxt(x, y, text, scale)
    SetTextFont(4); SetTextScale(0.0, scale or 0.4); SetTextColour(255, 255, 255, 230)
    SetTextOutline(); SetTextCentre(true)
    BeginTextCommandDisplayText('STRING'); AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x, y)
end

-- Returns true if Space was pressed with the marker inside the green zone, false on miss/timeout, nil if aborted.
local function runMinigame(ped)
    local cfg = Config.Minigame
    local zw = cfg.ZoneWidth[1] + math.random() * (cfg.ZoneWidth[2] - cfg.ZoneWidth[1])
    local pedFwd = GetEntityForwardVector(ped)
    local toPlayer = GetEntityCoords(cache.ped) - GetEntityCoords(ped)
    local len = #toPlayer
    if len > 0.01 and (pedFwd.x * toPlayer.x + pedFwd.y * toPlayer.y) / len > 0.3 then
        zw = math.max(0.05, zw - cfg.FacingPenalty)
    end
    local zs = 0.1 + math.random() * (0.8 - zw)
    local speed = cfg.SweepsPerSecond[1] + math.random() * (cfg.SweepsPerSecond[2] - cfg.SweepsPerSecond[1])
    local start = GetGameTimer()
    local bx, by, bw, bh = 0.5, 0.82, 0.28, 0.03

    while true do
        Wait(0)
        local t = GetGameTimer() - start
        if t >= cfg.TimeLimit then return false end
        local ph = (t / 1000.0 * speed) % 2.0
        local pos = ph <= 1.0 and ph or (2.0 - ph)

        DisableControlAction(0, 22, true)  -- Space (jump)
        DisableControlAction(0, 24, true); DisableControlAction(0, 25, true)
        DisableControlAction(0, 140, true); DisableControlAction(0, 141, true); DisableControlAction(0, 142, true)

        DrawRect(bx, by, bw + 0.006, bh + 0.01, 0, 0, 0, 200)
        DrawRect(bx, by, bw, bh, 40, 40, 40, 220)
        DrawRect(bx - bw / 2 + (zs + zw / 2) * bw, by, zw * bw, bh, 60, 200, 80, 230)
        DrawRect(bx - bw / 2 + pos * bw, by, 0.004, bh + 0.016, 255, 255, 255, 255)
        local left = 1.0 - t / cfg.TimeLimit
        DrawRect(bx - bw / 2 + left * bw / 2, by + 0.03, left * bw, 0.004, 230, 190, 60, 220)
        drawTxt(bx, by - 0.055, 'Pickpocket: press SPACE in the green zone  (Backspace to abort)')

        if IsDisabledControlJustPressed(0, 22) then
            return pos >= zs and pos <= zs + zw
        end
        if IsControlJustPressed(0, 177) then return nil end
        if IsPedDeadOrDying(cache.ped, true) or not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true)
            or #(GetEntityCoords(cache.ped) - GetEntityCoords(ped)) > 3.5 then
            return nil
        end
    end
end

local function react(ped, kind, alert)
    if DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) then
        NetworkRequestControlOfEntity(ped)
        SetBlockingOfNonTemporaryEvents(ped, false)
        ClearPedTasks(ped)
        if kind == 'fight' then
            SetPedCombatAttributes(ped, 46, true)
            SetPedFleeAttributes(ped, 0, false)
            TaskCombatPed(ped, cache.ped, 0, 16)
        else
            TaskSmartFleePed(ped, cache.ped, 60.0, 20000, false, false)
        end
    end
    if alert then
        local c = GetEntityCoords(cache.ped)
        pcall(function()
            exports['ps-dispatch']:CustomAlert({
                coords = c,
                message = 'Pickpocketing reported',
                dispatchCode = '10-31',
                description = 'Caller reports someone tried to steal from them',
                radius = Config.DispatchRadius,
                sprite = 486, color = 1, scale = 1.0, length = 3,
            })
        end)
    end
end

local function start(entity)
    if busy then return end
    busy = true
    local netId = NetworkGetEntityIsNetworked(entity) and NetworkGetNetworkIdFromEntity(entity) or nil
    if not netId then busy = false return notify('You cannot pickpocket this person.', 'error') end

    local res = lib.callback.await('fp_pickpocket:begin', false, netId)
    if not res or not res.ok then
        busy = false
        return notify(res and res.msg or 'Not now.', 'error')
    end

    TaskTurnPedToFaceEntity(cache.ped, entity, 500)
    local result = runMinigame(entity)
    if result == nil then
        lib.callback.await('fp_pickpocket:finish', false, false)
        busy = false
        return notify('You backed off.', 'inform')
    end

    if result then
        lib.requestAnimDict('mp_common')
        TaskPlayAnim(cache.ped, 'mp_common', 'givetake1_a', 8.0, -8.0, 1200, 48, 0, false, false, false)
    end
    local out = lib.callback.await('fp_pickpocket:finish', false, result) or {}
    if result and out.reaction == 'none' then
        notify(out.msg or 'Got it.', 'success')
    else
        notify(out.msg or 'You missed.', 'error')
        if out.reaction and out.reaction ~= 'none' then react(entity, out.reaction, out.alert) end
    end
    busy = false
end

local function canPickpocket(entity)
    if busy or entity == cache.ped then return false end
    if IsPedAPlayer(entity) or IsPedDeadOrDying(entity, true) or IsPedInAnyVehicle(entity, false) then return false end
    if not IsPedHuman(entity) or IsPedFleeing(entity) or IsPedInCombat(entity, 0) then return false end
    if IsPedInAnyVehicle(cache.ped, false) then return false end
    if Entity(entity).state.fpPickpocketed then return false end
    return true
end

CreateThread(function()
    exports.ox_target:addGlobalPed({
        {
            name = 'fp_pickpocket',
            icon = 'fas fa-hand-holding-dollar',
            label = 'Pickpocket',
            distance = Config.TargetDistance,
            canInteract = function(entity) return canPickpocket(entity) end,
            onSelect = function(data) start(data.entity) end,
        },
    })
end)
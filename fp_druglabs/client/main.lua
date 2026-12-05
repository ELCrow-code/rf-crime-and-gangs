--[[
    fp_druglabs - client side  (FiveM Project: drugs)
    ==================================================
    Lab doors (Left Alt > Enter / Leave), the work stations, the skill check
    and progress bar. The server checks everything and hands out the items.
]]

local busy = false
local blips = {}

local function notify(text, kind)
    exports.qbx_core:Notify(text, kind or 'inform')
end

---------------------------------------------------------------------------
-- Doors: fade out, move, wait for the interior to load, fade in
---------------------------------------------------------------------------
local function teleport(dest)
    if busy then return end
    if cache.vehicle then notify('Get out of the vehicle first.', 'error') return end
    busy = true
    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(10) end

    local ped = cache.ped
    FreezeEntityPosition(ped, true)
    RequestCollisionAtCoord(dest.x, dest.y, dest.z)
    SetEntityCoordsNoOffset(ped, dest.x, dest.y, dest.z, false, false, false)
    SetEntityHeading(ped, dest.w or 0.0)
    local timeout = GetGameTimer() + 5000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do
        RequestCollisionAtCoord(dest.x, dest.y, dest.z)
        Wait(50)
    end
    FreezeEntityPosition(ped, false)

    Wait(250)
    DoScreenFadeIn(500)
    busy = false
end

for labId, lab in pairs(Config.Labs) do
    exports.ox_target:addSphereZone({
        coords = vec3(lab.outside.x, lab.outside.y, lab.outside.z),
        radius = 1.2,
        debug = Config.Debug,
        options = {
            {
                name = 'fp_druglabs_enter_' .. labId,
                icon = 'fa-solid fa-door-open',
                label = 'Enter',
                distance = 2.0,
                onSelect = function() teleport(lab.inside) end,
            },
        },
    })
    exports.ox_target:addSphereZone({
        coords = vec3(lab.inside.x, lab.inside.y, lab.inside.z),
        radius = 1.2,
        debug = Config.Debug,
        options = {
            {
                name = 'fp_druglabs_leave_' .. labId,
                icon = 'fa-solid fa-door-closed',
                label = 'Leave ' .. lab.label,
                distance = 2.0,
                onSelect = function() teleport(lab.outside) end,
            },
        },
    })

    if Config.ShowBlips and lab.blip then
        local blip = AddBlipForCoord(lab.outside.x, lab.outside.y, lab.outside.z)
        SetBlipSprite(blip, lab.blip.sprite)
        SetBlipColour(blip, lab.blip.colour)
        SetBlipScale(blip, 0.7)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(lab.label)
        EndTextCommandSetBlipName(blip)
        blips[#blips + 1] = blip
    end
end

---------------------------------------------------------------------------
-- Work stations
---------------------------------------------------------------------------
local function doStation(st)
    if busy then return end
    busy = true

    local start = lib.callback.await('fp_druglabs:server:begin', false, st.id)
    if not start or not start.ok then
        notify(start and start.msg or 'Not now.', 'error')
        busy = false
        return
    end

    -- Skill check first (if this step has one)
    if start.skill then
        local passed = lib.skillCheck(start.skill, { 'e' })
        if not passed then
            local result = lib.callback.await('fp_druglabs:server:finish', false, st.id, false)
            if result and result.damage and result.damage > 0 then
                local ped = cache.ped
                SetEntityHealth(ped, math.max(101, GetEntityHealth(ped) - result.damage))
            end
            notify(result and result.msg or 'You messed it up.', 'error')
            busy = false
            return
        end
    end

    -- Cancel the progress bar if the player walks off or dies
    local startPos = GetEntityCoords(cache.ped)
    local watching = true
    CreateThread(function()
        while watching do
            if #(GetEntityCoords(cache.ped) - startPos) > 2.0 or IsEntityDead(cache.ped) then
                lib.cancelProgress()
                break
            end
            Wait(250)
        end
    end)

    local done = lib.progressBar({
        duration = start.duration * 1000,
        label = st.label .. '...',
        useWhileDead = false,
        canCancel = true,
        disable = { move = true, car = true, combat = true },
        anim = st.anim,
    })
    watching = false
    ClearPedTasks(cache.ped)

    if done then
        local result = lib.callback.await('fp_druglabs:server:finish', false, st.id, true)
        notify(result and result.msg or 'Something went wrong.', result and result.ok and 'success' or 'error')
    else
        TriggerServerEvent('fp_druglabs:server:cancel')
        notify('You stopped.', 'error')
    end
    busy = false
end

CreateThread(function()
    while GetResourceState('ox_inventory') ~= 'started' do Wait(500) end
    for _, st in ipairs(Config.Stations) do
        exports.ox_target:addSphereZone({
            coords = st.coords,
            radius = 1.0,
            debug = Config.Debug,
            options = {
                {
                    name = 'fp_druglabs_' .. st.id,
                    icon = st.icon or 'fa-solid fa-flask',
                    label = st.label,
                    distance = 2.0,
                    onSelect = function() doStation(st) end,
                },
            },
        })
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, blip in ipairs(blips) do RemoveBlip(blip) end
    if busy then DoScreenFadeIn(0) FreezeEntityPosition(cache.ped, false) end
end)

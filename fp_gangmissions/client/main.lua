-- FiveM Project: /rings server-wide toggle
local function fpRingsOn()
    return GlobalState.fpRings ~= false
end

-- FiveM Project: gang missions (client)
local current = nil
local blip = nil
local pointBlip = nil
local holding = false

local function notify(msg, typ)
    lib.notify({ description = msg, type = typ or 'inform' })
end

local function inGang()
    local gang = QBX and QBX.PlayerData and QBX.PlayerData.gang
    return gang and gang.name and gang.name ~= 'none'
end

local function clearBlips()
    if blip and DoesBlipExist(blip) then RemoveBlip(blip) end
    if pointBlip and DoesBlipExist(pointBlip) then RemoveBlip(pointBlip) end
    blip, pointBlip = nil, nil
end

local function setWaypoint(coords, label, sprite, colour)
    clearBlips()
    blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(blip, sprite or 1)
    SetBlipColour(blip, colour or 1)
    SetBlipScale(blip, 0.9)
    SetBlipRoute(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label or 'Mission')
    EndTextCommandSetBlipName(blip)
    pointBlip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(pointBlip, sprite or 1)
    SetBlipColour(pointBlip, colour or 1)
    SetBlipScale(pointBlip, 0.85)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label or 'Mission')
    EndTextCommandSetBlipName(pointBlip)
end

local function fail(reason)
    if not current then return end
    current = nil
    holding = false
    clearBlips()
    lib.hideTextUI()
    TriggerServerEvent('fp_gangmissions:server:fail', reason)
end

local function endMission()
    current = nil
    holding = false
    clearBlips()
    lib.hideTextUI()
end

RegisterNetEvent('fp_gangmissions:client:start', function(data)
    current = data
    holding = false
    if data.kind == 'delivery' then
        setWaypoint(data.pickup, 'Package pickup', 478, 5)
        notify('Pick up the package. Check your map.', 'inform')
    elseif data.kind == 'turf' then
        setWaypoint(data.spot.coords, data.spot.label or 'Turf', 310, 1)
        notify('Go hold the turf. Check your map.', 'inform')
    elseif data.kind == 'steal' then
        setWaypoint(data.spawn, 'Target van', 225, 1)
        notify('Steal the van and take it to the garage. Check your map.', 'inform')
    end
end)

RegisterNetEvent('fp_gangmissions:client:end', function(reason)
    if reason == 'success' then
        endMission()
        return
    end
    -- Server already notified on fail; just clean up
    endMission()
end)

-- Hangout targets
CreateThread(function()
    for i, spot in ipairs(Config.BossSpots) do
        exports.ox_target:addSphereZone({
            coords = vec3(spot.coords.x, spot.coords.y, spot.coords.z),
            radius = 1.6,
            debug = Config.Debug,
            options = {
                {
                    name = 'fp_gangmissions_start_' .. i,
                    label = 'Start gang mission',
                    icon = 'fas fa-skull',
                    distance = 2.0,
                    canInteract = function()
                        if current then return false end
                        if not inGang() then return false end
                        -- Any gang member can start here; built-in hangouts are just convenient spots
                        return true
                    end,
                    onSelect = function()
                        local ok, result = lib.callback.await('fp_gangmissions:server:start', false, 'random')
                        if not ok then
                            notify(result or 'Could not start a mission.', 'error')
                        end
                    end,
                },
            },
        })
    end
end)

-- Mission loop
CreateThread(function()
    while true do
        local sleep = 1000
        local m = current
        if m then
            local ped = PlayerPedId()
            -- Fail on death (client is faster than the server poll)
            if IsEntityDead(ped) or IsPedDeadOrDying(ped, true) then
                fail('You died. Mission failed.')
                sleep = 500
            elseif m.kind == 'delivery' then
                local target = (m.stage == 'drop') and m.drop or m.pickup
                local dist = #(GetEntityCoords(ped) - vec3(target.x, target.y, target.z))
                if dist < 30.0 then
                    sleep = 0
                    if fpRingsOn() then DrawMarker(1, target.x, target.y, target.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0, 2.0, 1.0, 255, 180, 40, 140, false, false, 2, false, nil, nil, false) end
                    if dist < 2.5 then
                        if m.stage ~= 'drop' then
                            lib.showTextUI('[E] Pick up package')
                            if IsControlJustReleased(0, 38) then
                                if lib.progressBar({
                                    duration = 3000,
                                    label = 'Picking up the package...',
                                    useWhileDead = false,
                                    canCancel = true,
                                    disable = { move = true, car = true, combat = true },
                                    anim = { dict = 'pickup_object', clip = 'pickup_low' },
                                }) then
                                    local ok, err = lib.callback.await('fp_gangmissions:server:pickedUp', false)
                                    if ok then
                                        m.stage = 'drop'
                                        setWaypoint(m.drop, 'Package drop', 478, 2)
                                        notify('Take the package to the drop-off.', 'success')
                                    else
                                        notify(err or 'Could not pick that up.', 'error')
                                    end
                                end
                            end
                        else
                            lib.showTextUI('[E] Drop off package')
                            if IsControlJustReleased(0, 38) then
                                if lib.progressBar({
                                    duration = 3000,
                                    label = 'Dropping off the package...',
                                    useWhileDead = false,
                                    canCancel = true,
                                    disable = { move = true, car = true, combat = true },
                                    anim = { dict = 'pickup_object', clip = 'pickup_low' },
                                }) then
                                    local ok, amount = lib.callback.await('fp_gangmissions:server:deliver', false)
                                    if ok then
                                        notify(('Delivery done. You were paid $%s.'):format(tostring(amount)), 'success')
                                        endMission()
                                    else
                                        notify(amount or 'Could not drop that off.', 'error')
                                    end
                                end
                            end
                        end
                    else
                        lib.hideTextUI()
                    end
                else
                    lib.hideTextUI()
                end
            elseif m.kind == 'turf' then
                local c = m.spot.coords
                local dist = #(GetEntityCoords(ped) - vec3(c.x, c.y, c.z))
                local radius = m.radius or 18.0
                if dist < radius + 40.0 then
                    sleep = 0
                    if fpRingsOn() then DrawMarker(1, c.x, c.y, c.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, radius * 2.0, radius * 2.0, 1.0, 200, 40, 40, 80, false, false, 2, false, nil, nil, false) end
                end
                if dist <= radius then
                    if m.stage == 'goto' and not m.askedPeds then
                        m.askedPeds = true
                        local ok, netIds = lib.callback.await('fp_gangmissions:server:spawnTurfPeds', false)
                        if not ok then
                            m.askedPeds = false
                        elseif type(netIds) == 'table' then
                            m.stage = 'hold'
                            m.holdStarted = GetGameTimer()
                            m.leftAt = nil
                            holding = true
                            -- Make the AI attack the player
                            for _, netId in ipairs(netIds) do
                                local ent = NetworkGetEntityFromNetworkId(netId)
                                if ent and ent ~= 0 and DoesEntityExist(ent) then
                                    SetPedAsEnemy(ent, true)
                                    SetPedCombatAttributes(ent, 46, true)
                                    SetPedCombatAbility(ent, 2)
                                    TaskCombatPed(ent, ped, 0, 16)
                                end
                            end
                            notify('Hold this corner. Do not leave the area.', 'inform')
                        end
                    elseif m.stage == 'hold' then
                        m.leftAt = nil
                        local held = (GetGameTimer() - (m.holdStarted or GetGameTimer())) / 1000
                        local need = m.holdSeconds or 90
                        local left = math.max(0, math.ceil(need - held))
                        lib.showTextUI(('Hold the turf: %ds'):format(left))
                        if held >= need then
                            lib.hideTextUI()
                            local ok, amount = lib.callback.await('fp_gangmissions:server:turfDone', false)
                            if ok then
                                notify(('Turf held. You were paid $%s.'):format(tostring(amount)), 'success')
                                endMission()
                            else
                                notify(amount or 'Could not finish the hold.', 'error')
                            end
                        end
                    end
                elseif m.stage == 'hold' then
                    if not m.leftAt then m.leftAt = GetGameTimer() end
                    local grace = m.leaveGrace or 8
                    local gone = (GetGameTimer() - m.leftAt) / 1000
                    lib.showTextUI(('Get back to the turf! %ds'):format(math.max(0, math.ceil(grace - gone))))
                    if gone >= grace then
                        fail('You left the turf. Mission failed.')
                    end
                end
            elseif m.kind == 'steal' then
                local g = m.garage
                local veh = nil
                if m.netId then
                    veh = NetworkGetEntityFromNetworkId(m.netId)
                end
                local inVan = veh and veh ~= 0 and DoesEntityExist(veh) and GetVehiclePedIsIn(ped, false) == veh
                if inVan and m.stage == 'steal' then
                    m.stage = 'return'
                    setWaypoint(g, 'Gang garage', 357, 2)
                    notify('Take the van to the garage.', 'success')
                end
                local dist = #(GetEntityCoords(ped) - vec3(g.x, g.y, g.z))
                if m.stage == 'return' and dist < 40.0 then
                    sleep = 0
                    if fpRingsOn() then DrawMarker(1, g.x, g.y, g.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 6.0, 1.0, 50, 200, 80, 120, false, false, 2, false, nil, nil, false) end
                    if dist < 8.0 then
                        lib.showTextUI('[E] Drop off the van')
                        if IsControlJustReleased(0, 38) then
                            local ok, amount = lib.callback.await('fp_gangmissions:server:stealDone', false)
                            if ok then
                                notify(('Van delivered. You were paid $%s.'):format(tostring(amount)), 'success')
                                endMission()
                            else
                                notify(amount or 'The van is not close enough.', 'error')
                            end
                        end
                    else
                        lib.hideTextUI()
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearBlips()
    lib.hideTextUI()
end)

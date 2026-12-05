--[[
    fp_launder - client side
    ========================
    Spawns the contact ped (only on your own screen, and only while you are
    nearby), adds the "Launder money" third-eye option, asks how much you
    want to wash and shows the progress bar. The server checks and pays.
]]

local peds = {} -- FiveM Project: one local ped per laundering spot
local busy = false

local function notify(text, kind)
    exports.qbx_core:Notify(text, kind or 'inform')
end

---------------------------------------------------------------------------
-- The laundering flow
---------------------------------------------------------------------------
local function launder()
    if busy then return end
    busy = true

    local info = lib.callback.await('fp_launder:server:getOptions', false)
    if not info or not info.ok then
        notify(info and info.msg or 'Not now.', 'error')
        busy = false
        return
    end

    -- Build the input dialog. If you carry more than one kind of dirty
    -- money you also get a dropdown to pick which one.
    local fields = {}
    local selectOptions = {}
    local maxCarried = 0
    for _, o in ipairs(info.options) do
        selectOptions[#selectOptions + 1] = { value = o.item, label = ('%s ($%d)'):format(o.label, o.count) }
        if o.count > maxCarried then maxCarried = o.count end
    end
    if #info.options > 1 then
        fields[#fields + 1] = { type = 'select', label = 'What to wash', options = selectOptions, required = true, default = info.options[1].item }
    end
    -- FiveM Project: when the server sends no cap, the limit is what you are carrying
    local max = maxCarried
    if type(info.max) == 'number' then
        max = math.min(info.max, maxCarried)
    end
    fields[#fields + 1] = {
        type = 'number',
        label = ('Amount ($%d - $%d)'):format(info.min, max),
        description = ('You get back %d%% as clean money.'):format(math.floor(Config.Rate * 100 + 0.5)),
        icon = 'dollar-sign',
        required = true,
        min = info.min,
        max = max,
        default = max,
    }

    local input = lib.inputDialog('Launder money', fields)
    if not input then busy = false return end

    local item, amount
    if #info.options > 1 then
        item, amount = input[1], input[2]
    else
        item, amount = info.options[1].item, input[1]
    end

    local start = lib.callback.await('fp_launder:server:begin', false, item, amount)
    if not start or not start.ok then
        notify(start and start.msg or 'The deal fell through.', 'error')
        busy = false
        return
    end

    -- Cancel the progress bar if the player walks off or dies
    local startPos = GetEntityCoords(cache.ped)
    local watching = true
    CreateThread(function()
        while watching do
            if #(GetEntityCoords(cache.ped) - startPos) > Config.Progress.CancelDistance or IsEntityDead(cache.ped) then
                lib.cancelProgress()
                break
            end
            Wait(250)
        end
    end)

    local done = lib.progressBar({
        duration = start.duration * 1000,
        label = 'Counting out the cash...',
        useWhileDead = false,
        canCancel = true,
        disable = { car = true, combat = true },
        anim = { dict = 'mp_common', clip = 'givetake1_a', flag = 49 },
    })
    watching = false

    if done then
        local result = lib.callback.await('fp_launder:server:finish', false)
        if result and result.ok then
            notify(('Washed $%d of dirty money into $%d clean.'):format(result.dirty, result.clean), 'success')
        else
            notify(result and result.msg or 'The deal fell through.', 'error')
        end
    else
        TriggerServerEvent('fp_launder:server:cancel')
        notify('You backed out of the deal.', 'error')
    end
    busy = false
end

---------------------------------------------------------------------------
-- The contact peds (local only, no map blip)
---------------------------------------------------------------------------
local function spawnPed(index, loc)
    if peds[index] and DoesEntityExist(peds[index]) then return end
    local model = Config.Ped.model
    lib.requestModel(model, 10000)

    -- find the real ground height so the ped never floats or sinks
    RequestCollisionAtCoord(loc.x, loc.y, loc.z)
    local z = loc.z - 1.0
    for _ = 1, 20 do
        local found, groundZ = GetGroundZFor_3dCoord(loc.x, loc.y, loc.z + 1.0, false)
        if found and math.abs(groundZ - loc.z) < 3.0 then z = groundZ break end
        Wait(50)
    end

    local ped = CreatePed(4, joaat(model), loc.x, loc.y, z, loc.w, false, true)
    SetModelAsNoLongerNeeded(joaat(model))
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, false)
    SetPedFleeAttributes(ped, 0, false)
    FreezeEntityPosition(ped, true)
    if Config.Ped.scenario then
        TaskStartScenarioInPlace(ped, Config.Ped.scenario, 0, true)
    end

    -- FiveM Project: unique target name per spot so cleanup does not clash
    exports.ox_target:addLocalEntity(ped, {
        {
            name = 'fp_launder_' .. index,
            icon = 'fa-solid fa-money-bill-wave',
            label = 'Launder money',
            distance = Config.TargetDistance,
            onSelect = launder,
        },
    })
    peds[index] = ped
end

local function removePed(index)
    local ped = peds[index]
    if ped and DoesEntityExist(ped) then
        exports.ox_target:removeLocalEntity(ped, 'fp_launder_' .. index)
        DeleteEntity(ped)
    end
    peds[index] = nil
end

-- FiveM Project: one proximity point per configured spot
for i, location in ipairs(Config.Locations) do
    local index = i
    local loc = location.coords
    lib.points.new({
        coords = vec3(loc.x, loc.y, loc.z),
        distance = Config.Ped.spawnDistance,
        onEnter = function()
            spawnPed(index, loc)
        end,
        onExit = function()
            removePed(index)
        end,
    })
end

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then
        for index in pairs(peds) do
            removePed(index)
        end
    end
end)

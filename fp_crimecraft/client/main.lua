-- FiveM Project: hidden crafting tables (client)
local busy = false

local function notify(text, kind)
    exports.qbx_core:Notify(text, kind or 'inform')
end

local function ingredientLabel(ing)
    if ing.items then
        return ('%s x%d'):format('bagged weed (any strain)', ing.count)
    end
    local item = exports.ox_inventory:Items(ing.item)
    local name = item and item.label or ing.item
    return ('%s x%d'):format(name, ing.count)
end

local function openTable(tableId)
    if busy then return end
    local recipes = lib.callback.await('fp_crimecraft:server:getRecipes', false, tableId)
    if not recipes then
        notify('You cannot use this table right now.', 'error')
        return
    end

    local options = {}
    for i = 1, #recipes do
        local recipe = recipes[i]
        local lines = {}
        for j = 1, #recipe.ingredients do
            lines[#lines + 1] = ingredientLabel(recipe.ingredients[j])
        end
        options[#options + 1] = {
            title = recipe.label,
            description = recipe.description,
            metadata = lines,
            disabled = not recipe.canCraft,
            onSelect = function()
                if busy then return end
                busy = true
                local ok = lib.callback.await('fp_crimecraft:server:beginCraft', false, tableId, recipe.id)
                if not ok then
                    busy = false
                    return
                end
                local finished = lib.progressBar({
                    duration = recipe.duration,
                    label = 'Crafting ' .. recipe.label,
                    canCancel = true,
                    disable = { move = true, car = true, combat = true },
                    anim = { dict = 'mini@repair', clip = 'fixing_a_ped', flag = 49 },
                })
                TriggerServerEvent('fp_crimecraft:server:finishCraft', tableId, recipe.id, finished == true)
                busy = false
            end,
        }
    end

    lib.registerContext({
        id = 'fp_crimecraft_menu',
        title = 'Crafting Table',
        options = options,
    })
    lib.showContext('fp_crimecraft_menu')
end

local spawnedProps = {}

CreateThread(function()
    for i = 1, #Config.Tables do
        local tbl = Config.Tables[i]
        -- FiveM Project: optional table prop, placed at the given floor Z (no ground snap,
        -- so MLO floors like the Groove St house keep the correct height).
        if tbl.prop then
            local hash = joaat(tbl.prop)
            lib.requestModel(hash)
            local obj = CreateObject(hash, tbl.coords.x, tbl.coords.y, tbl.coords.z, false, false, false)
            if obj and obj ~= 0 then
                SetEntityHeading(obj, tbl.heading or 0.0)
                FreezeEntityPosition(obj, true)
                SetEntityInvincible(obj, true)
                SetEntityAsMissionEntity(obj, true, true)
                spawnedProps[#spawnedProps + 1] = obj
            end
            SetModelAsNoLongerNeeded(hash)
        end
        exports.ox_target:addSphereZone({
            coords = tbl.coords,
            radius = tbl.radius or 1.2,
            debug = Config.Debug,
            options = {
                {
                    name = 'fp_crimecraft_' .. tbl.id,
                    icon = 'fa-solid fa-screwdriver-wrench',
                    label = tbl.label,
                    distance = Config.InteractDistance,
                    onSelect = function()
                        openTable(tbl.id)
                    end,
                },
            },
        })
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for i = 1, #spawnedProps do
        if spawnedProps[i] and DoesEntityExist(spawnedProps[i]) then
            DeleteObject(spawnedProps[i])
        end
    end
end)

-- FiveM Project: hidden crafting tables (server)
local busy = {}
local sessions = {}

local function notify(src, text, kind)
    exports.qbx_core:Notify(src, text, kind or 'inform')
end

local function getTable(tableId)
    for i = 1, #Config.Tables do
        if Config.Tables[i].id == tableId then
            return Config.Tables[i]
        end
    end
end

local function getRecipe(recipeId)
    for i = 1, #Config.Recipes do
        if Config.Recipes[i].id == recipeId then
            return Config.Recipes[i]
        end
    end
end


local function tableAllows(tbl, recipeId)
    if not tbl.recipes then return true end
    for i = 1, #tbl.recipes do
        if tbl.recipes[i] == recipeId then return true end
    end
    return false
end

local function isNearTable(src, tbl)
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    return #(GetEntityCoords(ped) - tbl.coords) <= (Config.InteractDistance + 1.5)
end

-- For a group ingredient (any of several items), pick which stacks to take.
local function planGroup(src, names, need)
    local plan = {}
    local left = need
    for i = 1, #names do
        if left <= 0 then break end
        local have = exports.ox_inventory:Search(src, 'count', names[i]) or 0
        if have > 0 then
            local take = math.min(have, left)
            plan[#plan + 1] = { item = names[i], count = take }
            left = left - take
        end
    end
    if left > 0 then return end
    return plan
end

local function canCraft(src, recipe)
    local plan = {}
    for i = 1, #recipe.ingredients do
        local ing = recipe.ingredients[i]
        if ing.items then
            local group = planGroup(src, ing.items, ing.count)
            if not group then return false end
            for j = 1, #group do
                plan[#plan + 1] = group[j]
            end
        else
            local have = exports.ox_inventory:Search(src, 'count', ing.item) or 0
            if have < ing.count then return false end
            plan[#plan + 1] = { item = ing.item, count = ing.count }
        end
    end
    return true, plan
end

lib.callback.register('fp_crimecraft:server:getRecipes', function(source, tableId)
    local tbl = getTable(tableId)
    if not tbl or not isNearTable(source, tbl) then return end
    local list = {}
    for i = 1, #Config.Recipes do
        local recipe = Config.Recipes[i]
        if not tableAllows(tbl, recipe.id) then goto continue end
        local ok = canCraft(source, recipe)
        list[#list + 1] = {
            id = recipe.id,
            label = recipe.label,
            description = recipe.description,
            ingredients = recipe.ingredients,
            duration = recipe.duration,
            canCraft = ok,
        }
        ::continue::
    end
    return list
end)

lib.callback.register('fp_crimecraft:server:beginCraft', function(source, tableId, recipeId)
    if busy[source] then
        notify(source, 'You are already crafting.', 'error')
        return false
    end
    local tbl = getTable(tableId)
    local recipe = getRecipe(recipeId)
    if not tbl or not recipe or not isNearTable(source, tbl) or not tableAllows(tbl, recipeId) then
        notify(source, 'You cannot use this table right now.', 'error')
        return false
    end
    local ok, plan = canCraft(source, recipe)
    if not ok then
        notify(source, 'You do not have the ingredients.', 'error')
        return false
    end
    busy[source] = true
    sessions[source] = {
        tableId = tableId,
        recipeId = recipeId,
        plan = plan,
        startedAt = GetGameTimer(),
    }
    return true
end)

RegisterNetEvent('fp_crimecraft:server:finishCraft', function(tableId, recipeId, success)
    local src = source
    local session = sessions[src]
    busy[src] = nil
    sessions[src] = nil
    if not session or session.tableId ~= tableId or session.recipeId ~= recipeId then return end

    local tbl = getTable(tableId)
    local recipe = getRecipe(recipeId)
    if not tbl or not recipe or not isNearTable(src, tbl) or not tableAllows(tbl, recipeId) then return end

    if not success then
        notify(src, 'You stopped crafting.', 'error')
        return
    end

    local elapsed = GetGameTimer() - session.startedAt
    if elapsed + 500 < recipe.duration then return end

    local ok, plan = canCraft(src, recipe)
    if not ok then
        notify(src, 'You do not have the ingredients.', 'error')
        return
    end

    for i = 1, #plan do
        if not exports.ox_inventory:RemoveItem(src, plan[i].item, plan[i].count) then
            notify(src, 'You do not have the ingredients.', 'error')
            return
        end
    end

    local out = recipe.output
    if not exports.ox_inventory:AddItem(src, out.item, out.count, out.metadata) then
        -- Give the ingredients back if the item could not be added (inventory full).
        for i = 1, #plan do
            exports.ox_inventory:AddItem(src, plan[i].item, plan[i].count)
        end
        notify(src, 'Your inventory is full.', 'error')
        return
    end

    notify(src, 'You crafted ' .. recipe.label .. '.', 'success')

    if recipe.gangXP and GetResourceState('fp_gangs') == 'started' then
        exports.fp_gangs:Award(src, recipe.gangXP)
    end
end)

AddEventHandler('playerDropped', function()
    busy[source] = nil
    sessions[source] = nil
end)

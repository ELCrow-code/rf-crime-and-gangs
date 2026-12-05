-- FiveM Project
-- Business doors (Rockford Plaza, Vespucci Burger Shot) are ox_doorlock doors that only police could use at the door.
-- The owner and "staff" (not plain employees) of the business can now lock and unlock them from the door itself,
-- the same way they can from the Business phone app. Business homes are never lockpicked.

local function canManage(businessId, citizenid)
    if not citizenid then return false end
    local row = MySQL.single.await(
        'SELECT 1 AS ok FROM fp_businesses WHERE id = ? AND owner = ? UNION SELECT 1 FROM fp_business_staff WHERE business_id = ? AND citizenid = ? AND role = ? LIMIT 1',
        { businessId, citizenid, businessId, citizenid, 'staff' })
    return row ~= nil
end

local hooked = false
local function installHooks()
    if hooked then return end
    hooked = true
    for _, filter in ipairs({ '^rf_rockford01_', '^rf_burgershot01_' }) do
        exports.ox_doorlock:registerHook('doorAuthorization', function(payload)
            if payload.lockpick then return end
            local businessId = payload.door and payload.door.name and payload.door.name:match('^rf_(%a+%d+)_')
            if not businessId then return end
            local player = exports.qbx_core:GetPlayer(payload.source)
            local cid = player and player.PlayerData and player.PlayerData.citizenid
            if canManage(businessId, cid) then return true end
        end, { print = false, nameFilter = filter })
    end
end

AddEventHandler('ox_doorlock:loaded', function() SetTimeout(500, installHooks) end)
CreateThread(function()
    while GetResourceState('ox_doorlock') ~= 'started' do Wait(500) end
    Wait(10000)
    installHooks()
end)

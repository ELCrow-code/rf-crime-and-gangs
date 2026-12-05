-- FiveM Project
-- fp_breakin (client): "Pick lock" target zones on home doors, and the skill check. The server does all the checking.

local zones = {}
local busy = false

local function clearZones()
    for _, id in ipairs(zones) do exports.ox_target:removeZone(id) end
    zones = {}
end

local function attempt(t)
    if busy then return end
    busy = true
    local ok, reason = lib.callback.await('fp_breakin:begin', false, t.id, t.door)
    if not ok then
        if reason then lib.notify({ type = 'error', description = reason }) end
        busy = false
        return
    end

    local ped = cache.ped
    local dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@'
    lib.requestAnimDict(dict)
    TaskPlayAnim(ped, dict, 'machinic_loop_mechandplayer', 3.0, 3.0, -1, 49, 0, false, false, false)
    local success = lib.skillCheck(Config.Difficulty, { 'w', 'a', 's', 'd' })
    ClearPedTasks(ped)

    local res = lib.callback.await('fp_breakin:finish', false, success == true)
    if res and res.ok and res.enter then
        DoScreenFadeOut(800)
        while not IsScreenFadedOut() do Wait(0) end
        TriggerServerEvent('fp_breakin:server:enter')
    end
    busy = false
end

local function refresh()
    local list = lib.callback.await('fp_breakin:getTargets', false)
    if type(list) ~= 'table' then return end
    clearZones()
    for _, t in ipairs(list) do
        zones[#zones + 1] = exports.ox_target:addSphereZone({
            coords = vec3(t.coords.x, t.coords.y, t.coords.z + 1.0),
            radius = 1.8,
            debug = false,
            options = {
                {
                    name = ('fp_breakin_%s_%s'):format(t.id, t.door or 'door'),
                    icon = 'fas fa-key',
                    label = 'Pick lock (Expert Lockpick)',
                    items = Config.Item,
                    distance = 2.5,
                    canInteract = function() return not busy and not cache.vehicle end,
                    onSelect = function() attempt(t) end,
                },
            },
        })
    end
end

CreateThread(function()
    Wait(8000)
    while true do
        refresh()
        Wait(5 * 60 * 1000) -- new homes and door changes are picked up every 5 minutes
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == cache.resource then clearZones() end
end)

--[[
    FiveM Project: 2026-12-04 fp_blackmarket_tiers - "Sell to the dealer" menu
    Adds a third-eye option at every Black Market spot (Config.Fence.Spots). Only stolen goods are listed.
]]

if not (Config.Fence and Config.Fence.Enabled) then return end

local MENU_ID = 'rankfile_bm_fence'

local function notify(msg, kind)
    lib.notify({ title = Config.ServerName .. ' - Black Market', description = msg, type = kind or 'inform', duration = 6000 })
end

local function openFence()
    local rows = lib.callback.await('fp_blackmarket_tiers:fenceList', false)
    if not rows then return notify('You are too far from the dealer.', 'error') end
    if #rows == 0 then
        return notify('"I only buy hot goods. Bring me something stolen." (Clean jewelry goes to the pawnshop or the Jewel Buyer.)', 'inform')
    end

    local options = {}
    for _, row in ipairs(rows) do
        options[#options + 1] = {
            title = ('%s (x%d)'):format(row.label, row.count),
            description = ('Sell all for $%d dirty each ($%d total)'):format(row.price, row.price * row.count),
            icon = 'sack-dollar',
            onSelect = function()
                local res = lib.callback.await('fp_blackmarket_tiers:fenceSell', false, row.name)
                if res then notify(res.msg, res.ok and 'success' or 'error') end
                if res and res.ok then openFence() end
            end,
        }
    end

    lib.registerContext({ id = MENU_ID, title = 'Sell to the dealer (stolen goods)', options = options })
    lib.showContext(MENU_ID)
end

CreateThread(function()
    for i, spot in ipairs(Config.Fence.Spots) do
        exports.ox_target:addBoxZone({
            coords = spot.coords,
            size = Config.Fence.ZoneSize or vec3(1.5, 1.5, 2.4),
            rotation = 0.0,
            debug = false,
            options = {
                {
                    name = 'fp_bm_fence_' .. i,
                    icon = 'fas fa-sack-dollar',
                    label = 'Sell to the dealer',
                    distance = 2.5,
                    onSelect = openFence,
                },
            },
        })
    end
end)

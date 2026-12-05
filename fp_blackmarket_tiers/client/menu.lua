--[[
    fp_blackmarket_tiers - client side: the /marketlevels menu
    Shows what the Black Market unlocks at each level, with a lock or check mark.
]]

local MENU_ID = 'rankfile_marketlevels'

local function openMenu()
    local data = lib.callback.await('fp_blackmarket_tiers:getTiers', false)
    if not data then return end

    -- sort: by level, then track
    table.sort(data.rows, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.track < b.track
    end)

    local options = {}
    for _, row in ipairs(data.rows) do
        local mine = data.levels[row.track] or 1
        local unlocked = mine >= row.level
        options[#options + 1] = {
            title = ('%s level %d - %s'):format(row.trackLabel, row.level, row.label),
            description = row.desc,
            icon = unlocked and 'check' or 'lock',
            iconColor = unlocked and '#4ade80' or '#9ca3af',
            readOnly = true,
        }
    end

    if #options == 0 then
        options[1] = { title = 'Everything is open right now.', readOnly = true }
    end

    lib.registerContext({
        id = MENU_ID,
        title = 'Rank & File - Black Market unlocks',
        options = options,
    })
    lib.showContext(MENU_ID)
end

RegisterCommand(Config.Command, openMenu, false)
TriggerEvent('chat:addSuggestion', '/' .. Config.Command, 'See what the Black Market unlocks at each level')

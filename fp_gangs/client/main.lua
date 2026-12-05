--[[
    fp_gangs - client
    =================
    Prompts for /creategang, /ganginvite, and /gangdisband, and a dialog
    when someone invites you. The Gang phone app lives in npwd_fp_gangs.
]]

-- FiveM Project: gang invite and command prompts

local function moneyLabel(n)
    n = math.floor(math.abs(tonumber(n) or 0))
    local s = tostring(n)
    local k
    while true do
        s, k = s:gsub('^(%-?%d+)(%d%d%d)', '%1,%2')
        if k == 0 then break end
    end
    return '$' .. s
end

RegisterNetEvent('fp_gangs:client:createPrompt', function(cost, account)
    cost = tonumber(cost) or 0
    account = account or 'cash'
    local where = account == 'bank' and 'from your bank' or 'in cash'
    local extra = cost > 0 and (' This costs %s %s.'):format(moneyLabel(cost), where) or ''
    local input = lib.inputDialog('Start a gang', {
        {
            type = 'input',
            label = 'Gang name',
            description = 'Letters, numbers, spaces, and hyphens. 3 to 24 characters.' .. extra,
            required = true,
            min = 3,
            max = 24,
            placeholder = 'The Kings',
        },
    })
    if not input or not input[1] then return end
    local result = lib.callback.await('fp_gangs:server:create', false, input[1])
    if result and result.ok == false then
        exports.qbx_core:Notify(result.reason or 'Could not start the gang.', 'error')
    end
end)

RegisterNetEvent('fp_gangs:client:invitePrompt', function()
    local input = lib.inputDialog('Invite to your gang', {
        {
            type = 'number',
            label = 'Server ID',
            description = 'The number on the scoreboard for the person you want to invite.',
            required = true,
            min = 1,
        },
    })
    if not input or not input[1] then return end
    local result = lib.callback.await('fp_gangs:server:invite', false, input[1])
    if result and result.ok == false then
        exports.qbx_core:Notify(result.reason or 'Could not send the invite.', 'error')
    end
end)

RegisterNetEvent('fp_gangs:client:confirmDisband', function()
    local alert = lib.alertDialog({
        header = 'Disband your gang?',
        content = 'This kicks everyone, including you, and deletes the gang. XP and the name are lost. Built-in gangs like Ballas cannot be disbanded.',
        centered = true,
        cancel = true,
        labels = { confirm = 'Disband', cancel = 'Cancel' },
    })
    if alert == 'confirm' then
        TriggerServerEvent('fp_gangs:server:confirmDisband')
    end
end)

RegisterNetEvent('fp_gangs:client:invited', function(data)
    data = data or {}
    local label = data.label or 'a gang'
    local fromName = data.fromName or 'Someone'
    local alert = lib.alertDialog({
        header = 'Gang invite',
        content = fromName .. ' invited you to join ' .. label .. '. You can also decide later in the Gang app on your phone.',
        centered = true,
        cancel = true,
        labels = { confirm = 'Join', cancel = 'Not now' },
    })
    if alert == 'confirm' then
        local result = lib.callback.await('fp_gangs:server:respondInvite', false, data.gang, true)
        if result and result.ok == false then
            exports.qbx_core:Notify(result.reason or 'Could not join the gang.', 'error')
        end
    end
end)

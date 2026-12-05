-- FiveM Project: AI criminal calls (phase 2 of the cops vs criminals server)
-- FiveM Project: 2026-11-29 — world events (muggings, truck ambush, carjack,
-- Families turf wars) that can start with 0 cops and pause at MaxPlayers.
-- Sends a ps-dispatch alert when officers are on duty, and pays responders.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_aicrime'
author 'FiveM Project'
description 'AI criminal calls and world events (robberies, chases, turf wars, truck ambush, carjack)'
version '1.1.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    '@qbx_core/modules/playerdata.lua', -- gives the client QBX.PlayerData (job, duty)
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

dependencies {
    '/onesync',     -- the server creates the AI peds/vehicles itself, which needs OneSync
    'ox_lib',
    'qbx_core',
    'ox_target',
    'ps-dispatch',
}

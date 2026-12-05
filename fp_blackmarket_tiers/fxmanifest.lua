-- FiveM Project: Rank & File Black Market tiers - level-gated stock for the Black Market shop
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_blackmarket_tiers'
author 'FiveM Project'
description 'Rank & File: the Black Market sells better gear as your Hustler and Wheelman levels grow (ox_inventory buy hook)'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

server_scripts {
    'server/main.lua',
    'server/fence.lua', -- FiveM Project: 2026-12-04 sell stolen goods to the dealer
}

client_scripts {
    'client/menu.lua',
    'client/fence.lua', -- FiveM Project: 2026-12-04 sell stolen goods to the dealer
}

dependencies {
    'ox_lib',
    'ox_inventory',
    'fp_progression',
}

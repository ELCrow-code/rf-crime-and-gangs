-- FiveM Project: player-made gangs, gang XP, and payout multipliers
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_gangs'
author 'FiveM Project'
version '1.0.0'
description 'Players can start a gang, invite members, earn gang XP, and get higher payouts as the gang levels up.'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'ox_lib',
    'oxmysql',
    'qbx_core',
}

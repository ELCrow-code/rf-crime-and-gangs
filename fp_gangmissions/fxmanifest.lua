-- FiveM Project: solo gang missions for quiet hours (delivery, turf hold, steal)
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_gangmissions'
author 'FiveM Project'
description 'Gang delivery, turf-hold and steal missions that pay cash and award fp_gangs XP.'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    '@qbx_core/modules/playerdata.lua',
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

dependencies {
    '/onesync',
    'ox_lib',
    'qbx_core',
    'ox_target',
    'fp_gangs',
}

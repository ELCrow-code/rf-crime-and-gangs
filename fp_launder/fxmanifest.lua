-- FiveM Project: dirty money laundering
-- A hidden spot where criminals turn dirty money (black_money) into clean
-- cash, at a loss, with a chance that the police get tipped off.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_launder'
author 'FiveM Project'
description 'Launder dirty money into clean cash at a hidden spot'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

dependencies {
    'ox_lib',
    'qbx_core',
    'ox_target',
    'ox_inventory',
}

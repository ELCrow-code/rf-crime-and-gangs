-- FiveM Project: hidden crafting tables for packing drug bricks and assembling street guns
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'fp_crimecraft'
author 'FiveM Project'
version '1.0.0'
description 'Hidden tables in the meth lab and coke lockup: pack weed/coke bricks and assemble untraceable guns.'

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
    'ox_target',
    'ox_inventory',
    'qbx_core',
}

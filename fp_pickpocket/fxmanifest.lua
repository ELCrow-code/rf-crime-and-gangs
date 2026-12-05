-- FiveM Project: Rank & File pickpocket - ox_target on ambient NPCs, timing-bar minigame (Space)
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_pickpocket'
author 'FiveM Project'
description 'Rank & File: pickpocket ambient NPCs with a Space-to-grab timing minigame'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

server_scripts {
    'server/main.lua',
}

client_scripts {
    'client/main.lua',
}

dependencies {
    'ox_lib',
    'ox_target',
    'ox_inventory',
}
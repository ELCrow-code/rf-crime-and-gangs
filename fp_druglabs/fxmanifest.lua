-- FiveM Project: drugs
-- Drug production for cops-vs-criminals: a meth lab and a coke lockup (the
-- biker interiors that bob74_ipl already loads), crack cooking, and a chemical
-- theft spot at Humane Labs. Products are the items qbx_drugs corner selling buys.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_druglabs'
author 'FiveM Project'
description 'Meth / coke / crack production with police tip-offs (ps-dispatch)'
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
    'bob74_ipl',
}

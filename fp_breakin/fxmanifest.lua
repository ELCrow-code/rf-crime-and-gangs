-- FiveM Project: Rank & File home break-ins (expert lockpick) + business door access.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'FiveM Project'
description 'Break into locked homes with an expert lockpick (Hustler level 4). Also lets business owners and staff lock their own doors.'
version '1.0.0'

dependencies { 'ox_lib', 'ox_target', 'ox_inventory', 'ox_doorlock', 'oxmysql', 'qbx_core' }

shared_scripts { '@ox_lib/init.lua', 'config.lua' }
client_scripts { 'client/main.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server/main.lua', 'server/business_doors.lua' }

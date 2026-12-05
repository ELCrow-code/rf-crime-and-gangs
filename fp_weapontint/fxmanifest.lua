-- FiveM Project: fp_weapontint 2026-11-30. Weapon paint tints as ox_inventory items, sold at the Black Market.
-- Use a tint item while holding a gun. The tint is saved in the weapon's metadata (ox_inventory re-applies it on every equip).
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_weapontint'
author 'FiveM Project'
version '1.0.0'

dependencies { 'ox_lib', 'ox_inventory' }

shared_scripts { '@ox_lib/init.lua', 'config.lua' }
server_script 'server.lua'
client_script 'client.lua'

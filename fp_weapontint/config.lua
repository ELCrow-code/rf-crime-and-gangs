-- FiveM Project: fp_weapontint config
-- item name = { label, normal = tint index for regular guns (0-7), mk2 = tint index for Mk II guns (0-31) }
-- Regular gun tints: 0 Black (default), 1 Green, 2 Gold, 3 Pink, 4 Army, 5 LSPD blue, 6 Orange, 7 Platinum
-- Mk II tints used here: 0 Classic Black, 5 Classic Green, 23 Metallic Gold, 13 Bold Pink, 7 Classic Earth, 29 Metallic Blue, 15 Bold Orange, 24 Metallic Platinum
Config = {}

Config.Tints = {
    weapon_tint_black    = { label = 'Black (factory)', normal = 0, mk2 = 0 },
    weapon_tint_green    = { label = 'Green',           normal = 1, mk2 = 5 },
    weapon_tint_gold     = { label = 'Gold',            normal = 2, mk2 = 23 },
    weapon_tint_pink     = { label = 'Pink',            normal = 3, mk2 = 13 },
    weapon_tint_army     = { label = 'Army',            normal = 4, mk2 = 7 },
    weapon_tint_lspd     = { label = 'LSPD Blue',       normal = 5, mk2 = 29 },
    weapon_tint_orange   = { label = 'Orange',          normal = 6, mk2 = 15 },
    weapon_tint_platinum = { label = 'Platinum',        normal = 7, mk2 = 24 },
}

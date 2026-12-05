-- FiveM Project: fp_breakin settings (Rank & File)
-- Everything you might want to change is in this one file. After a change: save, then restart fp_breakin.
Config = {}

-- The item that picks the lock (sold at the Black Market, see ox_inventory data/shops.lua).
Config.Item = 'expert_lockpick'

-- "Lockpick level 4" = Hustler level 4 (fp_progression). Set RequiredLevel = 0 to turn the check off.
Config.Track = 'HUSTLER'
Config.RequiredLevel = 4

-- ox_lib skill check. Each entry is one round: 'easy', 'medium', 'hard'.
Config.Difficulty = { 'easy', 'medium', 'medium', 'hard' }

-- Chance (percent) the pick snaps.
Config.BreakChanceFail = 35
Config.BreakChanceSuccess = 5

-- Seconds a picked door stays unlocked before it locks itself again (walk-in doors).
Config.UnlockSeconds = 120

-- Seconds a player must wait between attempts, and seconds a home is safe after someone got in.
Config.PlayerCooldown = 45
Config.PropertyCooldown = 600

-- Police needed on duty before a break-in is allowed (0 = always allowed).
Config.MinPolice = 0

-- Chance (percent) that police get a dispatch call. Success always alerts. A failed try alerts sometimes.
Config.AlertChanceSuccess = 100
Config.AlertChanceFail = 40

-- Starter apartments (price 0, not a business) are protected so new players cannot be robbed of their start.
-- Set true to allow break-ins there too.
Config.AllowApartments = false

-- Interiors that are never broken into (player businesses use the Business app and police).
Config.ExcludeInteriors = { 'RockfordPlazaMLO', 'BurgerShotVespucciMLO' }

-- Used only if nest_physdoors does not export its door list. propertyId -> ox_doorlock door names.
Config.FallbackDoors = {
    { propertyId = 10, name = 'vinewood_house_front' },
    { propertyId = 15, name = 'vinewood_house_rf_wvh01_front' },
    { propertyId = 16, name = 'vinewood_house_rf_wvh02_front' },
    { propertyId = 17, name = 'vinewood_house_rf_wvh03_front' },
    { propertyId = 18, name = 'vinewood_house_rf_wvh04_front' },
    { propertyId = 19, name = 'vinewood_house_rf_wvh05_front' },
    { propertyId = 20, name = 'vinewood_house_rf_wvh06_front' },
}

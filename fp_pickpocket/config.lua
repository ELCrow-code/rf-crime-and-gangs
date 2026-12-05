-- FiveM Project: fp_pickpocket config. Rewards are intentionally modest.
Config = {}

Config.TargetDistance = 1.8        -- ox_target range (Left Alt)
Config.MaxServerDistance = 4.0     -- server-side sanity check, metres

Config.PlayerCooldown = 90         -- seconds between attempts per player (success or fail)
Config.PedLockSeconds = 7200       -- server-side lock per ped netId (the ped is also flagged for its lifetime)

-- Minigame
Config.Minigame = {
    TimeLimit = 6000,              -- ms before the NPC "moves away" (counts as a fail)
    ZoneWidth = { 0.10, 0.16 },    -- green zone width as fraction of the bar (random in range)
    SweepsPerSecond = { 0.7, 1.1 },-- marker speed (random in range)
    FacingPenalty = 0.03,          -- zone shrinks by this if the NPC is facing you (harder)
}

-- Loot (success)
Config.CashChance = 60             -- % chance the grab is cash, otherwise an item
Config.Cash = { min = 5, max = 40 }
Config.Items = {                   -- all exist in ox_inventory data/items.lua
    { name = 'water',         count = { 1, 1 }, weight = 30 },
    { name = 'sandwich',      count = { 1, 1 }, weight = 25 },
    { name = 'bandage',       count = { 1, 1 }, weight = 15 },
    { name = 'rolling_paper', count = { 1, 3 }, weight = 20 },
    { name = 'joint',         count = { 1, 1 }, weight = 10 },
    -- FiveM Project: 2026-12-04 small chance to lift jewelry (can come out Stolen, see Config.Stolen)
    { name = 'goldchain',     count = { 1, 1 }, weight = 10 },
    { name = 'diamond_ring',  count = { 1, 1 }, weight = 6 },
    { name = 'rolex',         count = { 1, 1 }, weight = 4 },
}

-- FiveM Project: 2026-12-04 stolen valuables. Jewelry lifted from a pocket has this % chance to be
-- marked Stolen (ox_inventory metadata.stolen = true). Stolen pieces only sell to the Black Market dealer
-- (dirty money) or can be melted at the forge into clean materials.
Config.Stolen = {
    chance = 50,
    items = { diamond_ring = true, goldchain = true, rolex = true, ['10kgoldchain'] = true },
    description = 'Stolen goods. Legit buyers will not take this. Sell it to the Black Market dealer, or melt it at the forge for clean materials.',
}

-- Failure reactions (weights)
Config.Fail = {
    { reaction = 'flee',   weight = 50 },
    { reaction = 'fight',  weight = 25 },
    { reaction = 'police', weight = 25 },   -- NPC flees and may send a dispatch alert
}
Config.PoliceAlertChance = 60      -- % that the 'police' reaction actually sends an alert
Config.DispatchRadius = 120.0
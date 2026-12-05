-- =============================================================================
-- fp_blackmarket_tiers settings  (Rank & File)
-- =============================================================================
-- The Black Market keeps showing ALL of its stock (so people can see what to work toward),
-- but buying a locked item is refused with a message until the player has the level.
-- Nothing in ox_inventory's shops.lua is changed. This script only adds a check when someone buys.
-- Anything NOT listed below stays open to everyone, exactly like before.
--
-- After a change: save, then restart fp_blackmarket_tiers.
-- =============================================================================

Config = {}

Config.Enabled = true

-- The ox_inventory shop key from resources\[ox]\ox_inventory\data\shops.lua
-- (BlackMarketArms is the one named 'Black Market').
Config.Shop = 'BlackMarketArms'

-- Admins (ace permission below) skip the level check so they can test. Turn yourself
-- into a normal customer while testing with the command:  markettiers   (type it again to go back)
Config.AdminBypass = true
Config.BypassAce = 'fp_progression.admin'

-- Show a short "your Hustler level is N" message when the shop opens (at most once a minute).
Config.NotifyOnOpen = true

-- The command players use to see what unlocks where.
Config.Command = 'marketlevels'

Config.ServerName = 'Rank & File'

-- ---------------------------------------------------------------------------
-- The tiers. The FIRST rule that matches an item is used.
-- ---------------------------------------------------------------------------
-- track   = 'HUSTLER', 'WHEELMAN', 'OUTDOORS' or 'LAWMAN'
-- level   = level needed in that track
-- items   = exact item names
-- prefix  = also match every item whose name starts with this
-- minPrice / maxPrice = with prefix: only items in that shop price range (price is per item)
-- label   = text for the /marketlevels menu (optional for item lists)
--
-- Left OPEN on purpose (not listed): lockpick, screwdriverset, lighter, weapon_parts, ammo-9,
-- ammo-45, ammo-shotgun, weed seeds and supplies, ephedrine, coca_leaf, boosting_laptop,
-- boosting_toolkit. New players need those to get started.

Config.Tiers = {
    { track = 'HUSTLER', level = 2,  items = { 'at_flashlight', 'weapon_tint_black' } },

    { track = 'HUSTLER', level = 3,  items = {
        'advancedlockpick', 'electronickit', 'WEAPON_SNSPISTOL', 'at_clip_extended_pistol',
        'weapon_tint_green', 'weapon_tint_pink', 'weapon_tint_army', 'weapon_tint_lspd', 'weapon_tint_orange',
    } },

    -- expert_lockpick = the home break-in tool (fp_breakin), Hustler level 4
    { track = 'HUSTLER', level = 4,  items = { 'thermite', 'trojan_usb', 'at_grip', 'expert_lockpick' } },
    { track = 'HUSTLER', level = 4,  prefix = 'at_skin_', maxPrice = 2500, label = 'Weapon finishes ($2,500 range)' },

    { track = 'HUSTLER', level = 5,  items = { 'WEAPON_VINTAGEPISTOL', 'WEAPON_SAWNOFFSHOTGUN', 'at_clip_extended_smg' } },

    { track = 'HUSTLER', level = 6,  items = { 'drill', 'WEAPON_STICKYBOMB', 'at_scope_small' } },
    { track = 'HUSTLER', level = 6,  prefix = 'at_skin_', maxPrice = 4000, label = 'Weapon finishes ($4,000 range)' },

    { track = 'HUSTLER', level = 8,  items = {
        'WEAPON_MICROSMG', 'at_scope_macro', 'at_clip_extended_rifle', 'weapon_tint_gold', 'weapon_tint_platinum',
    } },
    { track = 'HUSTLER', level = 8,  prefix = 'at_skin_', maxPrice = 5000, label = 'Weapon finishes ($5,000 range)' },

    { track = 'HUSTLER', level = 10, items = { 'WEAPON_DAGGER', 'WEAPON_CERAMICPISTOL', 'ammo-rifle', 'ammo-rifle2' } },

    { track = 'HUSTLER', level = 12, items = { 'WEAPON_COMPACTRIFLE', 'at_suppressor_light' } },
    { track = 'HUSTLER', level = 12, prefix = 'at_skin_', maxPrice = 7500, label = 'Weapon finishes ($7,500 range)' },

    -- The $25,000 boosting unit is a Wheelman thing. The laptop and toolkit stay open so anyone can start boosting.
    { track = 'WHEELMAN', level = 5, items = { 'boosting_unit' } },
}

-- What the dealer says when you try to buy something you have not unlocked yet.
-- %s = track name, %d = level needed, %d = your level
Config.Messages = {
    locked = 'The dealer shakes their head. "Not yet. Come back when you are %s level %d." (You are level %d.)',
    opened = 'Black Market - Hustler level %d, Wheelman level %d. Locked items say what level they need when you try to buy.',
}

-- ---------------------------------------------------------------------------
-- FiveM Project: 2026-12-04 "Sell to the dealer" - the Black Market buys STOLEN goods only
-- ---------------------------------------------------------------------------
-- Only items marked Stolen (ox_inventory metadata.stolen = true, from house robberies and
-- pickpocketing) can be sold here. Clean jewelry is not bought here; it goes to the pawnshop or
-- the Jewel Buyer. Prices are about 30% of the Jewel Buyer price, paid in dirty money (black_money).
-- Spots must match the BlackMarketArms locations in resources\[ox]\ox_inventory\data\shops.lua.
Config.Fence = {
    Enabled = true,
    Currency = 'black_money',
    ServerDistance = 5.0,
    ZoneSize = vec3(1.5, 1.5, 2.4),
    Spots = {
        { coords = vec3(309.09, -913.75, 56.46),  label = 'Alta rooftop (original)' },
        { coords = vec3(106.24, -1280.32, 29.24), label = 'Back alley behind the Vanilla Unicorn, Strawberry (same contact as the money launderer)' },
        { coords = vec3(960.78, -216.25, 75.25),  label = 'East Vinewood, at the truck-robbery dealer' },
    },
    Prices = {                    -- dirty money per stolen item (Jewel Buyer clean price in brackets)
        goldchain = 25,           -- (80)
        diamond_ring = 65,        -- (215)
        rolex = 60,               -- Golden Watch (200)
        ['10kgoldchain'] = 75,    -- (250)
    },
}

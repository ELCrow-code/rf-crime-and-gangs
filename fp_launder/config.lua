--[[
    fp_launder - configuration
    ==========================
    Everything you might want to change lives in this file. After editing it,
    restart the resource: in the txAdmin live console type
        ensure fp_launder
    (or just restart the whole server from txAdmin).

    Money amounts are in dollars, times are noted next to each setting.
]]

Config = {}

-- Print extra info to the server console while testing.
Config.Debug = false

---------------------------------------------------------------------------
-- WHICH ITEMS COUNT AS DIRTY MONEY
---------------------------------------------------------------------------
-- On this server the bank robberies (Fleeca, Paleto, Pacific) pay out the
-- 'black_money' item ("Dirty Money"). One item = $1, so 25,000 black_money
-- is $25,000 of dirty money.
-- If you ever add another dirty-money item, add another line here. Items
-- that don't exist in ox_inventory/data/items.lua are skipped automatically.
Config.DirtyItems = {
    { item = 'black_money', label = 'Dirty Money' },
}

---------------------------------------------------------------------------
-- THE LAUNDERING SPOTS
---------------------------------------------------------------------------
-- There are NO map blips on purpose - players have to know where the
-- contacts are. Each entry uses the same format: a hidden ped you
-- third-eye, with a street name used on the police tip-off.
--
-- To add or move a spot: stand where you want the contact, type
-- /aicoords (from fp_aicrime, admins only), and paste the copied
-- vec4(...) below. The ped is snapped to the ground automatically,
-- so the height (z) only needs to be roughly right.
--
-- FiveM Project: new Paleto, Sandy, La Mesa and docks coords are
-- placed at known ground-level map positions near existing server
-- spots, then offset so peds do not overlap other NPCs. They have
-- not been walked in-game yet.
Config.Locations = {
    {
        coords = vec4(106.24, -1280.32, 29.24, 300.0), -- x, y, z, heading (the way the ped faces)
        street = 'Back alley behind the Vanilla Unicorn', -- text shown on the police alert
    },
    -- FiveM Project: Paleto Bay, behind The Hen House (unverified in-game)
    {
        coords = vec4(-310.85, 6272.40, 31.49, 135.0),
        street = 'Behind The Hen House, Paleto Bay',
    },
    -- FiveM Project: Sandy Shores, Yellow Jack Inn parking (unverified in-game)
    {
        coords = vec4(1990.65, 3047.25, 47.21, 330.0),
        street = 'Parking lot behind the Yellow Jack Inn, Sandy Shores',
    },
    -- FiveM Project: La Mesa under the freeway, offset from the turf corner (unverified in-game)
    {
        coords = vec4(762.40, -1068.90, 22.10, 280.0),
        street = 'Under the freeway overpass, La Mesa',
    },
    -- FiveM Project: Elysian Island docks, offset from the shared gang lot (unverified in-game)
    {
        coords = vec4(163.80, -3132.55, 5.90, 90.0),
        street = 'Warehouse lot, Elysian Island docks',
    },
}

-- FiveM Project: kept so anything still reading the old single-spot field works
Config.Location = Config.Locations[1]

-- The contact standing at each spot. Any normal ped model works; this one
-- is a guy in a suit. (Don't use police models - qbx_smallresources blocks them.)
Config.Ped = {
    model = 'a_m_y_business_03',
    scenario = 'WORLD_HUMAN_SMOKING', -- idle animation, set to false for none
    spawnDistance = 60.0,             -- the ped only exists while a player is this close
}

-- How close you must be to use a spot. The server checks this too.
Config.TargetDistance = 2.0   -- ox_target reach (third eye)
Config.MaxDistance = 5.0      -- server-side check from the nearest spot

---------------------------------------------------------------------------
-- THE DEAL
---------------------------------------------------------------------------
Config.MinAmount = 1000       -- smallest wash per visit
-- FiveM Project: no per-visit cap (was 25000). Set a number to restore a cap.
Config.MaxAmount = false
Config.Rate = 0.70            -- you get back 70% as clean money ($10,000 dirty -> $7,000 clean)
Config.PayAccount = 'cash'    -- 'cash' (in your pocket) or 'bank'

-- How long the wash takes. Scales with the amount: MinAmount takes
-- MinSeconds, amounts at or above ScaleAmount take MaxSeconds.
-- Moving away cancels it.
Config.Progress = {
    MinSeconds = 10,
    MaxSeconds = 20,
    ScaleAmount = 25000,      -- FiveM Project: duration scale only, not a wash cap
    CancelDistance = 1.5,     -- walk further than this (metres) and the wash is cancelled
}

-- Wait between washes, per character (in minutes). Survives relogging.
Config.CooldownMinutes = 1 -- FiveM Project: solo test (was 5)

-- On-duty police needed before the launderer will deal. 0 = always open,
-- which suits a small group of friends.
Config.MinCopsOnDuty = 0

---------------------------------------------------------------------------
-- POLICE TIP-OFF
---------------------------------------------------------------------------
-- Each wash has a chance of sending a ps-dispatch alert to on-duty cops.
Config.Dispatch = {
    Enabled = true,
    Chance = 25,               -- percent chance per wash (0 to 100)
    PoliceJobType = 'leo',     -- Qbox job type for police, bcso and sasp
    message = 'Suspicious money exchange',
    code = '10-90',
    codeName = 'suspicioushandoff', -- ps-dispatch alert style (blip/sound)
    icon = 'fas fa-money-bill-wave',
    priority = 2,              -- 1 = urgent (red), 2 = normal
    information = 'Caller reports a large amount of cash changing hands.',
}

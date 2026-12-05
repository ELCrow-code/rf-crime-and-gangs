-- FiveM Project: gang missions for quiet hours
-- After you edit this file, Restart fp_gangmissions (or the whole server) to apply.
-- Start a mission with /gangmission, or use the target at a gang hangout.
-- One mission at a time. Fails on death or timeout.

Config = {}

Config.Debug = false
Config.Enabled = true

-- Seconds a player must wait after finishing (or failing) before starting another.
Config.CooldownSeconds = 20 -- FiveM Project: solo test (was 180)

-- How long the player has to finish, in seconds, by mission type.
Config.Timeout = {
    delivery = 12 * 60,
    turf = 8 * 60,
    steal = 12 * 60,
}

-- Seconds the player must stay in the turf zone. AI peds will push them out.
Config.TurfHoldSeconds = 90
Config.TurfRadius = 18.0
Config.TurfLeaveGrace = 8 -- seconds they can step out before the mission fails
Config.TurfPeds = 3

-- Cash payout ranges and the fp_gangs XP action name (must exist in fp_gangs/config.lua Config.XP).
Config.Rewards = {
    delivery = { min = 400, max = 700, xp = 'gang_delivery' },
    turf     = { min = 500, max = 900, xp = 'gang_turf' },
    steal    = { min = 600, max = 1000, xp = 'gang_steal' },
    account  = 'cash',
}

-- Hangouts where members can start a mission with ox_target (Left Alt).
-- Player-made gangs can always use /gangmission from anywhere.
Config.BossSpots = {
    { gang = 'ballas',    label = 'Ballas hangout',    coords = vec4(85.99, -1958.40, 20.75, 320.0) },
    { gang = 'families',  label = 'Families hangout',  coords = vec4(-16.24, -1430.50, 31.10, 90.0) },
    { gang = 'vagos',     label = 'Vagos hangout',     coords = vec4(331.55, -2042.40, 20.89, 140.0) },
    { gang = 'lostmc',    label = 'Lost MC clubhouse', coords = vec4(982.24, -126.40, 74.07, 60.0) },
    { gang = 'cartel',    label = 'Cartel ranch',      coords = vec4(1408.20, 1147.50, 114.33, 90.0) },
    { gang = 'triads',    label = 'Little Seoul',      coords = vec4(-672.30, -883.50, 24.50, 0.0) },
}

-- Delivery: pick up a package, take it to the drop.
Config.Delivery = {
    pickups = {
        vec4(155.2, -1308.6, 29.20, 150.0),   -- Strawberry
        vec4(-47.8, -1757.5, 29.42, 50.0),    -- Davis 24/7 alley
        vec4(1130.4, -982.5, 46.42, 270.0),   -- Murrieta Heights
        vec4(-70.5, -1823.0, 26.94, 230.0),   -- Forum Dr
        vec4(255.0, -44.5, 69.94, 70.0),      -- Vinewood
        vec4(1143.8, -299.6, 68.95, 280.0),   -- Mirror Park
        vec4(-1194.5, -1180.2, 7.69, 110.0),  -- Vespucci
        vec4(1960.8, 3740.3, 32.34, 210.0),   -- Sandy Shores
    },
    drops = {
        vec4(452.6, -1463.9, 29.29, 190.0),
        vec4(139.4, -2198.6, 6.03, 0.0),
        vec4(-552.2, -1698.4, 19.24, 210.0),
        vec4(967.8, -1828.5, 31.24, 80.0),
        vec4(-317.8, -2778.5, 5.00, 230.0),
        vec4(1732.6, 3294.2, 41.22, 195.0),
        vec4(-219.4, 6254.1, 31.49, 40.0),
    },
}

-- Turf corners the player has to hold against AI peds.
Config.TurfSpots = {
    { label = 'Grove Street corner',     coords = vec4(-11.8, -1825.4, 25.35, 140.0) },
    { label = 'Forum Drive corner',      coords = vec4(-150.4, -1623.6, 33.65, 230.0) },
    { label = 'Jamestown Street',        coords = vec4(282.6, -2002.8, 20.20, 50.0) },
    { label = 'Cypress Flats',           coords = vec4(860.4, -2115.8, 30.54, 0.0) },
    { label = 'La Mesa under the freeway', coords = vec4(741.5, -1052.5, 22.00, 90.0) },
    { label = 'Vespucci Canals',         coords = vec4(-1010.0, -1060.0, 2.15, 30.0) },
    { label = 'Sandy Shores liquor',     coords = vec4(1955.4, 3765.8, 32.20, 30.0) },
    { label = 'Paleto forest alley',     coords = vec4(-30.6, 6457.8, 31.45, 220.0) },
}

Config.TurfModels = {
    'g_m_y_ballasout_01',
    'g_m_y_famca_01',
    'g_m_y_mexgoon_01',
    'g_m_y_lost_01',
    'g_m_y_salvagoon_01',
}

-- Steal a van and bring it to a garage. Built-in gangs use their own garage;
-- player-made gangs use one of the shared lots.
Config.Steal = {
    vanModel = 'burrito3',
    spawns = {
        vec4(126.8, -1068.4, 29.19, 70.0),
        vec4(404.2, -1643.6, 29.29, 230.0), -- impound area
        vec4(-420.6, -2172.8, 10.32, 0.0),
        vec4(952.4, -1488.6, 30.36, 90.0),
        vec4(1707.8, 3282.6, 41.15, 215.0),
        vec4(-219.8, 6256.4, 31.49, 50.0),
        vec4(-50.4, -1110.6, 26.44, 70.0),
        vec4(213.6, -2972.4, 5.93, 270.0),
    },
    garages = {
        ballas   = vec4(84.6, -1972.8, 20.75, 320.0),
        families = vec4(-25.6, -1435.8, 30.65, 180.0),
        vagos    = vec4(326.4, -2029.6, 20.96, 320.0),
        lostmc   = vec4(971.2, -129.5, 74.27, 140.0),
        cartel   = vec4(1414.8, 1117.4, 114.84, 90.0),
        triads   = vec4(-666.8, -873.6, 24.50, 270.0),
        shared   = vec4(156.4, -3102.6, 5.90, 270.0), -- Elysian Island lot
    },
}

Config.Admin = {
    Ace = 'admin',
}

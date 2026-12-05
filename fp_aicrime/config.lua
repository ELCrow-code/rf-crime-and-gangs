--[[
    fp_aicrime - configuration
    ==========================
    Everything you might want to tweak lives in this file. After changing it,
    restart the resource from txAdmin (or type `ensure fp_aicrime` in the
    txAdmin live console) for the changes to take effect.

    Distances are in metres, times are noted next to each setting.
    Coordinates are vec4(x, y, z, heading). Stand somewhere in game and type
    /aicoords (admins only) to print your current position in this format.
]]

Config = {}

-- Print extra info to the server console (F8 on clients) while testing.
Config.Debug = false

-- Master switch. You can also flip this live with /aicrime on | off.
Config.Enabled = true

-- FiveM Project: 2026-11-29 — pause NEW ambient world events once this many
-- players are connected. Running events finish or get cleared as usual, and
-- events start again when the count drops below this. Player-started jobs
-- (qbx_truckrobbery, store/bank heists, nek_chopshop) are not affected.
-- /aicall still works above the cap so you can test.
Config.MaxPlayers = 15 -- FiveM Project 2026-12-04: was 30

---------------------------------------------------------------------------
-- WHO COUNTS AS POLICE
---------------------------------------------------------------------------
-- Qbox gives police, bcso and sasp the job type 'leo'. Only on-duty officers
-- get the alerts and the payouts. World events can start with nobody on duty
-- so a quiet civilian or criminal server still has fights; if any officers
-- are on duty they still get a ps-dispatch alert.
Config.PoliceJobType = 'leo'

---------------------------------------------------------------------------
-- HOW OFTEN CALLS HAPPEN
---------------------------------------------------------------------------
Config.Scheduler = {
    MinMinutes = 15,    -- shortest wait between two calls -- FiveM Project 2026-12-04 (was 2)
    MaxMinutes = 30,    -- longest wait between two calls -- FiveM Project 2026-12-04 (was 4)
    -- FiveM Project: 2026-11-29 — 0 so world events run on a quiet server.
    -- Types with requireCops = true still use this as a floor.
    MinCops = 0,
    MaxActive = 2,      -- most incidents that can be running at the same time
    RetrySeconds = 60,  -- if no safe spot was found, try again after this long
}

-- How likely each call type is to be picked (bigger number = more common).
-- Set a weight to 0 to switch that call type off.
Config.TypeWeights = {
    store   = 20,  -- armed store robbery
    chase   = 15,  -- stolen car chase
    gang    = 15,  -- gang shootout (Ballas / Families / Vagos)
    bank    = 8,   -- bank heist with a crew
    drugs   = 12,  -- drug deal bust
    -- FiveM Project: 2026-11-29 — new world events
    mug     = 20,  -- street mugging, sometimes a store
    truck   = 10,  -- AI armored-truck ambush (not the player truck job)
    carjack = 15,  -- carjack threat or unowned-car theft
    -- FiveM Project: 2026-12-04 — police raid. Weight 0 so the timed scheduler never picks it.
    -- Only a Sergeant or higher starts one (command: raid). See Config.Raid.
    raid    = 0,
}

---------------------------------------------------------------------------
-- WHERE CALLS ARE ALLOWED TO SPAWN
---------------------------------------------------------------------------
Config.Spawning = {
    MinPlayerDistance = 150.0, -- never spawn closer than this to ANY player (so nobody sees peds pop in)
    MinIncidentSpacing = 250.0,-- keep two incidents at least this far apart
    PreferCopRange = 2500.0,   -- prefer spots within this distance of an on-duty cop (keeps drives reasonable)
    -- FiveM Project: 2026-11-29 — when no cops are on, prefer spots near any player
    PreferPlayerRange = 2500.0,
}

---------------------------------------------------------------------------
-- HOW AN INCIDENT PLAYS OUT
---------------------------------------------------------------------------
Config.Incident = {
    -- When an officer gets this close, the suspects "notice" the police:
    -- fighters open fire, runners run, and the rest give up.
    EngageDistance = 90.0,
    -- Officers who come within this distance of the scene (or a suspect)
    -- count as responders and share the payout.
    ResponderRadius = 150.0,

    -- A suspect counts as having escaped when they are this far from the
    -- original scene AND this far from every on-duty officer.
    EscapeFromScene = 350.0,
    EscapeFromCops = 400.0,

    TimeoutMinutes = 10,      -- incident is cleaned up after this long...
    ExtendMinutes = 5,        -- ...unless officers are still right on top of it (adds up to this much extra time)

    CleanupDelaySeconds = 60, -- after a call is resolved, bodies/cars are removed after this long (waits if a player is still at a leftover car)
    DeadHealth = 100,         -- a ped at or below this health counts as down (GTA peds die below ~100)
}

---------------------------------------------------------------------------
-- MIXED DIFFICULTY: WHAT EACH SUSPECT DOES
---------------------------------------------------------------------------
-- Every suspect rolls one of these when the call spawns:
--   fight     = armed, shoots at police
--   flee      = runs away on foot (or drives off if they have a car)
--   surrender = puts hands up when police arrive and can be detained
-- Each call type below can override these weights.
Config.DefaultBehaviour = { fight = 45, flee = 35, surrender = 20 }

-- While running away on foot, a suspect may give up when an officer catches
-- up with them (gets within GiveUpDistance). One roll per suspect.
Config.GiveUp = {
    AimSeconds = 3.0,        -- FiveM Project: a surrendering suspect only gives up after being aimed at this long
    AimRange = 40.0,
    ApproachDistance = 10.0, -- FiveM Project: an on-duty officer this close for AimSeconds also counts
    FleeDistance = 4.0,      -- metres
    FleeChance = 40,         -- % chance a caught runner gives up -- FiveM Project (was 25; earlier 50)
    WoundedHealth = 140,     -- a fighter whose health drops below this...
    WoundedChance = 15,      -- ...has this % chance to drop the gun and surrender (one roll)
}

-- FiveM Project: fleeing NPCs on foot tire out after a short sprint so
-- officers can catch them. They keep running (they do not surrender from
-- this); tackle and aim surrender stay as they were.
Config.FootStamina = {
    Enabled = true,
    SprintMinSeconds = 15,    -- they sprint at full speed at least this long
    SprintMaxSeconds = 25,    -- ...and at most this long (picked at random in between)
    TiredBlend = 1.8,         -- once tired: max move blend (2.0 = run, 3.0 = sprint)
    TiredRate = 0.75,         -- once tired: movement rate (1.0 = normal)
    GaspChance = 25,          -- % chance of a short extra slow-down while tired
    GaspSeconds = 2.5,        -- how long a gasp lasts
    GaspBlend = 1.15,         -- walk / slow jog during a gasp
    GaspRate = 0.55,
    GaspCooldownSeconds = 8,  -- minimum time between gasps
}

-- FiveM Project: a foot runner who has covered this many metres since they
-- started fleeing on foot stops and surrenders (hands up, cuffable). This is
-- the path distance they traveled, not how far they are from the officer.
-- Stamina still only slows them; close-range, aim, wounded, and taser
-- surrender stay as they were. Set to 0 to disable.
Config.FootGiveUpDistance = 200.0

---------------------------------------------------------------------------
-- DETAINING SURRENDERED SUSPECTS
---------------------------------------------------------------------------
-- Officers hold Left Alt (third eye) on a suspect with their hands up and
-- pick "Detain suspect". The suspect is cuffed and taken away shortly after.
Config.Arrest = {
    Distance = 2.5,             -- how close you must be (third eye range)
    DurationMs = 3500,          -- how long the cuffing progress bar takes
    RequireHandcuffs = false,   -- true = officer needs the handcuffs item below
    HandcuffItem = 'handcuffs',
    DespawnSeconds = 25,        -- cuffed suspect is "transported" (deleted) after this long
}

---------------------------------------------------------------------------
-- PAYOUTS
---------------------------------------------------------------------------
Config.Rewards = {
    Enabled = true,
    Account = 'bank',          -- 'bank' or 'cash'
    -- Paid to every on-duty responder when a call is resolved
    -- (all suspects down, detained or escaped) with at least one suspect
    -- killed or detained. Calls that time out pay nothing.
    PerIncident = {
        store   = 400,
        chase   = 500,
        gang    = 600,
        bank    = 1000,
        drugs   = 350,
        -- FiveM Project: 2026-11-29
        mug     = 350,
        truck   = 800,
        carjack = 400,
        raid    = 0,   -- FiveM Project: 2026-12-04 — raids pay when the stash is searched (Config.Raid.Payout)
    },
    ArrestBonus = 150,         -- extra paid straight away to the officer who detains a suspect
}

---------------------------------------------------------------------------
-- RELATIONSHIP GROUPS (who hates whom)
---------------------------------------------------------------------------
-- These are our OWN groups, so qbx_density (which makes the game's built-in
-- gang groups friendly to players) does not calm our criminals down.
Config.Groups = {
    robbers  = 'FP_AICRIME_ROBBERS', -- store robbers, bank crew, car thieves, dealers
    ballas   = 'FP_AICRIME_BALLAS',
    vagos    = 'FP_AICRIME_VAGOS',
    families = 'FP_AICRIME_FAMILIES', -- FiveM Project: 2026-11-29
    guards   = 'FP_AICRIME_GUARDS',   -- FiveM Project: armored-truck security
    passive  = 'FP_AICRIME_PASSIVE',  -- suspects who will surrender (never shoot first)
}
-- true = armed suspects attack any player who comes close (not only cops).
-- false = they only defend themselves until they are shot at.
Config.HatePlayers = true

---------------------------------------------------------------------------
-- HOSTAGE PROMPT (gang shootouts only)
---------------------------------------------------------------------------
-- FiveM Project: 2026-11-29 — a short "held at gunpoint" prompt. The player
-- can always move, shoot, or walk away. Press E to resist, or wait it out.
-- Never freezes or soft-locks the player. One roll per player per shootout.
Config.Hostage = {
    Enabled = true,
    Radius = 8.0,            -- metres from a fighting gang ped
    Chance = 25,             -- % chance on first close approach
    TimeoutSeconds = 8,      -- auto-clears after this long
    CooldownSeconds = 60,    -- same player will not be prompted again this soon
}

---------------------------------------------------------------------------
-- POLICE RAID
-- FiveM Project: 2026-12-04 — raid settings
---------------------------------------------------------------------------
-- A planned raid on an AI gang hideout (never a player home). Police grades
-- are 0 Recruit, 1 Officer, 2 Sergeant, 3 Lieutenant, 4 Chief. Anyone on duty
-- can JOIN a raid, but only MinGrade or higher, on duty, can START one.
-- Start it in game with the `raid` command (no slash in the F8 console / txAdmin).
-- It counts toward Config.Scheduler.MaxActive, and its TypeWeights entry stays 0.
Config.Raid = {
    Enabled = true,
    Command = 'raid',
    Jobs = { police = true, bcso = true, sasp = true }, -- LSPD, BCSO, SASP (job names)
    MinGrade = 2,                  -- 2 = Sergeant
    CooldownMinutes = 20,          -- after any raid starts, nobody can start another for this long
    HideoutCooldownMinutes = 45,   -- the same hideout cannot be raided again for this long
    TimeoutMinutes = 15,           -- a raid that is not cleared by then fails (normal calls use Config.Incident.TimeoutMinutes)
    StashMinutes = 10,             -- once the area is clear, the stash can be searched for this long
    SearchMs = 8000,               -- search progress bar length
    SearchDistance = 6.0,          -- server check: officer must be this close to the stash
    Account = 'bank',
    Payout = 900,                  -- paid to the officer who searches the stash
    DetentionBonus = 150,          -- extra, paid with the payout when at least one gang member was detained
}

---------------------------------------------------------------------------
-- CALL TYPES
---------------------------------------------------------------------------
-- For each type:
--   models     ped models picked at random
--   weapons    weapons picked at random for armed suspects (all exist in game build 3258)
--   armour     0-100 body armour
--   health     max health (200 is a normal ped)
--   accuracy   0-100, how well they shoot
--   behaviour  overrides Config.DefaultBehaviour for this type
--   dispatch   what the ps-dispatch alert looks like (codeName must exist in
--              ps-dispatch/shared/config.lua Config.Blips, which gives the blip)
--   requireCops  true = scheduler waits for MinCops (default false)
Config.Types = {
    store = {
        label = 'Armed Store Robbery',
        suspects = { min = 1, max = 3 },
        models = { 'g_m_y_strpunk_01', 'g_m_y_strpunk_02', 'a_m_y_methhead_01', 'g_m_y_lost_02', 'a_m_m_hillbilly_01' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_SNSPISTOL', 'WEAPON_SAWNOFFSHOTGUN', 'WEAPON_MICROSMG' },
        armour = 0, health = 200, accuracy = 30,
        behaviour = { fight = 45, flee = 35, surrender = 20 }, -- FiveM Project (was 40/35/25)
        dispatch = { code = '10-90', codeName = 'storerobbery', icon = 'fas fa-store', priority = 1 },
    },
    chase = {
        label = 'Stolen Vehicle - Reckless Driver',
        vehicles = { 'sultan', 'buffalo', 'dominator', 'elegy2', 'jester', 'kuruma', 'feltzer2' },
        models = { 'g_m_y_famfor_01', 'a_m_y_stbla_02', 'g_m_y_mexgoon_02', 'a_m_y_beachvesp_01' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_MICROSMG' },
        passengerChance = 50,       -- % chance of an armed passenger who shoots from the car
        armour = 0, health = 200, accuracy = 25,
        -- what the driver does when the car is wrecked or stuck
        bailout = { fight = 30, flee = 50, surrender = 20 },
        idleSpeed = 14.0,           -- m/s while cruising before police show up (~30 mph)
        fleeSpeed = 45.0,           -- m/s top speed while fleeing (~100 mph)
        -- GTA driving style flags. 1074528293 = rushed, ignores lights, overtakes.
        fleeDrivingStyle = 1074528293,
        -- FiveM Project: safety net so a chase can never run forever
        maxChaseSeconds = 300,      -- once police have engaged, the chase is ended (car and driver removed) after this long
        ghostGraceSeconds = 15,     -- a car with no driver in the seat is removed after this long (never left driving on its own)
        abandonDistance = 800.0,    -- engaged chase with no player within this many metres...
        abandonSeconds = 60,        -- ...for this long is cleaned up
        updateSeconds = 30,         -- send a "pursuit update" with the car's position this often...
        updateUntilSeen = 80.0,     -- ...until an officer gets this close (and again if they lose it by LostDistance)
        lostDistance = 300.0,
        dispatch = { code = '10-80', codeName = 'vehicletheft', icon = 'fas fa-car-burst', priority = 1 },
    },
    gang = {
        label = 'Gang Shootout',
        perSide = { min = 3, max = 4 },  -- peds on EACH side
        ballasModels = { 'g_m_y_ballaeast_01', 'g_m_y_ballaorig_01', 'g_m_y_ballasout_01' },
        vagosModels = { 'g_m_y_mexgoon_01', 'g_m_y_mexgoon_02', 'g_m_y_mexgoon_03' },
        -- FiveM Project: 2026-11-29 — Families can be a side in turf wars
        familiesModels = { 'g_m_y_famca_01', 'g_m_y_famdnf_01', 'g_m_y_famfor_01' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_MICROSMG', 'WEAPON_COMPACTRIFLE', 'WEAPON_SAWNOFFSHOTGUN', 'WEAPON_MACHINEPISTOL' },
        armour = 25, health = 250,
        accuracy = 15,              -- low so the gangs don't wipe each other out before you arrive
        behaviour = { fight = 75, flee = 20, surrender = 5 },
        dispatch = { code = '10-71', codeName = 'shooting', icon = 'fas fa-gun', priority = 1 },
    },
    bank = {
        label = 'Fleeca Bank Heist',
        suspects = { min = 3, max = 5 }, -- robbers inside (plus one getaway driver)
        models = { 'mp_g_m_pros_01', 's_m_y_blackops_01', 'g_m_m_armgoon_01' },
        weapons = { 'WEAPON_CARBINERIFLE', 'WEAPON_ASSAULTRIFLE', 'WEAPON_SMG', 'WEAPON_PUMPSHOTGUN', 'WEAPON_SPECIALCARBINE' },
        vanModels = { 'burrito3', 'speedo', 'rumpo' }, -- note: 'mule' is blacklisted by qbx_smallresources
        driverModel = 'mp_g_m_pros_01',
        armour = 100, health = 300, accuracy = 40,
        behaviour = { fight = 70, flee = 15, surrender = 15 },
        dispatch = { code = '10-90', codeName = 'bankrobbery', icon = 'fas fa-building-columns', priority = 1 },
    },
    drugs = {
        label = 'Drug Deal in Progress',
        buyers = { min = 1, max = 3 },   -- plus one dealer
        dealerModels = { 'g_m_y_famca_01', 'g_m_y_famdnf_01', 'g_m_y_salvagoon_01' },
        buyerModels = { 'a_m_y_methhead_01', 'a_m_m_tramp_01', 'a_m_y_hippy_01', 'a_f_y_rurmeth_01' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_SNSPISTOL', 'WEAPON_MICROSMG' },
        armour = 0, health = 200, accuracy = 25,
        behaviour = { fight = 35, flee = 45, surrender = 20 }, -- FiveM Project (was 30/45/25)
        dispatch = { code = '10-66', codeName = 'suspicioushandoff', icon = 'fas fa-pills', priority = 2 },
    },
    -- FiveM Project: 2026-11-29 — street mugging (and sometimes a store)
    mug = {
        label = 'Street Robbery',
        suspects = { min = 2, max = 3 },
        models = { 'g_m_y_strpunk_01', 'g_m_y_strpunk_02', 'g_m_y_lost_02', 'a_m_y_methhead_01', 'g_m_y_mexgoon_02' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_SNSPISTOL', 'WEAPON_KNIFE', 'WEAPON_BAT' },
        victimModels = {
            'a_m_y_hipster_01', 'a_f_y_hipster_01', 'a_m_m_business_01', 'a_f_y_business_01',
            'a_m_y_genstreet_01', 'a_f_y_tourist_01', 'a_m_y_hippy_01', 'a_m_m_skater_01',
        },
        armour = 0, health = 200, accuracy = 25,
        behaviour = { fight = 50, flee = 35, surrender = 15 },
        dispatch = { code = '10-31', codeName = 'susactivity', icon = 'fas fa-mask', priority = 2 },
        storeDispatch = { code = '10-90', codeName = 'storerobbery', icon = 'fas fa-store', priority = 1 },
    },
    -- FiveM Project: 2026-11-29 — AI crew hits a Stockade. Separate from qbx_truckrobbery.
    truck = {
        label = 'Armored Truck Ambush',
        truckModel = 'stockade',
        guardModels = { 's_m_m_armoured_01', 's_m_m_security_01' },
        guards = { min = 2, max = 3 }, -- including the driver
        guardWeapons = { 'WEAPON_COMBATPISTOL', 'WEAPON_PUMPSHOTGUN' },
        robberModels = { 'g_m_m_armgoon_01', 'mp_g_m_pros_01', 'g_m_y_lost_02', 'g_m_y_strpunk_01' },
        robbers = { min = 3, max = 4 },
        weapons = { 'WEAPON_MICROSMG', 'WEAPON_PUMPSHOTGUN', 'WEAPON_PISTOL', 'WEAPON_SMG' },
        getawayModels = { 'burrito3', 'gburrito2', 'sultan' },
        armour = 50, health = 250, accuracy = 35,
        behaviour = { fight = 70, flee = 20, surrender = 10 },
        bailout = { fight = 60, flee = 25, surrender = 15 },
        idleSpeed = 16.0,
        fleeSpeed = 28.0,
        fleeDrivingStyle = 1074528293,
        maxSeconds = 360,
        ghostGraceSeconds = 15,
        abandonDistance = 800.0,
        abandonSeconds = 60,
        loot = { item = 'black_money', min = 1500, max = 3000, durationMs = 6000 },
        dispatch = { code = '10-90', codeName = 'vanrobbery', icon = 'fas fa-truck', priority = 1 },
    },
    -- FiveM Project: 2026-11-29 — threaten a player in a car, or steal an unowned decoy
    carjack = {
        label = 'Carjacking in Progress',
        models = { 'g_m_y_mexgoon_02', 'g_m_y_strpunk_01', 'a_m_y_methhead_01', 'g_m_y_lost_02' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_SNSPISTOL', 'WEAPON_KNIFE' },
        vehicles = { 'sultan', 'premier', 'asea', 'oracle', 'buffalo' },
        jackers = { min = 1, max = 2 },
        armour = 0, health = 200, accuracy = 25,
        behaviour = { fight = 45, flee = 40, surrender = 15 },
        bailout = { fight = 40, flee = 45, surrender = 15 },
        spawnAhead = 90.0,          -- metres ahead of a player in a vehicle (threat)
        threatTimeoutSeconds = 10,  -- prompt length; the player can always fight or drive off
        minTargetSpeed = 0.0,
        maxTargetSpeed = 35.0,      -- skip highway speeds so the spawn stays useful
        idleSpeed = 14.0,
        fleeSpeed = 35.0,
        fleeDrivingStyle = 1074528293,
        maxSeconds = 240,
        ghostGraceSeconds = 15,
        abandonDistance = 800.0,
        abandonSeconds = 60,
        dispatch = { code = '10-35', codeName = 'carjack', icon = 'fas fa-car', priority = 1 },
        stealDispatch = { code = '10-35', codeName = 'vehicletheft', icon = 'fas fa-car', priority = 2 },
    },
    -- FiveM Project: 2026-12-04 — planned police raid on a gang hideout (started by a Sergeant+, see Config.Raid)
    raid = {
        label = 'Police Raid',
        suspects = { min = 5, max = 7 },
        -- which relationship group each gang uses (see Config.Groups). Lost MC, Cartel and Triads use the generic armed group.
        groups = { ballas = 'ballas', families = 'families', vagos = 'vagos', lostmc = 'robbers', cartel = 'robbers', triads = 'robbers' },
        models = {
            ballas   = { 'g_m_y_ballaeast_01', 'g_m_y_ballaorig_01', 'g_m_y_ballasout_01' },
            families = { 'g_m_y_famca_01', 'g_m_y_famdnf_01', 'g_m_y_famfor_01' },
            vagos    = { 'g_m_y_mexgoon_01', 'g_m_y_mexgoon_02', 'g_m_y_mexgoon_03' },
            lostmc   = { 'g_m_y_lost_01', 'g_m_y_lost_02', 'g_m_y_lost_03' },
            cartel   = { 'g_m_y_salvagoon_01', 'g_m_y_salvagoon_02', 'g_m_y_mexgang_01' },
            triads   = { 'g_m_m_chigoon_01', 'g_m_m_chigoon_02', 'g_m_y_korean_01', 'g_m_y_korlieut_01' },
            default  = { 'g_m_y_famfor_01' },
        },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_MICROSMG', 'WEAPON_COMPACTRIFLE', 'WEAPON_SAWNOFFSHOTGUN', 'WEAPON_MACHINEPISTOL' },
        armour = 50, health = 250, accuracy = 20,
        behaviour = { fight = 75, flee = 10, surrender = 15 },
        dispatch = { code = '10-71', codeName = 'shooting', icon = 'fas fa-shield-halved', priority = 1 },
    },
}

---------------------------------------------------------------------------
-- LOCATIONS
---------------------------------------------------------------------------
-- Positions do not have to be perfect: when the first player gets close,
-- peds are nudged onto the nearest walkable ground and cars onto the
-- nearest road. Use /aicoords in game to grab new spots.
-- 'street' is the text shown on the dispatch alert.
Config.Locations = {
    store = {
        -- inside = by the register (from qbx_storerobbery), outside = near the door
        { street = '24/7, Innocence Blvd',       inside = vec4(24.47, -1344.99, 29.49, 270.0),  outside = vec4(30.5, -1351.5, 29.33, 180.0) },
        { street = 'LTD, Grove St',              inside = vec4(-47.24, -1757.65, 29.53, 50.0),  outside = vec4(-53.5, -1756.5, 29.42, 50.0) },
        { street = 'LTD, Mirror Park Blvd',      inside = vec4(1165.05, -324.49, 69.2, 100.0),  outside = vec4(1158.5, -327.0, 69.2, 100.0) },
        { street = '24/7, Clinton Ave',          inside = vec4(373.14, 328.62, 103.56, 255.0),  outside = vec4(375.5, 321.0, 103.5, 165.0) },
        { street = 'LTD, Ginger St',             inside = vec4(-706.08, -915.42, 19.21, 90.0),  outside = vec4(-712.5, -916.5, 19.21, 90.0) },
        { street = 'Robs Liquor, San Andreas Ave', inside = vec4(-1222.03, -908.32, 12.32, 35.0), outside = vec4(-1225.5, -903.0, 12.3, 35.0) },
        { street = 'Robs Liquor, El Rancho Blvd', inside = vec4(1134.15, -982.53, 46.41, 275.0), outside = vec4(1141.0, -981.0, 46.3, 275.0) },
        { street = '24/7, Route 68 Harmony',     inside = vec4(549.42, 2669.06, 42.15, 95.0),   outside = vec4(543.5, 2672.0, 42.15, 95.0) },
        { street = '24/7, Alhambra Dr Sandy Shores', inside = vec4(1958.96, 3741.98, 32.34, 300.0), outside = vec4(1965.0, 3738.0, 32.3, 300.0) },
        { street = '24/7, Senora Fwy Mount Chiliad', inside = vec4(1728.86, 6417.26, 35.03, 245.0), outside = vec4(1731.5, 6411.0, 35.0, 155.0) },
        { street = '24/7, Barbareno Rd Chumash', inside = vec4(-3244.56, 1000.14, 12.83, 355.0), outside = vec4(-3240.0, 1004.0, 12.5, 355.0) },
        { street = 'Robs Liquor, Route 68',      inside = vec4(1165.9, 2710.81, 38.15, 180.0),  outside = vec4(1166.5, 2703.5, 38.15, 180.0) },
        { street = '24/7, Paleto Bay',           inside = vec4(162.16, 6643.22, 31.68, 225.0),  outside = vec4(161.8, 6634.3, 31.5, 135.0) }, -- FiveM Project: Paleto 24/7 MLO
    },
    chase = {
        { street = 'Olympic Fwy, Strawberry',  start = vec4(200.0, -1200.0, 29.2, 90.0) },
        { street = 'Los Santos Fwy, East Vinewood', start = vec4(900.0, -200.0, 70.0, 150.0) },
        { street = 'Del Perro Fwy, Rockford',  start = vec4(-700.0, -200.0, 37.0, 210.0) },
        { street = 'Great Ocean Hwy, Chumash', start = vec4(-2800.0, 1500.0, 37.0, 30.0) },
        { street = 'Senora Fwy, Grand Senora', start = vec4(2400.0, 2900.0, 49.0, 330.0) },
        { street = 'Palomino Fwy, El Burro',   start = vec4(1400.0, -1800.0, 56.0, 0.0) },
        { street = 'Route 68, Harmony',      start = vec4(500.0, 2650.0, 42.5, 280.0) },
        { street = 'Alhambra Dr, Sandy Shores', start = vec4(1870.0, 3700.0, 33.2, 210.0) },
        { street = 'Paleto Blvd, Paleto Bay', start = vec4(-150.0, 6300.0, 31.3, 315.0) },
    },
    gang = {
        -- two gangs face off around 'center', 'spread' metres either side
        -- FiveM Project: 2026-11-29 — sides lists which two crews show up
        { street = 'Grove St, Davis',            center = vec4(100.5, -1925.5, 20.8, 140.0),  spread = 10.0, sides = { 'families', 'ballas' } },
        { street = 'Jamestown St, Rancho',       center = vec4(331.5, -2036.0, 21.0, 50.0),   spread = 10.0, sides = { 'vagos', 'ballas' } },
        { street = 'Forum Dr, Strawberry',       center = vec4(-132.0, -1580.0, 34.2, 140.0), spread = 9.0,  sides = { 'families', 'ballas' } },
        { street = 'Chamberlain Hills',          center = vec4(-178.0, -1508.0, 32.2, 50.0),  spread = 9.0,  sides = { 'families', 'ballas' } },
        { street = 'Cypress Flats',              center = vec4(885.0, -2170.0, 30.3, 85.0),   spread = 12.0, sides = { 'vagos', 'families' } },
        { street = 'Trailer park, Sandy Shores', center = vec4(1433.0, 3636.0, 34.8, 200.0),  spread = 10.0, sides = { 'vagos', 'ballas' } },
    },
    bank = {
        -- lobby = inside the Fleeca, van = getaway van outside
        { street = 'Fleeca, Vespucci Blvd (Legion Sq)', lobby = vec4(149.8, -1040.5, 29.37, 340.0),  van = vec4(143.5, -1028.0, 29.3, 250.0) },
        { street = 'Fleeca, Hawick Ave (Alta)',         lobby = vec4(314.2, -279.0, 54.17, 340.0),   van = vec4(319.0, -271.5, 53.9, 250.0) },
        { street = 'Fleeca, Hawick Ave (Burton)',       lobby = vec4(-351.5, -49.6, 49.04, 340.0),   van = vec4(-345.5, -41.0, 48.9, 250.0) },
        { street = 'Fleeca, Blvd Del Perro',            lobby = vec4(-1213.0, -330.9, 37.79, 25.0),  van = vec4(-1220.0, -322.5, 37.6, 295.0) },
        { street = 'Fleeca, Great Ocean Hwy',           lobby = vec4(-2962.6, 482.0, 15.70, 85.0),   van = vec4(-2970.5, 476.0, 15.25, 355.0) },
        { street = 'Fleeca, Route 68 Harmony',          lobby = vec4(1175.0, 2706.8, 38.09, 180.0),  van = vec4(1174.5, 2696.5, 37.8, 90.0) },
    },
    drugs = {
        { street = 'Vespucci Canals',         center = vec4(-1010.0, -1060.0, 2.15, 30.0) },
        { street = 'Elysian Island docks',    center = vec4(156.0, -3080.0, 5.9, 270.0) },
        { street = 'La Mesa, under the freeway', center = vec4(741.5, -1052.5, 22.0, 90.0) },
        { street = 'Sandy Shores airfield',   center = vec4(1720.0, 3290.0, 41.2, 195.0) },
        { street = 'Grapeseed',               center = vec4(1700.0, 4800.0, 41.9, 90.0) },
        { street = 'Stab City',               center = vec4(60.0, 3700.0, 39.7, 0.0) },
    },
    -- FiveM Project: 2026-11-29 — street muggings plus a few store hold-ups
    -- (clerks already exist via fp_npcstaff; we do not spawn a second clerk)
    mug = {
        { street = 'Legion Square sidewalk',     style = 'street', center = vec4(195.5, -934.2, 30.69, 140.0) },
        { street = 'Mission Row, south of PD',   style = 'street', center = vec4(415.2, -978.5, 29.45, 270.0) },
        { street = 'Strawberry Ave',             style = 'street', center = vec4(250.4, -1400.6, 30.59, 50.0) },
        { street = 'Davis Ave',                  style = 'street', center = vec4(85.3, -1727.8, 29.29, 320.0) },
        { street = 'Vespucci Blvd',              style = 'street', center = vec4(-580.6, -991.4, 22.18, 90.0) },
        { street = 'Del Perro Pier boardwalk',   style = 'street', center = vec4(-1844.8, -1194.5, 13.02, 240.0) },
        { street = 'Downtown Vinewood',          style = 'street', center = vec4(300.8, 180.5, 104.16, 160.0) },
        { street = 'Mirror Park',                style = 'street', center = vec4(1142.6, -454.7, 66.98, 260.0) },
        { street = 'Little Seoul',               style = 'street', center = vec4(-676.4, -893.2, 24.50, 0.0) },
        { street = 'Sandy Shores, Alhambra Dr',  style = 'street', center = vec4(1961.2, 3741.4, 32.34, 120.0) },
        { street = 'Paleto Blvd',                style = 'street', center = vec4(-141.8, 6350.4, 31.49, 220.0) },
        { street = '24/7, Innocence Blvd',       style = 'store',  inside = vec4(24.47, -1344.99, 29.49, 270.0),  outside = vec4(30.5, -1351.5, 29.33, 180.0) },
        { street = 'LTD, Grove St',              style = 'store',  inside = vec4(-47.24, -1757.65, 29.53, 50.0),  outside = vec4(-53.5, -1756.5, 29.42, 50.0) },
        { street = 'LTD, Ginger St',             style = 'store',  inside = vec4(-706.08, -915.42, 19.21, 90.0),  outside = vec4(-712.5, -916.5, 19.21, 90.0) },
        { street = '24/7, Alhambra Dr Sandy Shores', style = 'store', inside = vec4(1958.96, 3741.98, 32.34, 300.0), outside = vec4(1965.0, 3738.0, 32.3, 300.0) },
    },
    -- FiveM Project: 2026-11-29 — routes kept away from the qbx_truckrobbery
    -- dealer (Popular St) and the Union Depository spawns
    truck = {
        { street = 'Great Ocean Hwy, Chumash',     start = vec4(-3190.0, 1100.0, 20.5, 80.0),  ambush = vec4(-3030.0, 430.0, 16.0, 80.0) },
        { street = 'Senora Fwy, near Sandy',       start = vec4(2550.0, 4260.0, 40.0, 200.0),  ambush = vec4(2170.0, 3450.0, 45.0, 200.0) },
        { street = 'Palomino Fwy, El Burro Heights', start = vec4(1370.0, -2200.0, 60.0, 350.0), ambush = vec4(1290.0, -1730.0, 46.0, 0.0) },
        { street = 'Los Santos Fwy, La Mesa',      start = vec4(900.0, -350.0, 45.0, 180.0),   ambush = vec4(930.0, -900.0, 42.0, 180.0) },
        { street = 'Route 68, west of Harmony',    start = vec4(200.0, 2800.0, 43.0, 280.0),   ambush = vec4(-200.0, 2850.0, 43.0, 270.0) },
        { street = 'Elysian Island docks',         start = vec4(200.0, -2500.0, 6.0, 270.0),   ambush = vec4(-100.0, -2570.0, 6.0, 270.0) },
    },
    -- used when no player in a car is a fair target (unowned decoy car)
    carjack = {
        { street = 'Olympic Fwy, Strawberry',       start = vec4(200.0, -1200.0, 29.2, 90.0) },
        { street = 'Del Perro Fwy, Rockford',       start = vec4(-700.0, -200.0, 37.0, 210.0) },
        { street = 'Palomino Fwy, El Burro',        start = vec4(1400.0, -1800.0, 56.0, 0.0) },
        { street = 'Route 68, Harmony',             start = vec4(500.0, 2650.0, 42.5, 280.0) },
        { street = 'Alhambra Dr, Sandy Shores',     start = vec4(1870.0, 3700.0, 33.2, 210.0) },
        { street = 'Paleto Blvd, Paleto Bay',       start = vec4(-150.0, 6300.0, 31.3, 315.0) },
        { street = 'Vespucci Blvd',                 start = vec4(-580.0, -980.0, 22.2, 90.0) },
        { street = 'Clinton Ave, Downtown Vinewood', start = vec4(380.0, 300.0, 103.0, 165.0) },
    },
    -- FiveM Project: 2026-12-04 — AI gang hideouts for police raids. These are the gang hangouts from
    -- fp_gangmissions (Config.BossSpots), outdoors, none are player homes. center = where the gang stands,
    -- stash = the third-eye "Search stash" spot, radius = how far from center members spread out.
    -- Positions need not be perfect: peds are nudged onto the ground. Use /aicoords to move them.
    raid = {
        { key = 'ballas',   gang = 'ballas',   label = 'Ballas hideout',    street = 'Davis',             center = vec4(85.99, -1958.40, 20.75, 320.0),  stash = vec3(88.5, -1960.5, 20.75),   radius = 6.0 },
        { key = 'families', gang = 'families', label = 'Families hideout',  street = 'Chamberlain Hills', center = vec4(-16.24, -1430.50, 31.10, 90.0),  stash = vec3(-13.5, -1432.5, 31.10), radius = 6.0 },
        { key = 'vagos',    gang = 'vagos',    label = 'Vagos hideout',     street = 'Rancho',            center = vec4(331.55, -2042.40, 20.89, 140.0), stash = vec3(334.0, -2044.5, 20.89),  radius = 6.0 },
        { key = 'lostmc',   gang = 'lostmc',   label = 'Lost MC clubhouse', street = 'East Vinewood',     center = vec4(982.24, -126.40, 74.07, 60.0),   stash = vec3(984.5, -128.5, 74.07),   radius = 6.0 },
        { key = 'cartel',   gang = 'cartel',   label = 'Cartel ranch',      street = 'Vinewood Hills',    center = vec4(1408.20, 1147.50, 114.33, 90.0), stash = vec3(1410.5, 1145.0, 114.33), radius = 7.0 },
        { key = 'triads',   gang = 'triads',   label = 'Triad hideout',     street = 'Little Seoul',      center = vec4(-672.30, -883.50, 24.50, 0.0),   stash = vec3(-670.0, -885.5, 24.50),  radius = 5.0 },
    },
}

---------------------------------------------------------------------------
-- ADMIN COMMANDS (restricted to group.admin)
---------------------------------------------------------------------------
--   /aicall [store|chase|gang|bank|drugs|mug|truck|carjack|raid]
--                                          force a call at the nearest spot (raid: test a raid without the Sergeant check)
--   /aiclear                               remove every AI incident
--   /aicrime [on|off]                      turn random calls on/off (no word = show status)
--   /aicoords                              print your position as a vec4 for this file
Config.Admin = {
    Ace = 'group.admin',
    MinDistance = 60.0, -- /aicall picks the nearest location at least this far from you
}

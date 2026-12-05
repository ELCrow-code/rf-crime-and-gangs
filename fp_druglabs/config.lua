--[[
    fp_druglabs - configuration  (FiveM Project: drugs)
    ======================================================
    Everything you might want to change lives in this file. After editing it,
    type  ensure fp_druglabs  in the txAdmin live console (or restart the server).

    THE LOOP
      1. Buy ingredients
           YouTool (hardware store):   acetone, baking soda, empty baggies, plant food
           Black Market (Pillbox roof): pseudoephedrine, coca leaves, weed seeds, baggies
         ...or steal pseudoephedrine + acetone from the Humane Labs loading dock.
      2. Make it
           Meth lab:    cook (2 pseudoephedrine + 1 acetone) -> Raw Meth Tray
                        bag  (1 tray + 10 baggies)            -> 10 Methamphetamine
           Coke lockup: process (5 coca leaves + 1 acetone)   -> Raw Cocaine
                        cut & bag (1 raw + 1 soda + 10 bags)  -> 10 Bags of Coke
                        cook crack (2 bags of coke + 1 soda)  -> 3 Crack Baggies
         Weed is grown with qbx_weed (plant a seed at home); harvesting already
         puts it into sellable 2g bags (needs empty baggies).
      3. Sell it on street corners: radial menu (F1) > Corner Selling (qbx_drugs).

    There are NO map blips on purpose - players have to find / be told where the
    labs are. Set ShowBlips = true if you want them on the map.

    To move a door or station: stand there, type /aicoords (fp_aicrime, admins
    only) and paste the copied vec4(...) / vec3(...) below.
]]

Config = {}

Config.Debug = false
Config.ShowBlips = false

-- Only these gangs may use the labs (e.g. { 'ballas', 'vagos' }). nil = anyone,
-- which is best while the server is small. Police can always walk in (raids).
Config.AllowedGangs = nil

-- Police job type in Qbox (police, bcso and sasp all use 'leo')
Config.PoliceJobType = 'leo'

-- On-duty cops needed before the labs work. 0 = always open (small friend group).
Config.MinCopsOnDuty = 0

-- How far from a station the server still accepts the result (metres)
Config.MaxDistance = 3.0

---------------------------------------------------------------------------
-- LAB DOORS  (outside = street door, inside = where you appear in the lab)
---------------------------------------------------------------------------
-- 'street' is shown on police alerts. Alerts from inside a lab point cops to
-- the outside door, because the lab interiors are underground.
Config.Labs = {
    meth = {
        label = 'Meth Lab',
        -- Set your own door coords with /aicoords. Do not copy locations from other scripts.
        outside = vec4(0.0, 0.0, 0.0, 0.0), -- street door
        inside  = vec4(0.0, 0.0, 0.0, 0.0), -- where you appear inside the lab
        street  = 'Meth lab street door',
        blip    = { sprite = 499, colour = 1 },
    },
    coke = {
        label = 'Coke Lockup',
        -- Set your own door coords with /aicoords. Do not copy locations from other scripts.
        outside = vec4(0.0, 0.0, 0.0, 0.0), -- street door
        inside  = vec4(0.0, 0.0, 0.0, 0.0), -- where you appear inside the lockup
        street  = 'Coke lockup street door',
        blip    = { sprite = 497, colour = 1 },
    },
}

---------------------------------------------------------------------------
-- POLICE TIP-OFFS  (sent to on-duty cops through ps-dispatch)
---------------------------------------------------------------------------
-- Each station below has its own 'alert' percent. These are the alert styles.
Config.Alerts = {
    lab = {
        message = 'Suspicious chemical smell',
        code = '10-31',
        codeName = 'susactivity',
        icon = 'fas fa-flask',
        priority = 2,
        information = 'Caller reports a strong chemical smell and people coming and going.',
    },
    labFail = {
        message = 'Possible explosion / chemical fire',
        code = '10-70',
        codeName = 'explosion',
        icon = 'fas fa-fire',
        priority = 1,
        information = 'Caller heard a bang and sees smoke coming from a building.',
    },
    theft = {
        message = 'Break-in at Humane Labs',
        code = '10-90',
        codeName = 'humanelabsrobbery',
        icon = 'fas fa-biohazard',
        priority = 1,
        information = 'Security reports someone stealing chemicals from the loading dock.',
    },
}

---------------------------------------------------------------------------
-- STATIONS
---------------------------------------------------------------------------
-- inputs / outputs: item = amount.  duration: seconds.  skill: ox_lib skill
-- check before the progress bar (false = none).  alert: % chance police get
-- tipped off when the step finishes.  failAlert: % chance on a failed skill check.
-- failLose: what a failed skill check costs you (items lost).
-- cooldown (minutes, per character) is optional.
Config.Stations = {
    {
        id = 'meth_cook', lab = 'meth',
        label = 'Cook meth', icon = 'fa-solid fa-fire-burner',
        coords = vec3(0.0, 0.0, 0.0), -- set with /aicoords
        inputs = { ephedrine = 2, acetone = 1 },
        outputs = { meth_tray = 1 },
        duration = 30,
        skill = { 'easy', 'medium', 'easy' },
        failLose = { ephedrine = 2, acetone = 1 },
        failDamage = 15,
        alert = 15, failAlert = 40, alertStyle = 'lab',
        anim = { dict = 'amb@prop_human_bbq@male@base', clip = 'base', flag = 1 },
    },
    {
        id = 'meth_bag', lab = 'meth',
        label = 'Break up & bag meth', icon = 'fa-solid fa-hammer',
        coords = vec3(0.0, 0.0, 0.0), -- set with /aicoords
        inputs = { meth_tray = 1, empty_weed_bag = 10 },
        outputs = { meth = 10 },
        duration = 15,
        skill = false,
        alert = 5, alertStyle = 'lab',
        anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flag = 1 },
    },
    {
        id = 'coke_process', lab = 'coke',
        label = 'Process coca leaves', icon = 'fa-solid fa-leaf',
        coords = vec3(0.0, 0.0, 0.0), -- set with /aicoords
        inputs = { coca_leaf = 5, acetone = 1 },
        outputs = { coke_raw = 1 },
        duration = 25,
        skill = { 'easy', 'medium' },
        failLose = { coca_leaf = 5 },
        failDamage = 0,
        alert = 15, failAlert = 25, alertStyle = 'lab',
        anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flag = 1 },
    },
    {
        id = 'coke_bag', lab = 'coke',
        label = 'Cut & bag cocaine', icon = 'fa-solid fa-scale-balanced',
        coords = vec3(0.0, 0.0, 0.0), -- set with /aicoords
        inputs = { coke_raw = 1, bakingsoda = 1, empty_weed_bag = 10 },
        outputs = { cokebaggy = 10 },
        duration = 15,
        skill = false,
        alert = 5, alertStyle = 'lab',
        anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flag = 1 },
    },
    {
        id = 'crack_cook', lab = 'coke',
        label = 'Cook crack', icon = 'fa-solid fa-fire',
        coords = vec3(0.0, 0.0, 0.0), -- set with /aicoords
        inputs = { cokebaggy = 2, bakingsoda = 1 },
        outputs = { crack_baggy = 3 },
        duration = 20,
        skill = { 'easy' },
        failLose = { bakingsoda = 1 },
        failDamage = 5,
        alert = 10, failAlert = 20, alertStyle = 'lab',
        anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flag = 1 },
    },
    {
        -- Free ingredients, but security calls it in a lot more often.
        id = 'humane_steal', lab = nil,
        label = 'Steal lab chemicals', icon = 'fa-solid fa-biohazard',
        coords = vec3(0.0, 0.0, 0.0), -- set with /aicoords
        street = 'Chemical theft spot',
        inputs = {},
        randomOutputs = { ephedrine = { 2, 4 }, acetone = { 0, 2 } },
        duration = 20,
        skill = { 'easy', 'medium' },
        failLose = {},
        failDamage = 0,
        alert = 40, failAlert = 75, alertStyle = 'theft',
        cooldown = 15,
        anim = { scenario = 'PROP_HUMAN_BUM_BIN' },
    },
}

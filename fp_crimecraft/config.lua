-- FiveM Project: hidden drug/weapon crafting tables
-- Edit this file, then Restart fp_crimecraft (or the whole server) to apply.
-- These tables sit inside the meth lab and coke lockup already used by fp_druglabs.
-- There is no map blip on purpose. Durations are in milliseconds.

Config = {}

Config.Debug = false
Config.InteractDistance = 2.0

-- Tables. coords is the target point; heading is unused (the player stays in place).
Config.Tables = {
    {
        id = 'meth_table',
        label = 'Lab Crafting Table',
        -- Inside the biker meth lab, west side of the main room, away from the cooker and bagging table.
        coords = vec3(1002.45, -3194.85, -38.99),
        heading = 180.0,
    },
    {
        id = 'coke_table',
        label = 'Lab Crafting Table',
        -- Inside the biker coke lockup, southeast corner, away from the processing tables.
        coords = vec3(1100.55, -3198.40, -38.99),
        heading = 0.0,
    },
    -- FiveM Project: Groove St Ballas house (ZeroDazed MLO). recipes = only these ids (no guns).
    -- No spawned prop: Left Alt the map's existing tables. radius is larger so the zone covers them.
    {
        id = 'groovest_coke',
        label = 'Coke Packing Table',
        coords = vec3(79.56, -1961.77, 21.23),
        heading = 73.2,
        radius = 1.5,
        recipes = { 'coke_brick', 'coke_baggy', 'coke_package' },
    },
    {
        id = 'groovest_weed',
        label = 'Weed Packing Table',
        coords = vec3(84.30, -1962.82, 18.65),
        heading = 238.0,
        radius = 1.5,
        recipes = { 'weed_brick', 'joint', 'weed_bags' },
    },
}

-- ingredients: item = count. Any one item in a list (a table of names) can be used.
-- metadata is optional (used so crafted guns have no serial number).
-- gangXP is a key in fp_gangs Config.XP, or false to skip.
Config.Recipes = {
    {
        id = 'weed_brick',
        label = 'Weed Brick',
        description = 'Pack 10 bagged weed (any strain) into a brick for deliveries.',
        ingredients = {
            { items = { 'weed_white-widow', 'weed_skunk', 'weed_og-kush', 'weed_amnesia', 'weed_purple-haze', 'weed_ak47' }, count = 10 },
        },
        output = { item = 'weed_brick', count = 1 },
        duration = 8000,
        gangXP = 'drug_lab',
    },
    {
        id = 'coke_brick',
        label = 'Coke Brick',
        description = 'Pack 10 bags of coke into a brick for deliveries.',
        ingredients = { { item = 'cokebaggy', count = 10 } },
        output = { item = 'coke_brick', count = 1 },
        duration = 8000,
        gangXP = 'drug_lab',
    },
    {
        id = 'coke_baggy',
        label = 'Bag of Coke',
        description = 'Cut and pack raw cocaine into 10 bags (needs baking soda and empty baggies).',
        ingredients = {
            { item = 'coke_raw', count = 1 },
            { item = 'bakingsoda', count = 1 },
            { item = 'empty_weed_bag', count = 10 },
        },
        output = { item = 'cokebaggy', count = 10 },
        duration = 8000,
        gangXP = 'drug_lab',
    },
    {
        id = 'coke_package',
        label = 'Coke Package',
        description = 'Pack 5 bags of coke into a smaller package.',
        ingredients = { { item = 'cokebaggy', count = 5 } },
        output = { item = 'coke_small_brick', count = 1 },
        duration = 8000,
        gangXP = 'drug_lab',
    },
    {
        id = 'joint',
        label = 'Joint',
        description = 'Roll a joint from bagged weed and a rolling paper.',
        ingredients = {
            { items = { 'weed_white-widow', 'weed_skunk', 'weed_og-kush', 'weed_amnesia', 'weed_purple-haze', 'weed_ak47' }, count = 1 },
            { item = 'rolling_paper', count = 1 },
        },
        output = { item = 'joint', count = 1 },
        duration = 5000,
        gangXP = 'drug_lab',
    },
    {
        id = 'weed_bags',
        label = 'Unpack Weed Brick',
        description = 'Break a weed brick back into 10 baggies (uses 10 empty bags).',
        ingredients = {
            { item = 'weed_brick', count = 1 },
            { item = 'empty_weed_bag', count = 10 },
        },
        output = { item = 'weed_white-widow', count = 10 },
        duration = 8000,
        gangXP = 'drug_lab',
    },
    {
        id = 'pistol',
        label = 'Pistol',
        description = 'Assemble an unregistered pistol. Parts are sold at the Black Market; metal comes from the scrap yard.',
        ingredients = {
            { item = 'weapon_parts', count = 1 },
            { item = 'steel', count = 8 },
            { item = 'metalscrap', count = 6 },
            { item = 'plastic', count = 4 },
        },
        output = { item = 'WEAPON_PISTOL', count = 1, metadata = { registered = false } },
        duration = 10000,
        gangXP = 'weapon_craft',
    },
    {
        id = 'sns',
        label = 'SNS Pistol',
        description = 'Assemble an unregistered SNS pistol. Parts are sold at the Black Market; metal comes from the scrap yard.',
        ingredients = {
            { item = 'weapon_parts', count = 1 },
            { item = 'steel', count = 6 },
            { item = 'metalscrap', count = 5 },
            { item = 'plastic', count = 3 },
        },
        output = { item = 'WEAPON_SNSPISTOL', count = 1, metadata = { registered = false } },
        duration = 8000,
        gangXP = 'weapon_craft',
    },
    {
        id = 'microsmg',
        label = 'Micro SMG',
        description = 'Assemble an unregistered Micro SMG. Parts are sold at the Black Market; metal comes from the scrap yard.',
        ingredients = {
            { item = 'weapon_parts', count = 2 },
            { item = 'steel', count = 12 },
            { item = 'metalscrap', count = 10 },
            { item = 'aluminum', count = 6 },
            { item = 'plastic', count = 4 },
        },
        output = { item = 'WEAPON_MICROSMG', count = 1, metadata = { registered = false } },
        duration = 15000,
        gangXP = 'weapon_craft',
    },
    {
        id = 'ammo9',
        label = '9mm Ammo (12)',
        description = 'Pack 12 rounds of 9mm. Copper and scrap come from the scrap yard.',
        ingredients = {
            { item = 'copper', count = 2 },
            { item = 'metalscrap', count = 2 },
        },
        output = { item = 'ammo-9', count = 12 },
        duration = 5000,
        gangXP = false,
    },
    {
        id = 'ammo45',
        label = '.45 Ammo (12)',
        description = 'Pack 12 rounds of .45 ACP. Copper and scrap come from the scrap yard.',
        ingredients = {
            { item = 'copper', count = 3 },
            { item = 'metalscrap', count = 2 },
        },
        output = { item = 'ammo-45', count = 12 },
        duration = 5000,
        gangXP = false,
    },
}

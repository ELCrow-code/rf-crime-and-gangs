-- =============================================================================
-- fp_gangs settings
-- =============================================================================
-- This is the only file you need to edit for prices, XP, levels, and
-- payout bonuses. After you save it, Restart the server (or Restart
-- fp_gangs from txAdmin) for the new numbers to take effect.
--
-- Gangs that already exist, and XP they have already earned, are kept.
-- New XP awards and the bonus on future payouts use the new numbers.
--
-- A few Lua tips if this is new to you:
--   true / false  = on / off
--   Numbers have no quotes:    10000
--   Words (names) use quotes:  'cash'
--   A line starting with -- is a comment and is ignored.
-- =============================================================================

Config = {}

-- Master switch. Set to false to freeze the system: nobody can start a
-- gang from the phone or /creategang, nobody earns gang XP, and no
-- payout bonus is added. Existing gangs and memberships are not deleted.
-- The admin /setgang command is not affected.
Config.Enabled = true

-- Print extra messages to the server console. Leave this false unless
-- you are testing and want to see every XP award and payout bonus.
Config.Debug = false

-- ---------------------------------------------------------------------------
-- Starting a gang
-- ---------------------------------------------------------------------------

-- Cash (or bank) it costs a player to start their own gang. They become
-- the Boss. 0 means it is free.
Config.CreateCost = 10000

-- Where that money is taken from: 'cash' or 'bank'.
Config.CreateAccount = 'cash'

-- Longest a gang invite stays open, in minutes. After this, it expires
-- and the person has to be invited again.
Config.InviteExpiryMinutes = 10

-- Maximum members in one gang, including the Boss. Invites over this
-- number are refused.
Config.MaxMembers = 16

-- Gang name length (what the player types, like "The Kings").
Config.MinNameLength = 3
Config.MaxNameLength = 24

-- Jobs that cannot start a gang or accept an invite. The admin /setgang
-- command can still put anyone in a gang. Job "type" (police, ems) and
-- job "name" (police, bcso, sasp, ambulance) both count.
Config.BlockedJobs = {
    police    = true,
    bcso      = true,
    sasp      = true,
    ambulance = true,
    -- job types:
    ems       = true,
}

-- Extra names that players cannot use for a new gang (on top of the
-- built-in ones: none, ballas, families, vagos, cartel, triads, lostmc).
-- Write them in lower case, no spaces, the same way qbx_core stores them.
Config.ReservedNames = {
    admin  = true,
    staff  = true,
    police = true,
    owner  = true,
    gang   = true,
}

-- ---------------------------------------------------------------------------
-- Ranks (these are the same grades qbx_core already uses for Ballas etc.)
-- ---------------------------------------------------------------------------
-- Do not change the numbers (0, 1, 2, 3) on a live server if players are
-- already in gangs — their saved rank numbers would no longer match.
-- You can rename the ranks. The highest rank with isboss = true is the
-- Boss: they can invite, kick, promote, demote, transfer leadership,
-- and (for player-made gangs) disband the gang.
-- The admin /setgang command uses these same numbers: /setgang [id] [gang] 3
-- is Boss.

Config.Grades = {
    [0] = { name = 'Recruit' },
    [1] = { name = 'Enforcer' },
    [2] = { name = 'Shot Caller' },
    [3] = { name = 'Boss', isboss = true, bankAuth = true },
}

-- ---------------------------------------------------------------------------
-- Levels and payout multipliers
-- ---------------------------------------------------------------------------
-- xp          = total gang XP needed to REACH that level (cumulative).
-- multiplier  = how much criminal cash payouts are multiplied.
--               1.00 = no bonus, 1.15 = a 15% bonus on top of the payout.
--
-- Example: a $1,000 drug sale at level 4 (1.15) pays $1,000 as usual,
-- then the gang bonus adds $150, for $1,150 total.
--
-- Keep this list in order, starting at level 1 with xp = 0.
-- The last row is the maximum level.

Config.Levels = {
    { level = 1,  xp = 0,     multiplier = 1.00 },
    { level = 2,  xp = 200,   multiplier = 1.05 }, -- +5%
    { level = 3,  xp = 500,   multiplier = 1.10 }, -- +10%
    { level = 4,  xp = 900,   multiplier = 1.15 }, -- +15%
    { level = 5,  xp = 1500,  multiplier = 1.20 }, -- +20%
    { level = 6,  xp = 2300,  multiplier = 1.25 }, -- +25%
    { level = 7,  xp = 3300,  multiplier = 1.30 }, -- +30%
    { level = 8,  xp = 4600,  multiplier = 1.35 }, -- +35%
    { level = 9,  xp = 6200,  multiplier = 1.40 }, -- +40%
    { level = 10, xp = 8000,  multiplier = 1.50 }, -- +50% (max)
}

-- ---------------------------------------------------------------------------
-- XP given to the GANG (not the player's personal /xp rank) for each action
-- ---------------------------------------------------------------------------
-- Raise a number to make gangs level up faster from that work.
-- Set a number to 0 to turn that action off (it will give no gang XP).
--
-- These are casual amounts for a smaller server: a new gang can reach
-- level 2 in a short session, and level 10 takes more dedicated work.
-- This is separate from the personal job/gang rank XP that /xp shows
-- (that system is fp_leveling and is not changed).

Config.XP = {
    drug_sale        = 8,   -- selling drugs on a street corner
    drug_delivery    = 20,  -- completing a drug delivery
    drug_lab         = 12,  -- cooking or processing at a drug lab
    store_register   = 10,  -- cracking a store register
    store_safe       = 25,  -- cracking a store safe
    house_loot       = 10,  -- looting a point in a house robbery
    house_pickup     = 10,  -- picking up an item in a house robbery
    bank_open        = 30,  -- opening a bank during a robbery
    bank_locker      = 20,  -- looting a bank locker
    jewelry_cabinet  = 15,  -- smashing a jewelry cabinet
    jewelry_hack     = 20,  -- hacking the jewelry store
    truck_loot       = 25,  -- looting a armored/bank truck
    weed_harvest     = 15,  -- harvesting a weed plant
    scrap_vehicle    = 15,  -- scrapping a listed vehicle at the scrapyard
    launder          = 10,  -- laundering dirty money
    weapon_craft     = 10,  -- assembling a gun at a hidden crafting table (fp_crimecraft)
    gang_delivery    = 25,  -- FiveM Project: fp_gangmissions delivery
    gang_turf        = 35,  -- FiveM Project: fp_gangmissions turf hold
    gang_steal       = 30,  -- FiveM Project: fp_gangmissions steal a van
    gang_event       = 20,  -- FiveM Project: 2026-12-03 fp_phoneevents: reached a world event after a phone alert
}

-- ---------------------------------------------------------------------------
-- Which cash payouts get the gang multiplier
-- ---------------------------------------------------------------------------
-- These are the "reason" tags qbx_core stores when money is added.
-- If a payout has one of these reasons, and the player is in a gang,
-- the bonus is added on top (same cash or bank account as the payout).
-- Do not add 'fp_gangs: payout bonus' here — that would loop.

Config.MoneyReasons = {
    ['sold-cornerdrugs']           = true, -- qbx_drugs street sales
    ['drug-delivery']              = true, -- qbx_drugs deliveries
    ['delivery-drugs-too-late']    = true, -- late drug deliveries
    ['store-register-robbery']     = true, -- store registers (reason added by fp_gangs)
    ['store-safe-robbery']         = true, -- store safes
    ['fp_launder: laundered money'] = true, -- money laundry
}

-- Show a small on-screen message every time the gang earns XP.
-- Level-ups always show a message, even if this is false.
Config.NotifyOnXP = false

-- Tell the player when a payout bonus is added. Only shows if the bonus
-- is at least NotifyBonusMin dollars (so tiny bonuses are not noisy).
Config.NotifyOnBonus = true
Config.NotifyBonusMin = 1

-- Seconds a player must wait before the same action can give XP again.
-- Stops accidental double awards. 2 is plenty.
Config.AwardCooldown = 2

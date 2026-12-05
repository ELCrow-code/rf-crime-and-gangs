# fp_aicrime - AI criminal calls and world events

Random AI crimes around the map: store robberies, stolen car chases,
gang shootouts (Ballas, Families and Vagos), Fleeca bank heists, drug
deals, street muggings, armored-truck ambushes and carjack attempts.

Calls start even with nobody on duty, so a quiet server still has
fights. If any police, BCSO or SASP are on duty they get a ps-dispatch
alert (press E to respond / O for the board). On-duty officers who
handle a call get the payout.

New ambient events pause when 30 players are connected (`Config.MaxPlayers`)
and start again when the count drops. Player-started jobs (the truck
dealer, store/bank heists, chop shop) are not affected.

* All settings: `config.lua` (frequency, difficulty, weapons, payouts, locations, player cap).
* Admin commands (group.admin):
  * `/aicall [store|chase|gang|bank|drugs|mug|truck|carjack]` - start a call at the nearest spot (60 m+ away), sets a waypoint. Works even above the player cap, for testing.
  * `/aiclear` - remove all AI calls
  * `/aicrime on|off` - toggle random calls (no word = status)
  * `/aicoords` - copy your position as a vec4 for config.lua
* Surrendering suspects kneel with hands on head: hold Left Alt on them and pick **Detain suspect**.
* Street robberies: a crew mugs a civilian NPC, or sometimes holds up a store. Step in to stop it. Player inventories are never looted.
* Truck ambush: AI robbers hit a Stockade. Stop them, or take the cash bags from the truck (third eye) once it is open. This is separate from the player truck job.
* Carjack: either a threat against a player in a car (fight or drive away — the car is never taken) or suspects stealing an unowned decoy car you can intercept.
* Gang wars: players can get caught in the crossfire. A short "held at gunpoint" prompt may appear; press E to resist, walk away, or wait it out. You can always move.
* `/aiclear` still wipes every AI incident, including the new types.
* Police raid (FiveM Project: 2026-12-04): a Sergeant or higher (grade 2+, on duty, LSPD/BCSO/SASP) plans a raid on an AI gang hideout. Anyone on duty can join.
  * `raid` opens a menu of hideouts, or `raid ballas`, `raid families`, `raid vagos`, `raid lostmc`, `raid cartel`, `raid triads` starts one directly (type it without a slash in F8, with a slash in chat).
  * All on-duty officers get a dispatch alert, and fp_phoneevents warns gang members and civilians.
  * When every gang member is down, detained or gone, third-eye the stash (blue box blip) and search it: $900 to your bank, plus $150 if a gang member was detained. Open for 10 minutes.
  * Cooldowns: 20 min between any two raids, 45 min per hideout. Counts toward the two-active-incident cap. The timer never picks it (`TypeWeights.raid = 0`); admins can test with `/aicall raid`.
  * Settings: `Config.Raid`, `Config.Types.raid`, `Config.Locations.raid` in `config.lua`.

How it works: the server spawns everything (OneSync) and writes each
suspect's orders into a state bag on the ped. Whichever player's game owns
the ped applies those orders, so the AI keeps working when ownership moves
between players. See the comments at the top of server/main.lua.

# Rank & File: crime, gangs and the black market

AI-driven crime events, home break-ins, player gangs with XP and missions, money laundering, drug labs, crime crafting, pickpocketing, tiered black market and weapon tints.

Part of the Rank & File ("The Nest") FiveM server, built on Qbox. Lua 5.4 resources using ox_lib, ox_inventory, ox_target, oxmysql and qbx_core.

| Resource | What it does | Commands | Depends on |
|---|---|---|---|
| `fp_aicrime` | AI criminal calls and world events (robberies, chases, turf wars, truck ambush, carjack) | `/aicall`, `/aiclear`, `/aicoords`, `/aicrime` | `ox_lib`, `ox_target`, `ps-dispatch`, `qbx_core` |
| `fp_gangs` | Players can start a gang, invite members, earn gang XP, and get higher payouts as the gang levels up. | `/creategang`, `/gangaccept`, `/gangdemote`, `/gangdeny`, `/gangdisband`, `/ganginvite`, `/gangkick`, `/gangleader` | `ox_lib`, `oxmysql`, `qbx_core` |
| `fp_gangmissions` | Gang delivery, turf-hold and steal missions that pay cash and award fp_gangs XP. | `/gangmission`, `/gangmissionclear` | `fp_gangs`, `ox_lib`, `ox_target`, `qbx_core` |
| `fp_launder` | Launder dirty money into clean cash at a hidden spot | - | `ox_inventory`, `ox_lib`, `ox_target`, `qbx_core` |
| `fp_crimecraft` | Hidden tables in the meth lab and coke lockup: pack weed/coke bricks and assemble untraceable guns. | - | `ox_inventory`, `ox_lib`, `ox_target`, `qbx_core` |
| `fp_pickpocket` | Rank & File: pickpocket ambient NPCs with a Space-to-grab timing minigame | - | `ox_inventory`, `ox_lib`, `ox_target` |
| `fp_druglabs` | Meth / coke / crack production with police tip-offs (ps-dispatch). Lab coordinates are blank; set your own in `config.lua`. | - | `bob74_ipl`, `ox_inventory`, `ox_lib`, `ox_target`, `qbx_core` |
| `fp_blackmarket_tiers` | Rank & File: the Black Market sells better gear as your Hustler and Wheelman levels grow (ox_inventory buy hook) | `/markettiers` | `fp_progression`, `ox_inventory`, `ox_lib` |
| `fp_breakin` | Break into locked homes with an Expert Lockpick (Hustler level 4): skill check, snap chance, police dispatch, logs. Also lets business owners lock their own doors. | - | `ox_inventory`, `ox_lib`, `ox_target`, `ox_doorlock`, `qbx_core` |
| `fp_weapontint` | fp_weapontint 2026-11-30. Weapon paint tints as ox_inventory items, sold at the Black Market. | - | `ox_inventory`, `ox_lib` |

## Install

1. Copy the resource folder(s) you want into your server's `resources/` directory.
2. Import any `*.sql` file inside a resource into your database (see that resource's README or `HOW_TO_EDIT.txt`).
3. Add `ensure <resource>` to `server.cfg` after its dependencies (ox_lib, oxmysql, qbx_core and the others listed above).
4. Each resource keeps its tunable numbers in `config.lua`. Edit that, then `restart <resource>`.

## What is not included

No Rockstar / GTA files, no third-party scripts, no downloaded packs, no `server.cfg`, no secrets. Webhooks, passwords and IDs are read from server convars or config at runtime and are not stored here. Sample names in UI previews are made up.

Built by ElCrow (Dominic Gil) with AI assistance.

# fp_druglabs (FiveM Project: drugs)

Meth lab, coke lockup, crack cooking and a chemical theft spot.
Products (`meth`, `cokebaggy`, `crack_baggy`) are sold with qbx_drugs corner selling
(radial menu > Corner Selling). Weed is grown with qbx_weed.

* Everything you might want to change is in `config.lua` (doors, stations, recipes, alert chances).
* Lab door and station coordinates are left at `0, 0, 0` on purpose. Stand at your own spots, type `/aicoords` (from fp_aicrime, admins only), and paste the values into `config.lua`. Do not copy locations from other people's scripts.
* No map blips on purpose (`Config.ShowBlips`).
* Police tip-offs go to on-duty `leo` players through ps-dispatch (fallback: fp_dispatch_bridge).

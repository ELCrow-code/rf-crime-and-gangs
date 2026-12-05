fp_blackmarket_tiers (Rank & File) - FiveM Project
==================================================
Level-gates the Black Market shop (ox_inventory shop 'BlackMarketArms') with an ox_inventory buyItem hook.
Nothing is removed from the shop: locked items stay visible, and a purchase below the needed level is refused
with a message that says which level is needed. If this resource errors or stops, the shop works as before.
Edit config.lua to change tiers. First matching rule wins. Admins (ace fp_progression.admin) bypass; toggle with markettiers.
Player command: marketlevels (shows what each level unlocks).

Tiers (Hustler unless noted)
  L2  flashlight attachment, black tint
  L3  advancedlockpick, electronickit, SNS pistol, extended pistol clip, 5 tints
  L4  thermite, trojan_usb, grip, weapon skins up to $2,500
  L5  Vintage pistol, Sawn-off shotgun, extended SMG clip      | Wheelman L5: boosting_unit
  L6  drill, sticky bomb, small scope, skins up to $4,000
  L8  Micro SMG, macro scope, extended rifle clip, gold/platinum tints, skins up to $5,000
  L10 Dagger, Ceramic pistol, rifle ammo
  L12 Compact rifle, light suppressor, skins up to $7,500
  Always open: lockpick, screwdriverset, lighter, weapon_parts, ammo-9/45/shotgun, weed seeds+supplies,
  ephedrine, coca_leaf, boosting_laptop, boosting_toolkit.
Exports (server): GetUnlocks(track), GetRequirement(item, price)

-- FiveM Project: fp_weapontint server
-- Called by ox_inventory for every weapon_tint_* item (items.lua: server = { export = 'fp_weapontint.useTint' }).
-- 'usingItem' runs before the item is taken (return false = cancel, item kept).
-- 'usedItem' runs after one item was removed, and saves the tint on the gun in hand.

local function notify(src, kind, text)
    TriggerClientEvent('ox_lib:notify', src, { type = kind, description = text })
end

local function tintFor(tint, weaponName)
    return weaponName:upper():find('_MK2', 1, true) and tint.mk2 or tint.normal
end

exports('useTint', function(event, item, inventory, slot, data)
    local tint = Config.Tints[item.name]
    if not tint or not inventory or not inventory.player then return false end
    local src = inventory.id

    local weapon = exports.ox_inventory:GetCurrentWeapon(src)

    if event == 'usingItem' then
        if not weapon then
            notify(src, 'error', 'Hold the gun you want to paint, then use the tint.')
            return false
        end

        local count = lib.callback.await('fp_weapontint:tintCount', src, weapon.name) or 0
        local index = tintFor(tint, weapon.name)
        if count <= 1 or index >= count then
            notify(src, 'error', ('%s cannot take this paint.'):format(weapon.label or weapon.name))
            return false
        end

        if weapon.metadata and weapon.metadata.tint == index then
            notify(src, 'error', 'This gun already has that paint.')
            return false
        end

        return
    elseif event == 'usedItem' then
        if not weapon then return end

        local index = tintFor(tint, weapon.name)
        local metadata = weapon.metadata or {}
        metadata.tint = index
        exports.ox_inventory:SetMetadata(src, weapon.slot, metadata)
        TriggerClientEvent('fp_weapontint:apply', src, weapon.name, index)
        notify(src, 'success', ('Painted %s: %s'):format(weapon.label or weapon.name, tint.label))
    end
end)

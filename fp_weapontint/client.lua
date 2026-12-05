-- FiveM Project: fp_weapontint client

-- How many tints this weapon supports (1 or less means it cannot be painted, e.g. most melee weapons)
lib.callback.register('fp_weapontint:tintCount', function(weaponName)
    if type(weaponName) ~= 'string' then return 0 end
    return GetWeaponTintCount(joaat(weaponName))
end)

-- Paint the gun in hand right away (ox_inventory re-applies metadata.tint on every later equip)
RegisterNetEvent('fp_weapontint:apply', function(weaponName, tintIndex)
    if type(weaponName) ~= 'string' or type(tintIndex) ~= 'number' then return end
    local ped = cache.ped
    local hash = joaat(weaponName)
    if HasPedGotWeapon(ped, hash, false) then
        SetPedWeaponTintIndex(ped, hash, tintIndex)
    end
end)

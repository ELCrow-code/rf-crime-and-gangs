-- FiveM Project
-- fp_breakin (server): break into locked homes with an expert lockpick.
-- The server decides everything: item, Hustler level, distance, cooldowns, who owns the home.
-- The client only runs the skill check. Owners and keyholders never need to pick.
--
-- Two kinds of home entrance:
--   doorlock : walk-in MLO houses. The real door is an ox_doorlock door (nest_physdoors). A pick unlocks it for Config.UnlockSeconds.
--   teleport : shell / IPL houses. The pick lets the player in through qbx_properties (exports.qbx_properties:ForceEnter).

local pending = {}          -- [src] = { id, door, kind, t, coords }
local granted = {}          -- [src] = { id, t }   a teleport entry that was earned and is waiting for the screen fade
local playerCooldown = {}   -- [citizenid] = os.time()
local propertyCooldown = {} -- [propertyId] = os.time()
local pickToken = {}        -- [doorName] = token, so a self-lock never fights the owner's own lock/unlock

local function say(src, text, kind)
    TriggerClientEvent('ox_lib:notify', src, { description = text, type = kind or 'inform' })
end

local function log(src, text, id)
    print(('[fp_breakin] %s'):format(text))
    pcall(function() lib.logger(src, 'fp_breakin', text, ('property:%s'):format(id or '?')) end)
end

-- propertyId -> { doorName, ... } from nest_physdoors (so a new house door is covered as soon as it is added there)
local function propertyDoors()
    local list
    if GetResourceState('nest_physdoors') == 'started' then
        local ok, res = pcall(function() return exports.nest_physdoors:GetPropertyDoors() end)
        if ok and type(res) == 'table' then list = res end
    end
    list = list or Config.FallbackDoors
    local map = {}
    for _, d in ipairs(list) do
        if d.propertyId and d.name and d.enabled ~= false then
            map[d.propertyId] = map[d.propertyId] or {}
            map[d.propertyId][#map[d.propertyId] + 1] = d.name
        end
    end
    return map
end

local function doorProperty(name)
    for id, names in pairs(propertyDoors()) do
        for _, n in ipairs(names) do if n == name then return id end end
    end
end

local function excluded(interior)
    for _, n in ipairs(Config.ExcludeInteriors) do
        if n == interior then return true end
    end
    return false
end

-- Is this properties row a home that can be broken into (owned, not a business, not a protected apartment)?
local function breakable(row)
    if not row or not row.owner then return false, 'Nobody lives here.' end
    if excluded(row.interior) then return false, 'You cannot break into this place.' end
    local price = tonumber(row.price) or 0
    local isHome = price > 0 or type(row.rent_interval) == 'number'
    if not isHome and not Config.AllowApartments then
        return false, 'This lock is too good. It is a starter apartment.'
    end
    return true
end

local function getRow(id)
    return MySQL.single.await('SELECT id, property_name, owner, interior, price, rent_interval, locked, coords FROM properties WHERE id = ?', { id })
end

local function rowCoords(row)
    local ok, c = pcall(json.decode, row.coords or '{}')
    if ok and c and c.x then return vec3(c.x, c.y, c.z) end
end

-- the ox_doorlock door (or the property entrance) the player must stand near
local function targetFor(id, doorName)
    local row = getRow(id)
    if not row then return nil end
    local doors = propertyDoors()[id]
    if doors then
        if doorName then
            local ok = false
            for _, n in ipairs(doors) do if n == doorName then ok = true end end
            if not ok then return nil end
        else
            doorName = doors[1]
        end
        local door = exports.ox_doorlock:getDoorFromName(doorName)
        if not door or not door.coords then return nil end
        return row, 'doorlock', vec3(door.coords.x, door.coords.y, door.coords.z), door, doorName
    end
    -- a walk-in MLO without a registered door cannot be picked (nothing to unlock)
    if type(row.interior) == 'string' and row.interior:find('MLO$') then return nil end
    local c = rowCoords(row)
    if not c then return nil end
    return row, 'teleport', c
end

-- Everything the client needs to draw "Pick lock" zones. Owner and level are NOT decided here, the server re-checks on every attempt.
lib.callback.register('fp_breakin:getTargets', function()
    local out = {}
    local rows = MySQL.query.await('SELECT id, owner, interior, price, rent_interval, coords FROM properties') or {}
    local doorsFor = propertyDoors()
    for _, row in ipairs(rows) do
        local isHome = (tonumber(row.price) or 0) > 0 or type(row.rent_interval) == 'number' or Config.AllowApartments
        if isHome and not excluded(row.interior) then
            if doorsFor[row.id] then
                for _, name in ipairs(doorsFor[row.id]) do
                    local door = exports.ox_doorlock:getDoorFromName(name)
                    if door and door.coords then
                        out[#out + 1] = { id = row.id, kind = 'doorlock', door = name, coords = vec3(door.coords.x, door.coords.y, door.coords.z) }
                    end
                end
            elseif not (type(row.interior) == 'string' and row.interior:find('MLO$')) then
                local c = rowCoords(row)
                if c then out[#out + 1] = { id = row.id, kind = 'teleport', coords = c } end
            end
        end
    end
    return out
end)

local function copsOnDuty()
    local ok, n = pcall(function() return exports.qbx_core:GetDutyCountType('leo') end)
    return ok and tonumber(n) or 0
end

lib.callback.register('fp_breakin:begin', function(src, propertyId, doorName)
    propertyId = tonumber(propertyId)
    local player = exports.qbx_core:GetPlayer(src)
    if not player or not propertyId then return false end
    local cid = player.PlayerData.citizenid
    if player.PlayerData.metadata and (player.PlayerData.metadata.inlaststand or player.PlayerData.metadata.isdead) then return false end

    if exports.ox_inventory:GetItemCount(src, Config.Item) < 1 then
        return false, 'You need an expert lockpick.'
    end
    if Config.RequiredLevel and Config.RequiredLevel > 0 then
        local ok, level = pcall(function() return exports.fp_progression:GetLevel(src, Config.Track) end)
        level = ok and tonumber(level) or 0
        if level < Config.RequiredLevel then
            return false, ('You are not skilled enough yet. Needs Hustler level %d (you are %d).'):format(Config.RequiredLevel, level)
        end
    end
    local now = os.time()
    if (playerCooldown[cid] or 0) > now then
        return false, ('Your hands are shaking. Wait %d seconds.'):format(playerCooldown[cid] - now)
    end

    local row, kind, coords, door, name = targetFor(propertyId, doorName)
    if not row then return false, 'There is nothing to pick here.' end
    local ok, why = breakable(row)
    if not ok then return false, why end

    -- owners and keyholders just use their keys
    if exports.qbx_properties:HasAccess(cid, propertyId) then
        return false, 'You have a key to this place. No need to pick it.'
    end

    if kind == 'doorlock' then
        if door.state ~= 1 then return false, 'This door is not locked.' end
    elseif row.locked == 0 then
        return false, 'This door is not locked. Just use it.'
    end

    local ped = GetPlayerPed(src)
    if #(GetEntityCoords(ped) - coords) > 4.0 then return false end
    if GetVehiclePedIsIn(ped, false) ~= 0 then return false end

    if copsOnDuty() < (Config.MinPolice or 0) then
        return false, 'Too quiet in the city right now. Try again later.'
    end
    if (propertyCooldown[propertyId] or 0) > now then
        return false, 'Someone just got in here. The place is on alert. Try again later.'
    end

    pending[src] = { id = propertyId, door = name, kind = kind, coords = coords, t = GetGameTimer() }
    return true
end)

local function dispatch(src, row, coords)
    local text = ('Break-in in progress at %s'):format(row.property_name or 'a home')
    if GetResourceState('fp_dispatch_bridge') == 'started' then
        local ok, sent = pcall(function()
            return exports.fp_dispatch_bridge:Custom(src, {
                message = text, dispatchCode = 'houserobbery', code = '10-90', icon = 'fas fa-house',
                priority = 2, coords = coords, jobs = { 'leo' },
            })
        end)
        if ok and sent then return end
    end
    TriggerEvent('police:server:policeAlert', text)
end

local function breakPick(src)
    exports.ox_inventory:RemoveItem(src, Config.Item, 1)
    say(src, 'Your expert lockpick snapped.', 'error')
end

lib.callback.register('fp_breakin:finish', function(src, success)
    local p = pending[src]
    pending[src] = nil
    if not p then return { ok = false } end
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return { ok = false } end
    local cid = player.PlayerData.citizenid
    -- a skill check cannot take less than a couple of seconds
    if GetGameTimer() - p.t < 2500 then return { ok = false } end
    if #(GetEntityCoords(GetPlayerPed(src)) - p.coords) > 6.0 then return { ok = false } end
    if exports.ox_inventory:GetItemCount(src, Config.Item) < 1 then return { ok = false } end

    playerCooldown[cid] = os.time() + Config.PlayerCooldown
    local row = getRow(p.id)
    if not row then return { ok = false } end

    if success ~= true then
        if math.random(100) <= Config.BreakChanceFail then breakPick(src) else say(src, 'The pick slipped. The lock held.', 'error') end
        if math.random(100) <= Config.AlertChanceFail then dispatch(src, row, p.coords) end
        log(src, ('%s (%s) failed to pick property %s (%s)'):format(GetPlayerName(src), cid, p.id, row.property_name), p.id)
        return { ok = false }
    end

    -- success
    propertyCooldown[p.id] = os.time() + Config.PropertyCooldown
    if math.random(100) <= Config.BreakChanceSuccess then breakPick(src) end
    if math.random(100) <= Config.AlertChanceSuccess then dispatch(src, row, p.coords) end
    log(src, ('%s (%s) picked the lock of property %s (%s) [%s]'):format(GetPlayerName(src), cid, p.id, row.property_name, p.kind), p.id)

    -- tell the owner if they are online
    local owner = exports.qbx_core:GetPlayerByCitizenId(row.owner)
    if owner and owner.PlayerData and owner.PlayerData.source then
        say(owner.PlayerData.source, ('Someone broke into %s!'):format(row.property_name or 'your home'), 'error')
    end

    if p.kind == 'doorlock' then
        local door = exports.ox_doorlock:getDoorFromName(p.door)
        if not door then return { ok = false } end
        local token = math.random(1, 2147483000)
        pickToken[p.door] = token
        -- run from a timer so ox_doorlock sees no player source (no job or group check)
        SetTimeout(0, function() exports.ox_doorlock:setDoorState(door.id, 0) end)
        SetTimeout(Config.UnlockSeconds * 1000, function()
            -- lock again, unless the owner already locked or unlocked it themselves (that clears the token)
            if pickToken[p.door] ~= token then return end
            pickToken[p.door] = nil
            local d = exports.ox_doorlock:getDoorFromName(p.door)
            if d and d.state == 0 then exports.ox_doorlock:setDoorState(d.id, 1) end
        end)
        say(src, ('Click. The door is open for about %d seconds.'):format(Config.UnlockSeconds), 'success')
        return { ok = true, enter = false }
    end

    granted[src] = { id = p.id, t = GetGameTimer() }
    say(src, 'Click. You are in.', 'success')
    return { ok = true, enter = true }
end)

-- teleport homes: the client fades the screen out first, then asks to go in
RegisterNetEvent('fp_breakin:server:enter', function()
    local src = source --[[@as number]]
    local g = granted[src]
    granted[src] = nil
    if not g or GetGameTimer() - g.t > 20000 then return end
    exports.qbx_properties:ForceEnter(src, g.id)
end)

-- The owner (or a keyholder) locks or unlocks the real door: keep the "Manage Home" lock flag in step.
AddEventHandler('ox_doorlock:stateChanged', function(playerId, doorId, isLocked)
    if not playerId or playerId == '' then return end
    local ok, door = pcall(function() return exports.ox_doorlock:getDoor(doorId) end)
    if not ok or not door or not door.name then return end
    local id = doorProperty(door.name)
    if not id then return end
    pickToken[door.name] = nil -- a person touched it, so the automatic re-lock steps aside
    MySQL.update('UPDATE properties SET locked = ? WHERE id = ?', { isLocked and 1 or 0, id })
end)

-- qbx_properties tells us when Manage Home > Lock / Unlock was used: move the real door too.
AddEventHandler('fp_breakin:propertyLockChanged', function(propertyId, newLocked)
    local names = propertyDoors()[tonumber(propertyId)]
    if not names then return end
    for _, name in ipairs(names) do
        pickToken[name] = nil
        local door = exports.ox_doorlock:getDoorFromName(name)
        if door then
            SetTimeout(0, function() exports.ox_doorlock:setDoorState(door.id, newLocked == 1 and 1 or 0) end)
        end
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    pending[src] = nil
    granted[src] = nil
end)

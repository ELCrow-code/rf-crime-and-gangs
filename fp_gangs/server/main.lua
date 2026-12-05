--[[
    fp_gangs - server
    =================
    Player-made gangs are registered with qbx_core through CreateGangs
    in memory only (we never write to shared/gangs.lua). Membership and
    ranks use SetGang, the same function the admin /setgang command uses,
    so existing gang features and /setgang keep working.

    Built-in gangs (Ballas, Families, and the rest) stay as they are.
    They also earn gang XP and payout bonuses. They cannot be disbanded
    or created again by a player.

    Members are stored by qbx_core in the player_groups table.
    Our own tables hold the gang record (name, label, XP, founder) and
    open invites.
]]

-- FiveM Project: player gangs, XP, and payout multipliers

local RESOURCE = GetCurrentResourceName()

local CREATE_GANGS = [[
    CREATE TABLE IF NOT EXISTS `fp_gangs` (
        `name` varchar(50) NOT NULL,
        `label` varchar(80) NOT NULL,
        `owner` varchar(50) NOT NULL,
        `xp` int NOT NULL DEFAULT 0,
        `level` int NOT NULL DEFAULT 1,
        `player_created` tinyint NOT NULL DEFAULT 1,
        `created_at` int NOT NULL,
        PRIMARY KEY (`name`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
]]

local CREATE_INVITES = [[
    CREATE TABLE IF NOT EXISTS `fp_gangs_invites` (
        `id` int NOT NULL AUTO_INCREMENT,
        `gang` varchar(50) NOT NULL,
        `citizenid` varchar(50) NOT NULL,
        `invited_by` varchar(50) NOT NULL,
        `created_at` int NOT NULL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uniq_invite` (`gang`, `citizenid`),
        KEY `idx_invite_cid` (`citizenid`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
]]

-- In-memory copies, filled on start and kept in sync.
local gangs = {}       -- name -> row
local locks = {}       -- name -> true while a write is in progress
local awardCD = {}     -- citizenid -> { action = gameTimer }
local ready = false

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

local function dbg(...)
    if Config.Debug then
        print('[fp_gangs]', ...)
    end
end

local function notify(src, message, nType, duration)
    if not src or src == 0 then return end
    exports.qbx_core:Notify(src, message, nType or 'inform', duration or 7000)
end

local function getPlayer(src)
    return exports.qbx_core:GetPlayer(src)
end

local function getPlayerByCid(cid)
    if not cid then return nil end
    return exports.qbx_core:GetPlayerByCitizenId(cid)
end

local function fullName(player)
    if not player or not player.PlayerData then return 'Someone' end
    local ci = player.PlayerData.charinfo or {}
    local name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then return 'Someone' end
    return name
end

local function nameFromCharinfo(raw)
    if type(raw) == 'string' then
        local ok, decoded = pcall(json.decode, raw)
        if ok then raw = decoded end
    end
    if type(raw) ~= 'table' then return 'Unknown' end
    local name = ((raw.firstname or '') .. ' ' .. (raw.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then return 'Unknown' end
    return name
end

local function playerGang(player)
    if not player or not player.PlayerData then return nil end
    local gang = player.PlayerData.gang
    if not gang or not gang.name or gang.name == 'none' then return nil end
    return gang
end

local function isBlockedJob(player)
    if not player or not player.PlayerData then return false end
    local job = player.PlayerData.job
    if not job then return false end
    local blocked = Config.BlockedJobs or {}
    if job.name and blocked[job.name] then return true end
    if job.type and blocked[job.type] then return true end
    return false
end

local function bossGrade()
    local grades = Config.Grades or {}
    local best = 0
    for level, data in pairs(grades) do
        local n = tonumber(level) or 0
        if data and data.isboss and n >= best then
            best = n
        end
    end
    return best
end

local function maxGrade()
    local grades = Config.Grades or {}
    local best = 0
    for level, _ in pairs(grades) do
        local n = tonumber(level) or 0
        if n > best then best = n end
    end
    return best
end

local function gradeName(level)
    local data = (Config.Grades or {})[level] or (Config.Grades or {})[tonumber(level)]
    if data and data.name then return data.name end
    return 'Rank ' .. tostring(level)
end

local function isBossGrade(level)
    local data = (Config.Grades or {})[level] or (Config.Grades or {})[tonumber(level)]
    return data and data.isboss == true
end

local function isPlayerBoss(player)
    local gang = playerGang(player)
    if not gang then return false end
    if gang.isboss then return true end
    return isBossGrade(gang.grade and gang.grade.level or 0)
end

local function sortedLevels()
    local list = {}
    for i = 1, #(Config.Levels or {}) do
        list[i] = Config.Levels[i]
    end
    table.sort(list, function(a, b)
        return (a.xp or 0) < (b.xp or 0)
    end)
    return list
end

local function levelInfo(xp)
    xp = tonumber(xp) or 0
    local list = sortedLevels()
    if #list == 0 then
        return { level = 1, xp = 0, multiplier = 1.00, nextXP = nil, isMax = true }
    end
    local current = list[1]
    local nextRow = nil
    for i = 1, #list do
        if xp >= (list[i].xp or 0) then
            current = list[i]
            nextRow = list[i + 1]
        end
    end
    return {
        level = current.level or 1,
        xp = current.xp or 0,
        multiplier = current.multiplier or 1.00,
        nextXP = nextRow and nextRow.xp or nil,
        isMax = nextRow == nil,
    }
end

local function notifyGang(gangName, message, nType)
    local online = exports.qbx_core:GetQBPlayers() or {}
    for src, player in pairs(online) do
        local gang = playerGang(player)
        if gang and gang.name == gangName then
            notify(src, message, nType or 'inform', 9000)
        end
    end
end

---------------------------------------------------------------------------
-- Registering a gang with qbx_core (memory only, never writes gangs.lua)
---------------------------------------------------------------------------

local function builtInGangNames()
    local names = { none = true }
    local reserved = Config.ReservedNames or {}
    for name, yes in pairs(reserved) do
        if yes then names[string.lower(tostring(name))] = true end
    end
    -- Anything already in shared/gangs.lua is reserved for player creation.
    local existing = exports.qbx_core:GetGangs() or {}
    for name, _ in pairs(existing) do
        names[string.lower(tostring(name))] = true
    end
    return names
end

local function isBuiltIn(name)
    if not name then return false end
    name = string.lower(name)
    if name == 'none' then return true end
    -- A gang is "built in" if it exists in qbx_core and we did not create it.
    local row = gangs[name]
    if row then return row.player_created == 0 end
    local def = exports.qbx_core:GetGang(name)
    if not def then return false end
    -- Known vanilla list, plus anything in gangs.lua that we have no row for.
    local vanilla = {
        none = true, lostmc = true, ballas = true, vagos = true,
        cartel = true, families = true, triads = true,
    }
    return vanilla[name] == true
end

local function gangDefinition(label)
    local grades = {}
    for level, data in pairs(Config.Grades or {}) do
        local n = tonumber(level)
        if n and data then
            grades[n] = {
                name = data.name or ('Rank ' .. n),
                isboss = data.isboss or nil,
                bankAuth = data.bankAuth or nil,
            }
        end
    end
    return {
        label = label,
        grades = grades,
    }
end

-- commitToFile is always false. We must never overwrite shared/gangs.lua.
local function registerWithCore(name, label)
    local def = gangDefinition(label)
    local ok, err = exports.qbx_core:CreateGangs({ [name] = def }, false)
    if not ok then
        print(('[fp_gangs] Could not register gang %s with qbx_core: %s'):format(name, tostring(err)))
        return false
    end
    dbg('registered', name, label)
    return true
end

local function unregisterWithCore(name)
    -- Only remove gangs we registered. Never touch built-in gangs.
    local row = gangs[name]
    if not row or row.player_created == 0 then return end
    local ok, err = exports.qbx_core:RemoveGang(name, false)
    if not ok then
        print(('[fp_gangs] Could not unregister gang %s: %s'):format(name, tostring(err)))
    end
end

---------------------------------------------------------------------------
-- Database
---------------------------------------------------------------------------

local function withLock(name, fn)
    local untilTick = GetGameTimer() + 8000
    while locks[name] do
        Wait(0)
        if GetGameTimer() > untilTick then
            print(('[fp_gangs] lock timeout on %s'):format(name))
            return false, 'Please try again in a moment.'
        end
    end
    locks[name] = true
    local ok, a, b = pcall(fn)
    locks[name] = nil
    if not ok then
        print(('[fp_gangs] error in locked %s: %s'):format(name, tostring(a)))
        return false, 'Something went wrong. Please try again.'
    end
    return a, b
end

local function loadGangs()
    local rows = MySQL.query.await('SELECT name, label, owner, xp, level, player_created, created_at FROM fp_gangs') or {}
    gangs = {}
    local registered = 0
    for i = 1, #rows do
        local row = rows[i]
        row.xp = tonumber(row.xp) or 0
        row.level = tonumber(row.level) or 1
        row.player_created = tonumber(row.player_created) or 1
        gangs[row.name] = row
        if row.player_created == 1 then
            if registerWithCore(row.name, row.label) then
                registered = registered + 1
            end
        end
    end
    print(('[fp_gangs] Loaded %d gangs (%d player-made registered with qbx_core).'):format(#rows, registered))
end

-- Create a tracking row for a built-in gang the first time it earns XP,
-- or make sure a player-made gang row is in memory.
local function ensureRow(name, label, owner, playerCreated)
    name = string.lower(name or '')
    if name == '' or name == 'none' then return nil end
    if gangs[name] then return gangs[name] end

    local existing = MySQL.single.await('SELECT name, label, owner, xp, level, player_created, created_at FROM fp_gangs WHERE name = ?', { name })
    if existing then
        existing.xp = tonumber(existing.xp) or 0
        existing.level = tonumber(existing.level) or 1
        existing.player_created = tonumber(existing.player_created) or 1
        gangs[name] = existing
        return existing
    end

    local now = os.time()
    local info = levelInfo(0)
    local created = playerCreated and 1 or 0
    MySQL.insert.await(
        'INSERT INTO fp_gangs (name, label, owner, xp, level, player_created, created_at) VALUES (?, ?, ?, 0, ?, ?, ?)',
        { name, label or name, owner or '', info.level, created, now }
    )
    local row = {
        name = name,
        label = label or name,
        owner = owner or '',
        xp = 0,
        level = info.level,
        player_created = created,
        created_at = now,
    }
    gangs[name] = row
    return row
end

local function saveXP(name, xp, level)
    MySQL.update.await('UPDATE fp_gangs SET xp = ?, level = ? WHERE name = ?', { xp, level, name })
    if gangs[name] then
        gangs[name].xp = xp
        gangs[name].level = level
    end
end

---------------------------------------------------------------------------
-- Names and slugs
---------------------------------------------------------------------------

local function trim(s)
    s = tostring(s or '')
    s = s:gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+', ' ')
    return s
end

-- Display name as the player typed it (trimmed). Internal id is lowercase
-- letters and digits only, which is what qbx_core requires.
local function parseName(raw)
    local label = trim(raw)
    local minLen = Config.MinNameLength or 3
    local maxLen = Config.MaxNameLength or 24
    if label == '' then
        return nil, 'Enter a gang name.'
    end
    if #label < minLen then
        return nil, ('The name must be at least %d characters.'):format(minLen)
    end
    if #label > maxLen then
        return nil, ('The name must be at most %d characters.'):format(maxLen)
    end
    -- Letters, numbers, spaces, and hyphens only.
    if not label:match('^[%a%d][%a%d%s%-]*$') then
        return nil, 'Use only letters, numbers, spaces, and hyphens in the name.'
    end
    local slug = label:lower():gsub('[^%a%d]', '')
    if #slug < minLen then
        return nil, 'The name needs more letters or numbers.'
    end
    if #slug > 50 then
        return nil, 'That name is too long.'
    end
    return slug, label
end

local function nameTaken(slug, label)
    local reserved = builtInGangNames()
    if reserved[slug] then
        return 'That name is reserved. Please pick a different one.'
    end
    if gangs[slug] then
        return 'A gang with that name already exists.'
    end
    if exports.qbx_core:GetGang(slug) then
        return 'A gang with that name already exists.'
    end
    local want = label:lower()
    for _, row in pairs(gangs) do
        if row.label and row.label:lower() == want then
            return 'A gang with that name already exists.'
        end
    end
    local all = exports.qbx_core:GetGangs() or {}
    for _, def in pairs(all) do
        if def and def.label and def.label:lower() == want then
            return 'A gang with that name already exists.'
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Members
---------------------------------------------------------------------------

local function memberRows(gangName)
    local ok, rows = pcall(function()
        return exports.qbx_core:GetGroupMembers(gangName, 'gang')
    end)
    if not ok or type(rows) ~= 'table' then
        return {}
    end
    return rows
end

local function memberCount(gangName)
    return #memberRows(gangName)
end

local function namesForCids(cids)
    local map = {}
    if not cids or #cids == 0 then return map end
    local placeholders = {}
    for i = 1, #cids do
        placeholders[i] = '?'
    end
    local rows = MySQL.query.await(
        ('SELECT citizenid, charinfo FROM players WHERE citizenid IN (%s)'):format(table.concat(placeholders, ',')),
        cids
    ) or {}
    for i = 1, #rows do
        map[rows[i].citizenid] = nameFromCharinfo(rows[i].charinfo)
    end
    return map
end

local function describeMembers(gangName)
    local rows = memberRows(gangName)
    local cids = {}
    for i = 1, #rows do
        cids[i] = rows[i].citizenid
    end
    local names = namesForCids(cids)
    local list = {}
    for i = 1, #rows do
        local cid = rows[i].citizenid
        local grade = tonumber(rows[i].grade) or 0
        local online = getPlayerByCid(cid)
        list[#list + 1] = {
            citizenid = cid,
            name = names[cid] or (online and fullName(online)) or 'Unknown',
            rank = gradeName(grade),
            rankLevel = grade,
            isBoss = isBossGrade(grade),
            online = online ~= nil,
            serverId = online and online.PlayerData and online.PlayerData.source or nil,
        }
    end
    table.sort(list, function(a, b)
        if a.rankLevel ~= b.rankLevel then return a.rankLevel > b.rankLevel end
        if a.online ~= b.online then return a.online end
        return (a.name or '') < (b.name or '')
    end)
    return list
end

local function setPlayerGang(identifier, gangName, grade)
    local ok, err = exports.qbx_core:SetGang(identifier, gangName, grade)
    if not ok then
        dbg('SetGang failed', tostring(identifier), gangName, grade, err and json.encode(err) or '')
    end
    return ok, err
end

---------------------------------------------------------------------------
-- Invites
---------------------------------------------------------------------------

local function inviteExpiry()
    return (Config.InviteExpiryMinutes or 10) * 60
end

local function purgeExpiredInvites()
    local cutoff = os.time() - inviteExpiry()
    MySQL.update.await('DELETE FROM fp_gangs_invites WHERE created_at < ?', { cutoff })
end

local function pendingInvites(citizenid)
    purgeExpiredInvites()
    local rows = MySQL.query.await(
        [[SELECT i.id, i.gang, i.invited_by, i.created_at, g.label
          FROM fp_gangs_invites i
          LEFT JOIN fp_gangs g ON g.name = i.gang
          WHERE i.citizenid = ?]],
        { citizenid }
    ) or {}
    local list = {}
    local now = os.time()
    for i = 1, #rows do
        local r = rows[i]
        local by = getPlayerByCid(r.invited_by)
        local fromName = by and fullName(by) or namesForCids({ r.invited_by })[r.invited_by] or 'A gang member'
        local def = exports.qbx_core:GetGang(r.gang)
        list[#list + 1] = {
            id = r.id,
            gang = r.gang,
            label = r.label or (def and def.label) or r.gang,
            fromName = fromName,
            secondsLeft = math.max(0, (r.created_at + inviteExpiry()) - now),
        }
    end
    return list
end

local function clearInvitesFor(citizenid)
    MySQL.update.await('DELETE FROM fp_gangs_invites WHERE citizenid = ?', { citizenid })
end

---------------------------------------------------------------------------
-- App payload
---------------------------------------------------------------------------

local function appPayload(src)
    local player = getPlayer(src)
    if not player then
        return { ok = false, reason = 'Could not load your character.' }
    end

    local data = {
        ok = true,
        enabled = Config.Enabled == true,
        createCost = Config.CreateCost or 0,
        createAccount = Config.CreateAccount or 'cash',
        maxMembers = Config.MaxMembers or 16,
        blockedJob = isBlockedJob(player),
        inGang = false,
        pendingInvites = pendingInvites(player.PlayerData.citizenid),
        name = player and fullName(player) or '',
        citizenid = player.PlayerData.citizenid,
        serverId = src,
    }

    local gang = playerGang(player)
    if not gang then
        return data
    end

    local row = gangs[gang.name] or ensureRow(gang.name, gang.label, '', false)
    local xp = row and tonumber(row.xp) or 0
    local info = levelInfo(xp)
    local members = describeMembers(gang.name)
    local rankLevel = gang.grade and gang.grade.level or 0

    data.inGang = true
    data.gang = {
        name = gang.name,
        label = gang.label or (row and row.label) or gang.name,
        level = info.level,
        xp = xp,
        xpAtLevel = info.xp,
        xpForNext = info.nextXP,
        multiplier = info.multiplier,
        isMaxLevel = info.isMax,
        rank = gang.grade and gang.grade.name or gradeName(rankLevel),
        rankLevel = rankLevel,
        isBoss = isPlayerBoss(player),
        isPlayerCreated = row and row.player_created == 1 or false,
        isOwner = row and row.owner == player.PlayerData.citizenid or false,
        memberCount = #members,
        maxMembers = Config.MaxMembers or 16,
        members = members,
    }
    return data
end

---------------------------------------------------------------------------
-- Create / disband / leave / transfer
---------------------------------------------------------------------------

local function createGang(src, rawName, free)
    if not Config.Enabled then
        return false, 'Gangs are turned off right now.'
    end
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end

    if isBlockedJob(player) and not free then
        return false, 'Your job cannot start a gang.'
    end
    if playerGang(player) then
        return false, 'Leave your current gang before starting a new one.'
    end

    local slug, labelOrErr = parseName(rawName)
    if not slug then return false, labelOrErr end
    local label = labelOrErr

    local taken = nameTaken(slug, label)
    if taken then return false, taken end

    local cost = tonumber(Config.CreateCost) or 0
    local account = Config.CreateAccount or 'cash'
    if cost < 0 then cost = 0 end
    if free then cost = 0 end
    if cost > 0 then
        local money = player.Functions.GetMoney(account) or 0
        if money < cost then
            local where = account == 'bank' and 'in the bank' or 'in cash'
            return false, ('You need $%s %s to start a gang.'):format(tostring(cost), where)
        end
    end

    -- Take the money first so two requests can't both succeed on one wallet.
    if cost > 0 then
        if not player.Functions.RemoveMoney(account, cost, 'fp_gangs: create gang') then
            return false, 'Could not take the money to start the gang.'
        end
    end

    local function refund()
        if cost > 0 then
            player.Functions.AddMoney(account, cost, 'fp_gangs: create gang refund')
        end
    end

    if not registerWithCore(slug, label) then
        refund()
        return false, 'Could not register the gang. Please try a different name.'
    end

    local owner = player.PlayerData.citizenid
    local now = os.time()
    local info = levelInfo(0)
    local okInsert = pcall(function()
        MySQL.insert.await(
            'INSERT INTO fp_gangs (name, label, owner, xp, level, player_created, created_at) VALUES (?, ?, ?, 0, ?, 1, ?)',
            { slug, label, owner, info.level, now }
        )
    end)
    if not okInsert then
        -- The row was never saved, but qbx_core already has the gang in memory.
        exports.qbx_core:RemoveGang(slug, false)
        refund()
        return false, 'A gang with that name already exists.'
    end

    gangs[slug] = {
        name = slug,
        label = label,
        owner = owner,
        xp = 0,
        level = info.level,
        player_created = 1,
        created_at = now,
    }

    local okSet = setPlayerGang(src, slug, bossGrade())
    if not okSet then
        gangs[slug] = nil
        MySQL.update.await('DELETE FROM fp_gangs WHERE name = ?', { slug })
        exports.qbx_core:RemoveGang(slug, false)
        refund()
        return false, 'Could not put you in the new gang. Your money was returned.'
    end

    clearInvitesFor(owner)
    notify(src, ('You started %s. You are the Boss. Open the Gang app on your phone to invite people.'):format(label), 'success', 10000)
    print(('[fp_gangs] %s (%s) created gang %s (%s)'):format(fullName(player), owner, label, slug))
    return true, { name = slug, label = label }
end

local function disbandGang(src)
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    local gang = playerGang(player)
    if not gang then return false, 'You are not in a gang.' end
    if not isPlayerBoss(player) then
        return false, 'Only the Boss can disband the gang.'
    end

    local row = gangs[gang.name]
    if not row or row.player_created ~= 1 then
        return false, 'Built-in gangs (like Ballas or Families) cannot be disbanded.'
    end

    local name, label = gang.name, gang.label
    local members = memberRows(name)
    for i = 1, #members do
        setPlayerGang(members[i].citizenid, 'none', 0)
    end
    -- The boss is also in that list, but SetGang the source again in case.
    if playerGang(player) then
        setPlayerGang(src, 'none', 0)
    end

    MySQL.update.await('DELETE FROM fp_gangs_invites WHERE gang = ?', { name })
    MySQL.update.await('DELETE FROM fp_gangs WHERE name = ?', { name })
    gangs[name] = nil
    unregisterWithCore(name)

    notify(src, ('You disbanded %s.'):format(label), 'inform')
    print(('[fp_gangs] %s disbanded gang %s'):format(fullName(player), name))
    return true
end

local function leaveGang(src)
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    local gang = playerGang(player)
    if not gang then return false, 'You are not in a gang.' end

    local row = gangs[gang.name]
    local isBoss = isPlayerBoss(player)
    local count = memberCount(gang.name)

    if isBoss and row and row.player_created == 1 then
        if count > 1 then
            return false, 'A Boss has to transfer leadership (/gangleader) or disband the gang (/gangdisband) before leaving.'
        end
        -- Last member: just disband.
        return disbandGang(src)
    end

    if isBoss and (not row or row.player_created == 0) and count > 1 then
        return false, 'A Boss of this gang has to promote a new Boss with /gangleader before leaving.'
    end

    local label = gang.label
    setPlayerGang(src, 'none', 0)
    notify(src, ('You left %s.'):format(label), 'inform')
    notifyGang(gang.name, ('%s left the gang.'):format(fullName(player)), 'inform')
    return true
end

local function transferLeader(src, targetCid)
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    local gang = playerGang(player)
    if not gang then return false, 'You are not in a gang.' end
    if not isPlayerBoss(player) then
        return false, 'Only the Boss can transfer leadership.'
    end
    if not targetCid or targetCid == '' then
        return false, 'Pick a member to make the new Boss.'
    end
    if targetCid == player.PlayerData.citizenid then
        return false, 'You are already the Boss.'
    end

    local members = memberRows(gang.name)
    local found = false
    for i = 1, #members do
        if members[i].citizenid == targetCid then found = true break end
    end
    if not found then
        return false, 'That person is not in your gang.'
    end

    -- Promote the target first, then demote the current boss, so the gang
    -- is never left without a Boss if the second call fails.
    local okNew = setPlayerGang(targetCid, gang.name, bossGrade())
    if not okNew then
        return false, 'Could not promote the new Boss.'
    end
    local shotCaller = math.max(0, bossGrade() - 1)
    setPlayerGang(src, gang.name, shotCaller)

    if gangs[gang.name] then
        gangs[gang.name].owner = targetCid
        MySQL.update.await('UPDATE fp_gangs SET owner = ? WHERE name = ?', { targetCid, gang.name })
    end

    local newPlayer = getPlayerByCid(targetCid)
    local newName = newPlayer and fullName(newPlayer) or (namesForCids({ targetCid })[targetCid] or 'A member')
    notify(src, ('You made %s the Boss. You are now %s.'):format(newName, gradeName(shotCaller)), 'success')
    if newPlayer then
        notify(newPlayer.PlayerData.source, ('You are now the Boss of %s.'):format(gang.label), 'success')
    end
    notifyGang(gang.name, ('%s is the new Boss of %s.'):format(newName, gang.label), 'inform')
    return true
end

---------------------------------------------------------------------------
-- Invite, accept, kick, promote, demote
---------------------------------------------------------------------------

local function invitePlayer(src, targetSrc)
    if not Config.Enabled then
        return false, 'Gangs are turned off right now.'
    end
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    local gang = playerGang(player)
    if not gang then return false, 'You are not in a gang.' end
    if not isPlayerBoss(player) then
        return false, 'Only the Boss can invite people.'
    end

    targetSrc = tonumber(targetSrc)
    if not targetSrc then
        return false, 'Enter a server ID (the number on the scoreboard).'
    end
    if targetSrc == src then
        return false, 'You cannot invite yourself.'
    end

    local target = getPlayer(targetSrc)
    if not target then
        return false, 'No player with that server ID is online.'
    end
    if isBlockedJob(target) then
        return false, 'That person\'s job cannot join a gang.'
    end
    if playerGang(target) then
        return false, 'That person is already in a gang.'
    end

    local maxMembers = Config.MaxMembers or 16
    if memberCount(gang.name) >= maxMembers then
        return false, ('The gang is full (%d members).'):format(maxMembers)
    end

    purgeExpiredInvites()
    local cid = target.PlayerData.citizenid
    local existing = MySQL.single.await(
        'SELECT id FROM fp_gangs_invites WHERE gang = ? AND citizenid = ?',
        { gang.name, cid }
    )
    local now = os.time()
    if existing then
        MySQL.update.await('UPDATE fp_gangs_invites SET invited_by = ?, created_at = ? WHERE id = ?', {
            player.PlayerData.citizenid, now, existing.id
        })
    else
        MySQL.insert.await(
            'INSERT INTO fp_gangs_invites (gang, citizenid, invited_by, created_at) VALUES (?, ?, ?, ?)',
            { gang.name, cid, player.PlayerData.citizenid, now }
        )
    end

    notify(src, ('Invite sent to %s.'):format(fullName(target)), 'success')
    notify(targetSrc, ('%s invited you to join %s. Open the Gang app or type /gangaccept.'):format(fullName(player), gang.label), 'inform', 12000)
    TriggerClientEvent('fp_gangs:client:invited', targetSrc, {
        gang = gang.name,
        label = gang.label,
        fromName = fullName(player),
    })
    return true
end

local function respondInvite(src, gangName, accept)
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    gangName = gangName and string.lower(gangName) or ''

    purgeExpiredInvites()
    local invite = MySQL.single.await(
        'SELECT id, gang, invited_by, created_at FROM fp_gangs_invites WHERE citizenid = ? AND gang = ?',
        { player.PlayerData.citizenid, gangName }
    )
    if not invite then
        -- If they only have one pending invite, allow /gangaccept with no name.
        if gangName == '' then
            local all = pendingInvites(player.PlayerData.citizenid)
            if #all == 1 then
                return respondInvite(src, all[1].gang, accept)
            elseif #all == 0 then
                return false, 'You do not have a pending gang invite.'
            else
                return false, 'You have more than one invite. Open the Gang app to pick one, or use /gangaccept [name].'
            end
        end
        return false, 'That invite was not found or has expired.'
    end

    if not accept then
        MySQL.update.await('DELETE FROM fp_gangs_invites WHERE id = ?', { invite.id })
        notify(src, 'Invite declined.', 'inform')
        return true
    end

    if not Config.Enabled then
        return false, 'Gangs are turned off right now.'
    end
    if isBlockedJob(player) then
        return false, 'Your job cannot join a gang.'
    end
    if playerGang(player) then
        return false, 'Leave your current gang before joining another.'
    end

    -- The gang must still exist (player-made ones might have been disbanded).
    local def = exports.qbx_core:GetGang(invite.gang)
    if not def then
        MySQL.update.await('DELETE FROM fp_gangs_invites WHERE id = ?', { invite.id })
        return false, 'That gang no longer exists.'
    end

    local maxMembers = Config.MaxMembers or 16
    if memberCount(invite.gang) >= maxMembers then
        return false, 'That gang is full.'
    end

    local ok = setPlayerGang(src, invite.gang, 0)
    if not ok then
        return false, 'Could not join the gang. Please try again.'
    end

    clearInvitesFor(player.PlayerData.citizenid)
    local label = def.label or invite.gang
    notify(src, ('You joined %s. You are a %s.'):format(label, gradeName(0)), 'success')
    notifyGang(invite.gang, ('%s joined %s.'):format(fullName(player), label), 'inform')
    return true
end

local function kickMember(src, targetCid)
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    local gang = playerGang(player)
    if not gang then return false, 'You are not in a gang.' end
    if not isPlayerBoss(player) then
        return false, 'Only the Boss can kick members.'
    end
    if not targetCid or targetCid == player.PlayerData.citizenid then
        return false, 'You cannot kick yourself. Use /gangleave or /gangdisband.'
    end

    local members = memberRows(gang.name)
    local found, theirGrade = false, 0
    for i = 1, #members do
        if members[i].citizenid == targetCid then
            found = true
            theirGrade = tonumber(members[i].grade) or 0
            break
        end
    end
    if not found then
        return false, 'That person is not in your gang.'
    end
    if isBossGrade(theirGrade) then
        return false, 'You cannot kick the Boss.'
    end

    local theirName = namesForCids({ targetCid })[targetCid] or 'A member'
    local target = getPlayerByCid(targetCid)
    setPlayerGang(targetCid, 'none', 0)
    notify(src, ('You kicked %s.'):format(theirName), 'inform')
    if target then
        notify(target.PlayerData.source, ('You were kicked from %s.'):format(gang.label), 'error')
    end
    return true
end

local function changeRank(src, targetCid, direction)
    -- direction: 1 = promote, -1 = demote
    local player = getPlayer(src)
    if not player then return false, 'Could not load your character.' end
    local gang = playerGang(player)
    if not gang then return false, 'You are not in a gang.' end
    if not isPlayerBoss(player) then
        return false, 'Only the Boss can change ranks.'
    end
    if not targetCid or targetCid == player.PlayerData.citizenid then
        return false, 'You cannot change your own rank. Use /gangleader to transfer leadership.'
    end

    local members = memberRows(gang.name)
    local found, theirGrade = false, 0
    for i = 1, #members do
        if members[i].citizenid == targetCid then
            found = true
            theirGrade = tonumber(members[i].grade) or 0
            break
        end
    end
    if not found then
        return false, 'That person is not in your gang.'
    end
    if isBossGrade(theirGrade) then
        return false, 'Use /gangleader to transfer the Boss rank.'
    end

    local newGrade = theirGrade + direction
    local ceiling = bossGrade() - 1 -- cannot promote into Boss this way
    if ceiling < 0 then ceiling = 0 end
    if newGrade < 0 then
        return false, 'They are already at the lowest rank.'
    end
    if newGrade > ceiling then
        return false, 'To make them the Boss, use Make Leader (/gangleader). The highest you can promote to is ' .. gradeName(ceiling) .. '.'
    end
    if not (Config.Grades or {})[newGrade] then
        return false, 'That rank does not exist.'
    end

    local ok = setPlayerGang(targetCid, gang.name, newGrade)
    if not ok then
        return false, 'Could not change their rank.'
    end

    local theirName = namesForCids({ targetCid })[targetCid] or 'A member'
    local verb = direction > 0 and 'promoted' or 'demoted'
    notify(src, ('You %s %s to %s.'):format(verb, theirName, gradeName(newGrade)), 'success')
    local target = getPlayerByCid(targetCid)
    if target then
        notify(target.PlayerData.source, ('You were %s to %s in %s.'):format(verb, gradeName(newGrade), gang.label), 'inform')
    end
    return true
end

---------------------------------------------------------------------------
-- XP and payout multipliers
---------------------------------------------------------------------------

local function awardXP(src, action)
    if not Config.Enabled then return false end
    local amount = Config.XP and tonumber(Config.XP[action]) or 0
    if not amount or amount <= 0 then return false end

    local player = getPlayer(src)
    if not player then return false end

    local cid = player.PlayerData.citizenid
    local now = GetGameTimer()
    local cd = (Config.AwardCooldown or 2) * 1000
    awardCD[cid] = awardCD[cid] or {}
    if awardCD[cid][action] and (now - awardCD[cid][action]) < cd then
        return false
    end
    awardCD[cid][action] = now

    -- FiveM Project: police integrity (fp_dirtycop). Flag LEO crime even if they are not in a gang.
    if GetResourceState('fp_dirtycop') == 'started' then
        pcall(function()
            exports.fp_dirtycop:flag(src, action)
        end)
    end

    local gang = playerGang(player)
    if not gang then return false end

    local row = gangs[gang.name] or ensureRow(gang.name, gang.label, '', isBuiltIn(gang.name) and 0 or 1)
    if not row then return false end

    local before = levelInfo(row.xp)
    local newXP = (tonumber(row.xp) or 0) + amount
    local after = levelInfo(newXP)
    saveXP(gang.name, newXP, after.level)
    dbg(('+%d XP for %s on %s (%s) from %s'):format(amount, action, gang.label, gang.name, cid))

    if Config.NotifyOnXP then
        notify(src, ('+%d gang XP for %s (%s).'):format(amount, gang.label, action:gsub('_', ' ')), 'inform', 4000)
    end

    if after.level > before.level then
        local pct = math.floor(((after.multiplier or 1) - 1) * 100 + 0.5)
        notifyGang(
            gang.name,
            ('%s reached level %d! Criminal cash payouts now get a +%d%% bonus.'):format(gang.label, after.level, pct),
            'success'
        )
        print(('[fp_gangs] %s reached level %d (XP %d, +%d%%)'):format(gang.name, after.level, newXP, pct))
    end
    return true
end

local function multiplierFor(src)
    if not Config.Enabled then return 1.0 end
    local player = getPlayer(src)
    if not player then return 1.0 end
    local gang = playerGang(player)
    if not gang then return 1.0 end
    local row = gangs[gang.name]
    local info = levelInfo(row and row.xp or 0)
    return info.multiplier or 1.0
end

-- After a criminal cash payout, add the bonus as a second payment so the
-- original script's amount is never changed. The bonus reason is ignored
-- by this handler so it cannot loop.
AddEventHandler('QBCore:Server:OnMoneyChange', function(src, moneyType, amount, actionType, reason)
    if not Config.Enabled then return end
    if actionType ~= 'add' then return end
    if reason == 'fp_gangs: payout bonus' then return end
    amount = tonumber(amount) or 0
    if amount <= 0 then return end
    if moneyType ~= 'cash' and moneyType ~= 'bank' then return end

    local reasons = Config.MoneyReasons or {}
    if not reasons[reason] then return end

    local player = getPlayer(src)
    if not player then return end
    if not playerGang(player) then return end

    local mult = multiplierFor(src)
    if not mult or mult <= 1.0 then return end

    local bonus = math.floor(amount * (mult - 1.0))
    if bonus < 1 then return end

    -- Defer so we are not adding money inside the same money event.
    SetTimeout(0, function()
        local p = getPlayer(src)
        if not p then return end
        p.Functions.AddMoney(moneyType, bonus, 'fp_gangs: payout bonus')
        if Config.NotifyOnBonus and bonus >= (Config.NotifyBonusMin or 1) then
            local gang = playerGang(p)
            local pct = math.floor((mult - 1) * 100 + 0.5)
            local label = gang and gang.label or 'Your gang'
            notify(src, ('%s (level bonus +%d%%) added $%s.'):format(label, pct, tostring(bonus)), 'success', 6000)
        end
        dbg(('bonus $%s (%s) for reason %s'):format(tostring(bonus), moneyType, tostring(reason)))
    end)
end)

exports('Award', awardXP)
exports('GetMultiplier', multiplierFor)
exports('GetLevel', function(src)
    local player = getPlayer(src)
    if not player then return nil end
    local gang = playerGang(player)
    if not gang then return nil end
    local row = gangs[gang.name]
    return levelInfo(row and row.xp or 0)
end)
exports('ApplyPayout', function(src, amount)
    amount = tonumber(amount) or 0
    return math.floor(amount * multiplierFor(src))
end)

---------------------------------------------------------------------------
-- Resolve a target: server id, or a member name, or a citizenid
---------------------------------------------------------------------------

local function resolveTarget(src, raw)
    raw = trim(raw or '')
    if raw == '' then return nil, 'Enter a server ID or a member\'s name.' end

    local asId = tonumber(raw)
    if asId then
        local target = getPlayer(asId)
        if not target then return nil, 'No player with that server ID is online.' end
        return target.PlayerData.citizenid, target
    end

    -- citizenid (typically 8 characters like ABCD1234)
    if raw:match('^[%w]+$') and #raw >= 6 then
        local cid = raw:upper()
        local player = getPlayer(src)
        local gang = player and playerGang(player)
        if gang then
            for _, m in ipairs(memberRows(gang.name)) do
                if m.citizenid:upper() == cid or m.citizenid == raw then
                    return m.citizenid, getPlayerByCid(m.citizenid)
                end
            end
        end
        -- still try as a live player citizenid
        local live = getPlayerByCid(raw) or getPlayerByCid(cid)
        if live then return live.PlayerData.citizenid, live end
    end

    -- Name search inside the caller's gang (unique match only).
    local player = getPlayer(src)
    local gang = player and playerGang(player)
    if gang then
        local members = describeMembers(gang.name)
        local want = raw:lower()
        local hits = {}
        for i = 1, #members do
            local n = (members[i].name or ''):lower()
            if n == want or n:find(want, 1, true) then
                hits[#hits + 1] = members[i]
            end
        end
        if #hits == 1 then
            return hits[1].citizenid, getPlayerByCid(hits[1].citizenid)
        elseif #hits > 1 then
            return nil, 'More than one member matches that name. Use their server ID.'
        end
    end

    return nil, 'Could not find that person. Use their server ID.'
end

---------------------------------------------------------------------------
-- Callbacks (phone app and client prompts)
---------------------------------------------------------------------------

lib.callback.register('fp_gangs:server:getApp', function(src)
    return appPayload(src)
end)

lib.callback.register('fp_gangs:server:create', function(src, rawName)
    local ok, err = createGang(src, rawName)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:invite', function(src, targetSrc)
    local ok, err = invitePlayer(src, targetSrc)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:respondInvite', function(src, gangName, accept)
    local ok, err = respondInvite(src, gangName, accept == true)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:kick', function(src, citizenid)
    local ok, err = kickMember(src, citizenid)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:promote', function(src, citizenid)
    local ok, err = changeRank(src, citizenid, 1)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:demote', function(src, citizenid)
    local ok, err = changeRank(src, citizenid, -1)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:leave', function(src)
    local ok, err = leaveGang(src)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:disband', function(src)
    local ok, err = disbandGang(src)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

lib.callback.register('fp_gangs:server:transfer', function(src, citizenid)
    local ok, err = transferLeader(src, citizenid)
    if not ok then return { ok = false, reason = err } end
    local payload = appPayload(src)
    payload.ok = true
    return payload
end)

---------------------------------------------------------------------------
-- Commands
-- /gang and /setgang stay in qbx_core and are not replaced.
---------------------------------------------------------------------------

local function joinArgs(args)
    if type(args) == 'table' then
        if args.name and tostring(args.name) ~= '' then return trim(args.name) end
        if args.id and tostring(args.id) ~= '' then return trim(tostring(args.id)) end
        -- ox_lib packs leftover words into args depending on param setup
        local parts = {}
        for k, v in pairs(args) do
            if type(k) == 'number' then parts[k] = tostring(v) end
        end
        if #parts > 0 then return trim(table.concat(parts, ' ')) end
    end
    return trim(args)
end

lib.addCommand('creategang', {
    help = 'Start your own gang. You become the Boss.',
    params = {
        { name = 'name', type = 'longString', help = 'Gang name, e.g. The Kings', optional = true },
    },
}, function(src, args)
    local name = joinArgs(args)
    if name == '' then
        TriggerClientEvent('fp_gangs:client:createPrompt', src, Config.CreateCost or 0, Config.CreateAccount or 'cash')
        return
    end
    local ok, err = createGang(src, name)
    if not ok then notify(src, err, 'error') end
end)

lib.addCommand('ganginvite', {
    help = 'Invite a player to your gang by their server ID.',
    params = {
        { name = 'id', type = 'playerId', help = 'Server ID', optional = true },
    },
}, function(src, args)
    local id = args and (args.id or args[1])
    if not id then
        TriggerClientEvent('fp_gangs:client:invitePrompt', src)
        return
    end
    local ok, err = invitePlayer(src, id)
    if not ok then notify(src, err, 'error') end
end)

lib.addCommand('gangaccept', {
    help = 'Accept a gang invite.',
    params = {
        { name = 'name', type = 'longString', help = 'Gang name (only needed if you have more than one invite)', optional = true },
    },
}, function(src, args)
    local ok, err = respondInvite(src, joinArgs(args), true)
    if not ok then notify(src, err, 'error') end
end)

lib.addCommand('gangdeny', {
    help = 'Decline a gang invite.',
    params = {
        { name = 'name', type = 'longString', help = 'Gang name (only needed if you have more than one invite)', optional = true },
    },
}, function(src, args)
    local ok, err = respondInvite(src, joinArgs(args), false)
    if not ok then notify(src, err, 'error') end
end)

lib.addCommand('gangleave', {
    help = 'Leave your current gang.',
}, function(src)
    local ok, err = leaveGang(src)
    if not ok then notify(src, err, 'error') end
end)

lib.addCommand('gangdisband', {
    help = 'Disband a gang you created. Kicks everyone and deletes the gang.',
}, function(src)
    TriggerClientEvent('fp_gangs:client:confirmDisband', src)
end)

lib.addCommand('gangkick', {
    help = 'Kick a member from your gang.',
    params = {
        { name = 'id', type = 'string', help = 'Server ID or member name', optional = true },
    },
}, function(src, args)
    local raw = joinArgs(args)
    if raw == '' then
        notify(src, 'Usage: /gangkick [server id or name]', 'error')
        return
    end
    -- invite-style numeric id: if they gave a server id, resolve through that player
    local cid, err
    local asId = tonumber(raw)
    if asId then
        local target = getPlayer(asId)
        if not target then notify(src, 'No player with that server ID is online.', 'error') return end
        cid = target.PlayerData.citizenid
    else
        cid, err = resolveTarget(src, raw)
        if not cid then notify(src, err, 'error') return end
    end
    local ok, reason = kickMember(src, cid)
    if not ok then notify(src, reason, 'error') end
end)

lib.addCommand('gangpromote', {
    help = 'Promote a gang member one rank.',
    params = {
        { name = 'id', type = 'string', help = 'Server ID or member name', optional = true },
    },
}, function(src, args)
    local raw = joinArgs(args)
    if raw == '' then notify(src, 'Usage: /gangpromote [server id or name]', 'error') return end
    local cid, err
    local asId = tonumber(raw)
    if asId then
        local target = getPlayer(asId)
        if not target then notify(src, 'No player with that server ID is online.', 'error') return end
        cid = target.PlayerData.citizenid
    else
        cid, err = resolveTarget(src, raw)
        if not cid then notify(src, err, 'error') return end
    end
    local ok, reason = changeRank(src, cid, 1)
    if not ok then notify(src, reason, 'error') end
end)

lib.addCommand('gangdemote', {
    help = 'Demote a gang member one rank.',
    params = {
        { name = 'id', type = 'string', help = 'Server ID or member name', optional = true },
    },
}, function(src, args)
    local raw = joinArgs(args)
    if raw == '' then notify(src, 'Usage: /gangdemote [server id or name]', 'error') return end
    local cid, err
    local asId = tonumber(raw)
    if asId then
        local target = getPlayer(asId)
        if not target then notify(src, 'No player with that server ID is online.', 'error') return end
        cid = target.PlayerData.citizenid
    else
        cid, err = resolveTarget(src, raw)
        if not cid then notify(src, err, 'error') return end
    end
    local ok, reason = changeRank(src, cid, -1)
    if not ok then notify(src, reason, 'error') end
end)

lib.addCommand('gangleader', {
    help = 'Transfer Boss to another member. You become Shot Caller.',
    params = {
        { name = 'id', type = 'string', help = 'Server ID or member name', optional = true },
    },
}, function(src, args)
    local raw = joinArgs(args)
    if raw == '' then notify(src, 'Usage: /gangleader [server id or name]', 'error') return end
    local cid, err
    local asId = tonumber(raw)
    if asId then
        local target = getPlayer(asId)
        if not target then notify(src, 'No player with that server ID is online.', 'error') return end
        cid = target.PlayerData.citizenid
    else
        cid, err = resolveTarget(src, raw)
        if not cid then notify(src, err, 'error') return end
    end
    local ok, reason = transferLeader(src, cid)
    if not ok then notify(src, reason, 'error') end
end)

-- Confirmations from the client (disband dialog, etc.)
RegisterNetEvent('fp_gangs:server:confirmDisband', function()
    local src = source
    local ok, err = disbandGang(src)
    if not ok then notify(src, err, 'error') end
end)

lib.addCommand('makegang', {
    help = 'Admin: start a gang for yourself at no cost.',
    params = {
        { name = 'name', type = 'longString', help = 'Gang name', optional = true },
    },
    restricted = 'group.admin',
}, function(src, args)
    if src == 0 then
        print('[fp_gangs] /makegang must be used in game.')
        return
    end
    local name = joinArgs(args)
    if name == '' then
        notify(src, 'Usage: /makegang [name]  (admin, free)', 'inform')
        return
    end
    local ok, err = createGang(src, name, true)
    if not ok then notify(src, err, 'error') end
end)

---------------------------------------------------------------------------
-- Start-up: create tables, register player-made gangs BEFORE anyone loads
---------------------------------------------------------------------------

local function startUp()
    MySQL.query.await(CREATE_GANGS)
    MySQL.query.await(CREATE_INVITES)
    loadGangs()
    purgeExpiredInvites()
    ready = true

    -- If the resource is started on a live server, put online players whose
    -- saved gang is one of ours back into it in case they loaded too early.
    local online = exports.qbx_core:GetQBPlayers() or {}
    for src, player in pairs(online) do
        if player and player.PlayerData then
            local pdGang = player.PlayerData.gang
            -- If player_groups has a player-made gang and their primary is none,
            -- re-apply it now that the gang is registered.
            local cid = player.PlayerData.citizenid
            for name, row in pairs(gangs) do
                if row.player_created == 1 then
                    local members = memberRows(name)
                    for i = 1, #members do
                        if members[i].citizenid == cid then
                            if not pdGang or pdGang.name == 'none' then
                                setPlayerGang(src, name, tonumber(members[i].grade) or 0)
                            end
                        end
                    end
                end
            end
        end
    end

    print('[fp_gangs] Ready. Players can start a gang with /creategang or the Gang phone app.')
end

AddEventHandler('onResourceStart', function(resource)
    if resource == RESOURCE then
        CreateThread(startUp)
    elseif resource == 'qbx_core' then
        -- qbx_core was restarted: re-register player-made gangs into memory.
        CreateThread(function()
            Wait(500)
            if not ready then return end
            for name, row in pairs(gangs) do
                if row.player_created == 1 then
                    registerWithCore(name, row.label)
                end
            end
        end)
    end
end)

-- oxmysql may already be ready when this resource starts; MySQL.query.await
-- in startUp is enough. This covers the case where we start a little early.
AddEventHandler('onResourceStop', function(resource)
    if resource ~= RESOURCE then return end
    -- Do not RemoveGang on stop: if we are just restarting, players would
    -- briefly have an unknown gang. On a full server stop it does not matter.
end)

AddEventHandler('playerDropped', function()
    local src = source
    local player = getPlayer(src)
    if player and player.PlayerData then
        awardCD[player.PlayerData.citizenid] = nil
    end
end)

CreateThread(function()
    while true do
        Wait(5 * 60 * 1000)
        if ready then purgeExpiredInvites() end
    end
end)

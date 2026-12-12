-- HH-012: who killed me, on clients without the combat log (WoW Forever).
--
-- Forever withholds COMBAT_LOG_EVENT_UNFILTERED, but C_DeathRecap exposes the hits
-- of the last death (probe 2026-09-23, build 1.60.1.69913). Each entry has
-- sourceGUID, sourceName ("Given-Realm", no family name), sourceFlags, event,
-- amount, overkill and timestamp (server epoch). The killing blow has overkill >= 0.
-- Full names and levels come from the enemy cache by GUID.
--
-- If the recap is empty or unavailable, the killer is guessed from the target and
-- recent sightings (confidence "inferred").
--
-- A recap with no enemy player while we were Mind Controlled (or just after) is the
-- priest's kill (Detection/MindControl.lua), and so is a death with no recap at all.
--
-- HH-166 Pressed from the recap, newest first: currentHP is our HP before each hit. Our HP
-- before the oldest enemy player's hit counts only when an older entry, no enemy player's,
-- shows the fight started there (the recap keeps only the last few hits); mobs when an NPC's
-- hit lands within Classify.PRESSED_MOB_WINDOW before that hit or after it.

local addonName, ns = ...

local ForeverDeaths = ns:RegisterModule("ForeverDeaths", {})

local OWNER = "ForeverDeaths"

local TYPE_PLAYER = 0x00000400
local TYPE_NPC = 0x00000800
local TYPE_PET = 0x00001000
local TYPE_GUARDIAN = 0x00002000
local CONTROL_PLAYER = 0x00000100
local REACTION_HOSTILE = 0x00000040

-- The recap may not be ready on the PLAYER_DEAD frame: try again at these delays
local RECAP_RETRY_DELAYS = { 0.3, 1, 2 }

local deathSerial = 0

-- Why a death went unrecorded, in /hh log, so a player who misses one can show us
local function NotRecorded(why)
    ns.Log:Add("info", "Death not recorded: " .. why)
end

-- The newest recap hit, for the log: "Name (flags 66888)" or "?" for what is hidden
local function DescribeHit(entry)
    local U = ns.Utils
    if not entry then return "none" end
    local name = U.AccessibleString(entry.sourceName) or "?"
    local guid = U.AccessibleString(entry.sourceGUID)
    local flags = tonumber(U.Accessible(entry.sourceFlags))
    return string.format("%s, %s, flags %s", name, guid and guid:match("^(%a+)%-") or "GUID hidden",
        flags and tostring(flags) or "hidden")
end

-- "player" | "pet" (hostile, player-controlled) | nil. With the flags hidden, a player of
-- the other faction by GUID still counts (author, 2026-12-07: a one-shot from stealth went
-- unrecorded); duels never kill, so this never counts a duel.
local function HostileKind(entry)
    local U = ns.Utils
    local flags = tonumber(U.Accessible(entry.sourceFlags))
    local guid = U.AccessibleString(entry.sourceGUID)
    if not guid then return nil end
    if not flags then
        return guid:find("^Player%-") and U.IsOtherFactionGUID(guid) and "player" or nil
    end
    if bit.band(flags, REACTION_HOSTILE) == 0 then return nil end
    if bit.band(flags, TYPE_PLAYER) ~= 0 then
        -- Duel opponents are flagged hostile too
        return not U.IsSameFactionGUID(guid) and "player" or nil
    end
    if bit.band(flags, TYPE_PET + TYPE_GUARDIAN) ~= 0 and bit.band(flags, CONTROL_PLAYER) ~= 0 then
        return "pet"
    end
    return nil
end

-- Who a recap entry counts for: { id, guid?, key?, name } or nil (NPC, unknown pet)
local function SourceOf(entry)
    local U = ns.Utils
    local kind = HostileKind(entry)
    local guid = U.AccessibleString(entry.sourceGUID)
    if kind == "player" then
        return { id = guid, guid = guid, name = U.AccessibleString(entry.sourceName) }
    end
    if kind == "pet" then
        local owner = ns.PetOwners:Owner(guid) or ns.PetOwners:ScanFor(guid)
        if owner then
            return { id = owner.guid or ("key:" .. owner.key), guid = owner.guid, key = owner.key, name = owner.name }
        end
        return { unknownPet = true }
    end
    return nil
end

local function EnemyOf(source)
    local DR = ns.DeathReports
    if source.guid then return DR.EnemyFromCache(source.guid, source.name) end
    local record = ns.EnemyCache:ByKey(source.key)
    if record then return DR.EnemyFromRecord(record) end
    return { key = source.key, name = source.key }
end

-- report.pressed from the recap (HH-166), nil when neither part is known
local function PressedFromRecap(events)
    local U = ns.Utils
    local first, firstIndex
    for i, entry in ipairs(events) do
        if HostileKind(entry) then first, firstIndex = entry, i end
    end
    if not first then return nil end
    local firstAt = tonumber(U.Accessible(first.timestamp))
    local mobs, startSeen = false, false
    for i, entry in ipairs(events) do
        local flags = tonumber(U.Accessible(entry.sourceFlags))
        local at = tonumber(U.Accessible(entry.timestamp))
        if flags and bit.band(flags, TYPE_NPC) ~= 0 and at and firstAt
            and at >= firstAt - ns.Classify.PRESSED_MOB_WINDOW then
            mobs = true
        end
        if i > firstIndex and not HostileKind(entry) then startSeen = true end
    end
    local hp
    if startSeen then
        local current = tonumber(U.Accessible(first.currentHP))
        local max = tonumber(U.Accessible(U.SafeCall(C_DeathRecap.GetRecapMaxHealth)))
        hp = current and max and max > 0 and current / max * 100 or nil
    end
    return ns.Classify.Pressed(hp, mobs)
end

local function ReadRecap()
    local U = ns.Utils
    if not C_DeathRecap or not U.SafeCall(C_DeathRecap.HasRecapEvents) then return nil end
    local events = U.SafeCall(C_DeathRecap.GetRecapEvents)
    if type(events) ~= "table" or #events == 0 then return nil end
    return events
end

-- Build the report from recap entries, or nil when no hostile player took part (PvE).
-- Pets and minions count for their owner (Detection/PetOwners.lua).
function ForeverDeaths:ReportFromRecap(events)
    local U = ns.Utils
    local killerId, killerStamp
    local sources, order = {}, {}
    local unknownPet = false
    for _, entry in ipairs(events) do
        local source = SourceOf(entry)
        if source and source.unknownPet then
            unknownPet = true
        elseif source then
            if not sources[source.id] then
                sources[source.id] = source
                order[#order + 1] = source.id
                -- Class, race, sex and given name by GUID for sources never seen on a unit
                if source.guid then ns.EnemyCache:ObserveGUID(source.guid, source.name, "deathrecap") end
            end
            local overkill = tonumber(U.Accessible(entry.overkill))
            if not killerId and overkill and overkill >= 0 then
                killerId = source.id
                killerStamp = tonumber(U.Accessible(entry.timestamp))
            end
            killerStamp = killerStamp or tonumber(U.Accessible(entry.timestamp))
        end
    end

    local confidence = "exact"
    if #order == 0 then
        if not unknownPet then return nil end
        -- Only a pet of unknown owner: the lone enemy hunter/warlock nearby
        local owner = ns.PetOwners:LikelyOwner()
        if not owner then return nil end
        sources[owner.guid] = { id = owner.guid, guid = owner.guid, key = owner.key, name = owner.key }
        order[1] = owner.guid
        confidence = "inferred"
    end

    -- A mob or pet finishing us while an enemy player was hitting us still counts
    -- fully for that player (author, 2026-09-23): the newest hostile player hit
    killerId = killerId or order[1]
    -- A hunter and their pet are two sources (GUID, and the owner's name) but one
    -- attacker: each player once
    local killer = EnemyOf(sources[killerId])
    local named = { [ns.RulesEngine.EnemyId(killer) or killerId] = true }
    local assists = {}
    for _, id in ipairs(order) do
        if id ~= killerId then
            local enemy = EnemyOf(sources[id])
            local enemyId = ns.RulesEngine.EnemyId(enemy) or id
            if not named[enemyId] then
                named[enemyId] = true
                assists[#assists + 1] = enemy
            end
        end
    end
    return {
        t = killerStamp and math.floor(killerStamp) or nil,
        killer = killer,
        assists = assists,
        confidence = confidence,
        pressed = PressedFromRecap(events),
    }
end

function ForeverDeaths:ReportFromFallback()
    local record = ns.EnemyCache:LikelyAttacker(10)
    if not record then return nil end
    return {
        killer = ns.DeathReports.EnemyFromRecord(record),
        assists = {},
        confidence = "inferred",
    }
end

function ForeverDeaths:OnPlayerDead()
    if not ns.Guards:IsActive() then return end
    deathSerial = deathSerial + 1
    local serial = deathSerial
    -- Snapshot now: position and level at the moment of death, not after the retries
    local U = ns.Utils
    local mapID = U.PlayerMapID()
    local x, y = U.PlayerPosition(mapID)
    local deathTime = U.ServerTime()
    local charmer, charmConfidence = ns.MindControl:Charmer(U.Now())
    ns.MindControl:Reset()
    local charmReport = charmer and { killer = charmer, assists = {}, confidence = charmConfidence }

    local attempt = 0
    local function Try()
        if serial ~= deathSerial then return end -- a newer death superseded this one
        attempt = attempt + 1
        local events = ReadRecap()
        local report
        if events then
            report = self:ReportFromRecap(events) or charmReport
            if not report then
                NotRecorded(string.format("the death recap shows no enemy player (%d hit(s), newest: %s)",
                    #events, DescribeHit(events[1])))
                return
            end
        elseif attempt < #RECAP_RETRY_DELAYS then
            C_Timer.After(RECAP_RETRY_DELAYS[attempt + 1] - RECAP_RETRY_DELAYS[attempt], Try)
            return
        else
            report = charmReport or self:ReportFromFallback()
            if not report then
                NotRecorded("no death recap, and no enemy player seen in the last 10 s")
                return
            end
        end
        report.t = report.t or deathTime
        report.mapID, report.x, report.y = mapID, x, y
        ns.Events:Fire("HH_DEATH_REPORT", report, "deathrecap")
    end
    C_Timer.After(RECAP_RETRY_DELAYS[1], Try)
end

ns.Events:Register("HH_INITIALIZED", function()
    if ns.Features.HasCLEU then return end
    ns.Events:Register("PLAYER_DEAD", function() ForeverDeaths:OnPlayerDead() end, OWNER)
end, OWNER)

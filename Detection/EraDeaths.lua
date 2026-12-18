-- HH-011: who killed me, on clients with the combat log (Classic Era).
--
-- Every hit on the player from a hostile player, or from a hostile player's pet or
-- minion, is kept for ATTACKER_WINDOW seconds and credited to the player (pet
-- owners: Detection/PetOwners.lua). The hit with overkill >= 0 is the killing blow.
-- On PLAYER_DEAD the killer and assists are resolved through the enemy cache (level,
-- race, sex) and handed to the report pipeline.
--   - a mob, an unknown pet or a fall finishing us while an enemy player (or his pet)
--     hit us: full kill for that player (author, 2026-09-23)
--   - only a pet of unknown owner hit us: its owner is looked up at death (tooltip),
--     else the single enemy hunter/warlock seen recently gets it as "inferred"
--   - no hostile player and no player-controlled pet: PvE, not reported
--   - Pressed (HH-166): our HP when an enemy player's first hit after a quiet
--     ATTACKER_WINDOW landed, and whether a mob hit us within PRESSED_MOB_WINDOW before it
--     or during the fight (Classify.Pressed), kept in report.pressed
--   - accomplices (author, 2026-11-29): a hostile player who, within ATTACKER_WINDOW,
--     healed or buffed an attacker, or put a debuff on us (stun, slow, fear), is an
--     assist with no damage, so "killed while his friend healed him" is a Duo. Only
--     next to a hostile player who did damage: a debuff alone never makes a PvP death.
--     HH-180: such an assist is marked `accomplice` (never hit us: no Vendetta)
--   - Mind Control (author, 2026-12-12): no enemy hit but a death during the charm or
--     just after it is the priest's kill (Detection/MindControl.lua)

local addonName, ns = ...

local EraDeaths = ns:RegisterModule("EraDeaths", {})

local OWNER = "EraDeaths"

local ATTACKER_WINDOW = 15
local KILLING_BLOW_WINDOW = 2

-- COMBATLOG_OBJECT_* bits (constants may be missing at load time)
local TYPE_PLAYER = 0x00000400
local TYPE_NPC = 0x00000800
local TYPE_PET = 0x00001000
local TYPE_GUARDIAN = 0x00002000
local CONTROL_PLAYER = 0x00000100
local REACTION_HOSTILE = 0x00000040

-- Subevent -> index of the amount argument; overkill follows it
local AMOUNT_INDEX = {
    SWING_DAMAGE = 12,
    RANGE_DAMAGE = 15,
    SPELL_DAMAGE = 15,
    SPELL_PERIODIC_DAMAGE = 15,
    SPELL_BUILDING_DAMAGE = 15,
    DAMAGE_SHIELD = 15,
    DAMAGE_SPLIT = 15,
}

-- An aura from a hostile player: a DEBUFF on us, or a BUFF on one of our attackers
local AURA_EVENTS = { SPELL_AURA_APPLIED = true, SPELL_AURA_REFRESH = true, SPELL_AURA_APPLIED_DOSE = true }
local AURA_TYPE_INDEX = 15
local SPELL_ID_INDEX = 12
-- Mind Control on us or gone: the priest gets a death with no enemy hit (Detection/MindControl.lua)
local CHARM_EVENTS = { SPELL_AURA_APPLIED = true, SPELL_AURA_REFRESH = true, SPELL_AURA_REMOVED = true }
local HEAL_EVENTS = { SPELL_HEAL = true, SPELL_PERIODIC_HEAL = true }

-- A hostile hunter/warlock doing any of these to his own pet reveals the owner
local OWNER_TO_PET = {
    SPELL_SUMMON = true, SPELL_CAST_SUCCESS = true, SPELL_AURA_APPLIED = true,
    SPELL_HEAL = true, SPELL_PERIODIC_HEAL = true, SPELL_ENERGIZE = true,
}

local band = bit.band

local playerGUID
local sameFaction = {}  -- guid -> true/false, memoised (the combat log is hot)
local attackers = {}    -- id (guid, or "key:<key>") -> { guid?, key?, name, damage, lastHit }
local petHits = {}      -- pet guid (owner unknown yet) -> { name, damage, lastHit }
-- guid -> { guid, name, lastHelp, onUs = time?, helped = { guid -> time } }
local accomplices = {}
-- HH-166: the fight's start for Pressed: { at, last, hp (percent before that hit), mobs }
local engage
local lastMobHit
local killingBlow       -- { id, pet?, at }
local lastHit           -- last damage to the player from ANY source, for the death log

local function SourceKind(flags)
    if band(flags, TYPE_PLAYER) ~= 0 then return "player" end
    if band(flags, TYPE_PET) ~= 0 then return "pet" end
    if band(flags, TYPE_GUARDIAN) ~= 0 then return "guardian" end
    if band(flags, TYPE_NPC) ~= 0 then return "npc" end
    return "other"
end

local function IsHostile(flags)
    return band(flags, REACTION_HOSTILE) ~= 0
end

local function IsPlayer(flags)
    return band(flags, TYPE_PLAYER) ~= 0
end

local function IsPlayerPet(flags)
    return type(flags) == "number" and band(flags, TYPE_PET + TYPE_GUARDIAN) ~= 0 and band(flags, CONTROL_PLAYER) ~= 0
end

function EraDeaths:Reset()
    wipe(attackers)
    wipe(petHits)
    wipe(accomplices)
    engage = nil
    killingBlow = nil
end

local function OwnerId(owner)
    return owner.guid or ("key:" .. owner.key)
end

local function KeyOf(who)
    return who.key or (who.name and ns.Utils.PlayerKey(who.name))
end

-- The attacker a player or a pet's owner already is: by GUID, or by name when a pet's
-- owner was learned without a GUID, so a hunter and their pet are one attacker (seen in
-- game 2026-10-30: "Gang 3vs1" for a hunter, their pet and one more)
local function AttackerIdOf(owner)
    local id = OwnerId(owner)
    if attackers[id] then return id end
    local key = KeyOf(owner)
    for otherId, entry in pairs(attackers) do
        if (owner.guid and entry.guid == owner.guid) or (key and KeyOf(entry) == key) then
            return otherId
        end
    end
    return id
end

local function Hit(owner, amount, overkill, now)
    local id = AttackerIdOf(owner)
    local entry = attackers[id]
    if not entry then
        entry = { guid = owner.guid, key = owner.key, name = owner.name, damage = 0 }
        attackers[id] = entry
    end
    entry.guid = entry.guid or owner.guid
    entry.damage = entry.damage + (amount or 0)
    entry.lastHit = now
    if overkill and overkill >= 0 then
        killingBlow = { id = id, at = now }
    end
end

-- A new accomplice drops the ones older than the window, so a long life in a busy
-- zone never piles up every healer in range
local function Accomplice(guid, name, now)
    local entry = accomplices[guid]
    if not entry then
        for otherGUID, other in pairs(accomplices) do
            if now - other.lastHelp > ATTACKER_WINDOW then accomplices[otherGUID] = nil end
        end
        entry = { guid = guid, name = name, helped = {} }
        accomplices[guid] = entry
    end
    entry.lastHelp = now
    return entry
end

-- A hostile player's heal, buff or debuff: who they helped, or that they hit us without damage
local function NoteAccomplice(subevent, sourceGUID, sourceName, destGUID, destFlags)
    local auraType = AURA_EVENTS[subevent] and select(AURA_TYPE_INDEX, CombatLogGetCurrentEventInfo())
    local now = ns.Utils.Now()
    if destGUID == playerGUID then
        if auraType == "DEBUFF" then Accomplice(sourceGUID, sourceName, now).onUs = now end
        return
    end
    if destGUID == sourceGUID or type(destFlags) ~= "number" or not IsPlayer(destFlags) then return end
    if HEAL_EVENTS[subevent] or auraType == "BUFF" then
        Accomplice(sourceGUID, sourceName, now).helped[destGUID] = now
    end
end

-- An enemy player's (or their pet's) hit of `amount` on us: the first after a quiet
-- ATTACKER_WINDOW starts the fight, with our HP before it
local function NoteEngage(amount, now)
    if engage and now - engage.last <= ATTACKER_WINDOW then
        engage.last = now
        return
    end
    local U = ns.Utils
    local health = tonumber(U.Accessible(U.SafeCall(UnitHealth, "player")))
    local max = tonumber(U.Accessible(U.SafeCall(UnitHealthMax, "player")))
    local hp = health and max and max > 0 and math.min(100, (health + (amount or 0)) / max * 100) or nil
    engage = { at = now, last = now, hp = hp,
        mobs = lastMobHit ~= nil and now - lastMobHit <= ns.Classify.PRESSED_MOB_WINDOW }
end

-- A mob's hit on us: Pressed when it comes shortly before an enemy player's first hit or
-- during the fight
local function NoteMobHit(now)
    lastMobHit = now
    if engage and now - engage.last <= ATTACKER_WINDOW then engage.mobs = true end
end

local function IsFriendlyPlayer(guid)
    local friendly = sameFaction[guid]
    if friendly == nil then
        friendly = ns.Utils.IsSameFactionGUID(guid)
        sameFaction[guid] = friendly
    end
    return friendly
end

-- Mind Control on us, or gone. The charm puts us on the priest's side, so the log may no
-- longer flag him hostile: a player of the other faction by GUID is enough
local function NoteCharm(subevent, sourceGUID, sourceName, sourceFlags)
    if not ns.MindControl:IsSpell((select(SPELL_ID_INDEX, CombatLogGetCurrentEventInfo()))) then return end
    if subevent == "SPELL_AURA_REMOVED" then
        ns.MindControl:Ended(ns.Utils.Now())
    elseif IsPlayer(sourceFlags) and not IsFriendlyPlayer(sourceGUID) then
        ns.EnemyCache:ObserveGUID(sourceGUID, sourceName, "combatlog")
        ns.MindControl:Began({ guid = sourceGUID, name = sourceName })
    end
end

function EraDeaths:OnCombatLog()
    local _, subevent, _, sourceGUID, sourceName, sourceFlags, _, destGUID, _, destFlags =
        CombatLogGetCurrentEventInfo()
    if type(sourceFlags) ~= "number" then return end

    -- Every hit on us, whoever it came from, for the death log (/hh debug)
    playerGUID = playerGUID or ns.Utils.UnitGUID("player")
    if destGUID == playerGUID and AMOUNT_INDEX[subevent] then
        local _, overkill = select(AMOUNT_INDEX[subevent], CombatLogGetCurrentEventInfo())
        local kind = SourceKind(sourceFlags)
        lastHit = { name = sourceName, kind = kind, hostile = IsHostile(sourceFlags),
            subevent = subevent, overkill = overkill, at = ns.Utils.Now() }
        if kind == "npc" then NoteMobHit(lastHit.at) end
    end

    if destGUID == playerGUID and CHARM_EVENTS[subevent] then NoteCharm(subevent, sourceGUID, sourceName, sourceFlags) end

    if not IsHostile(sourceFlags) then return end

    if IsPlayer(sourceFlags) then
        -- Duel opponents are flagged hostile: drop players of our own faction
        if IsFriendlyPlayer(sourceGUID) then return end
        -- Any hostile player in the log is worth caching (GUID, name, class, race)
        ns.EnemyCache:ObserveGUID(sourceGUID, sourceName, "combatlog")
        -- A hunter/warlock summoning, healing or buffing his pet reveals the owner
        if OWNER_TO_PET[subevent] and IsPlayerPet(destFlags) and not ns.PetOwners:Owner(destGUID) then
            local _, classFile = ns.Utils.SafeCall(GetPlayerInfoByGUID, sourceGUID)
            if subevent == "SPELL_SUMMON" or ns.PetOwners.PET_CLASSES[classFile] then
                ns.PetOwners:Learn(destGUID, sourceName, sourceGUID)
            end
        end
        if AURA_EVENTS[subevent] or HEAL_EVENTS[subevent] then
            NoteAccomplice(subevent, sourceGUID, sourceName, destGUID, destFlags)
        end
    end

    if destGUID ~= playerGUID then return end
    local amountIndex = AMOUNT_INDEX[subevent]
    if not amountIndex then return end
    local amount, overkill = select(amountIndex, CombatLogGetCurrentEventInfo())
    amount, overkill = tonumber(amount), tonumber(overkill)
    local now = ns.Utils.Now()
    if IsPlayer(sourceFlags) or IsPlayerPet(sourceFlags) then NoteEngage(amount, now) end

    if IsPlayer(sourceFlags) then
        Hit({ guid = sourceGUID, name = sourceName }, amount, overkill, now)
    elseif IsPlayerPet(sourceFlags) then
        local owner = ns.PetOwners:Owner(sourceGUID)
        if owner then
            Hit(owner, amount, overkill, now)
        else
            -- Owner unknown for now: resolved at death
            local pet = petHits[sourceGUID] or { name = sourceName, damage = 0 }
            pet.damage = pet.damage + (amount or 0)
            pet.lastHit = now
            petHits[sourceGUID] = pet
            if overkill and overkill >= 0 then
                killingBlow = { pet = sourceGUID, at = now }
            end
        end
    end
end

-- Pets whose owner was unknown during the fight: look again now (tooltip scan)
local function ResolvePetHits(now)
    local unresolved = false
    for petGUID, pet in pairs(petHits) do
        if now - pet.lastHit <= ATTACKER_WINDOW then
            local owner = ns.PetOwners:Owner(petGUID) or ns.PetOwners:ScanFor(petGUID)
            if owner then
                local id = AttackerIdOf(owner)
                local entry = attackers[id] or { guid = owner.guid, key = owner.key, name = owner.name, damage = 0, lastHit = 0 }
                entry.damage = entry.damage + pet.damage
                entry.lastHit = math.max(entry.lastHit, pet.lastHit)
                attackers[id] = entry
                if killingBlow and killingBlow.pet == petGUID then
                    killingBlow = { id = id, at = killingBlow.at }
                end
            else
                unresolved = true
                ns:Debug("Death: pet", tostring(pet.name), "dealt", pet.damage, "- owner unknown")
            end
        end
    end
    return unresolved
end

-- Hostile players (and resolved pet owners) who hit us within the window, most damage first
function EraDeaths:RecentAttackers(now)
    local list = {}
    for id, entry in pairs(attackers) do
        if now - entry.lastHit <= ATTACKER_WINDOW then
            entry.id = id
            list[#list + 1] = entry
        else
            attackers[id] = nil
        end
    end
    table.sort(list, function(a, b) return a.damage > b.damage end)
    return list
end

-- Accomplices of the attackers in `list` (heals or buffs on them, or a debuff on us
-- within the window), appended with no damage so they never take the killing blow
function EraDeaths:AddAccomplices(list, now)
    local inFight = {}
    for _, entry in ipairs(list) do
        if entry.guid then inFight[entry.guid] = true end
    end
    for guid, accomplice in pairs(accomplices) do
        if not inFight[guid] then
            local joined = accomplice.onUs and now - accomplice.onUs <= ATTACKER_WINDOW
            for helped, at in pairs(accomplice.helped) do
                joined = joined or (inFight[helped] and now - at <= ATTACKER_WINDOW)
            end
            if joined then
                list[#list + 1] = { guid = guid, name = accomplice.name, damage = 0, lastHit = accomplice.lastHelp, id = guid,
                    accomplice = true }
            end
        end
    end
end

function EraDeaths:OnPlayerDead()
    if not ns.Guards:IsActive() then
        self:Reset()
        return
    end
    local now = ns.Utils.Now()
    local petUnresolved = ResolvePetHits(now)
    local list = self:RecentAttackers(now)
    local charmReport = ns.MindControl:Report(now)

    -- Death log: what landed the last hit, and which enemy players were on us
    if lastHit then
        ns:Debug(string.format("Death: last hit %s (%s, %s) %s overkill %s, %.1fs before death",
            tostring(lastHit.name), lastHit.kind, lastHit.hostile and "hostile" or "not hostile",
            tostring(lastHit.subevent), tostring(lastHit.overkill), now - lastHit.at))
    end
    for _, entry in ipairs(list) do
        ns:Debug(string.format("Death: enemy player %s dealt %d, last hit %.1fs before death%s", tostring(entry.name),
            entry.damage, now - entry.lastHit, killingBlow and killingBlow.id == entry.id and " (killing blow)" or ""))
    end
    lastHit = nil

    local confidence = "exact"
    if #list == 0 and petUnresolved then
        -- Only a pet of unknown owner was on us: the lone enemy hunter/warlock nearby
        local owner = ns.PetOwners:LikelyOwner()
        if owner then
            list = { { guid = owner.guid, key = owner.key, name = owner.key, damage = 0, lastHit = now, id = owner.guid } }
            confidence = "inferred"
            ns:Debug("Death: pet owner guessed as", owner.key)
        end
    end

    if #list == 0 then
        self:Reset()
        if charmReport then
            ns:Debug("Death: Mind Controlled by", tostring(charmReport.killer.key or charmReport.killer.name))
            ns.Events:Fire("HH_DEATH_REPORT", charmReport, "combatlog")
        end
        return
    end

    -- A mob, an unknown pet or a fall finishing us while an enemy player was on us
    -- still counts fully for that player, even for a single hit (author,
    -- 2026-09-23). The one who dealt the most damage is the killer.
    local killerEntry
    if killingBlow and killingBlow.id and now - killingBlow.at <= KILLING_BLOW_WINDOW and attackers[killingBlow.id] then
        killerEntry = attackers[killingBlow.id]
    else
        killerEntry = list[1]
    end

    self:AddAccomplices(list, now)
    local report = { killer = ns.DeathReports.EnemyOf(killerEntry), assists = {}, confidence = confidence,
        pressed = engage and ns.Classify.Pressed(engage.hp, engage.mobs) or nil }
    for _, entry in ipairs(list) do
        if entry ~= killerEntry then
            local assist = ns.DeathReports.EnemyOf(entry)
            assist.accomplice = entry.accomplice
            report.assists[#report.assists + 1] = assist
        end
    end
    self:Reset()
    ns.Events:Fire("HH_DEATH_REPORT", report, "combatlog")
end

ns.Events:Register("HH_INITIALIZED", function()
    if not ns.Features.HasCLEU then return end
    playerGUID = ns.Utils.UnitGUID("player")
    ns.Events:Register("COMBAT_LOG_EVENT_UNFILTERED", function() EraDeaths:OnCombatLog() end, OWNER)
    ns.Events:Register("PLAYER_DEAD", function() EraDeaths:OnPlayerDead() end, OWNER)
    ns.Events:Register("HH_SUSPEND_CHANGED", function() EraDeaths:Reset() end, OWNER)
    -- Second line of defence: nothing hit during a duel may count toward a later death
    ns.Events:Register("DUEL_FINISHED", function() EraDeaths:Reset() end, OWNER)
end, OWNER)

-- HH-165: proof that we fought an enemy player, not only that one had us targeted.
--
-- Author, 2026-11-29 (Tanaris: grouped with Vieta on mobs, an Alliance player in combat
-- had one of us targeted, Vieta got a Skirmish alert naming the author, nobody hit
-- anybody): we fought when we attacked an enemy player (a spell, a swing, a shot, a debuff),
-- an enemy player's attack or debuff landed on us, we healed a player fighting enemy
-- players, our killing blow killed one, or one killed us. Targeting never counts, and a
-- group's shared honorable kill does not either. Only our own player: a group member's
-- attack proves their fight, not ours.
--   Classic Era  the combat log, live and by GUID. It also names the players of both
--                sides who hit each other (IsProven, for the war fighters).
--   WoW Forever  no combat log for addons (ADDON_ACTION_FORBIDDEN, re-checked 2026-11-29).
--                When combat ends, Blizzard's damage meter lists every hit we took with
--                isMob (probe 2026-11-29: a hyena true, a Hunter's shots false), readable
--                only out of combat (SecretWhenInCombat). A player's hit proves the fight;
--                none while a duel of ours ended in that combat. Our own attacks and heals
--                prove nothing there: in the meter's DamageDone and HealingDone isMob is
--                false on a mob and on ourselves too (probe 2026-11-29). PARTY_KILL proves
--                our killing blow at once.
-- Fires HH_FIGHT_PROVEN(enemyGUID?) on each proof, and HH_COMBAT_JUDGED(proven) once a
-- combat that ended has been judged; Alerts/Hotspots.lua pings only for a proven fight.
-- Research: docs/research/forever-damage-source.md (website repo).

local addonName, ns = ...

local Fights = ns:RegisterModule("Fights", {})

local OWNER = "Fights"

Fights.RECENT = 15
Fights.METER_DELAY = 0.5
Fights.SESSION_CURRENT = 1
Fights.DAMAGE_TAKEN = 7

local TYPE_PLAYER = 0x00000400
local TYPE_PET = 0x00001000
local TYPE_GUARDIAN = 0x00002000
local CONTROL_PLAYER = 0x00000100
local REACTION_HOSTILE = 0x00000040
local REACTION_FRIENDLY = 0x00000010

local ATTACKS = {
    SWING_DAMAGE = true, RANGE_DAMAGE = true, SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true,
    SWING_MISSED = true, RANGE_MISSED = true, SPELL_MISSED = true, SPELL_PERIODIC_MISSED = true,
}
local AURAS = { SPELL_AURA_APPLIED = true, SPELL_AURA_REFRESH = true, SPELL_AURA_APPLIED_DOSE = true }
local HEALS = { SPELL_HEAL = true, SPELL_PERIODIC_HEAL = true }
local AURA_TYPE_INDEX = 15

local band = bit.band

local provenAt
local me
local sameFaction = {}
-- guid -> Now() of the newest proof: players of either side seen hitting the other side (Era)
local fighting = {}
local lastPrune = 0
local combatStart, duelAt

local function IsEnemyPlayer(flags, guid)
    if band(flags, TYPE_PLAYER) == 0 or band(flags, REACTION_HOSTILE) == 0 then return false end
    local same = sameFaction[guid]
    if same == nil then
        same = ns.Utils.IsSameFactionGUID(guid) and true or false
        sameFaction[guid] = same
    end
    return not same
end

local function IsEnemyPet(flags)
    return band(flags, TYPE_PET + TYPE_GUARDIAN) ~= 0 and band(flags, CONTROL_PLAYER) ~= 0
        and band(flags, REACTION_HOSTILE) ~= 0
end

local function IsFriendlyPlayer(flags)
    return band(flags, TYPE_PLAYER) ~= 0 and band(flags, REACTION_FRIENDLY) ~= 0
end

-- Each new name drops the ones older than RECENT, at most once per RECENT
local function Note(guid, now)
    if now - lastPrune > Fights.RECENT then
        lastPrune = now
        for other, at in pairs(fighting) do
            if now - at > Fights.RECENT then fighting[other] = nil end
        end
    end
    fighting[guid] = now
end

function Fights:Prove(enemyGUID)
    local now = ns.Utils.Now()
    provenAt = now
    if enemyGUID then Note(enemyGUID, now) end
    ns.Events:Fire("HH_FIGHT_PROVEN", enemyGUID)
end

-- We fought an enemy player within RECENT seconds
function Fights:Proven()
    return provenAt ~= nil and ns.Utils.Now() - provenAt <= self.RECENT
end

-- This player hit, or was hit by, a player of the other side within RECENT: on Era from
-- the combat log, on Forever only the enemy a proof named
function Fights:IsProven(guid)
    local at = guid and fighting[guid]
    return at ~= nil and ns.Utils.Now() - at <= self.RECENT
end

-- A fighter's mark for the wars (WEB-128): true seen hitting the other side; false seen
-- only by the target rule where a hit would have shown (Era's combat log, or an ally of ours
-- on Forever, who never counts by the target rule alone); nil when nobody can tell (an
-- enemy on Forever)
function Fights:Mark(guid, side)
    if self:IsProven(guid) then return true end
    if ns.Features.HasCLEU or side == "ally" then return false end
    return nil
end

local function IsDebuff(subevent)
    return AURAS[subevent] and select(AURA_TYPE_INDEX, CombatLogGetCurrentEventInfo()) == "DEBUFF"
end

function Fights:OnCombatLog()
    local _, subevent, _, sourceGUID, _, sourceFlags, _, destGUID, _, destFlags = CombatLogGetCurrentEventInfo()
    if type(sourceFlags) ~= "number" or type(destFlags) ~= "number" then return end
    local attack = ATTACKS[subevent]
    if not attack and not AURAS[subevent] and not HEALS[subevent] and subevent ~= "PARTY_KILL" then return end
    me = me or ns.Utils.UnitGUID("player")
    if sourceGUID == me then
        if (attack or subevent == "PARTY_KILL" or IsDebuff(subevent)) and IsEnemyPlayer(destFlags, destGUID) then
            self:Prove(destGUID)
        elseif HEALS[subevent] and destGUID ~= me and self:IsProven(destGUID) then
            self:Prove()
        end
    elseif destGUID == me then
        if (attack or IsDebuff(subevent)) then
            if IsEnemyPlayer(sourceFlags, sourceGUID) then
                self:Prove(sourceGUID)
            elseif IsEnemyPet(sourceFlags) and not ns.Duels:Dueling() then
                self:Prove()
            end
        end
    elseif attack then
        local now = ns.Utils.Now()
        if IsEnemyPlayer(sourceFlags, sourceGUID) and IsFriendlyPlayer(destFlags) then
            Note(sourceGUID, now)
            Note(destGUID, now)
        elseif IsFriendlyPlayer(sourceFlags) and IsEnemyPlayer(destFlags, destGUID) then
            Note(sourceGUID, now)
            Note(destGUID, now)
        end
    end
end

-- Forever: whether the damage meter's last combat holds a hit by a player. Secret or
-- missing values count as no proof.
function Fights:MeterHasPlayerHit()
    local U = ns.Utils
    local meter = _G.C_DamageMeter
    local guid = U.UnitGUID("player")
    if not meter or not guid then return false end
    local source = U.SafeCall(meter.GetCombatSessionSourceFromType, self.SESSION_CURRENT, self.DAMAGE_TAKEN, guid)
    local spells = type(source) == "table" and U.Accessible(source.combatSpells)
    if type(spells) ~= "table" then return false end
    for _, spell in ipairs(spells) do
        local details = type(spell) == "table" and U.Accessible(spell.combatSpellDetails)
        if type(details) == "table" and U.Accessible(details.isMob) == false then return true end
    end
    return false
end

-- The meter is read at once, while no new combat can hide it, and once more METER_DELAY
-- later in case it was not complete yet
function Fights:OnCombatEnd()
    local started = combatStart
    combatStart = nil
    local Events = ns.Events
    if ns.Features.HasCLEU or not started or (duelAt and duelAt >= started) then
        Events:Fire("HH_COMBAT_JUDGED", self:Proven())
        return
    end
    if self:MeterHasPlayerHit() then
        self:Prove()
        Events:Fire("HH_COMBAT_JUDGED", true)
        return
    end
    C_Timer.After(self.METER_DELAY, function()
        local proven = not ns.Utils.SafeCall(UnitAffectingCombat, "player") and Fights:MeterHasPlayerHit()
        if proven then Fights:Prove() end
        Events:Fire("HH_COMBAT_JUDGED", proven and true or Fights:Proven())
    end)
end

-- Forever: PARTY_KILL(attackerGUID, targetGUID) for our own killing blow
function Fights:OnPartyKill(attackerGUID, targetGUID)
    local U = ns.Utils
    attackerGUID, targetGUID = U.AccessibleString(attackerGUID), U.AccessibleString(targetGUID)
    if not attackerGUID or attackerGUID ~= U.UnitGUID("player") or not targetGUID then return end
    if targetGUID:match("^Player%-") and not U.IsSameFactionGUID(targetGUID) then self:Prove(targetGUID) end
end

function Fights:OnDeathRecorded(report)
    local U = ns.Utils
    if report.confidence == "sim" or not (report.victim and U.SameCharacter(report.victim.key, U.UnitKey("player"))) then
        return
    end
    self:Prove(report.killer and report.killer.guid)
end

ns.Events:Register("HH_INITIALIZED", function()
    local Events = ns.Events
    Events:Register("PLAYER_REGEN_DISABLED", function() combatStart = ns.Utils.Now() end, OWNER)
    Events:Register("PLAYER_REGEN_ENABLED", function() Fights:OnCombatEnd() end, OWNER)
    Events:Register("DUEL_FINISHED", function() duelAt = ns.Utils.Now() end, OWNER)
    Events:Register("HH_DEATH_RECORDED", function(_, report) Fights:OnDeathRecorded(report) end, OWNER)
    if ns.Features.HasCLEU then
        Events:Register("COMBAT_LOG_EVENT_UNFILTERED", function() Fights:OnCombatLog() end, OWNER)
    else
        Events:Register("PARTY_KILL", function(_, attacker, target) Fights:OnPartyKill(attacker, target) end, OWNER)
    end
end, OWNER)

-- Mind Control deaths (author, 2026-12-12): a priest who Mind Controls us and walks us
-- off a cliff, into lava or into mobs kills us without a hit of his own, so the death
-- recap and the attacker list show no enemy player. A death during the charm, or within
-- GRACE seconds after it ends, with no enemy player's hit is the priest's kill.
--   - Era: the combat log names the caster (EraDeaths feeds Began/Ended): exact
--   - Forever: UNIT_AURA on the player alone (spell IDs and names readable, probe
--     2026-12-12). The caster is known only when he has a unit token (target,
--     nameplate...): exact. Otherwise the one enemy priest seen within GUESS_WINDOW:
--     inferred. Two or more priests nearby: no guess
-- Only Mind Control: any other debuff alone still never makes a PvP death.
--
--   MindControl:Report(now) -> the death report for the priest, or nil; the charm is
--   forgotten either way, so it never counts for a later death

local addonName, ns = ...

local MindControl = ns:RegisterModule("MindControl", {})

local OWNER = "MindControl"

MindControl.SPELLS = { [605] = true, [10911] = true, [10912] = true }
MindControl.GRACE = 5
MindControl.GUESS_WINDOW = 10
MindControl.MAX_AURAS = 40

-- The charm on us: { caster = { guid?, key?, name }?, guess (the lone priest when it began)?, endedAt? }
local charm

function MindControl:Ended(now)
    if charm and not charm.endedAt then charm.endedAt = now end
end

function MindControl:Reset()
    charm = nil
end

function MindControl:IsSpell(spellId)
    return self.SPELLS[tonumber(ns.Utils.Accessible(spellId))] == true
end

-- The one enemy priest seen on a unit within GUESS_WINDOW, nil for none or several
local function LonePriest()
    local candidate
    for _, record in pairs(ns.db and ns.db.enemies or {}) do
        if record.guid and record.class == "PRIEST"
            and ns.EnemyCache:SeenWithin(record.guid, MindControl.GUESS_WINDOW) then
            if candidate then return nil end
            candidate = record
        end
    end
    return candidate
end

-- A charm begins. With no caster, the lone priest is guessed now, while he is near
function MindControl:Began(caster)
    charm = { caster = caster, guess = not caster and LonePriest() or nil }
end

-- The priest of a charm still running or ended within GRACE: enemy, confidence, or nil
local function Charmer(now)
    if not charm or (charm.endedAt and now - charm.endedAt > MindControl.GRACE) then return nil end
    local caster = charm.caster
    if caster then return ns.DeathReports.EnemyOf(caster), "exact" end
    local priest = charm.guess or LonePriest()
    if priest then return ns.DeathReports.EnemyFromRecord(priest), "inferred" end
    return nil
end

function MindControl:Report(now)
    local killer, confidence = Charmer(now)
    charm = nil
    if not killer then return nil end
    return { killer = killer, assists = {}, confidence = confidence }
end

-- The caster of a Mind Control aura on us, when he has a unit token
local function CasterOf(aura)
    local unit = ns.Utils.AccessibleString(aura.sourceUnit)
    local record = unit and ns.EnemyCache:ObserveUnit(unit, "mindcontrol")
    if not record then return nil end
    return { guid = record.guid, key = record.key, name = record.key }
end

-- Whether the game says we are charmed: true, false, or nil when it cannot be read
local function Charmed()
    local U = ns.Utils
    return U.Accessible(U.SafeCall(_G.UnitIsCharmed, "player"))
end

-- The Mind Control among our harmful auras, and whether an aura could not be read (in
-- combat on WoW Forever its spell ID may be a secret value)
local function FindCharm()
    local U = ns.Utils
    local unreadable = false
    for i = 1, MindControl.MAX_AURAS do
        local result = U.SafeCall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HARMFUL")
        if result == nil then break end
        local aura = U.Accessible(result)
        local spellId = type(aura) == "table" and U.Accessible(aura.spellId) or nil
        if spellId == nil then
            unreadable = true
        elseif MindControl.SPELLS[tonumber(spellId)] then
            return aura, unreadable
        end
    end
    return nil, unreadable
end

-- Forever: a charm begins or ends. When an aura cannot be read, the game's charmed state
-- decides (author, 2026-12-13: a player's report that spell IDs may be secret in combat),
-- the caster then guessed as the lone priest; when neither can be read, nothing changes,
-- so a running charm is never ended by a guess
function MindControl:ScanPlayer()
    local aura, unreadable = FindCharm()
    if aura then
        if not charm or charm.endedAt then
            self:Began(CasterOf(aura))
        elseif not charm.caster then
            charm.caster = CasterOf(aura)
        end
        return
    end
    local charmed = unreadable and Charmed()
    if charmed == true then
        if not charm or charm.endedAt then self:Began(nil) end
    elseif not unreadable or charmed == false then
        self:Ended(ns.Utils.Now())
    end
end

-- Whether a UNIT_AURA update can start or end a charm: a full update, anything while
-- charmed, or a Mind Control added. Most updates are none of these. On WoW Forever the
-- update's fields may be secret values, which may not be tested (seen in game 2026-12-13:
-- an error on every aura change): what cannot be read counts as a maybe, and the auras
-- are read
function MindControl:Matters(info)
    if type(info) ~= "table" or (charm and not charm.endedAt) then return true end
    local U = ns.Utils
    if U.Accessible(info.isFullUpdate) ~= false then return true end
    if info.addedAuras == nil then return false end
    local added = U.Accessible(info.addedAuras)
    if type(added) ~= "table" then return true end
    for _, aura in ipairs(added) do
        local readable = U.Accessible(aura)
        if type(readable) ~= "table" or self:IsSpell(readable.spellId) then return true end
    end
    return false
end

function MindControl:OnPlayerAura(info)
    if ns.Guards:IsActive() and self:Matters(info) then self:ScanPlayer() end
end

ns.Events:Register("HH_INITIALIZED", function()
    ns.Events:Register("HH_SUSPEND_CHANGED", function() MindControl:Reset() end, OWNER)
    if ns.Features.HasCLEU or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
    MindControl.frame = MindControl.frame or CreateFrame("Frame")
    MindControl.frame:RegisterUnitEvent("UNIT_AURA", "player")
    MindControl.frame:SetScript("OnEvent", function(_, _, _, info) MindControl:OnPlayerAura(info) end)
end, OWNER)

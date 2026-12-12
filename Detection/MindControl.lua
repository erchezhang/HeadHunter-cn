-- Mind Control deaths (author, 2026-12-12): a priest who Mind Controls us and walks us
-- off a cliff, into lava or into mobs kills us without a hit of his own, so the death
-- recap and the attacker list show no enemy player. A death during the charm, or within
-- GRACE seconds after it ends, with no enemy player's hit is the priest's kill.
--   - Era: the combat log names the caster (EraDeaths feeds Began/Ended): exact
--   - Forever: UNIT_AURA on the player (spell IDs and names readable, probe
--     2026-12-12). The caster is known only when he has a unit token (target,
--     nameplate...): exact. Otherwise the one enemy priest seen within GUESS_WINDOW:
--     inferred. Two or more priests nearby: no guess
-- Only Mind Control: any other debuff alone still never makes a PvP death.
--
--   MindControl:Charmer(now) -> enemy (DeathReports shape), confidence  or nil

local addonName, ns = ...

local MindControl = ns:RegisterModule("MindControl", {})

local OWNER = "MindControl"

MindControl.SPELLS = { [605] = true, [10911] = true, [10912] = true }
MindControl.GRACE = 5
MindControl.GUESS_WINDOW = 10

-- The charm on us: { caster = { guid?, key?, name }?, endedAt? }
local charm

function MindControl:Began(caster)
    charm = { caster = caster }
end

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

function MindControl:Charmer(now)
    if not charm or (charm.endedAt and now - charm.endedAt > self.GRACE) then return nil end
    local DR = ns.DeathReports
    local caster = charm.caster
    if caster and caster.guid then return DR.EnemyFromCache(caster.guid, caster.name), "exact" end
    if caster and caster.key then
        local record = ns.EnemyCache:ByKey(caster.key)
        return record and DR.EnemyFromRecord(record) or { key = caster.key, name = caster.key }, "exact"
    end
    local priest = LonePriest()
    if priest then return DR.EnemyFromRecord(priest), "inferred" end
    return nil
end

-- The caster of a Mind Control aura on us, when he has a unit token
local function CasterOf(aura)
    local unit = ns.Utils.AccessibleString(aura.sourceUnit)
    local record = unit and ns.EnemyCache:ObserveUnit(unit, "mindcontrol")
    if not record then return nil end
    return { guid = record.guid, key = record.key, name = record.key }
end

-- Forever: Mind Control appearing on us, or gone
function MindControl:OnPlayerAura()
    local U = ns.Utils
    local now = U.Now()
    for i = 1, 40 do
        local aura = U.SafeCall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HARMFUL")
        if type(aura) ~= "table" then break end
        if self:IsSpell(aura.spellId) then
            if not charm or charm.endedAt then
                self:Began(CasterOf(aura))
            elseif not charm.caster then
                charm.caster = CasterOf(aura)
            end
            return
        end
    end
    self:Ended(now)
end

ns.Events:Register("HH_INITIALIZED", function()
    ns.Events:Register("HH_SUSPEND_CHANGED", function() MindControl:Reset() end, OWNER)
    if ns.Features.HasCLEU or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
    ns.Events:Register("UNIT_AURA", function(_, unit)
        if unit == "player" and ns.Guards:IsActive() then MindControl:OnPlayerAura() end
    end, OWNER)
end, OWNER)

-- HH-180: Vendetta (author, 2026-12-18). Every enemy player who hit us in a PvP death,
-- the killer and each assist, is our Vendetta until we or our group bring them down, or
-- until DURATION (30 days) after their last hit on us. A new death by them starts it again.
--
-- Local only: nothing is sent to other players or to the website. It is read from our
-- own deaths (Detection/DeathReports.lua, kept 30 days), so the same DURATION ends both.
--   who      the killer and the assists who hit us. Classic Era accomplices (healed or
--            buffed an attacker, or stunned or slowed us, never hit us) are marked
--            `accomplice` in the report (Detection/EraDeaths.lua) and left out
--   ended    by our side bringing them down (HH_ENEMY_BROUGHT_DOWN from Sync/Justice.lua:
--            our blow, our group's, or our honor for it; WoW Forever only while they are our
--            target or have a nameplate, Sync/Witness.lua). Kept in the home table
--            `vendettas`: our character key -> enemy id -> time served
--   ignored  battlegrounds, arenas, dungeons and raids: no deaths are recorded there and
--            Justice brings nobody down there (Core/Guards.lua)
--
-- Shown as a red crossed-swords mark on nameplates (UI/Nameplates.lua), a line on their
-- tooltip (UI/TooltipLine.lua), the mark on My deaths rows (UI/MainWindow.lua), and an
-- alert when one is seen (Alerts/Sighting.lua). Revenge says "Vendetta served".
--
--   Vendetta.Participants(report) -> { { enemy, killingBlow } }, the killer first
--   Vendetta:All(now)             -> id -> { id, key, guid, enemy, lastHit }, cached
--   Vendetta:Compute(now)         -> the same, counted from the deaths now
--   Vendetta:For(key, guid, now)  -> the running Vendetta of that player, or nil
-- Fires HH_VENDETTA_CHANGED() when one starts or ends.

local addonName, ns = ...
local L = ns.L

local Vendetta = ns:RegisterModule("Vendetta", {})

local OWNER = "Vendetta"

Vendetta.DURATION = 30 * 86400
Vendetta.SERVED_THROTTLE = 60
-- Counted again at most every CACHE_SECONDS, or at once when a death or a revenge changed
-- them: nameplates ask for every player who comes into sight
Vendetta.CACHE_SECONDS = 60
Vendetta.ICON_TEXTURE = "Interface\\AddOns\\HeadHunter\\Assets\\Textures\\swords"
Vendetta.COLOR = { 1, 0.25, 0.2 }

local icons = {}

-- The mark for text: the crossed swords in Vendetta red, made once per size
function Vendetta.Icon(size)
    size = size or 14
    if not icons[size] then
        local c = Vendetta.COLOR
        icons[size] = string.format("|T%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t", Vendetta.ICON_TEXTURE, size, size,
            math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
    end
    return icons[size]
end

-- The enemies of one death who hit us: the killer first (the killing blow), then each
-- assist once, accomplices left out
function Vendetta.Participants(report)
    local list = {}
    if type(report) ~= "table" or type(report.killer) ~= "table" then return list end
    local Engine = ns.RulesEngine
    local seen = {}
    local function Add(enemy, killingBlow)
        local id = Engine.EnemyId(enemy)
        if not id or seen[id] or enemy.accomplice then return end
        seen[id] = true
        list[#list + 1] = { enemy = enemy, killingBlow = killingBlow }
    end
    Add(report.killer, true)
    for _, assist in ipairs(type(report.assists) == "table" and report.assists or {}) do
        if type(assist) == "table" then Add(assist, false) end
    end
    return list
end

-- Our character's served Vendettas: enemy id -> time
local function Served(create)
    local db = ns.db
    local me = ns.Utils.UnitKey("player")
    if not (db and db.vendettas and me) then return nil end
    local mine = db.vendettas[me]
    if not mine and create then
        mine = {}
        db.vendettas[me] = mine
    end
    return mine
end

-- Every running Vendetta of our character, by enemy id, counted from the deaths. A player
-- first known by GUID and later by name is one Vendetta under the name (every GUID with a
-- name comes from a report that also files that name, so the named one is there).
function Vendetta:Compute(now)
    now = now or ns.Utils.ServerTime()
    local served = Served(false) or {}
    local all = {}
    local nameOfGuid = {}
    for _, report in ipairs(ns.DeathReports:Mine()) do
        local t = tonumber(report.t) or 0
        if now - t < self.DURATION then
            for _, part in ipairs(self.Participants(report)) do
                local enemy = part.enemy
                if enemy.key and enemy.guid then nameOfGuid[enemy.guid] = enemy.key end
                local id = ns.RulesEngine.EnemyId(enemy)
                local known = all[id]
                if not known or t >= known.lastHit then
                    all[id] = { id = id, key = enemy.key, guid = enemy.guid or (known and known.guid), enemy = enemy, lastHit = t }
                end
            end
        end
    end
    for id, record in pairs(all) do
        local named = not record.key and record.guid and all[nameOfGuid[record.guid] or false]
        if named then
            all[id] = nil
            named.guid = named.guid or record.guid
            named.lastHit = math.max(named.lastHit, record.lastHit)
        end
    end
    for id, record in pairs(all) do
        local t = served[id] or (record.guid and served["guid:" .. record.guid])
        if t and t >= record.lastHit then all[id] = nil end
    end
    return all
end

local cache

function Vendetta:Invalidate()
    cache = nil
end

local function Cached(now)
    if cache and cache.me == ns.Utils.UnitKey("player") and now >= cache.at and now - cache.at < Vendetta.CACHE_SECONDS then
        return cache
    end
    local all = Vendetta:Compute(now)
    local byName, byGuid = {}, {}
    for _, record in pairs(all) do
        local name = record.key and ns.Utils.CompactName(record.key)
        if name then byName[name] = record end
        if record.guid then byGuid[record.guid] = record end
    end
    cache = { at = now, me = ns.Utils.UnitKey("player"), all = all, byName = byName, byGuid = byGuid }
    return cache
end

-- Every running Vendetta of our character, by enemy id
function Vendetta:All(now)
    return Cached(now or ns.Utils.ServerTime()).all
end

-- The running Vendetta of a player known by key and/or GUID, or nil
function Vendetta:For(key, guid, now)
    if not key and not guid then return nil end
    now = now or ns.Utils.ServerTime()
    local found = Cached(now)
    local name = key and ns.Utils.CompactName(key)
    local record = (name and found.byName[name]) or (guid and found.byGuid[guid])
    if record and now - record.lastHit >= self.DURATION then return nil end
    return record
end

-- An enemy cache record ({ key, guid })
function Vendetta:ForRecord(record)
    if type(record) ~= "table" then return nil end
    return self:For(record.key, record.guid)
end

-- The name to show for a Vendetta
function Vendetta.Name(record)
    return ns.DeathReports.DisplayName(record.enemy)
end

-- "2 h 5 min ago"
function Vendetta.Ago(record, now)
    return ns.Utils.Ago(math.max(0, (now or ns.Utils.ServerTime()) - record.lastHit))
end

-- Our side brought an enemy down: their Vendetta is served
function Vendetta:OnBroughtDown(key, guid)
    local now = ns.Utils.ServerTime()
    local record = self:For(key, guid, now)
    if not record then return nil end
    local served = Served(true)
    if not served then return nil end
    served[record.id] = now
    if record.guid then served["guid:" .. record.guid] = now end
    self:Invalidate()
    local name = Vendetta.Name(record)
    ns.Alerts:Show({
        key = "vendetta-served:" .. record.id,
        throttle = self.SERVED_THROTTLE,
        text = string.format(L.VENDETTA_SERVED, name),
        chat = string.format(L.VENDETTA_SERVED_CHAT, name),
        sound = "soft",
        combat = true,
    })
    ns.Events:Fire("HH_VENDETTA_CHANGED")
    return record
end

-- Served Vendettas older than DURATION are gone with the deaths they ended
function Vendetta:Prune(now)
    local db = ns.db
    if not (db and db.vendettas) then return end
    now = now or ns.Utils.ServerTime()
    for character, served in pairs(db.vendettas) do
        if type(served) ~= "table" then
            db.vendettas[character] = nil
        else
            for id, t in pairs(served) do
                if type(t) ~= "number" or now - t >= self.DURATION then served[id] = nil end
            end
            if next(served) == nil then db.vendettas[character] = nil end
        end
    end
end

ns.Events:Register("HH_INITIALIZED", function()
    Vendetta:Prune()
    ns.Events:Register("HH_ENEMY_BROUGHT_DOWN", function(_, key, guid) Vendetta:OnBroughtDown(key, guid) end, OWNER)
    local changed = function()
        Vendetta:Invalidate()
        ns.Events:Fire("HH_VENDETTA_CHANGED")
    end
    ns.Events:Register("HH_DEATH_RECORDED", changed, OWNER)
    ns.Events:Register("HH_DEATH_UPDATED", changed, OWNER)
    ns.Events:Register("HH_WEBSITE_RESTORED", changed, OWNER)
end, OWNER)

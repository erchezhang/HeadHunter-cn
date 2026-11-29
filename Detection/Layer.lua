-- Which layer (Era) / shard (Forever) of the zone we are on.
--
-- The layer is read off NPC and object GUIDs:
--   Creature-0-<server>-<instance>-<zoneUID>-<npcID>-<spawnUID>
-- On Era it is the zoneUID field (a zoneUID of 0 falls back to the instance field); on
-- Forever it is the server field: Forever's zoneUID runs into the millions and tells
-- nothing on its own.
-- Only meaningful inside one zone: readings are tied to the zone they were taken
-- in and cleared on zone change. Unknown (nil) until an NPC has been seen.
--
-- How a reading is kept (2026-11-29, measured on live Forever):
--   * a reading stays until something can move us: a zone change, a loading screen, a
--     group joined or left, Forever's SHARD_TRANSFER (Moved). It never expires by time:
--     in a PvP fight only players are in sight, and players carry no layer
--   * the NPCs in view at a move may be of the layer left: not read for STALE_FOR seconds
--   * pets, totems and guardians carry the layer they were summoned on: never read
--   * on Era, Nova World Buffs' number (NWB_CurrentLayer) comes first: its users share it
--   * on Forever from game build PRIVATE_BUILD every NPC carries a number of its own, so
--     numbers mean nothing to anyone else (Private): Shared gives none to send there, and the
--     first number read stays until a move (another NPC would only give another number)
--
--   Layer:Current()       -> layerID or nil (ours, to compare with in this session)
--   Layer:Shared()        -> layerID or nil (one other players can compare: pings, records)
--   Layer.FromGUID(guid)  -> layerID or nil (pure)
--   HH_LAYER_CHANGED(layer, zone) fires when our layer in a zone is first read or changes

local addonName, ns = ...

local Layer = ns:RegisterModule("Layer", {})

local OWNER = "Layer"

Layer.MAX_ID = 100000
Layer.STALE_FOR = 10
Layer.PRIVATE_BUILD = 71037
Layer.SCAN_UNITS = { "target", "mouseover", "focus", "softenemy", "softfriend", "softinteract" }

-- reading: { id, zone, at }, our layer as last read. stale: { untilAt, guids }, the units
-- in view at the last move
local reading, stale

local LAYERED_TYPES = { Creature = true, Vehicle = true, GameObject = true, Vignette = true }

-- A layer number: a whole number from 1 to below MAX_ID, else nil
local function LayerNumber(value)
    local n = tonumber(value)
    if n and n > 0 and n == math.floor(n) and n < Layer.MAX_ID then return n end
    return nil
end

local function Parse(guid)
    if type(guid) ~= "string" or guid == "" then return nil end
    local guidType, zero, server, instanceId, zoneUid = strsplit("-", guid)
    if not LAYERED_TYPES[guidType] or zero ~= "0" then return nil end
    if ns.IsForever then return LayerNumber(server) end
    if tonumber(zoneUid) == 0 then return LayerNumber(instanceId) end
    return LayerNumber(zoneUid)
end

-- pcall: GUIDs can be secret values on the 12.x engine (Forever)
function Layer.FromGUID(guid)
    guid = ns.Utils.AccessibleString(guid)
    if not guid then return nil end
    local ok, layer = pcall(Parse, guid)
    return ok and layer or nil
end

-- Fires HH_LAYER_CHANGED(layer, zone) when the reading for this zone is new or differs;
-- where the numbers are private a reading held for this zone is kept
local function Record(layer)
    if not layer then return false end
    local zone = ns.Zones.ZoneOf(ns.Utils.PlayerMapID())
    local old = reading and reading.zone == zone and reading.id
    if old and Layer.Private() then return true end
    reading = { id = layer, zone = zone, at = ns.Utils.Now() }
    if old ~= layer then ns.Events:Fire("HH_LAYER_CHANGED", layer, zone) end
    return true
end

-- Whether Forever's NPC numbers are each player's own (from game build PRIVATE_BUILD)
function Layer.Private()
    if Layer.isPrivate == nil then
        local ok, _, build = pcall(GetBuildInfo)
        Layer.isPrivate = ns.IsForever == true and ok and (tonumber(build) or 0) >= Layer.PRIVATE_BUILD
    end
    return Layer.isPrivate
end

-- Nova World Buffs' layer number on Era, when it knows one
local function NovaLayer()
    if ns.IsForever then return nil end
    return LayerNumber(rawget(_G, "NWB_CurrentLayer"))
end

-- Read one unit: NPCs only (player GUIDs carry no layer), never a player's pet, totem or
-- guardian, nor an NPC in view at the last move while it may be of the layer left
function Layer:ObserveUnit(unit)
    local U = ns.Utils
    if U.UnitIsPlayer(unit) or U.Accessible(U.SafeCall(UnitPlayerControlled, unit)) == true then return false end
    local guid = U.AccessibleString(U.UnitGUID(unit))
    if not guid or (stale and U.Now() < stale.untilAt and stale.guids[guid]) then return false end
    return Record(Layer.FromGUID(guid))
end

function Layer:Scan()
    for _, unit in ipairs(self.SCAN_UNITS) do
        if self:ObserveUnit(unit) then return true end
    end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local plates = ns.Utils.SafeCall(C_NamePlate.GetNamePlates)
        for _, plate in ipairs(type(plates) == "table" and plates or {}) do
            local ok, unit = pcall(function() return plate.namePlateUnitToken end)
            if ok and unit and self:ObserveUnit(unit) then return true end
        end
    end
    for i = 1, 40 do
        if self:ObserveUnit("nameplate" .. i) then return true end
    end
    return false
end

-- Our layer, or nil when unknown: Nova World Buffs' number, else the reading of this zone
-- (looked for again while there is none)
function Layer:Current()
    local nova = NovaLayer()
    if nova then return nova end
    local zone = ns.Zones.ZoneOf(ns.Utils.PlayerMapID())
    if not (reading and reading.zone == zone) then
        reading = nil
        self:Scan()
    end
    return reading and reading.id or nil
end

-- Our layer for other players to compare with: none where the numbers are our own (Private)
function Layer:Shared()
    if Layer.Private() then return nil end
    return self:Current()
end

-- Something may have moved us to another layer or zone: the reading is forgotten, and the
-- units in view now (SCAN_UNITS and nameplates) are not read for STALE_FOR seconds
function Layer:Moved()
    reading = nil
    local U, guids = ns.Utils, {}
    local function Remember(unit)
        local guid = U.AccessibleString(U.UnitGUID(unit))
        if guid then guids[guid] = true end
    end
    for _, unit in ipairs(self.SCAN_UNITS) do Remember(unit) end
    for i = 1, 40 do Remember("nameplate" .. i) end
    stale = { untilAt = U.Now() + Layer.STALE_FOR, guids = guids }
end

-- The raw reading behind Current(): layer, zone and age in seconds, or nil when
-- unknown or stale (the toolbox card shows all three).
function Layer:Status()
    local layer = Layer:Current()
    if not layer then return nil end
    -- Current() may answer from Nova World Buffs with no reading behind it
    if not reading or reading.id ~= layer then return layer end
    return layer, reading.zone, math.floor(ns.Utils.Now() - reading.at)
end

-- Compare a layer seen on mapID with ours. "same" | "different" | nil (unknown, or
-- another zone: layer numbers only mean something inside one zone). Also returns
-- our layer.
function Layer:Compare(otherLayer, mapID)
    if not otherLayer or not mapID or Layer.Private() then return nil end
    local Zones = ns.Zones
    if Zones.ZoneOf(mapID) ~= Zones.ZoneOf(ns.Utils.PlayerMapID()) then return nil end
    local mine = self:Current()
    if not mine then return nil end
    return mine == otherLayer and "same" or "different", mine
end

-------------------------------------------------
-- Wiring
-------------------------------------------------

ns.Events:Register("HH_INITIALIZED", function()
    local Events = ns.Events
    Events:Register("NAME_PLATE_UNIT_ADDED", function(_, unit) Layer:ObserveUnit(unit) end, OWNER)
    Events:Register("PLAYER_TARGET_CHANGED", function() Layer:ObserveUnit("target") end, OWNER)
    Events:Register("UPDATE_MOUSEOVER_UNIT", function() Layer:ObserveUnit("mouseover") end, OWNER)
    for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "GROUP_JOINED", "GROUP_LEFT" }) do
        Events:Register(event, function() Layer:Moved() end, OWNER)
    end
    if ns.IsForever then Events:Register("SHARD_TRANSFER", function() Layer:Moved() end, OWNER) end
end, OWNER)

ns.SlashCommands:Register("layer", function()
    local layer = Layer:Current()
    if layer then
        ns:Print(string.format(ns.L.LAYER_CURRENT, layer, reading and math.floor(ns.Utils.Now() - reading.at) or 0))
    else
        ns:Print(ns.L.LAYER_UNKNOWN)
    end
end, ns.L.HELP_LAYER)

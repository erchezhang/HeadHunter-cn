-- HH-046: map markers. PvP areas for hotspots (Alerts/Hotspots.lua: a translucent red
-- zone with "PVP" in the middle, darker as the fight grows) and skull pins for WANTED
-- outlaws (Rules/Wanted.lua) on the world map, in the zone, continent and world views.
-- Hover: details (no click action; author, 2026-09-23). From 2 fires (Battle) the PvP
-- mark takes a left click, Help like the Battle popup: the way to the fight, and a
-- whisper for a group invite to a HeadHunter there on another layer (author, 2026-10-08).
-- HH-134: duel spots (Alerts/DuelSpots.lua) are a blue area with "DUELS" in the middle,
-- one per zone; the tooltip has a row per layer with duels (author, 2026-10-06). That
-- mark is the one with clicks: left asks a HeadHunter on the top duel layer for an
-- invite, right opens a menu to choose the layer (author, 2026-10-06).
-- HH-163: a zone's map shows each of its hottest PvP areas (the setting, 1 to 3) at its
-- fight; a continent or the world map shows one PvP mark per zone at its hottest area,
-- with a tooltip row per area and no click of its own, so a click opens the zone.
--
-- Drawn on our own layer over the map canvas, not through the map's data-provider
-- system: on the 12.x engine (Forever) reading WorldMapFrame.mapID taints the addon
-- and raises false ADDON_ACTION_FORBIDDEN, and pin templates need XML. The shown map
-- is taken from a SetMapID hook instead, and the canvas is read inside securecall.
--
-- MapMarkers:PinsFor(mapID, now) is the pure part (tested offline): which pins, where
-- on that map and which tooltip lines. The rest only draws it.

local addonName, ns = ...
local L = ns.L

local MapMarkers = ns:RegisterModule("MapMarkers", {})

local OWNER = "MapMarkers"

MapMarkers.SKULL_ICON = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
MapMarkers.CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask" -- white disc
MapMarkers.AREA_COLOR = { 1, 0.1, 0.05 }
-- The PvP mark in the middle of an area: crossed swords over a small "PVP" in gold
MapMarkers.SWORDS_ICON = "Interface\\AddOns\\HeadHunter\\Assets\\Textures\\swords"
MapMarkers.SWORDS_SIZE = 18
MapMarkers.LABEL_COLOR = { 1, 0.82, 0.4 }
-- By fire level: darker = more PvP; a small fight (a 1 vs 1, level 0) is the faintest
MapMarkers.AREA_ALPHA = { [0] = 0.12, 0.22, 0.36, 0.52, 0.66 }
MapMarkers.DUEL_COLOR = { 0.2, 0.55, 1 }
MapMarkers.DUEL_ALPHA = 0.4
MapMarkers.AREA_WIDTH = 0.10              -- diameter, as a share of the zone's width
MapMarkers.AREA_MIN_PX = 32                -- never smaller on screen (continent view)
MapMarkers.WANTED_MAP_TIME = 600           -- a skull shows for 10 min after the outlaw's last
                                           -- kill (each new kill restarts it); the WANTED
                                           -- status itself lasts hours to days
MapMarkers.WANTED_SIZE = 16
MapMarkers.HUNTED_SIZE = 20                -- an outlaw our posse is hunting
MapMarkers.REFRESH = 10                    -- seconds, while the map is shown (timers, cooling)
MapMarkers.FRAME_LEVEL = 2000              -- above the map's own pins
MapMarkers.MAX_FRAME_LEVEL = 10000         -- the game's highest frame level
-- Strata from low to high. Ours sit one above the highest other pins on the map (author,
-- 2026-10-16: another addon's marks covered ours), up to FULLSCREEN_DIALOG, never TOOLTIP, so
-- tooltips stay on top.
MapMarkers.STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG" }
MapMarkers.MAX_PER_KIND = 10               -- PvP areas and skulls each, per map (author,
                                           -- 2026-09-26): the hottest and highest ranked

-------------------------------------------------
-- Pin data
-------------------------------------------------

-- Is ancestor above mapID in the map tree?
local function IsAncestor(ancestor, mapID)
    local id = mapID
    for _ = 1, 10 do
        local info = C_Map and ns.Utils.SafeCall(C_Map.GetMapInfo, id)
        local parent = info and tonumber(info.parentMapID)
        if not parent or parent == 0 then return false end
        if parent == ancestor then return true end
        id = parent
    end
    return false
end

-- x, y on zone -> x, y on mapID (the zone itself or a map above it), plus the zone's
-- width as a share of mapID's width; nil when the zone is not on mapID
function MapMarkers.Project(zone, x, y, mapID)
    if not (zone and x and y and mapID) then return nil end
    if zone == mapID then return x, y, 1 end
    if not IsAncestor(mapID, zone) then return nil end
    local minX, maxX, minY, maxY = ns.Zones.RectOn(zone, mapID)
    if not minX then return nil end
    return minX + x * (maxX - minX), minY + y * (maxY - minY), maxX - minX
end

local function OutlawName(entry)
    return entry.key and ns.Utils.DisplayName(entry.key) or entry.name
end

-- One PvP area on its own zone's map (HH-163: a zone shows up to N of them), with its
-- layer line (Hotspots:LayerText). From 2 fires, or a Skirmish in our zone (Joinable), a
-- click opens the invite whisper when a HeadHunter there can be asked (`whisper`), and
-- Ctrl-click gives the way to the fight, as the game's own map pins take Ctrl-click
-- (author, 2026-11-29)
local function HotspotPin(spot, mapID, now)
    local x, y, zoneWidth = MapMarkers.Project(spot.zone, spot.x, spot.y, mapID)
    if not x then return nil end
    local zoneName = ns.Utils.MapName(spot.zone) or L.UNKNOWN_ZONE
    local clickable = ns.Hotspots.Joinable(spot)
    local lines = {
        string.format(L.MAP_HOTSPOT_TITLE, L["HOTSPOT_LEVEL_" .. spot.level], zoneName),
        ns.Hotspots.Describe(spot.a, spot.e, spot.d),
    }
    lines[#lines + 1] = ns.Hotspots:LayerText(spot, now)
    lines[#lines + 1] = ns.Utils.Ago(math.max(0, now - spot.t))
    local whisper = clickable and ns.Hotspots:InviteState(spot.zone, now, true, spot.id) == "ok"
    if whisper then lines[#lines + 1] = L.HOTSPOT_CLICK_WHISPER end
    if clickable then lines[#lines + 1] = L.HOTSPOT_CTRL_WAY end
    return {
        kind = "hotspot",
        id = "hot:" .. spot.zone .. ":" .. tostring(spot.id),
        x = x, y = y,
        size = MapMarkers.AREA_WIDTH * zoneWidth,
        alpha = MapMarkers.AREA_ALPHA[spot.level] or MapMarkers.AREA_ALPHA[1],
        level = spot.level,
        zone = spot.zone,
        area = spot.id,
        clickable = clickable,
        whisper = whisper,
        lines = lines,
    }
end

-- HH-163: on a continent or the world map, one PvP mark per zone at its hottest area,
-- shaded by that area's level; the tooltip has a row per area (hottest first, with its
-- layer line). A click goes through and the map opens the zone; Ctrl-click gives the way
-- to the hottest area that takes clicks (Joinable; its area and helpLevel). No whisper from here: the
-- layer is read on the zone's map (author, 2026-11-29). spots: the zone's shown areas.
local function ZoneHotspotPin(spots, mapID, now)
    local hottest = spots[1]
    local x, y, zoneWidth = MapMarkers.Project(hottest.zone, hottest.x, hottest.y, mapID)
    if not x then return nil end
    local lines = { string.format(L.MAP_HOTSPOT_ZONE_TITLE, ns.Utils.MapName(hottest.zone) or L.UNKNOWN_ZONE) }
    local target
    for _, spot in ipairs(spots) do
        local text = ns.Hotspots.Describe(spot.a, spot.e, spot.d)
        local layer = ns.Hotspots:LayerText(spot, now)
        if layer then text = string.format(L.MAP_HOTSPOT_ROW, text, layer) end
        lines[#lines + 1] = { L["HOTSPOT_LEVEL_" .. spot.level],
            string.format(L.MAP_HOTSPOT_ROW, text, ns.Utils.Ago(math.max(0, now - spot.t))) }
        if not target and ns.Hotspots.Joinable(spot) then target = spot end
    end
    lines[#lines + 1] = L.MAP_HOTSPOT_OPEN
    if target then lines[#lines + 1] = L.HOTSPOT_CTRL_WAY end
    return {
        kind = "hotspot",
        id = "hot:" .. hottest.zone,
        x = x, y = y,
        size = MapMarkers.AREA_WIDTH * zoneWidth,
        alpha = MapMarkers.AREA_ALPHA[hottest.level] or MapMarkers.AREA_ALPHA[1],
        level = hottest.level,
        zone = hottest.zone,
        area = target and target.id,
        helpLevel = target and target.level,
        clickable = target ~= nil,
        lines = lines,
    }
end

-- The PvP marks for mapID, hottest first: each area on its own zone's map, one mark per
-- zone elsewhere; at most MAX_PER_KIND
local function HotspotPins(mapID, now)
    local pins, byZone, order = {}, {}, {}
    for _, spot in ipairs(ns.Hotspots:Active(now)) do
        if spot.zone == mapID then
            if #pins < MapMarkers.MAX_PER_KIND then pins[#pins + 1] = HotspotPin(spot, mapID, now) end
        else
            if not byZone[spot.zone] then
                byZone[spot.zone] = {}
                order[#order + 1] = spot.zone
            end
            local list = byZone[spot.zone]
            list[#list + 1] = spot
        end
    end
    for _, zone in ipairs(order) do
        if #pins >= MapMarkers.MAX_PER_KIND then break end
        pins[#pins + 1] = ZoneHotspotPin(byZone[zone], mapID, now)
    end
    return pins
end

-- One mark per zone with duel spots (author, 2026-10-06): every layer with its duels, the
-- HeadHunters to ask on the layer a click asks for, and the click hint. group: from
-- DuelSpots:ByZone. layerKey is the layer the click asks an invite for (else the busiest
-- layer, so the click says we are on it or nobody can be asked). HH-145: the click hint
-- says when we are not in that zone. Clicks as on a PvP mark (author, 2026-11-29): on its
-- zone's map a click whispers (whisper), Shift-right-click chooses the layer (menu; a
-- plain right-click zooms the map out), and Ctrl-click gives the way on any map.
local function DuelPin(group, mapID, now)
    local x, y, zoneWidth = MapMarkers.Project(group.zone, group.x, group.y, mapID)
    if not x then return nil end
    local DuelSpots = ns.DuelSpots
    local lines = {
        string.format(L.MAP_DUELS_TITLE, ns.Utils.MapName(group.zone) or L.UNKNOWN_ZONE),
        string.format(L.DUEL_SPOT_LAST, math.floor(DuelSpots.WINDOW / 60)),
    }
    for _, spot in ipairs(group.spots) do
        lines[#lines + 1] = { DuelSpots:LayerText(spot), string.format(L.DUEL_SPOT_ROW, spot.duels, spot.players) }
    end
    local target = DuelSpots:InviteSpot(group)
    if target then
        lines[#lines + 1] = string.format(L.DUEL_SPOT_HEADHUNTERS, DuelSpots:InviterNames(target.zone, target.layerKey))
    end
    lines[#lines + 1] = ns.Utils.Ago(math.max(0, now - group.t))
    local onZoneMap = ns.Zones.ZoneOf(mapID) == group.zone and DuelSpots:InZone(group.zone)
    local whisper = false
    if target then
        local state = DuelSpots:InviteState(target.zone, target.layerKey, now)
        if state == "away" then
            lines[#lines + 1] = string.format(L.DUEL_SPOT_CLICK_AWAY, ns.Utils.MapName(group.zone) or L.UNKNOWN_ZONE)
        elseif onZoneMap then
            whisper = state == "ok"
            lines[#lines + 1] = string.format(L.DUEL_SPOT_CLICK, DuelSpots:LayerText(target))
        end
    end
    local choices = DuelSpots:MenuSpots(group)
    local menu = #choices > 0 and onZoneMap
    if menu then lines[#lines + 1] = L.DUEL_SPOT_RIGHT_CLICK end
    lines[#lines + 1] = L.DUEL_SPOT_CTRL_WAY
    return {
        kind = "duels",
        id = "duels:" .. group.zone,
        x = x, y = y,
        size = MapMarkers.AREA_WIDTH * zoneWidth,
        alpha = MapMarkers.DUEL_ALPHA,
        zone = group.zone,
        layerKey = target and target.layerKey or group.spots[1].layerKey,
        choices = choices,
        whisper = whisper,
        menu = menu,
        lines = lines,
    }
end

-- Shift-right-click on a duel mark: the layers to choose from, each opening a whisper
-- asking for an invite there
function MapMarkers.DuelMenu(data)
    local entries = {}
    for _, spot in ipairs(data.choices or {}) do
        local label = string.format(L.DUEL_SPOT_LAYER_LINE, ns.DuelSpots:LayerText(spot), string.format(L.DUEL_SPOT_ROW, spot.duels, spot.players))
        entries[#entries + 1] = {
            label = label,
            func = function() ns.DuelSpots:AskInvite(spot.zone, spot.layerKey) end,
        }
    end
    return entries
end

local function WantedPin(entry, mapID, now)
    local kill = entry.lastKill
    -- The newest place: the last kill, or a later sighting (HH-121 step 3, Alerts/Spotted.lua)
    local seen = ns.Spotted:Latest(entry.id)
    local place = kill
    if seen and seen.x and (not kill or seen.t > kill.t) then place = seen end
    -- Only where the outlaw is now: an old place says little about where they are
    if not place or now - place.t > MapMarkers.WANTED_MAP_TIME then return nil end
    local zone, zx, zy = ns.Zones.ToZone(place.mapID, place.x, place.y)
    local x, y = MapMarkers.Project(zone, zx, zy, mapID)
    if not x then return nil end
    local zoneName = ns.Utils.MapName(zone) or L.UNKNOWN_ZONE
    local lines = {
        ns.Utils.RaceIcon(entry.race, entry.sex) .. " " .. string.format(L.MAP_WANTED_TITLE, OutlawName(entry)),
        string.format(L.MAP_WANTED_STATUS, ns.Wanted.RankName(entry.rank), math.floor(entry.kills)),
    }
    local badges = ns.Wanted.BadgeNames(entry)
    if badges ~= "" then lines[#lines + 1] = badges end
    lines[#lines + 1] = string.format(place == seen and L.MAP_WANTED_SEEN or L.MAP_WANTED_LAST_KILL,
        ns.Utils.Ago(math.max(0, now - place.t)), zoneName)
    local posse = ns.Posse:Summary(entry.id)
    if posse then lines[#lines + 1] = posse end
    return {
        kind = "wanted",
        id = "wanted:" .. entry.id,
        x = x, y = y,
        hunted = ns.Posse:IsMember(entry.id),
        lines = lines,
    }
end

-------------------------------------------------
-- Guiding the player
-------------------------------------------------

-- The game's waypoint at x, y on mapID where the client allows it. Returns "waypoint",
-- or "coords" plus the position on the zone (Classic Era refuses user waypoints; the
-- skull and PvP area already show the place, chat gives the coordinates), or nil
-- when the position is unknown.
function MapMarkers.Guide(mapID, x, y)
    if not (mapID and x and y) then return nil end
    if ns.Utils.SetWaypoint(mapID, x, y) then return "waypoint" end
    local _, zx, zy = ns.Zones.ToZone(mapID, x, y)
    if not zx then return nil end
    return "coords", zx, zy
end

-- Guide, then say in chat what happened. waypointText: the line for a game waypoint;
-- label ("PvP Battle in Westfall") starts the other lines.
function MapMarkers.GuideAndTell(mapID, x, y, label, waypointText)
    local how, zx, zy = MapMarkers.Guide(mapID, x, y)
    if how == "waypoint" then
        ns:Print(waypointText)
    elseif how == "coords" then
        ns:Print(string.format(L.GUIDE_COORDS, label, zx * 100, zy * 100))
    else
        ns:Print(string.format(L.GUIDE_UNKNOWN, label))
    end
    return how
end

-- Pins to draw on mapID: hotspots first, then duel spots, then WANTED outlaws (drawn on top)
function MapMarkers:PinsFor(mapID, now)
    mapID = tonumber(mapID)
    if not mapID then return {} end
    now = now or ns.Utils.ServerTime()
    local pins = HotspotPins(mapID, now)
    local shown = 0
    for _, group in ipairs(ns.DuelSpots:ByZone(now)) do
        if shown >= MapMarkers.MAX_PER_KIND then break end
        local pin = DuelPin(group, mapID, now)
        if pin then
            pins[#pins + 1] = pin
            shown = shown + 1
        end
    end
    -- List() is highest rank first; an outlaw our posse hunts goes first
    local outlaws, others = {}, {}
    for _, entry in ipairs(ns.Wanted:List()) do
        local list = ns.Posse:IsMember(entry.id) and outlaws or others
        list[#list + 1] = entry
    end
    for _, entry in ipairs(others) do outlaws[#outlaws + 1] = entry end
    shown = 0
    for _, entry in ipairs(outlaws) do
        if shown >= MapMarkers.MAX_PER_KIND then break end
        local pin = WantedPin(entry, mapID, now)
        if pin then
            pins[#pins + 1] = pin
            shown = shown + 1
        end
    end
    return pins
end

function MapMarkers:Enabled()
    return ns.db ~= nil and ns.db.settings.mapPins ~= false
end

-------------------------------------------------
-- Drawing
-------------------------------------------------

local attached = false
local shownMap           -- from the SetMapID hook; never read from WorldMapFrame
local canvas, overlay
local scroller           -- the map's scroll area, the canvas's parent
local pools, active = { hotspot = {}, duels = {}, wanted = {} }, {}
local lastScale
local sinceRefresh = 0

local function ReadCanvas()
    local found, container
    securecall(function()
        container = WorldMapFrame and WorldMapFrame.ScrollContainer
        found = container and container.Child
    end)
    return found, container
end

local STRATA_RANK = {}
for rank, strata in ipairs(MapMarkers.STRATA) do STRATA_RANK[strata] = rank end

-- Other addons draw on the same canvas (map notes, quest helpers, fog clearing), or on
-- frames of their own over it on the map's scroll area, and may put their
-- pins high. The highest strata and frame level among them, two frames deep (the
-- canvas's own when none is higher), read again at every redraw, as addons add pins later.
local function TopOfMap()
    local strata, level = canvas:GetFrameStrata(), canvas:GetFrameLevel() or 0
    local function Look(frame, depth)
        if frame == overlay then return end
        local frameStrata = frame:GetFrameStrata()
        local rank = frameStrata and STRATA_RANK[frameStrata]
        if rank and rank > (STRATA_RANK[strata] or 0) then
            strata, level = frameStrata, frame:GetFrameLevel() or 0
        elseif rank and frameStrata == strata then
            level = math.max(level, frame:GetFrameLevel() or 0)
        end
        if depth > 1 then
            for _, child in ipairs({ frame:GetChildren() }) do Look(child, depth - 1) end
        end
    end
    pcall(function()
        if scroller and scroller.GetChildren then
            for _, child in ipairs({ scroller:GetChildren() }) do
                if child ~= canvas then Look(child, 2) end
            end
        end
        for _, child in ipairs({ canvas:GetChildren() }) do Look(child, 2) end
    end)
    return strata, level
end

-- One strata above everything else on the map (a frame level alone does not lift us
-- over another addon's frames on the scroll area), with room left for our own pins
local function RaiseOverlay()
    local strata, top = TopOfMap()
    local rank = STRATA_RANK[strata]
    if rank then
        overlay:SetFrameStrata(MapMarkers.STRATA[math.min(rank + 1, #MapMarkers.STRATA)])
    end
    local reserve = MapMarkers.MAX_PER_KIND * 3 + 2
    local level = math.max((canvas:GetFrameLevel() or 0) + MapMarkers.FRAME_LEVEL, top + 1)
    overlay:SetFrameLevel(math.min(level, MapMarkers.MAX_FRAME_LEVEL - reserve))
end

-- The overlay covers the canvas, so pins pan and zoom with the map
local function EnsureOverlay()
    local current, container = ReadCanvas()
    if not current then return false end
    scroller = container
    if not overlay then
        overlay = CreateFrame("Frame", nil, current)
        overlay:SetScript("OnUpdate", function(_, elapsed) MapMarkers:OnUpdate(elapsed) end)
    elseif current ~= canvas then
        overlay:SetParent(current)
    end
    canvas = current
    overlay:ClearAllPoints()
    overlay:SetAllPoints(canvas)
    RaiseOverlay()
    overlay:Show()
    return true
end

local function ShowTooltip(button)
    if not GameTooltip then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    for i, line in ipairs(button.data.lines) do
        if i == 1 then
            GameTooltip:SetText(line)
        elseif type(line) == "table" then
            GameTooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, 1, 1, 1)
        else
            GameTooltip:AddLine(line, 1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end

-- A frame's mouse settings are protected in combat: the game blocks the call and blames
-- HeadHunter (ADDON_ACTION_BLOCKED, the map opened in a fight), and pcall does not stop
-- that. In combat the marks keep how they take clicks; when it ends (PLAYER_REGEN_ENABLED)
-- the marks made meanwhile let clicks through and the PVP and DUELS marks catch up
local function InCombat()
    return InCombatLockdown ~= nil and InCombatLockdown() == true
end
local clicksBehind, madeInCombat = false, {}

-- Hover = details. No click action (the pin already shows the place), so clicks go
-- through to the map where the client allows it.
local function MakeInteractive(button)
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    if not button.SetMouseClickEnabled then return end
    if InCombat() then
        madeInCombat[#madeInCombat + 1] = button
        return
    end
    pcall(button.SetMouseClickEnabled, button, false)
end

-- Skull: an icon with a fixed size on screen
local function NewSkull()
    local pin = CreateFrame("Button", nil, overlay)
    pin.kind = "wanted"
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints(pin)
    pin.icon:SetTexture(MapMarkers.SKULL_ICON)
    MakeInteractive(pin)
    return pin
end

-- PvP area: stacked translucent red discs (darker towards the middle) that cover a
-- patch of the map and zoom with it, plus crossed swords over a small "PVP" of fixed
-- size on screen. Only that mark takes the mouse, so the area never blocks clicks on
-- the map.
-- A duel spot (kind "duels") is drawn the same way in blue with "DUELS". A mark takes
-- clicks only while it can act (SetClicks), so other clicks go through to the map.
local DISCS = { { size = 1, alpha = 0.45 }, { size = 0.66, alpha = 0.7 }, { size = 0.33, alpha = 1 } }
local AREA_KINDS = { hotspot = true, duels = true }

-- After a click asked for an invite: redraw at once and show the hovered mark's new
-- tooltip ("Invite asked, again in 60 min"), as the mouse is still on it
local function Retooltip(label)
    MapMarkers:Refresh()
    if label.data and label:IsShown() then ShowTooltip(label) end
end

local function ShiftDown()
    return IsShiftKeyDown ~= nil and IsShiftKeyDown() == true
end

local function CtrlDown()
    return IsControlKeyDown ~= nil and IsControlKeyDown() == true
end

-- A duel mark (DuelPin): Ctrl-click the way to the duels; on its zone's map a click the
-- whisper asking for an invite to the top layer we are not on, Shift-right-click the layer
-- from a menu
local function DuelClick(label, button)
    local data = label.data
    if not data or data.kind ~= "duels" then return end
    if CtrlDown() then
        ns.DuelSpots:Way(data.zone, data.layerKey)
    elseif button == "RightButton" then
        if not (data.menu and ShiftDown()) then return end
        ns.Select.ContextMenu(label, L.DUEL_SPOT_MENU_TITLE, MapMarkers.DuelMenu(data))
        return
    elseif data.whisper then
        ns.DuelSpots:AskInvite(data.zone, data.layerKey)
    else
        return
    end
    Retooltip(label)
end

-- A PvP mark of 2+ fires: Ctrl-click the way to the fight; a click on its zone's map the
-- invite whisper, opened for the player to send
local function HotspotClick(label)
    local data = label.data
    if not data or data.kind ~= "hotspot" or not data.clickable then return end
    if CtrlDown() then
        ns.Hotspots:Way(data.zone, L["HOTSPOT_LEVEL_" .. (data.helpLevel or data.level)], data.area)
    elseif data.whisper then
        ns.Hotspots:MapInvite(data.zone, data.area)
    else
        return
    end
    Retooltip(label)
end

local function NewArea(kind)
    local pin = CreateFrame("Frame", nil, overlay)
    pin.kind = kind
    pin.discs = {}
    for i, disc in ipairs(DISCS) do
        local texture = pin:CreateTexture(nil, "ARTWORK", nil, i)
        texture:SetTexture(MapMarkers.CIRCLE)
        texture:SetPoint("CENTER", pin, "CENTER")
        pin.discs[i] = texture
    end
    local label = CreateFrame("Button", nil, pin)
    label:SetPoint("CENTER", pin, "CENTER")
    label:SetSize(32, MapMarkers.SWORDS_SIZE + 12)
    label.icon = label:CreateTexture(nil, "OVERLAY")
    label.icon:SetTexture(MapMarkers.SWORDS_ICON)
    label.icon:SetSize(MapMarkers.SWORDS_SIZE, MapMarkers.SWORDS_SIZE)
    label.icon:SetPoint("TOP", label, "TOP")
    label.text = label:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label.text:SetPoint("TOP", label.icon, "BOTTOM", 0, 1)
    label.text:SetText(kind == "duels" and L.MAP_DUELS or L.MAP_PVP)
    label.text:SetTextColor(unpack(MapMarkers.LABEL_COLOR))
    label.text:SetShadowColor(0, 0, 0, 1)
    label.text:SetShadowOffset(1, -1)
    MakeInteractive(label)
    if kind == "duels" then
        if label.RegisterForClicks then label:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        label:SetScript("OnClick", DuelClick)
    elseif label.RegisterForClicks then
        label:RegisterForClicks("LeftButtonUp")
        label:SetScript("OnClick", HotspotClick)
    end
    pin.label = label
    return pin
end

local function CanvasScale()
    local scale = canvas:GetScale() or 1
    if scale <= 0 then scale = 1 end
    return scale
end

-- Called again whenever the zoom changes
local function Place(pin)
    local data = pin.data
    local scale = CanvasScale()
    local width, height = canvas:GetWidth() or 0, canvas:GetHeight() or 0
    pin:ClearAllPoints()
    if AREA_KINDS[pin.kind] then
        -- Part of the map: zooms with it, but never shrinks below AREA_MIN_PX on screen
        local diameter = math.max(data.size * width, MapMarkers.AREA_MIN_PX / scale)
        pin:SetScale(1)
        pin:SetSize(diameter, diameter)
        for i, disc in ipairs(pin.discs) do
            disc:SetSize(diameter * DISCS[i].size, diameter * DISCS[i].size)
        end
        pin:SetPoint("CENTER", overlay, "TOPLEFT", data.x * width, -data.y * height)
        pin.label:SetScale(1 / scale)
    else
        -- Same size on screen whatever the zoom: undo the canvas scale
        local s = 1 / scale
        pin:SetScale(s)
        pin:SetPoint("CENTER", overlay, "TOPLEFT", data.x * width / s, -data.y * height / s)
    end
end

local function Style(pin)
    local data = pin.data
    if AREA_KINDS[pin.kind] then
        local r, g, b = unpack(pin.kind == "duels" and MapMarkers.DUEL_COLOR or MapMarkers.AREA_COLOR)
        for i, disc in ipairs(pin.discs) do
            disc:SetVertexColor(r, g, b, data.alpha * DISCS[i].alpha)
        end
        pin.label.data = data
        MapMarkers.SetClicks(pin)
    else
        local size = data.hunted and MapMarkers.HUNTED_SIZE or MapMarkers.WANTED_SIZE
        pin:SetSize(size, size)
    end
end

-- An area's mark takes clicks only when it can act, else they go through to the map: a PvP
-- mark of 2+ fires while Ctrl is held, or always while it can whisper; a duel mark the same,
-- and while Shift is held when it has a layer menu. A right-click goes through to the map
-- (it zooms out) unless it opens that menu (passRight)
function MapMarkers.SetClicks(pin)
    local label, data = pin.label, pin.data
    if not (label and label.SetMouseClickEnabled and data) then return end
    if InCombat() then
        clicksBehind = true
        return
    end
    local enabled, menu
    if pin.kind == "duels" then
        menu = data.menu == true and ShiftDown()
        enabled = data.whisper == true or CtrlDown() or menu
    else
        enabled = data.clickable == true and (data.whisper == true or CtrlDown())
    end
    pcall(label.SetMouseClickEnabled, label, enabled)
    local passRight = not menu
    if label.SetPassThroughButtons and label.passRight ~= passRight then
        if passRight then pcall(label.SetPassThroughButtons, label, "RightButton") else pcall(label.SetPassThroughButtons, label) end
    end
    label.clicks, label.passRight = enabled, passRight
end

local function Acquire(kind)
    local list = pools[kind]
    return table.remove(list) or (AREA_KINDS[kind] and NewArea(kind) or NewSkull())
end

local function HideAll()
    for _, pin in ipairs(active) do
        pin:Hide()
        pin.data = nil
        if AREA_KINDS[pin.kind] then pin.label.data = nil end
        local list = pools[pin.kind]
        list[#list + 1] = pin
    end
    active = {}
end

function MapMarkers:Refresh()
    HideAll()
    sinceRefresh = 0
    if not (attached and WorldMapFrame:IsShown() and self:Enabled()) then return end
    if not EnsureOverlay() then return end
    lastScale = canvas:GetScale()
    for i, data in ipairs(self:PinsFor(shownMap)) do
        local pin = Acquire(data.kind)
        pin.data = data
        pin:SetFrameLevel(overlay:GetFrameLevel() + i)
        Style(pin)
        Place(pin)
        pin:Show()
        active[#active + 1] = pin
    end
end

-- Runs only while the map is shown (the overlay lives on its canvas)
function MapMarkers:OnUpdate(elapsed)
    sinceRefresh = sinceRefresh + elapsed
    if sinceRefresh >= self.REFRESH then
        self:Refresh()
        return
    end
    local scale = canvas and canvas:GetScale()
    if scale and scale ~= lastScale then
        lastScale = scale
        for _, pin in ipairs(active) do Place(pin) end
    end
end

-- Coalesce bursts of data events into one redraw
local pending = false
function MapMarkers:RequestRefresh()
    if pending or not (attached and WorldMapFrame:IsShown()) then return end
    pending = true
    C_Timer.After(0.2, function()
        pending = false
        MapMarkers:Refresh()
    end)
end

-- Number of pins on the map now (tests, /hh map)
function MapMarkers:ShownCount()
    return #active
end

function MapMarkers:Attach()
    if attached or not (WorldMapFrame and hooksecurefunc) then return false end
    attached = true
    hooksecurefunc(WorldMapFrame, "SetMapID", function(_, mapID)
        shownMap = tonumber(mapID)
        MapMarkers:Refresh()
    end)
    WorldMapFrame:HookScript("OnShow", function()
        -- Before the first SetMapID the map opens on the player's zone
        shownMap = shownMap or ns.Utils.PlayerMapID()
        MapMarkers:Refresh()
    end)
    WorldMapFrame:HookScript("OnHide", HideAll)
    return true
end

-------------------------------------------------
-- Wiring
-------------------------------------------------

ns.Events:Register("HH_INITIALIZED", function()
    if not MapMarkers:Attach() then
        -- The map may be load-on-demand: attach when it loads
        ns.Events:Register("ADDON_LOADED", function(_, name)
            if name == "Blizzard_WorldMap" and MapMarkers:Attach() then
                ns.Events:Unregister("ADDON_LOADED", OWNER)
            end
        end, OWNER)
    end
    local request = function() MapMarkers:RequestRefresh() end
    for _, event in ipairs({ "HH_WANTED_UPDATED", "HH_HOTSPOT_CHANGED", "HH_POSSE_CHANGED", "HH_OUTLAW_SPOTTED",
            "HH_DUEL_SPOTS_CHANGED", "HH_INVITE_ASKED" }) do
        ns.Events:Register(event, request, OWNER)
    end
    local function ApplyClicks()
        for _, pin in ipairs(active) do
            if AREA_KINDS[pin.kind] then MapMarkers.SetClicks(pin) end
        end
    end
    ns.Events:Register("MODIFIER_STATE_CHANGED", ApplyClicks, OWNER)
    ns.Events:Register("PLAYER_REGEN_ENABLED", function()
        for _, button in ipairs(madeInCombat) do pcall(button.SetMouseClickEnabled, button, false) end
        madeInCombat = {}
        if clicksBehind then
            clicksBehind = false
            ApplyClicks()
        end
    end, OWNER)
    ns.Events:Register("HH_SETTING_CHANGED", function(_, path)
        if path == "mapPins" or path == "hotspotsPerZone" or path == "hotspotMapMinutes" or path == "hotspotMapContinent" then
            request()
        end
    end, OWNER)
end, OWNER)

-- /hh map [on|off]
ns.SlashCommands:Register("map", function(args)
    local mode = args[1] and args[1]:lower()
    if mode == "on" or mode == "off" then
        ns.Database:SetSetting("mapPins", mode == "on")
    end
    local pins = MapMarkers:PinsFor(ns.Zones.ZoneOf(ns.Utils.PlayerMapID()))
    ns:Print(string.format(L.MAP_STATUS, MapMarkers:Enabled() and L.ON or L.OFF, #pins))
end, L.HELP_MAP)

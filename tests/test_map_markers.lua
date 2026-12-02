-- HH-046: map markers (fire pins for hotspots, skull pins for WANTED outlaws), and
-- the zone coordinates they rely on.

return function(T, H)
    local function near(actual, expected, label)
        T.ok(actual ~= nil and math.abs(actual - expected) < 1e-9,
            string.format("%s: got %s, want %s", label, tostring(actual), tostring(expected)))
    end

    local function Ping(ns, mapID, sender, enemyIds, ago, x, y)
        local record = ns.Protocol.EncodeHotspot(mapID, H.serverTime - (ago or 5), x or 0.4, y or 0.6, enemyIds)
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
    end

    local function Ids(from, to)
        local ids = {}
        for i = from, to do ids[#ids + 1] = string.format("E%07d", i) end
        return ids
    end

    local serial = 0
    local function Kill(ns, mapID, ago, killer, x, y)
        serial = serial + 1
        local victim = "Victim" .. serial .. "-Firemaw"
        local t = H.serverTime - (ago or 30)
        killer = killer or "Gank-Stonespine"
        ns.Reports:Add({
            id = victim .. ":" .. t, t = t,
            victim = { key = victim, level = 30 },
            killer = { key = killer, name = killer, level = 60, class = "ROGUE", race = "Orc" },
            assists = {}, mapID = mapID, x = x or 0.5, y = y or 0.25, confidence = "exact",
        }, "peer", victim)
    end

    -- Report arrival + WANTED recompute + delayed death check
    local function Settle()
        H.Advance(1)
        for _ = 1, 10 do H.Advance(0) end
        H.Advance(0.5)
        for _ = 1, 3 do H.Advance(0) end
    end

    local function Battle(ns, mapID)
        Ping(ns, mapID, "Alpha-Firemaw", Ids(1, 12))
        Ping(ns, mapID, "Bravo-Firemaw", Ids(1, 2))
    end

    local function Find(text, lines)
        for _, line in ipairs(lines) do
            local parts = type(line) == "table" and line or { line }
            for _, part in ipairs(parts) do
                if part:find(text, 1, true) then return true end
            end
        end
        return false
    end

    -------------------------------------------------
    -- Zone coordinates
    -------------------------------------------------

    T.case("cave positions become zone positions; unknown rect gives no position", function()
        local Z = H.Boot({ client = "era" }).Zones
        local zone, x, y = Z.ToZone(9001, 0.4, 0.5)
        T.eq(zone, 1429, "zone of the cave")
        T.eq(x, nil, "no rect: no x")
        T.eq(y, nil, "no rect: no y")
        H.mapRects["9001:1429"] = { 0.5, 0.6, 0.2, 0.3 }
        zone, x, y = Z.ToZone(9001, 0.4, 0.5)
        near(x, 0.54, "x on the zone")
        near(y, 0.25, "y on the zone")
        zone, x, y = Z.ToZone(1429, 0.4, 0.5)
        T.eq(x, 0.4, "a zone map stays as is")
    end)

    -- A dungeon entrance hangs off the continent, not off its zone (author, 2026-11-15:
    -- Gnomeregan, Razorfen Downs). Dun Morogh's box is the smaller of the two that hold it.
    local function DungeonEntrance()
        H.maps[1426] = { mapID = 1426, name = "Dun Morogh", mapType = 3, parentMapID = 1415 }
        H.maps[1432] = { mapID = 1432, name = "Loch Modan", mapType = 3, parentMapID = 1415 }
        H.maps[9002] = { mapID = 9002, name = "Gnomeregan", mapType = 4, parentMapID = 1415 }
        H.mapRects["9002:1415"] = { 0.40, 0.42, 0.60, 0.62 }
        H.mapRects["1426:1415"] = { 0.35, 0.50, 0.55, 0.70 }
        H.mapRects["1432:1415"] = { 0.30, 0.60, 0.50, 0.75 }
    end

    T.case("a dungeon entrance position becomes a position on the zone around it", function()
        local Z = H.Boot({ client = "era" }).Zones
        DungeonEntrance()
        local zone, x, y = Z.ToZone(9002, 0.5, 0.5)
        T.eq(zone, 1426, "the smallest zone box holding it")
        near(x, 0.4, "x on Dun Morogh")
        near(y, 0.4, "y on Dun Morogh")
        H.mapAt = function(map) return map == 1415 and 1432 or nil end
        zone = Z.ToZone(9002, 0.5, 0.5)
        T.eq(zone, 1432, "the zone the game names there wins")
        zone, x = Z.ToZone(9002, nil, nil)
        T.eq(zone, 9002, "no position: the map stays as is")
        T.eq(x, nil, "no position")
    end)

    T.case("in a cave the game gives the continent: the zone at that point is used", function()
        local Z = H.Boot({ client = "era" }).Zones
        DungeonEntrance()
        local zone, x, y = Z.ToZone(1415, 0.41, 0.61)
        T.eq(zone, 1426, "Dun Morogh, not Eastern Kingdoms")
        near(x, 0.4, "x on Dun Morogh")
        near(y, 0.4, "y on Dun Morogh")
        zone = Z.ToZone(1415, 0.99, 0.01)
        T.eq(zone, 1415, "no zone there: the continent stays")
    end)

    T.case("a fight at a dungeon entrance shows on the zone map, not only the continent", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1426
        DungeonEntrance()
        Ping(ns, 9002, "Alpha-Firemaw", Ids(1, 12), 5, 0.5, 0.5)
        local spots = ns.Hotspots:Active()
        T.eq(#spots, 1, "one area")
        T.eq(spots[1].zone, 1426, "kept under Dun Morogh")
        local pins = ns.MapMarkers:PinsFor(1426)
        T.eq(#pins, 1, "a mark on Dun Morogh")
        T.eq(pins[1].kind, "hotspot", "a PvP area")
        near(pins[1].x, 0.4, "where the fight is")
        T.eq(#ns.MapMarkers:PinsFor(1415), 1, "still one mark on the continent")
        T.noErrors()
    end)

    T.case("our own fight in a cave is placed on the zone (ping and waypoint)", function()
        local ns = H.Boot({ client = "forever" })
        H.playerMap = 9001
        H.mapRects["9001:1429"] = { 0.5, 0.6, 0.2, 0.3 }
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 60, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF" }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        ns.Fights:Prove()
        H.Advance(5) -- tick
        -- in combat the outbox flushes every 10 s (Transport.COMBAT_FLUSH_INTERVAL)
        H.Advance(10)
        local record
        for _, m in ipairs(H.sent) do
            if m.message:find("^1AP:") then record = select(3, ns.Protocol.Unpack(m.message))[1] end
        end
        T.ok(record ~= nil, "ping sent")
        local mapID, _, x, y = ns.Protocol.DecodeHotspot(record)
        T.eq(mapID, 1429, "ping carries the zone")
        near(x, 0.542, "ping x on the zone")
        near(y, 0.265, "ping y on the zone")
        T.eq(ns.Hotspots:Help(1429, "Battle"), "waypoint", "waypoint set")
        near(H.waypoints[#H.waypoints].x, 0.542, "waypoint x on the zone")
        T.noErrors()
    end)

    T.case("deaths in a cave are placed on the zone", function()
        local ns = H.Boot({ client = "era" })
        H.mapRects["9001:1429"] = { 0.5, 0.6, 0.2, 0.3 }
        Kill(ns, 9001, 20, "One-Stonespine", 0.5, 0.5)
        Kill(ns, 9001, 10, "Two-Stonespine", 0.5, 0.5)
        Settle()
        local spots = ns.Hotspots:Active()
        T.eq(#spots, 1, "one burning zone")
        T.eq(spots[1].zone, 1429, "the cave's zone")
        near(spots[1].x, 0.55, "x on the zone")
        near(spots[1].y, 0.25, "y on the zone")
    end)

    -------------------------------------------------
    -- Pin data
    -------------------------------------------------

    T.case("fire pin on its zone, projected on the continent, absent elsewhere", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1417
        Battle(ns, 1417)
        local pins = ns.MapMarkers:PinsFor(1417)
        T.eq(#pins, 1, "one pin on Arathi")
        local pin = pins[1]
        T.eq(pin.kind, "hotspot", "fire pin")
        T.eq(pin.level, 2, "Battle")
        near(pin.size, 0.10, "area: 10% of the zone's width")
        T.eq(pin.alpha, ns.MapMarkers.AREA_ALPHA[2], "Battle shade")
        T.ok(ns.MapMarkers.AREA_ALPHA[3] > pin.alpha and pin.alpha > ns.MapMarkers.AREA_ALPHA[1], "darker = more PvP")
        near(pin.x, 0.4, "x")
        near(pin.y, 0.6, "y")
        T.ok(Find("PvP zone", pin.lines) and Find("Battle", pin.lines) and Find("Arathi Highlands", pin.lines), "title")
        T.ok(Find("≈12 Horde fighting 2 Alliance", pin.lines) and not Find("death", pin.lines), "counts (no deaths: not mentioned)")
        T.ok(Find("just now", pin.lines), "age")

        T.eq(#ns.MapMarkers:PinsFor(1415), 0, "continent without a rect: not placed")
        H.mapRects["1417:1415"] = { 0.5, 0.7, 0.3, 0.5 }
        pins = ns.MapMarkers:PinsFor(1415)
        T.eq(#pins, 1, "on Eastern Kingdoms")
        near(pins[1].x, 0.58, "continent x")
        near(pins[1].y, 0.42, "continent y")
        near(pins[1].size, 0.02, "area shrinks with the zone on the continent")
        T.eq(#ns.MapMarkers:PinsFor(1429), 0, "not on another zone")
        T.eq(#ns.MapMarkers:PinsFor(1414), 0, "not on the other continent")
    end)

    T.case("HH-163: the zone map shows each area at its fight; the continent one mark per zone with a row per area", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1417
        Ping(ns, 1417, "Alpha-Firemaw", Ids(1, 12), nil, 0.2, 0.2)
        Ping(ns, 1417, "Bravo-Firemaw", Ids(20, 23), nil, 0.8, 0.8)
        local pins = ns.MapMarkers:PinsFor(1417)
        T.eq(#pins, 2, "two areas on Arathi")
        near(pins[1].x, 0.2, "the Battle at its fight")
        T.eq(pins[1].level, 2, "Battle")
        T.ok(pins[1].clickable, "Shift-click Help on the zone map")
        near(pins[2].x, 0.8, "the Skirmish at its fight")
        T.ok(pins[1].id ~= pins[2].id, "each its own mark")
        T.eq(ns.Hotspots:Help(1417, "Skirmish", pins[2].area), "waypoint", "Help from a mark")
        near(H.waypoints[#H.waypoints].x, 0.8, "the way to that area's fight")

        H.mapRects["1417:1415"] = { 0.5, 0.7, 0.3, 0.5 }
        pins = ns.MapMarkers:PinsFor(1415)
        T.eq(#pins, 1, "one mark for the zone on Eastern Kingdoms")
        local pin = pins[1]
        near(pin.x, 0.54, "at the hottest area")
        near(pin.y, 0.34, "at the hottest area")
        T.eq(pin.level, 2, "shaded as the hottest area")
        T.ok(pin.clickable and not pin.whisper, "the way on a Ctrl-click, no whisper; a plain click opens the zone")
        T.ok(Find("Ctrl-click: the way to the fight", pin.lines), "says so")
        T.ok(Find("Arathi Highlands", pin.lines), "the zone's name")
        local rows = {}
        for _, line in ipairs(pin.lines) do
            if type(line) == "table" then rows[#rows + 1] = line end
        end
        T.eq(#rows, 2, "a row per area")
        T.eq(rows[1][1], "Battle", "hottest first")
        T.ok(rows[1][2]:find("≈12 Horde fighting 1 Alliance", 1, true) ~= nil, "its counts: " .. rows[1][2])
        T.eq(rows[2][1], "Skirmish", "then the other")
        T.ok(Find("Click to see where the fights are", pin.lines), "says what a click does")

        ns.Database:SetSetting("hotspotsPerZone", 1)
        T.eq(#ns.MapMarkers:PinsFor(1417), 1, "the setting: one area on the zone map")
        local continentRows = 0
        for _, line in ipairs(ns.MapMarkers:PinsFor(1415)[1].lines) do
            if type(line) == "table" then continentRows = continentRows + 1 end
        end
        T.eq(continentRows, 1, "and one row on the continent")
        T.noErrors()
    end)

    T.case("HH-163: at most 10 zones with PvP marks on a continent map, the hottest", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 12 do
            local zone = 5000 + i
            H.maps[zone] = { mapID = zone, name = "Zone " .. i, mapType = 3, parentMapID = 1415 }
            H.mapRects[zone .. ":1415"] = { 0.1, 0.2, 0.1, 0.2 }
            Ping(ns, zone, "Hunter" .. i .. "-Firemaw", Ids(1, 12), nil, 0.5, 0.5)
            Ping(ns, zone, "Other" .. i .. "-Firemaw", Ids(13, 24), nil, 0.5, 0.5)
            Ping(ns, zone, "Third" .. i .. "-Firemaw", Ids(25, 24 + i), nil, 0.5, 0.5)
        end
        local pins = ns.MapMarkers:PinsFor(1415)
        T.eq(#pins, 10, "10 marks")
        local zones = {}
        for _, pin in ipairs(pins) do zones[pin.zone] = true end
        T.ok(zones[5012] and not zones[5001] and not zones[5002], "the hottest zones")
        T.noErrors()
    end)

    T.case("hotspot alerts say PvP and count both sides", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 12)) -- the player's zone becomes a Battle
        local text
        for _, p in ipairs(H.popups) do
            if p.which == "HEADHUNTER_HOTSPOT" then text = p.text end
        end
        T.ok(text ~= nil, "Battle popup")
        T.ok(text:find("PvP", 1, true) ~= nil, "says PvP")
        T.ok(text:find("≈12 Horde fighting 1 Alliance", 1, true) ~= nil, "both sides: " .. text)
    end)

    T.case("the map shows a Skirmish in our zone, a Battle anywhere by default, farther from the level chosen", function()
        local ns = H.Boot({ client = "era" })
        local function Shown()
            local zones = {}
            for _, spot in ipairs(ns.Hotspots:Active()) do zones[spot.zone] = spot.level end
            return zones
        end
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 4))
        Battle(ns, 1417)
        T.eq(Shown()[1436], nil, "no Skirmish in Westfall from Elwynn")
        T.eq(Shown()[1417], 2, "a Battle in Arathi, far from Elwynn")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapContinent"), "warzone")
        T.eq(Shown()[1417], nil, "not with the map from a Warzone")
        Ping(ns, 1436, "Bravo-Firemaw", Ids(5, 12))
        T.eq(Shown()[1436], 2, "a Battle next door shows whatever the setting")
        Ping(ns, 1417, "Charlie-Firemaw", Ids(13, 24))
        T.eq(Shown()[1417], 3, "a Warzone in Arathi")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapContinent"), "never")
        T.eq(Shown()[1417], nil, "never: nothing farther than next door")
        T.eq(Shown()[1436], 2, "next door still")
        Ping(ns, 1434, "Echo-Firemaw", Ids(60, 63))
        T.eq(Shown()[1434], nil, "a far Skirmish: not with never")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapContinent"), "skirmish")
        T.eq(Shown()[1434], 1, "with the map from a Skirmish")
        H.playerMap = 1417
        T.eq(#ns.MapMarkers:PinsFor(1417), 1, "everything in the zone we are in")
        T.noErrors()
    end)

    T.case("a PvP area of 2+ fires takes a click for help; a Skirmish only in our zone", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1417
        Battle(ns, 1417)
        local battle = ns.MapMarkers:PinsFor(1417)[1]
        T.eq(battle.level, 2, "Battle")
        T.ok(battle.clickable, "clickable")
        T.eq(battle.zone, 1417, "knows its zone")
        T.ok(Find("Click: whisper", battle.lines), "a click whispers")
        T.ok(Find("Ctrl-click: the way to the fight", battle.lines), "Ctrl-click gives the way")

        H.playerMap = 1436
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 4))
        local skirmish = ns.MapMarkers:PinsFor(1436)[1]
        T.eq(skirmish.level, 1, "Skirmish")
        T.ok(skirmish.clickable, "in our zone: clickable")
        T.ok(Find("Click: whisper", skirmish.lines), "a click whispers")
        T.ok(Find("Ctrl-click: the way to the fight", skirmish.lines), "Ctrl-click gives the way")

        ns.Database:SetSetting("hotspotMapContinent", "skirmish")
        H.playerMap = 1429
        skirmish = ns.MapMarkers:PinsFor(1436)[1]
        T.eq(skirmish.level, 1, "a Skirmish elsewhere, shown as the map reaches that far")
        T.ok(not skirmish.clickable, "no click")
        T.ok(not Find("Click", skirmish.lines), "no click hint")
        T.noErrors()
    end)

    T.case("HH-164: a PvP area stays 5 min after the last activity by default; new activity restarts it", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1417
        Battle(ns, 1417) -- pings 5 s ago
        T.eq(#ns.MapMarkers:PinsFor(1417), 1, "burning")
        T.eq(ns.Hotspots:Heat(1417), 14, "heat now")
        H.serverTime = H.serverTime + 4 * 60
        local pins = ns.MapMarkers:PinsFor(1417)
        T.eq(#pins, 1, "4 min: still on the map")
        T.ok(Find("4 min ago", pins[1].lines), "says when")
        H.serverTime = H.serverTime + 60
        T.eq(#ns.MapMarkers:PinsFor(1417), 0, "gone 5 min after the last activity")
        Battle(ns, 1417)
        H.serverTime = H.serverTime + 4 * 60
        T.eq(#ns.MapMarkers:PinsFor(1417), 1, "fighting again: back, and 4 min later still there")
    end)

    T.case("HH-164: the setting keeps a PvP area 3 to 10 min; raising it shows a quiet area again as it last was", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1417
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapMinutes"), 3)
        Battle(ns, 1417)
        H.serverTime = H.serverTime + 2 * 60
        T.eq(#ns.MapMarkers:PinsFor(1417), 1, "3 min: shown at 2 min")
        H.serverTime = H.serverTime + 60 + 5
        T.eq(ns.Hotspots:Level(1417), 2, "the heat window still counts it")
        T.eq(#ns.MapMarkers:PinsFor(1417), 0, "but the mark is gone 3 min after the last fight")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapMinutes"), 10)
        H.serverTime = H.serverTime + 5 * 60
        local pins = ns.MapMarkers:PinsFor(1417)
        T.eq(#pins, 1, "10 min: shown again, as it last was")
        T.eq(pins[1].level, 2, "as a Battle")
        H.serverTime = H.serverTime + 2 * 60
        T.eq(#ns.MapMarkers:PinsFor(1417), 0, "gone after 10 min")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapMinutes"), 1)
        T.eq(ns.db.settings.hotspotMapMinutes, 3, "never under 3")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapMinutes"), 20)
        T.eq(ns.db.settings.hotspotMapMinutes, 10, "never over 10")
        T.noErrors()
    end)

    T.case("WANTED outlaw: skull pin at the last kill, no fire pin for a lone ganker", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 4 do Kill(ns, 1436, 60 + i * 30) end
        Kill(ns, 1436, 30, nil, 0.3, 0.7)
        Settle()
        T.eq(#ns.Wanted:List(), 1, "Gank is WANTED")
        local pins = ns.MapMarkers:PinsFor(1436)
        T.eq(#pins, 1, "only the skull")
        local pin = pins[1]
        T.eq(pin.kind, "wanted", "skull pin")
        near(pin.x, 0.3, "last kill x")
        near(pin.y, 0.7, "last kill y")
        T.eq(pin.hunted, false, "not hunting yet")
        T.ok(Find("WANTED", pin.lines) and Find("Gank", pin.lines), "title")
        T.ok(Find("5 kills · until busted", pin.lines), "rank, kills, until caught")
        T.ok(Find("Last kill just now in Westfall", pin.lines), "last kill")
        T.ok(not Find("Click", pin.lines), "no click action (author, 2026-09-23)")
        T.noErrors()
    end)

    T.case("a skull shows for 10 min after the last kill; a new kill brings it back", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 5 do Kill(ns, 1436, i * 30) end
        Settle()
        T.eq(#ns.MapMarkers:PinsFor(1436), 1, "fresh kill: skull")
        H.serverTime = H.serverTime + 9 * 60
        T.eq(#ns.MapMarkers:PinsFor(1436), 1, "9 min later: still there")
        H.serverTime = H.serverTime + 2 * 60
        T.eq(#ns.MapMarkers:PinsFor(1436), 0, "11 min later: gone from the map")
        T.eq(#ns.Wanted:List(), 1, "but still WANTED")
        Kill(ns, 1417, 10, nil, 0.2, 0.3) -- strikes again elsewhere
        Settle()
        T.eq(#ns.MapMarkers:PinsFor(1436), 0, "not back at the old place")
        T.eq(#ns.MapMarkers:PinsFor(1417), 1, "back on the map at the new kill")
    end)

    T.case("at most 10 skulls on a map, the highest ranked; the outlaw we hunt always", function()
        local ns = H.Boot({ client = "era" })
        for n = 1, 12 do
            local killer = "Gank" .. string.char(64 + n) .. "-Stonespine"
            for i = 1, 5 + n do Kill(ns, 1436, i * 10, killer) end
        end
        for i = 1, 5 do Kill(ns, 1436, 300 + i * 10, "Lowly-Stonespine") end
        Settle()
        T.eq(#ns.Wanted:List(), 13, "13 WANTED")
        -- Skulls only (so many kills also make a PvP area)
        local function Skulls()
            local skulls = {}
            for _, pin in ipairs(ns.MapMarkers:PinsFor(1436)) do
                if pin.kind == "wanted" then skulls[#skulls + 1] = pin end
            end
            return skulls
        end
        local pins = Skulls()
        T.eq(#pins, 10, "10 skulls")
        local names = {}
        for _, pin in ipairs(pins) do names[#names + 1] = pin.id end
        T.ok(table.concat(names, ","):find("GankL", 1, true) ~= nil, "the most kills is shown")
        T.ok(table.concat(names, ","):find("GankA", 1, true) == nil, "the fewest is not")

        ns.Posse:Join(ns.Wanted:ByKey("Lowly-Stonespine"), { mapID = 1436, x = 0.5, y = 0.25 })
        pins = Skulls()
        T.eq(#pins, 10, "still 10")
        T.eq(pins[1].id, "wanted:Lowly-Stonespine", "the one we hunt first")
    end)

    T.case("the outlaw our posse hunts is marked and shows the posse", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 5 do Kill(ns, 1436, i * 30) end
        Settle()
        local entry = ns.Wanted:List()[1]
        ns.Posse:Join(entry, { mapID = 1436, x = 0.5, y = 0.25 })
        local pin = ns.MapMarkers:PinsFor(1436)[1]
        T.eq(pin.hunted, true, "hunted")
        T.ok(Find("Posse: you", pin.lines), "posse line")
        T.noErrors()
    end)

    -------------------------------------------------
    -- Guiding where the client has no waypoints (Classic Era)
    -------------------------------------------------

    T.case("Help without game waypoints: chat gives the coordinates", function()
        local ns = H.Boot({ client = "era" })
        H.noWaypoints = true
        Battle(ns, 1417)
        T.eq(ns.Hotspots:Help(1417, "Battle"), "coords", "no waypoint: coordinates")
        T.eq(#H.waypoints, 0, "no game waypoint")
        T.ok(H.Printed("PvP Battle in Arathi Highlands at 40.0, 60.0."), "chat says where")
        T.noErrors()
    end)

    T.case("Help with no known position says so", function()
        local ns = H.Boot({ client = "era" })
        H.noWaypoints = true
        ns.Hotspots:Help(1417, "Battle")
        T.ok(H.Printed("PvP Battle in Arathi Highlands: position unknown."), "said so")
    end)

    T.case("Join the posse gives coordinates without game waypoints", function()
        local ns = H.Boot({ client = "era" })
        H.noWaypoints = true
        for i = 1, 5 do Kill(ns, 1436, i * 30, nil, 0.3, 0.7) end
        Settle()
        local entry = ns.Wanted:List()[1]
        ns.Posse:Join(entry, { mapID = 1436, x = 0.3, y = 0.7 })
        T.ok(H.Printed("You joined the posse against Gank%-Stonespine%. Last seen in Westfall at 30%.0, 70%.0%."),
            "join says where")
        T.noErrors()
    end)

    -------------------------------------------------
    -- Drawing
    -------------------------------------------------

    T.case("pins drawn on the shown map, follow map changes, zoom and data", function()
        local ns = H.Boot({ client = "era", worldMap = true })
        H.playerMap = 1417
        local map, M = H.worldMap, ns.MapMarkers
        map:Open(1417)
        T.eq(M:ShownCount(), 0, "nothing yet")
        Battle(ns, 1417)
        H.Advance(0.2)
        T.eq(M:ShownCount(), 1, "redrawn on new data")

        local canvas = map.ScrollContainer.Child
        local drawn
        for _, frame in ipairs(H.AllFrames()) do
            if rawget(frame, "discs") and frame.shown then drawn = frame end
        end
        T.ok(drawn ~= nil, "PvP area shown")
        T.eq(drawn.point[4], 400, "x offset on the canvas")
        T.eq(drawn.point[5], -420, "y offset on the canvas")
        T.eq(drawn.width, 100, "10% of the canvas wide")
        local inner = drawn.discs[3]
        T.eq(rawget(inner, "texture"), M.CIRCLE, "disc")
        T.eq(inner.color[1], 1, "red")
        T.eq(inner.color[4], M.AREA_ALPHA[2], "Battle shade in the middle")
        T.ok(drawn.discs[1].color[4] < inner.color[4], "lighter at the edge")
        T.eq(drawn.label.text.shownText, "PVP", "PVP in the middle")
        T.eq(rawget(drawn.label.icon, "texture"), M.SWORDS_ICON, "under crossed swords")
        T.eq(drawn.label.data.kind, "hotspot", "label carries tooltip and click")

        canvas.scale = 2 -- zoom in
        M:OnUpdate(0.01)
        T.eq(drawn.scale, 1, "the area zooms with the map")
        T.eq(drawn.point[4], 400, "same place on the canvas")
        T.eq(drawn.label.scale, 0.5, "the label keeps its size on screen")

        canvas.scale = 0.1 -- far out: the area keeps a minimum size on screen
        M:OnUpdate(0.01)
        T.eq(drawn.width, 320, "32 px on screen at scale 0.1")

        map:SetMapID(1429)
        T.eq(M:ShownCount(), 0, "another zone")
        map:SetMapID(1417)
        T.eq(M:ShownCount(), 1, "back")
        map:Close()
        T.eq(M:ShownCount(), 0, "closed")

        H.Slash("map off")
        map:Open(1417)
        T.eq(M:ShownCount(), 0, "turned off")
        T.ok(H.Printed("Map pins: off"), "status")
        H.Slash("map on")
        H.Advance(0.2)
        T.eq(M:ShownCount(), 1, "turned on")
        T.noErrors()
    end)

    T.case("other addons' pins on the map never cover ours; tooltips stay above", function()
        local ns = H.Boot({ client = "era", worldMap = true })
        H.playerMap = 1417
        local map, M = H.worldMap, ns.MapMarkers
        local canvas = map.ScrollContainer.Child
        canvas.strata, canvas.frameLevel = "HIGH", 10
        local notes = { strata = "HIGH", frameLevel = 5000 }
        local tooltipish = { strata = "TOOLTIP", frameLevel = 9000 }
        function notes:GetFrameStrata() return self.strata end
        function notes:GetFrameLevel() return self.frameLevel end
        tooltipish.GetFrameStrata, tooltipish.GetFrameLevel = notes.GetFrameStrata, notes.GetFrameLevel
        canvas.children = { notes, tooltipish }
        map:Open(1417)
        Battle(ns, 1417)
        H.Advance(0.2)
        local drawn
        for _, frame in ipairs(H.AllFrames()) do
            if rawget(frame, "discs") and frame.shown then drawn = frame end
        end
        T.ok(drawn:GetFrameLevel() > 5000, "above the highest other pin")
        local function OverlayStrata()
            for _, frame in ipairs(H.AllFrames()) do
                if frame.scripts.OnUpdate and rawget(frame, "strata") then return frame.strata end
            end
        end
        T.eq(OverlayStrata(), "DIALOG", "one strata above the map's pins")

        notes.strata = "DIALOG"
        M:Refresh()
        T.eq(OverlayStrata(), "FULLSCREEN", "one above a higher strata, but never TOOLTIP")

        local otherPin = { strata = "FULLSCREEN", frameLevel = 3 }
        local viewport = { strata = "HIGH", frameLevel = 110, children = { otherPin } }
        for _, frame in ipairs({ otherPin, viewport }) do
            frame.GetFrameStrata, frame.GetFrameLevel = notes.GetFrameStrata, notes.GetFrameLevel
            function frame:GetChildren() return unpack(self.children or {}) end
        end
        map.ScrollContainer.children = { canvas, viewport }
        M:Refresh()
        T.eq(OverlayStrata(), "FULLSCREEN_DIALOG", "above another addon's pins on the map's scroll area")
        otherPin.strata = "FULLSCREEN_DIALOG"
        M:Refresh()
        T.eq(OverlayStrata(), "FULLSCREEN_DIALOG", "the highest it goes")

        notes.strata, notes.frameLevel = "HIGH", 9999
        M:Refresh()
        T.ok(drawn:GetFrameLevel() < M.MAX_FRAME_LEVEL, "never past the game's highest level")
        T.noErrors()
    end)

    T.case("a PvP mark of 2+ fires: a click whispers on its zone's map, Ctrl-click gives the way on both maps", function()
        local ns = H.Boot({ client = "era", worldMap = true })
        H.playerMap = 1417
        H.mapRects["1417:1415"] = { 0.5, 0.7, 0.3, 0.5 }
        local map = H.worldMap
        Battle(ns, 1417)
        local function Label()
            H.Advance(0.2)
            for _, frame in ipairs(H.AllFrames()) do
                if rawget(frame, "discs") and frame.shown then return frame.label end
            end
        end
        map:Open(1417)
        local label = Label()
        T.eq(label.clicks, true, "the zone's map: a plain click")
        T.eq(label.passRight, true, "a right-click goes through: the map zooms out")
        label.scripts.OnClick(label, "LeftButton")
        T.ok(H.whispers[1] ~= nil, "the invite whisper opened")
        T.eq(#H.waypoints, 0, "no way")
        H.ctrlDown = true
        label.scripts.OnClick(label, "LeftButton")
        T.ok(H.Printed("Arathi Highlands"), "Ctrl-click: the way to the fight")
        T.eq(#H.whispers, 1, "no second whisper")
        H.ctrlDown = false
        H.printed = {}
        map:Open(1415)
        label = Label()
        T.eq(label.clicks, false, "the continent: a plain click goes through, the map opens the zone")
        label.scripts.OnClick(label, "LeftButton")
        T.ok(not H.Printed("Arathi Highlands"), "and does nothing of ours")
        H.ctrlDown = true
        H.Fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
        T.eq(label.clicks, true, "Ctrl held: the mark takes the click")
        label.scripts.OnClick(label, "LeftButton")
        T.ok(H.Printed("Arathi Highlands"), "the way to the zone's Battle")
        T.eq(#H.whispers, 1, "never a whisper from the continent")
        H.ctrlDown = false
        H.Fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
        T.eq(label.clicks, false, "Ctrl let go")
        T.noErrors()
    end)

    T.case("the map opened in a fight never touches the marks' mouse settings, they catch up when it ends", function()
        local ns = H.Boot({ client = "era", worldMap = true })
        H.playerMap = 1417
        H.mapRects["1417:1415"] = { 0.5, 0.7, 0.3, 0.5 }
        local map = H.worldMap
        Battle(ns, 1417)
        local function Label()
            H.Advance(0.2)
            for _, frame in ipairs(H.AllFrames()) do
                if rawget(frame, "discs") and frame.shown then return frame.label end
            end
        end
        local calls = 0
        local function Count(label)
            local original = label.SetMouseClickEnabled
            label.SetMouseClickEnabled = function(...)
                calls = calls + 1
                return original(...)
            end
        end
        local label
        local ok, err = pcall(function()
            _G.InCombatLockdown = function() return true end
            map:Open(1417)
            label = Label()
            T.eq(rawget(label, "clicks"), nil, "in combat: the mark is drawn, its clicks left alone")
            Count(label)
            H.ctrlDown = true
            H.Fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
            H.ctrlDown = false
            H.Fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
            T.eq(calls, 0, "nor when Ctrl is pressed")
            _G.InCombatLockdown = function() return false end
            H.Fire("PLAYER_REGEN_ENABLED")
        end)
        _G.InCombatLockdown = nil
        H.ctrlDown = false
        if not ok then error(err, 0) end
        T.ok(calls > 0, "the fight over: the mark is set")
        T.eq(label.clicks, true, "a plain click whispers again")
        T.noErrors()
    end)

    T.case("a DUELS mark clicks like a PvP mark: a click whispers on its zone's map, Shift-right-click chooses, Ctrl-click the way", function()
        local ns = H.Boot({ client = "era", worldMap = true })
        H.playerMap = 1417
        H.mapRects["1417:1415"] = { 0.5, 0.7, 0.3, 0.5 }
        H.units.nameplate9 = { name = "Defias Thug", isPlayer = false, guid = "Creature-0-4613-0-5-116-0000ABCD" }
        local P = ns.Protocol
        for _, layer in ipairs({ 3, 4 }) do
            local duels = {}
            for i = 1, 10 do
                duels[i] = { a = P.NameHash("Duelist" .. (i % 5) .. "-Firemaw"), b = P.NameHash("Duelist" .. ((i + 1) % 5) .. "-Firemaw"),
                    t = H.serverTime - i * 61 }
            end
            local record = P.EncodeDuelSpot(1417, H.serverTime, 0.3, 0.4, layer, duels)
            H.Deliver(P.Pack("A", "Z", { record }), "Host" .. layer .. "-Firemaw")
        end
        local map = H.worldMap
        local function Label()
            H.Advance(0.2)
            for _, frame in ipairs(H.AllFrames()) do
                if rawget(frame, "discs") and frame.kind == "duels" and frame.shown then return frame.label end
            end
        end
        map:Open(1417)
        local label = Label()
        T.eq(label.clicks, true, "the zone's map: a plain click")
        T.eq(label.passRight, true, "a plain right-click goes through: the map zooms out")
        H.shiftDown = true
        H.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
        T.eq(label.passRight, false, "Shift held: the right-click opens the layer menu")
        H.shiftDown = false
        H.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
        T.eq(label.passRight, true, "Shift let go")
        label.scripts.OnClick(label, "RightButton")
        T.eq(#H.whispers, 0, "a plain right-click is not ours")
        label.scripts.OnClick(label, "LeftButton")
        T.ok(H.whispers[1] ~= nil, "the invite whisper opened")
        T.eq(#H.waypoints, 0, "no way")
        H.ctrlDown = true
        label.scripts.OnClick(label, "LeftButton")
        T.eq(#H.waypoints, 1, "Ctrl-click: the way to the duels")
        T.ok(H.Printed("Waypoint set to the duels in Arathi Highlands"), "and says so")
        T.eq(#H.whispers, 1, "no second whisper")
        H.ctrlDown = false
        T.ok(label.data.menu, "two layers to choose from")
        local lines = {}
        for _, line in ipairs(label.data.lines) do lines[#lines + 1] = type(line) == "table" and line[1] or line end
        local text = table.concat(lines, "\n")
        T.ok(text:find("Click: whisper", 1, true) and text:find("Shift-right-click: choose the layer", 1, true)
            and text:find("Ctrl-click: the way to the duels", 1, true), "the hints")
        map:Open(1415)
        label = Label()
        T.eq(label.clicks, false, "the continent: a plain click goes through, the map opens the zone")
        T.ok(not label.data.menu, "no layer menu from the continent")
        H.ctrlDown = true
        H.Fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
        T.eq(label.clicks, true, "Ctrl held: the mark takes the click")
        label.scripts.OnClick(label, "LeftButton")
        T.eq(#H.waypoints, 2, "the way from the continent too")
        T.eq(#H.whispers, 1, "never a whisper from the continent")
        H.ctrlDown = false
        T.noErrors()
    end)

    T.case("changing how far map marks reach redraws the open map", function()
        local ns = H.Boot({ client = "era", worldMap = true })
        H.playerMap = 1429
        H.mapRects["1417:1415"] = { 0.5, 0.7, 0.3, 0.5 }
        Battle(ns, 1417)
        local function Shown()
            H.Advance(0.2)
            local n = 0
            for _, frame in ipairs(H.AllFrames()) do
                if rawget(frame, "discs") and frame.kind == "hotspot" and frame.shown then n = n + 1 end
            end
            return n
        end
        H.worldMap:Open(1415)
        T.eq(Shown(), 1, "a far Battle on the continent map")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotMapContinent"), "warzone")
        T.eq(Shown(), 0, "gone at once when marks reach the continent only from a Warzone")
        T.noErrors()
    end)

    T.case("a world map that loads later is picked up", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1417
        _G.WorldMapFrame = H.NewWorldMap()
        H.worldMap = _G.WorldMapFrame
        H.Fire("ADDON_LOADED", "Blizzard_WorldMap")
        Battle(ns, 1417)
        H.worldMap:Open(1417)
        T.eq(ns.MapMarkers:ShownCount(), 1, "drawn")
        T.noErrors()
    end)
end

-- HH-045: PvP hotspots (heat = A + E + 2*D over 5 min, fire levels, alerts).

return function(T, H)
    local function Ping(ns, mapID, sender, enemyIds, ago)
        local record = ns.Protocol.EncodeHotspot(mapID, H.serverTime - (ago or 5), 0.4, 0.6, enemyIds)
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
    end

    local function PingAt(ns, mapID, sender, enemyIds, x, y, ago)
        local record = ns.Protocol.EncodeHotspot(mapID, H.serverTime - (ago or 5), x, y, enemyIds)
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
    end

    local function Ids(from, to)
        local ids = {}
        for i = from, to do ids[#ids + 1] = string.format("E%07d", i) end
        return ids
    end

    local deathSerial = 0
    local function Death(ns, mapID, ago, killer)
        deathSerial = deathSerial + 1
        local victim = "Dead" .. deathSerial .. "-Firemaw"
        local t = H.serverTime - (ago or 10)
        killer = killer or "Someone-Stonespine"
        ns.Reports:Add({ id = victim .. ":" .. t, t = t, victim = { key = victim, level = 40 },
            killer = { key = killer, name = killer, level = 40 },
            assists = {}, mapID = mapID, x = 0.5, y = 0.5, confidence = "exact" }, "peer", victim)
    end

    -- Report arrival + WANTED recompute + delayed death check
    local function Settle()
        H.Advance(1)
        for _ = 1, 10 do H.Advance(0) end
        H.Advance(0.5)
        for _ = 1, 3 do H.Advance(0) end
    end

    local function Popups()
        local n = 0
        for _, p in ipairs(H.popups) do if p.which == "HEADHUNTER_HOTSPOT" then n = n + 1 end end
        return n
    end

    T.case("hotspot ping round trip", function()
        local P = H.Boot({ client = "era" }).Protocol
        local mapID, t, x, y, ids = P.DecodeHotspot(P.EncodeHotspot(1417, 1790000000, 0.25, 0.75, { "AB12CD34", "ZZ99", "bad-id!" }))
        T.eq(mapID, 1417, "map")
        T.eq(t, 1790000000, "time")
        T.eq(x, 0.25, "x")
        T.eq(y, 0.75, "y")
        T.eq(#ids, 3, "ids")
        T.eq(ids[3], "badid", "ids are sanitised")
        T.eq(P.DecodeHotspot("a;b"), nil, "malformed")
    end)

    T.case("heat = HeadHunters + distinct enemies + 2 x deaths, over 5 minutes", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 3))
        Ping(ns, 1436, "Bravo-Firemaw", Ids(2, 5)) -- overlaps: 5 distinct enemies
        Death(ns, 1436)
        local heat, level, a, e, d = ns.Hotspots:Heat(1436)
        T.eq(a, 2, "HeadHunters")
        T.eq(e, 5, "distinct enemies")
        T.eq(d, 1, "deaths")
        T.eq(heat, 9, "2 + 5 + 2")
        T.eq(level, 1, "Skirmish")
        H.serverTime = H.serverTime + 301
        heat = ns.Hotspots:Heat(1436)
        T.eq(heat, 0, "older than 5 minutes: gone")
    end)

    T.case("levels: Skirmish chat, Battle popup, Warzone center text; announced only when climbing", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1436
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 4)) -- heat 5
        T.ok(H.Printed("Skirmish.*Westfall"), "Skirmish chat line")
        T.eq(Popups(), 0, "no popup for a Skirmish")
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 4)) -- same level again
        local lines = #H.printed
        T.eq(#H.printed, lines, "not repeated")
        Ping(ns, 1436, "Bravo-Firemaw", Ids(5, 9)) -- heat 11
        T.eq(Popups(), 1, "Battle popup")
        T.ok(_G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.text:find("Battle", 1, true) ~= nil, "Battle text")
        T.ok(_G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.text:find("Horde", 1, true) ~= nil, "enemy faction named")
        T.eq(#H.centerTexts, 0, "no center text for a Battle")
        Death(ns, 1436)
        Death(ns, 1436)
        H.clock = H.clock + ns.Alerts.POPUP_GAP -- one popup per 3 min
        Ping(ns, 1436, "Charlie-Firemaw", Ids(10, 14)) -- heat 3 + 14 + 4 = 21
        T.ok(H.centerTexts[#H.centerTexts]:find("Warzone", 1, true) ~= nil, "Warzone center text")
        T.noErrors()
    end)

    T.case("the alert names the HeadHunters of our side in the fight", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 5))
        Ping(ns, 1436, "Bravo-Firemaw", Ids(6, 10))
        local text = _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.text
        T.ok(text:find("Fighting: Bravo, Alpha", 1, true) ~= nil, "newest first: " .. text)
        -- The chat line: links to whisper them with a click; the popup cannot be clicked
        T.ok(H.Printed("Fighting: |cffff7fff|Hplayer:Bravo|h%[Bravo%]|h|r, |cffff7fff|Hplayer:Alpha|h%[Alpha%]|h|r"), "names to click in chat")
        T.ok(not text:find("|Hplayer:", 1, true), "plain names in the popup")
        T.eq(ns.Utils.PlayerLink("Iron-Stonespine"), "|cffff7fff|Hplayer:Iron-Stonespine|h[Iron-Stonespine]|h|r",
            "another realm keeps it, in the whisper color")
        _G.ChatTypeInfo.WHISPER = { r = 0, g = 1, b = 0 }
        T.eq(ns.Utils.PlayerLink("Iron"), "|cff00ff00|Hplayer:Iron|h[Iron]|h|r", "the player's own whisper color")
        _G.ChatTypeInfo.WHISPER = nil
        T.noErrors()
    end)

    T.case("a lone WANTED outlaw's kills: Battle heat, but a chat line only", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 5 do Death(ns, 1436, i * 30, "Gank-Stonespine") end -- heat 10, WANTED ganker
        Settle()
        T.eq(ns.Wanted:ByKey("Gank-Stonespine").wanted, true, "precondition: WANTED")
        T.eq(Popups(), 0, "no Battle popup")
        T.ok(H.Printed("Battle.*Westfall"), "chat line")
    end)

    T.case("deaths by two different killers are a real Battle", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 3 do Death(ns, 1436, i * 30, "Gank-Stonespine") end
        for i = 1, 2 do Death(ns, 1436, i * 40, "Stab-Stonespine") end
        Settle()
        T.eq(Popups(), 1, "Battle popup")
    end)

    T.case("a lone outlaw plus enemies seen fighting is a real Battle", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 4 do Death(ns, 1436, i * 30, "Gank-Stonespine") end -- heat 8
        Settle()
        T.eq(Popups(), 0, "Skirmish so far")
        H.clock = H.clock + ns.Alerts.POPUP_GAP -- after the WANTED popup about Gank
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 3)) -- + 1 + 3 = 12
        T.eq(Popups(), 1, "Battle popup")
    end)

    T.case("a Battle farther than the bordering zones alerts only when chosen; a Warzone does by default", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("alerts range continent")
        Ping(ns, 1434, "Alpha-Firemaw", Ids(1, 12))
        T.eq(Popups(), 0, "no Battle from across the continent by default")
        T.ok(not H.Printed("Battle"), "no chat either")
        Ping(ns, 1434, "Bravo-Firemaw", Ids(13, 24))
        T.eq(Popups(), 1, "a Warzone reaches the whole continent")
        T.ok(H.centerTexts[#H.centerTexts]:find("Warzone", 1, true) ~= nil, "said as a Warzone")
        local far = H.Boot({ client = "era" })
        far.Database:SetSetting("alerts.hotspotContinent", "battle")
        Ping(far, 1434, "Alpha-Firemaw", Ids(1, 12))
        T.eq(Popups(), 1, "from a Battle when chosen")
    end)

    T.case("a Skirmish is said only in its own zone", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("alerts.hotspotContinent", "battle")
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 4))
        T.ok(not H.Printed("Skirmish"), "not from the zone next door")
        Ping(ns, 1429, "Bravo-Firemaw", Ids(11, 14))
        T.ok(H.Printed("Skirmish.*Elwynn"), "in our zone")
        T.noErrors()
    end)

    T.case("never: a Warzone reaches only the zones bordering it", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("alerts.hotspotContinent", "never")
        Ping(ns, 1434, "Alpha-Firemaw", Ids(1, 12))
        Ping(ns, 1434, "Bravo-Firemaw", Ids(13, 25))
        T.eq(#H.centerTexts, 0, "no Warzone from across the continent")
        Ping(ns, 1436, "Charlie-Firemaw", Ids(30, 41))
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        Ping(ns, 1436, "Delta-Firemaw", Ids(42, 53))
        T.ok(H.centerTexts[#H.centerTexts]:find("Warzone", 1, true) ~= nil, "from the zone next door")
        T.noErrors()
    end)

    T.case("Help sets a waypoint to the fight; Ignore mutes the zone", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 10))
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        T.eq(H.waypoints[1].uiMapID, 1436, "waypoint zone")
        T.eq(H.waypoints[1].x, 0.4, "waypoint position")
        T.ok(H.Printed("Waypoint set to the fight in Westfall"), "confirmation")

        local ns2 = H.Boot({ client = "era" })
        Ping(ns2, 1436, "Alpha-Firemaw", Ids(1, 10))
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnCancel()
        Ping(ns2, 1436, "Bravo-Firemaw", Ids(11, 25)) -- would be a Warzone
        T.eq(#H.centerTexts, 0, "muted")
    end)

    T.case("our own fight: pings go out, and we are not alerted about it", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 60, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF" }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        ns.Fights:Prove()
        H.Advance(5) -- tick
        -- in combat the outbox flushes every 10 s (Transport.COMBAT_FLUSH_INTERVAL)
        H.Advance(10)
        local ping
        for _, m in ipairs(H.sent) do if m.message:find("^1AP:") then ping = m end end
        T.ok(ping ~= nil, "ping sent")
        T.ok(ping.message:find("00ABCDEF", 1, true) ~= nil, "short enemy id")
        local sent = #H.sent
        H.Advance(5)
        H.Advance(3)
        T.eq(#H.sent, sent, "at most one ping per 30 s")

        Ping(ns, 1429, "Other Hunter", Ids(1, 12)) -- our own zone becomes a Battle
        T.eq(Popups(), 0, "not alerted about our own fight")
        T.noErrors()
    end)

    T.case("fighting an NPC next to an enemy player who fights one too is no PvP", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 60, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF", inCombat = true }
        H.units.nameplate1target = { name = "Boar", level = 10, isPlayer = false, guid = "Creature-0-1-2-3-4-5" }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        local fighting, idle = ns.Hotspots.ScanFighters()
        T.eq(fighting, 0, "not fighting our side")
        T.eq(idle, 1, "seen")
        H.Advance(5)
        H.Advance(3)
        for _, m in ipairs(H.sent) do T.ok(not m.message:find("^1AP:"), "no PvP ping") end

        H.units.target = H.units.nameplate1
        fighting = ns.Hotspots.ScanFighters()
        T.eq(fighting, 1, "our target is in the fight")
        T.noErrors()
    end)

    T.case("fighting a mob while enemies fight another player of our faction nearby is not our fight: we are alerted", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Nox", realm = "Argy", level = 21, class = "WARLOCK", race = "Human",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF", inCombat = true }
        H.units.nameplate1target = { name = "Garmegg", realm = "Doomcrusher", level = 21, class = "WARRIOR", race = "Human",
            faction = "Alliance", isPlayer = true, guid = "Player-4613-00000077" }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        local fighting, _, _, engaged = ns.Hotspots.ScanFighters()
        T.eq(fighting, 1, "the enemy is in a fight with our side")
        T.eq(engaged, 0, "but not with us or our group")
        H.sent = {}
        H.Advance(5)
        H.Advance(10)
        for _, m in ipairs(H.sent) do T.ok(not m.message:find("^1AP:"), "no ping naming us as a fighter") end
        local nowA = ns.Hotspots:Now(1429)
        T.eq(nowA, 0, "we are not counted in that fight")
        H.inCombat = false
        H.popups = {}
        Ping(ns, 1429, "Other Hunter", Ids(1, 12))
        T.eq(Popups(), 1, "the fight of others next to us is announced to us")
        T.noErrors()
    end)

    T.case("kept quiet for our own fight, the zone alerts again once others fight there after it", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 60, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF" }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.Advance(5)
        H.popups = {}
        Ping(ns, 1429, "Other Hunter", Ids(1, 12))
        T.eq(Popups(), 0, "our own fight: quiet")
        H.inCombat = false
        H.units.nameplate1 = nil
        H.units.nameplate1target = nil
        for _ = 1, 3 do
            H.serverTime = H.serverTime + 30
            H.Advance(30)
        end
        Ping(ns, 1429, "Other Hunter", Ids(1, 12), 120)
        T.eq(Popups(), 0, "nothing new since our fight: still quiet")
        Ping(ns, 1429, "Garmegg Doomcrusher", Ids(20, 24), 1)
        T.eq(Popups(), 1, "another fight there after ours is announced")
        T.noErrors()
    end)

    T.case("an enemy of our fight more than WINDOW ago, seen fighting again, is new activity: alerted", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Pippa", realm = "Elunite", level = 29, class = "PRIEST", race = "Undead",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF" }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        ns.Fights:Prove()
        H.Advance(5)
        Ping(ns, 1429, "Vieta Theory", Ids(1, 3))
        T.eq(ns.Hotspots:Now(1429), 2, "our own fight is seen")
        H.inCombat = false
        H.units.nameplate1 = nil
        H.units.nameplate1target = nil
        H.serverTime = H.serverTime + ns.Hotspots.WINDOW + 100
        H.clock = H.clock + ns.Hotspots.WINDOW + 100
        H.printed = {}
        local record = ns.Protocol.EncodeHotspot(1429, H.serverTime - 1, 0.4, 0.6, { "00ABCDEF" }, nil, nil,
            { "A0000001", "A0000002", "A0000003" })
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), "Vieta Theory")
        T.ok(H.Printed("Skirmish"), "the Priest fighting again long after our fight is announced")
        T.noErrors()
    end)

    T.case("our partner still chasing the enemy we fought is our fight: no alert; a new enemy there is", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Pippa", realm = "Elunite", level = 29, class = "PRIEST", race = "Undead",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF" }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        ns.Fights:Prove()
        H.Advance(5)
        H.popups = {}
        Ping(ns, 1429, "Vieta Theory", Ids(1, 3))
        T.eq(ns.Hotspots:Now(1429), 2, "our own fight is seen: us and Vieta")
        H.inCombat = false
        H.units.nameplate1 = nil
        H.units.nameplate1target = nil
        for _ = 1, 3 do
            H.serverTime = H.serverTime + 30
            H.Advance(30)
        end
        H.printed = {}
        Ping(ns, 1429, "Vieta Theory", { "00ABCDEF" }, 1)
        T.ok(not H.Printed("Skirmish"), "our partner on the Priest we fought: still quiet")
        Ping(ns, 1429, "Mermetel Marmo", { "00C0FFEE" }, 1)
        T.ok(H.Printed("Skirmish"), "a fight with another enemy there is announced")
        T.noErrors()
    end)

    T.case("our own deaths put us in the fight: no alert about it", function()
        local ns = H.Boot({ client = "era" })
        local me = ns.Utils.UnitKey("player")
        for i = 1, 5 do
            local t = H.serverTime - (5 - i) * 60
            ns.Reports:Add({ id = me .. ":" .. t, t = t, victim = { key = me, level = 30 },
                killer = { key = (i % 2 == 0) and "Torch-Stonespine" or "Burner-Stonespine", level = 60 },
                assists = {}, mapID = 1429, x = 0.5, y = 0.5, confidence = "sim" }, "sim")
        end
        Settle()
        T.eq(Popups(), 0, "no popup about our own deaths")
        T.ok(not H.Printed("Battle"), "no chat line either")
        local heat, level, a = ns.Hotspots:Heat(1429)
        T.eq(level, 2, "still a Battle for the map and for others")
        T.eq(a, 1, "we count as a HeadHunter in that fight")
        T.noErrors()
    end)

    T.case("no pings out of combat or inside instances", function()
        local ns = H.Boot({ client = "forever" })
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", faction = "Horde", isPlayer = true, guid = "Player-1" }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.Advance(5); H.Advance(3)
        T.eq(#H.sent, 0, "out of combat")
        H.inCombat = true
        H.instance = { true, "pvp" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        H.Advance(5); H.Advance(3)
        T.eq(#H.sent, 0, "inside a battleground")
    end)

    T.case("the hotspot line says only what is known", function()
        local D = H.Boot({ client = "era" }).Hotspots.Describe
        T.eq(D(0, 0, 4), "4 death(s) in 5 min", "deaths only (e.g. from reports)")
        T.eq(D(0, 3, 0), "≈3 Horde seen fighting", "enemies only")
        T.eq(D(2, 0, 1), "2 Alliance fighting, 1 death(s) in 5 min", "ours only")
        T.eq(D(5, 4, 4), "≈4 Horde fighting 5 Alliance, 4 death(s) in 5 min", "everything")
    end)

    T.case("/hh hotspots lists every area with its place, whatever the setting", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("hotspots")
        T.ok(H.Printed("No PvP activity"), "empty")
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 3))
        H.Slash("hotspots")
        T.ok(H.Printed("Westfall 40, 60: heat 4 %(HeadHunters 1, enemies 3, deaths 0%)"), "listed with its place")
        ns.Database:SetSetting("hotspotsPerZone", 1)
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(10, 12), 0.9, 0.1)
        H.Slash("hotspots")
        T.ok(H.Printed("Westfall 90, 10: heat 4"), "the second area too")
    end)

    -------------------------------------------------
    -- HH-163: areas inside a zone
    -------------------------------------------------

    local function ZoneSpots(ns, zone)
        local list = {}
        for _, spot in ipairs(ns.Hotspots:Active()) do
            if spot.zone == zone then list[#list + 1] = spot end
        end
        return list
    end

    T.case("fights more than 15% of the zone apart are areas of their own, each with its own heat", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(20, 23), 0.7, 0.7)
        PingAt(ns, 1436, "Charlie-Firemaw", Ids(30, 31), 0.25, 0.25)
        local areas = ns.Hotspots:Areas(1436)
        T.eq(#areas, 2, "two areas")
        T.eq(areas[1].heat, 16, "Alpha and Charlie close together: 2 + 14")
        T.eq(areas[1].level, 2, "a Battle")
        T.eq(areas[2].heat, 5, "Bravo's fight alone")
        T.eq(areas[2].level, 1, "a Skirmish")
        T.eq(areas[2].x, 0.7, "at its own place")
        T.eq(ns.Hotspots:Heat(1436), 21, "the zone's heat stays the sum (wars)")
        T.noErrors()
    end)

    T.case("the map shows a zone's 3 hottest areas by default, down to 1 with the setting", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1436
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.1, 0.1)
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(20, 28), 0.9, 0.1)
        PingAt(ns, 1436, "Charlie-Firemaw", Ids(30, 35), 0.1, 0.9)
        PingAt(ns, 1436, "Delta-Firemaw", Ids(40, 43), 0.9, 0.9)
        T.eq(#ns.Hotspots:Areas(1436), 4, "every area is tracked")
        local spots = ZoneSpots(ns, 1436)
        T.eq(#spots, 3, "3 by default")
        T.eq(spots[1].heat, 13, "hottest first")
        T.eq(spots[3].heat, 7, "the coolest one left out")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotsPerZone"), 1)
        spots = ZoneSpots(ns, 1436)
        T.eq(#spots, 1, "1 with the setting")
        T.eq(spots[1].x, 0.1, "the hottest")
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("hotspotsPerZone"), 7)
        T.eq(ns.db.settings.hotspotsPerZone, 3, "never more than 3")
        T.noErrors()
    end)

    T.case("each area alerts on its own; Ignore mutes only that area", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        T.eq(Popups(), 1, "Battle at the first fight")
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnCancel()
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(20, 31), 0.8, 0.8)
        T.eq(Popups(), 2, "a Battle at the other fight in the same zone")
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        T.eq(H.waypoints[#H.waypoints].x, 0.8, "Help: the way to that fight")
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Charlie-Firemaw", Ids(40, 49), 0.2, 0.2)
        T.eq(#H.centerTexts, 0, "the ignored area grows to a Warzone: muted")
        PingAt(ns, 1436, "Delta-Firemaw", Ids(50, 59), 0.8, 0.8)
        T.ok(H.centerTexts[1] and H.centerTexts[1]:find("Warzone", 1, true) ~= nil, "the other area's Warzone is said")
        T.noErrors()
    end)

    T.case("only the zone's hottest N areas alert", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("hotspotsPerZone", 1)
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 14), 0.2, 0.2)
        T.eq(Popups(), 1, "the hottest area")
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        H.printed = {}
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(20, 30), 0.8, 0.8)
        T.eq(Popups(), 1, "a smaller Battle elsewhere in the zone: not shown, not said")
        T.ok(not H.Printed("Battle"), "no chat line either")
        ns.Database:SetSetting("hotspotsPerZone", 2)
        PingAt(ns, 1436, "Echo-Firemaw", Ids(20, 30), 0.8, 0.8)
        T.eq(Popups(), 2, "with 2 areas per zone it is said")
        T.noErrors()
    end)

    T.case("two areas whose fights come together merge without an alert", function()
        local ns = H.Boot({ client = "era" })
        H.playerMap = 1436
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.22, 0.2, 20)
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(20, 23), 0.48, 0.2, 15)
        T.eq(#ns.Hotspots:Areas(1436), 2, "two areas")
        T.ok(H.Printed("Skirmish"), "the smaller one was said as a Skirmish")
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Charlie-Firemaw", Ids(30, 32), 0.35, 0.2, 1)
        local areas = ns.Hotspots:Areas(1436)
        T.eq(#areas, 1, "one area now")
        T.eq(areas[1].level, 3, "big enough for a Warzone")
        T.eq(#H.centerTexts, 0, "but merging is no news: no Warzone alert")
        T.eq(Popups(), 1, "only the first Battle popup")
        T.noErrors()
    end)

    T.case("a fight whose players end up in the neighbouring area keeps its [Ignore] and does not alert again", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.34, 0.2, 20)
        T.eq(Popups(), 1, "Battle")
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnCancel()
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Alpha-Firemaw", {}, 0.2, 0.2, 10)
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(30, 32), 0.47, 0.2, 5)
        local areas = ns.Hotspots:Areas(1436)
        T.eq(areas[1].heat, 16, "the 12 enemies now count in Bravo's area")
        T.eq(Popups(), 1, "the same fight: still ignored, no second popup")
        T.noErrors()
    end)

    T.case("activity with no position never wipes the areas the map remembers", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("hotspotMapMinutes", 10)
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 12), 0.1, 0.1)
        PingAt(ns, 1429, "Bravo-Firemaw", Ids(20, 31), 0.9, 0.9)
        T.eq(#ZoneSpots(ns, 1429), 2, "two Battles")
        H.serverTime = H.serverTime + ns.Hotspots.WINDOW + 1
        Death(ns, 9001, 1)
        local spots = ZoneSpots(ns, 1429)
        T.eq(#spots, 2, "both still on the map as they last were")
        T.ok(spots[1].remembered and spots[2].remembered, "remembered")
        T.noErrors()
    end)

    T.case("a lone ganker's kills take no place from a real fight, on the map or in the alerts", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("hotspotsPerZone", 1)
        for i = 1, 6 do Death(ns, 1436, i * 30, "Gank-Stonespine") end
        Settle()
        T.eq(ns.Wanted:ByKey("Gank-Stonespine").wanted, true, "precondition: WANTED")
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 10), 0.1, 0.1)
        T.eq(Popups(), 1, "the real Battle alerts")
        local spots = ZoneSpots(ns, 1436)
        T.eq(#spots, 1, "one area on the map")
        T.eq(spots[1].x, 0.1, "the real fight")
        T.noErrors()
    end)

    -- Minutes pass with the map open: it looks at the zone every 30 s
    local function QuietMinutes(ns, minutes)
        for _ = 1, minutes * 2 do
            H.serverTime = H.serverTime + 30
            ns.Hotspots:Active()
        end
    end

    T.case("HH-164: a fight that regroups within 10 min is the same fight, with the map open meanwhile", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        T.eq(Popups(), 1, "Battle")
        QuietMinutes(ns, 7)
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2, 1)
        T.eq(Popups(), 1, "the same fight again: no second popup")
        ns.Database:SetSetting("hotspotMapMinutes", 10)
        T.eq(#ZoneSpots(ns, 1436), 1, "one mark, not the old one and a new one")
        T.noErrors()
    end)

    T.case("HH-164: other players fighting at the same place within 10 min are the same fight", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        local first = ns.Hotspots:Areas(1436)[1].id
        QuietMinutes(ns, 7)
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(50, 61), 0.22, 0.2, 1)
        T.eq(ns.Hotspots:Areas(1436)[1].id, first, "the same area")
        T.eq(Popups(), 1, "no second popup")
        T.noErrors()
    end)

    T.case("HH-164: after 10 quiet minutes a fight there is news again", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        QuietMinutes(ns, 11)
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2, 1)
        T.eq(Popups(), 2, "a new Battle popup")
        T.noErrors()
    end)

    T.case("HH-164: how long marks stay on the map never changes who is alerted", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("hotspotsPerZone", 1)
        ns.Database:SetSetting("hotspotMapMinutes", 3)
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        T.eq(Popups(), 1, "the first Battle")
        H.serverTime = H.serverTime + 210
        H.clock = H.clock + ns.Alerts.POPUP_GAP
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(20, 30), 0.8, 0.8, 1)
        T.eq(Popups(), 1, "the smaller Battle is not the zone's hottest within 10 min: no popup, as with 10 min on the map")
        local spots = ZoneSpots(ns, 1436)
        T.eq(#spots, 1, "the map shows one area")
        T.eq(spots[1].x, 0.8, "the first one is off the map after 3 min, so the map shows the new one")
        T.noErrors()
    end)

    T.case("HH-164: a mark's minutes count from the newest activity in it", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1436, "Alpha-Firemaw", Ids(1, 12), 0.2, 0.2)
        H.serverTime = H.serverTime + 330
        PingAt(ns, 1436, "Charlie-Firemaw", Ids(70, 70), 0.2, 0.2, 1)
        H.serverTime = H.serverTime + 180
        local spots = ZoneSpots(ns, 1436)
        T.eq(#spots, 1, "8.5 min after the Battle, but 3 min after the last ping there: still shown")
        T.ok(spots[1].remembered, "as it last burned")
        T.eq(spots[1].level, 2, "a Battle")
        T.noErrors()
    end)

    T.case("activity with no position joins the newest area", function()
        local ns = H.Boot({ client = "era" })
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 5), 0.1, 0.1, 30)
        PingAt(ns, 1429, "Bravo-Firemaw", Ids(6, 10), 0.9, 0.9, 5)
        Death(ns, 9001, 2)
        local areas = ns.Hotspots:Areas(1429)
        T.eq(#areas, 2, "still two areas")
        local newest = areas[1].x == 0.9 and areas[1] or areas[2]
        T.eq(newest.d, 1, "the death in a cave without a known place counts in the newest area")
        T.noErrors()
    end)

    T.case("ping: our side rides along as +ids, older clients see only the enemies", function()
        local P = H.Boot({ client = "forever" }).Protocol
        local record = P.EncodeHotspot(1429, H.serverTime, 0.4, 0.6, { "E0000001", "E0000002" }, nil, nil,
            { "A0000001", "A0000002" })
        local _, _, _, _, ids, _, _, allies = P.DecodeHotspot(record)
        T.eq(#ids, 2, "enemies")
        T.eq(#allies, 2, "our side")
        T.eq(allies[1], "A0000001", "the sender first")
        -- What a 0.3 client reads from the id list: plain ids only
        local field = record:match("^[^;]*;[^;]*;[^;]*;[^;]*;([^;]*)")
        local old = 0
        for id in field:gmatch("[^,]+") do if id:match("^%w+$") then old = old + 1 end end
        T.eq(old, 2, "an older client counts only the enemies")
        T.eq(select(8, P.DecodeHotspot(P.EncodeHotspot(1429, H.serverTime, 0.4, 0.6, { "E0000001" }))), nil,
            "no allies from an older ping")
        -- A full ping drops allies to stay short enough
        local enemies = {}
        for i = 1, 3 do enemies[i] = { name = "Longername Number" .. i, class = "ROGUE", level = 60 } end
        local long = P.EncodeHotspot(1429, H.serverTime, 0.4, 0.6, Ids(1, 12), enemies, 5, Ids(13, 24), { a = 40, e = 40 })
        T.ok(#long <= P.PING_BUDGET, "fits: " .. #long)
        T.eq(select(9, P.DecodeHotspot(long)).e, 40, "the counts fit too")
    end)

    T.case("ping: how many of each side the sender counted rides along; older clients skip it", function()
        local P = H.Boot({ client = "forever" }).Protocol
        local record = P.EncodeHotspot(1429, H.serverTime, 0.4, 0.6, Ids(1, 12), nil, nil, { "A0000001" }, { a = 16, e = 18 })
        local _, _, _, _, ids, _, _, allies, counts = P.DecodeHotspot(record)
        T.eq(#ids, 12, "the enemies named")
        T.eq(#allies, 1, "our side named")
        T.eq(counts.a .. " vs " .. counts.e, "16 vs 18", "the counts")
        local field = record:match("^[^;]*;[^;]*;[^;]*;[^;]*;([^;]*)")
        local old = 0
        for id in field:gmatch("[^,]+") do if id:match("^%w+$") then old = old + 1 end end
        T.eq(old, 12, "an older client counts only the enemies")
        local big = select(9, P.DecodeHotspot(P.EncodeHotspot(1429, H.serverTime, 0.4, 0.6, Ids(1, 1), nil, nil, nil, { a = 500, e = 3 })))
        T.eq(big.a, P.MAX_PING_COUNT, "at most MAX_PING_COUNT")
        T.eq(select(9, P.DecodeHotspot(P.EncodeHotspot(1429, H.serverTime, 0.4, 0.6, Ids(1, 1)))), nil, "none from an older ping")
    end)

    T.case("a 3 vs 2 fight shows 3 vs 2: allies count, passers-by and old enemies do not", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        local function Unit(i, faction, inCombat)
            H.units["nameplate" .. i] = { name = "Unit" .. i, realm = "Reaper", level = 30, class = "WARRIOR",
                race = faction == "Horde" and "Orc" or "Human", faction = faction, isPlayer = true,
                guid = string.format("Player-4613-0000000%d", i), inCombat = inCombat }
        end
        Unit(1, "Horde", true)      -- the two we fight
        Unit(2, "Horde", true)
        Unit(3, "Horde", false)     -- an enemy riding past
        Unit(4, "Alliance", true)   -- our side, without HeadHunter
        Unit(5, "Alliance", true)
        Unit(6, "Alliance", false)  -- our side, not fighting
        H.units.nameplate1target = H.units.player
        H.units.nameplate2target = H.units.nameplate4
        H.units.nameplate5target = H.units.nameplate2
        ns.Fights:Prove()
        H.Advance(5) -- tick
        -- Another HeadHunter fought two other enemies here 4 minutes ago
        Ping(ns, 1429, "Other Hunter", { "OLD00001", "OLD00002" }, 240)
        local _, _, a, e = ns.Hotspots:Heat(1429)
        T.eq(a, 4, "5 min: us, our two allies and the other HeadHunter")
        T.eq(e, 4, "5 min: every enemy fighting in the zone")
        local nowA, nowE = ns.Hotspots:Now(1429)
        T.eq(nowA, 3, "now: 3 of us")
        T.eq(nowE, 2, "now: 2 of them")
        T.noErrors()
    end)

    T.case("enemies attacking us count when the combat flag is hidden, and our group's targets are seen", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        local SECRET = {}
        _G.issecretvalue = function(value) return value == SECRET end
        local function Player(unit, i, faction, inCombat)
            H.units[unit] = { name = "Unit" .. i, realm = "Reaper", level = 30, class = "WARRIOR",
                race = faction == "Horde" and "Orc" or "Human", faction = faction, isPlayer = true,
                guid = string.format("Player-4613-0000000%d", i), inCombat = inCombat }
        end
        Player("nameplate1", 1, "Horde", SECRET)   -- combat flag hidden, hitting one of us
        Player("nameplate1target", 4, "Alliance", true)
        Player("nameplate2", 2, "Horde", SECRET)   -- combat flag hidden, targeting nobody of ours
        Player("party1", 5, "Alliance", true)      -- a group member close by...
        Player("party1target", 3, "Horde", true)   -- ...fighting an enemy we cannot see
        H.units.party1.inRange = true
        Player("raid7", 6, "Alliance", true)       -- a group member across the zone (HH-143)...
        Player("raid7target", 7, "Horde", true)    -- ...and the enemy they fight there
        H.units.raid7.inRange = false
        local fighting, idle, unknown = ns.Hotspots.ScanFighters()
        T.eq(fighting, 2, "the attacker and the close group member's enemy")
        T.eq(idle, 1, "the one targeting nobody of ours")
        T.eq(unknown, 2, "two hidden combat flags")
        ns.Fights:Prove()
        H.Advance(5) -- tick
        local nowA, nowE = ns.Hotspots:Now(1429)
        T.eq(nowE, 2, "the map shows 2 enemies")
        T.eq(nowA, 2, "us and the close group member, not the far one")
        _G.issecretvalue = nil
        T.noErrors()
    end)

    -- A ping naming our side (the sender among them) and the enemies
    local function PingSides(ns, mapID, sender, enemyIds, allyIds, ago)
        local record = ns.Protocol.EncodeHotspot(mapID, H.serverTime - (ago or 5), 0.4, 0.6, enemyIds, nil, nil, allyIds)
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
    end

    -- Two HeadHunters in Stranglethorn: a ping holds at most 12 of a side, so they share
    -- `enemies` enemies and `allies` of our side between them
    local function BigFight(ns, enemies, allies)
        PingSides(ns, 1434, "Alpha-Firemaw", Ids(1, 8), Ids(101, 108))
        PingSides(ns, 1434, "Bravo-Firemaw", Ids(9, enemies), Ids(109, 100 + allies))
    end

    -- We fight one enemy player who targets us
    local function OneOnOne()
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 30, class = "HUNTER", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF", inCombat = true }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    end

    T.case("a 1 vs 1 is a map mark in its own zone only: no alert, no war", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 1))
        local spots = ns.Hotspots:Active()
        T.eq(#spots, 1, "marked in our zone")
        T.ok(spots[1].small, "as a small fight")
        T.eq(spots[1].level, 0, "below a Skirmish")
        T.eq(spots[1].a .. " vs " .. spots[1].e, "1 vs 1", "1 vs 1")
        T.ok(not H.Printed("Skirmish"), "no chat line")
        T.eq(ns.Wars:Open(1429), nil, "no war")
        Ping(ns, 1436, "Bravo-Firemaw", Ids(2, 2))
        T.eq(#ns.Hotspots:Active(), 1, "not the 1 vs 1 in the zone next door")
        H.playerMap = 1436
        T.eq(#ns.Hotspots:Active(), 1, "only the one where we are now")
        T.eq(ns.Hotspots:Active()[1].zone, 1436, "Westfall's")
        T.noErrors()
    end)

    -- HH-170: we stand at 0.42, 0.65 of Elwynn, its size in yards set per case
    local function NearPopups(ns)
        local list = {}
        for _, p in ipairs(H.popups) do
            if p.which == "HEADHUNTER_HOTSPOT" and p.text:find("Fight nearby", 1, true) then list[#list + 1] = p end
        end
        return list
    end

    T.case("HH-170: a 1 vs 1 near us is a popup with how far and which way, once per 5 minutes", function()
        local ns = H.Boot({ client = "era" })
        H.mapYards[1429] = 1500
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 1), 0.52, 0.65)
        local near = NearPopups(ns)
        T.eq(#near, 1, "a popup")
        T.ok(near[1].text:find("150 yd east", 1, true) ~= nil, "150 yards east: " .. near[1].text)
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 1), 0.52, 0.65)
        T.eq(#NearPopups(ns), 1, "not again while it goes on")
        PingAt(ns, 1429, "Bravo-Firemaw", Ids(5, 5), 0.32, 0.65)
        T.eq(#NearPopups(ns), 1, "another fight near us within 3 minutes (POPUP_GAP)")
        T.ok(H.Printed("150 yd west"), "is its chat line")
        T.noErrors()
    end)

    T.case("HH-170: a fight farther than the setting, in another zone, or with the option off says nothing", function()
        local ns = H.Boot({ client = "era" })
        H.mapYards[1429], H.mapYards[1436] = 3000, 3000
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 1), 0.62, 0.65)
        T.eq(#NearPopups(ns), 0, "600 yards away")
        PingAt(ns, 1436, "Bravo-Firemaw", Ids(2, 2), 0.42, 0.65)
        T.eq(#NearPopups(ns), 0, "the same place on another zone's map")
        ns.Database:SetSetting("alerts.nearYards", 100)
        PingAt(ns, 1429, "Charlie-Firemaw", Ids(3, 3), 0.42, 0.70)
        T.eq(#NearPopups(ns), 0, "150 yards is not near at 100")
        ns.Database:SetSetting("alerts.nearYards", 250)
        ns.Database:SetSetting("alerts.nearFights", false)
        PingAt(ns, 1429, "Delta-Firemaw", Ids(4, 4), 0.39, 0.40)
        PingAt(ns, 1429, "Delta-Firemaw", Ids(4, 4), 0.39, 0.62)
        T.eq(#NearPopups(ns), 0, "turned off")
        H.mapYards[1429] = nil
        ns.Database:SetSetting("alerts.nearFights", true)
        PingAt(ns, 1429, "Echo-Firemaw", Ids(6, 6), 0.20, 0.20)
        T.eq(#NearPopups(ns), 0, "the game does not tell where it is")
        T.noErrors()
    end)

    T.case("HH-170: a Skirmish near us is the popup instead of its chat line; in combat only the chat line", function()
        local ns = H.Boot({ client = "era" })
        H.mapYards[1429] = 3000
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 2), 0.45, 0.65)
        PingAt(ns, 1429, "Bravo-Firemaw", Ids(1, 2), 0.45, 0.65)
        T.eq(#NearPopups(ns), 1, "the popup")
        T.ok(not H.Printed("Skirmish"), "no Skirmish line besides")

        ns = H.Boot({ client = "era" })
        H.mapYards[1429] = 3000
        H.inCombat = true
        PingAt(ns, 1429, "Alpha-Firemaw", Ids(1, 1), 0.45, 0.65)
        T.eq(#NearPopups(ns), 0, "no popup in combat")
        T.ok(H.Printed("Fight nearby"), "its chat line")
        T.noErrors()
    end)

    T.case("HH-170: a fight our group is in never pops up as near, after their last ping, or without HeadHunter", function()
        local ns = H.Boot({ client = "forever" })
        H.mapYards[1429] = 1500
        H.units.party1 = { name = "Moovne Kekw", isPlayer = true, inCombat = true, inRange = false }
        PingAt(ns, 1429, "Moovne Kekw", Ids(1, 1), 0.40, 0.65, 90)
        PingAt(ns, 1429, "Sojo Gataru", Ids(1, 1), 0.40, 0.65)
        T.eq(#NearPopups(ns), 0, "our party's fight 90 s after their last ping, an outsider still fighting")
        T.ok(not H.Printed("Fight nearby"), "no chat line either")

        ns = H.Boot({ client = "forever" })
        H.mapYards[1429] = 1500
        H.units.party2 = { name = "Quiet Tom", isPlayer = true, inCombat = true, inRange = false,
            guid = "Player-4613-0BADF00D" }
        local record = ns.Protocol.EncodeHotspot(1429, H.serverTime - 5, 0.40, 0.65, Ids(2, 2), nil, nil,
            { "Player-4613-0FACADE0", ns.Hotspots.ShortId("Player-4613-0BADF00D") })
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), "Sojo Gataru")
        T.eq(#NearPopups(ns), 0, "our party member without HeadHunter, named in another's ping")

        ns = H.Boot({ client = "forever" })
        H.mapYards[1429] = 1500
        H.units.raid7 = { name = "Moovne Kekw", isPlayer = true, inCombat = true, inRange = false }
        PingAt(ns, 1429, "Moovne Kekw", Ids(3, 3), 0.40, 0.65, 90)
        PingAt(ns, 1429, "Sojo Gataru", Ids(3, 3), 0.40, 0.65)
        T.eq(#NearPopups(ns), 1, "a raid member far away: their fight is news")
        T.noErrors()
    end)

    T.case("our own 1 vs 1 shows 1 vs 1 on our map, also after we die in it", function()
        local ns = H.Boot({ client = "forever" })
        OneOnOne()
        ns.Fights:Prove()
        H.Advance(5)
        T.eq(table.concat({ ns.Hotspots:Now(1429) }, " vs "), "1 vs 1", "while fighting")
        local me = ns.Utils.UnitKey("player")
        H.serverTime = H.serverTime + 10
        local t = H.serverTime - 1
        ns.Reports:Add({ id = me .. ":" .. t, t = t, victim = { key = me, level = 30 },
            killer = { key = "Grim-Reaper", name = "Grim-Reaper", level = 30 },
            assists = {}, mapID = 1429, x = 0.4, y = 0.6, confidence = "sim" }, "sim")
        Settle()
        T.eq(table.concat({ ns.Hotspots:Now(1429) }, " vs "), "1 vs 1", "we count once after our death")
        T.noErrors()
    end)

    T.case("an enemy out of combat who only targets us is no fighter", function()
        local ns = H.Boot({ client = "forever" })
        OneOnOne()
        H.units.nameplate2 = { name = "Gawk", realm = "Reaper", level = 30, class = "MAGE", race = "Troll",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00C0FFEE", inCombat = false }
        H.units.nameplate2target = H.units.player
        local fighting, idle = ns.Hotspots.ScanFighters()
        T.eq(fighting, 1, "the one we fight")
        T.eq(idle, 1, "the onlooker")
        T.noErrors()
    end)

    T.case("a player of our side counts only while fighting an enemy player, not a mob", function()
        local ns = H.Boot({ client = "forever" })
        OneOnOne()
        H.units.nameplate2 = { name = "Quester", realm = "Reaper", level = 30, class = "MAGE", race = "Gnome",
            faction = "Alliance", isPlayer = true, guid = "Player-4613-00D00D00", inCombat = true }
        H.units.nameplate2target = { name = "Boar", level = 10, isPlayer = false, guid = "Creature-0-1-2-3-4-5" }
        ns.Fights:Prove()
        H.Advance(5)
        T.eq(table.concat({ ns.Hotspots:Now(1429) }, " vs "), "1 vs 1", "the quester is not on our side")
        H.units.nameplate2target = H.units.nameplate1
        H.Advance(5)
        T.eq(table.concat({ ns.Hotspots:Now(1429) }, " vs "), "2 vs 1", "until they attack our enemy")
        T.noErrors()
    end)

    T.case("Great War: 15 on each side for 10 minutes, said across the continent", function()
        local ns = H.Boot({ client = "era" })
        ns.Database:SetSetting("alerts.hotspotContinent", "greatwar")
        local function Round() BigFight(ns, 15, 15) end
        Round()
        T.eq(ns.Hotspots:Areas(1434)[1].level, 3, "a Warzone at first")
        T.eq(#H.centerTexts, 0, "a Warzone does not reach Stranglethorn from Elwynn")
        for _ = 1, 2 do
            H.serverTime = H.serverTime + 200
            Round()
        end
        T.eq(ns.Hotspots:Areas(1434)[1].level, 3, "still a Warzone after 6 minutes 40")
        H.serverTime = H.serverTime + 200
        Round()
        T.eq(ns.Hotspots:Areas(1434)[1].level, 4, "a Great War after 10 minutes")
        T.ok(H.centerTexts[#H.centerTexts]:find("Great War", 1, true) ~= nil, "said across the continent")
        T.eq(ns.Hotspots:Level(1434), 4, "the war's peak")
        T.noErrors()
    end)

    T.case("Great War: two big fights coming together keep the older one's 10 minutes", function()
        local ns = H.Boot({ client = "era" })
        local function At(sender, x, enemies, allies, ago)
            local record = ns.Protocol.EncodeHotspot(1434, H.serverTime - (ago or 5), x, 0.2, enemies, nil, nil, allies)
            H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
        end
        local function West()
            At("Alpha-Firemaw", 0.22, Ids(1, 8), Ids(101, 108))
            At("Bravo-Firemaw", 0.22, Ids(9, 15), Ids(109, 115))
        end
        local function East()
            At("Charlie-Firemaw", 0.48, Ids(201, 212), Ids(301, 308))
            At("Delta-Firemaw", 0.48, Ids(213, 224), Ids(309, 316))
        end
        West()
        H.serverTime = H.serverTime + 200
        West()
        H.serverTime = H.serverTime + 200
        West()
        East()
        T.eq(#ns.Hotspots:Areas(1434), 2, "two big fights")
        H.serverTime = H.serverTime + 200
        West()
        East()
        At("Echo-Firemaw", 0.35, Ids(400, 400), {}, 1)
        local areas = ns.Hotspots:Areas(1434)
        T.eq(#areas, 1, "one fight now")
        T.eq(areas[1].level, 4, "a Great War: the west side held 15 vs 15 for 10 minutes")
        T.noErrors()
    end)

    -- One HeadHunter in Stranglethorn who counts 15 vs 15: the ping names 12 enemies and 6 of us
    local function Counted(ns)
        local record = ns.Protocol.EncodeHotspot(1434, H.serverTime - 5, 0.4, 0.6, Ids(1, 15), nil, nil,
            Ids(101, 106), { a = 15, e = 15 })
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), "Alpha-Firemaw")
    end

    T.case("Great War: one HeadHunter counting 15 vs 15 is enough, though a ping names 12", function()
        local ns = H.Boot({ client = "era" })
        Counted(ns)
        local area = ns.Hotspots:Areas(1434)[1]
        T.eq(area.a .. " vs " .. area.e, "15 vs 15", "the counts, not the 6 vs 12 named")
        for _ = 1, 3 do
            H.serverTime = H.serverTime + 200
            Counted(ns)
        end
        T.eq(ns.Hotspots:Areas(1434)[1].level, 4, "a Great War after 10 minutes")
        T.noErrors()
    end)

    T.case("Great War: a quiet gap starts the 10 minutes again", function()
        local ns = H.Boot({ client = "era" })
        Counted(ns)
        H.serverTime = H.serverTime + 100
        Counted(ns)
        T.eq(ns.Hotspots:Areas(1434)[1].level, 3, "15 vs 15 passing through")
        H.serverTime = H.serverTime + 310
        T.eq(#ns.Hotspots:Areas(1434), 0, "gone quiet")
        H.serverTime = H.serverTime + 240
        Counted(ns)
        T.eq(ns.Hotspots:Areas(1434)[1].level, 3, "back in the same place: a Warzone, not a Great War")
        T.noErrors()
    end)

    T.case("Great War: a quiet gap starts the 10 minutes again, also when nothing looked during it", function()
        local ns = H.Boot({ client = "era" })
        Counted(ns)
        H.serverTime = H.serverTime + 100
        Counted(ns)
        H.serverTime = H.serverTime + 550
        Counted(ns)
        T.eq(ns.Hotspots:Areas(1434)[1].level, 3, "back after 9 quiet minutes: a Warzone, not a Great War")
        T.noErrors()
    end)

    T.case("Great War: fewer than 15 on a side starts the 10 minutes again", function()
        local ns = H.Boot({ client = "era" })
        BigFight(ns, 15, 15)
        T.eq(ns.Hotspots:Areas(1434)[1].a, 15, "15 of us")
        H.serverTime = H.serverTime + 301
        BigFight(ns, 15, 14)
        H.serverTime = H.serverTime + 200
        BigFight(ns, 15, 15)
        H.serverTime = H.serverTime + 200
        BigFight(ns, 15, 15)
        T.eq(ns.Hotspots:Areas(1434)[1].level, 3, "10 minutes since the first, but 6 minutes 40 since the drop")
        T.noErrors()
    end)
end

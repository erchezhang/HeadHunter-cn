-- HH-111 names and help in Battle alerts, HH-112 whisper from the Duels list.
-- Made-up players only.

return function(T, H)
    local function Ids(from, to)
        local ids = {}
        for i = from, to do ids[#ids + 1] = string.format("E%07d", i) end
        return ids
    end

    local function Ping(ns, mapID, sender, ids, enemies, layer)
        local record = ns.Protocol.EncodeHotspot(mapID, H.serverTime - 5, 0.4, 0.6, ids, enemies, layer)
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
    end

    local function HotspotPopup()
        for _, p in ipairs(H.popups) do
            if p.which == "HEADHUNTER_HOTSPOT" then return p end
        end
    end

    local function OurLayer(layer)
        H.units.nameplate9 = { name = "Defias Thug", faction = "Horde", isPlayer = false,
            guid = "Creature-0-4613-0-" .. layer .. "-116-0000ABCD" }
    end

    T.case("the ping carries enemy names and our layer; old pings still decode", function()
        local P = H.Boot({ client = "era" }).Protocol
        local record = P.EncodeHotspot(1436, 1790000000, 0.25, 0.75, { "AB12CD34" },
            { { name = "Grimtusk", class = "ROGUE", level = 34 }, { name = "Dusk;Blade", class = "MAGE", level = -1 },
              { name = "Skarn" }, { name = "Fourth" } }, 7)
        local mapID, _, _, _, ids, enemies, layer = P.DecodeHotspot(record)
        T.eq(mapID, 1436, "map")
        T.eq(#ids, 1, "ids")
        T.eq(#enemies, 3, "at most three names")
        T.eq(enemies[1].name, "Grimtusk", "name")
        T.eq(enemies[1].class, "ROGUE", "class")
        T.eq(enemies[1].level, 34, "level")
        T.eq(enemies[2].name, "DuskBlade", "separators taken out")
        T.eq(enemies[2].level, -1, "skull")
        T.eq(enemies[3].level, nil, "unknown level")
        T.eq(layer, 7, "layer")

        local old = P.EncodeHotspot(1436, 1790000000, 0.25, 0.75, { "AB12CD34" })
        local _, _, _, _, oldIds, oldEnemies, oldLayer = P.DecodeHotspot(old)
        T.eq(#oldIds, 1, "an old ping still decodes")
        T.eq(#oldEnemies, 0, "without names")
        T.eq(oldLayer, nil, "and without a layer")
    end)

    T.case("the Battle popup and chat line name the enemies", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1436, "Alpha-Firemaw", Ids(1, 10), { { name = "Grimtusk", class = "ROGUE", level = 34 } })
        local popup = HotspotPopup()
        T.ok(popup ~= nil, "Battle popup")
        T.ok(popup.text:find("Enemies: Grimtusk (34 Rogue)", 1, true) ~= nil, "names in the popup: " .. popup.text)
        T.ok(H.Printed("Enemies: Grimtusk"), "names in chat")
        T.noErrors()
    end)

    T.case("our own ping sends the names of the enemies we fight", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 60, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF" }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        ns.Fights:Prove()
        H.Advance(5)
        H.Advance(10)
        local ping
        for _, m in ipairs(H.sent) do if m.message:find("^1AP:") then ping = m end end
        T.ok(ping and ping.message:find("Grim Reaper/R/60", 1, true) ~= nil, "name, class and level in the ping")
        T.noErrors()
    end)

    T.case("Help sends a quiet help note, never in chat", function()
        -- Forever: the channel reaches everyone (on Era the note goes to guild and group)
        local ns = H.Boot({ client = "forever" })
        Ping(ns, 1436, "Alpha Hunter", Ids(1, 10))
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        H.Advance(3)
        local note
        for _, m in ipairs(H.sent) do if m.message:find("^1AB:") then note = m end end
        T.ok(note ~= nil, "help note sent as an addon message")
        for _, line in ipairs(H.chatSent) do T.eq(line.chatType, "WHISPER", "only the invite whisper is chat") end
        T.noErrors()
    end)

    T.case("players fighting there see who is coming; others do not", function()
        local ns = H.Boot({ client = "era" })
        local U = ns.Utils
        local function Help(seconds)
            return ns.Protocol.Pack("A", "B", { ns.Protocol.EncodeHelp(1436, H.serverTime + seconds) })
        end
        H.Deliver(Help(0), "Iron-Firemaw")
        T.ok(not H.Printed("is coming to the fight"), "not fighting there: nothing")

        ns.Hotspots:AddFighter(1436, U.CompactName(U.UnitKey("player")), H.serverTime, 0.4, 0.6, {})
        H.Deliver(Help(1), "Iron-Firemaw")
        T.ok(H.Printed("|cffff7fff|Hplayer:Iron|h%[Iron%]|h|r is coming to the fight in Westfall"), "fighting there: told, a click whispers them")
        H.printed = {}
        H.Deliver(Help(2), "Iron-Firemaw")
        T.ok(not H.Printed("is coming to the fight"), "once a minute per helper")
        T.noErrors()
    end)

    T.case("no help note from a player already in our fight or our group", function()
        local ns = H.Boot({ client = "era" })
        local U = ns.Utils
        local function Help(seconds)
            return ns.Protocol.Pack("A", "B", { ns.Protocol.EncodeHelp(1436, H.serverTime + seconds) })
        end
        ns.Hotspots:AddFighter(1436, U.CompactName(U.UnitKey("player")), H.serverTime, 0.4, 0.6, {})
        ns.Hotspots:AddFighter(1436, U.CompactName("Iron-Firemaw"), H.serverTime, 0.4, 0.6, {})
        H.Deliver(Help(0), "Iron-Firemaw")
        T.ok(not H.Printed("is coming to the fight"), "a fighter there")

        H.units.party1 = { name = "Catava", isPlayer = true, inCombat = true, inRange = true }
        H.Deliver(Help(1), "Catava-Firemaw")
        T.ok(not H.Printed("is coming to the fight"), "a group member close to us")

        H.units.party1.inRange = false
        H.Deliver(Help(2), "Catava-Firemaw")
        T.ok(not H.Printed("is coming to the fight"), "a group member far away")

        H.units.party1 = nil
        H.Deliver(Help(3), "Catava-Firemaw")
        T.ok(H.Printed("Catava%]|h|r is coming to the fight"), "the same player out of our group is told")
        T.noErrors()
    end)

    T.case("Help sends no help note while we fight there ourselves", function()
        local ns = H.Boot({ client = "forever" })
        local U = ns.Utils
        Ping(ns, 1436, "Alpha Hunter", Ids(1, 10))
        ns.Hotspots:Help(1436, "Battle")
        H.Advance(3)
        local function Notes()
            local count = 0
            for _, m in ipairs(H.sent) do if m.message:find("^1AB:") then count = count + 1 end end
            return count
        end
        T.eq(Notes(), 1, "a note while away")
        H.sent = {}
        H.Advance(60)
        ns.Hotspots:AddFighter(1436, U.CompactName(U.UnitKey("player")), H.serverTime, 0.4, 0.6, {})
        ns.Hotspots:Help(1436, "Battle")
        H.Advance(3)
        T.eq(Notes(), 0, "no note once we fight there")
        T.noErrors()
    end)

    T.case("a PvP mark says which layers its HeadHunters fight on", function()
        local ns = H.Boot({ client = "era" })
        local function Lines(mapID)
            return table.concat(ns.MapMarkers:PinsFor(mapID)[1].lines, "\n")
        end
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 10))
        T.ok(Lines(1429):find("Layer unknown", 1, true) ~= nil, "nobody said their layer")
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        Ping(ns, 1429, "Bravo-Firemaw", Ids(1, 2), nil, 3)
        T.ok(Lines(1429):find("Layer 3, Layer 9", 1, true) ~= nil, "each layer, lowest first")
        OurLayer(9)
        T.ok(Lines(1429):find("Layer 3, Layer 9 (your layer)", 1, true) ~= nil, "ours marked")
        H.mapRects["1429:1415"] = { 0.4, 0.5, 0.6, 0.7 }
        local rows = {}
        for _, line in ipairs(ns.MapMarkers:PinsFor(1415)[1].lines) do
            if type(line) == "table" then rows[#rows + 1] = line[2] end
        end
        T.ok(rows[1]:find("Layer 3, Layer 9", 1, true) ~= nil, "in the continent's row too: " .. rows[1])
        T.noErrors()
    end)

    T.case("the map asks a HeadHunter who fought in the last 5 minutes; the popup only one fighting now", function()
        local ns = H.Boot({ client = "era" })
        OurLayer(7)
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        H.serverTime = H.serverTime + 180
        local lines = table.concat(ns.MapMarkers:PinsFor(1429)[1].lines, "\n")
        T.ok(lines:find("Click: whisper", 1, true) ~= nil, "the mark still offers the whisper after 3 minutes")
        ns.Hotspots:MapInvite(1429)
        T.eq(H.whispers[1] and H.whispers[1].target, "Alpha", "a whisper opened to them")
        ns.Hotspots:Help(1429, "Battle")
        T.eq(#H.chatSent, 0, "the popup sends none: their fight is over")
        T.noErrors()
    end)

    T.case("in our zone: no whisper to a HeadHunter in sight; the mark says our layer; Forever shows no numbers", function()
        local ns = H.Boot({ client = "forever" })
        local P = ns.Protocol
        local function From(sender, allies, layer)
            local record = P.EncodeHotspot(1429, H.serverTime - 5, 0.4, 0.6, Ids(1, 10), nil, layer, allies)
            H.Deliver(P.Pack("A", "P", { record }), sender)
        end
        From("Alpha Hunter", { "00A1A1A1" }, 4242)
        local function Lines() return table.concat(ns.MapMarkers:PinsFor(1429)[1].lines, "\n") end
        T.ok(Lines():find("Click: whisper", 1, true) ~= nil, "layer unknown: the whisper is offered")
        T.ok(Lines():find("Layer 4242", 1, true) ~= nil, "an older Forever build still shares numbers")
        ns.Layer.isPrivate = true
        T.ok(not Lines():find("Layer", 1, true), "Forever's private numbers: no layer line")
        H.units.nameplate3 = { name = "Alpha", realm = "Hunter", isPlayer = true, faction = "Alliance",
            guid = "Player-4613-00A1A1A1" }
        H.clock = H.clock + 0.02
        T.ok(Lines():find("Your layer", 1, true) ~= nil, "a player of the fight in sight: our layer")
        T.ok(not Lines():find("Click: whisper", 1, true), "and no whisper to the HeadHunter we can see")
        T.ok(Lines():find("Ctrl-click: the way to the fight", 1, true) ~= nil, "the way still")
        T.noErrors()
    end)

    T.case("Help whispers one fighter for an invite only when on another layer", function()
        local ns = H.Boot({ client = "era" })
        OurLayer(7)
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        T.eq(#H.chatSent, 1, "one whisper")
        T.eq(H.chatSent[1].chatType, "WHISPER", "whisper")
        T.eq(H.chatSent[1].target, "Alpha-Firemaw", "to the fighter")
        T.ok(H.chatSent[1].text:find("invite", 1, true) ~= nil, "asks for an invite")

        local ns2 = H.Boot({ client = "era" })
        OurLayer(9)
        Ping(ns2, 1429, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        T.eq(#H.chatSent, 0, "same layer: no whisper")

        local ns3 = H.Boot({ client = "era" })
        OurLayer(7)
        ns3.db.settings.alerts.whisperInvite = false
        Ping(ns3, 1429, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        T.eq(#H.chatSent, 0, "whisper setting off: no whisper")
        T.noErrors()
    end)

    T.case("Help whispers the player's own text from the options page", function()
        local ns = H.Boot({ client = "era" })
        OurLayer(7)
        ns.SettingsPanel.Set(ns.SettingsPanel.Option("whisperText"), "  On my way, inv pls|r  ")
        Ping(ns, 1429, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        _G.StaticPopupDialogs.HEADHUNTER_HOTSPOT.OnAccept()
        T.eq(H.chatSent[1].text, "On my way, inv pls r", "their text, trimmed, without the pipe")
        T.noErrors()
    end)

    T.case("Help asks only a fighter still fighting there, not one whose fight is over", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1417, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        H.serverTime = H.serverTime + 70
        ns.Hotspots:Help(1417, "Battle")
        T.eq(#H.chatSent, 0, "the last ping is over a minute old: nobody asked")
        T.eq(#H.waypoints, 1, "the way is still set")
        Ping(ns, 1417, "Bravo-Firemaw", Ids(11, 12), nil, 4)
        ns.Hotspots:Help(1417, "Battle")
        T.eq(#H.chatSent, 1, "a fighter who pinged just now is asked")
        T.eq(H.chatSent[1].target, "Bravo-Firemaw", "not the one whose fight is over")
        H.serverTime = H.serverTime + 125
        Ping(ns, 1417, "Charlie-Firemaw", Ids(13, 14), nil, 5)
        H.serverTime = H.serverTime - 125
        ns.Hotspots:Help(1417, "Battle")
        T.eq(#H.chatSent, 1, "a ping stamped two minutes ahead of our clock is not a fighter still there")
        T.noErrors()
    end)

    T.case("HH-145: Help asks each fighter once an hour, from any zone, and the map says so", function()
        local ns = H.Boot({ client = "era" })
        Ping(ns, 1417, "Alpha-Firemaw", Ids(1, 10), nil, 9)
        H.chatSent = {}
        ns.Hotspots:Help(1417, "Battle")
        T.eq(#H.chatSent, 1, "from Elwynn Forest: one whisper to the fight in Arathi Highlands")
        T.eq(H.chatSent[1].target, "Alpha-Firemaw", "to the fighter")
        H.playerMap = 1437
        local pin = ns.MapMarkers:PinsFor(1417)[1]
        local text = table.concat(pin.lines, "\n")
        T.ok(text:find("Click: whisper", 1, true) ~= nil, "the map can still open a whisper")
        ns.Hotspots:MapInvite(1417)
        T.eq(#H.chatSent, 1, "from the map: nothing sent")
        T.eq(H.whispers[1].target, "Alpha", "a whisper opened to the fighter, asked or not")
        T.ok(H.whispers[1].text:find("invite", 1, true) ~= nil, "asking for an invite, for the player to send")
        H.waypoints = {}
        ns.Hotspots:Help(1417, "Battle")
        T.eq(#H.chatSent, 1, "no second whisper within the hour")
        T.ok(H.Printed("already asked every HeadHunter there"), "told")
        T.eq(#H.waypoints, 1, "the way is still set")
        Ping(ns, 1417, "Bravo-Firemaw", Ids(11, 12), nil, 4)
        ns.Hotspots:Help(1417, "Battle")
        T.eq(#H.chatSent, 2, "another fighter there can be asked")
        T.eq(H.chatSent[2].target, "Bravo-Firemaw", "the one not asked")
        T.noErrors()
    end)

    T.case("the Duels list whispers players of our own faction", function()
        local ns = H.Boot({ client = "era" })
        local told
        _G.ChatFrame_SendTell = function(name) told = name end
        local function Duel(winner, loser, faction)
            ns.Duels:Add({ winner = winner, loser = loser, t = H.serverTime - 600, faction = faction,
                winnerLevel = 30, loserLevel = 30 }, "local")
        end
        Duel("Ironmaple-Firemaw", "Fernwick-Gehennas", "Alliance")
        Duel("Grimtusk-Firemaw", "Skarn-Firemaw", "Horde")
        H.Advance(1)
        H.Slash("")
        ns.MainWindow:SelectTab("duels")
        local rows = ns.MainWindow.shownRows
        local maple, fern
        for _, row in ipairs(rows) do
            if row.whisper == "Ironmaple-Firemaw" then maple = row end
            if row.whisper == "Fernwick-Gehennas" then fern = row end
        end
        T.ok(maple ~= nil, "our faction: whisper")
        T.ok(fern ~= nil, "another realm too")
        T.ok(maple.tooltip[#maple.tooltip]:find("whisper", 1, true) ~= nil, "the tooltip says so")
        ns.MainWindow:OnRowClick(maple)
        T.eq(told, "Ironmaple", "whisper opened, our realm dropped")
        ns.MainWindow:OnRowClick(fern)
        T.eq(told, "Fernwick-Gehennas", "another realm keeps it")

        ns.MainWindow:SetFaction("Horde")
        for _, row in ipairs(ns.MainWindow.shownRows) do
            T.eq(row.whisper, nil, "the other faction cannot be whispered")
        end
        _G.ChatFrame_SendTell = nil
        T.noErrors()
    end)
end

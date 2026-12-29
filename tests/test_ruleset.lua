-- HH-177: the ruleset from the game rules (Utils.Ruleset), saved for the sync app, the
-- relay's world tag, the website world it picks, one sync channel per ruleset and the
-- messages of players of another realm type. We are Vati Guda of EU server 6951 (RP-PvP,
-- as seen in game 2026-12-04). Made-up players only.

return function(T, H)
    local MY_SERVER = 6951
    local MY_GUID = "Player-" .. MY_SERVER .. "-00000001"
    local RULES = { HardcoreRuleset = 10, RPRuleset = 214, PvPRuleset = 213 }

    -- The game's answers by rule; an answer left nil is not given
    local function GameRules(hardcore, roleplay, pvp)
        _G.Enum.GameRule = RULES
        local answers = { [10] = hardcore, [214] = roleplay, [213] = pvp }
        _G.C_GameRules = { IsGameRuleActive = function(rule) return answers[rule] end }
    end

    local function NoRules()
        _G.C_GameRules = nil
        _G.GetCurrentRegion = nil
    end

    -- H.Boot, with the game rules set once the stubs are installed
    local function Boot(opts, hardcore, roleplay, pvp)
        opts = opts or {}
        opts.client = opts.client or "forever"
        opts.playerGUID = opts.playerGUID or MY_GUID
        H.Install(opts)
        _G.GetCurrentRegion = function() return 3 end
        if hardcore ~= nil or roleplay ~= nil or pvp ~= nil then GameRules(hardcore, roleplay, pvp) end
        local ns = H.Load()
        H.Fire("ADDON_LOADED", "HeadHunter")
        if ns.db then ns.db.settings.testNoLevelWindow = true end
        H.Fire("PLAYER_LOGIN")
        H.Fire("PLAYER_ENTERING_WORLD", true, false)
        return ns
    end

    local function Settle()
        H.Advance(1)
        for _ = 1, 20 do H.Advance(0) end
    end

    T.case("the game rules tell the ruleset in the website's words", function()
        local U = Boot().Utils
        local cases = {
            { true, false, true, "hardcore" }, { false, true, true, "rppvp" }, { false, true, false, "roleplay" },
            { false, false, true, "pvp" }, { false, false, false, "pve" }, { true, nil, nil, "hardcore" },
        }
        for _, c in ipairs(cases) do
            GameRules(c[1], c[2], c[3])
            T.eq(U.Ruleset(), c[4], tostring(c[1]) .. "/" .. tostring(c[2]) .. "/" .. tostring(c[3]))
        end
        GameRules(false, nil, true)
        T.eq(U.Ruleset(), nil, "a rule without an answer: unknown")
        _G.C_GameRules = { IsGameRuleActive = function() error("no rules here") end }
        T.eq(U.Ruleset(), nil, "the game raises: unknown")
        _G.C_GameRules = nil
        T.eq(U.Ruleset(), nil, "no C_GameRules: unknown")
        GameRules(false, true, true)
        _G.Enum.GameRule = nil
        T.eq(U.Ruleset(), nil, "no Enum.GameRule: unknown")
        _G.issecretvalue = function(value) return value == true end
        GameRules(false, true, true)
        T.eq(U.Ruleset(), nil, "a secret answer: unknown")
        _G.issecretvalue = nil
        _G.C_GameRules = nil
        H.realm = "Argent Dawn RP PvP"
        T.eq(U.Ruleset(), "rppvp", "no rules: the realm's name, as a fallback")
        H.realm = "Firemaw"
        T.eq(U.Ruleset(), nil, "a name that says nothing")
        NoRules()
        T.noErrors()
    end)

    T.case("saved with meta.player and on the Forever home, for the sync app", function()
        local ns = Boot({}, false, true, true)
        local root = ns.Database:Root()
        T.eq(root.meta.player.ruleset, "rppvp", "meta.player.ruleset")
        T.eq(root.homes["forever|" .. MY_SERVER].ruleset, "rppvp", "the home's ruleset")

        local unknown = Boot({ savedDB = root })
        T.eq(unknown.Database:Root().meta.player.ruleset, nil, "unknown: none with the character")
        T.eq(unknown.Database:Root().homes["forever|" .. MY_SERVER].ruleset, "rppvp", "the home keeps what it knew")
        NoRules()
        T.noErrors()
    end)

    T.case("/hh probe tells the ruleset and each rule's answer", function()
        local ns = Boot({}, false, true, true)
        H.printed = {}
        H.Slash("probe")
        local text = table.concat(ns.Log:Lines(), "\n")
        T.ok(text:find("ruleset: rppvp", 1, true) ~= nil, "the ruleset in the log")
        T.ok(text:find("RPRuleset (214): true", 1, true) ~= nil, "a rule's number and answer")
        T.ok(text:find("HardcoreRuleset (10): false", 1, true) ~= nil, "hardcore's answer")
        T.ok(H.Printed("Realm type from the game rules: rppvp"), "and in chat")
        NoRules()
        T.noErrors()
    end)

    T.case("relay: RP-PvP gets its own world tag; once ours is known, '?' is another world", function()
        local ns = Boot({}, false, true, true)
        local B = ns.Bridge
        T.eq(B.World(), "eu-rppvp", "RP-PvP")
        T.eq(B.SameWorld("eu-rppvp"), true, "the same world")
        T.eq(B.SameWorld("eu-rp"), false, "RP-PvE, or an older version on RP-PvP")
        T.eq(B.SameWorld("eu-?"), false, "a ruleset not known")
        T.eq(B.SameWorld("?-rppvp"), false, "a region not known")

        local rp = Boot({}, false, true, false)
        T.eq(rp.Bridge.World(), "eu-rp", "RP-PvE keeps rp")
        local hc = Boot({}, true, false, true)
        T.eq(hc.Bridge.World(), "eu-hc", "hardcore keeps hc")

        NoRules()
        local unknown = Boot()
        _G.GetCurrentRegion = function() return 3 end
        T.eq(unknown.Bridge.World(), "eu-?", "ours unknown")
        T.eq(unknown.Bridge.SameWorld("eu-pvp"), true, "the wildcard while ours is unknown")
        T.eq(unknown.Bridge.SameWorld("eu-?"), true, "theirs unknown too")
        NoRules()
        T.noErrors()
    end)

    local function Outlaw(name)
        return { name = name, faction = "horde", class = "rogue", race = "undead", sex = 2, level = 34,
            rank = "ganker", kills = 6, badges = {}, wanted_since = H.serverTime - 7200, wanted_until = H.serverTime + 86400,
            last_kill_at = H.serverTime - 3600, last_map_id = 1436, kill_count = 6, coward_kills = 0 }
    end

    local function Character(name, world, t)
        return { name = name, world = world, deaths = {}, duels = {}, catches = {}, bounty = { total = 3, events = {
            { t = t, type = "catch", bounty = 3, total_after = 3, outlaw_name = "Somebody", outlaw_rank = "ganker" },
        } } }
    end

    local function SiteFile(servers)
        local worlds = {}
        for _, ruleset in ipairs({ "pvp", "rppvp" }) do
            worlds["forever|eu|" .. ruleset] = { generated_at = H.serverTime - 60,
                wanted = { Outlaw(ruleset == "pvp" and "Pvp Ganker" or "Rppvp Ganker") }, duels = { alliance = {}, horde = {} } }
        end
        return {
            format_version = 1, generated_at = H.serverTime - 60, forever_servers = servers, worlds = worlds,
            characters = { Character("Vati Guda", "forever|eu|pvp", H.serverTime - 900),
                Character("Vati Guda", "forever|eu|rppvp", H.serverTime - 800) },
        }
    end

    local function Restored(ns)
        local times = {}
        for _, event in ipairs(ns.db.marks.events) do times[#times + 1] = tostring(H.serverTime - event.t) end
        table.sort(times)
        return table.concat(times, ",")
    end

    T.case("website: our ruleset, else our server's realm type, else no world lists", function()
        local listed = Boot({ siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) }, false, true, true)
        Settle()
        T.eq(#listed.Wanted:List(), 1, "one world")
        T.eq(listed.Wanted:List()[1].key, "Rppvp Ganker", "the game's rules win over a website that voted our server pvp")
        T.eq(Restored(listed), "800", "only our ruleset's character")

        NoRules()
        local fallback = Boot({ siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) })
        for _ = 1, 50 do H.Advance(1) end
        T.eq(fallback.Wanted:List()[1].key, "Pvp Ganker", "no answer from the game: the website's list of servers")
        T.eq(Restored(fallback), "900", "only that world's character")
        GameRules(false, true, true)


        local detected = Boot({ siteData = SiteFile({ ["6842"] = "pvp" }) }, false, true, true)
        Settle()
        T.eq(#detected.Wanted:List(), 1, "one world")
        T.eq(detected.Wanted:List()[1].key, "Rppvp Ganker", "not listed: our ruleset's world")
        T.eq(Restored(detected), "800", "only our ruleset's character")

        NoRules()
        local unknown = Boot({ siteData = SiteFile({ ["6842"] = "pvp" }) })
        H.printed = {}
        local function Said()
            local said = 0
            for _, line in ipairs(H.printed) do
                if line:find("Website lists are not available for this realm yet", 1, true) then said = said + 1 end
            end
            return said
        end
        for _ = 1, 20 do H.Advance(1) end
        T.eq(Said(), 0, "not while the game rules may still answer")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(#unknown.Wanted:List(), 0, "no world: no website lists")
        T.eq(Restored(unknown), "", "no character restored")
        T.eq(Said(), 1, "said once the tries ran out")
        H.Fire("HH_HOME_CHANGED", "forever|" .. MY_SERVER)
        for _ = 1, 12 do H.Advance(1) end
        T.eq(unknown.SiteData:TellNoWorld(), false, "once a session")
        NoRules()
        T.noErrors()
    end)

    T.case("the game rules answer late: our ruleset's channel and world then", function()
        local ns = Boot({ siteData = SiteFile({ ["6842"] = "pvp" }) })
        _G.LeaveChannelByName = function(name) H.channels[name] = nil end
        T.eq(ns.Transport.CHANNEL, "HeadHunterSync", "unknown at the first join")
        T.eq(#ns.Wanted:List(), 0, "no world yet")
        GameRules(false, true, true)
        for _ = 1, 40 do H.Advance(1) end
        T.eq(ns.Transport.CHANNEL, "HeadHunterSyncRPPvP", "our ruleset's channel once the rules answer")
        T.eq(H.channels["HeadHunterSync"], nil, "HH-184: the PvP world's channel, joined first, is left")
        T.eq(H.channels["HeadHunterSync2"], nil, "and its backup")
        _G.LeaveChannelByName = nil
        T.ok(ns.Transport.rulesetSettled, "settled")
        T.eq(ns.Wanted:List()[1] and ns.Wanted:List()[1].key, "Rppvp Ganker", "our world's lists")
        T.eq(ns.Database:Root().homes["forever|" .. MY_SERVER].ruleset, "rppvp", "saved on the home")
        T.eq(ns.Database:Root().meta.player.ruleset, nil, "the character's ruleset is saved at logout")
        NoRules()
        T.noErrors()
    end)

    T.case("the rules not answering: the home's saved ruleset picks the world and the channel", function()
        local first = Boot({}, false, true, true)
        local root = first.Database:Root()
        NoRules()
        local ns = Boot({ savedDB = root, siteData = SiteFile({ ["6842"] = "pvp" }) })
        Settle()
        T.eq(ns.Wanted:List()[1] and ns.Wanted:List()[1].key, "Rppvp Ganker", "the kept ruleset's world")
        T.eq(ns.Transport.CHANNEL, "HeadHunterSyncRPPvP", "and its channel")
        NoRules()
        T.noErrors()
    end)

    T.case("Classic Era is untouched: RP-PvP stays rp, no ruleset saved, no 'not available' line", function()
        local ns = Boot({ client = "era", playerGUID = "Player-1-00000001",
            siteData = { format_version = 1, worlds = { ["era|eu|Gehennas"] = { generated_at = H.serverTime - 60 } }, characters = {} } },
            false, true, true)
        T.eq(ns.Bridge.Ruleset(), "rp", "the old tag")
        T.eq(ns.Database:Root().meta.player.ruleset, nil, "nothing saved")
        H.printed = {}
        for _ = 1, 60 do H.Advance(1) end
        T.ok(not H.Printed("Website lists are not available"), "no line")
        T.eq(ns.SiteData:TellNoWorld(), false, "never")
        T.eq(ns.Transport.CHANNEL, "HeadHunterSync", "the same channel")
        NoRules()
        T.noErrors()
    end)

    T.case("website: another world drops only the home's website records, once", function()
        NoRules()
        local first = Boot({ siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) })
        for _ = 1, 50 do H.Advance(1) end
        local root = first.Database:Root()
        local home = root.homes["forever|" .. MY_SERVER]
        T.eq(home.siteWorld, "forever|eu|pvp", "the world kept on the home")
        home.deaths[#home.deaths + 1] = { id = "Vati Guda:" .. (H.serverTime - 50), t = H.serverTime - 50,
            victim = { key = "Vati Guda" }, origin = "local" }
        T.eq(Restored(first), "900", "the PvP world's records")

        local again = Boot({ savedDB = root, siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) })
        for _ = 1, 50 do H.Advance(1) end
        T.eq(Restored(again), "900", "the same world: nothing dropped")

        local moved = Boot({ savedDB = root, siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) }, false, true, true)
        Settle()
        T.eq(Restored(moved), "800", "the game says RP-PvP: the PvP world's records went, the RP-PvP world's came")
        T.eq(root.homes["forever|" .. MY_SERVER].siteWorld, "forever|eu|rppvp", "the new world kept")
        T.eq(#moved.db.deaths, 1, "our own death stays")
        NoRules()
        T.noErrors()
    end)

    T.case("a kept world that is not ours goes with its website records, even with no world for us", function()
        local first = Boot({}, false, true, true)
        local root = first.Database:Root()
        local home = root.homes["forever|" .. MY_SERVER]
        local t = H.serverTime - 300
        local function Duel(winner, origin)
            return { id = winner .. ">Moss Walker:" .. t, winner = winner, loser = "Moss Walker", t = t, faction = "Alliance",
                winnerLevel = 30, loserLevel = 30, origin = origin }
        end
        home.siteWorld = "forever|eu|pvp"
        home.deaths = { { id = "Vati Guda:" .. t, t = t, victim = { key = "Vati Guda" }, origin = "website" },
            { id = "Vati Guda:" .. (t + 1), t = t + 1, victim = { key = "Vati Guda" }, origin = "local" } }
        home.duels = { [Duel("Pvp Brawler", "website").id] = Duel("Pvp Brawler", "website"),
            [Duel("Ash Wren", "peer").id] = Duel("Ash Wren", "peer") }
        home.justice = { a = { id = "a", t = t, origin = "website" }, b = { id = "b", t = t, origin = "local" } }
        home.marks.events = { { t = t, delta = 3, reason = "catch", origin = "website" }, { t = t + 1, delta = 3, reason = "catch" } }
        local pvpOnly = SiteFile({ ["6842"] = "pvp" })
        pvpOnly.worlds["forever|eu|rppvp"] = nil
        pvpOnly.characters = { pvpOnly.characters[1] }

        local ns = Boot({ savedDB = root, siteData = pvpOnly }, false, true, true)
        Settle()
        for _ = 1, 40 do H.Advance(1) end
        T.eq(#ns.Wanted:List(), 0, "no world for us")
        T.eq(home.siteWorld, nil, "the PvP world is no longer kept")
        T.eq(#home.deaths .. " " .. home.deaths[1].origin, "1 local", "our own death stays")
        local duels = {}
        for _, duel in pairs(home.duels) do duels[#duels + 1] = duel.origin end
        T.eq(table.concat(duels, ","), "peer", "the peer duel stays")
        T.ok(home.justice.a == nil and home.justice.b ~= nil, "our catch stays")
        T.eq(#home.marks.events, 1, "our own bounty event stays")

        home.siteWorld = "forever|eu|pvp"
        home.deaths[#home.deaths + 1] = { id = "Vati Guda:" .. (t + 2), t = t + 2, victim = { key = "Vati Guda" }, origin = "website" }
        NoRules()
        local fresh = Boot({ savedDB = root, siteData = pvpOnly, playerGUID = "Player-7777-00000001" })
        Settle()
        local unknownHome = fresh.Database:Root().homes["forever|7777"]
        unknownHome.siteWorld = "forever|eu|pvp"
        unknownHome.deaths = { { id = "Vati Guda:" .. t, t = t, victim = { key = "Vati Guda" }, origin = "website" } }
        T.eq(fresh.SiteData:ForgetOtherWorld(), 0, "our realm type unknown: nothing dropped")
        T.eq(unknownHome.siteWorld, "forever|eu|pvp", "and the kept world stays")
        NoRules()
        T.noErrors()
    end)

    T.case("dropping website records keeps our own, peer and relay ones and a claimed bounty", function()
        local ns = Boot()
        local function R(origin) return { origin = origin, t = H.serverTime - 60 } end
        local home = {
            deaths = { R("website"), R("local") },
            duels = { a = R("website"), b = R("peer"), c = R("relay") },
            justice = { a = R("website"), b = R("local") },
            posters = { open = R("website"), claimed = R("website"), theirs = R("peer") },
            bountyPay = { claimed = { posterId = "claimed", status = "claimed" } },
            marks = { total = 9, events = { R("website"), R(nil) } },
        }
        T.eq(ns.SiteData.DropWebsiteRecords(home), 5, "five website records")
        T.eq(#home.deaths .. " " .. home.deaths[1].origin, "1 local", "our death")
        T.eq(home.duels.a, nil, "the website's duel")
        T.ok(home.duels.b ~= nil and home.duels.c ~= nil, "peer and relayed duels stay")
        T.ok(home.justice.a == nil and home.justice.b ~= nil, "our catch stays")
        T.ok(home.posters.open == nil and home.posters.claimed ~= nil and home.posters.theirs ~= nil, "a claimed bounty stays")
        T.eq(#home.marks.events, 1, "our own bounty event")
        T.eq(home.marks.total, 9, "the total is not touched")
        T.noErrors()
    end)

    -- The game's channel numbers: a join takes the lowest free number, a leave frees it
    local function Channels(start)
        local byNumber = {}
        for number, name in pairs(start) do byNumber[number] = name end
        local function NumberOf(name)
            for number, joined in pairs(byNumber) do
                if joined:lower() == tostring(name):lower() then return number end
            end
            return nil
        end
        local function Join(name)
            if NumberOf(name) then return end
            local number = 1
            while byNumber[number] do number = number + 1 end
            byNumber[number] = name
        end
        _G.JoinChannelByName = Join
        _G.JoinTemporaryChannel = Join
        _G.LeaveChannelByName = function(name)
            local number = NumberOf(name)
            if number then byNumber[number] = nil end
        end
        _G.GetChannelName = function(key)
            if type(key) == "number" then return byNumber[key] and key or 0, byNumber[key] end
            local number = NumberOf(key)
            return number or 0, number and key or nil
        end
        _G.GetChannelList = function()
            local list = {}
            for number = 1, 20 do
                if byNumber[number] then
                    list[#list + 1] = number
                    list[#list + 1] = byNumber[number]
                    list[#list + 1] = false
                end
            end
            return unpack(list)
        end
        return NumberOf
    end

    local function Login(hardcore, roleplay, pvp, siteData)
        H.Install({ client = "forever", playerGUID = MY_GUID, siteData = siteData })
        _G.GetCurrentRegion = function() return 3 end
        if hardcore ~= nil then GameRules(hardcore, roleplay, pvp) end
        local NumberOf = Channels({ [1] = "General - Elwynn Forest", [2] = "HeadHunterSync", [3] = "HeadHunterSyncPvE" })
        local ns = H.Load()
        H.Fire("ADDON_LOADED", "HeadHunter")
        H.Fire("PLAYER_LOGIN")
        H.Fire("PLAYER_ENTERING_WORLD", true, false)
        for _ = 1, 30 do H.Advance(1) end
        _G.GetChannelList = nil
        return ns, NumberOf
    end

    T.case("one sync channel per ruleset; PvP and an unknown ruleset keep HeadHunterSync", function()
        local ns, NumberOf = Login(false, true, true)
        T.eq(ns.Transport.CHANNEL, "HeadHunterSyncRPPvP", "the RP-PvP channel")
        T.eq(ns.Transport.BACKUP_CHANNEL, "HeadHunterSync2RPPvP", "its backup")
        T.ok(NumberOf("HeadHunterSyncRPPvP") ~= nil, "joined")
        T.eq(NumberOf("HeadHunterSync"), nil, "HH-184: the plain channel, the PvP world's, is not joined")
        T.eq(NumberOf("HeadHunterSyncPvE"), nil, "another ruleset's channel is left")
        local filter = H.chatFilters.CHAT_MSG_CHANNEL_NOTICE
        T.eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_LEFT", "", "", "3. HeadHunterSyncPvE", "", "", 0, 3, "HeadHunterSyncPvE"),
            true, "the leave line of the other channel is hidden")
        ns.Transport:Queue(ns.Protocol.TYPES.PING, "hello", ns.Transport.PRIORITY.alert, "ping")
        H.sent = {}
        for _ = 1, 4 do H.Advance(3) end
        local targets = {}
        for _, m in ipairs(H.sent) do
            if m.chatType == "CHANNEL" then targets[#targets + 1] = tostring(m.target) end
        end
        T.eq(table.concat(targets, ","), tostring(NumberOf("HeadHunterSyncRPPvP")), "sent on our own channel only")
        H.Fire("CHANNEL_PASSWORD_REQUEST", "HeadHunterSyncRPPvP")
        T.eq(ns.Transport.CHANNEL, "HeadHunterSync2RPPvP", "a password: our ruleset's backup")

        local T_ = ns.Transport
        local names = {}
        for _, ruleset in ipairs({ "pvp", "pve", "roleplay", "rppvp", "hardcore" }) do
            names[#names + 1] = (T_.ChannelNames(ruleset))
        end
        T.eq(table.concat(names, ","), "HeadHunterSync,HeadHunterSyncPvE,HeadHunterSyncRP,HeadHunterSyncRPPvP,HeadHunterSyncHC",
            "the names")
        T.eq(select(2, T_.ChannelNames("pve")), "HeadHunterSync2PvE", "a backup's name")

        local pvp, pvpNumber = Login(false, false, true)
        T.eq(pvp.Transport.CHANNEL, "HeadHunterSync", "PvP keeps the channel")
        T.eq(pvpNumber("HeadHunterSync"), 2, "and stays in it")

        NoRules()
        local unknown, unknownNumber = Login()
        T.eq(unknown.Transport.CHANNEL, "HeadHunterSync", "unknown: the PvP channel")
        T.ok(unknownNumber("HeadHunterSync") ~= nil, "joined")
        NoRules()
        T.noErrors()
    end)

    local function Message(ns)
        return ns.Protocol.Pack("A", ns.Protocol.TYPES.PRESENCE, { "1.0.9" })[1]
    end

    T.case("on the channel, a player of a server listed with another realm type is not heard", function()
        local site = SiteFile({ [tostring(MY_SERVER)] = "pvp", ["6842"] = "pvp", ["6900"] = "rppvp" })
        local ns = Boot({ siteData = site }, false, true, true)
        Settle()
        local channel = ns.Transport.CHANNEL
        local before = ns.Transport.stats.received
        local function Text(sender, guid)
            H.Fire("CHAT_MSG_CHANNEL", "HH1:" .. Message(ns), sender, "", "5. " .. channel, "", "", 0, 5, channel, 0, 1, guid)
            for _ = 1, 5 do H.Advance(0) end
        end
        T.eq(channel, "HeadHunterSyncRPPvP", "the game rules pick the channel, not the website's vote for our server")
        Text("Grim Tusk", "Player-6842-0000AAAA")
        T.eq(ns.Transport.stats.otherWorld, 1, "a PvP server's player: dropped, as our channel's ruleset says")
        T.eq(ns.Transport.stats.received, before, "nothing taken")
        Text("Moss Walker", "Player-6900-0000BBBB")
        Text("Ash Wren", "Player-7001-0000CCCC")
        T.eq(ns.Transport.stats.received, before + 2, "our realm type's server and one not listed are heard")

        ns.Presence:SetRoster({ kestrelvane = { server = 6842 }, fernhollow = { server = 7001 } })
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", Message(ns), "CHANNEL", "Kestrel Vane")
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", Message(ns), "CHANNEL", "Fern Hollow")
        for _ = 1, 5 do H.Advance(0) end
        T.eq(ns.Transport.stats.otherWorld, 2, "the member list tells the server of an addon message")
        T.eq(ns.Transport.stats.received, before + 3, "an unlisted member is heard")
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", ns.Protocol.Pack("A", ns.Protocol.TYPES.PRESENCE, { "1.0.8" })[1], "WHISPER", "Kestrel Vane")
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", ns.Protocol.Pack("A", ns.Protocol.TYPES.PRESENCE, { "1.0.7" })[1], "PARTY", "Kestrel Vane")
        for _ = 1, 5 do H.Advance(0) end
        T.eq(ns.Transport.stats.otherWorld, 4, "HH-184: a whisper and the group are filtered too")
        T.eq(ns.Transport.stats.received, before + 3, "neither taken")

        H.Fire("CHAT_MSG_CHANNEL", "HH1:" .. Message(ns), "Old Friend", "", "6. HeadHunterSync", "", "", 0, 6,
            "HeadHunterSync", 0, 1, "Player-6900-0000EEEE")
        for _ = 1, 5 do H.Advance(0) end
        T.eq(ns.Transport.stats.received, before + 3, "HH-184: the plain channel is not ours, so not heard at all")

        H.printed = {}
        H.Slash("sync")
        T.ok(H.Printed("4 message%(s%) from players of another realm type dropped"), "counted in /hh sync")
        NoRules()
        T.noErrors()
    end)

    T.case("without our realm type, or without the website's list, every player is heard", function()
        NoRules()
        local ns = Boot({ siteData = SiteFile({ ["6842"] = "pvp" }) })
        Settle()
        local before = ns.Transport.stats.received
        H.Fire("CHAT_MSG_CHANNEL", "HH1:" .. Message(ns), "Grim Tusk", "", "5. HeadHunterSync", "", "", 0, 5,
            "HeadHunterSync", 0, 1, "Player-6842-0000AAAA")
        for _ = 1, 5 do H.Advance(0) end
        T.eq(ns.Transport.stats.otherWorld, 0, "ours unknown: heard")
        T.eq(ns.Transport.stats.received, before + 1, "taken")
        NoRules()
        T.noErrors()
    end)

    T.case("a relayed death or bounty about a player of another realm type is not taken", function()
        local site = SiteFile({ ["6842"] = "pvp", ["6900"] = "rppvp" })
        local ns = Boot({ siteData = site }, false, true, true)
        Settle()
        ns.Presence:SetRoster({ kestrelvane = { server = 6842 }, mosswalker = { server = 6900 } })
        local function Death(victim)
            local t = H.serverTime - 600
            return ns.Protocol.EncodeDeath({ id = victim .. ":" .. t, t = t, victim = { key = victim, level = 30 },
                killer = { key = "Grim Tusk", name = "Grim Tusk", level = 32, class = "ROGUE", race = "Orc" },
                assists = {}, mapID = 1436, x = 0.5, y = 0.5, confidence = "exact" })
        end
        local function Poster(owner)
            local t = H.serverTime - 600
            return ns.Protocol.EncodePoster({ owner = owner, target = "Grim Tusk", reason = 1, gold = 20000,
                ["until"] = t + 86400, t = t })
        end
        local before = ns.Transport.stats.otherWorld

        T.eq(ns.Reports:AddRelayed(Death("Kestrel Vane"), "Ash Wren"), nil, "a PvP player's death: dropped")
        T.ok(ns.Reports:AddRelayed(Death("Moss Walker"), "Ash Wren") ~= nil, "our realm type's player: taken")
        T.ok(ns.Reports:AddRelayed(Death("Fern Hollow"), "Ash Wren") ~= nil, "a player whose server nobody knows: taken")
        T.eq(ns.Bounties:AddRelayedPoster(Poster("Kestrel Vane"), "Ash Wren"), nil, "a PvP player's bounty: dropped")
        T.ok(ns.Bounties:AddRelayedPoster(Poster("Moss Walker"), "Ash Wren") ~= nil, "our realm type's bounty: taken")
        local catch = ns.Protocol.EncodeJustice("guid:Player-6842-0000AAAA", H.serverTime - 300, 1436)
        T.eq(ns.Justice:AddRelayed(catch, "Ash Wren"), nil, "a catch of an outlaw whose GUID names a PvP server: dropped")
        T.eq(ns.Transport.stats.otherWorld, before + 3, "every drop counted")
        NoRules()
        T.noErrors()
    end)
    T.case("on a ruleset other than PvP, only HeadHunters of 1.4.6 or newer pass records on", function()
        local ns = Boot({ siteData = SiteFile({ ["6842"] = "pvp" }) }, false, true, true)
        Settle()
        local faction = ns.Utils.UnitFaction("player")
        ns.Presence:Heard("Old Timer", faction, "1.4.5")
        ns.Presence:Heard("New Friend", faction, "1.4.6")
        ns.Presence:Heard("Next Friend", faction, "1.5.0")
        T.eq(ns.Transport:PasserRefused("Old Timer"), true, "1.4.5 may hold the PvP world's records: refused")
        T.eq(ns.Transport:PasserRefused("Stranger Danger"), true, "a version nobody said: refused")
        T.eq(ns.Transport:PasserRefused("New Friend"), false, "1.4.6: taken")
        T.eq(ns.Transport:PasserRefused("Next Friend"), false, "newer: taken")
        T.eq(ns.Transport.stats.otherWorld, 2, "the refusals counted")

        local pvp = Boot({ siteData = SiteFile({ ["6842"] = "pvp" }) }, false, false, true)
        Settle()
        pvp.Presence:Heard("Old Timer", faction, "1.4.5")
        T.eq(pvp.Transport:PasserRefused("Old Timer"), false, "on PvP nothing leaked in: taken")
        NoRules()
        T.noErrors()
    end)

    T.case("records passed on before 1.4.6 are dropped once on a ruleset other than PvP, ours and claimed bounties stay", function()
        NoRules()
        local first = Boot({ siteData = SiteFile({}) })
        for _ = 1, 50 do H.Advance(1) end
        local root = first.Database:Root()
        local home = root.homes["forever|" .. MY_SERVER]
        local t = H.serverTime - 600
        home.reports = {
            ["Kestrel Vane:" .. t] = { id = "Kestrel Vane:" .. t, t = t, victim = { key = "Kestrel Vane" }, origin = "relay" },
            ["Moss Walker:" .. t] = { id = "Moss Walker:" .. t, t = t, victim = { key = "Moss Walker" }, origin = "peer" },
            ["Vati Guda:" .. t] = { id = "Vati Guda:" .. t, t = t, victim = { key = "Vati Guda" }, origin = "local" },
        }
        home.posters = {
            ["Kestrel Vane:" .. t] = { id = "Kestrel Vane:" .. t, owner = "Kestrel Vane", target = "Grim Tusk", t = t,
                ["until"] = t + 86400, origin = "relay" },
            ["Fern Hollow:" .. t] = { id = "Fern Hollow:" .. t, owner = "Fern Hollow", target = "Grim Tusk", t = t,
                ["until"] = t + 86400, origin = "relay" },
        }
        home.bountyPay = { ["Fern Hollow:" .. t] = { posterId = "Fern Hollow:" .. t, hunter = "Vati Guda", status = "claimed",
            claimedAt = t + 60, t = t + 60 } }

        Boot({ savedDB = root, siteData = SiteFile({ [tostring(MY_SERVER)] = "rppvp" }) }, false, true, true)
        Settle()
        home = root.homes["forever|" .. MY_SERVER]
        T.eq(home.reports["Kestrel Vane:" .. t], nil, "a relayed death: dropped")
        T.eq(home.reports["Moss Walker:" .. t], nil, "a peer death: dropped")
        T.ok(home.reports["Vati Guda:" .. t] ~= nil, "our own death stays")
        T.eq(home.posters["Kestrel Vane:" .. t], nil, "a relayed bounty: dropped")
        T.ok(home.posters["Fern Hollow:" .. t] ~= nil, "a relayed bounty with a claim stays")
        T.eq(home.passedOnChecked, true, "done once on this home")

        home.reports["Ash Wren:" .. t] = { id = "Ash Wren:" .. t, t = t, victim = { key = "Ash Wren" }, origin = "relay" }
        Boot({ savedDB = root, siteData = SiteFile({ [tostring(MY_SERVER)] = "rppvp" }) }, false, true, true)
        Settle()
        T.ok(root.homes["forever|" .. MY_SERVER].reports["Ash Wren:" .. t] ~= nil, "a record taken after the cleanup stays at the next login")
        NoRules()
        T.noErrors()
    end)

    T.case("on PvP the passed-on records stay", function()
        NoRules()
        local first = Boot({ siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) })
        for _ = 1, 50 do H.Advance(1) end
        local root = first.Database:Root()
        local home = root.homes["forever|" .. MY_SERVER]
        local t = H.serverTime - 600
        home.reports = { ["Kestrel Vane:" .. t] = { id = "Kestrel Vane:" .. t, t = t, victim = { key = "Kestrel Vane" }, origin = "relay" } }
        Boot({ savedDB = root, siteData = SiteFile({ [tostring(MY_SERVER)] = "pvp" }) }, false, false, true)
        Settle()
        home = root.homes["forever|" .. MY_SERVER]
        T.ok(home.reports["Kestrel Vane:" .. t] ~= nil, "nothing leaked into PvP: kept")
        T.eq(home.passedOnChecked, nil, "and nothing marked")
        NoRules()
        T.noErrors()
    end)
end

-- HH-082: website data from the HeadHunter_Data addon (Sync/SiteData.lua): world
-- choice, WANTED and Duels merge, and our own records restored at login.
-- Made-up players only.

return function(T, H)
    local function Settle()
        H.Advance(1)
        for _ = 1, 20 do H.Advance(0) end
    end

    local function Outlaw(name, overrides)
        local w = {
            name = name, realm = "Firemaw", faction = "horde", class = "rogue", race = "undead", sex = 2, level = 34,
            rank = "most_wanted", kills = 31, badges = { "coward", "serial_killer" },
            wanted_since = H.serverTime - 7200, wanted_until = H.serverTime + 86400,
            last_kill_at = H.serverTime - 3600, last_map_id = 1436, times_wanted = 2, times_caught = 1,
            kill_count = 40, coward_kills = 12,
        }
        for k, v in pairs(overrides or {}) do w[k] = v end
        return w
    end

    local function Duelist(name, wins, losses)
        return { name = name, realm = "Firemaw", class = "warrior", race = "human", sex = 2,
            wins = wins, losses = losses, duels = wins + losses, net = wins - losses, last_duel_at = H.serverTime - 7200 }
    end

    local function EraData(overrides)
        local data = {
            format_version = 1,
            generated_at = H.serverTime - 600,
            worlds = {
                ["era|eu|Firemaw"] = {
                    generated_at = H.serverTime - 600,
                    wanted = { Outlaw("Duskblade") },
                    duels = { alliance = { Duelist("Ironmaple", 6, 1) }, horde = {} },
                },
                ["era|eu|Gehennas"] = {
                    generated_at = H.serverTime - 600,
                    wanted = { Outlaw("Otherrealm", { realm = "Gehennas" }) },
                    duels = { alliance = {}, horde = {} },
                },
            },
            characters = {},
        }
        for k, v in pairs(overrides or {}) do data[k] = v end
        return data
    end

    T.case("a Skyborne outlaw's crest is the side the website knows, not the enemy's", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].wanted = { Outlaw("Skyhide", { race = "skyborne", faction = "alliance" }) }
        data.worlds["era|eu|Firemaw"].busted = {
            { name = "Skyroam", realm = "Firemaw", class = "druid", race = "skyborne", faction = "alliance",
                caught_at = H.serverTime - 300, glasses = 0 },
        }
        local ns = H.Boot({ client = "era", siteData = data })
        for i = 1, 5 do
            local t = H.serverTime - 3600 + i * 30
            ns.Reports:Add({ id = "Victim" .. i .. "-Firemaw:" .. t, t = t, victim = { key = "Victim" .. i .. "-Firemaw", level = 58 },
                killer = { key = "Skyroam-Firemaw", name = "Skyroam-Firemaw", level = 60, class = "DRUID", race = "Skyborne" },
                assists = {}, mapID = 1436, x = 0.5, y = 0.5, confidence = "exact" }, "peer", "Victim" .. i .. "-Firemaw")
        end
        Settle()
        local M = ns.MainWindow
        T.eq(M.EnemyFaction(), "Horde", "we play Alliance")
        T.eq(M.EntryFaction(ns.Wanted:ByKey("Skyhide-Firemaw")), "Alliance", "the website's side")
        T.eq(M.EntryFaction(ns.Wanted:ByKey("Skyroam-Firemaw")), "Horde", "no side known: the enemy's")
        local skyroam
        for _, row in ipairs(M.Rows("busted")) do
            if row.plain == "Skyroam" then skyroam = row end
        end
        T.ok(skyroam ~= nil, "caught")
        T.ok(skyroam.name:find("UI-PVP-Alliance", 1, true) ~= nil, "the catch's side: " .. skyroam.name)
        T.noErrors()
    end)

    T.case("the website's catches join the Busted list, with their glasses, once each", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].busted = {
            { name = "Duskblade", realm = "Firemaw", class = "rogue", race = "undead", faction = "horde", sex = 3,
                caught_at = H.serverTime - 300, map_id = 1429, glasses = 8,
                hunter = { name = "Brightshield", realm = "Firemaw", class = "paladin", race = "human", faction = "alliance" } },
            { name = "Knowngank", realm = "Firemaw", caught_at = H.serverTime - 600, glasses = 2 },
        }
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        -- Knowngank's catch we know ourselves already, 30 s apart
        ns.Justice:Add({ id = "Knowngank-Firemaw:" .. (H.serverTime - 630), outlaw = "Knowngank-Firemaw",
            t = H.serverTime - 630, hunter = "Brightshield-Firemaw", killer = "Brightshield-Firemaw" }, "peer", "Brightshield-Firemaw")
        local rows = ns.MainWindow.Rows("busted")
        T.eq(#rows, 2, "the website's catch joins ours, the known one once")
        T.eq(rows[1].plain, "Duskblade", "newest first")
        T.eq(rows[1].byPlain, "Brightshield", "who busted them")
        T.ok(rows[1].by:find(ns.Utils.ClassIcon("PALADIN"), 1, true) ~= nil, "their class icon")
        T.eq(rows[1].actions[1].count, 8, "the website's glasses")
        T.eq(rows[1].actions[1].canRaise, true, "we may raise one too")
        T.noErrors()
    end)

    T.case("HH-169: the website says which catches were bounty kills, also of ones we only had relayed", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].busted = {
            { name = "Duskblade", realm = "Firemaw", caught_at = H.serverTime - 300, glasses = 0, bounty_gold = 120000 },
            { name = "Knowngank", realm = "Firemaw", caught_at = H.serverTime - 600, glasses = 0, bounty_gold = 50000 },
            { name = "Grimwanted", realm = "Firemaw", caught_at = H.serverTime - 900, glasses = 0 },
        }
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        local relayed = ns.Justice:Add({ id = "Knowngank-Firemaw:" .. (H.serverTime - 630), outlaw = "Knowngank-Firemaw",
            t = H.serverTime - 630, hunter = "Brightshield-Firemaw", killer = "Brightshield-Firemaw" }, "relay", "Brightshield-Firemaw")
        relayed.vouchers = { a = true, b = true }
        local rows = ns.MainWindow.Rows("busted")
        local byName = {}
        for _, row in ipairs(rows) do byName[row.plain] = row end
        T.ok(byName.Duskblade.name:find("UI-GoldIcon", 1, true) ~= nil, "a website bounty kill: the coin")
        T.ok(table.concat(byName.Duskblade.tooltip, " "):find("12|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t bounty claimed", 1, true) ~= nil, "and its gold")
        T.ok(byName.Knowngank.name:find("UI-GoldIcon", 1, true) ~= nil, "our relayed copy learns it from the website")
        T.eq(relayed.bountyGold, 50000, "kept on our record")
        T.ok(byName.Grimwanted.name:find("Textures\\mark", 1, true) ~= nil, "a WANTED catch keeps the mark")
        T.noErrors()
    end)

    T.case("the Barflies view: the website's ranking with places and titles", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].barflies = {
            { name = "Brightshield", realm = "Firemaw", class = "paladin", race = "human", glasses = 16,
                last_glass_at = H.serverTime - 120, title = "saloon_legend", position = 1 },
            { name = "Tankard", realm = "Firemaw", glasses = 2, last_glass_at = H.serverTime - 3600, title = "barfly", position = 2 },
            { name = "Lawdog", realm = "Firemaw", glasses = 1, last_glass_at = H.serverTime - 60, title = "drunken_master", position = 3 },
        }
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        local rows = ns.MainWindow.Rows("barflies")
        T.eq(#rows, 3, "the website's Barflies")
        T.eq(rows[3].title, "Drunken Master", "a Barfly who also busted a WANTED player")
        T.eq(rows[1].plain, "Brightshield", "most glasses first")
        T.eq(rows[1].title, "Saloon Legend", "the title")
        T.eq(rows[1].glasses, "16", "glasses")
        T.eq(rows[2].position, "2", "place")
        T.eq(#ns.MainWindow.Rows("barflies", nil, nil, nil, "tank"), 1, "search by name")
        T.noErrors()
    end)

    T.case("no website data: nothing changes", function()
        local ns = H.Boot({ client = "era" })
        Settle()
        T.eq(ns.SiteData:GeneratedAt(), nil, "no data")
        T.eq(ns.SiteData:Wanted(), nil, "no WANTED list")
        T.eq(#ns.Wanted:List(), 0, "nobody WANTED")
        T.noErrors()
    end)

    T.case("on the website's WANTED list ourselves: told once at login", function()
        local data = EraData()
        table.insert(data.worlds["era|eu|Firemaw"].wanted, Outlaw("Vati", { faction = "alliance", race = "human",
            rank = "ganker", kills = 5 }))
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        H.Advance(ns.SiteData.SELF_WANTED_DELAY)
        T.ok(H.Printed("You are WANTED.* by the Horde: .*Ganker.*, 5 kills"), "chat line")
        T.eq(H.centerTexts[#H.centerTexts], "You are WANTED!", "center text")

        ns = H.Boot({ client = "era", siteData = EraData() })
        Settle()
        H.Advance(ns.SiteData.SELF_WANTED_DELAY)
        T.ok(not H.Printed("You are WANTED"), "not on the list: nothing")
        T.noErrors()
    end)

    T.case("an unknown format is ignored", function()
        local ns = H.Boot({ client = "era", siteData = { format_version = 99, worlds = {} } })
        Settle()
        T.eq(ns.SiteData:GeneratedAt(), nil, "ignored")
        T.noErrors()
    end)

    T.case("Era takes the world of our realm and maps the website's names", function()
        local ns = H.Boot({ client = "era", siteData = EraData() })
        Settle()
        T.eq(ns.SiteData:GeneratedAt(), H.serverTime - 600, "our world")
        local list = ns.Wanted:List()
        T.eq(#list, 1, "only our realm's outlaw")
        local e = list[1]
        T.eq(e.key, "Duskblade-Firemaw", "player key")
        T.eq(e.rank, "mostwanted", "rank token")
        T.eq(e.class, "ROGUE", "class token")
        T.eq(e.race, "Scourge", "race token")
        T.ok(e.badges.coward and e.badges.serialkiller, "badge tokens")
        T.eq(e.lastKill.t, H.serverTime - 3600, "last kill")
        T.eq(e.cowardKills, 12, "coward kills for the Hall of Shame")
        T.eq(e.source, "website", "marked as website")
        T.noErrors()
    end)

    T.case("the website's bullies join our Hall of Shame, alert and pay +3 when brought down", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].bullies = {
            { name = "Greystomp", realm = "Firemaw", faction = "horde", class = "warrior", race = "orc", level = 40,
                coward_kills = 4, kill_count = 9, last_kill_at = H.serverTime - 86400 },
            { name = "Duskblade", realm = "Firemaw", faction = "horde", class = "rogue", race = "undead", level = 34,
                coward_kills = 20, kill_count = 45, last_kill_at = H.serverTime - 3600 },
            { name = "Broken", realm = "Firemaw", coward_kills = 0 },
        }
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        local grey = ns.Wanted:ByKey("Greystomp-Firemaw")
        T.ok(grey ~= nil and grey.badges.coward, "a bully we never saw")
        T.eq(grey.wanted, false, "not WANTED")
        T.eq(#ns.Wanted:List(), 1, "the WANTED list is unchanged")
        T.eq(ns.Wanted:ByKey("Duskblade-Firemaw").cowardKills, 20, "the higher bully count wins")
        T.eq(ns.Wanted:ByKey("Broken-Firemaw"), nil, "no bully kills: left out")

        local names = {}
        for _, row in ipairs(ns.MainWindow.Rows("bullies")) do names[#names + 1] = row.name .. ":" .. row.coward end
        T.ok(table.concat(names, " "):find("Greystomp.*:4") ~= nil, "in the Bullies tab")

        ns.Sighting:OnEnemySeen({ key = "Greystomp-Firemaw", level = 40, class = "WARRIOR", race = "Orc" }, "target")
        T.ok(H.Printed("BULLY.*Greystomp.*4 kills of lowbies"), "the bully alert")

        H.FireCLEU(H.serverTime, "PARTY_KILL", false, "Player-1-00000001", "Vati", H.FLAGS_FRIENDLY_PLAYER, 0,
            "Player-2-0000BEEF", "Greystomp", H.FLAGS_HOSTILE_PLAYER, 0)
        Settle()
        T.eq(ns.Marks:Total(), 3, "+3 bounty for bringing them down")
        T.noErrors()
    end)

    T.case("HH-160: a website bully whose newest bully kill is over 10 days old is no Bully", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].wanted = {}
        data.worlds["era|eu|Firemaw"].bullies = {
            { name = "Oldgank", realm = "Firemaw", coward_kills = 6, last_coward_kill_at = H.serverTime - 11 * 86400 },
            { name = "Freshgank", realm = "Firemaw", coward_kills = 2, last_coward_kill_at = H.serverTime - 9 * 86400 },
            { name = "Undated", realm = "Firemaw", coward_kills = 1 },
        }
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        T.eq(ns.Wanted:ByKey("Oldgank-Firemaw"), nil, "11 days: left out")
        local fresh = ns.Wanted:ByKey("Freshgank-Firemaw")
        T.ok(fresh ~= nil and fresh.badges.coward, "9 days: a Bully")
        T.eq(fresh.lastCowardKill, H.serverTime - 9 * 86400, "the website's time read")
        T.ok(ns.Wanted:ByKey("Undated-Firemaw").badges.coward, "an older download without the time: kept")

        H.serverTime = H.serverTime + 2 * 86400
        H.Advance(60)
        Settle()
        T.eq(ns.Wanted:ByKey("Freshgank-Firemaw"), nil, "the mark ends as the days pass")
        T.ok(ns.Wanted:ByKey("Undated-Firemaw").badges.coward, "the undated one stays")
        T.noErrors()
    end)

    T.case("a realm name with spaces matches our normalized realm", function()
        H.Install({ client = "era" })
        local data = EraData()
        data.worlds = { ["era|eu|Living Flame"] = data.worlds["era|eu|Firemaw"] }
        data.worlds["era|eu|Living Flame"].wanted = { Outlaw("Duskblade", { realm = "Living Flame" }) }
        local ns = H.Boot({ client = "era", siteData = data })
        H.realm = "LivingFlame"
        ns.SiteData:Load()
        T.eq(ns.SiteData:GeneratedAt(), H.serverTime - 600, "matched without spaces")
        T.ok(ns.SiteData:Wanted()["Duskblade-LivingFlame"], "key without spaces")
        H.realm = "Firemaw"
        T.noErrors()
    end)

    T.case("Forever takes the world of our client and region", function()
        local data = {
            format_version = 1,
            forever_servers = { ["1"] = "pvp" },
            worlds = {
                ["forever|us|pvp"] = { generated_at = H.serverTime - 60, wanted = { Outlaw("Grim Tusk", { realm = nil }) },
                    duels = { alliance = {}, horde = {} } },
                ["era|us|Firemaw"] = { generated_at = H.serverTime - 60, wanted = { Outlaw("Duskblade") } },
            },
            characters = {},
        }
        local ns = H.Boot({ client = "forever", siteData = data })
        Settle()
        local list = ns.Wanted:List()
        T.eq(#list, 1, "the Forever world only")
        T.eq(list[1].key, "Grim Tusk", "Forever key has no realm")
        T.noErrors()
    end)

    local function ForeverData(servers)
        local function Character(name, t)
            return { name = name, deaths = {}, duels = {}, catches = {}, bounty = { total = 3, events = {
                { t = t, type = "catch", bounty = 3, total_after = 3, outlaw_name = "Somebody", outlaw_rank = "ganker" },
            } } }
        end
        local pvpMain, pveAlt = Character("Pvp Main", H.serverTime - 900), Character("Pve Alt", H.serverTime - 800)
        pvpMain.world, pveAlt.world = "forever|us|pvp", "forever|us|pve"
        return {
            format_version = 1,
            forever_servers = servers,
            worlds = {
                ["forever|us|pvp"] = { generated_at = H.serverTime - 60, wanted = { Outlaw("Pvp Ganker", { realm = nil }) },
                    duels = { alliance = {}, horde = {} } },
                ["forever|us|pve"] = { generated_at = H.serverTime - 60, wanted = { Outlaw("Pve Ganker", { realm = nil }) },
                    duels = { alliance = {}, horde = {} } },
            },
            characters = { pvpMain, pveAlt },
        }
    end

    local function RestoredFrom(ns)
        local names = {}
        for _, event in ipairs(ns.db.marks.events) do names[#names + 1] = event.hunter end
        table.sort(names)
        return table.concat(names, ",")
    end

    T.case("forever: our server number picks our realm's lists and only its characters", function()
        local ns = H.Boot({ client = "forever", playerGUID = "Player-4620-00ABCDEF",
            siteData = ForeverData({ ["4619"] = "pvp", ["4620"] = "pve" }) })
        Settle()
        local list = ns.Wanted:List()
        T.eq(#list, 1, "one world only")
        T.eq(list[1].key, "Pve Ganker", "the Normal realm's list")
        T.eq(RestoredFrom(ns), "Pve Alt", "only the Normal realm's character is restored")

        local pvp = H.Boot({ client = "forever", playerGUID = "Player-4619-00ABCDEF",
            siteData = ForeverData({ ["4619"] = "pvp", ["4620"] = "pve" }) })
        Settle()
        T.eq(pvp.Wanted:List()[1].key, "Pvp Ganker", "the PvP realm's list")
        T.eq(RestoredFrom(pvp), "Pvp Main", "only the PvP realm's character")
        T.noErrors()
    end)

    T.case("HH-177: a server the website does not know yet, or an older file, has no world without our ruleset", function()
        local ns = H.Boot({ client = "forever", playerGUID = "Player-4700-00ABCDEF",
            siteData = ForeverData({ ["4619"] = "pvp", ["4620"] = "pve" }) })
        Settle()
        T.eq(#ns.Wanted:List(), 0, "no list of another world")
        T.eq(RestoredFrom(ns), "", "no character of another world")

        local old = H.Boot({ client = "forever", playerGUID = "Player-4620-00ABCDEF", siteData = ForeverData(nil) })
        Settle()
        T.eq(#old.Wanted:List(), 0, "no server list: no list")
        T.noErrors()
    end)

    T.case("an expired website entry, or one we caught since, is not WANTED", function()
        local data = EraData()
        data.worlds["era|eu|Firemaw"].wanted = {
            Outlaw("Duskblade", { wanted_until = H.serverTime - 1 }),
            Outlaw("Stonejaw"),
        }
        local ns = H.Boot({ client = "era", siteData = data })
        ns.Justice:Add({ id = "Stonejaw-Firemaw:" .. (H.serverTime - 60), outlaw = "Stonejaw-Firemaw",
            t = H.serverTime - 60, hunter = "Vati-Firemaw" }, "local")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "expired and caught")
        T.noErrors()
    end)

    T.case("our own sighting of a player beats what reports say: sex, race, class, a newer level", function()
        local ns = H.Boot({ client = "forever" })
        local entries = {
            ["Brisk Arrow"] = { id = "Brisk Arrow", key = "Brisk Arrow", level = 20, sex = 2, race = "NightElf",
                class = "HUNTER", lastKill = { t = 1000 } },
            ["Old Sight"] = { id = "Old Sight", key = "Old Sight", level = 40, sex = 2, lastKill = { t = 5000 } },
            ["Never Seen"] = { id = "Never Seen", key = "Never Seen", level = 25, sex = 2 },
        }
        local seen = {
            ["Brisk Arrow"] = { level = 30, sex = 3, race = "NightElf", class = "HUNTER", lastSeen = 2000 },
            ["Old Sight"] = { level = 35, sex = 3, lastSeen = 4000 },
        }
        ns.Wanted.FromSightings(entries, function(key) return seen[key] end)
        T.eq(entries["Brisk Arrow"].sex, 3, "female, as we saw her")
        T.eq(entries["Brisk Arrow"].level, 30, "seen after her last kill: our level")
        T.eq(entries["Old Sight"].sex, 3, "the sex from our sighting")
        T.eq(entries["Old Sight"].level, 40, "a kill after our sighting: the report's newer level")
        T.eq(entries["Never Seen"].sex, 2, "no sighting: the report")
        T.noErrors()
    end)

    T.case("MergeBullies keeps the higher of our level and the website's", function()
        local ns = H.Boot({ client = "era" })
        local entries = {
            A = { id = "A", level = 45 },
            B = { id = "B", level = 58 },
            C = { id = "C", level = -1, levelMin = 40 },
        }
        local site = {
            A = { id = "A", level = 59 },
            B = { id = "B", level = 50 },
            C = { id = "C", level = 52 },
        }
        ns.Wanted.MergeBullies(entries, site, H.serverTime)
        T.eq(entries.A.level, 59, "the website saw them later: theirs")
        T.eq(entries.B.level, 58, "ours higher: ours")
        T.eq(entries.C.level, 52, "a skull gives way to a known level")
        T.noErrors()
    end)

    T.case("a sighting never lowers a level, and a skull gives way to a known level", function()
        local ns = H.Boot({ client = "era" })
        local entries = {
            Grown = { id = "Grown", key = "Grown", level = 59, lastKill = { t = 1000 } },
            Masked = { id = "Masked", key = "Masked", level = -1, levelMin = 55, lastKill = { t = 1000 } },
            Hidden = { id = "Hidden", key = "Hidden", level = 40, lastKill = { t = 1000 } },
        }
        local seen = {
            Grown = { level = 45, lastSeen = 2000 },
            Masked = { level = 40, levelMin = 55, lastSeen = 2000 },
            Hidden = { level = -1, levelMin = 50, lastSeen = 2000 },
        }
        ns.Wanted.FromSightings(entries, function(key) return seen[key] end)
        T.eq(entries.Grown.level, 59, "the website's higher level kept")
        T.eq(entries.Masked.level, 40, "a known level over a skull")
        T.eq(entries.Masked.levelMin, nil, "a stale skull bound not copied")
        T.eq(entries.Hidden.level, -1, "a skull seen after their last kill")
        T.eq(entries.Hidden.levelMin, 50, "with its bound")
        T.noErrors()
    end)

    T.case("MergeSite keeps whichever side saw the newer kill", function()
        local ns = H.Boot({ client = "era" })
        local now = H.serverTime
        local site = {
            A = { id = "A", wanted = true, rank = "desperado", kills = 22, wantedUntil = now + 100, lastKill = { t = now - 50 } },
            B = { id = "B", wanted = true, rank = "outlaw", kills = 11, wantedUntil = now + 100, lastKill = { t = now - 500 } },
            C = { id = "C", wanted = true, rank = "ganker", kills = 5, wantedUntil = now + 100, lastKill = { t = now - 50 } },
        }
        local entries = {
            A = { id = "A", wanted = true, rank = "ganker", kills = 4, lastKill = { t = now - 100 }, guid = "g-A", killCount = 99 },
            B = { id = "B", wanted = true, rank = "ganker", kills = 6, lastKill = { t = now - 10 } },
            C = { id = "C", wanted = false, lastKill = { t = now - 900 } },
        }
        ns.Wanted.MergeSite(entries, site, {}, now)
        T.eq(entries.A.rank, "desperado", "website newer: theirs")
        T.eq(entries.A.guid, "g-A", "our GUID kept")
        T.eq(entries.A.killCount, 99, "the larger kill count kept")
        T.eq(entries.B.rank, "ganker", "ours newer: ours")
        T.eq(entries.C.wanted, true, "not WANTED here, WANTED on the website")
        T.noErrors()
    end)

    T.case("the Duels list starts from the website and adds newer local duels", function()
        local ns = H.Boot({ client = "era", siteData = EraData() })
        local function Duel(winner, loser, t)
            ns.Duels:Add({ winner = winner, loser = loser, t = t, faction = "Alliance", winnerLevel = 30, loserLevel = 30 }, "local")
        end
        -- The website's last duel of Ironmaple is 2 h ago (Duelist last_duel_at)
        Duel("Ironmaple-Firemaw", "Fernwick-Firemaw", H.serverTime - 80000) -- before it: already counted there
        Duel("Ironmaple-Firemaw", "Fernwick-Firemaw", H.serverTime - 60)    -- after: added
        Settle()
        local maple = ns.HighNoon:Get("Ironmaple-Firemaw")
        T.eq(maple.wins, 6, "the newer duel is on the website's last day: counted at the next download")
        T.eq(maple.losses, 1, "losses from the website")
        T.eq(maple.allWins .. "-" .. maple.allLosses, "7-1", "an older website: all duels from wins and losses")
        T.eq(maple.source, "website", "website record")
        local fern = ns.HighNoon:Get("Fernwick-Firemaw")
        T.eq(fern.losses, 2, "not on the website: all our duels count, one a day")
        T.noErrors()
    end)

    T.case("HH-159: the website's all-duels record plus our newer duels, fled ones too", function()
        local site = EraData()
        local maple = site.worlds["era|eu|Firemaw"].duels.alliance[1]
        maple.all_wins, maple.all_losses = 15, 4
        local ns = H.Boot({ client = "era", siteData = site })
        for i = 1, 3 do
            ns.Duels:Add({ winner = "Ironmaple-Firemaw", loser = "Fernwick-Firemaw", t = H.serverTime - 600 + i * 60,
                faction = "Alliance", winnerLevel = 30, loserLevel = 30 }, "local")
        end
        ns.Duels:Add({ winner = "Ironmaple-Firemaw", loser = "Moss-Firemaw", t = H.serverTime - 60, retreat = true,
            faction = "Alliance", winnerLevel = 30, loserLevel = 30 }, "local")
        Settle()
        local p = ns.HighNoon:Get("Ironmaple-Firemaw")
        T.eq(p.wins .. "-" .. p.losses, "6-1", "counted: the website's last day is not counted twice, the fled duel not")
        T.eq(p.allWins .. "-" .. p.allLosses, "19-4", "all duels: 15 from the website + 4 newer")
        T.noErrors()
    end)

    T.case("a list the website had not rebuilt yet still gets our newer duels", function()
        -- The list is 10 min old, but Ironmaple's last duel on it is 2 h old: the sync
        -- app fetched it before the website counted our upload
        local ns = H.Boot({ client = "era", siteData = EraData() })
        ns.Duels:Add({ winner = "Ironmaple-Firemaw", loser = "Fernwick-Firemaw", t = H.serverTime - 3000,
            faction = "Alliance", winnerLevel = 30, loserLevel = 30 }, "local")
        Settle()
        T.eq(ns.HighNoon:Get("Ironmaple-Firemaw").allWins, 7, "in all duels, although older than the list")
        local list = ns.HighNoon:List("Alliance")
        T.eq(list[1].key, "Ironmaple-Firemaw", "leader")
        T.eq(list[1].topGun, true, "Top Gun")
        T.noErrors()
    end)

    T.case("our own records come back at login, once, marked as website", function()
        local data = EraData({
            characters = {
                {
                    world = "era|eu|Firemaw", name = "Vati",
                    deaths = { {
                        t = H.serverTime - 5000, victim_level = 30, victim_class = "rogue", victim_race = "human",
                        map_id = 1429, x = 0.4, y = 0.6, confidence = "exact", classification = "coward",
                        attackers = {
                            { role = "killer", name = "Duskblade", realm = "Firemaw", class = "rogue", race = "undead", level = 40 },
                            { role = "assist", given_name = "Sneak", guid = "Player-1-0ABC", skull = true },
                        },
                    } },
                    duels = { {
                        t = H.serverTime - 4000,
                        winner = { name = "Vati", realm = "Firemaw", class = "rogue", race = "human" },
                        loser = { name = "Fernwick", realm = "Firemaw", class = "mage", race = "gnome" },
                        winner_level = 30, loser_level = 29, map_id = 1429, faction = "alliance",
                    } },
                    catches = { { t = H.serverTime - 3000, outlaw = { name = "Duskblade", realm = "Firemaw" }, map_id = 1436, bounty_gold = 90000 } },
                    bounty = { total = 12, events = {
                        { t = H.serverTime - 3000, type = "catch", bounty = 12, total_after = 12, outlaw_name = "Duskblade", outlaw_rank = "most_wanted" },
                    } },
                },
                { world = "era|eu|Gehennas", name = "Elsewhere", deaths = { { t = H.serverTime - 100, victim_level = 10,
                    attackers = { { role = "killer", name = "X", realm = "Gehennas" } } } } },
            },
        })
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()

        T.eq(#ns.db.deaths, 1, "our death restored, not the other realm's")
        local death = ns.db.deaths[1]
        T.eq(death.id, "Vati-Firemaw:" .. (H.serverTime - 5000), "the addon's death id")
        T.eq(death.killer.key, "Duskblade-Firemaw", "killer key")
        T.eq(death.killer.race, "Scourge", "killer race token")
        T.eq(death.assists[1].nameIncomplete, true, "given-name-only assist")
        T.eq(death.assists[1].level, -1, "skull")
        T.eq(death.origin, "website", "marked")
        T.eq(ns.Duels:Count(), 1, "duel restored")
        local _, duel = next(ns.db.duels)
        T.eq(duel.faction, "Alliance", "faction token")
        T.eq(duel.origin, "website", "duel marked")
        local catch = ns.Justice:Get("Duskblade-Firemaw:" .. (H.serverTime - 3000))
        T.eq(catch.bountyGold, 90000, "HH-169: the website says it was a bounty kill")
        T.eq(catch.hunted, false, "not WANTED then")
        T.ok(catch and catch.hunter == "Vati-Firemaw", "catch restored with its hunter")
        T.eq(ns.db.marks.total, 12, "our bounty total")
        T.eq(#ns.db.marks.events, 1, "bounty event restored")
        T.eq(ns.db.marks.events[1].rank, "mostwanted", "rank token")

        T.eq(ns.SiteData:Restore(), 0, "a second restore adds nothing")
        T.noErrors()
    end)

    T.case("a Bully or Deadbeat's +3 from the website reads as one, and is the same as our own", function()
        local t = H.serverTime - 3000
        local data = EraData({ characters = { { world = "era|eu|Firemaw", name = "Vati", bounty = { total = 6, events = {
            { t = t, type = "punish", bounty = 3, total_after = 3, outlaw_name = "Brute" },
            { t = t + 60, type = "punish", bounty = 3, total_after = 6, outlaw_name = "Miser" },
        } } } } })
        local ns = H.Boot({ client = "era", siteData = data })
        Settle()
        T.eq(#ns.db.marks.events, 2, "both restored")
        T.eq(ns.Marks.Reason(ns.db.marks.events[1]), "brought down the Bully or Deadbeat Brute", "words, not the key")
        ns.db.marks.events = { { t = t, delta = 3, reason = "bully", outlaw = "Brute", hunter = "Vati-Firemaw" } }
        ns.SiteData:Restore()
        T.eq(#ns.db.marks.events, 2, "our own bully kill is the website's punish: only Miser's added")
        T.eq(ns.db.marks.events[1].reason, "bully", "ours kept, it knows the kind")
        T.noErrors()
    end)

    T.case("HH-175: a website total from before our recount is not taken, a newer one is; old double punish lines go", function()
        local first = H.Boot({ client = "era" })
        local home, me = first.Database:HomeKey(), first.Utils.UnitKey("player")
        local t = H.serverTime - 5000
        local saved = { schemaVersion = 6, homes = { [home] = { marks = { total = 13, owner = first.Utils.CompactName(me), events = {
            { t = t, reason = "join", delta = 1, hunter = me, outlaw = "X" },
            { t = t + 60, reason = "bully", delta = 3, hunter = me, outlaw = "Brute" },
            { t = t + 60, reason = "punish", delta = 3, hunter = me, outlaw = "Brute", origin = "website" },
        } } } } }
        local data = EraData({ characters = { { world = "era|eu|Firemaw", name = "Vati", bounty = { total = 13, events = {} } } } })
        local ns = H.Boot({ client = "era", siteData = data, savedDB = saved })
        Settle()
        T.eq(ns.Marks:Total(), 12.1, "the download from before the recount still counts the join at +1: not taken")
        T.eq(#ns.db.marks.events, 2, "the old punish line next to our bully line is gone")
        data.generated_at = H.serverTime + 60
        ns.SiteData:Restore()
        T.eq(ns.Marks:Total(), 13, "a download made after it is the website's word")
        T.noErrors()
    end)

    T.case("the window says when the website list is from", function()
        local ns = H.Boot({ client = "era", siteData = EraData() })
        Settle()
        H.Slash("")
        ns.MainWindow:SelectTab("wanted")
        local count = _G.HeadHunterMainFrame.count.shownText
        T.ok(count:find("website list from 10 min ago", 1, true), "note on the WANTED tab: " .. count)
        ns.MainWindow:SelectTab("deaths")
        T.ok(not _G.HeadHunterMainFrame.count.shownText:find("website", 1, true), "not on My deaths")
        T.noErrors()
    end)
end

-- M8 High Noon (HH-090..093): duels seen in chat, shared, rated, listed per faction.

return function(T, H)
    -- `n` duels won by `winner` over `loser`, one a UTC day so each counts (HH-159);
    -- `from` moves them from / 1000 days later
    local function Duels(ns, winner, loser, n, faction, from)
        for i = 1, n do
            ns.Duels:Add({ winner = winner, loser = loser, t = H.serverTime - 86400 * (40 - (from or 0) / 1000 - i),
                faction = faction or "Alliance", winnerLevel = 30, loserLevel = 30 }, "local")
        end
    end

    local function Settle()
        H.Advance(1)
        for _ = 1, 5 do H.Advance(0) end
    end

    local function Sent(pattern)
        local found = {}
        for _, m in ipairs(H.sent) do
            if m.message:find(pattern) then found[#found + 1] = m end
        end
        return found
    end

    -------------------------------------------------
    -- HH-090 detection
    -------------------------------------------------

    T.case("client duel strings become patterns, positional ones too", function()
        local ns = H.Boot({ client = "era" })
        local D = ns.Duels
        local winner, loser, retreat = D.Parse("Gank has defeated Bob in a duel")
        T.eq(winner, "Gank", "winner")
        T.eq(loser, "Bob", "loser")
        T.eq(retreat, false, "knockout")
        winner, loser, retreat = D.Parse("Bob has fled from Gank in a duel")
        T.eq(winner, "Gank", "retreat: winner is the one who stayed")
        T.eq(loser, "Bob", "retreat: loser fled")
        T.eq(retreat, true, "retreat")
        T.eq(D.Parse("Bob has come online."), nil, "not a duel")
        T.eq(D.Parse(nil), nil, "no message")

        local pattern, order = D.Pattern("%s hat %s im Duell besiegt.")
        T.eq(order[1], 1, "plain %s: in order")
        T.eq(order[2], 2, "plain %s: in order")
        local a, b = ("Gank hat Bob im Duell besiegt."):match(pattern)
        T.eq(a .. ">" .. b, "Gank>Bob", "special characters escaped")
        T.noErrors()
    end)

    T.case("a duel in chat is stored once, even when a second witness sees it", function()
        local ns = H.Boot({ client = "era" })
        H.units.target = { name = "Bob", level = 32, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Bob in a duel")
        T.eq(ns.Duels:Count(), 1, "stored")
        local _, duel = next(ns.db.duels)
        T.eq(duel.winner, "Vati-Firemaw", "winner key")
        T.eq(duel.loser, "Bob-Firemaw", "loser key")
        T.eq(duel.faction, "Alliance", "faction")
        T.eq(duel.winnerClass, "ROGUE", "winner class from the player unit")
        T.eq(duel.loserRace, "Gnome", "loser race from the target")
        T.eq(duel.mapID, 1429, "zone")

        H.Advance(20)
        H.serverTime = H.serverTime + 20
        H.Deliver(ns.Protocol.Pack("A", "U", { ns.Protocol.EncodeDuel({ winner = "Vati-Firemaw",
            loser = "Bob-Firemaw", t = H.serverTime, mapID = 1429, faction = "Alliance", winnerLevel = 30, loserLevel = 32 }) }), "Witness-Firemaw")
        T.eq(ns.Duels:Count(), 1, "the same pair within a minute is one duel")
        T.noErrors()
    end)

    T.case("a seen duel is shared; nothing is shared for chat that is not a duel", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        H.units.target = { name = "Gank", level = 31, class = "ROGUE", race = "Dwarf", faction = "Alliance", isPlayer = true }
        H.units.mouseover = { name = "Bob", level = 29, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Bob has come online.")
        H.Fire("CHAT_MSG_SYSTEM", "Bob has fled from Gank in a duel")
        for _ = 1, 30 do H.Advance(1) end
        local sent = Sent("^1AU:")
        T.eq(#sent, 1, "one duel record")
        T.ok(sent[1].message:find("Gank%-Firemaw;Bob%-Firemaw") ~= nil, "winner;loser")
        local _, duel = next(ns.db.duels)
        T.eq(duel.retreat, true, "retreat kept")
        T.noErrors()
    end)

    T.case("a witness stays quiet when another witness shared the duel first", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        H.units.target = { name = "Gank", level = 31, class = "ROGUE", race = "Dwarf", faction = "Alliance", isPlayer = true }
        H.units.mouseover = { name = "Bob", level = 29, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Gank has defeated Bob in a duel")
        H.Deliver(ns.Protocol.Pack("A", "U", { ns.Protocol.EncodeDuel({ winner = "Gank-Firemaw", loser = "Bob-Firemaw",
            t = H.serverTime, mapID = 1429, faction = "Alliance", winnerLevel = 31, loserLevel = 29 }) }), "Witness-Firemaw")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(#Sent("^1AU:"), 0, "not shared twice")
        T.eq(ns.Duels:Count(), 1, "stored once")
        T.noErrors()
    end)

    T.case("our own duel is shared at once, even when a witness shares it too", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        H.units.target = { name = "Bob", level = 30, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Bob in a duel")
        H.Deliver(ns.Protocol.Pack("A", "U", { ns.Protocol.EncodeDuel({ winner = "Vati-Firemaw", loser = "Bob-Firemaw",
            t = H.serverTime, mapID = 1429, faction = "Alliance", winnerLevel = 30, loserLevel = 30 }) }), "Witness-Firemaw")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(#Sent("^1AU:"), 1, "shared: the duelists are the best source")
    end)

    T.case("duelists the enemy cache knows are the other faction", function()
        local ns = H.Boot({ client = "era" })
        ns.EnemyCache:Upsert("Gank-Firemaw", { level = 60, class = "ROGUE" }, "test")
        ns.EnemyCache:Upsert("Orcy-Firemaw", { level = 58, class = "WARRIOR" }, "test")
        H.Fire("CHAT_MSG_SYSTEM", "Gank has defeated Orcy in a duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel.faction, "Horde", "Horde duel")
        T.eq(duel.winnerLevel, 60, "level from the enemy cache")
        T.eq(duel.loserLevel, 58, "level from the enemy cache")
        T.noErrors()
    end)

    T.case("only duels within 5 levels count; lowbie and unknown-level duels are not stored or shared", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        -- The player is 30
        H.units.target = { name = "Lowbie", level = 24, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Lowbie in a duel")
        T.eq(ns.Duels:Count(), 0, "6 levels apart: not counted")
        H.units.target.level = 35
        H.serverTime = H.serverTime + 120
        H.Fire("CHAT_MSG_SYSTEM", "Lowbie has defeated Vati in a duel")
        T.eq(ns.Duels:Count(), 1, "5 levels apart: counted")
        H.units.target = nil
        H.serverTime = H.serverTime + 120
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Stranger in a duel")
        T.eq(ns.Duels:Count(), 1, "unknown level: not counted")
        H.units.target = { name = "Big", level = -1, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Big has defeated Vati in a duel")
        T.eq(ns.Duels:Count(), 1, "skull level: not counted")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(#Sent("^1AU:"), 1, "only the fair duel was shared")
        T.noErrors()
    end)

    T.case("duelists of level 51 to 60 count at any gap, below that 5 levels is the most", function()
        local ns = H.Boot({ client = "era" })
        T.eq(ns.Duels.Fair({ winnerLevel = 51, loserLevel = 60 }), true, "51 beats 60: counted")
        T.eq(ns.Duels.Fair({ winnerLevel = 60, loserLevel = 51 }), true, "60 beats 51: counted")
        T.eq(ns.Duels.Fair({ winnerLevel = 50, loserLevel = 60 }), false, "50 vs 60: not counted")
        T.eq(ns.Duels.Fair({ winnerLevel = 30, loserLevel = 39 }), false, "30 vs 39: not counted")
        T.noErrors()
    end)

    T.case("the opponent's level is remembered from an earlier target", function()
        local ns = H.Boot({ client = "era" })
        H.units.target = { name = "Bob", level = 31, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("PLAYER_TARGET_CHANGED")
        H.units.target = nil
        H.Slash("debug on")
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Bob in a duel")
        T.eq(ns.Duels:Count(), 1, "counted")
        local _, duel = next(ns.db.duels)
        T.eq(duel.loserLevel, 31, "remembered level")
        T.ok(H.Printed("Duel recorded:"), "debug line")
        H.Fire("CHAT_MSG_SYSTEM", "Duel odd wording from somewhere")
        T.ok(H.Printed("Duel message not understood"), "unknown duel text is shown in debug")
        T.noErrors()
    end)

    T.case("a witness finds the other duelist as the target of the one it sees", function()
        local ns = H.Boot({ client = "era" })
        H.units.target = { name = "Tovik", level = 20, class = "WARRIOR", race = "Human", faction = "Alliance", isPlayer = true }
        H.units.targettarget = { name = "Marla", level = 20, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Tovik has defeated Marla in a duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel and duel.loserLevel, 20, "level from the target's target")
        T.eq(duel.loserClass, "MAGE", "class from the target's target")
        T.noErrors()
    end)

    T.case("a witness finds a duelist in the raid", function()
        local ns = H.Boot({ client = "era" })
        H.units.target = { name = "Tovik", level = 20, class = "WARRIOR", race = "Human", faction = "Alliance", isPlayer = true }
        H.units.raid5 = { name = "Marla", level = 21, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Tovik has defeated Marla in a duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel and duel.loserLevel, 21, "level from the raid")
        T.noErrors()
    end)

    T.case("a duel with an unknown level waits until we see that player", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        H.Slash("debug on")
        H.units.target = { name = "Tovik", level = 20, class = "WARRIOR", race = "Human", faction = "Alliance", isPlayer = true }
        local t = H.serverTime
        H.Fire("CHAT_MSG_SYSTEM", "Tovik has defeated Marla in a duel")
        T.eq(ns.Duels:Count(), 0, "not stored yet")
        T.eq(ns.Duels:WaitingCount(), 1, "waiting")
        T.ok(H.Printed("Duel waiting for a level"), "debug line")
        H.units.target = nil
        H.Advance(90 * 60)
        H.serverTime = H.serverTime + 90 * 60
        H.units.mouseover = { name = "Marla", level = 20, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        T.eq(ns.Duels:Count(), 1, "stored when seen")
        T.eq(ns.Duels:WaitingCount(), 0, "no longer waiting")
        local _, duel = next(ns.db.duels)
        T.eq(duel.t, t, "the time of the duel")
        T.eq(duel.winnerLevel, 20, "winner level kept")
        T.eq(duel.loserLevel, 20, "loser level filled")
        T.ok(H.Printed("Duel recorded %(late%)"), "debug line")
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(ns.Duels:Count(), 1, "stored once")
        T.eq(#Sent("^1AU:"), 1, "shared once")
        T.noErrors()
    end)

    T.case("a waiting duel is dropped after 2 hours", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("debug on")
        H.units.target = { name = "Tovik", level = 20, class = "WARRIOR", race = "Human", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Tovik has defeated Marla in a duel")
        H.units.target = nil
        H.Advance(ns.Duels.LEVEL_WAIT + 1)
        H.units.mouseover = { name = "Marla", level = 20, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        T.eq(ns.Duels:Count(), 0, "too late")
        T.eq(ns.Duels:WaitingCount(), 0, "dropped")
        T.ok(H.Printed("Duel not counted %(levels 20 vs nil%)"), "debug line")
        T.noErrors()
    end)

    T.case("at most 50 duels wait; the oldest goes first", function()
        local ns = H.Boot({ client = "era" })
        H.units.target = { name = "Tovik", level = 20, class = "WARRIOR", race = "Human", faction = "Alliance", isPlayer = true }
        for i = 1, ns.Duels.MAX_WAITING + 1 do
            H.Fire("CHAT_MSG_SYSTEM", "Tovik has defeated Stranger" .. string.char(96 + (i % 26) + 1)
                .. string.char(96 + math.floor(i / 26) + 1) .. " in a duel")
        end
        T.eq(ns.Duels:WaitingCount(), ns.Duels.MAX_WAITING, "capped")
        H.units.target = nil
        H.units.mouseover = { name = "Strangerba", level = 20, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        T.eq(ns.Duels:Count(), 0, "the first one was dropped")
        H.units.mouseover = { name = "Strangerca", level = 20, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        T.eq(ns.Duels:Count(), 1, "the second one was kept")
        T.noErrors()
    end)

    T.case("a peer's copy ends the wait; seeing the player later adds nothing", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        H.units.target = { name = "Tovik", level = 20, class = "WARRIOR", race = "Human", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Tovik has defeated Marla in a duel")
        H.Deliver(ns.Protocol.Pack("A", "U", { ns.Protocol.EncodeDuel({ winner = "Tovik-Firemaw", loser = "Marla-Firemaw",
            t = H.serverTime, mapID = 1429, faction = "Alliance", winnerLevel = 20, loserLevel = 20 }) }), "Witness-Firemaw")
        T.eq(ns.Duels:Count(), 1, "the peer's copy")
        T.eq(ns.Duels:WaitingCount(), 0, "no longer waiting")
        H.units.target = nil
        H.units.mouseover = { name = "Marla", level = 20, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(ns.Duels:Count(), 1, "stored once")
        T.eq(#Sent("^1AU:"), 0, "not shared")
        T.noErrors()
    end)

    -- Forever: no result line; our addon judges our own duel
    local function OwnDuel(opts)
        local ns = H.Boot({ client = "forever" })
        H.units.target = { name = "Dampa", realm = "Lee", level = 31, class = "PALADIN", race = "Human",
            faction = "Alliance", isPlayer = true, health = 900 }
        if opts.challenged then H.Fire("DUEL_REQUESTED", "Dampa Lee") end
        for i = 3, 1, -1 do H.Fire("CHAT_MSG_SYSTEM", "Duel starting: " .. i) end
        H.Advance(opts.fight or 20)
        if opts.fled then H.Fire("DUEL_OUTOFBOUNDS") end
        if opts.lowUnit then
            H.units[opts.lowUnit].health = 1
            H.Fire("UNIT_HEALTH", opts.lowUnit)
            H.units[opts.lowUnit].health = 50
        end
        if opts.targetGone then H.units.target = nil end
        H.Fire("DUEL_FINISHED")
        H.Advance(ns.Duels.RESULT_WAIT)
        local _, duel = next(ns.db.duels)
        return ns, duel
    end

    T.case("forever: we knock the opponent to 1 HP: our win", function()
        local ns, duel = OwnDuel({ lowUnit = "target" })
        T.eq(ns.Duels:Count(), 1, "recorded")
        T.eq(duel.winner, ns.Utils.UnitKey("player"), "we won")
        T.eq(duel.loser, ns.Utils.PlayerKey("Dampa Lee"), "opponent from the target")
        T.eq(duel.retreat, nil, "knockout")
        T.eq(duel.loserLevel, 31, "level")
        T.noErrors()
    end)

    T.case("forever: we drop to 1 HP: their win, opponent from the challenge", function()
        local ns, duel = OwnDuel({ challenged = true, lowUnit = "player", targetGone = true })
        T.eq(duel and duel.winner, ns.Utils.PlayerKey("Dampa Lee"), "they won")
        T.eq(duel.loserLevel, 30, "our level")
        T.eq(duel.winnerLevel, 31, "their level remembered from the countdown")
        T.noErrors()
    end)

    T.case("forever: leaving the duel area is our retreat; their unseen fall is our win", function()
        local ns, duel = OwnDuel({ fled = true })
        T.eq(duel.loser, ns.Utils.UnitKey("player"), "we fled")
        T.eq(duel.retreat, true, "retreat")
        ns, duel = OwnDuel({})
        T.eq(duel.winner, ns.Utils.UnitKey("player"), "we stand: our win")
        T.eq(duel.retreat, true, "their health never seen at 1: counted as their retreat")
    end)

    T.case("forever: a duel cancelled in the countdown does not count", function()
        local ns = OwnDuel({ fight = 0 })
        T.eq(ns.Duels:Count(), 0, "cancelled")
        H.Fire("DUEL_FINISHED")
        H.Advance(ns.Duels.RESULT_WAIT)
        T.eq(ns.Duels:Count(), 0, "no duel going on")
        T.noErrors()
    end)

    -- Forever may send no countdown line: a challenge (either way) plus entering combat
    local function SilentDuel(ns, opts)
        H.units.target = { name = "Dampa", realm = "Lee", level = 31, class = "PALADIN", race = "Human",
            faction = "Alliance", isPlayer = true, health = 900 }
        if opts.challenged then
            H.Fire("DUEL_REQUESTED", "Dampa Lee")
            if opts.noTarget then H.units.target = nil end
        else
            _G.StartDuel("target")
        end
        H.Advance(opts.wait or 3)
        if opts.combat ~= false then
            if opts.noTarget then
                -- They show up as our target only once the fight is on
                H.units.target = { name = "Dampa", realm = "Lee", level = 31, class = "PALADIN", race = "Human",
                    faction = "Alliance", isPlayer = true, health = 900 }
            end
            H.Fire("PLAYER_REGEN_DISABLED")
            H.Advance(15)
            H.units.target.health = 1
            H.Fire("UNIT_HEALTH", "target")
            if opts.noTarget then H.units.target = nil end
        end
        H.Fire("DUEL_FINISHED")
        H.Advance(ns.Duels.RESULT_WAIT)
        local _, duel = next(ns.db.duels)
        return duel
    end

    T.case("forever, no countdown line: our challenge plus combat is a duel", function()
        local ns = H.Boot({ client = "forever" })
        local duel = SilentDuel(ns, {})
        T.eq(H.duelsStarted[1], "target", "the challenge still goes out")
        T.eq(ns.Duels:Count(), 1, "recorded")
        T.eq(duel.winner, ns.Utils.UnitKey("player"), "we won")
        T.eq(duel.loser, ns.Utils.PlayerKey("Dampa Lee"), "opponent from the challenge")
        T.eq(duel.retreat, nil, "knockout")
        T.noErrors()
    end)

    T.case("forever, no countdown line: challenged, never targeted, level seen in the fight", function()
        local ns = H.Boot({ client = "forever" })
        local duel = SilentDuel(ns, { challenged = true, noTarget = true })
        T.eq(ns.Duels:Count(), 1, "recorded")
        T.eq(duel.loser, ns.Utils.PlayerKey("Dampa Lee"), "opponent from the request")
        T.eq(duel.loserLevel, 31, "their level, seen during the fight")
        T.noErrors()
    end)

    T.case("forever: a declined challenge, or combat long after it, is no duel", function()
        local ns = H.Boot({ client = "forever" })
        SilentDuel(ns, { combat = false })
        T.eq(ns.Duels:Count(), 0, "declined: no fight")
        H.Fire("DUEL_REQUESTED", "Dampa Lee") -- never answered, no DUEL_FINISHED
        H.Advance(ns.Duels.PENDING + 10)
        H.Fire("PLAYER_REGEN_DISABLED")
        H.Advance(15)
        H.Fire("DUEL_FINISHED")
        H.Advance(ns.Duels.RESULT_WAIT)
        T.eq(ns.Duels:Count(), 0, "a stale challenge does not turn a later fight into a duel")
        T.noErrors()
    end)

    -- In game, 2026-09-24: DUEL_FINISHED, then "Rot has defeated Dampa in a duel" with
    -- given names only; our health never read 1, so the health judgement named us wrongly
    T.case("forever: the result line after DUEL_FINISHED decides, given names matched", function()
        local ns = H.Boot({ client = "forever" })
        H.units.target = { name = "Dampa", realm = "Lee", level = 31, class = "PALADIN", race = "Human",
            faction = "Alliance", isPlayer = true, health = 900 }
        _G.StartDuel("target")
        for i = 3, 1, -1 do H.Fire("CHAT_MSG_SYSTEM", "Duel starting: " .. i) end
        H.Advance(20)
        H.Fire("DUEL_FINISHED")
        T.eq(ns.Duels:Count(), 0, "waits for the result line")
        H.Fire("CHAT_MSG_SYSTEM", "Dampa has defeated Vati in a duel")
        H.Advance(ns.Duels.RESULT_WAIT)
        T.eq(ns.Duels:Count(), 1, "one duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel.winner, ns.Utils.PlayerKey("Dampa Lee"), "they won, as the line says")
        T.eq(duel.loser, ns.Utils.UnitKey("player"), "we lost")
        T.noErrors()
    end)

    T.case("forever: a witness matches given names to a single nearby player", function()
        local ns = H.Boot({ client = "forever" })
        H.units.target = { name = "Dampa", realm = "Lee", level = 31, class = "PALADIN", race = "Human",
            faction = "Alliance", isPlayer = true }
        H.units.mouseover = { name = "Rot", realm = "Ribution", level = 29, class = "WARRIOR", race = "Orc",
            faction = "Horde", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Rot has defeated Dampa in a duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel and duel.winner, ns.Utils.PlayerKey("Rot Ribution"), "winner")
        T.eq(duel.loser, ns.Utils.PlayerKey("Dampa Lee"), "loser")
        H.units.target = nil
        H.serverTime = H.serverTime + 120
        H.Fire("CHAT_MSG_SYSTEM", "Rot has defeated Stranger in a duel")
        T.eq(ns.Duels:Count(), 1, "an unknown given name is not guessed")
        T.noErrors()
    end)

    T.case("a duelist seen earlier keeps class, race and sex when no longer shown", function()
        local ns = H.Boot({ client = "era" })
        H.units.mouseover = { name = "Brisa", level = 31, class = "PRIEST", race = "Dwarf", sex = 3,
            faction = "Alliance", isPlayer = true }
        H.Fire("UPDATE_MOUSEOVER_UNIT")
        H.units.mouseover = nil
        H.units.target = { name = "Someone", level = 12, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Brisa has defeated Vati in a duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel and duel.winnerClass, "PRIEST", "class remembered")
        T.eq(duel.winnerRace, "Dwarf", "race remembered")
        T.eq(duel.winnerSex, 3, "sex remembered")
        T.eq(duel.winnerLevel, 31, "level remembered")
        T.noErrors()
    end)

    T.case("at the countdown the opponent is remembered even when we target someone else", function()
        local ns = H.Boot({ client = "era" })
        H.units.nameplate3 = { name = "Brisa", level = 31, class = "PRIEST", race = "Dwarf", sex = 3,
            faction = "Alliance", isPlayer = true }
        H.units.target = { name = "Someone", level = 12, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        ns.Duels:OnDuelRequested("Brisa")
        for i = 3, 1, -1 do H.Fire("CHAT_MSG_SYSTEM", "Duel starting: " .. i) end
        H.units.nameplate3 = nil
        H.Fire("CHAT_MSG_SYSTEM", "Brisa has defeated Vati in a duel")
        local _, duel = next(ns.db.duels)
        T.eq(duel and duel.winnerRace, "Dwarf", "opponent's race, not the target's")
        T.eq(duel.winnerSex, 3, "opponent's sex")
        T.eq(ns.HighNoon.Compute({ duel })[duel.winner].sex, 3, "High Noon shows the female icon")
        T.noErrors()
    end)

    T.case("era: the result line and our own judgement give one duel", function()
        local ns = H.Boot({ client = "era" })
        H.units.target = { name = "Bob", level = 31, class = "MAGE", race = "Gnome", faction = "Alliance",
            isPlayer = true, health = 900 }
        for i = 3, 1, -1 do H.Fire("CHAT_MSG_SYSTEM", "Duel starting: " .. i) end
        H.Advance(20)
        H.units.target.health = 1
        H.Fire("UNIT_HEALTH", "target")
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Bob in a duel")
        H.Fire("DUEL_FINISHED")
        H.Advance(ns.Duels.RESULT_WAIT)
        T.eq(ns.Duels:Count(), 1, "one duel")
        T.noErrors()
    end)

    T.case("High Noon starts at level 10: lower duels are not counted", function()
        local ns = H.Boot({ client = "era" })
        local D = ns.Duels
        T.ok(not D.Fair({ winnerLevel = 9, loserLevel = 12 }), "a level 9 duelist")
        T.ok(not D.Fair({ winnerLevel = 12, loserLevel = 9 }), "either side")
        T.ok(D.Fair({ winnerLevel = 10, loserLevel = 14 }), "10 and up")
        H.units.player.level = 9
        H.units.target = { name = "Bob", level = 10, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Vati has defeated Bob in a duel")
        T.eq(D:Count(), 0, "not stored")
        T.eq(D:OnRecord(ns.Protocol.EncodeDuel({ winner = "A-Firemaw", loser = "B-Firemaw", t = H.serverTime - 60,
            faction = "Alliance", winnerLevel = 8, loserLevel = 9 }), "X-Firemaw"), nil, "peer record refused")
        T.noErrors()
    end)

    T.case("peer records must be fair too; old unfair duels are pruned", function()
        local ns = H.Boot({ client = "era" })
        local P = ns.Protocol
        local function Record(wLevel, lLevel, loser)
            return P.EncodeDuel({ winner = "Smurf-Firemaw", loser = loser, t = H.serverTime - 60,
                faction = "Alliance", winnerLevel = wLevel, loserLevel = lLevel })
        end
        T.eq(ns.Duels:OnRecord(Record(60, 20, "A-Firemaw"), "X-Firemaw"), nil, "lowbie farm")
        T.eq(ns.Duels:OnRecord(Record(nil, 20, "B-Firemaw"), "X-Firemaw"), nil, "unknown level")
        T.eq(ns.Duels:OnRecord(Record(60, 60, "C-Firemaw"), "X-Firemaw") ~= nil, true, "fair")
        T.eq(P.DecodeDuel("a;b;1;;;A;;;;"), nil, "old format without levels")

        ns.db.duels["Old>Low:1"] = { id = "Old>Low:1", winner = "Old-Firemaw", loser = "Low-Firemaw",
            t = H.serverTime - 60, faction = "Alliance" }
        ns.Duels:Prune()
        T.eq(ns.db.duels["Old>Low:1"], nil, "stored duel without levels pruned")
        T.eq(ns.Duels:Count(), 1, "fair duel kept")
        T.noErrors()
    end)

    -------------------------------------------------
    -- HH-091 records and sync
    -------------------------------------------------

    T.case("duel records from the other faction are accepted, rate limited", function()
        local ns = H.Boot({ client = "era" })
        local P = ns.Protocol
        local function Record(i)
            return P.EncodeDuel({ winner = "Grom-Firemaw", loser = "Thrall" .. i .. "-Firemaw",
                t = H.serverTime - 60, mapID = 1413, faction = "Horde", winnerClass = "WARRIOR", winnerRace = "Orc", winnerLevel = 60, loserLevel = 58 })
        end
        H.Deliver(P.Pack("H", "U", { Record(0) }), "Hordie-Firemaw")
        T.eq(ns.Duels:Count(), 1, "Horde duel accepted")
        local _, duel = next(ns.db.duels)
        T.eq(duel.faction, "Horde", "faction kept")
        T.eq(duel.winnerRace, "Orc", "race kept")

        local female = P.DecodeDuel(P.EncodeDuel({ winner = "A-Firemaw", loser = "B-Firemaw", t = 100,
            winnerRace = "Troll", winnerSex = 3, loserRace = "Orc", loserSex = 2, winnerLevel = 60, loserLevel = 60 }))
        T.eq(female.winnerRace .. female.winnerSex, "Troll3", "female: lower-case race code")
        T.eq(female.loserRace .. female.loserSex, "Orc2", "male")

        for i = 1, ns.Duels.SENDER_LIMIT + 5 do
            H.Deliver(P.Pack("H", "U", { Record(i) }), "Spammer-Firemaw")
        end
        T.eq(ns.Duels:Count(), 1 + ns.Duels.SENDER_LIMIT, "at most SENDER_LIMIT per sender")
        T.eq(ns.Duels:OnRecord(Record(99), "Spammer-Firemaw", "relay") ~= nil, true, "catch-up relays skip the limit")

        T.eq(ns.Duels:OnRecord(P.EncodeDuel({ winner = "A-Firemaw", loser = "B-Firemaw", t = H.serverTime + 3600, winnerLevel = 60, loserLevel = 60,
            faction = "Horde" }), "X-Firemaw"), nil, "from the future")
        T.eq(ns.Duels:OnRecord("garbage", "X-Firemaw"), nil, "malformed")
        T.noErrors()
    end)

    T.case("catch-up passes duels on", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 2)
        local duels = 0
        for _, record in ipairs(ns.CatchUp.Records(H.serverTime - 60 * 86400)) do
            if record:sub(1, 1) == "U" then duels = duels + 1 end
        end
        T.eq(duels, 2, "duel records")
    end)

    -------------------------------------------------
    -- HH-092 rating and ranks
    -------------------------------------------------

    T.case("records: net wins decide the rank, Greenhorn under 5 duels", function()
        local ns = H.Boot({ client = "era" })
        local HN = ns.HighNoon
        local players = HN.Compute({ { winner = "A", loser = "B", t = 1, faction = "Alliance" } })
        T.eq(players.A.net, 1, "winner +1")
        T.eq(players.B.net, -1, "loser -1")
        T.eq(players.A.rank, "greenhorn", "under 5 duels")

        local duels = {}
        for i = 1, 10 do duels[#duels + 1] = { winner = "A", loser = "B", t = i * 86400, faction = "Alliance" } end
        duels[#duels + 1] = { winner = "B", loser = "A", t = 11 * 86400, faction = "Alliance" }
        players = HN.Compute(duels)
        T.eq(players.A.wins .. "-" .. players.A.losses, "10-1", "record")
        T.eq(players.A.net, 9, "net")
        T.eq(players.A.rank, "sharpshooter", "+5 or more")
        T.eq(players.B.rank, "quickdraw", "a losing record")
        T.eq(HN.RankOf({ duels = 40, net = 30 }), "legend", "legend")
        T.eq(HN.RankOf({ duels = 20, net = 15 }), "deadeye", "deadeye")
        T.eq(HN.NetText(3) .. HN.NetText(0) .. HN.NetText(-2), "+30-2", "net text")
    end)

    -- HH-159: duels of one pair on day `day` (UTC), `at` seconds into it
    local function Day(winner, loser, day, at, retreat)
        return { winner = winner, loser = loser, t = day * 86400 + at, faction = "Alliance", retreat = retreat }
    end

    T.case("HH-159: one result per pair a day: 5:2 counts 1-0, all duels 5-2", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local duels = {}
        for i = 1, 5 do duels[#duels + 1] = Day("B", "A", 100, i * 60) end
        for i = 1, 2 do duels[#duels + 1] = Day("A", "B", 100, 1000 + i * 60) end
        local players = HN.Compute(duels)
        T.eq(players.B.wins .. "-" .. players.B.losses, "1-0", "B counted")
        T.eq(players.A.wins .. "-" .. players.A.losses, "0-1", "A counted")
        T.eq(players.B.allWins .. "-" .. players.B.allLosses, "5-2", "B all duels")
        T.eq(players.A.allWins .. "-" .. players.A.allLosses, "2-5", "A all duels")
        T.eq(players.B.duels, 1, "one counted duel")
        T.eq(players.B.net, 1, "net from the counted record")
        T.eq(players.B.lastT, 100 * 86400 + 1120, "the newest duel")
    end)

    T.case("HH-159: a tie in a day counts nothing; the next UTC day counts again", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local duels = {}
        for i = 1, 3 do
            duels[#duels + 1] = Day("A", "B", 100, i * 60)
            duels[#duels + 1] = Day("B", "A", 100, i * 60 + 30)
        end
        local players = HN.Compute(duels)
        T.eq(players.A.wins .. "-" .. players.A.losses, "0-0", "3:3 counts nothing")
        T.eq(players.A.allWins .. "-" .. players.A.allLosses, "3-3", "all duels")
        T.eq(players.A.lastT, 100 * 86400 + 210, "the newest duel, counted or not")
        T.eq(players.A.rank, "greenhorn", "a Greenhorn at 0-0")

        duels[#duels + 1] = Day("A", "B", 100, 86399)
        duels[#duels + 1] = Day("A", "B", 101, 0)
        duels[#duels + 1] = Day("B", "A", 102, 10)
        players = HN.Compute(duels)
        T.eq(players.A.wins .. "-" .. players.A.losses, "2-1", "4:3, then the next two days")
        T.eq(players.B.wins .. "-" .. players.B.losses, "1-2", "the other side")
        T.eq(players.A.allWins .. "-" .. players.A.allLosses, "5-4", "all duels")
    end)

    T.case("HH-159: fled duels count only in all duels", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local players = HN.Compute({
            Day("A", "B", 100, 60, true), Day("A", "B", 100, 120, true), Day("B", "A", 100, 180),
            { winner = "A", loser = "B", t = 101 * 86400, faction = "Alliance", retreat = true, winnerRace = "Orc" },
        })
        T.eq(players.B.wins .. "-" .. players.B.losses, "1-0", "the fled duels do not count against B")
        T.eq(players.A.wins .. "-" .. players.A.losses, "0-1", "nor for A")
        T.eq(players.A.allWins .. "-" .. players.A.allLosses, "3-1", "all duels, fled ones too")
        T.eq(players.A.faction, "Horde", "the newest duel, fled too, tells the race")
        T.eq(players.A.lastT, 101 * 86400, "the newest duel, fled too")
    end)

    T.case("HH-159: a duel against oneself counts in neither record", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local players = HN.Compute({ Day("A", "A", 100, 60), Day("A", "B", 100, 120) })
        T.eq(players.A.wins .. "-" .. players.A.losses, "1-0", "counted")
        T.eq(players.A.allWins .. "-" .. players.A.allLosses, "1-0", "all duels")
    end)

    T.case("HH-159: Merge counts our newer duels on the website's last day in all duels only", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local site = {
            A = { key = "A", faction = "Alliance", wins = 1, losses = 0, duels = 1, allWins = 3, allLosses = 0,
                lastT = 100 * 86400 + 600 },
        }
        local players = HN.Merge(site, { Day("A", "B", 100, 700), Day("A", "B", 100, 800) }, 0)
        T.eq(players.A.wins .. "-" .. players.A.losses, "1-0", "the website's day is not counted twice")
        T.eq(players.A.allWins .. "-" .. players.A.allLosses, "5-0", "all duels")
        players = HN.Merge(site, { Day("A", "B", 100, 700), Day("A", "B", 101, 60) }, 0)
        T.eq(players.A.wins .. "-" .. players.A.losses, "2-0", "the next day counts")
        T.eq(players.A.lastT, 101 * 86400 + 60, "the newest duel")
    end)

    T.case("HH-159: a player with only fled duels is listed, a Greenhorn at 0-0, with all duels", function()
        local ns = H.Boot({ client = "era" })
        ns.Duels:Add({ winner = "Vati-Firemaw", loser = "Bob-Firemaw", t = H.serverTime - 3600, retreat = true,
            faction = "Alliance", winnerLevel = 30, loserLevel = 30 }, "local")
        Settle()
        local HN = ns.HighNoon
        T.eq(#HN:List("Alliance"), 2, "both listed")
        local bob = HN:Get("Bob-Firemaw")
        T.eq(bob.wins .. "-" .. bob.losses .. " " .. bob.net, "0-0 0", "nothing counted")
        T.eq(bob.rank, "greenhorn", "a Greenhorn")
        local rows = ns.MainWindow.Rows("duels", nil, nil, "Alliance", "bob")
        T.eq(rows[1].record, "0-0", "counted record")
        T.eq(rows[1].allRecord, "0-1", "all duels")
        T.ok(table.concat(rows[1].tooltip, "\n"):find("All duels, fled ones too: 0 wins, 1 losses", 1, true) ~= nil,
            "the tooltip tells both")
        H.Slash("duels")
        T.ok(H.Printed("%(0%-0; 1%-0 all duels%)"), "/hh duels: both records")
        T.ok(H.Printed("You: .*0 wins, 0 losses %(1%-0 all duels%)"), "/hh duels: ours")
        T.noErrors()
    end)

    T.case("best first by net, then fewer losses, then more wins; Greenhorns last", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local list = {
            { key = "Grinder", wins = 30, losses = 40, net = -10, duels = 70 },
            { key = "Lucky", wins = 2, losses = 0, net = 2, duels = 2 },
            { key = "Unlucky", wins = 1, losses = 4, net = -3, duels = 5 },
            { key = "Even", wins = 10, losses = 9, net = 1, duels = 19 },
            { key = "Close", wins = 6, losses = 5, net = 1, duels = 11 },
            { key = "Solid", wins = 6, losses = 0, net = 6, duels = 6 },
        }
        table.sort(list, HN.Better)
        local order = {}
        for _, p in ipairs(list) do order[#order + 1] = p.key end
        T.eq(table.concat(order, " "), "Solid Close Even Unlucky Grinder Lucky", "order")
    end)

    T.case("two lists, best first, from the first duel; the #1 with a winning record is the Top Gun", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 6)
        Duels(ns, "Bob-Firemaw", "Cid-Firemaw", 5, "Alliance", 10000)
        Duels(ns, "Grom-Firemaw", "Orcy-Firemaw", 5, "Horde", 20000)
        Duels(ns, "New-Firemaw", "Bob-Firemaw", 1, "Alliance", 30000)
        Settle()
        local HN = ns.HighNoon
        local alliance = HN:List("Alliance")
        T.eq(#alliance, 4, "Alliance: Vati, Bob, Cid and New (one duel is enough)")
        T.eq(alliance[1].key, "Vati-Firemaw", "best first (+6)")
        T.eq(alliance[1].topGun, true, "Top Gun")
        T.eq(alliance[4].key, "New-Firemaw", "a Greenhorn at 1-0 comes after 5+ duels, even losing ones")
        T.eq(alliance[4].position, 4, "position")
        T.eq(#HN:List("Horde"), 2, "Horde list")
        T.eq(HN:List("Horde")[1].key, "Grom-Firemaw", "Horde Top Gun")
        T.ok(HN.Title(HN:Get("Vati-Firemaw")):find("Top Gun", 1, true) ~= nil, "Top Gun title")
        T.ok(HN.Title(HN:Get("Vati-Firemaw")):find("+6", 1, true) ~= nil, "net in the title")
        T.ok(HN.Title(HN:Get("Cid-Firemaw")):find("#" .. HN:Get("Cid-Firemaw").position, 1, true) ~= nil, "title with position")
        T.eq(HN:Get("New-Firemaw").topGun, nil, "only the #1 is the Top Gun")
        T.eq(HN.Title(HN:Get("New-Firemaw")), "|cff9d9d9dGreenhorn|r (1 duels)", "greenhorn title, grey")

        H.Slash("duels")
        T.ok(H.Printed("Duels, Alliance: 4 duelists"), "/hh duels header")
        T.ok(H.Printed("You: .*Top Gun"), "/hh duels: where we stand")
        T.noErrors()
    end)

    T.case("each duelist goes on the list of their own race's faction; the duel's faction when unknown", function()
        local ns = H.Boot({ client = "era" })
        ns.Duels:Add({ winner = "Sniper-Firemaw", loser = "Knight-Firemaw", t = H.serverTime - 3600, faction = "Alliance",
            winnerRace = "Troll", loserRace = "Human", winnerLevel = 30, loserLevel = 30 }, "local")
        ns.Duels:Add({ winner = "Plain-Firemaw", loser = "Nobody-Firemaw", t = H.serverTime - 1800, faction = "Alliance",
            winnerLevel = 30, loserLevel = 30 }, "local")
        Settle()
        local HN = ns.HighNoon
        T.eq(HN:Get("Sniper-Firemaw").faction, "Horde", "a Troll is Horde, whatever the duel said")
        T.eq(HN:Get("Knight-Firemaw").faction, "Alliance", "a Human is Alliance")
        T.eq(HN:Get("Plain-Firemaw").faction, "Alliance", "no race: the duel's faction")
        local horde = {}
        for _, p in ipairs(HN:List("Horde")) do horde[#horde + 1] = p.key end
        T.eq(table.concat(horde, ","), "Sniper-Firemaw", "only the Troll on the Horde list")
        T.noErrors()
    end)

    T.case("the same record: whoever reached it first goes first; every place once", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Tallow-Firemaw", "Quill-Firemaw", 5, "Horde", 20000)
        Duels(ns, "Brisk-Firemaw", "Moss-Firemaw", 5, "Horde")
        Duels(ns, "Kestrel-Firemaw", "Fern-Firemaw", 5, "Horde", 10000)
        Settle()
        local list = ns.HighNoon:List("Horde")
        T.eq(list[1].key .. "," .. list[2].key .. "," .. list[3].key, "Brisk-Firemaw,Kestrel-Firemaw,Tallow-Firemaw",
            "three 5-0: the earliest first")
        T.eq(list[1].position .. list[2].position .. list[3].position .. list[4].position, "1234", "every place once")
        T.eq(list[1].topGun, nil, "the same record at the top: no Top Gun yet")
        T.eq(list[2].topGun, nil, "nor the #2")

        Duels(ns, "Tallow-Firemaw", "Quill-Firemaw", 1, "Horde", 30000)
        ns.HighNoon:Ensure(true)
        Settle()
        list = ns.HighNoon:List("Horde")
        T.eq(list[1].key, "Tallow-Firemaw", "6-0 pulls ahead")
        T.eq(list[1].topGun, true, "the new Top Gun")
        T.eq(list[2].key, "Brisk-Firemaw", "then the earliest 5-0")
        T.noErrors()
    end)

    T.case("a Greenhorn is never Top Gun, even alone at the top", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 2)
        Settle()
        local list = ns.HighNoon:List("Alliance")
        T.eq(list[1].key, "Vati-Firemaw", "2-0 first")
        T.eq(list[1].topGun, nil, "no Top Gun under 5 duels")
        T.noErrors()
    end)

    T.case("no Top Gun under +5: 6-5 leads the list without the title, 10-5 has it", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Dampa-Firemaw", "Rot-Firemaw", 6)
        Duels(ns, "Rot-Firemaw", "Dampa-Firemaw", 5, "Alliance", 10000)
        Duels(ns, "Sean-Firemaw", "Moss-Firemaw", 3, "Alliance", 20000)
        Settle()
        local list = ns.HighNoon:List("Alliance")
        T.eq(list[1].key, "Dampa-Firemaw", "6-5 first")
        T.eq(list[1].topGun, nil, "+1 is no Top Gun")
        T.eq(list[3].key, "Sean-Firemaw", "the 3-0 Greenhorn after both")

        Duels(ns, "Dampa-Firemaw", "Rot-Firemaw", 4, "Alliance", 30000)
        ns.HighNoon:Ensure(true)
        Settle()
        T.eq(ns.HighNoon:List("Alliance")[1].topGun, true, "10-5 is Top Gun")
        T.noErrors()
    end)

    T.case("no Top Gun without a winning record", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 1)
        Duels(ns, "Bob-Firemaw", "Vati-Firemaw", 1, "Alliance", 10000)
        Settle()
        local list = ns.HighNoon:List("Alliance")
        T.eq(list[1].net, 0, "even")
        T.eq(list[1].topGun, nil, "no Top Gun at 1-1")
        T.noErrors()
    end)

    T.case("/hh debug duels 1: no Greenhorn after one duel; off restores 5", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 1)
        Settle()
        T.eq(#ns.HighNoon:List("Alliance"), 2, "listed after one duel")
        T.eq(ns.HighNoon:Get("Bob-Firemaw").rank, "greenhorn", "a Greenhorn")
        H.Slash("debug duels 1")
        T.eq(#ns.HighNoon:List("Alliance"), 2, "listed after one duel")
        T.eq(ns.HighNoon:Get("Bob-Firemaw").rank, "quickdraw", "no Greenhorn")
        T.ok(H.Printed("Greenhorn below 1 duel"), "said so")
        H.Slash("debug duels 9")
        T.ok(H.Printed("Usage: /hh debug duels"), "usage")
        H.Slash("debug duels off")
        T.eq(ns.HighNoon:Get("Bob-Firemaw").rank, "greenhorn", "back to 5")
        T.noErrors()
    end)

    -------------------------------------------------
    -- HH-137 counting on need, as a job
    -------------------------------------------------

    -- The merge before HH-137: every duel once per website player (with HH-159's two records)
    local function OldMerge(HN, site, duels, since)
        local ours = HN.Compute(duels)
        local fresh = {}
        for key, theirs in pairs(site) do
            local cutoff = theirs.lastT or since
            local newer = {}
            for _, duel in ipairs(duels) do
                if (duel.winner == key or duel.loser == key) and (tonumber(duel.t) or 0) > cutoff then
                    newer[#newer + 1] = duel
                end
            end
            fresh[key] = HN.Compute(newer, nil, theirs.lastT and math.floor(theirs.lastT / HN.DAY))[key]
        end
        local players = {}
        for key, theirs in pairs(site) do
            local p = {}
            for k, v in pairs(theirs) do p[k] = v end
            local f = fresh[key]
            if f then
                p.wins, p.losses, p.duels = p.wins + f.wins, p.losses + f.losses, p.duels + f.duels
                p.allWins, p.allLosses = p.allWins + f.allWins, p.allLosses + f.allLosses
                if not p.lastT or f.lastT > p.lastT then
                    p.lastT = f.lastT
                    p.class, p.race, p.sex = f.class or p.class, f.race or p.race, f.sex or p.sex
                end
            end
            p.faction = HN.FactionOf(p)
            p.net = p.wins - p.losses
            p.rank = HN.RankOf(p)
            players[key] = p
        end
        for key, p in pairs(ours) do
            if not players[key] then players[key] = p end
        end
        return players
    end

    -- duelCount duels between playerCount players, and a website record for every second one
    local function BigData(duelCount, playerCount)
        local duels, site = {}, {}
        local races = { "Human", "Orc", "Gnome", "Troll" }
        for i = 1, duelCount do
            local w = "P" .. (i * 7 % playerCount) .. "-Firemaw"
            local l = "P" .. (i * 13 % playerCount + 1) .. "-Firemaw"
            if w ~= l then
                duels[#duels + 1] = { winner = w, loser = l, t = 1000 + i * 60, faction = "Alliance",
                    winnerRace = races[i % 4 + 1], loserClass = "MAGE", retreat = i % 11 == 0 or nil }
            end
        end
        for i = 0, playerCount, 2 do
            site["P" .. i .. "-Firemaw"] = { key = "P" .. i .. "-Firemaw", faction = "Alliance", wins = i % 9,
                losses = i % 5, duels = i % 9 + i % 5, allWins = i % 9 + 2, allLosses = i % 5 + 1,
                lastT = i % 3 == 0 and nil or 1000 + i * 600 }
        end
        return duels, site
    end

    local function Same(a, b)
        local count = 0
        for key, p in pairs(a) do
            local q = b[key]
            if not q then return false, key .. " missing" end
            for _, field in ipairs({ "wins", "losses", "duels", "net", "rank", "faction", "lastT", "class", "race",
                "allWins", "allLosses" }) do
                if p[field] ~= q[field] then return false, key .. "." .. field end
            end
            count = count + 1
        end
        for key in pairs(b) do
            if not a[key] then return false, key .. " extra" end
        end
        return true, count
    end

    T.case("the merge by player gives the same records as before", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local duels, site = BigData(2000, 150)
        local same, detail = Same(HN.Merge(site, duels, 5000), OldMerge(HN, site, duels, 5000))
        T.ok(same, "same records (" .. tostring(detail) .. ")")
        T.ok(type(detail) == "number" and detail > 100, "many players compared")
    end)

    T.case("the merge reads each duel a few times, not once per website player", function()
        local HN = H.Boot({ client = "era" }).HighNoon
        local duels, site = BigData(5000, 1000)
        local reads = 0
        local watched = {}
        for i, duel in ipairs(duels) do
            watched[i] = setmetatable({}, { __index = function(_, field)
                reads = reads + 1
                return duel[field]
            end })
        end
        HN.Merge(site, watched, 5000)
        T.ok(reads < #duels * 30, "linear in the duels: " .. reads .. " reads for " .. #duels .. " duels")
    end)

    T.case("a new duel marks the lists out of date; they are counted when someone needs them", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 5)
        Settle()
        local HN = ns.HighNoon
        T.eq(HN:Get("Vati-Firemaw").wins, 5, "counted after login")
        T.eq(HN:IsStale(), false, "up to date")

        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 1, "Alliance", 10000)
        Settle()
        T.eq(ns.Duels:Count(), 6, "the duel is kept at once")
        T.eq(HN:IsStale(), true, "out of date")
        T.eq(HN:Get("Vati-Firemaw").wins, 5, "nobody needed them: not counted again")

        HN:Ensure(true)
        T.eq(HN:Get("Vati-Firemaw").wins, 5, "the last lists until the count is done")
        Settle()
        T.eq(HN:Get("Vati-Firemaw").wins, 6, "counted")
        T.eq(HN:IsStale(), false, "up to date again")
        T.noErrors()
    end)

    T.case("the Duels tab counts out-of-date lists, and new duels while it is open", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 5)
        Settle()
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 1, "Alliance", 10000)
        Settle()
        local MW = ns.MainWindow
        MW:Toggle()
        MW:SelectTab("duels")
        Settle()
        Settle()
        T.eq(ns.HighNoon:Get("Vati-Firemaw").wins, 6, "opening the tab counts them")
        T.eq(MW.shownRows[1].record, "6-0", "and shows them")

        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 1, "Alliance", 20000)
        for _ = 1, 3 do Settle() end
        T.eq(MW.shownRows[1].record, "7-0", "a duel while the tab is open shows")

        MW:SelectTab("wanted")
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 1, "Alliance", 30000)
        for _ = 1, 3 do Settle() end
        T.eq(ns.HighNoon:Get("Vati-Firemaw").wins, 7, "another tab: not counted")
        T.noErrors()
    end)

    T.case("a tooltip shows the last title and counts out-of-date lists", function()
        local ns = H.Boot({ client = "era", tooltip = "script" })
        Duels(ns, "Bob-Firemaw", "Cid-Firemaw", 5)
        Settle()
        Duels(ns, "Cid-Firemaw", "Bob-Firemaw", 4, "Alliance", 10000)
        Settle()
        H.units.mouseover = { name = "Bob", level = 40, class = "MAGE", race = "Gnome", faction = "Alliance",
            isPlayer = true, guid = "Player-1-0000B0B" }
        H.ShowUnitTooltip("mouseover", 2)
        T.ok(H.tooltipLines[1]:find("Top Gun", 1, true) ~= nil, "the last title at once")
        Settle()
        T.eq(ns.HighNoon:Get("Bob-Firemaw").net, 5, "within a minute of the last count a tooltip waits (HH-167)")
        H.Advance(ns.HighNoon.TOOLTIP_INTERVAL)
        H.ShowUnitTooltip("mouseover", 2)
        Settle()
        T.eq(ns.HighNoon:Get("Bob-Firemaw").net, 1, "counted once the minute passed")
        T.noErrors()
    end)

    T.case("the count runs a few ms a frame and gives the same lists", function()
        local ns = H.Boot({ client = "era" })
        local duels = BigData(3000, 400)
        for _, duel in ipairs(duels) do
            duel.winnerLevel, duel.loserLevel = 30, 30
            duel.t = H.serverTime - 86400 + duel.t
            ns.Duels:Add(duel, "local")
        end
        local HN = ns.HighNoon
        HN:Recompute()
        local expected = {}
        for _, p in ipairs(HN:List("Alliance")) do expected[#expected + 1] = p.key .. p.position end

        local function DueNow()
            for _, timer in ipairs(H.timers) do
                if timer.at <= H.clock then return true end
            end
            return false
        end
        H.profileStep = 0.5
        HN:MarkStale()
        HN:Ensure()
        H.Advance(1)
        local frames = 1
        while DueNow() and frames < 1000 do
            H.Advance(0)
            frames = frames + 1
        end
        H.profileStep = 0
        T.ok(frames > 3, "spread over " .. frames .. " frames")
        local got = {}
        for _, p in ipairs(HN:List("Alliance")) do got[#got + 1] = p.key .. p.position end
        T.eq(table.concat(got, ","), table.concat(expected, ","), "the same lists")
        T.noErrors()
    end)

    -- n Alliance duelists with different records: WinI beat LoseI i % 7 + 1 times, once a day
    local function ManyDuelists(ns, n)
        local start = H.serverTime - 86400 * 30
        for i = 1, n do
            for day = 1, i % 7 + 1 do
                ns.Duels:Add({ winner = "Win" .. i .. "-Firemaw", loser = "Lose" .. i .. "-Firemaw", t = start + day * 86400 + i,
                    faction = "Alliance", winnerRace = "Human", loserRace = "Gnome", winnerLevel = 30, loserLevel = 30 },
                    "local")
            end
        end
    end

    T.case("each list holds its best 300, the same as sorting everyone; the rest have no place", function()
        local ns = H.Boot({ client = "era" })
        ManyDuelists(ns, 800)
        Settle()
        local HN = ns.HighNoon
        local list = HN:List("Alliance")
        T.eq(#list, HN.LIST_SIZE, "300 listed of 1600 duelists")

        local everyone = {}
        for i = 1, 800 do
            everyone[#everyone + 1] = HN:Get("Win" .. i .. "-Firemaw")
            everyone[#everyone + 1] = HN:Get("Lose" .. i .. "-Firemaw")
        end
        table.sort(everyone, HN.Better)
        local same = true
        for i = 1, HN.LIST_SIZE do same = same and everyone[i] == list[i] and list[i].position == i end
        T.ok(same, "the same 300 in the same order, numbered")

        local outside = everyone[HN.LIST_SIZE + 1]
        T.eq(outside.position, nil, "the 301st has no place")
        T.ok(HN.Established(outside), "and is no Greenhorn")
        local title = HN.Title(outside)
        T.ok(title:find("#", 1, true) == nil, "a title without a place: " .. title)
        T.ok(title:find(HN.NetText(outside.net), 1, true) ~= nil, "with the net")
        T.noErrors()
    end)

    T.case("search finds a duelist past the list, without a place", function()
        local ns = H.Boot({ client = "era" })
        ManyDuelists(ns, 800)
        Settle()
        local HN, MW = ns.HighNoon, ns.MainWindow
        local outside
        for i = 1, 800 do
            local p = HN:Get("Lose" .. i .. "-Firemaw")
            if not p.position then outside = p break end
        end
        T.ok(outside ~= nil, "someone past the list")
        local rows = MW.Rows("duels", nil, nil, "Alliance", outside.plain)
        local found
        for _, row in ipairs(rows) do
            if row.plain == outside.plain then found = row end
        end
        T.ok(found ~= nil, "found by name")
        T.eq(found.position, "-", "no place")
        T.eq(found.record, outside.wins .. "-" .. outside.losses, "with the record")
        T.eq(found.allRecord, outside.allWins .. "-" .. outside.allLosses, "and all duels")
        T.eq(#MW.Rows("duels", nil, nil, "Alliance", "o"), HN.LIST_SIZE, "a wide search shows at most 300")
        local best = HN:List("Alliance")[1]
        local listed = MW.Rows("duels", nil, nil, "Alliance", best.plain)
        T.eq(listed[1].plain, best.plain, "a listed one comes first")
        T.eq(listed[1].position, "1", "and keeps the place")
        T.noErrors()
    end)

    T.case("10,000 duelists: the count compares each a few times, the list fills only drawn rows", function()
        local ns = H.Boot({ client = "era" })
        for i = 1, 5000 do
            ns.Duels:Add({ winner = "Win" .. i .. "-Firemaw", loser = "Lose" .. i .. "-Firemaw",
                t = H.serverTime - 86400 * 30 + i * 61, faction = "Horde", winnerRace = "Orc", loserRace = "Troll",
                winnerLevel = 30, loserLevel = 30 }, "local")
        end
        local HN = ns.HighNoon
        local better = HN.Better
        local compared = 0
        HN.Better = function(a, b)
            compared = compared + 1
            return better(a, b)
        end
        HN:Recompute()
        HN.Better = better
        T.eq(#HN:List("Horde"), HN.LIST_SIZE, "300 listed")
        T.ok(compared < 10000 * 12, "about one look per player: " .. compared .. " for 10,000")

        local rows = ns.MainWindow.Rows("duels")
        local function Filled()
            local n = 0
            for _, row in ipairs(rows) do
                if rawget(row, "filled") then n = n + 1 end
            end
            return n
        end
        T.eq(Filled(), 0, "no row text until drawn")
        local _ = rows[1].name .. rows[2].rank
        T.eq(Filled(), 2, "only the rows read")
        T.noErrors()
    end)

    -------------------------------------------------
    -- HH-093 tab and tooltip
    -------------------------------------------------

    T.case("High Noon tab: our faction's list, the switch shows the other", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 5)
        Duels(ns, "Grom-Firemaw", "Orcy-Firemaw", 5, "Horde", 20000)
        Settle()
        local MW = ns.MainWindow
        local rows = MW.Rows("duels", nil, nil, "Alliance")
        T.eq(#rows, 2, "Alliance rows")
        T.eq(rows[1].position, "1", "position")
        T.ok(rows[1].name:find("Vati", 1, true) ~= nil, "name")
        T.ok(rows[1].rank:find("Top Gun", 1, true) ~= nil, "Top Gun")
        T.ok(rows[1].rank:find("|cffff8000", 1, true) ~= nil, "Top Gun in orange")
        T.eq(rows[1].record, "5-0", "won-lost")
        T.eq(rows[2].rank, "|cffffffffQuickdraw|r", "rank name in its colour")
        T.ok(#rows[1].tooltip >= 2, "tooltip")

        local horde = #MW.Rows("duels", nil, nil, "Horde")
        local all = MW.Rows("duels")
        T.eq(#all, 2 + horde, "All: both factions in one list")
        T.eq(all[1].position, "1", "numbered in the one list")
        T.eq(all[#all].position, tostring(#all), "to the last")

        T.eq(MW:DuelFaction(), MW.ALL, "All first")
        MW:Toggle()
        MW:SelectTab("duels")
        T.eq(#MW.shownRows, #all, "shown")
        local switch = _G.HeadHunterMainFrame.faction
        T.eq(switch.value, MW.ALL, "the switch shows All")
        T.eq(#switch.buttons, 3, "All, Alliance and Horde side by side")
        T.eq(switch.point[1], "TOPRIGHT", "the switch at the right edge")
        T.eq(_G.HeadHunterMainFrame.search.point[2], switch, "the search left of it")
        switch.buttons[3].scripts.OnClick(switch.buttons[3])
        T.eq(MW:DuelFaction(), "Horde", "a click on Horde")
        T.eq(switch.value, "Horde", "Horde lit")
        T.eq(MW.shownRows[1].name:find("Grom", 1, true) ~= nil, true, "Horde list shown")
        MW:SelectTab("wanted")
        T.eq(switch.value, MW.ALL, "WANTED keeps its own choice")
        MW:SelectTab("duels")
        T.eq(switch.value, "Horde", "Duels still on Horde")
        T.noErrors()
    end)

    T.case("Duels search: part of a name, any case, each player keeps their place", function()
        local ns = H.Boot({ client = "era" })
        Duels(ns, "Vati-Firemaw", "Bob-Firemaw", 5)
        Settle()
        local MW = ns.MainWindow
        local rows = MW.Rows("duels", nil, nil, "Alliance", "bO")
        T.eq(#rows, 1, "one match")
        T.ok(rows[1].name:find("Bob", 1, true) ~= nil, "Bob")
        T.eq(rows[1].position, "2", "his place on the whole list")
        T.eq(#MW.Rows("duels", nil, nil, "Alliance", "Firemaw"), 0, "the realm is not part of the name")
        T.eq(#MW.Rows("duels", nil, nil, "Alliance", ""), 2, "empty: everyone")

        MW:Toggle()
        MW:SelectTab("duels")
        T.ok(_G.HeadHunterMainFrame.search:IsShown(), "the box on Duels")
        MW:SetSearch("  vat ")
        T.eq(MW:Search(), "vat", "spaces trimmed")
        T.eq(#MW.shownRows, 1, "filtered")
        MW:SetSearch("zzz")
        T.eq(#MW.shownRows, 0, "nobody")
        T.eq(_G.HeadHunterMainFrame.empty.shownText, "Nobody called zzz", "says so")
        MW:SelectTab("wanted")
        T.ok(_G.HeadHunterMainFrame.search:IsShown(), "a box on WANTED too")
        T.eq(MW:Search(), nil, "WANTED has its own search")
        MW:SelectTab("duels")
        T.eq(MW:Search(), "zzz", "back on Duels: its search is still there")
        MW:SetSearch("")
        T.eq(#MW.shownRows, 2, "cleared: everyone again")
        T.noErrors()
    end)

    T.case("tooltip: any player with duels gets a High Noon line", function()
        local ns = H.Boot({ client = "era", tooltip = "script" })
        Duels(ns, "Bob-Firemaw", "Cid-Firemaw", 5)
        Settle()
        H.units.mouseover = { name = "Bob", level = 40, class = "MAGE", race = "Gnome", faction = "Alliance",
            isPlayer = true, guid = "Player-1-0000B0B" }
        H.ShowUnitTooltip("mouseover", 2)
        T.eq(#H.tooltipLines, 1, "one line")
        T.ok(H.tooltipLines[1]:find("Duels:", 1, true) ~= nil, "Duels line")
        T.ok(H.tooltipLines[1]:find("Top Gun", 1, true) ~= nil, "title")
        T.ok(H.tooltipLines[1]:find("5-0 all duels", 1, true) ~= nil, "all duels")

        H.units.mouseover = { name = "Nobody", level = 40, class = "MAGE", race = "Gnome", faction = "Alliance",
            isPlayer = true, guid = "Player-1-0000C0C" }
        H.ShowUnitTooltip("mouseover")
        T.eq(#H.tooltipLines, 0, "no duels, no line")
        T.noErrors()
    end)
end

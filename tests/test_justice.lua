-- HH-048: Justice served. A WANTED outlaw killed by a HeadHunter or their group is
-- no longer WANTED, for everyone.

return function(T, H)
    local serial = 0

    -- `killer` kills n distinct victims in the last few minutes (peer reports)
    local function Spree(ns, killer, n, mapID, forever)
        for i = 1, n do
            serial = serial + 1
            local victim = forever and ("Victim " .. string.char(64 + (serial % 26) + 1) .. "x" .. serial)
                or ("Victim" .. serial .. "-Firemaw")
            local t = H.serverTime - (n - i + 1) * 30
            ns.Reports:Add({ id = victim .. ":" .. t, t = t, victim = { key = victim, level = 30 },
                killer = { key = killer, name = killer, level = 60, class = "ROGUE", race = "Orc" },
                assists = {}, mapID = mapID or 1436, x = 0.5, y = 0.5, confidence = "exact" }, "peer", victim)
        end
    end

    local function Settle()
        H.Advance(1)
        for _ = 1, 10 do H.Advance(0) end
        H.Advance(0.5)
        for _ = 1, 3 do H.Advance(0) end
    end

    -- PARTY_KILL of `victimName` by a source with `sourceFlags`
    local function PartyKill(victimName, sourceFlags, sourceName)
        H.FireCLEU(H.serverTime, "PARTY_KILL", false, "Player-1-00000001", sourceName or "Vati",
            sourceFlags or H.FLAGS_FRIENDLY_PLAYER, 0, "Player-2-0000BEEF", victimName, H.FLAGS_HOSTILE_PLAYER, 0)
    end

    local function Popup(which)
        for _, p in ipairs(H.popups) do
            if p.which == which then return p end
        end
        return nil
    end

    local function Centers(text)
        for _, line in ipairs(H.centerTexts) do
            if line:find(text, 1, true) then return true end
        end
        return false
    end

    T.case("protocol round trip", function()
        local P = H.Boot({ client = "era" }).Protocol
        local outlaw, t, mapID, killer = P.DecodeJustice(P.EncodeJustice("Gank-Stonespine", 1790000000, 1436, "Vati-Firemaw"))
        T.eq(outlaw, "Gank-Stonespine", "outlaw")
        T.eq(t, 1790000000, "time")
        T.eq(mapID, 1436, "map")
        T.eq(killer, "Vati-Firemaw", "killer")
        T.eq(select(4, P.DecodeJustice(P.EncodeJustice("Gank-Stonespine", 1790000000))), nil, "no killer")
        T.eq(P.DecodeJustice("x;y"), nil, "malformed")
    end)

    T.case("protocol: the killer's race, class and sex ride in the killer field; old records still read", function()
        local ns = H.Boot({ client = "forever" })
        local P = ns.Protocol
        local sent = P.EncodeJustice("Grim Reaper", 1790000000, 1436, "Tess Rider",
            { class = "PALADIN", race = "Skyborne", faction = "Alliance", sex = 3 })
        local _, _, _, killer, who = P.DecodeJustice(sent)
        T.eq(killer, "Tess Rider", "the name")
        T.eq(who.class, "PALADIN", "class")
        T.eq(who.race, "Skyborne", "race")
        T.eq(who.faction, "Alliance", "Skyborne's faction")
        T.eq(who.sex, 3, "sex")

        local _, _, _, oldKiller, none = P.DecodeJustice(P.EncodeJustice("Grim Reaper", 1790000000, 1436, "Tess Rider"))
        T.eq(oldKiller, "Tess Rider", "an old record's killer")
        T.eq(none, nil, "no identity")
        -- An older client reads the whole field as a name: no player key, so the sender
        T.eq(ns.Utils.PlayerKey(select(4, sent:match("^(.-);(.-);(.-);(.*)$"))), nil, "older clients fall back")
    end)

    T.case("a peer's catch keeps the killer's race and class for the Busted list", function()
        local ns = H.Boot({ client = "forever" })
        local P = ns.Protocol
        H.Deliver(P.Pack("A", "K", { P.EncodeJustice("Grim Reaper", H.serverTime - 5, 1436, "Tess Rider",
            { class = "PALADIN", race = "Human", sex = 3 }) }), "Tess Rider")
        local record = ns.Justice:Get("Grim Reaper:" .. (H.serverTime - 5))
        T.ok(record ~= nil, "stored")
        T.eq(record.killerClass, "PALADIN", "class kept")
        T.eq(record.killerRace, "Human", "race kept")
        T.eq(ns.Justice.KillerWho(record).sex, 3, "sex kept")
        T.noErrors()
    end)

    T.case("era: our killing blow on a WANTED outlaw ends WANTED and says so", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        T.eq(#ns.Wanted:List(), 1, "WANTED")

        PartyKill("Gank-Stonespine")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "no longer WANTED")
        local entry = ns.Wanted:ByKey("Gank-Stonespine")
        T.eq(entry.timesCaught, 1, "caught once")
        T.ok(Centers("Justice served!"), "center text")
        T.ok(H.Printed("Justice served!.*Gank%-Stonespine.*%(5 kills%) was brought down by you in"), "chat line")
        for _, pin in ipairs(ns.MapMarkers:PinsFor(1436)) do
            T.ok(pin.kind ~= "wanted", "skull gone from the map")
        end
        T.noErrors()
    end)

    T.case("an outlaw at large can still be caught: off the list, bounty of the last rank", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        H.serverTime = H.serverTime + 8 * 86400
        H.Advance(61)
        Settle()
        local entry = ns.Wanted:ByKey("Gank-Stonespine")
        T.eq(entry.wanted, false, "WANTED ran out")
        T.eq(entry.atLarge, true, "at large")
        local total = ns.Marks:Total()

        PartyKill("Gank-Stonespine")
        Settle()
        T.eq(ns.Wanted:ByKey("Gank-Stonespine").atLarge, nil, "no longer at large")
        T.eq(#ns.Wanted:AtLarge(), 0, "off the list")
        T.eq(ns.Marks:Total(), total + 3, "Ganker bounty")
        T.ok(H.Printed("Justice served!.*Ganker.*Gank%-Stonespine.*%(5 kills%)"), "chat line")
        T.noErrors()
    end)

    T.case("era: [Announce] sends the catch realm-wide; guild gets it automatically", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        PartyKill("Gank-Stonespine")
        Settle()
        H.Advance(3)
        local guild
        for _, m in ipairs(H.sent) do
            if m.chatType == "GUILD" and m.message:find("^1AK:") then guild = m end
        end
        T.ok(guild ~= nil, "sent to the guild")

        local popup = Popup("HEADHUNTER_JUSTICE")
        T.ok(popup ~= nil and popup.text:find("Announce it to all HeadHunters", 1, true) ~= nil, "announce offered")
        _G.StaticPopupDialogs.HEADHUNTER_JUSTICE.OnAccept()
        T.eq(#H.chatSent, 1, "one channel text line")
        T.ok(H.chatSent[1].text:find("^HH1:1AK:") ~= nil, "catch record")
        T.ok(H.Printed("Announced to all HeadHunters"), "confirmed")
        T.noErrors()
    end)

    T.case("era: a group member's killing blow counts; a stranger's does not", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Spree(ns, "Other-Stonespine", 5)
        Settle()
        PartyKill("Other-Stonespine", 0x512, "Stranger") -- friendly player, AFFILIATION_PARTY
        PartyKill("Gank-Stonespine", 0x518, "Stranger")  -- friendly player, AFFILIATION_OUTSIDER
        Settle()
        T.eq(ns.Wanted:ByKey("Other-Stonespine").wanted, false, "group kill: caught")
        T.eq(ns.Wanted:ByKey("Gank-Stonespine").wanted, true, "a stranger's kill: still WANTED")
        T.ok(H.Printed("was brought down by Stranger"), "names who landed the blow")
    end)

    T.case("era: someone else's kill is our catch when we hit the outlaw in the last minute", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Spree(ns, "Late-Stonespine", 5)
        Spree(ns, "Untouched-Stonespine", 5)
        Settle()
        local function Hit(guid, name)
            H.FireCLEU(H.serverTime, "SPELL_DAMAGE", false, "Player-1-00000001", "Vati", H.FLAGS_FRIENDLY_PLAYER, 0,
                guid, name, H.FLAGS_HOSTILE_PLAYER, 0, 133, "Fireball", 4, 500)
        end
        local function Died(guid, name)
            H.FireCLEU(H.serverTime, "UNIT_DIED", false, "", nil, 0, 0, guid, name, H.FLAGS_HOSTILE_PLAYER, 0)
        end
        local function HonorLine(name)
            H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", name .. " dies, honorable kill (Estimated Honor Points: 12)")
        end
        Hit("Player-2-0000BEEF", "Gank-Stonespine")
        Hit("Player-2-0000CAFE", "Late-Stonespine")
        H.Advance(30)
        -- A player without HeadHunter, not in our group, lands the blow
        Died("Player-2-0000BEEF", "Gank-Stonespine")
        HonorLine("Gank-Stonespine")
        Settle()
        T.eq(ns.Wanted:ByKey("Gank-Stonespine").wanted, false, "we helped: caught")
        T.eq(ns.Justice:Latest(ns.Wanted:ByKey("Gank-Stonespine").id).how, "assist", "as an assist")
        H.Advance(31)
        Died("Player-2-0000CAFE", "Late-Stonespine")
        Died("Player-2-0000D00D", "Untouched-Stonespine")
        Settle()
        T.eq(ns.Wanted:ByKey("Late-Stonespine").wanted, true, "our hit was more than a minute before")
        T.eq(ns.Wanted:ByKey("Untouched-Stonespine").wanted, true, "we never hit them")
        T.noErrors()
    end)

    T.case("era: a hunter's Feign Death after our hit is no catch (UNIT_DIED without the honor line)", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Fox-Stonespine", 5)
        Settle()
        H.FireCLEU(H.serverTime, "SPELL_DAMAGE", false, "Player-1-00000001", "Vati", H.FLAGS_FRIENDLY_PLAYER, 0,
            "Player-2-0000F0F0", "Fox-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0, 133, "Fireball", 4, 500)
        H.FireCLEU(H.serverTime, "UNIT_DIED", false, "", nil, 0, 0, "Player-2-0000F0F0", "Fox-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0)
        Settle()
        T.eq(ns.Wanted:ByKey("Fox-Stonespine").wanted, true, "no honor line: still WANTED")
        T.noErrors()
    end)

    T.case("era: killing an enemy who is not WANTED records nothing", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 2)
        Settle()
        PartyKill("Gank-Stonespine")
        Settle()
        local n = 0
        for _ in ns.Justice:All() do n = n + 1 end
        T.eq(n, 0, "no catch")
    end)

    T.case("one catch per outlaw per minute (the whole group sees the kill)", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        T.ok(ns.Justice:Record(ns.Wanted:ByKey("Gank-Stonespine"), "test") ~= nil, "first")
        H.serverTime = H.serverTime + 30
        T.eq(ns.Justice:Record(ns.Wanted:ByKey("Gank-Stonespine"), "test"), nil, "30 s later: same catch")
    end)

    T.case("a catch from another HeadHunter ends WANTED here; posse members see it on screen", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        ns.Posse:Join(ns.Wanted:ByKey("Gank-Stonespine"), { mapID = 1436, x = 0.5, y = 0.5 })
        local record = ns.Protocol.EncodeJustice("Gank-Stonespine", H.serverTime - 5, 1436, "Hunter-Firemaw")
        H.Deliver(ns.Protocol.Pack("A", "K", { record }), "Hunter-Firemaw")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "no longer WANTED")
        T.ok(H.Printed("was brought down by Hunter in Westfall"), "chat line")
        T.ok(Centers("brought down by Hunter"), "posse member: center text")
        T.eq(Popup("HEADHUNTER_JUSTICE"), nil, "no announce popup for someone else's catch")
        T.noErrors()
    end)

    T.case("peer catches: implausible times, malformed records and floods are dropped", function()
        local ns = H.Boot({ client = "era" })
        local P = ns.Protocol
        local function Send(outlaw, ago, sender)
            H.Deliver(P.Pack("A", "K", { P.EncodeJustice(outlaw, H.serverTime - ago, 1436) }), sender or "Hunter-Firemaw")
        end
        local function Count()
            local n = 0
            for _ in ns.Justice:All() do n = n + 1 end
            return n
        end
        Send("Gank-Stonespine", -3600)
        Send("Gank-Stonespine", 31 * 86400)
        H.Deliver(P.Pack("A", "K", { "garbage" }), "Hunter-Firemaw")
        T.eq(Count(), 0, "rejected")
        for i = 1, 7 do Send("Gank" .. i .. "-Stonespine", 10) end
        T.eq(Count(), 5, "rate limited per sender")
    end)

    -- Forever: Grim Reaper (WANTED) on `unit`, seen alive, then dead; a Horde player
    -- unless `faction` says otherwise
    local function SeeDie(unit, faction)
        H.units[unit] = { name = "Grim", realm = "Reaper", fullName = "Grim Reaper", level = 60, class = "ROGUE",
            race = "Orc", faction = faction or "Horde", isPlayer = true, guid = "Player-4613-00ABCDEF", dead = false }
        H.Fire(unit == "target" and "PLAYER_TARGET_CHANGED" or "NAME_PLATE_UNIT_ADDED", unit)
        H.units[unit].dead = true
        H.Fire("UNIT_HEALTH", unit)
    end

    local function ForeverWanted()
        local ns = H.Boot({ client = "forever" })
        Spree(ns, "Grim Reaper", 5, 1436, true)
        Settle()
        T.eq(#ns.Wanted:List(), 1, "WANTED")
        return ns
    end

    local function Logged(pattern)
        for _, line in ipairs(H.ns.Log:Lines()) do
            if line:find(pattern) then return true end
        end
        return false
    end

    -- Forever's honor line for us names nobody (seen in game 2026-10-04)
    local function Honor()
        H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", "You have been awarded 5 Honor.")
    end

    T.case("forever: a WANTED player dies in front of us and the game gives us honor for it", function()
        local ns = ForeverWanted()
        SeeDie("target")
        T.eq(#ns.Wanted:List(), 1, "no honor yet: no catch yet")
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#ns.Wanted:List(), 0, "caught")
        T.ok(Logged("Honor award: You have been awarded 5 Honor%."), "the award is understood")
        T.ok(Logged("Death seen: Grim Reaper %-> catch"), "the log says why")
        T.eq(#H.forbidden, 0, "never touched the combat log")
        T.noErrors()
    end)

    T.case("forever: a group kill on a nameplate, the honor just before the death shows", function()
        local ns = ForeverWanted()
        Honor()
        H.Advance(1)
        SeeDie("nameplate1")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "caught")
        T.noErrors()
    end)

    T.case("forever: a WANTED death without honor for us is no catch (watched, or Feign Death)", function()
        local ns = ForeverWanted()
        H.inCombat = true -- fighting someone else is not enough
        SeeDie("nameplate1")
        H.Advance(ns.Justice.HONOR_WINDOW)
        Settle()
        T.eq(#ns.Wanted:List(), 1, "still WANTED")
        T.ok(Logged("Grim Reaper %-> no honor for us"), "the log says why")

        Honor() -- too late: another kill's honor
        Settle()
        T.eq(#ns.Wanted:List(), 1, "still WANTED")
        T.noErrors()
    end)

    -- HH-173: the WANTED list holds both factions (2026-12-02: an Alliance outlaw busted by
    -- an Alliance HeadHunter who got honor for another kill nearby)
    T.case("forever: a WANTED player of our own faction dies in front of us with our honor: no catch", function()
        local ns = ForeverWanted()
        SeeDie("nameplate1", "Alliance")
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#ns.Wanted:List(), 1, "still WANTED")
        local catches = 0
        for _ in ns.Justice:All() do catches = catches + 1 end
        T.eq(catches, 0, "no catch")
        T.eq(#ns.Witness:Of(ns.Wanted:List()[1].id), 0, "no witness record")
        T.noErrors()
    end)

    T.case("forever: an honor line naming the website's WANTED of our own faction is no catch", function()
        local ns = H.Boot({ client = "forever", siteData = { format_version = 1, generated_at = H.serverTime - 600,
            characters = {}, forever_servers = { ["1"] = "pvp" }, worlds = { ["forever|us|pvp"] = { generated_at = H.serverTime - 600, wanted = { {
                name = "Grim Reaper", faction = "alliance", class = "rogue", race = "human", sex = 2,
                level = 60, rank = "outlaw", kills = 5, wanted_since = H.serverTime - 7200,
                wanted_until = H.serverTime + 86400, last_kill_at = H.serverTime - 3600, last_map_id = 1436 } },
                duels = { alliance = {}, horde = {} }, bullies = {} } } } })
        Settle()
        T.eq(#ns.Wanted:List(), 1, "WANTED from the website")
        T.eq(ns.Wanted:List()[1].faction, "Alliance", "with its faction")
        H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Grim-ClassicBetaPvP2 dies, honorable kill Rank: Scout (Estimated Honor Points: 10)")
        Settle()
        T.eq(#ns.Wanted:List(), 1, "still WANTED")
        T.noErrors()
    end)

    T.case("an entry with no faction is ours by its race, never a Skyborne's", function()
        local ns = H.Boot({ client = "forever" })
        T.ok(ns.Justice.OfOurFaction({ race = "Human" }), "an Alliance race")
        T.ok(not ns.Justice.OfOurFaction({ race = "Orc" }), "a Horde race")
        T.ok(not ns.Justice.OfOurFaction({ race = "Skyborne" }), "Skyborne play on both sides")
        T.ok(not ns.Justice.OfOurFaction({ faction = "Horde", race = "Human" }), "the faction wins over the race")
        T.noErrors()
    end)

    T.case("forever: a given name an outlaw of our own faction shares still catches the enemy outlaw", function()
        local ns = H.Boot({ client = "forever", siteData = { format_version = 1, generated_at = H.serverTime - 600,
            characters = {}, forever_servers = { ["1"] = "pvp" }, worlds = { ["forever|us|pvp"] = { generated_at = H.serverTime - 600, wanted = { {
                name = "Grim Stone", race = "human", class = "rogue", sex = 2, level = 60, rank = "outlaw", kills = 5,
                wanted_since = H.serverTime - 7200, wanted_until = H.serverTime + 86400,
                last_kill_at = H.serverTime - 3600, last_map_id = 1436 } },
                duels = { alliance = {}, horde = {} }, bullies = {} } } } })
        Spree(ns, "Grim Reaper", 5, 1436, true)
        Settle()
        T.eq(#ns.Wanted:List(), 2, "both WANTED")
        H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Grim-ClassicBetaPvP2 dies, honorable kill Rank: Scout (Estimated Honor Points: 10)")
        Settle()
        T.eq(#ns.Wanted:List(), 1, "the enemy Grim Reaper caught")
        T.eq(ns.Wanted:List()[1].key, "Grim Stone", "ours stays WANTED")
        T.noErrors()
    end)

    -- Forever: Grim Reaper as one of the website's Bullies, not WANTED
    local function ForeverBully()
        local ns = H.Boot({ client = "forever", siteData = { format_version = 1, generated_at = H.serverTime - 600,
            characters = {}, forever_servers = { ["1"] = "pvp" }, worlds = { ["forever|us|pvp"] = { generated_at = H.serverTime - 600, wanted = {},
                duels = { alliance = {}, horde = {} }, bullies = { { name = "Grim Reaper", faction = "horde", race = "orc",
                    level = 60, coward_kills = 2, kill_count = 2, last_coward_kill_at = H.serverTime - 3600 } } } } } })
        Settle()
        T.ok(ns.Wanted:ByKey("Grim Reaper").badges.coward, "a Bully")
        T.eq(#ns.Wanted:List(), 0, "not WANTED")
        return ns
    end

    local function Punished(ns)
        local list = {}
        for _, record in ns.Punishments:All() do list[#list + 1] = record end
        return list
    end

    T.case("forever: a Bully dies in front of us and the game gives us honor for it: punished, not caught", function()
        local ns = ForeverBully()
        SeeDie("nameplate1")
        H.Advance(1)
        Honor()
        Settle()
        local punished = Punished(ns)
        T.eq(#punished, 1, "punished")
        T.eq(punished[1].outlaw, "Grim Reaper", "the Bully")
        T.eq(punished[1].kind, "bully", "as a Bully")
        local catches = 0
        for _ in ns.Justice:All() do catches = catches + 1 end
        T.eq(catches, 0, "no catch")
        T.eq(#ns.Witness:Of("Grim Reaper"), 0, "no witness record: nobody hunts them")
        T.noErrors()
    end)

    T.case("forever: the other faction's Deadbeat dies in front of us with our honor: punished", function()
        local ns = H.Boot({ client = "forever" })
        ns.Bounties.IsBlocked = function(_, owner) return owner == "Grim Reaper" end
        SeeDie("target")
        H.Advance(1)
        Honor()
        Settle()
        local punished = Punished(ns)
        T.eq(#punished, 1, "punished")
        T.eq(punished[1].kind, "deadbeat", "as a Deadbeat")
        T.noErrors()
    end)

    T.case("forever: a Bully of our own faction dying near our honor is no punishment", function()
        local ns = ForeverBully()
        SeeDie("nameplate1", "Alliance")
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#Punished(ns), 0, "not watched: we cannot have killed them")
        T.noErrors()
    end)

    T.case("era: a Bully or Deadbeat is never watched for a seen death (the combat log tells)", function()
        local ns = H.Boot({ client = "era" })
        ns.Bounties.IsBlocked = function() return true end
        local died = 0
        ns.Events:Register("HH_HUNTED_DIED", function() died = died + 1 end, "test")
        SeeDie("nameplate1")
        Settle()
        T.eq(died, 0, "not watched")
        T.noErrors()
    end)

    -- Our pet goes for Grim Reaper (no nameplate, not our target); `inCombat`: whether the
    -- pet is in combat (default true)
    local GRIM_GUID = "Player-4613-00ABCDEF"
    local function PetOn(inCombat)
        H.units.pet = { name = "Imp", guid = "Pet-0-0000IMP", inCombat = inCombat ~= false }
        H.units.pettarget = { name = "Grim", realm = "Reaper", fullName = "Grim Reaper", level = 60, class = "ROGUE",
            race = "Orc", faction = "Horde", isPlayer = true, guid = GRIM_GUID, dead = false }
        H.Fire("UNIT_TARGET", "pet")
    end

    -- The pet's target dies: the pet drops it, and the game says who died
    local function PetKills()
        H.units.pettarget = nil
        H.Fire("UNIT_TARGET", "pet")
        H.Fire("UNIT_DIED", GRIM_GUID)
    end

    T.case("forever: our pet kills a Bully out of sight and the game gives us honor: punished", function()
        local ns = ForeverBully()
        PetOn()
        H.Advance(20)
        PetKills()
        H.Advance(1)
        Honor()
        Settle()
        local punished = Punished(ns)
        T.eq(#punished, 1, "punished")
        T.eq(punished[1].outlaw, "Grim Reaper", "the Bully")
        T.noErrors()
    end)

    T.case("forever: our pet's catch of a WANTED player out of sight, with our honor", function()
        local ns = ForeverWanted()
        PetOn()
        H.Fire("UNIT_DIED", GRIM_GUID)
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#ns.Wanted:List(), 0, "caught")
        T.noErrors()
    end)

    T.case("forever: a Bully's death out of sight is not ours unless our pet fought them lately", function()
        local ns = ForeverBully()
        H.Fire("UNIT_DIED", GRIM_GUID)
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#Punished(ns), 0, "our pet never went for them")

        PetOn(false)
        H.Fire("UNIT_DIED", GRIM_GUID)
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#Punished(ns), 0, "our pet had them as target but was not fighting")

        PetOn()
        H.units.pettarget = nil
        H.Fire("UNIT_TARGET", "pet")
        H.Advance(ns.Witness.PET_WINDOW + 1)
        H.Fire("UNIT_DIED", GRIM_GUID)
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#Punished(ns), 0, "our pet left them too long ago")
        T.noErrors()
    end)

    T.case("forever: our pet's last kill counts when the pet leaves combat before it drops the target", function()
        local ns = ForeverBully()
        PetOn(false)
        H.Advance(1)
        H.units.pet.inCombat = true
        H.Advance(1)
        H.units.pet.inCombat = false
        PetKills()
        H.Advance(1)
        Honor()
        Settle()
        T.eq(#Punished(ns), 1, "punished")
        T.noErrors()
    end)

    T.case("forever: a death our pet fought and we also saw on a nameplate is told once", function()
        local ns = ForeverBully()
        local died = 0
        ns.Events:Register("HH_HUNTED_DIED", function() died = died + 1 end, "test")
        PetOn()
        SeeDie("nameplate1")
        PetKills()
        T.eq(died, 1, "one death")
        T.noErrors()
    end)

    T.case("forever: a Bully's death without honor for us is no punishment", function()
        local ns = ForeverBully()
        SeeDie("nameplate1")
        H.Advance(ns.Justice.HONOR_WINDOW)
        Settle()
        T.eq(#Punished(ns), 0, "not ours")
        T.ok(Logged("Grim Reaper %-> no honor for us"), "the log says why")
        T.noErrors()
    end)

    T.case("forever: honor from an older kill does not make a later death ours", function()
        local ns = ForeverWanted()
        Honor()
        H.Advance(ns.Justice.HONOR_BEFORE + 1)
        SeeDie("target")
        H.Advance(ns.Justice.HONOR_WINDOW)
        Settle()
        T.eq(#ns.Wanted:List(), 1, "still WANTED")
        T.noErrors()
    end)

    T.case("forever: a group kill of a WANTED outlaw we did not target counts by the honorable kill line", function()
        local ns = H.Boot({ client = "forever" })
        Spree(ns, "Grim Reaper", 5, 1436, true)
        Settle()
        T.eq(#ns.Wanted:List(), 1, "WANTED")
        H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Some Body dies, honorable kill Rank: Scout (Estimated Honor Points: 10)")
        Settle()
        T.eq(#ns.Wanted:List(), 1, "another player's death: no catch")
        -- the given name only, with the realm as Forever's death recap gives it
        H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Grim-ClassicBetaPvP2 dies, honorable kill Rank: Scout (Estimated Honor Points: 10)")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "caught with the group")
        T.eq(#H.forbidden, 0, "never touched the combat log")
        T.noErrors()
    end)

    T.case("era: the honorable kill line of a WANTED outlaw is a catch too", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        H.Fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Gank-Stonespine dies, honorable kill (Estimated Honor Points: 12)")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "caught")
        T.noErrors()
    end)

    T.case("/hh catch (debug) records a catch of a WANTED outlaw", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        H.Slash("catch Gank-Stonespine")
        T.ok(H.Printed("debug tool"), "needs debug mode")
        H.Slash("debug on")
        H.Slash("catch Gank-Stonespine")
        Settle()
        T.eq(#ns.Wanted:List(), 0, "caught")
        H.Slash("catch Nobody-Stonespine")
        T.ok(H.Printed("is not WANTED right now"), "not WANTED")
    end)

    T.case("/hh outlaw after a catch: not WANTED, no counts (the website has the record)", function()
        local ns = H.Boot({ client = "era" })
        Spree(ns, "Gank-Stonespine", 5)
        Settle()
        PartyKill("Gank-Stonespine")
        Settle()
        H.Slash("outlaw Gank-Stonespine")
        T.ok(H.Printed("Kills known: 5"), "kills known")
        T.ok(not H.Printed("busted: "), "no busted count")
    end)
end

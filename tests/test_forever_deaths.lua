-- HH-012: killer detection from C_DeathRecap (WoW Forever).
-- Recap entries use the field names and values from the in-game probe (2026-09-23).

return function(T, H)
    local KUH, LOKI = "Player-4613-00A96B33", "Player-4613-00BF065F"
    local HOSTILE_PLAYER = 66888 -- sourceFlags seen in game (player + hostile)

    local function Hit(guid, name, overkill, amount, timestamp, flags)
        return {
            event = "SWING_DAMAGE", sourceGUID = guid, sourceName = name,
            sourceFlags = flags or HOSTILE_PLAYER, overkill = overkill, amount = amount or 50,
            timestamp = timestamp or 1790109611.265, destName = "Or", currentHP = 70,
        }
    end

    local function Setup()
        local ns = H.Boot({ client = "forever" })
        -- Seen on a nameplate 5 s before the death, as in the probe
        H.units.nameplate1 = { name = "Kuh", realm = "Blam", level = 20, class = "HUNTER", race = "Orc",
            sex = 2, faction = "Horde", isPlayer = true, guid = KUH }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.guidInfo[LOKI] = { class = "WARRIOR", race = "Tauren", sex = 2, name = "Lokiju", realm = "ClassicBetaPvP2" }
        return ns
    end

    local function Logged(ns, text)
        return table.concat(ns.Log:Lines(), "\n"):find(text, 1, true) ~= nil
    end

    T.case("recap killing blow is the exact killer; name and level come from the cache", function()
        local ns = Setup()
        H.recap = {
            Hit(KUH, "Kuh-ClassicBetaPvP2", 40, 110),
            Hit(LOKI, "Lokiju-ClassicBetaPvP2", -1, 30),
            Hit("Creature-0-1", "Plainstrider", -1, 5, nil, 0xA48),
        }
        H.Fire("PLAYER_DEAD")
        T.eq(#ns.db.deaths, 0, "waits for the recap")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 1, "recorded")
        local report = ns.db.deaths[1]
        T.eq(report.killer.key, "Kuh Blam", "full key from the cache")
        T.eq(report.killer.level, 20, "level from the cache")
        T.eq(report.confidence, "exact", "exact")
        T.eq(report.t, 1790109611, "recap timestamp")
        T.eq(report.classification, "giant", "level 20 killed level 30")
        T.eq(#report.assists, 1, "NPC is not an assist")
        T.eq(report.assists[1].name, "Lokiju", "assist given name")
        T.eq(report.assists[1].nameIncomplete, true, "assist incomplete")
        T.eq(report.assists[1].class, "WARRIOR", "assist class from GUID")
        T.eq(report.mapID, 1429, "map at death")
        T.noErrors()
    end)

    T.case("a hunter and their pet are one attacker, even with the owner known by name only", function()
        local ns = Setup()
        local pet = "Pet-0-6783-1-15275-165189-0800264887"
        ns.PetOwners:Learn(pet, "Kuh Blam") -- from the pet's tooltip: a name, no GUID
        H.recap = {
            Hit(KUH, "Kuh-ClassicBetaPvP2", 40, 110),
            Hit(pet, "Aida", -1, 30, nil, 0x1148),
            Hit(LOKI, "Lokiju-ClassicBetaPvP2", -1, 30),
        }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        local report = ns.db.deaths[1]
        T.eq(report.killer.key, "Kuh Blam", "the hunter")
        T.eq(report.killer.sex, 2, "sex from the cache")
        T.eq(#report.assists, 1, "the pet is not a second Kuh")
        T.eq(report.assists[1].name, "Lokiju", "the other attacker")
        T.noErrors()
    end)

    T.case("a killer not seen before is recorded with the given name only", function()
        local ns = H.Boot({ client = "forever" })
        H.guidInfo[LOKI] = { class = "WARRIOR", race = "Tauren", sex = 2, name = "Lokiju", realm = "ClassicBetaPvP2" }
        H.recap = { Hit(LOKI, "Lokiju-ClassicBetaPvP2", 12) }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        local killer = ns.db.deaths[1].killer
        T.eq(killer.key, nil, "no key yet")
        T.eq(killer.name, "Lokiju", "given name from the recap")
        T.eq(killer.nameIncomplete, true, "incomplete")
        T.ok(H.Printed("Killed by .*Lokiju"), "chat line still shown")
        T.noErrors()
    end)

    T.case("recap that is not ready yet is retried", function()
        local ns = Setup()
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "not ready")
        H.recap = { Hit(KUH, "Kuh-ClassicBetaPvP2", 40) }
        H.Advance(0.7)
        T.eq(#ns.db.deaths, 1, "picked up on retry")
        T.eq(ns.db.deaths[1].confidence, "exact", "exact")
    end)

    T.case("no recap at all: fall back to the live enemy target (inferred)", function()
        local ns = Setup()
        H.units.target = { name = "Kuh", realm = "Blam", level = 20, class = "HUNTER", race = "Orc",
            faction = "Horde", isPlayer = true, guid = KUH }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        H.Advance(0.7)
        T.eq(#ns.db.deaths, 0, "still retrying")
        H.Advance(1)
        T.eq(#ns.db.deaths, 1, "fallback after the last retry")
        T.eq(ns.db.deaths[1].killer.key, "Kuh Blam", "target")
        T.eq(ns.db.deaths[1].confidence, "inferred", "inferred")
    end)

    T.case("no recap and no likely attacker: nothing reported", function()
        local ns = H.Boot({ client = "forever" })
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3); H.Advance(0.7); H.Advance(1)
        T.eq(#ns.db.deaths, 0, "no report")
        T.ok(Logged(ns, "Death not recorded: no death recap, and no enemy player seen in the last 10 s"), "the log says why")
        T.noErrors()
    end)

    T.case("PvE recap is not reported", function()
        local ns = Setup()
        H.recap = { Hit("Creature-0-1", "Plainstrider", 10, 20, nil, 0xA48) }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "no report")
        T.ok(Logged(ns, "newest: Plainstrider, Creature, flags 2632"), "the log names the newest hit")
    end)

    T.case("hostile player in the recap but an NPC killing blow: the player gets a full kill", function()
        local ns = Setup()
        H.recap = {
            Hit("Creature-0-1", "Plainstrider", 10, 20, nil, 0xA48),
            Hit(KUH, "Kuh-ClassicBetaPvP2", -1, 60),
        }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(ns.db.deaths[1].killer.key, "Kuh Blam", "player credited")
        T.eq(ns.db.deaths[1].confidence, "exact", "full kill (author rule)")
    end)

    T.case("a hit with hidden flags counts when its GUID is a player of the other faction", function()
        local ns = Setup()
        H.recap = { Hit(LOKI, "Lokiju-ClassicBetaPvP2", 40) }
        _G.canaccessvalue = function(v) return v ~= HOSTILE_PLAYER end
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        _G.canaccessvalue = nil
        T.eq(#ns.db.deaths, 1, "the one-shot is recorded")
        T.eq(ns.db.deaths[1].killer.name, "Lokiju", "the killer")
        T.eq(ns.db.deaths[1].confidence, "exact", "from the recap")
        T.noErrors()
    end)

    T.case("a hit with hidden flags does not count from our own faction or an unknown race", function()
        for _, guid in ipairs({ "Player-6-DUEL", "Player-9-UNKNOWN" }) do
            local ns = Setup()
            H.guidInfo["Player-6-DUEL"] = { class = "WARRIOR", race = "Human", sex = 2, name = "Duelist" }
            H.recap = { Hit(guid, "Someone", 40) }
            _G.canaccessvalue = function(v) return v ~= HOSTILE_PLAYER end
            H.Fire("PLAYER_DEAD")
            H.Advance(0.3)
            _G.canaccessvalue = nil
            T.eq(#ns.db.deaths, 0, guid .. ": not reported")
            T.ok(Logged(ns, "Death not recorded: the death recap shows no enemy player (1 hit(s), newest: Someone, Player, flags hidden)"),
                guid .. ": the log says why")
        end
        T.noErrors()
    end)

    T.case("a same-faction (duel) source in the recap is ignored", function()
        local ns = Setup()
        H.guidInfo["Player-6-DUEL"] = { class = "WARRIOR", race = "Human", sex = 2, name = "Duelist" }
        H.recap = { Hit("Player-6-DUEL", "Duelist", 30) }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "no report")
        T.eq(ns.EnemyCache:PartialByGUID("Player-6-DUEL"), nil, "not cached")
    end)

    T.case("deaths inside instances are never reported", function()
        local ns = Setup()
        H.instance = { true, "arena" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        H.recap = { Hit(KUH, "Kuh-ClassicBetaPvP2", 40) }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "no report")
        T.ok(Logged(ns, "Paused in an instance (arena): deaths and kills here are not recorded"), "the log says it is paused")
    end)

    T.case("a newer death supersedes a pending one", function()
        local ns = Setup()
        H.Fire("PLAYER_DEAD")
        H.Fire("PLAYER_DEAD")
        H.recap = { Hit(KUH, "Kuh-ClassicBetaPvP2", 40) }
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 1, "only one report")
    end)

    local PRIEST, OTHER_PRIEST = "Player-4613-00C1A001", "Player-4613-00C1A002"
    local FALL = { event = "ENVIRONMENTAL_DAMAGE", sourceName = "Falling", overkill = 120, amount = 400,
        timestamp = 1790109611.265, currentHP = 280 }

    local function CharmSetup()
        H.playerAuras = {}
        _G.C_UnitAuras = { GetAuraDataByIndex = function(_, i) return H.playerAuras[i] end }
        return H.Boot({ client = "forever" })
    end

    local function Priest(unit, guid, name)
        H.units[unit] = { name = name, realm = "Blam", level = 40, class = "PRIEST", race = "Scourge",
            sex = 2, faction = "Horde", isPlayer = true, guid = guid }
        H.Fire("NAME_PLATE_UNIT_ADDED", unit)
    end

    local function Charm(sourceUnit)
        H.playerAuras = { { name = "Mind Control", spellId = 10912, sourceUnit = sourceUnit } }
        H.ns.MindControl:OnPlayerAura()
    end

    T.case("Mind Controlled off a cliff by a priest on a nameplate: his exact kill", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        Charm("nameplate2")
        H.recap = { FALL }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        local report = ns.db.deaths[1]
        T.eq(report.killer.key, "Mind Blam", "the priest")
        T.eq(report.confidence, "exact", "exact")
        T.noErrors()
    end)

    T.case("a caster with no unit token: the one enemy priest nearby, inferred", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        Charm(nil)
        H.recap = { FALL }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        local report = ns.db.deaths[1]
        T.eq(report.killer.key, "Mind Blam", "the priest")
        T.eq(report.confidence, "inferred", "inferred")
    end)

    T.case("two enemy priests nearby and no caster: no guess", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        Priest("nameplate3", OTHER_PRIEST, "Soul")
        Charm(nil)
        H.recap = { FALL }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "no report")
    end)

    T.case("a fall long after the Mind Control ended is not the priest's", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        Charm("nameplate2")
        H.playerAuras = {}
        H.ns.MindControl:OnPlayerAura()
        H.Advance(ns.MindControl.GRACE + 1)
        H.recap = { FALL }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "no report")
    end)

    T.case("other debuffs before a fall are not a PvP death", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        H.playerAuras = { { name = "Shadow Word: Pain", spellId = 10894, sourceUnit = "nameplate2" } }
        H.ns.MindControl:OnPlayerAura()
        H.recap = { FALL }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(#ns.db.deaths, 0, "no report")
    end)

    T.case("Mind Controlled with no death recap at all: still the priest's kill", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        Charm("nameplate2")
        H.recap = nil
        H.Fire("PLAYER_DEAD")
        for _ = 1, 4 do H.Advance(1) end
        T.eq(ns.db.deaths[1] and ns.db.deaths[1].killer.key, "Mind Blam", "the priest")
        T.noErrors()
    end)

    T.case("an aura update that adds no Mind Control and removes nothing is not read", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        H.playerAuras = { { name = "Mind Control", spellId = 10912, sourceUnit = "nameplate2" } }
        ns.MindControl:OnPlayerAura({ isFullUpdate = false, addedAuras = { { spellId = 10894 } } })
        T.eq(ns.MindControl:Report(H.clock), nil, "not read")
        ns.MindControl:OnPlayerAura({ isFullUpdate = false, addedAuras = { { spellId = 10912 } } })
        T.ok(ns.MindControl:Report(H.clock) ~= nil, "read when Mind Control is added")
    end)

    T.case("an aura update whose fields are secret is never tested, the auras are read", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        local ids = {}
        _G.issecretvalue = function(value) return value == false or value == ids end
        H.playerAuras = { { name = "Mind Control", spellId = 10912, sourceUnit = "nameplate2" } }
        ns.MindControl:OnPlayerAura({ isFullUpdate = false, updatedAuraInstanceIDs = ids })
        _G.issecretvalue = nil
        T.ok(ns.MindControl:Report(H.clock) ~= nil, "read")
        T.noErrors()
    end)

    T.case("secret spell IDs in combat: the game's charmed state decides, and a charm is never ended by a guess", function()
        local ns = CharmSetup()
        Priest("nameplate2", PRIEST, "Mind")
        local hidden = { 10912 }
        _G.issecretvalue = function(value) return value == hidden end
        H.playerAuras = { { name = "Mind Control", spellId = hidden } }
        _G.UnitIsCharmed = function() return true end
        ns.MindControl:OnPlayerAura()
        _G.UnitIsCharmed = nil
        ns.MindControl:OnPlayerAura()
        H.Advance(ns.MindControl.GRACE + 30)
        local report = ns.MindControl:Report(H.clock)
        _G.issecretvalue = nil
        T.ok(report ~= nil and report.killer.key == "Mind Blam", "still charmed: the lone priest")
        T.eq(report and report.confidence, "inferred", "a guess")
        T.noErrors()
    end)
end

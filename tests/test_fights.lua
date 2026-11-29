-- HH-165: only a proven fight (an attack, a hit, a heal on a fighter, a death) makes us a
-- fighter; a target alone never does.

return function(T, H)
    local GRIM = "Player-4613-00ABCDEF"

    local function Ids(from, to)
        local ids = {}
        for i = from, to do ids[#ids + 1] = string.format("E%07d", i) end
        return ids
    end

    local function Ping(ns, sender, enemyIds, proven)
        local record = ns.Protocol.EncodeHotspot(1429, H.serverTime - 5, 0.4, 0.6, enemyIds, nil, nil, nil, nil, proven)
        H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
    end

    local function Pings()
        local list = {}
        for _, m in ipairs(H.sent) do
            if m.message:find("^1AP:") then list[#list + 1] = m end
        end
        return list
    end

    -- In combat, an enemy in combat who has us targeted, then out of combat
    local function TargetedInCombat(ns)
        H.inCombat = true
        H.Fire("PLAYER_REGEN_DISABLED")
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 30, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = GRIM, inCombat = true }
        H.units.nameplate1target = H.units.player
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.Advance(5)
        H.Advance(10)
    end

    local function CombatEnds()
        H.inCombat = false
        H.units.nameplate1 = nil
        H.units.nameplate1target = nil
        H.Fire("PLAYER_REGEN_ENABLED")
        H.Advance(1)
        H.Advance(10)
    end

    T.case("Tanaris: an enemy who only targets us while mobs hit us makes no fighter and no ping", function()
        local ns = H.Boot({ client = "forever" })
        TargetedInCombat(ns)
        T.eq(#Pings(), 0, "no ping in combat")
        H.meterTaken = { { isMob = true, name = "Blisterpaw Hyena" } }
        CombatEnds()
        T.eq(#Pings(), 0, "the mob's hits prove nothing")
        T.ok(not ns.Fights:Proven(), "not proven")
        T.noErrors()
    end)

    T.case("Forever: a player's hit in the damage meter proves the fight when combat ends, and it is pinged then", function()
        local ns = H.Boot({ client = "forever" })
        TargetedInCombat(ns)
        T.eq(#Pings(), 0, "held back in combat")
        H.meterTaken = { { isMob = true }, { isMob = false } }
        CombatEnds()
        local pings = Pings()
        T.eq(#pings, 1, "pinged when combat ended")
        local record = select(3, ns.Protocol.Unpack(pings[1].message))[1]
        local ids, proven = select(5, ns.Protocol.DecodeHotspot(record)), select(10, ns.Protocol.DecodeHotspot(record))
        T.eq(ids[1], "00ABCDEF", "the enemy we saw")
        T.eq(proven, true, "a proven ping")
        T.noErrors()
    end)

    T.case("Forever: hits of a duel in that combat prove nothing; a secret value is no proof", function()
        local ns = H.Boot({ client = "forever" })
        TargetedInCombat(ns)
        H.Fire("DUEL_FINISHED")
        H.meterTaken = { { isMob = false } }
        CombatEnds()
        T.eq(#Pings(), 0, "a duel")

        _G.issecretvalue = function(value) return value == false end
        TargetedInCombat(ns)
        H.Advance(60)
        CombatEnds()
        _G.issecretvalue = nil
        T.eq(#Pings(), 0, "secret isMob")
        T.noErrors()
    end)

    T.case("Forever: our killing blow on an enemy player proves at once", function()
        local ns = H.Boot({ client = "forever" })
        H.Fire("PARTY_KILL", H.units.player.guid, GRIM)
        T.ok(ns.Fights:Proven(), "proven")
        H.Advance(16)
        T.ok(not ns.Fights:Proven(), "only for a while")
        H.Fire("PARTY_KILL", "Player-4613-00000002", GRIM)
        T.ok(not ns.Fights:Proven(), "someone else's kill")
        T.noErrors()
    end)

    T.case("Era: the combat log proves hits both ways and heals on a fighter, and names who fought", function()
        local ns = H.Boot({ client = "era" })
        local me, enemy, friend = H.units.player.guid, "Player-2-AAAA", "Player-3-BBBB"
        H.FireCLEU(1, "SWING_DAMAGE", false, enemy, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0,
            friend, "Mend-Firemaw", H.FLAGS_FRIENDLY_PLAYER, 0, 100, -1)
        T.ok(not ns.Fights:Proven(), "a fight of others is not ours")
        T.ok(ns.Fights:IsProven(enemy) and ns.Fights:IsProven(friend), "but both are named")
        H.FireCLEU(1, "SPELL_HEAL", false, me, "Vati", 0x511, 0, friend, "Mend-Firemaw", H.FLAGS_FRIENDLY_PLAYER, 0,
            2061, "Flash Heal", 2, 300, 0, 0, false)
        T.ok(ns.Fights:Proven(), "our heal on a fighter")

        H.Advance(16)
        H.FireCLEU(1, "SPELL_AURA_APPLIED", false, enemy, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0,
            me, "Vati", 0x511, 0, 1833, "Cheap Shot", 1, "DEBUFF")
        T.ok(ns.Fights:Proven(), "a stun on us")

        H.Advance(16)
        H.FireCLEU(1, "SPELL_AURA_APPLIED", false, enemy, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0,
            enemy, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0, 2983, "Sprint", 1, "BUFF")
        T.ok(not ns.Fights:Proven(), "an enemy's buff on himself is nothing")
        H.FireCLEU(1, "SWING_DAMAGE", false, "Creature-0-1", "Boar", H.FLAGS_HOSTILE_NPC, 0,
            me, "Vati", 0x511, 0, 30, -1)
        T.ok(not ns.Fights:Proven(), "a mob's hit is nothing")
        H.FireCLEU(1, "RANGE_MISSED", false, me, "Vati", 0x511, 0, enemy, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0,
            75, "Auto Shot", 1, "DODGE")
        T.ok(ns.Fights:Proven(), "our dodged shot is an attack")
        T.noErrors()
    end)

    T.case("a party member who fights there keeps us quiet at any distance; a raid member only in range", function()
        local ns = H.Boot({ client = "forever" })
        H.units.party1 = { name = "Vieta Theory", isPlayer = true, inCombat = true, inRange = false }
        Ping(ns, "Vieta Theory", Ids(1, 3), true)
        T.ok(not H.Printed("Skirmish"), "our party: Vieta's fight is ours, also on a corpse run apart")

        ns = H.Boot({ client = "forever" })
        H.units.raid7 = { name = "Vieta Theory", isPlayer = true, inCombat = true, inRange = true }
        Ping(ns, "Vieta Theory", Ids(1, 3), true)
        T.ok(not H.Printed("Skirmish"), "a raid member next to us")

        ns = H.Boot({ client = "forever" })
        H.units.raid7 = { name = "Vieta Theory", isPlayer = true, inCombat = true, inRange = false }
        Ping(ns, "Vieta Theory", Ids(1, 3), true)
        T.ok(H.Printed("Skirmish"), "a raid member far away: their fight is news")
        T.noErrors()
    end)

    T.case("an enemy in combat targeting an enemy who fights us (a healer) fights too", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.units.nameplate1 = { name = "Grim", realm = "Reaper", level = 30, class = "ROGUE", race = "Orc",
            faction = "Horde", isPlayer = true, guid = GRIM, inCombat = true }
        H.units.nameplate1target = H.units.player
        H.units.nameplate2 = { name = "Mend", realm = "Reaper", level = 30, class = "PRIEST", race = "Undead",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00C0FFEE", inCombat = true }
        H.units.nameplate2target = H.units.nameplate1
        local fighting, idle = ns.Hotspots.ScanFighters()
        T.eq(fighting, 2, "the Rogue and his healer")
        T.eq(idle, 0, "nobody idle")
        H.units.nameplate1target = nil
        H.Advance(16)
        fighting = ns.Hotspots.ScanFighters()
        T.eq(fighting, 0, "a healer of nobody fighting us is no fighter")
        T.noErrors()
    end)

    T.case("Forever: the meter is read at once when combat ends, so a new fight right after loses nothing", function()
        local ns = H.Boot({ client = "forever" })
        TargetedInCombat(ns)
        H.meterTaken = { { isMob = false } }
        H.inCombat = false
        H.Fire("PLAYER_REGEN_ENABLED")
        T.ok(ns.Fights:Proven(), "proven before any delay")
        H.inCombat = true
        H.Fire("PLAYER_REGEN_DISABLED")
        H.Advance(10)
        T.eq(#Pings(), 1, "the fight was pinged")
        T.noErrors()
    end)

    T.case("Forever: our killer is proven in the war, our ally seen only by target is not, other enemies cannot tell", function()
        local ns = H.Boot({ client = "forever" })
        local seen
        ns.Events:Register("HH_PVP_SEEN", function(_, _, fighters) seen = fighters end, "Test")
        H.units.party1 = { name = "Vieta Theory", isPlayer = true, inCombat = true, inRange = true,
            faction = "Alliance", guid = "Player-4613-0000000A" }
        H.units.party1target = { name = "Mend", realm = "Reaper", level = 30, class = "PRIEST", race = "Undead",
            faction = "Horde", isPlayer = true, guid = "Player-4613-00C0FFEE", inCombat = true }
        H.units.nameplate2 = H.units.party1target
        H.units.nameplate2target = H.units.party1
        TargetedInCombat(ns)
        T.eq(seen, nil, "held back")
        ns.DeathReports:Record({ killer = { key = "Grim Reaper", name = "Grim Reaper", guid = GRIM, level = 30 },
            mapID = 1429, x = 0.5, y = 0.5 }, "deathrecap")
        local marks, keys = {}, {}
        for _, fighter in ipairs(seen or {}) do
            marks[fighter.key] = fighter.proven
            keys[fighter.key] = true
        end
        T.ok(keys["Mend Reaper"], "the other enemy is in the war")
        T.eq(marks["Vati Guda"], true, "we died: proven")
        T.eq(marks["Grim Reaper"], true, "our killer")
        T.eq(marks["Vieta Theory"], false, "our ally, only targeting")
        T.eq(marks["Mend Reaper"], nil, "another enemy: nobody can tell on Forever")
        T.noErrors()
    end)

    T.case("Era: a duel pet's bite proves nothing; the same bite outside a duel does", function()
        local ns = H.Boot({ client = "era" })
        local function Bite()
            H.FireCLEU(1, "SWING_DAMAGE", false, "Pet-0-1", "Wolf", H.FLAGS_HOSTILE_PET, 0,
                H.units.player.guid, "Vati", 0x511, 0, 40, -1)
        end
        ns.Duels:OnDuelRequested("Hunt-Firemaw")
        ns.Duels:OnOwnDuelStart()
        Bite()
        T.ok(not ns.Fights:Proven(), "in our duel")
        ns.Duels:OnDuelFinished()
        Bite()
        T.ok(ns.Fights:Proven(), "no duel: an enemy pet")
        T.noErrors()
    end)

    T.case("HH-167: an alert needs a fight in the last minute, and names only the enemies of the last two", function()
        local ns = H.Boot({ client = "forever" })
        local function PingAt(sender, ids, ago, names)
            local record = ns.Protocol.EncodeHotspot(1429, H.serverTime - ago, 0.4, 0.6, ids, names, nil, nil, nil, true)
            H.Deliver(ns.Protocol.Pack("A", "P", { record }), sender)
        end
        PingAt("Vieta Theory", Ids(1, 3), 90)
        T.ok(not H.Printed("Skirmish"), "a fight seen 90 s ago is no news")
        PingAt("Kira Dawn", Ids(4, 5), 150, { { name = "Mr Munch", class = "SHAMAN", level = 58 } })
        PingAt("Kira Dawn", Ids(4, 5), 2, { { name = "Eloria Talador", class = "PRIEST", level = 47 } })
        T.ok(H.Printed("Skirmish"), "a fresh fight there is")
        T.ok(H.Printed("Eloria Talador"), "the enemy fighting now is named")
        T.ok(not H.Printed("Mr Munch"), "one gone for over two minutes is not")
        T.noErrors()
    end)

    T.case("pings say proven with a '!' that older clients skip", function()
        local P = H.Boot({ client = "era" }).Protocol
        local record = P.EncodeHotspot(1429, 1780000000, 0.5, 0.5, { "00ABCDEF" }, nil, nil, { "A0000001" }, { a = 1, e = 1 }, true)
        local _, _, _, _, ids, _, _, allies, counts, proven = P.DecodeHotspot(record)
        T.eq(#ids, 1, "one enemy, the mark is no id")
        T.eq(allies[1], "A0000001", "allies")
        T.eq(counts.a, 1, "counts")
        T.eq(proven, true, "proven")
        T.eq(select(10, P.DecodeHotspot(P.EncodeHotspot(1429, 1780000000, 0.5, 0.5, { "00ABCDEF" }))), nil, "older pings")
    end)
end

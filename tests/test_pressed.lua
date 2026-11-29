-- HH-166: Pressed, the victim already low (50% HP or less at the enemy's first hit) or
-- fighting mobs (a mob's hit within 10 s before it or during the fight).

return function(T, H)
    local ME = "Player-1-00000001"
    local GANK, MOB = "Player-2-AAAA", "Creature-0-1"

    T.case("the tag: low HP, mobs or both, after any verdict; unknown or high HP is no tag", function()
        local C = H.Boot({ client = "era" }).Classify
        T.eq(C.Pressed(nil, false), nil, "nothing known")
        T.eq(C.Pressed(80, false), nil, "high HP, no mobs")
        T.eq(C.Pressed(19.6, false).hp, 20, "rounded")
        T.eq(C.Pressed(80, true).hp, nil, "only mobs")
        T.eq(C.PressedText({ hp = 20, mobs = true }), "|cffffa040Pressed|r (20% HP, mobs)", "both")
        T.eq(C.PressedText({ mobs = true }), "|cffffa040Pressed|r (mobs)", "mobs")
        T.eq(C.PressedText({ hp = 70 }), nil, "70% is no Pressed")
        local report = { killer = { key = "K-Stonespine", level = 60 }, victim = { level = 60 }, assists = {},
            pressed = { hp = 35 } }
        T.eq(C.ReportLabel(report), "Even levels · |cffffa040Pressed|r (35% HP)", "after the verdict")
    end)

    T.case("the death report carries it to other clients, older clients skip it", function()
        local P = H.Boot({ client = "era" }).Protocol
        local report = { t = 1790000000, victim = { key = "Vati-Firemaw", level = 30 }, mapID = 1429, x = 0.5, y = 0.5,
            confidence = "exact", killer = { key = "Gank-Stonespine", level = 31 }, assists = {}, helpers = 2,
            pressed = { hp = 20, mobs = true } }
        local decoded = P.DecodeDeath(P.EncodeDeath(report))
        T.eq(decoded.pressed.hp, 20, "HP")
        T.eq(decoded.pressed.mobs, true, "mobs")
        T.eq(decoded.helpers, 2, "helpers still last")
        T.eq(#decoded.assists, 0, "no assist made of it")
        report.pressed, report.helpers = { mobs = true }, nil
        decoded = P.DecodeDeath(P.EncodeDeath(report))
        T.eq(decoded.pressed.mobs, true, "mobs alone")
        T.eq(decoded.pressed.hp, nil, "no HP")
        report.pressed = nil
        T.eq(P.DecodeDeath(P.EncodeDeath(report)).pressed, nil, "not pressed")
    end)

    T.case("Era: low HP and a mob's hit before the ganker's first hit, from the combat log", function()
        local ns = H.Boot({ client = "era" })
        H.guidInfo[GANK] = { class = "ROGUE", race = "Orc", sex = 2, name = "Gank", realm = "Stonespine" }
        H.units.player.health, H.units.player.healthMax = 10, 100
        H.FireCLEU(1, "SWING_DAMAGE", false, MOB, "Hyena", H.FLAGS_HOSTILE_NPC, 0, ME, "Vati", 0x511, 0, 20, -1)
        H.clock = H.clock + 5
        H.FireCLEU(1, "SWING_DAMAGE", false, GANK, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0, ME, "Vati", 0x511, 0, 10, -1)
        H.units.player.health = 60
        H.FireCLEU(1, "SWING_DAMAGE", false, GANK, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0, ME, "Vati", 0x511, 0, 70, 10)
        H.Fire("PLAYER_DEAD")
        local report = ns.db.deaths[1]
        T.eq(report.pressed.hp, 20, "HP before his first hit")
        T.eq(report.pressed.mobs, true, "the hyena 5 s before")
        T.ok(H.Printed("Pressed"), "said in chat")
    end)

    T.case("Era: a ganker who starts on us at full HP with no mob is no Pressed", function()
        local ns = H.Boot({ client = "era" })
        H.FireCLEU(1, "SWING_DAMAGE", false, MOB, "Hyena", H.FLAGS_HOSTILE_NPC, 0, ME, "Vati", 0x511, 0, 20, -1)
        H.clock = H.clock + 30
        H.FireCLEU(1, "SWING_DAMAGE", false, GANK, "Gank-Stonespine", H.FLAGS_HOSTILE_PLAYER, 0, ME, "Vati", 0x511, 0, 90, 10)
        H.Fire("PLAYER_DEAD")
        T.eq(ns.db.deaths[1].pressed, nil, "the mob was long before, HP full")
    end)

    T.case("Forever: the recap's HP counts only when an older entry shows the fight's start", function()
        local function Entry(guid, flags, currentHP, timestamp, overkill)
            return { event = "SWING_DAMAGE", sourceGUID = guid, sourceName = guid, sourceFlags = flags,
                overkill = overkill or -1, amount = 10, timestamp = timestamp, currentHP = currentHP }
        end
        local KUH = "Player-4613-00A96B33"
        local ns = H.Boot({ client = "forever" })
        H.recap = {
            Entry(KUH, 66888, 20, 1790000010, 5),
            Entry(KUH, 66888, 30, 1790000008),
            Entry("Creature-0-1", 0xA48, 40, 1790000001),
        }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(ns.db.deaths[1].pressed.hp, 30, "30% before his first hit")
        T.eq(ns.db.deaths[1].pressed.mobs, true, "the mob 7 s before")

        ns = H.Boot({ client = "forever" })
        H.recap = { Entry(KUH, 66888, 20, 1790000010, 5), Entry(KUH, 66888, 30, 1790000008) }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        T.eq(ns.db.deaths[1].pressed, nil, "his first hit may be older than the recap: unknown")
    end)

    T.case("a Pressed kill earns no Gunslinger", function()
        local ns = H.Boot({ client = "era" })
        local T0 = 1790000000
        local function Report(minutes, victim, pressed)
            return { id = victim .. ":" .. (T0 + minutes * 60), t = T0 + minutes * 60,
                victim = { key = victim, level = 40 }, killer = { key = "Gank-Stonespine", level = 40 },
                assists = {}, confidence = "exact", pressed = pressed }
        end
        local entry = ns.RulesEngine.Compute({
            Report(0, "A-Firemaw", { mobs = true }), Report(10, "B-Firemaw", { hp = 20 }), Report(20, "C-Firemaw"),
        }, T0 + 21 * 60)["Gank-Stonespine"]
        T.eq(entry.badges.gunslinger, nil, "1 fair of 3")
        entry = ns.RulesEngine.Compute({ Report(0, "A-Firemaw"), Report(10, "B-Firemaw"), Report(20, "C-Firemaw", { hp = 20 }) },
            T0 + 21 * 60)["Gank-Stonespine"]
        T.eq(entry.badges.gunslinger, true, "2 fair of 3")
    end)

    T.case("the bounty dialog starts on 'mobs' after a death Pressed by mobs, Camped wins over it", function()
        local ns = H.Boot({ client = "era" })
        local function Death(minutes, pressed)
            local t = H.serverTime - 3600 + minutes * 60
            ns.db.deaths[#ns.db.deaths + 1] = { id = "Vati-Firemaw:" .. t, t = t, victim = { key = "Vati-Firemaw", level = 30 },
                killer = { key = "Grim-Stonespine", level = 30 }, assists = {}, pressed = pressed }
        end
        Death(0, { mobs = true })
        T.eq(ns.Bounties.REASONS[ns.BountyDialog.DefaultReason("Grim-Stonespine")], "mobs", "Pressed by mobs")
        Death(3, { mobs = true })
        T.eq(ns.Bounties.REASONS[ns.BountyDialog.DefaultReason("Grim-Stonespine")], "camped", "camped too")
        T.eq(ns.Bounties.REASONS[ns.BountyDialog.DefaultReason("Other-Stonespine")], "camped", "no death to him")
    end)
end

-- HH-180: Vendetta (Rules/Vendetta.lua). Who gets one, how long it runs, what ends it,
-- and where it shows: the alert, the nameplate mark, the tooltip line and My deaths.
-- Made-up players only.

return function(T, H)
    local DAY = 86400

    local function Settle()
        H.Advance(1)
        for _ = 1, 20 do H.Advance(0) end
    end

    local function Enemy(key, overrides)
        local enemy = { key = key, name = key, level = 30, class = "ROGUE", race = "Orc", faction = "Horde" }
        for k, v in pairs(overrides or {}) do enemy[k] = v end
        return enemy
    end

    local function Death(ns, killer, assists, t)
        ns.db.deaths[#ns.db.deaths + 1] = { id = "Vati-Firemaw:" .. t, t = t, victim = { key = "Vati-Firemaw" },
            killer = killer, assists = assists or {}, mapID = 1429, confidence = "exact" }
        ns.Vendetta:Invalidate()
    end

    local function Outlaw(name)
        return {
            name = name, realm = "Firemaw", faction = "horde", class = "rogue", race = "undead", sex = 2, level = 34,
            rank = "most_wanted", kills = 31, badges = {},
            wanted_since = H.serverTime - 7200, wanted_until = H.serverTime + DAY,
            last_kill_at = H.serverTime - 3600, times_wanted = 1, times_caught = 0, kill_count = 31, coward_kills = 0,
        }
    end

    local function Boot()
        H.serverTime = H.serverTime or 1780000000
        local world = { generated_at = H.serverTime - 60, wanted = { Outlaw("Gorvash") } }
        local ns = H.Boot({ client = "era", siteData = { format_version = 1, generated_at = H.serverTime - 60,
            worlds = { ["era|eu|Firemaw"] = world } } })
        Settle()
        return ns
    end

    local function Ids(all)
        local ids = {}
        for id in pairs(all) do ids[#ids + 1] = id end
        table.sort(ids)
        return table.concat(ids, ",")
    end

    T.case("the killer and everyone who hit us get a Vendetta, accomplices do not", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), {
            Enemy("Sneak-Stonespine"),
            Enemy("Healer-Stonespine", { accomplice = true }),
        }, H.serverTime - 600)
        T.eq(Ids(ns.Vendetta:All()), "Brute-Stonespine,Sneak-Stonespine", "killer and the assist who hit us")
        local parts = ns.Vendetta.Participants(ns.db.deaths[1])
        T.eq(#parts, 2, "two who hit us")
        T.eq(parts[1].killingBlow, true, "the killer first, with the killing blow")
        T.eq(parts[2].killingBlow, false, "then the assist")
        T.noErrors()
    end)

    T.case("a Vendetta runs 30 days after their last hit, and a new death starts it again", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), {}, H.serverTime - 31 * DAY)
        T.eq(ns.Vendetta:For("Brute-Stonespine"), nil, "over after 30 days")
        Death(ns, Enemy("Sneak-Stonespine"), { Enemy("Brute-Stonespine") }, H.serverTime - 29 * DAY)
        T.ok(ns.Vendetta:For("Brute-Stonespine") ~= nil, "an assist 29 days ago still runs")
        T.ok(ns.Vendetta:For("Brute-Stonespine", nil, H.serverTime + 2 * DAY) == nil, "and ends at 30 days")
        T.noErrors()
    end)

    T.case("bringing them down ends the Vendetta, solo or with our group; only theirs", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), { Enemy("Sneak-Stonespine") }, H.serverTime - 600)
        H.printed = {}
        ns.Justice:OnEnemyKilled("Brute-Stonespine", nil, "combatlog")
        T.eq(ns.Vendetta:For("Brute-Stonespine"), nil, "ended by our kill")
        T.ok(ns.Vendetta:For("Sneak-Stonespine") ~= nil, "the other one runs on")
        T.ok(H.Printed("Vendetta served.*Brute"), "Vendetta served in chat")
        T.ok(#H.centerTexts > 0, "and as center text")
        ns.Justice:OnEnemyKilled("Sneak-Stonespine", nil, "combatlog", "Friend-Firemaw")
        T.eq(ns.Vendetta:For("Sneak-Stonespine"), nil, "ended by a group member's kill")
        H.serverTime = H.serverTime + 60
        Death(ns, Enemy("Brute-Stonespine"), {}, H.serverTime)
        T.ok(ns.Vendetta:For("Brute-Stonespine") ~= nil, "a new death starts it again")
        T.noErrors()
    end)

    T.case("instances are ignored: a kill there ends nothing", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), {}, H.serverTime - 600)
        H.instance = { true, "pvp" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        ns.Justice:OnEnemyKilled("Brute-Stonespine", nil, "combatlog")
        H.instance = { false, "none" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        T.ok(ns.Vendetta:For("Brute-Stonespine") ~= nil, "still running")
        T.noErrors()
    end)

    T.case("Forever: a given-name honor line names our one Vendetta with that name", function()
        local ns = H.Boot({ client = "forever" })
        Settle()
        ns.db.deaths[#ns.db.deaths + 1] = { id = "Vati Guda:1", t = H.serverTime - 600, victim = { key = "Vati Guda" },
            killer = Enemy("Grim Tusk"), assists = {}, mapID = 1429, confidence = "exact" }
        ns.Vendetta:Invalidate()
        T.eq(ns.Justice.HonorVictim("Grim"), "Grim Tusk", "the Vendetta's key")
        T.noErrors()
    end)

    T.case("seen: a soft alert once every 5 minutes, off with its setting", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), {}, H.serverTime - 7200)
        local record = { key = "Brute-Stonespine", level = 30, class = "ROGUE", race = "Orc" }
        H.printed = {}
        ns.Sighting:OnEnemySeen(record, "target")
        T.ok(H.Printed("VENDETTA.*Brute.*hit you 2 h"), "the chat line, with when they hit us")
        H.printed = {}
        ns.Sighting:OnEnemySeen(record, "target")
        T.ok(not H.Printed("VENDETTA"), "not again within 5 minutes")
        H.Advance(301)
        ns.Sighting:OnEnemySeen(record, "target")
        T.ok(H.Printed("VENDETTA"), "again after 5 minutes")
        H.printed = {}
        H.Advance(301)
        ns.db.settings.alerts.vendetta = false
        ns.Sighting:OnEnemySeen(record, "target")
        T.ok(not H.Printed("VENDETTA"), "off")
        T.noErrors()
    end)

    T.case("a WANTED Vendetta: one alert, the WANTED one with Vendetta added", function()
        local ns = Boot()
        Death(ns, Enemy("Gorvash-Firemaw", { race = "Scourge" }), {}, H.serverTime - 600)
        H.printed = {}
        ns.Sighting:OnEnemySeen({ key = "Gorvash-Firemaw", level = 34, class = "ROGUE", race = "Scourge" }, "target")
        local lines = 0
        for _, line in ipairs(H.printed) do
            if line:find("spotted") then lines = lines + 1 end
        end
        T.eq(lines, 1, "one alert")
        T.ok(H.Printed("WANTED.*Gorvash.*Vendetta"), "WANTED, with Vendetta")
        T.noErrors()
    end)

    T.case("a bully Vendetta with bully alerts off still gets the Vendetta alert", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), {}, H.serverTime - 600)
        ns.Sighting.BullyEntry = function() return { id = "Brute-Stonespine", cowardKills = 3 } end
        ns.db.settings.alerts.shame = false
        H.printed = {}
        ns.Sighting:OnEnemySeen({ key = "Brute-Stonespine", level = 30, class = "ROGUE", race = "Orc" }, "target")
        T.ok(H.Printed("VENDETTA.*Brute"), "the Vendetta alert")
        T.ok(not H.Printed("BULLY"), "no bully alert")
        T.noErrors()
    end)

    T.case("the red mark on nameplates and the tooltip line", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), {}, H.serverTime - 600)
        local plates = {}
        _G.C_NamePlate = {
            GetNamePlateForUnit = function(unit) return plates[unit] end,
            GetNamePlates = function() return {} end,
        }
        H.units.nameplate1 = { name = "Brute", realm = "Stonespine", class = "ROGUE", faction = "Horde", isPlayer = true }
        H.units.nameplate2 = { name = "Stranger", realm = "Stonespine", class = "ROGUE", faction = "Horde", isPlayer = true }
        for i = 1, 2 do
            local plate = _G.CreateFrame("Frame")
            plate.namePlateUnitToken = "nameplate" .. i
            plates["nameplate" .. i] = plate
            H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i)
        end
        local mark = rawget(plates.nameplate1, "hhBadges") and plates.nameplate1.hhBadges.vendetta
        T.ok(mark ~= nil and mark:IsShown(), "the mark on our Vendetta")
        T.ok(mark.texture:find("swords$") ~= nil, "crossed swords")
        T.eq(rawget(plates.nameplate2, "hhBadges"), nil, "nobody else")
        local line = ns.TooltipLine.VendettaLine("nameplate1")
        T.ok(line ~= nil and line[1]:find("Vendetta · hit you 10 min ago", 1, true) ~= nil, "the tooltip line")
        T.eq(ns.TooltipLine.VendettaLine("nameplate2"), nil, "no line for others")
        ns.db.settings.vendettaMarks = false
        ns.Nameplates:Update("nameplate1")
        T.ok(not mark:IsShown(), "marks off")
        _G.C_NamePlate = nil
        T.noErrors()
    end)

    T.case("My deaths: a click opens the death with everyone who hit us, a second click closes it", function()
        local ns = Boot()
        Death(ns, Enemy("Brute-Stonespine"), { Enemy("Sneak-Stonespine"), Enemy("Healer-Stonespine", { accomplice = true }) },
            H.serverTime - 600)
        local M = ns.MainWindow
        local rows = M.Rows("deaths")
        T.eq(#rows, 1, "closed: the death only")
        T.ok(rows[1].name:find("swords", 1, true) ~= nil, "the killer's Vendetta mark")
        M:OnRowClick(rows[1])
        rows = M.Rows("deaths")
        T.eq(#rows, 3, "open: the killer and the assist under it")
        T.eq(rows[2].kind, ns.L.DEATH_KILLING_BLOW, "the killing blow first")
        T.eq(rows[3].kind, ns.L.DEATH_HIT_YOU, "then who hit us")
        T.eq(rows[3].id, "Sneak-Stonespine", "a click opens their poster")
        T.ok(rows[3].name:find("Sneak", 1, true) ~= nil and rows[3].name:find("swords", 1, true) ~= nil, "with their mark")
        ns.Justice:OnEnemyKilled("Sneak-Stonespine", nil, "combatlog")
        rows = M.Rows("deaths")
        T.ok(rows[3].name:find("swords", 1, true) == nil, "no mark once ended")
        T.eq(#M.Rows("deaths", nil, nil, nil, "brute"), 3, "a search keeps them under their death")
        M:OnRowClick(rows[1])
        T.eq(#M.Rows("deaths"), 1, "closed again")
        T.noErrors()
    end)

    T.case("deaths the website brought back count at once, not after the cache runs out", function()
        local ns = Boot()
        T.eq(ns.Vendetta:For("Brute-Stonespine"), nil, "none yet")
        T.eq(next(ns.Vendetta:All()), nil, "counted and cached")
        ns.db.deaths[#ns.db.deaths + 1] = { id = "Vati-Firemaw:1", t = H.serverTime - 600, victim = { key = "Vati-Firemaw" },
            killer = Enemy("Brute-Stonespine"), assists = {}, mapID = 1429, confidence = "exact", origin = "website" }
        ns.Events:Fire("HH_WEBSITE_RESTORED")
        T.ok(ns.Vendetta:For("Brute-Stonespine") ~= nil, "running")
        T.noErrors()
    end)
end

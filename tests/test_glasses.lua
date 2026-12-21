-- Raise a glass to a catch (Sync/Glasses.lua): any HeadHunter, one per catch, never to
-- their own, shared with the others, and the website's count when it is larger.
-- Made-up players only.

return function(T, H)
    local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
    local function Wait(seconds)
        for _ = 1, seconds do H.Advance(1) end
    end

    -- A catch of Grim Reaper by `hunter` (another HeadHunter by default)
    local function Catch(ns, hunter)
        local t = H.serverTime - 60
        return ns.Justice:Add({ id = "Grim Reaper:" .. t, outlaw = "Grim Reaper", t = t, mapID = 1436,
            killer = hunter or "Kestrel Vane", hunter = hunter or "Kestrel Vane" }, "peer", hunter or "Kestrel Vane")
    end

    -- Every HeadHunter card shown (UI/Toast.lua)
    local function Cards(ns)
        local shown = {}
        local show = ns.Toast.Show
        ns.Toast.Show = function(toast, notice)
            shown[#shown + 1] = notice
            return show(toast, notice)
        end
        return shown
    end

    local function Sent()
        local found = 0
        for _, m in ipairs(H.sent) do
            if m.message:find("Y:", 1, true) or m.message:find("|Y|", 1, true) then found = found + 1 end
        end
        return found
    end

    T.case("protocol: a glass from the popup says so; older 4-field glasses still read", function()
        local P = H.Boot({ client = "forever" }).Protocol
        local g = P.DecodeGlass(P.EncodeGlass({ outlaw = "Grim Reaper", caughtAt = 100, t = 160, by = "Rowan Ash", popup = true }))
        T.eq(g.popup, true, "from the popup")
        T.eq(g.by, "Rowan Ash", "by")
        T.eq(P.DecodeGlass(P.EncodeGlass({ outlaw = "Grim Reaper", caughtAt = 100, t = 160, by = "Rowan Ash" })).popup, nil,
            "from the list")
        T.eq(P.DecodeGlass("Grim Reaper;2s;4g"), nil, "broken")
    end)

    T.case("protocol: a catch carries the hunter's level; one without it still reads", function()
        local P = H.Boot({ client = "forever" }).Protocol
        local who = { class = "HUNTER", race = "Dwarf", faction = "Alliance", sex = 3, level = 42 }
        local _, _, _, killer, read = P.DecodeJustice(P.EncodeJustice("Grim Reaper", 100, 1436, "Kestrel Vane", who))
        T.eq(killer, "Kestrel Vane", "the hunter")
        T.eq(read.level, 42, "level")
        T.eq(read.class, "HUNTER", "class")
        local old = P.EncodeJustice("Grim Reaper", 100, 1436, "Kestrel Vane", { class = "HUNTER", race = "Dwarf",
            faction = "Alliance", sex = 3 })
        T.eq(select(5, P.DecodeJustice(old)).level, nil, "no level")
    end)

    T.case("HH-169: a bounty kill says so, with the gold it claims; a WANTED catch with a bounty too", function()
        local ns = H.Boot({ client = "forever" })
        local t = H.serverTime - 60
        ns.db.posters["Rowena Ash:" .. (t - 600)] = { id = "Rowena Ash:" .. (t - 600), owner = "Rowena Ash",
            target = "Grim Reaper", reason = 1, gold = 120000, ["until"] = t + 86400, t = t - 600 }
        local cards = Cards(ns)

        local catch = Catch(ns)
        T.eq(catch.hunted, false, "not WANTED at the catch")
        T.eq(catch.bountyGold, 120000, "the poster it claims")
        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(cards[1].heading, "BOUNTY", "a bounty kill")
        T.eq(cards[1].text, "Brought down by Kestrel Vane, who claims a 12" .. GOLD .. " bounty", "the gold claimed")
        local row = ns.MainWindow.Rows("busted")[1]
        T.ok(row.name:find("UI-GoldIcon", 1, true) ~= nil, "the coin in Busted")
        T.ok(not row.name:find("Textures\\mark", 1, true), "not the WANTED mark")
        T.ok(table.concat(row.tooltip, " "):find("12" .. GOLD .. " bounty claimed", 1, true) ~= nil, "and why")

        ns = H.Boot({ client = "forever" })
        ns.db.posters["Rowena Ash:" .. (t - 600)] = { id = "Rowena Ash:" .. (t - 600), owner = "Rowena Ash",
            target = "Grim Reaper", reason = 1, gold = 120000, ["until"] = t + 86400, t = t - 600 }
        cards = Cards(ns)
        catch = ns.Justice:Add({ id = "Grim Reaper:" .. t, outlaw = "Grim Reaper", t = t, mapID = 1436,
            killer = "Kestrel Vane", hunter = "Kestrel Vane", hunted = true }, "peer", "Kestrel Vane")
        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(cards[1].heading, "WANTED", "a WANTED catch")
        T.eq(cards[1].text, "Busted by Kestrel Vane, who claims a 12" .. GOLD .. " bounty", "with its bounty")

        ns = H.Boot({ client = "forever" })
        cards = Cards(ns)
        catch = Catch(ns)
        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(cards[1].text, "Busted by Kestrel Vane", "no poster known: as before")

        ns = H.Boot({ client = "forever" })
        ns.db.posters["Rowena Ash:" .. (t - 600)] = { id = "Rowena Ash:" .. (t - 600), owner = "Rowena Ash",
            target = "Grim Reaper", reason = 1, gold = 120000, ["until"] = t + 86400, t = t - 600 }
        for _, origin in ipairs({ "relay", ns.SiteData.ORIGIN }) do
            catch = ns.Justice:Add({ id = "Grim Reaper:" .. t .. origin, outlaw = "Grim Reaper", t = t, mapID = 1436,
                killer = "Kestrel Vane", hunter = "Kestrel Vane" }, origin, "Kestrel Vane")
            T.eq(catch.hunted, nil, origin .. ": WANTED then is not known, so not noted")
            T.eq(catch.bountyGold, nil, origin .. ": no gold claimed")
            T.ok(not ns.Justice.IsBountyKill(catch), origin .. ": shown as before")
        end
        T.noErrors()
    end)

    T.case("a peer's bust: a popup asks to raise a glass, and that glass counts for the Barflies", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns)
        local cards = Cards(ns)
        H.inCombat = true
        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(#cards, 0, "not in combat")
        H.Advance(ns.JusticeAlerts.GLASS_WAIT + 5)
        H.inCombat = false
        H.Fire("PLAYER_REGEN_ENABLED")
        T.eq(#cards, 0, "too late after the fight: dropped")

        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(#cards, 1, "the HeadHunter card")
        T.eq(ns.Toast:IsShown(), true, "on show")
        T.eq(#H.popups, 0, "not the game's popup")
        T.eq(cards[1].title, "Grim Reaper", "the outlaw on the poster")
        T.eq(cards[1].stamp, "BUSTED", "the red stamp")
        T.ok(cards[1].text:find("Busted by Kestrel Vane", 1, true) ~= nil, cards[1].text)
        ns.Toast:Accept()
        T.eq(ns.Toast:IsShown(), false, "closed by the button")
        local mine
        for _, g in ns.Glasses:All() do mine = g end
        T.eq(mine.popup, true, "raised from the popup")

        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(#cards, 1, "not again once raised")
        T.noErrors()
    end)

    T.case("five busts in a minute: one glass popup, the next after the gap (3 to 15 min)", function()
        local ns = H.Boot({ client = "forever" })
        local cards = Cards(ns)
        for i = 1, 5 do
            local t = H.serverTime - i
            local catch = ns.Justice:Add({ id = "Outlaw" .. i .. " Smith:" .. t, outlaw = "Outlaw" .. i .. " Smith", t = t,
                killer = "Kestrel Vane", hunter = "Kestrel Vane" }, "peer", "Kestrel Vane")
            ns.JusticeAlerts:AskGlass(catch, "Outlaw" .. i)
            H.Advance(10)
        end
        T.eq(#cards, 1, "one card for five busts")
        T.eq(ns.JusticeAlerts.GlassGap(), 300, "5 minutes by default")
        ns.db.settings.alerts.glassPopupGap = 1
        T.eq(ns.JusticeAlerts.GlassGap(), 180, "at least 3")
        ns.db.settings.alerts.glassPopupGap = 60
        T.eq(ns.JusticeAlerts.GlassGap(), 900, "at most 15")
        ns.db.settings.alerts.glassPopupGap = 5
        H.Advance(300)
        local t = H.serverTime - 1
        local later = ns.Justice:Add({ id = "Late Gank:" .. t, outlaw = "Late Gank", t = t, killer = "Kestrel Vane",
            hunter = "Kestrel Vane" }, "peer", "Kestrel Vane")
        ns.JusticeAlerts:AskGlass(later, "Late")
        T.eq(#cards, 2, "after the gap: the next one")
        T.noErrors()
    end)

    T.case("/hh dev glass: the popup at once, and a test glass is never saved or sent", function()
        local ns = H.Boot({ client = "forever" })
        _G.HeadHunter_Dev = {}
        local cards = Cards(ns)
        H.Slash("dev glass")
        T.eq(#cards, 1, "the card")
        T.eq(cards[1].title, "Grim Reaver", "a made-up bust")
        T.ok(cards[1].titleInfo:find("Level 30", 1, true) ~= nil, "the outlaw's level: " .. cards[1].titleInfo)
        T.ok(cards[1].textInfo:find("Level 30", 1, true) ~= nil, "the hunter's level")
        T.ok(cards[1].textInfo:find("|T", 1, true) ~= nil, "icons, no class name")
        T.eq(cards[1].textInfo:find("Hunter", 1, true), nil, "no class name")
        H.sent = {}
        ns.Toast:Accept()
        local count = 0
        for _ in ns.Glasses:All() do count = count + 1 end
        T.eq(count, 0, "not saved")
        H.Advance(10)
        T.eq(#H.sent, 0, "not sent")
        H.Slash("dev glass")
        T.eq(#cards, 2, "again at once: the gap does not apply to the test")
        _G.HeadHunter_Dev = nil
        T.noErrors()
    end)

    T.case("no glass popup when turned off, or inside an instance", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns)
        local cards = Cards(ns)
        ns.db.settings.alerts.glassPopup = false
        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(#cards, 0, "turned off")
        ns.db.settings.alerts.glassPopup = true
        H.instance = { true, "pvp" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(#cards, 0, "in a battleground")
        T.noErrors()
    end)

    T.case("we raise a glass once, it is shared, and the count shows", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns)
        T.eq(ns.Glasses:CanRaise(catch), true, "another hunter's catch")
        H.sent = {}
        T.ok(ns.Glasses:Raise(catch) ~= nil, "raised")
        Wait(10)
        T.ok(#H.sent > 0, "sent to the others")
        T.eq(ns.Glasses:Count(catch), 1, "one glass")
        T.eq(ns.Glasses:CanRaise(catch), false, "once per catch")
        T.eq(ns.Glasses:Raise(catch), nil, "not twice")
        T.noErrors()
    end)

    T.case("never to our own catch", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns, ns.Utils.UnitKey("player"))
        T.eq(ns.Glasses:CanRaise(catch), false, "our own catch")
        T.eq(ns.Glasses:Raise(catch), nil, "not raised")
        T.noErrors()
    end)

    T.case("peers: only for themselves, never to their own catch, under a limit", function()
        local ns = H.Boot({ client = "forever" })
        local P = ns.Protocol
        local catch = Catch(ns)
        local function Glass(by, sender)
            H.Deliver(P.Pack("A", P.TYPES.GLASS, { P.EncodeGlass({ outlaw = "Grim Reaper", caughtAt = catch.t,
                t = H.serverTime, by = by }) }), sender or by)
        end
        Glass("Rowan Ash")
        T.eq(ns.Glasses:Count(catch), 1, "a peer's glass")
        Glass("Rowan Ash")
        T.eq(ns.Glasses:Count(catch), 1, "one per HeadHunter")
        Glass("Other Name", "Rowan Ash")
        T.eq(ns.Glasses:Count(catch), 1, "nobody raises one for someone else")
        Glass("Kestrel Vane")
        T.eq(ns.Glasses:Count(catch), 1, "the hunter never to their own catch")
        T.eq(select(2, ns.Glasses:Of(catch)), false, "not ours")
        T.eq(ns.Glasses:CanRaise(catch), true, "we still can")
        T.noErrors()
    end)

    T.case("a glass to our catch: a chat line, several close together in one", function()
        local ns = H.Boot({ client = "forever" })
        local P = ns.Protocol
        local catch = Catch(ns, ns.Utils.UnitKey("player"))
        local function Glass(by)
            H.Deliver(P.Pack("A", P.TYPES.GLASS, { P.EncodeGlass({ outlaw = "Grim Reaper", caughtAt = catch.t,
                t = H.serverTime, by = by }) }), by)
        end
        local function Said(text)
            for _, line in ipairs(H.printed) do
                if tostring(line):find(text, 1, true) then return true end
            end
            return false
        end
        Glass("Rowan Ash")
        H.Advance(ns.JusticeAlerts.THANKS_WAIT + 1)
        T.ok(Said("Rowan Ash raised a glass to your catch of Grim Reaper!"), "one glass")

        -- Kestrel Vane's catch of another outlaw: not ours
        local t = H.serverTime - 30
        ns.Justice:Add({ id = "Dusk Fang:" .. t, outlaw = "Dusk Fang", t = t, killer = "Kestrel Vane",
            hunter = "Kestrel Vane" }, "peer", "Kestrel Vane")
        H.Deliver(P.Pack("A", P.TYPES.GLASS, { P.EncodeGlass({ outlaw = "Dusk Fang", caughtAt = t,
            t = H.serverTime, by = "Moss Walker" }) }), "Moss Walker")
        H.Advance(ns.JusticeAlerts.THANKS_WAIT + 1)
        T.ok(not Said("Moss Walker"), "not our catch")

        T.noErrors()
    end)

    T.case("glasses to our catch close together make one line; none when turned off", function()
        local ns = H.Boot({ client = "forever" })
        local P = ns.Protocol
        local catch = Catch(ns, ns.Utils.UnitKey("player"))
        local function Glass(by)
            H.Deliver(P.Pack("A", P.TYPES.GLASS, { P.EncodeGlass({ outlaw = "Grim Reaper", caughtAt = catch.t,
                t = H.serverTime, by = by }) }), by)
        end
        local function Count(text)
            local n = 0
            for _, line in ipairs(H.printed) do
                if tostring(line):find(text, 1, true) then n = n + 1 end
            end
            return n
        end
        Glass("Rowan Ash")
        H.Advance(2)
        Glass("Moss Walker")
        Glass("Tarn Ironhoof")
        H.Advance(ns.JusticeAlerts.THANKS_WAIT)
        T.eq(Count("Rowan Ash and 2 others raised a glass to your catch of Grim Reaper!"), 1, "one line")
        T.eq(Count("Moss Walker"), 0, "not each one")

        ns.db.settings.alerts.glassThanks = false
        Glass("Wren Duskmantle")
        H.Advance(ns.JusticeAlerts.THANKS_WAIT + 1)
        T.eq(Count("Wren Duskmantle"), 0, "turned off")
        T.noErrors()
    end)

    T.case("the website's count when it is larger", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns)
        ns.Glasses:Raise(catch)
        local site = ns.SiteData.Glasses
        ns.SiteData.Glasses = function() return 7 end
        T.eq(ns.Glasses:Count(catch), 7, "the website knows more")
        ns.SiteData.Glasses = site
        T.eq(ns.Glasses:Count(catch), 1, "ours without it")
        T.noErrors()
    end)

    T.case("the Busted list: a mug with the count, raised with a click", function()
        local ns = H.Boot({ client = "forever" })
        Catch(ns)
        local glass = ns.MainWindow.Rows("busted")[1].actions[1]
        T.eq(glass.kind, "glass", "the mug")
        T.eq(glass.count, 0, "no glasses yet")
        T.eq(glass.canRaise, true, "we may raise one")
        T.eq(glass.raised, false, "not raised")
        T.ok(ns.MainWindow.Rows("busted")[1].tooltip[3]:find("click the mug to raise a glass", 1, true) ~= nil,
            "the row says how to raise one")
        ns.MainWindow:OnRowAction(nil, glass)
        local row = ns.MainWindow.Rows("busted")[1]
        T.eq(row.actions[1].count, 1, "raised")
        T.eq(row.actions[1].raised, true, "ours")
        T.eq(row.actions[1].canRaise, false, "once")
        T.ok(row.tooltip[3]:find("Glasses raised: 1", 1, true) ~= nil, "tooltip: " .. row.tooltip[3])

        -- Drawn: the mug button, no text button
        H.Slash("")
        ns.MainWindow:SelectSection("busted")
        local drawn = ns.MainWindow.shownRows and ns.MainWindow.shownRows[1]
        T.ok(drawn ~= nil, "a row drawn")
        T.noErrors()
    end)
    T.case("the poster closes itself on one timer; a newer poster keeps its own time", function()
        local ns = H.Boot({ client = "forever" })
        ns.Toast:Show({ title = "Grim Reaper", seconds = 30 })
        H.Advance(20)
        ns.Toast:Show({ title = "Dusk Fang", seconds = 30 })
        H.Advance(15)
        T.eq(ns.Toast:Current().title, "Dusk Fang", "the first poster's timer does not close the second")
        H.Advance(16)
        T.eq(ns.Toast:IsShown(), false, "its own 30 seconds: closed")

        local frame = ns.Toast:Show({ title = "Grim Reaper", seconds = 30 })
        frame:GetScript("OnDragStart")(frame)
        ns.Toast:Hide()
        ns.Toast:Show({ title = "Dusk Fang", seconds = 30 })
        H.Advance(31)
        T.eq(ns.Toast:IsShown(), false, "hidden while held: the next poster still closes on time")
        T.noErrors()
    end)
    T.case("HH-171: the poster is dragged where it should show, kept for the next ones, and reset", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns)
        local frame = ns.Toast:Sample()
        T.eq(frame:GetFrameStrata(), "FULLSCREEN_DIALOG", "the sample shows over the options page")
        T.eq(Sent(), 0, "the sample sends no glass")
        frame:GetScript("OnDragStart")(frame)
        T.eq(frame:GetScript("OnUpdate"), nil, "nothing runs every frame")
        T.eq(rawget(frame, "decline"), nil, "one button: the x lets it go")
        H.Advance(ns.Toast.SAMPLE_SECONDS + 1)
        T.eq(ns.Toast:IsShown(), true, "held: it does not close itself")
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -90)
        frame:GetScript("OnDragStop")(frame)
        T.eq(table.concat(ns.db.settings.alerts.posterPlace, ","), "TOPLEFT,TOPLEFT,40,-90", "the place is kept")
        T.eq(ns.Toast:IsShown(), false, "let go after its time: it closes")

        ns.JusticeAlerts:AskGlass(catch, "Grim Reaper")
        T.eq(frame:GetFrameStrata(), "HIGH", "a real poster")
        local point, _, relativePoint, x, y = frame:GetPoint()
        T.eq(table.concat({ point, relativePoint, x, y }, ","), "TOPLEFT,TOPLEFT,40,-90", "where it was dragged")
        ns.Toast:Sample()
        T.eq(ns.Toast:Current().title, "Grim Reaper", "Move keeps the real poster on show")
        T.eq(frame:GetFrameStrata(), "FULLSCREEN_DIALOG", "and brings it over the options page")
        ns.Toast:Hide()

        ns.Toast:Sample()
        ns.Toast:Show({ title = "Dusk Fang" })
        T.eq(frame:GetFrameStrata(), "FULLSCREEN_DIALOG", "a real one in place of the sample stays over the options page")
        ns.Toast:Hide()

        ns.Toast:ResetPlace()
        T.eq(ns.db.settings.alerts.posterPlace, false, "nothing kept")
        ns.Toast:Show({ title = "Dusk Fang" })
        point, _, relativePoint, x, y = frame:GetPoint()
        T.eq(table.concat({ point, relativePoint, x, y }, ","), "CENTER,CENTER,0," .. ns.Toast.ABOVE_MIDDLE,
            "back above the middle")
        T.noErrors()
    end)

    local function Cheers(ns)
        local cheer = ns.Utils.UnitFaction("player") == "Horde" and 8574 or 8571
        return function(from)
            for i = from or 1, #H.sounds do
                if H.sounds[i] == cheer then return true end
            end
            return false
        end
    end

    T.case("HH-171: the poster cheers for our faction; its switch makes it silent", function()
        local ns = H.Boot({ client = "forever" })
        local Cheered = Cheers(ns)
        local S = ns.SettingsPanel
        for _, key in ipairs({ "glassPopup", "glassGap", "posterPlace", "glassPopupSound", "glassThanks", "glassThanksSound" }) do
            T.eq(S.PageOf(key), "glass", key .. " on the Raise a glass tab")
        end
        ns.JusticeAlerts:AskGlass(Catch(ns), "Grim Reaper")
        T.ok(Cheered(), "the poster cheers")
        ns.Toast:Hide()

        ns = H.Boot({ client = "forever" })
        S = ns.SettingsPanel
        S.Set(S.Option("glassPopupSound"), false)
        local before = #H.sounds
        ns.JusticeAlerts:AskGlass(Catch(ns), "Grim Reaper")
        T.eq(ns.Toast:IsShown(), true, "the poster still shows")
        T.eq(#H.sounds, before, "with no sound")
        S.Set(S.Option("glassPopup"), false)
        T.ok(not S.Available(S.Option("posterPlace")), "the poster's rows greyed out with its popups off")
        T.noErrors()
    end)

    T.case("HH-171: the first glass to our catch that shows cheers, once, also after a reload; its own switch", function()
        local ns = H.Boot({ client = "forever" })
        local Cheered = Cheers(ns)
        local S = ns.SettingsPanel
        local P = ns.Protocol
        local me = ns.Utils.UnitKey("player")
        local function Mine(outlaw)
            local t = H.serverTime - 30
            return ns.Justice:Add({ id = outlaw .. ":" .. t, outlaw = outlaw, t = t, killer = me, hunter = me }, "local")
        end
        local function Glass(catch, by)
            H.Deliver(P.Pack("A", P.TYPES.GLASS, { P.EncodeGlass({ outlaw = catch.outlaw, caughtAt = catch.t,
                t = H.serverTime, by = by }) }), by)
            H.Advance(ns.JusticeAlerts.THANKS_WAIT + 1)
        end
        local mine = Mine("Grim Reaper")
        H.instance = { true, "party" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        Glass(mine, "Rowan Ash")
        T.eq(mine.glassCheered, nil, "a line not shown (in a dungeon) uses no cheer")
        H.instance = { false, "none" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        local before = #H.sounds
        Glass(mine, "Moss Walker")
        T.ok(Cheered(before + 1), "the first line shown cheers")
        T.eq(mine.glassCheered, true, "kept on the catch, so a reload remembers it")
        before = #H.sounds
        Glass(mine, "Tarn Ironhoof")
        T.eq(#H.sounds, before, "a later one is silent")

        S.Set(S.Option("glassPopupSound"), false)
        local other = Mine("Dusk Fang")
        before = #H.sounds
        Glass(other, "Rowan Ash")
        T.ok(Cheered(before + 1), "the poster's switch leaves our catch's cheer")
        S.Set(S.Option("glassThanksSound"), false)
        local third = Mine("Ash Viper")
        before = #H.sounds
        Glass(third, "Rowan Ash")
        T.eq(#H.sounds, before, "its own switch silences it")
        T.eq(third.glassCheered, nil, "and it is not used up")
        S.Set(S.Option("glassThanks"), false)
        T.ok(not S.Available(S.Option("glassThanksSound")), "greyed out with the glasses to me off")
        T.noErrors()
    end)

    T.case("thousands of glasses: each catch finds its own at once, kept up as glasses come and go", function()
        local ns = H.Boot({ client = "forever" })
        local catch = Catch(ns)
        T.eq((ns.Glasses:Of(catch)), 0, "none yet")
        for i = 1, 5000 do
            ns.Glasses:Add({ outlaw = "Outlaw " .. (i % 500), caughtAt = catch.t - i, t = catch.t, by = "Drinker " .. i },
                "peer", "Drinker " .. i)
        end
        ns.Glasses:Add({ outlaw = catch.outlaw, caughtAt = catch.t, t = catch.t, by = "Rowena Ash" }, "peer", "Rowena Ash")
        T.eq((ns.Glasses:Of(catch)), 1, "a glass after the first look counts")
        T.ok(ns.Glasses:Raise(catch) ~= nil, "we raise one")
        local count, ours = ns.Glasses:Of(catch)
        T.eq(count, 2, "both")
        T.eq(ours, true, "one ours")
        T.eq(ns.Glasses:CanRaise(catch), false, "not twice")

        local started = os.clock()
        for i = 1, 500 do
            ns.Glasses:Count({ outlaw = "Outlaw " .. i, t = catch.t - i })
            ns.Glasses:CanRaise({ outlaw = "Outlaw " .. i, t = catch.t - i, killer = "Kestrel Vane" })
        end
        local seconds = os.clock() - started
        T.ok(seconds < 0.2, string.format("500 rows over 5000 glasses: %.3f s (under 0.2 s)", seconds))

        ns.Glasses:Prune(catch.t + ns.Reports.MAX_AGE + 1)
        T.eq((ns.Glasses:Of(catch)), 0, "gone with the catch")
        T.noErrors()
    end)
end

-- HH-063: the options page (Esc > Options > AddOns > HeadHunter).

return function(T, H)
    T.case("toggles read and write the settings the modules use", function()
        local ns = H.Boot({ client = "era" })
        local S = ns.SettingsPanel
        local alerts = S.Option("alerts")
        T.eq(S.Get(alerts), true, "alerts on by default")
        S.Set(alerts, false)
        T.eq(ns.db.settings.alerts.enabled, false, "written")
        T.eq(ns.Alerts:Show({ key = "x", chat = "hello" }), false, "alerts really off")
        S.Set(S.Option("tooltip"), false)
        T.eq(ns.TooltipLine:Enabled(), false, "tooltip line off")
        S.Set(S.Option("mapPins"), false)
        T.eq(ns.MapMarkers:Enabled(), false, "map pins off")
    end)

    T.case("minimap: the page says 'shown', the database keeps 'hidden'", function()
        local ns = H.Boot({ client = "era", minimap = true })
        local S = ns.SettingsPanel
        local minimap = S.Option("minimap")
        T.eq(S.Get(minimap), true, "shown")
        S.Set(minimap, false)
        T.eq(ns.db.settings.minimap.hidden, true, "hidden in the database")
        T.ok(not ns.MinimapButton:IsShown(), "button hidden at once")
        H.Slash("minimap")
        T.eq(S.Get(minimap), true, "/hh minimap and the page agree")
        T.ok(ns.MinimapButton:IsShown(), "shown again")
    end)

    T.case("HH-163: PvP areas per zone on the PvP page, 3 by default, 1 to 3", function()
        local ns = H.Boot({ client = "era" })
        local S = ns.SettingsPanel
        local option = S.Option("hotspotsPerZone")
        T.eq(S.PageOf("hotspotsPerZone"), "pvp", "PvP page")
        for _, key in ipairs({ "hotspotContinent", "hotspotMapContinent", "hotspotMapMinutes", "whisper", "whisperText" }) do
            T.eq(S.PageOf(key), "pvp", key .. " on the PvP page")
        end
        T.eq(S.PageOf("range"), "general", "the alert range for the other alerts stays")
        T.eq(table.concat(S.Option("hotspotContinent").choices, ","), "battle,warzone,greatwar,never", "alerts from a Battle up")
        T.eq(table.concat(S.Option("hotspotMapContinent").choices, ","), "skirmish,battle,warzone,greatwar,never", "map marks from a Skirmish up")
        T.eq(S.Get(option), 3, "3 by default")
        S.Set(option, 0)
        T.eq(ns.db.settings.hotspotsPerZone, 1, "at least 1")
        S.Set(option, 4)
        T.eq(ns.db.settings.hotspotsPerZone, 3, "at most 3")
        T.eq(string.format(ns.L[option.format], 2), "2", "shown as a number")
    end)

    T.case("the invite whisper text: ours by default, the player's own when changed, ours again when cleared", function()
        local ns = H.Boot({ client = "era" })
        local S = ns.SettingsPanel
        local text = S.Option("whisperText")
        T.eq(S.Get(text), ns.L.INVITE_WHISPER, "ours by default")
        T.ok(S.Available(text), "can be changed while the whisper is on")
        S.Set(text, "Inv me please")
        T.eq(ns.db.settings.alerts.whisperText, "Inv me please", "saved")
        T.eq(ns.Invites.WhisperText(), "Inv me please", "the whisper says it")
        S.Set(text, "   ")
        T.eq(ns.db.settings.alerts.whisperText, nil, "cleared: nothing saved")
        T.eq(S.Get(text), ns.L.INVITE_WHISPER, "ours again")
        S.Set(text, ns.L.INVITE_WHISPER)
        T.eq(ns.db.settings.alerts.whisperText, nil, "ours typed back: nothing saved, so a new language still applies")
        S.Set(text, string.rep("a", 300))
        T.eq(#S.Get(text), ns.Invites.TEXT_MAX, "at most one chat message")
        S.Set(text, string.rep("ж", 200))
        T.eq(S.Get(text), string.rep("ж", 127), "a 2-byte letter is never cut in half: 254 bytes, not 255")
        S.Set(text, string.rep("한", 100))
        T.eq(S.Get(text), string.rep("한", 85), "85 Korean letters of 3 bytes fill the 255")
        S.Set(S.Option("whisper"), false)
        T.ok(not S.Available(text), "greyed out while the whisper is off")
    end)

    T.case("a choice is a dropdown of its own values; unknown choices are refused", function()
        local ns = H.Boot({ client = "forever", options = "settings" })
        local S = ns.SettingsPanel
        local range = S.Option("range")
        T.eq(S.Get(range), "adjacent", "default")
        local map, alerts
        for _, frame in ipairs(H.AllFrames()) do
            if rawget(frame, "initialize") then
                local entries = H.OpenDropdown(frame)
                local texts = {}
                for i, info in ipairs(entries) do texts[i] = info.text end
                local list = table.concat(texts, ", ")
                if list == "Skirmish (1 fire), Battle (2 fires), Warzone (3 fires), Great War (4 fires), Never" then map = entries end
                if list == "Battle (2 fires), Warzone (3 fires), Great War (4 fires), Never" then alerts = entries end
            end
        end
        T.ok(map ~= nil, "a dropdown for the map marks' reach")
        T.ok(alerts ~= nil and alerts[2].checked, "one for the alerts', on Warzone")
        map[3].func()
        T.eq(ns.db.settings.hotspotMapContinent, "warzone", "picked from the dropdown")
        T.eq(S.Set(range, "everywhere"), false, "refused")
        T.eq(ns.db.settings.alerts.range, "adjacent", "unchanged")
        T.noErrors()
    end)

    T.case("Serial Killer window stays within 5 to 15 minutes", function()
        local ns = H.Boot({ client = "era" })
        local S = ns.SettingsPanel
        local serial = S.Option("serial")
        T.eq(S.Get(serial), 15, "default")
        S.Set(serial, 16)
        T.eq(S.Get(serial), 15, "at most 15")
        S.Set(serial, 2)
        T.eq(S.Get(serial), 5, "at least 5")
        S.Set(serial, 9.7)
        T.eq(S.Get(serial), 9, "whole minutes")
    end)

    T.case("registered where the client allows it; /hh options opens it", function()
        local ns = H.Boot({ client = "forever", options = "settings" })
        T.eq(ns.SettingsPanel.registered, "settings", "Settings API")
        H.Slash("options")
        T.eq(H.optionsOpened, "HeadHunter", "opened by category")

        ns = H.Boot({ client = "era", options = "interface" })
        T.eq(ns.SettingsPanel.registered, "interface", "old options list")
        H.Slash("options")
        T.ok(H.optionsOpened ~= nil, "opened")

        ns = H.Boot({ client = "forever", options = "settings" })
        H.optionsOpened = nil
        _G.InCombatLockdown = function() return true end
        H.Slash("options")
        _G.InCombatLockdown = nil
        T.eq(H.optionsOpened, nil, "not opened in combat, which the game refuses")
        T.ok(H.Printed("after the fight"), "said to open it after the fight")

        ns = H.Boot({ client = "era" })
        T.eq(ns.SettingsPanel.registered, nil, "neither")
        H.Slash("options")
        T.ok(H.Printed("not available"), "said so")
        T.noErrors()
    end)

    T.case("two tabs: General has alerts, HeadHunter Sync and rules, Display the rest", function()
        local ns = H.Boot({ client = "forever", options = "settings" })
        local P = ns.SettingsPanel
        T.eq(P.PageOf("alerts"), "general", "alerts")
        T.eq(P.PageOf("screenshots"), "general", "HeadHunter Sync")
        T.eq(P.PageOf("serial"), "general", "rules")
        T.eq(P.PageOf("mapPins"), "display", "map pins")
        T.eq(P.page, "general", "opens on General")
        P:ShowPage("display")
        T.eq(P.page, "display", "switched")
        T.noErrors()
    end)
end

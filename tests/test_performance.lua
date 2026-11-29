-- HH-167: a new report recounts only the enemies it names, and a resolved GUID visits only
-- the reports that need it; checked at the real size (5000 reports) and against a full
-- recount.

return function(T, H)
    local T0 = 1780000000 - 20 * 86400

    -- n reports by `enemies` killers (some with an assist, some killers known only by GUID)
    local function Fill(ns, n, enemies)
        local store = ns.db.reports
        for i = 1, n do
            local t = T0 + i * 300
            local victim = "Victim" .. (i % 400) .. "-Firemaw"
            local k = i % enemies
            local killer = (k % 50 == 0)
                and { guid = string.format("Player-1-%08X", k), name = "Ghost" .. k, nameIncomplete = true, level = 40 }
                or { key = "Gank" .. k .. "-Stonespine", name = "Gank" .. k .. "-Stonespine", level = 38 + k % 12 }
            local assists = (i % 7 == 0) and { { key = "Pal" .. (i % 30) .. "-Stonespine", level = 40 } } or {}
            local id = victim .. ":" .. t
            store[id] = { id = id, t = t, victim = { key = victim, level = 40 }, killer = killer, assists = assists,
                mapID = 1429, x = 0.5, y = 0.5, confidence = "exact", origin = "peer", sender = victim }
            ns.Reports.NoteIncomplete(store[id])
        end
    end

    local function Report(ns, i, killer, assists)
        local t = H.serverTime - 600 + i
        local victim = "New" .. i .. "-Firemaw"
        return ns.Reports:Add({ id = victim .. ":" .. t, t = t, victim = { key = victim, level = 40 }, killer = killer,
            assists = assists or {}, mapID = 1429, x = 0.5, y = 0.5, confidence = "exact" }, "peer", victim)
    end

    local function Garbage(fn)
        collectgarbage("collect")
        collectgarbage("stop")
        local before = collectgarbage("count")
        fn()
        local mb = (collectgarbage("count") - before) / 1024
        collectgarbage("restart")
        return mb
    end

    local FIELDS = { "wanted", "kills", "rank", "killCount", "totalKills", "cowardKills", "gangKills", "duoKills",
        "atLarge", "wantedUntil", "name", "level", "key" }

    local function Same(a, b, label)
        for id, entry in pairs(a) do
            local other = b[id]
            T.ok(other ~= nil, label .. ": " .. id .. " in both")
            for _, field in ipairs(FIELDS) do
                T.eq(entry[field], other[field], label .. ": " .. id .. "." .. field)
            end
            for _, badge in ipairs({ "coward", "gang", "duo", "serialkiller", "gunslinger", "giantslayer" }) do
                T.eq(entry.badges[badge], other.badges[badge], label .. ": " .. id .. " badge " .. badge)
            end
        end
        for id in pairs(b) do T.ok(a[id] ~= nil, label .. ": " .. id .. " in both") end
    end

    T.case("reports one by one give the same WANTED list as a full recount", function()
        local ns = H.Boot({ client = "era" })
        Fill(ns, 300, 40)
        ns.Wanted:ComputeNow()
        for i = 1, 30 do
            Report(ns, i, { key = "Gank" .. (i % 5) .. "-Stonespine", name = "Gank" .. (i % 5) .. "-Stonespine", level = 40 },
                i % 3 == 0 and { { key = "Pal1-Stonespine", level = 40 } } or nil)
            H.Advance(ns.Wanted.DEBOUNCE)
        end
        local incremental = {}
        for id, entry in pairs(ns.Wanted:All()) do incremental[id] = entry end
        Same(incremental, ns.Wanted:ComputeNow(), "after 30 reports")
        T.noErrors()
    end)

    T.case("a GUID-only killer named later moves the kills to the name, also in the WANTED list", function()
        local ns = H.Boot({ client = "era" })
        local guid = "Player-1-0000BEEF"
        for i = 1, 5 do
            Report(ns, i, { guid = guid, name = "Ghost", nameIncomplete = true, level = 40 })
        end
        H.Advance(ns.Wanted.DEBOUNCE)
        T.ok(ns.Wanted:Get("guid:" .. guid) ~= nil, "known by GUID")
        ns.EnemyCache:Upsert("Ghost-Stonespine", { guid = guid, level = 41, class = "ROGUE" })
        H.Advance(ns.Wanted.DEBOUNCE)
        T.eq(ns.Wanted:Get("guid:" .. guid), nil, "the GUID entry is gone")
        T.eq(ns.Wanted:Get("Ghost-Stonespine").killCount, 5, "the kills moved to the name")
        T.noErrors()
    end)

    T.case("a login catch-up of many enemies takes one full recount", function()
        local ns = H.Boot({ client = "era" })
        H.Advance(ns.Wanted.DEBOUNCE)
        local full, some = 0, 0
        local ComputeNow, ComputeSome = ns.Wanted.ComputeNow, ns.Wanted.ComputeSome
        ns.Wanted.ComputeNow = function(...) full = full + 1; return ComputeNow(...) end
        ns.Wanted.ComputeSome = function(...) some = some + 1; return ComputeSome(...) end
        for i = 1, ns.Wanted.PARTIAL_MAX + 10 do
            Report(ns, i, { key = "Raider" .. i .. "-Stonespine", name = "Raider" .. i .. "-Stonespine", level = 40 })
        end
        for _ = 1, 5 do H.Advance(ns.Wanted.DEBOUNCE) end
        T.eq(full, 1, "one full recount")
        T.eq(some, 0, "no partial ones")
        Report(ns, 999, { key = "Late-Stonespine", name = "Late-Stonespine", level = 40 })
        H.Advance(ns.Wanted.DEBOUNCE)
        T.eq(some, 1, "then one report: a partial one")
        T.ok(ns.Wanted:Get("Late-Stonespine") ~= nil, "counted")
        T.noErrors()
    end)

    T.case("/hh debug memory: sizes by saved section and runtime table, shared tables once", function()
        local ns = H.Boot({ client = "era" })
        local M = ns.Memory
        local shared = { a = "x", b = { 1, 2, 3 } }
        local seen = {}
        local first = M.Estimate({ shared, shared }, seen)
        T.ok(first > M.TABLE_BYTES * 3, "the outer table, shared and its list")
        T.eq(M.Estimate(shared, seen), 0, "already counted")
        Fill(ns, 200, 50)
        ns.Wanted:ComputeNow()
        local names = {}
        for _, row in ipairs(M:Measure()) do names[row[1]] = row[2] end
        T.ok((names["saved reports"] or 0) > 0, "saved reports measured")
        T.ok((names["WANTED list"] or 0) > 0, "the WANTED list measured")
        H.Slash("debug memory")
        T.ok(H.Printed("saved reports"), "printed")
        T.noErrors()
    end)

    T.case("a catch and a list record other HeadHunters shared recount only their player", function()
        local ns = H.Boot({ client = "era" })
        H.Advance(ns.Wanted.DEBOUNCE)
        for _ = 1, 10 do H.Advance(0) end
        local full, some = 0, 0
        local ComputeNow, ComputeSome = ns.Wanted.ComputeNow, ns.Wanted.ComputeSome
        ns.Wanted.ComputeNow = function(...) full = full + 1; return ComputeNow(...) end
        ns.Wanted.ComputeSome = function(...) some = some + 1; return ComputeSome(...) end
        local record = ns.Protocol.EncodeJustice("Gank-Stonespine", H.serverTime - 10, 1429, "Hunter-Firemaw")
        ns.Justice:OnPeer(record, "Hunter-Firemaw")
        H.Advance(ns.Wanted.DEBOUNCE)
        ns.Wanted:RequestSome({ ["Shared-Stonespine"] = true })
        H.Advance(ns.Wanted.DEBOUNCE)
        T.eq(full, 0, "no full recount")
        T.eq(some, 2, "one recount each")
        T.noErrors()
    end)

    T.case("at 5000 reports: a new report and a resolved GUID make little garbage", function()
        local ns = H.Boot({ client = "era" })
        H.Advance(ns.Wanted.DEBOUNCE)
        for _ = 1, 10 do H.Advance(0) end
        Fill(ns, 5000, 4000)
        ns.Wanted:ComputeNow()
        local perReport = Garbage(function()
            Report(ns, 1, { key = "Gank7-Stonespine", name = "Gank7-Stonespine", level = 40 })
            H.Advance(ns.Wanted.DEBOUNCE)
        end)
        T.ok(perReport < 1, string.format("a new report: %.2f MB (under 1 MB)", perReport))
        local perResolve = Garbage(function()
            ns.EnemyCache:Upsert("Stranger-Stonespine", { guid = "Player-1-0FFFFFFF", level = 40 })
        end)
        T.ok(perResolve < 0.2, string.format("a resolved GUID: %.3f MB (under 0.2 MB)", perResolve))
        T.noErrors()
    end)
end

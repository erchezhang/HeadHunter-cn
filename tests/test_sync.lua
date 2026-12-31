-- HH-020 / HH-022: transport and report acceptance, end to end.

return function(T, H)
    local function RealDeath(ns, t, killerKey)
        return ns.DeathReports:Record({
            t = t or H.serverTime,
            killer = { key = killerKey or "Gank-Stonespine", name = killerKey or "Gank-Stonespine", level = 60, class = "ROGUE", race = "Orc" },
            confidence = "exact",
        }, "test")
    end

    -- A peer message as another client would send it
    local function PeerMessage(ns, report, factionCode)
        local record = ns.Protocol.EncodeDeath(report)
        return ns.Protocol.Pack(factionCode or "A", "D", { record })
    end

    local function PeerReport(victimKey, t, killer)
        return {
            t = t or H.serverTime,
            victim = { key = victimKey, level = 25, class = "MAGE", race = "Gnome" },
            killer = killer or { key = "Gank-Stonespine", name = "Gank-Stonespine", level = 60, class = "ROGUE", race = "Orc" },
            assists = {}, mapID = 1434, x = 0.5, y = 0.5, confidence = "exact",
        }
    end

    -------------------------------------------------
    -- Transport
    -------------------------------------------------

    T.case("joins the hidden channel after the server channels", function()
        local ns = H.Boot({ client = "era" })
        T.eq(ns.Transport:ChannelID(), 5, "joined")
        T.ok(H.chatFilters.CHAT_MSG_CHANNEL_NOTICE ~= nil, "notice filter installed")
        -- self, event, text, playerName, language, channelName, playerName2, flags,
        -- zoneChannelID, channelIndex, channelBaseName
        local filter = H.chatFilters.CHAT_MSG_CHANNEL_NOTICE
        T.eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "5. HeadHunterSync", "", "", 0, 5, "HeadHunterSync"),
            true, "our notices hidden")
        T.eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "5. HeadHunterSync", "", "", 0, 5, nil),
            true, "hidden by display name when the base name is missing")
        T.eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "1. General", "", "", 0, 1, "General"),
            false, "other channels untouched")
    end)

    T.case("waits while slot 1 is empty, then joins anyway", function()
        H.Install({ client = "era" })
        H.channels = {}
        local ns = H.Load()
        H.Fire("ADDON_LOADED", "HeadHunter")
        H.Fire("PLAYER_ENTERING_WORLD", true, false)
        T.eq(ns.Transport:ChannelID(), nil, "deferred")
        H.channels.General = 1
        H.Advance(2)
        T.eq(ns.Transport:ChannelID(), 5, "joined once General took /1")
        T.noErrors()
    end)

    T.case("we wait for the player's channels, and for their list to stop changing; our gang channel does not count", function()
        H.Install({ client = "forever" })
        H.channels = { GangHHabcdefghijkl = 1 }
        _G.GetChannelList = function()
            local list = {}
            for name, id in pairs(H.channels) do
                list[#list + 1] = id
                list[#list + 1] = name
                list[#list + 1] = false
            end
            return unpack(list)
        end
        local ns = H.Load()
        H.Fire("ADDON_LOADED", "HeadHunter")
        H.Fire("PLAYER_ENTERING_WORLD", true, false)
        T.eq(ns.Transport:ChannelID(), nil, "not joined while only our gang channel is there")
        H.channels.General = 2
        H.Advance(1)
        local early = ns.Transport:ChannelID()
        H.channels.LocalDefense = 3
        for _ = 1, 4 do H.Advance(1) end
        local joined = ns.Transport:ChannelID()
        _G.GetChannelList = nil
        T.eq(early, nil, "not right after General: the list is still changing")
        T.eq(joined, 5, "joined once the list stayed the same for two seconds")
        T.noErrors()
    end)

    -- The game's channel numbers: a join takes the lowest free number, a leave frees it
    local function ChannelSim(start)
        local byNumber = {}
        for number, name in pairs(start) do byNumber[number] = name end
        local names = { "GetChannelList", "GetChannelName", "JoinChannelByName", "JoinTemporaryChannel", "LeaveChannelByName" }
        local saved = {}
        for _, name in ipairs(names) do saved[name] = { fn = _G[name] } end
        local function NumberOf(name)
            for number, joined in pairs(byNumber) do
                if joined:lower() == tostring(name):lower() then return number end
            end
            return nil
        end
        local function Join(name)
            if NumberOf(name) then return end
            local number = 1
            while byNumber[number] do number = number + 1 end
            byNumber[number] = name
        end
        _G.JoinChannelByName = Join
        _G.JoinTemporaryChannel = Join
        _G.LeaveChannelByName = function(name)
            local number = NumberOf(name)
            if number then byNumber[number] = nil end
        end
        _G.GetChannelName = function(key)
            if type(key) == "number" then return byNumber[key] and key or 0, byNumber[key] end
            local number = NumberOf(key)
            return number or 0, number and key or nil
        end
        _G.GetChannelList = function()
            local list = {}
            for number = 1, 20 do
                if byNumber[number] then
                    list[#list + 1] = number
                    list[#list + 1] = byNumber[number]
                    list[#list + 1] = false
                end
            end
            return unpack(list)
        end
        local sim = { byNumber = byNumber, NumberOf = NumberOf }
        function sim.Restore()
            for _, name in ipairs(names) do _G[name] = saved[name].fn end
        end
        return sim
    end

    local function Wait(seconds)
        for _ = 1, seconds do H.Advance(1) end
    end

    -- HH-185: keepSim leaves the game's channel functions simulated; the caller restores them
    local function Login(start, savedDB, keepSim)
        H.Install({ client = "forever", savedDB = savedDB })
        local sim = ChannelSim(start)
        local ok, ns = pcall(function()
            local loaded = H.Load()
            H.Fire("ADDON_LOADED", "HeadHunter")
            H.Fire("PLAYER_LOGIN")
            H.Fire("PLAYER_ENTERING_WORLD", true, false)
            Wait(30)
            return loaded
        end)
        if not (ok and keepSim) then sim.Restore() end
        assert(ok, ns)
        return ns, sim
    end

    T.case("channels an older version left in front stay where they are: no leaves, no placeholders, theirs never move", function()
        local ns, sim = Login({ [1] = "GangHHabcdefghijkl", [2] = "HeadHunterSync", [3] = "General - The Barrens",
            [4] = "Trade - City", [5] = "LocalDefense - The Barrens", [7] = "LookingForGroup", [8] = "MyFriends" })
        local sync = sim.NumberOf("HeadHunterSync")
        local pads = 0
        for _, name in pairs(sim.byNumber) do
            if name:find("^HeadHunterWait") or name:find("^HHPad") then pads = pads + 1 end
        end
        T.eq(sim.NumberOf("General - The Barrens"), 3, "General never touched")
        T.eq(sim.NumberOf("General"), nil, "no custom channel named General")
        T.eq(sim.NumberOf("Trade - City"), 4, "Trade where it was")
        T.eq(sim.NumberOf("LookingForGroup"), 7, "LookingForGroup where it was")
        T.eq(sync, 2, "ours stays where it is: already joined, never left and joined again (HH-186)")
        T.eq(pads, 0, "no placeholders joined")

        local _, again = Login({ [1] = "General - The Barrens", [2] = "Trade - City", [3] = "LocalDefense - The Barrens",
            [4] = "HHPad0abcd1" })
        T.eq(again.NumberOf("HHPad0abcd1"), nil, "a placeholder left by a reload is swept")
        local sync2 = again.NumberOf("HeadHunterSync")
        T.ok(sync2 ~= nil and sync2 > 3, "ours at the end at a clean login")
        T.noErrors()
    end)

    -- HH-185: the test body with the channel functions simulated, restored whatever happens
    local function WithChannels(start, body)
        local ns, sim = Login(start, nil, true)
        local ok, err = pcall(body, ns.Transport, sim, ns)
        sim.Restore()
        assert(ok, err)
        T.noErrors()
    end

    local function Drop(sim, name)
        sim.byNumber[sim.NumberOf(name or "HeadHunterSync")] = nil
    end

    T.case("dropped from our channel, we join it again by ourselves, slower while it keeps dropping us", function()
        WithChannels({ [1] = "General - The Barrens", [2] = "Trade - City" }, function(transport, sim)
            T.ok(sim.NumberOf("HeadHunterSync") ~= nil, "seated at login")

            Drop(sim)
            Wait(transport.WATCH_EVERY)
            T.eq(transport.watch.drops, 1, "the drop is seen")
            T.ok(sim.NumberOf("HeadHunterSync") ~= nil, "joined again within a minute")
            Wait(transport.WATCH_EVERY)
            T.eq(transport.watch.out, false, "back")

            Drop(sim)
            Wait(transport.WATCH_EVERY)
            T.eq(transport.watch.drops, 2, "dropped again")
            Wait(transport.WATCH_EVERY)
            T.eq(sim.NumberOf("HeadHunterSync"), nil, "soon after coming back: the first join waits")
            Wait(transport.WATCH_EVERY * 2)
            T.ok(sim.NumberOf("HeadHunterSync") ~= nil, "joined again after the longer wait")

            Wait(transport.WATCH_BACKOFF_MAX + transport.WATCH_EVERY)
            Drop(sim)
            Wait(transport.WATCH_EVERY)
            T.ok(sim.NumberOf("HeadHunterSync") ~= nil, "a drop long after coming back is joined again at once")
            T.eq(transport.watch.wait, transport.WATCH_EVERY * 2, "and the wait starts from a minute again")
        end)
    end)

    T.case("back in the channel: being out is over, a refusal stays, and the member list and gang chat start over", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport, sim, ns)
            local joined = 0
            ns.Events:Register("HH_SYNC_CHANNEL_JOINED", function() joined = joined + 1 end, "test")
            transport.channelDeaf = transport.OUT_OF_CHANNEL
            Drop(sim)
            Wait(transport.WATCH_EVERY * 2)
            T.eq(transport.channelDeaf, nil, "no longer out")
            T.eq(transport.joined, true, "joined")
            T.eq(joined, 1, "HH_SYNC_CHANNEL_JOINED once")

            Wait(transport.WATCH_BACKOFF_MAX + transport.WATCH_EVERY)
            transport.channelDeaf = "NOT_ALLOWED_IN_CHANNEL"
            Drop(sim)
            Wait(transport.WATCH_EVERY * 2)
            T.eq(transport.channelDeaf, "NOT_ALLOWED_IN_CHANNEL", "a refusal stays: nothing is sent there at once")
            T.eq(joined, 2, "the member list asked for again")
        end)
    end)

    T.case("a channel send answered 7 means out for now, never refused for the session", function()
        local ns = H.Boot({ client = "forever" })
        H.channels.HeadHunterSync = 5
        ns.Transport.joined = true
        H.sendResults.CHANNEL = 7
        ns.Transport:Queue(ns.Protocol.TYPES.PING, "x", ns.Transport.PRIORITY.alert, "ping")
        H.Advance(ns.Transport.FLUSH_INTERVAL + 1)
        T.eq(ns.Transport.channelRefused, nil, "not refused for good")
        T.eq(ns.Transport.channelDeaf, ns.Transport.OUT_OF_CHANNEL, "out for now")
        T.noErrors()
    end)

    -- HH-186: Gossip finds us joined but missing from the channel list, twice
    local function RefuseJoin(transport)
        transport:NoteGhost()
        transport:NoteGhost()
    end

    T.case("a refused join keeps us off the channel until it works again", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport, sim)
            RefuseJoin(transport)
            T.eq(transport.channelClosed, true, "off the channel")
            T.eq(transport.CHANNEL, "HeadHunterSync", "no other channel")
            T.eq(transport:UsableChannel(), nil, "nothing sent there")
            T.eq(transport:RefusedLately(), true, "the home remembers it")
            Drop(sim)
            Wait(transport.WATCH_EVERY * 3)
            T.eq(sim.NumberOf("HeadHunterSync"), nil, "no rejoins bouncing us in and out")
            transport:NoteMembersRead()
            T.eq(transport.channelClosed, nil, "a member list read: we are in again")
            T.eq(transport:RefusedLately(), false, "and the home forgets it")

            RefuseJoin(transport)
            transport:HeardOnChannel()
            T.eq(transport.channelClosed, nil, "someone heard on the channel: we are in again")

            RefuseJoin(transport)
            transport:OnPasswordRequest("HeadHunterSync")
            T.eq(transport.channelClosed, nil, "another channel starts over")
        end)
    end)

    T.case("NOT_ALLOWED_IN_CHANNEL right after a join only makes the channel deaf: the server answers refused sends with it too", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport)
            transport:JoinOnce()
            H.Fire("CHAT_MSG_CHANNEL_NOTICE", "NOT_ALLOWED_IN_CHANNEL", "", "", "6. HeadHunterSync", "", "", 0, 6, "HeadHunterSync")
            T.eq(transport.channelClosed, nil, "not a refused join")
            T.eq(transport.channelDeaf, "NOT_ALLOWED_IN_CHANNEL", "deaf, which a probe or someone heard ends")
        end)
    end)

    T.case("after a reload a remembered refusal still joins once, without retries or a warning", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport, sim, ns)
            transport.HomeTable().channelRefusedAt = H.serverTime
            Drop(sim)
            transport.joined = false
            local joins = 0
            _G.JoinChannelByName = function() joins = joins + 1 end
            H.printed = {}
            transport:TryJoin(0)
            Wait(3 + transport.JOIN_RETRY_DELAY + 1)
            T.eq(joins, 1, "the first join goes, no retry after it")
            T.eq(transport.channelRefused, nil, "not blocked for the session")
            local warned = false
            for _, line in ipairs(H.printed) do
                if tostring(line):find(ns.L.SYNC_CHANNEL_BLOCKED, 1, true) then warned = true end
            end
            T.eq(warned, false, "nothing said in chat")
        end)
    end)

    T.case("joined but missing from the channel list, looked at twice, counts as a refused join", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport)
            transport:NoteGhost()
            T.eq(transport.channelClosed, nil, "one look is not enough: the list may still be filling")
            transport:NoteMembersRead()
            transport:NoteGhost()
            T.eq(transport.channelClosed, nil, "a member list read in between starts over")
            transport:NoteGhost()
            T.eq(transport.channelClosed, true, "two looks in a row: a refused join")
        end)
    end)

    T.case("an unused backup channel is left at login", function()
        local ns, sim = Login({ [1] = "General - The Barrens", [2] = "HeadHunterSync2" }, nil, true)
        local ok, err = pcall(function()
            T.eq(sim.NumberOf("HeadHunterSync2"), nil, "left")
            T.ok(sim.NumberOf("HeadHunterSync") ~= nil, "ours joined")
        end)
        sim.Restore()
        assert(ok, err)
        T.noErrors()
    end)

    T.case("every notice on a sync channel goes to the log with the players it names, the last one to /hh sync", function()
        local ns = H.Boot({ client = "forever" })
        H.Fire("CHAT_MSG_CHANNEL_NOTICE_USER", "KICKED", "Vati Guda", "", "6. HeadHunterSync", "Bad Owner", "", 0, 6, "HeadHunterSync")
        H.Fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "1. General", "", "", 0, 1, "General")
        local log = table.concat(ns.Log:Lines(), "\n")
        T.ok(log:find("Sync channel notice: KICKED on HeadHunterSync (Vati Guda, Bad Owner)", 1, true) ~= nil, "logged with both names")
        T.eq(log:find("General", 1, true), nil, "another channel's notice is not ours to log")
        H.printed = {}
        H.Slash("sync")
        T.ok(H.Printed("last notice KICKED %(Vati Guda, Bad Owner%)") ~= nil, "the last notice in /hh sync")
        T.noErrors()
    end)

    T.case("the watch also joins after a first join that missed", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport, sim)
            Drop(sim)
            transport.joined = false
            Wait(transport.WATCH_EVERY)
            T.ok(sim.NumberOf("HeadHunterSync") ~= nil, "joined")
        end)
    end)

    T.case("the watch looks away in an instance and right after a join of ours", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport, sim, ns)
            ns.Guards.InstanceSuspended = true
            Drop(sim)
            Wait(transport.WATCH_EVERY * 2)
            T.eq(sim.NumberOf("HeadHunterSync"), nil, "no join in an instance")
            T.eq(transport.watch.drops, 0, "no drop counted there")
            ns.Guards.InstanceSuspended = false

            transport:JoinOnce()
            Drop(sim)
            transport:WatchChannel()
            T.eq(transport.watch.drops, 0, "a join of ours briefly out is no drop")
        end)
    end)

    T.case("the watch never joins once a password closed the backup channel too", function()
        WithChannels({ [1] = "General - The Barrens" }, function(transport, sim)
            transport:OnPasswordRequest("HeadHunterSync")
            Wait(5)
            T.ok(sim.NumberOf(transport.BACKUP_CHANNEL) ~= nil, "moved to the backup channel")
            transport:OnPasswordRequest(transport.BACKUP_CHANNEL)
            Drop(sim, transport.BACKUP_CHANNEL)
            Wait(transport.WATCH_EVERY * 3)
            T.eq(sim.NumberOf(transport.BACKUP_CHANNEL), nil, "no join that would open the password dialog")
            T.eq(transport.watch.drops, 0, "not watched")
        end)
    end)

    T.case("BANNED and NOT_MEMBER on our channel make it deaf", function()
        for _, notice in ipairs({ "BANNED", "NOT_MEMBER" }) do
            local ns = H.Boot({ client = "forever" })
            ns.Transport:OnChannelNotice(notice, "6. HeadHunterSync", "HeadHunterSync")
            T.eq(ns.Transport.channelDeaf, notice, notice)
        end
        T.noErrors()
    end)

    T.case("own death is queued, batched and sent silently on the channel", function()
        local ns = H.Boot({ client = "forever" })
        H.printed = {}
        RealDeath(ns)
        T.eq(#H.sent, 0, "not sent immediately")
        T.eq(ns.Transport:PendingCount(), 1, "queued")
        H.Advance(3)
        T.eq(#H.sent, 1, "sent on flush")
        local m = H.sent[1]
        T.eq(m.prefix, "HeadHunter", "prefix")
        T.eq(m.chatType, "CHANNEL", "channel")
        T.eq(m.target, 5, "channel id")
        T.ok(#m.message <= 255, "size")
        T.ok(m.message:find("^1AD:") ~= nil, "header")
        for _, line in ipairs(H.printed) do
            T.ok(not line:lower():find("sync"), "nothing about sync in chat: " .. line)
        end
        T.noErrors()
    end)

    T.case("HH-150: grouped on Forever, also sent to the party, or the raid", function()
        local ns = H.Boot({ client = "forever" })
        H.inGroup = true
        RealDeath(ns)
        H.Advance(3)
        T.eq(#H.sent, 2, "channel and party")
        T.eq(H.sent[1].chatType, "CHANNEL", "the channel first")
        T.eq(H.sent[2].chatType, "PARTY", "then the party")

        H.sent = {}
        H.inRaid = true
        RealDeath(ns, H.serverTime - 30)
        H.Advance(3)
        T.eq(H.sent[2].chatType, "RAID", "the raid instead of the party")
        T.noErrors()
    end)

    T.case("HH-150: the same message on the channel and the party is taken once", function()
        local ns = H.Boot({ client = "forever" })
        local message = PeerMessage(ns, PeerReport("Peer-Firemaw"))[1]
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", message, "CHANNEL", "Peer-Firemaw")
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", message, "PARTY", "Peer-Firemaw")
        for _ = 1, 20 do H.Advance(0) end
        T.eq(ns.Transport.stats.received, 1, "one record taken")
        T.eq(ns.Transport.stats.duplicates, 1, "the copy dropped")

        H.Advance(ns.Transport.DUPLICATE_WINDOW)
        H.Fire("CHAT_MSG_ADDON", "HeadHunter", message, "CHANNEL", "Peer-Firemaw")
        for _ = 1, 20 do H.Advance(0) end
        T.eq(ns.Transport.stats.received, 2, "taken again after the window")
        T.noErrors()
    end)

    T.case("HH-150: a channel that never joins warns once, and the group carries on", function()
        H.Install({ client = "forever" })
        H.joinWorks = false
        local ns = H.Load()
        H.Fire("ADDON_LOADED", "HeadHunter")
        H.Fire("PLAYER_ENTERING_WORLD", true, false)
        for _ = 1, 30 do H.Advance(5) end
        T.eq(ns.Transport:ChannelID(), nil, "never joined")
        T.ok(H.Printed("cannot be used here"), "warned")
        local warnings = 0
        for _, line in ipairs(H.printed) do
            if line:find("cannot be used here") then warnings = warnings + 1 end
        end
        T.eq(warnings, 1, "once")

        H.inGroup = true
        RealDeath(ns)
        H.Advance(3)
        T.eq(H.sent[#H.sent].chatType, "PARTY", "sent to the party")
        T.noErrors()
    end)

    T.case("HH-150: a password on the channel moves us to the backup channel; one there too warns", function()
        local ns = H.Boot({ client = "forever" })
        H.Fire("CHANNEL_PASSWORD_REQUEST", "HeadHunterSync")
        T.eq(ns.Transport.CHANNEL, "HeadHunterSync2", "the backup channel")
        T.ok(not H.Printed("cannot be used here"), "no warning yet")
        H.Fire("CHANNEL_PASSWORD_REQUEST", "HeadHunterSync2")
        T.ok(H.Printed("cannot be used here"), "warned")
        for _, route in ipairs(ns.Transport:AutoRoutes()) do
            T.ok(route.chatType ~= "CHANNEL", "no channel route")
        end
    end)

    T.case("simulated deaths are stored but never broadcast", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("sim death Gank 60 ROGUE Orc")
        local total, mine = ns.Reports:Count()
        T.eq(total, 1, "stored")
        T.eq(mine, 1, "as own")
        H.Advance(3)
        T.eq(#H.sent, 0, "not sent")
    end)

    T.case("nothing is sent inside instances; sent after leaving", function()
        local ns = H.Boot({ client = "forever" })
        RealDeath(ns)
        H.instance = { true, "pvp" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        H.Advance(3)
        T.eq(#H.sent, 0, "paused")
        H.instance = { false, "none" }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        H.Advance(3)
        T.eq(#H.sent, 1, "sent after leaving")
    end)

    T.case("flush interval is longer in combat", function()
        local ns = H.Boot({ client = "forever" })
        H.inCombat = true
        H.Advance(3)          -- first flush was scheduled out of combat; next one is combat-paced
        RealDeath(ns)
        H.Advance(3)
        T.eq(#H.sent, 0, "not yet")
        H.Advance(7)
        T.eq(#H.sent, 1, "after 10 s")
    end)

    T.case("token bucket limits bursts; the rest follows later", function()
        local ns = H.Boot({ client = "forever" })
        for i = 1, 5 do ns.Transport:Queue("D", string.rep("x", 200) .. i, 1) end
        H.Advance(3)
        T.eq(#H.sent, ns.Transport.BURST, "burst")
        H.Advance(3)
        T.eq(#H.sent, 5, "rest sent after refill")
    end)

    T.case("coalescing keeps one record per key", function()
        local ns = H.Boot({ client = "forever" })
        ns.Transport:Queue("P", "old", 3, "hotspot:1434")
        ns.Transport:Queue("P", "new", 3, "hotspot:1434")
        T.eq(ns.Transport:PendingCount(), 1, "one entry")
        H.Advance(3)
        T.eq(H.sent[1].message, "1AP:new", "latest wins")
    end)

    -------------------------------------------------
    -- Receiving (HH-022)
    -------------------------------------------------

    T.case("a peer's own death is accepted", function()
        local ns = H.Boot({ client = "era" })
        local added
        ns.Events:Register("HH_REPORT_ADDED", function(_, report) added = report end, "t")
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw")), "Victim-Firemaw")
        local _, _, peers = ns.Reports:Count()
        T.eq(peers, 1, "stored")
        T.eq(added.origin, "peer", "origin")
        T.eq(added.killer.key, "Gank-Stonespine", "killer")
        T.eq(added.classification, "coward", "classified on arrival")
        T.eq(#ns.db.deaths, 0, "not one of MY deaths")
        T.noErrors()
    end)

    T.case("same-realm sender without realm still matches the victim", function()
        local ns = H.Boot({ client = "era" })
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw")), "Victim")
        local _, _, peers = ns.Reports:Count()
        T.eq(peers, 1, "accepted")
    end)

    T.case("reports about someone else are rejected (anti-spoof)", function()
        local ns = H.Boot({ client = "era" })
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw")), "Liar-Firemaw")
        T.eq(ns.Reports:Count(), 0, "rejected")
    end)

    -- HH-123: /hh sim send test deaths of other players
    local function TestReport(victimKey, t)
        local report = PeerReport(victimKey, t)
        report.confidence = "sim"
        return report
    end

    T.case("another player's test deaths count only from a trusted character", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("debug on")
        H.Deliver(PeerMessage(ns, TestReport("Tester-Firemaw")), "Tester-Firemaw")
        T.eq(ns.Reports:Count(), 0, "debug mode alone does not trust anyone")
        T.ok(ns.Reports.lastRejected:find("test data", 1, true), "reason kept for /hh sync")

        ns = H.Boot({ client = "era", dev = { trust = { "Tester-Firemaw" } } })
        H.Deliver(PeerMessage(ns, TestReport("Tester-Firemaw")), "Tester-Firemaw")
        H.Deliver(PeerMessage(ns, TestReport("Stranger-Firemaw")), "Stranger-Firemaw")
        H.Deliver(PeerMessage(ns, PeerReport("Stranger-Firemaw")), "Stranger-Firemaw")
        local _, _, peers = ns.Reports:Count()
        T.eq(peers, 2, "trusted test death and the stranger's real death")
    end)

    T.case("test deaths are relayed only from a trusted character and never passed on", function()
        local ns = H.Boot({ client = "era", dev = { trust = { "Tester-Firemaw" } } })
        local record = ns.Protocol.EncodeDeath(TestReport("Tester-Firemaw", H.serverTime - 60))
        T.eq(ns.Reports:AddRelayed(record, "Stranger-Firemaw"), nil, "untrusted relay refused")
        local added = ns.Reports:AddRelayed(record, "Tester-Firemaw")
        T.ok(added, "trusted relay kept")
        T.eq(added.sender, nil, "the relayer is not taken as the victim")
        T.eq(#ns.Reports:Since(H.serverTime - 3600), 0, "not passed on to others")
    end)

    T.case("saved test deaths of untrusted players are dropped at load", function()
        local saved = { reports = {} }
        local function Put(id, origin, sender, relayedBy)
            saved.reports[id] = { id = id, t = H.serverTime - 60, victim = { key = "Tester-Firemaw" },
                killer = { key = "Gank-Stonespine", name = "Gank-Stonespine" }, assists = {},
                confidence = "sim", origin = origin, sender = sender, relayedBy = relayedBy }
        end
        Put("a", "peer", "Tester-Firemaw")
        Put("b", "peer", "Stranger-Firemaw")
        Put("c", "relay", nil, "Stranger-Firemaw")
        Put("d", "sim")
        local ns = H.Boot({ client = "era", savedDB = saved, dev = { trust = { "Tester-Firemaw" } } })
        T.ok(ns.Reports:Get("a"), "trusted kept")
        T.eq(ns.Reports:Get("b"), nil, "untrusted peer dropped")
        T.eq(ns.Reports:Get("c"), nil, "untrusted relay dropped")
        T.ok(ns.Reports:Get("d"), "our own simulation kept")
    end)

    T.case("/hh sim send is refused where the zone cannot be read", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("debug on")
        H.playerMap = nil
        H.Slash("sim send Gank-Stonespine 2")
        T.ok(H.Printed("cannot be read"), "told why")
        T.eq(ns.Reports:Count(), 0, "nothing sent")
        H.Slash("sim send Gank-Stonespine 2 \"Westfall\"")
        T.eq(ns.Reports:Count(), 2, "a named zone still works")
    end)

    T.case("other-faction, echo, foreign prefix and junk are ignored", function()
        local ns = H.Boot({ client = "era" })
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw"), "H"), "Victim-Firemaw")
        H.Deliver(PeerMessage(ns, PeerReport("Vati-Firemaw")), "Vati-Firemaw")
        H.Deliver({ { prefix = "OtherAddon", message = "whatever" } }, "Victim-Firemaw")
        H.Deliver({ "1AD:garbage" }, "Victim-Firemaw")
        H.Deliver({ "nonsense" }, "Victim-Firemaw")
        T.eq(ns.Reports:Count(), 0, "nothing stored")
        T.eq(ns.Transport.stats.dropped, 1, "unparseable message counted")
        T.noErrors()
    end)

    T.case("implausible times are rejected", function()
        local ns = H.Boot({ client = "era" })
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime + 3600)), "Victim-Firemaw")
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime - 31 * 86400)), "Victim-Firemaw")
        T.eq(ns.Reports:Count(), 0, "rejected")
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime + 60)), "Victim-Firemaw")
        T.eq(ns.Reports:Count(), 1, "small clock skew allowed")
    end)

    T.case("a live death older than an hour is refused, a relayed one is still taken", function()
        local ns = H.Boot({ client = "era" })
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime - 2 * 3600)), "Victim-Firemaw")
        T.eq(ns.Reports:Count(), 0, "refused")
        T.ok(ns.Reports.lastRejected:find("too old", 1, true), "reason kept for /hh sync")
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime - 30 * 60)), "Victim-Firemaw")
        T.eq(ns.Reports:Count(), 1, "half an hour old is fine")
        local record = ns.Protocol.EncodeDeath(PeerReport("Other-Firemaw", H.serverTime - 2 * 3600))
        T.ok(ns.Reports:AddRelayed(record, "Helper-Firemaw"), "relayed at catch-up")
    end)

    T.case("another HeadHunter's death keeps which of our characters got it, when and where", function()
        local ns = H.Boot({ client = "era" })
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw")), "Victim-Firemaw")
        local peer = ns.Reports:Get("Victim-Firemaw:" .. H.serverTime)
        T.eq(peer.receivedBy, ns.Utils.UnitKey("player"), "our character")
        T.eq(peer.receivedAt, ns.Utils.ServerTime(), "when")
        T.eq(peer.receivedMap, ns.Utils.PlayerMapID(), "where we were")
        local relayed = ns.Reports:AddRelayed(ns.Protocol.EncodeDeath(PeerReport("Other-Firemaw", H.serverTime - 60)), "Helper-Firemaw")
        T.eq(relayed.receivedBy, ns.Utils.UnitKey("player"), "relayed too")
        local own = RealDeath(ns)
        T.eq(ns.Reports:Get(own.id).receivedBy, nil, "not on our own death")
        T.ok(not ns.Protocol.EncodeDeath(peer):find(peer.receivedBy, 1, true), "never sent on")
    end)

    T.case("duplicates are ignored and senders are rate limited", function()
        local ns = H.Boot({ client = "era" })
        local report = PeerReport("Victim-Firemaw")
        H.Deliver(PeerMessage(ns, report), "Victim-Firemaw")
        H.Deliver(PeerMessage(ns, report), "Victim-Firemaw")
        T.eq(ns.Reports:Count(), 1, "duplicate ignored")
        for i = 1, 15 do
            H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime - i * 60)), "Victim-Firemaw")
        end
        T.eq(ns.Reports:Count(), ns.Reports.SENDER_LIMIT, "capped per sender")
        H.clock = H.clock + ns.Reports.SENDER_WINDOW + 1
        H.Deliver(PeerMessage(ns, PeerReport("Victim-Firemaw", H.serverTime - 3000)), "Victim-Firemaw")
        T.eq(ns.Reports:Count(), ns.Reports.SENDER_LIMIT + 1, "window slides")
    end)

    -- Forever keys are "Given Family": an Era-style killer key would be malformed there
    local FOREVER_KILLER = { key = "Grim Reaper", name = "Grim Reaper", level = 60, class = "ROGUE", race = "Orc" }

    T.case("forever: sender formats with realm or without space match the victim", function()
        local ns = H.Boot({ client = "forever" })
        H.Deliver(PeerMessage(ns, PeerReport("Joob Stabber", H.serverTime - 10, FOREVER_KILLER)), "Joob Stabber-ClassicBetaPvP2")
        H.Deliver(PeerMessage(ns, PeerReport("Joob Stabber", H.serverTime - 20, FOREVER_KILLER)), "JoobStabber-ClassicBetaPvP2")
        H.Deliver(PeerMessage(ns, PeerReport("Joob Stabber", H.serverTime - 30, FOREVER_KILLER)), "Joob")
        T.eq(ns.Reports:Count(), 2, "two formats accepted, given name alone rejected")
    end)

    T.case("the inbox is processed under a time budget", function()
        local ns = H.Boot({ client = "era" })
        H.profileStep = 2 -- every record costs 2 ms against a 3 ms budget
        local messages = {}
        for i = 1, 6 do
            messages[i] = PeerMessage(ns, PeerReport("Victim" .. i .. "-Firemaw", H.serverTime - i))[1]
            H.Fire("CHAT_MSG_ADDON", "HeadHunter", messages[i], "CHANNEL", "Victim" .. i .. "-Firemaw")
        end
        T.eq(ns.Reports:Count(), 0, "nothing handled inside the event")
        H.Advance(0)
        local afterOne = ns.Reports:Count()
        T.ok(afterOne > 0 and afterOne < 6, "partial batch per frame: " .. afterOne)
        for _ = 1, 10 do H.Advance(0) end
        T.eq(ns.Reports:Count(), 6, "all handled over several frames")
    end)

    -------------------------------------------------
    -- Completing incomplete killers across clients
    -------------------------------------------------

    T.case("identity from the victim completes a peer report; from anyone else it does not", function()
        local ns = H.Boot({ client = "forever" })
        local report = PeerReport("Joob Stabber", H.serverTime - 10,
            { name = "Kuh", nameIncomplete = true, guid = "Player-4613-00A96B33" })
        H.Deliver(PeerMessage(ns, report), "Joob Stabber")
        local id = "Joob Stabber:" .. (H.serverTime - 10)
        local identity = ns.Protocol.EncodeIdentity(id, { guid = "Player-4613-00A96B33", key = "Kuh Blam", level = 20, class = "HUNTER" })
        local message = ns.Protocol.Pack("A", "G", { identity })
        H.Deliver(message, "Someone Else")
        T.eq(ns.Reports:Get(id).killer.key, nil, "stranger ignored")
        H.Deliver(message, "Joob Stabber")
        T.eq(ns.Reports:Get(id).killer.key, "Kuh Blam", "victim completes")
        T.eq(ns.Reports:Get(id).killer.level, 20, "level filled")
    end)

    T.case("own incomplete report: identity is broadcast once when the GUID resolves", function()
        local ns = H.Boot({ client = "forever" })
        ns.DeathReports:Record({
            killer = { guid = "Player-7", name = "Kuh", nameIncomplete = true },
            confidence = "exact",
        }, "test")
        H.Advance(3)
        local before = #H.sent
        H.units.nameplate1 = { name = "Kuh", realm = "Blam", level = 20, class = "HUNTER", race = "Orc",
            faction = "Horde", isPlayer = true, guid = "Player-7" }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.Advance(3)
        T.eq(#H.sent, before + 1, "one identity message")
        T.ok(H.sent[#H.sent].message:find("^1AG:") ~= nil, "identity type")
        T.ok(H.sent[#H.sent].message:find("Kuh Blam", 1, true) ~= nil, "carries the full key")
        H.clock = H.clock + 5
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.Advance(3)
        T.eq(#H.sent, before + 1, "not repeated")
        T.noErrors()
    end)

    T.case("end to end: a Forever death reaches another Forever client", function()
        -- Client A dies to Kuh Blam (seen on a nameplate), via Death Recap
        local nsA = H.Boot({ client = "forever" })
        H.units.nameplate1 = { name = "Kuh", realm = "Blam", level = 20, class = "HUNTER", race = "Orc",
            sex = 2, faction = "Horde", isPlayer = true, guid = "Player-4613-00A96B33" }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.recap = { { sourceGUID = "Player-4613-00A96B33", sourceName = "Kuh-ClassicBetaPvP2",
            sourceFlags = 66888, overkill = 40, amount = 110, timestamp = H.serverTime - 5 } }
        H.Fire("PLAYER_DEAD")
        H.Advance(0.3)
        H.Advance(3)
        T.eq(#H.sent, 1, "A broadcast its death")
        local wire = { H.sent[1] }
        local victim = nsA.db.deaths[1].victim.key

        -- Client B, another character, receives it
        local nsB = H.Boot({ client = "forever" })
        H.units.player.name = "Other Person"
        H.Deliver(wire, victim .. "-ClassicBetaPvP")
        local total, mine, peers = nsB.Reports:Count()
        T.eq(peers, 1, "B stored A's death")
        local id = victim .. ":" .. (H.serverTime - 5)
        local got = nsB.Reports:Get(id)
        T.eq(got.killer.key, "Kuh Blam", "killer")
        T.eq(got.killer.level, 20, "level")
        T.eq(got.confidence, "exact", "confidence")
        T.noErrors()
    end)

    T.case("/hh sync ping reaches another client and is printed there", function()
        H.Boot({ client = "forever" })
        H.Slash("sync ping")
        H.Advance(3)
        T.eq(#H.sent, 1, "ping sent")
        T.ok(H.sent[1].message:find("^1AT:") ~= nil, "ping type")
        local wire = { H.sent[1] }
        H.Boot({ client = "forever" })
        H.Deliver(wire, "Other-Firemaw")
        T.ok(H.Printed("Sync ping from Other%-Firemaw"), "printed on the receiver")
        T.noErrors()
    end)

    T.case("a permanent channel refusal stops retries instead of looping", function()
        local ns = H.Boot({ client = "forever" })
        H.sendResults.CHANNEL = 4
        H.Slash("sync ping")
        for _ = 1, 10 do H.Advance(3) end
        T.eq(#H.attempts, 1, "tried once, not every 3 s")
        T.eq(ns.Transport.stats.failed, 1, "one failure")
        H.Slash("sync")
        T.ok(H.Printed("refused by the server: 4 %(InvalidChatType%)"), "reason shown")
        T.noErrors()
    end)

    T.case("a throttle result is retried", function()
        local ns = H.Boot({ client = "forever" })
        H.sendResults.CHANNEL = 3
        H.Slash("sync ping")
        H.Advance(3)
        H.sendResults.CHANNEL = nil
        H.Advance(3)
        T.eq(#H.sent, 1, "sent on retry")
    end)

    T.case("/hh sync probe reports every chat type", function()
        H.Boot({ client = "era" })
        H.sendResults.CHANNEL = 4
        H.sendResults.PARTY = 5
        H.Slash("sync probe")
        T.ok(H.Printed("via CHANNEL: refused · result 4 %(InvalidChatType%)"), "channel refused")
        T.ok(H.Printed("via PARTY: refused · result 5 %(NotInGroup%)"), "party")
        T.ok(H.Printed("via WHISPER: accepted"), "whisper")
        T.noErrors()
    end)

    T.case("/hh sync chat: channel text is sent, received, and hidden from chat windows", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("sync chat")
        T.eq(#H.chatSent, 1, "sent")
        T.eq(H.chatSent[1].chatType, "CHANNEL", "chat type")
        T.eq(H.chatSent[1].target, 5, "our channel")
        T.ok(H.chatSent[1].text:find("^HH1:test ") ~= nil, "marked text")

        -- CHAT_MSG_CHANNEL: text, sender, language, channelName, target, flags,
        -- zoneChannelID, channelIndex, channelBaseName
        H.Fire("CHAT_MSG_CHANNEL", "HH1:test 01:02:03", "Other-Firemaw", "", "5. HeadHunterSync", "", "", 0, 5, "HeadHunterSync")
        T.ok(H.Printed("Channel text from Other%-Firemaw: test 01:02:03"), "received")
        local filter = H.chatFilters.CHAT_MSG_CHANNEL
        T.eq(filter(nil, "CHAT_MSG_CHANNEL", "HH1:test", "Other", "", "5. HeadHunterSync", "", "", 0, 5, "HeadHunterSync"),
            true, "our line hidden")
        T.eq(filter(nil, "CHAT_MSG_CHANNEL", "LFG deadmines", "Other", "", "2. Trade", "", "", 0, 2, "Trade"),
            false, "other channels untouched")
        H.Fire("CHAT_MSG_CHANNEL", "HH1:x", "Other-Firemaw", "", "2. Trade", "", "", 0, 2, "Trade")
        T.ok(not H.Printed("Channel text from Other%-Firemaw: x"), "marker on another channel ignored")
        T.noErrors()
    end)

    -------------------------------------------------
    -- Classic Era routes (channel addon messages are refused there)
    -------------------------------------------------

    T.case("era: never tries the channel; no guild or group means nothing sent automatically", function()
        local ns = H.Boot({ client = "era" })
        RealDeath(ns)
        H.Advance(3)
        T.eq(#H.attempts, 0, "no doomed channel attempt")
        T.eq(ns.Transport:PendingCount(), 1, "kept for when a route appears")
        H.Slash("sync")
        T.ok(H.Printed("auto routes none"), "no route shown")
        T.ok(H.Printed("realm%-wide needs the Report button"), "reason shown")
        T.noErrors()
    end)

    T.case("era: in a guild, reports go out via GUILD", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild = true
        RealDeath(ns)
        H.Advance(3)
        T.eq(#H.sent, 1, "sent")
        T.eq(H.sent[1].chatType, "GUILD", "guild route")
    end)

    T.case("era: in a guild and a party, both routes get the message", function()
        local ns = H.Boot({ client = "era" })
        H.inGuild, H.inGroup = true, true
        RealDeath(ns)
        H.Advance(3)
        T.eq(#H.sent, 2, "two routes")
        T.eq(H.sent[1].chatType, "GUILD", "guild")
        T.eq(H.sent[2].chatType, "PARTY", "party")
    end)

    T.case("era: a report that became sendable later still goes out", function()
        local ns = H.Boot({ client = "era" })
        RealDeath(ns)
        H.Advance(3)
        T.eq(#H.sent, 0, "no route yet")
        H.inRaid = true
        H.Advance(3)
        T.eq(#H.sent, 1, "sent once grouped")
        T.eq(H.sent[1].chatType, "RAID", "raid route")
    end)

    T.case("era: death prompt, Report click sends channel text, another client stores it", function()
        local ns = H.Boot({ client = "era" })
        RealDeath(ns, nil, "Sacredsnack-Mograine")
        T.eq(#H.popups, 1, "prompt shown")
        T.ok(H.popups[1].text:find("Sacredsnack%-Mograine") ~= nil, "prompt names the killer")
        T.ok(H.popups[1].text:find("Bully kill") ~= nil, "prompt shows the kill type")
        T.eq(_G.StaticPopupDialogs.HEADHUNTER_REPORT.whileDead, 1, "usable while dead")

        _G.StaticPopupDialogs.HEADHUNTER_REPORT.OnAccept()
        T.eq(#H.chatSent, 1, "one channel text line")
        local line = H.chatSent[1]
        T.eq(line.chatType, "CHANNEL", "channel")
        T.eq(line.target, 5, "our channel")
        T.ok(line.text:find("^HH1:1AD:") ~= nil, "marked protocol message")
        T.ok(#line.text <= 255, "fits in a chat line")
        T.eq(ns.ReportPrompt:PendingCount(), 0, "nothing left waiting")
        T.ok(H.Printed("Reported 1 death"), "confirmation")

        -- Another Era client on the same channel
        local text = line.text
        local nsB = H.Boot({ client = "era" })
        H.units.player.name = "Headhunta"
        H.Fire("CHAT_MSG_CHANNEL", text, "Vati-Firemaw", "", "5. HeadHunterSync", "", "", 0, 5, "HeadHunterSync")
        for _ = 1, 5 do H.Advance(0) end
        local _, _, peers = nsB.Reports:Count()
        T.eq(peers, 1, "stored as a peer report")
        T.eq(nsB.Transport.diag.lastSender, "Vati-Firemaw via CHANNELTEXT", "arrived as channel text")
        T.noErrors()
    end)

    T.case("era: several deaths wait for one click; Skip drops them; /hh report sends", function()
        local ns = H.Boot({ client = "era" })
        RealDeath(ns, H.serverTime - 20)
        RealDeath(ns, H.serverTime - 10)
        T.eq(ns.ReportPrompt:PendingCount(), 2, "two waiting")
        T.ok(H.popups[#H.popups].text:find("%+1 more") ~= nil, "count shown")
        _G.StaticPopupDialogs.HEADHUNTER_REPORT.OnCancel()
        T.eq(ns.ReportPrompt:PendingCount(), 0, "skipped")
        T.eq(#H.chatSent, 0, "nothing sent")
        H.Slash("report")
        T.ok(H.Printed("No death reports waiting"), "nothing to send")
        RealDeath(ns, H.serverTime - 5)
        H.Slash("report")
        T.eq(#H.chatSent, 1, "/hh report sent it")
    end)

    -- The game functions the death, resurrection and corpse clicks call, each counting its calls
    local function GameFunctions()
        local calls = {}
        for _, name in ipairs({ "RepopMe", "UseSoulstone", "AcceptResurrect", "RetrieveCorpse" }) do
            _G[name] = function() calls[#calls + 1] = name end
        end
        _G.C_DeathInfo = { UseSelfResurrectOption = function() calls[#calls + 1] = "UseSelfResurrectOption" end }
        return calls
    end

    T.case("era: Release Spirit sends the waiting reports, no Report popup while dead", function()
        local calls = GameFunctions()
        local ns = H.Boot({ client = "era" })
        H.units.player.dead = true
        RealDeath(ns, H.serverTime - 10)
        RealDeath(ns, H.serverTime - 5)
        T.eq(#H.popups, 0, "no Report popup while dead")
        T.eq(ns.ReportPrompt:PendingCount(), 2, "two waiting")

        _G.RepopMe()
        T.eq(calls[1], "RepopMe", "the game still releases")
        T.eq(#H.chatSent, 1, "both deaths in one channel text line")
        T.eq(H.chatSent[1].chatType, "CHANNEL", "realm-wide")
        T.eq(ns.ReportPrompt:PendingCount(), 0, "nothing left waiting")

        H.units.player.dead = false
        H.Fire("PLAYER_UNGHOST")
        T.eq(#H.popups, 0, "no popup once sent")
        T.noErrors()
    end)

    T.case("era: Reincarnation, the soulstone, a resurrection and the corpse send too", function()
        GameFunctions()
        local ns = H.Boot({ client = "era" })
        H.units.player.dead = true
        RealDeath(ns, H.serverTime - 40)
        _G.C_DeathInfo.UseSelfResurrectOption(1, 1)
        T.eq(#H.chatSent, 1, "Reincarnation sent it")

        RealDeath(ns, H.serverTime - 30)
        _G.UseSoulstone()
        T.eq(#H.chatSent, 2, "the soulstone sent it")

        RealDeath(ns, H.serverTime - 20)
        _G.AcceptResurrect()
        T.eq(#H.chatSent, 3, "accepting the resurrection sent it")

        RealDeath(ns, H.serverTime - 10)
        _G.RetrieveCorpse()
        T.eq(#H.chatSent, 4, "recovering the corpse sent it")
        _G.RetrieveCorpse()
        T.eq(#H.chatSent, 4, "nothing waiting, nothing sent")
    end)

    T.case("era: alive again with reports waiting, the Report popup asks", function()
        GameFunctions()
        local ns = H.Boot({ client = "era" })
        H.units.player.dead = true
        RealDeath(ns)
        H.Fire("PLAYER_ALIVE")
        T.eq(#H.popups, 0, "a ghost is not asked")
        H.units.player.dead = false
        H.Fire("PLAYER_UNGHOST")
        T.eq(H.popups[#H.popups].which, "HEADHUNTER_REPORT", "asked once alive")
        T.eq(#H.chatSent, 0, "nothing sent without a click")
    end)

    T.case("era: simulated deaths and Forever deaths never prompt", function()
        H.Boot({ client = "era" })
        H.Slash("sim death Gank 60 ROGUE Orc")
        T.eq(#H.popups, 0, "no prompt for sim")
        local nsF = H.Boot({ client = "forever" })
        RealDeath(nsF)
        T.eq(#H.popups, 0, "no prompt on Forever")
    end)

    T.case("/hh sync and /hh reports", function()
        local ns = H.Boot({ client = "era" })
        H.Slash("sim death Gank 60 ROGUE Orc")
        H.Slash("sync")
        H.Slash("reports")
        T.ok(H.Printed("Sync: channel joined #5"), "/hh sync")
        T.ok(H.Printed("Sync diag: faction Alliance"), "/hh sync diag")
        T.ok(H.Printed("Shared reports: 1"), "/hh reports")
        T.noErrors()
    end)

    T.case("test mode (HeadHunter_Dev noSharing): nothing is sent, and the chat says so", function()
        local ns = H.Boot({ client = "era", dev = { noSharing = true } })
        H.inGuild = true
        T.ok(H.Printed("Test mode"), "login line")
        H.units.target = { name = "Gank", level = 31, class = "ROGUE", race = "Dwarf", faction = "Alliance", isPlayer = true }
        H.units.mouseover = { name = "Bob", level = 29, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Gank has defeated Bob in a duel")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(ns.Duels:Count(), 1, "still stored")
        T.eq(#H.sent, 0, "no addon message")
        T.eq(ns.Transport:SendRealmWide("U", { "x" }), 0, "no channel text")
        T.noErrors()
    end)

    T.case("without test mode the same duel is shared", function()
        local ns = H.Boot({ client = "era", dev = { trust = { "Tester-Firemaw" } } })
        H.inGuild = true
        T.ok(not H.Printed("Test mode"), "no login line")
        H.units.target = { name = "Gank", level = 31, class = "ROGUE", race = "Dwarf", faction = "Alliance", isPlayer = true }
        H.units.mouseover = { name = "Bob", level = 29, class = "MAGE", race = "Gnome", faction = "Alliance", isPlayer = true }
        H.Fire("CHAT_MSG_SYSTEM", "Gank has defeated Bob in a duel")
        for _ = 1, 30 do H.Advance(1) end
        T.eq(ns.Duels:Count(), 1, "stored")
        T.ok(#H.sent > 0, "shared")
        T.noErrors()
    end)
end

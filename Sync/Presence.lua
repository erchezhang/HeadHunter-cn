-- HH-110: how many HeadHunters are online. Each addon says "here" (its version) at login
-- and every INTERVAL seconds through the normal outbox; everyone counts the players heard from
-- within WINDOW, per faction, plus themselves.
--   Forever: the hidden channel reaches the whole region, both factions.
--   Era:     addon messages only reach the guild and group (custom channels refuse
--            them), so the count says "in your guild and group".
-- A newcomer's first "here" gets one early answer (throttled), so they see the count
-- within a minute instead of an interval. With many online only about ANSWER_TARGET
-- of us answer (HH-116): the rest reach the newcomer with their next repeat.
-- HH-116: the totals are kept as players come and go (every message received calls
-- Heard, so no recount of the whole list per message), and above CAP online the count
-- switches off for the session: no more "here", no answers, the window says "500+".
--
--   Presence:Count() -> { total, Alliance, Horde, scope = "region" | "group", capped }
-- Fires HH_PRESENCE_UPDATED when the count changes.

local addonName, ns = ...
local L = ns.L

local Presence = ns:RegisterModule("Presence", {})

local OWNER = "Presence"

-- Logging out cannot send anything reliably, so a slow repeat is what lets players who
-- left drop out and keeps those who stay counted.
-- 1.0.4: the server refuses addon messages on the channel since WoW Forever's launch, so
-- "here" is rarely heard. The channel's member list (Sync/Gossip.lua: SetRoster) is who is
-- online instead: a member counts as known (Knows: the Gang tab's online, the relay), and
-- the total is the list's when it has more; it does not tell factions (scope "channel").
-- 1.0.4: a newer version heard from UPDATE_SOURCES different players is said once a session
-- ("A newer HeadHunter ... is available"); versions come with presence (group) and with the
-- first gossip whisper to each member (Sync/Gossip.lua). A version we cannot read is ignored.
Presence.INTERVAL = 600      -- seconds between our announcements
Presence.WINDOW = 1500       -- heard within this long counts as online
Presence.FIRST_DELAY = 30    -- after login, once the channel is joined
Presence.ANSWER_DELAY = 20   -- early answer to a newcomer, coalesced
Presence.ANSWER_COOLDOWN = 120
Presence.ANSWER_TARGET = 5   -- about this many answer a newcomer, however many are online
Presence.CAP = 500           -- above this many online the count switches off (author, 2026-09-26)
Presence.PRUNE_EVERY = 60    -- seconds between drops of players not heard within WINDOW
Presence.UPDATE_SOURCES = 2

local seen = {}              -- compact name -> { t, faction, version }
ns.Memory:Track("HeadHunters around", function() return seen end)
local counts = { Alliance = 0, Horde = 0 }
local capped = false
local lastPrune = -math.huge
local lastAnswer = -math.huge
local lastTotal
-- 1.0.4: compact name -> home server (or true) of the channel's members, from Sync/Gossip.lua
local roster
local rosterCount = 0
-- HH-177: compact name -> home server of the plain channel's members we listen to
-- (Transport.LISTEN_TO_LEGACY_CHANNEL), from Sync/Gossip.lua; not counted as online
local legacyServers = {}
-- 1.0.4: newer version -> { compact name -> true }, and the version we last said
local newer = {}
local told

local function Announce()
    if capped or not ns.Guards:IsActive() then return end
    ns.Transport:Queue(ns.Protocol.TYPES.PRESENCE, ns.version, ns.Transport.PRIORITY.bulk, "presence")
end

local function Prune(now)
    lastPrune = now
    for name, peer in pairs(seen) do
        if now - peer.t > Presence.WINDOW then
            counts[peer.faction] = counts[peer.faction] - 1
            seen[name] = nil
        end
    end
end

-- When we last heard a player on the HeadHunter channel (Utils.Now()), or nil
function Presence:LastHeard(name)
    local peer = seen[name]
    return peer and peer.t or nil
end

-- HH-151: a HeadHunter heard lately, or on the channel's member list (a compact name)
function Presence:Knows(name)
    if roster and name and roster[name] then return true end
    local peer = seen[name]
    return peer ~= nil and ns.Utils.Now() - peer.t <= self.WINDOW
end

-- HH-151: the others online on our home server, and on other servers (unknown: ours,
-- as only the channel leaves the server out, and it is ours)
function Presence:Servers()
    local mine, now = ns.Utils.PlayerServer(), ns.Utils.Now()
    local ours, others = 0, 0
    if roster then
        local me = ns.Utils.CompactName(ns.Utils.UnitKey("player"))
        for name, server in pairs(roster) do
            if name ~= me then
                if type(server) == "number" and mine and server ~= mine then others = others + 1 else ours = ours + 1 end
            end
        end
        return ours, others
    end
    for _, peer in pairs(seen) do
        if now - peer.t <= self.WINDOW then
            if peer.server and mine and peer.server ~= mine then others = others + 1 else ours = ours + 1 end
        end
    end
    return ours, others
end

-- HH-177: a player's home server as far as we know it (a compact name): from the channel's
-- member list (their GUID), else from what a route told when we heard them; nil if unknown
function Presence:KnownServer(name)
    local listed = roster and name and roster[name]
    if type(listed) == "number" then return listed end
    if name and legacyServers[name] then return legacyServers[name] end
    local peer = name and seen[name]
    return peer and peer.server or nil
end

function Presence:Count()
    local now = ns.Utils.Now()
    if now - lastPrune >= self.PRUNE_EVERY then Prune(now) end
    local count = { total = counts.Alliance + counts.Horde, Alliance = counts.Alliance, Horde = counts.Horde }
    local mine = ns.Utils.UnitFaction("player")
    if mine and count[mine] then
        count[mine] = count[mine] + 1
        count.total = count.total + 1
    end
    count.scope = ns.Transport:RealmWideNeedsClick() and "group" or "region"
    if roster and rosterCount > count.total then
        count.total = rosterCount
        count.scope = "channel"
    end
    count.capped = capped
    return count
end

function Presence:Capped()
    return capped
end

local function Changed()
    local total = Presence:Count().total
    if not capped and total > Presence.CAP then
        -- For the rest of the session: switching back on would only flip it off again
        capped = true
        ns:Debug("Online count off:", total, "HeadHunters heard")
    end
    if total ~= lastTotal then
        lastTotal = total
        ns.Events:Fire("HH_PRESENCE_UPDATED")
    end
end

-- HH-177: the home servers of the plain channel's members (Sync/Gossip.lua), by compact name
function Presence:SetLegacyRoster(members)
    legacyServers = {}
    for name, member in pairs(members or {}) do
        if type(member.server) == "number" then legacyServers[name] = member.server end
    end
end

-- 1.0.4: the channel's members (Sync/Gossip.lua), by compact name
function Presence:SetRoster(members)
    roster, rosterCount = {}, 0
    for name, member in pairs(members or {}) do
        roster[name] = member.server or true
        rosterCount = rosterCount + 1
    end
    Changed()
end

-- The share of us that answers a newcomer: 1 while few are online
function Presence.AnswerChance(online)
    return math.min(1, Presence.ANSWER_TARGET / math.max(1, (online or 1) - 1))
end

-- Called by Transport for every message received (version only from presence ones)
-- server: the sender's home server when the route tells it (HH-151); kept once known
function Presence:Heard(sender, faction, version, server)
    local name = ns.Utils.CompactName(sender)
    if not name or (faction ~= "Alliance" and faction ~= "Horde") then return end
    local now = ns.Utils.Now()
    local before = seen[name]
    local isNew = not before or now - before.t > self.WINDOW
    if not before then
        counts[faction] = counts[faction] + 1
    elseif before.faction ~= faction then
        counts[before.faction] = counts[before.faction] - 1
        counts[faction] = counts[faction] + 1
    end
    if version then self:NoteVersion(name, tostring(version):sub(1, 16)) end
    seen[name] = {
        t = now,
        faction = faction,
        version = version and tostring(version):sub(1, 16) or (before and before.version) or "?",
        server = server or (before and before.server),
    }
    if isNew and not capped and now - lastAnswer >= self.ANSWER_COOLDOWN
        and math.random() < Presence.AnswerChance(self:Count().total) then
        lastAnswer = now
        C_Timer.After(self.ANSWER_DELAY, Announce)
    end
    Changed()
end

-- "1.0.4" -> { 1, 0, 4 }; "1.1.0-rc.1" -> { 1, 1, 0, rc = true }; nil when it is no version
function Presence.ParseVersion(text)
    if type(text) ~= "string" then return nil end
    local a, b, c, rest = text:match("^(%d+)%.(%d+)%.?(%d*)(.*)$")
    if not a then return nil end
    return { tonumber(a), tonumber(b), tonumber(c) or 0, rc = rest ~= "" }
end

-- True when version `a` is newer than `b`; a release candidate is older than its release
function Presence.Newer(a, b)
    local va, vb = Presence.ParseVersion(a), Presence.ParseVersion(b)
    if not va or not vb then return false end
    for i = 1, 3 do
        if va[i] ~= vb[i] then return va[i] > vb[i] end
    end
    return vb.rc and not va.rc
end

-- A version another player runs: a newer one heard from UPDATE_SOURCES players is said once
-- (again only for a version newer than the one said)
function Presence:NoteVersion(name, version)
    if not name or not self.Newer(version, ns.version) then return end
    newer[version] = newer[version] or {}
    newer[version][name] = true
    local count = 0
    for _ in pairs(newer[version]) do count = count + 1 end
    if count < self.UPDATE_SOURCES or (told and not self.Newer(version, told)) then return end
    told = version
    ns:Print(string.format(L.UPDATE_AVAILABLE, version, ns.version))
end

-- Versions heard (for /hh online): version -> players
function Presence:Versions()
    local versions = { [ns.version] = 1 }
    for _, peer in pairs(seen) do
        versions[peer.version] = (versions[peer.version] or 0) + 1
    end
    return versions
end

-- The repeat is skipped when we broadcast anything else within the interval: the
-- others heard from us already (Transport.lastBroadcastAt). At login that is usually
-- the catch-up hello (HH-116: one login broadcast instead of two).
function Presence.RepeatNeeded(now)
    local last = ns.Transport.lastBroadcastAt
    return not last or now - last >= Presence.INTERVAL
end

local function Loop()
    C_Timer.After(Presence.INTERVAL, function()
        if Presence.RepeatNeeded(ns.Utils.Now()) then Announce() end
        Changed()
        Loop()
    end)
end

ns.Events:Register("HH_INITIALIZED", function()
    -- Presence records need no handler of their own: Transport reports every sender
    ns.Transport:RegisterHandler(ns.Protocol.TYPES.PRESENCE, function() end)
    C_Timer.After(Presence.FIRST_DELAY, function()
        if Presence.RepeatNeeded(ns.Utils.Now()) then Announce() end
        Loop()
    end)
end, OWNER)

function Presence.Describe(count)
    if count.capped then
        return string.format(L.ONLINE_CAPPED, Presence.CAP)
    end
    if count.scope == "group" then
        return string.format(L.ONLINE_GROUP, count.total)
    end
    if count.scope == "channel" then
        return string.format(L.ONLINE_CHANNEL, count.total)
    end
    return string.format(L.ONLINE_REGION, count.total, count.Alliance, count.Horde)
end

-- The short line in the window: "12 online", "500+ online"
function Presence.Short(count)
    if count.capped then return string.format(L.ONLINE_SHORT_CAPPED, Presence.CAP) end
    return string.format(count.scope == "group" and L.ONLINE_SHORT_GROUP or L.ONLINE_SHORT, count.total)
end

ns.SlashCommands:Register("online", function()
    local count = Presence:Count()
    ns:Print(Presence.Describe(count))
    if capped then return end
    if count.scope ~= "group" then
        local ours, others = Presence:Servers()
        ns:Print(string.format(L.ONLINE_SERVERS, ours + 1, others))
    end
    local parts = {}
    for version, players in pairs(Presence:Versions()) do
        parts[#parts + 1] = string.format("%s (%d)", version, players)
    end
    table.sort(parts)
    ns:Print(string.format(L.ONLINE_VERSIONS, table.concat(parts, ", ")))
end, L.HELP_ONLINE)

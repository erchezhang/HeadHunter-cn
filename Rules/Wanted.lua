-- M3 runtime: keeps the WANTED list derived from the shared report set.
--
-- Recomputes (Rules/Engine.lua) after reports arrive, debounced, inside a coroutine
-- that yields on a per-frame time budget (features.md section 7). A ticker catches
-- timers that run out between reports. Changes are announced as events for alerts
-- (M4) and UI (M6):
--   HH_WANTED_ADDED(entry)            an enemy became WANTED
--   HH_WANTED_RANK(entry, oldRank)    rank went up
--   HH_WANTED_EXPIRED(entry)          7 days without a kill
--   HH_WANTED_CAUGHT(entry, before)   killed by a HeadHunter or their group (HH-048),
--                                     WANTED or at large (before.atLarge)
--   HH_WANTED_UPDATED()               the list changed in any way
--
--   Wanted:Get(id), Wanted:ByKey(key), Wanted:List() (WANTED only, sorted),
--   Wanted:All() (every enemy with kills)
--
-- HH-160 (1.1.1): a Bully mark lasts 10 days (30 until 2026-11-30) after the newest bully kill
-- (RulesEngine.BULLY_WINDOW). Each recompute counts against the clock; the expiry
-- ticker recomputes once a bully kill drops out, so a mark ends without a new kill.
--
-- HH-167 (author, 2026-11-30: a player saw 175 MB; every new report made 26 MB of garbage
-- recounting 5000 enemies over 5000 reports): a report added or updated recounts only the
-- enemies it names, from an index of each enemy's reports (ComputeSome), with the same
-- engine and merges as a full recount. So does a catch and a list record other HeadHunters
-- shared (RequestSome: one outlaw each). The full recount stays for what touches everyone:
-- login, our own website download, settings and the timers, and for more than PARTIAL_MAX
-- enemies waiting at once (a login catch-up).

local addonName, ns = ...
local L = ns.L

local Wanted = ns:RegisterModule("Wanted", {})

local OWNER = "Wanted"

Wanted.DEBOUNCE = 1          -- seconds after the last report before recomputing
Wanted.BUDGET_MS = 3         -- per frame
Wanted.EXPIRY_CHECK = 60     -- seconds
-- Entries merged or compared between yields of a paced recount
Wanted.YIELD_ENTRIES = 100
-- HH-167: more enemies than this waiting for a recount make one full recount instead
Wanted.PARTIAL_MAX = 50

local entries = {}           -- id -> entry
local computing = false
local scheduled = false
-- HH-167: a full recount asked for, and the enemy ids waiting for their own (id -> true)
local fullPending = false
local pendingIds, pendingCount = {}, 0
-- HH-167: enemy id -> { report -> true }, and report -> { enemy id -> true }; weak keys,
-- so a pruned report goes with the garbage
local WEAK_KEYS = { __mode = "k" }
local reportsByEnemy = {}
local idsByReport = setmetatable({}, WEAK_KEYS)
ns.Memory:Track("WANTED list", function() return entries end)
ns.Memory:Track("WANTED report index", function() return reportsByEnemy end)
ns.Memory:Track("WANTED report index (by report)", function() return idsByReport end)

function Wanted:Get(id)
    return id and entries[id]
end

function Wanted:ByKey(key)
    return key and entries[key]
end

-- The entry for an enemy cache record: by key, or by GUID for Forever players still
-- known only by their given name
function Wanted:ForRecord(record)
    return (record.key and self:ByKey(record.key)) or (record.guid and self:Get("guid:" .. record.guid))
end

function Wanted:All()
    return entries
end

local function RankOrder(entry)
    return entry.rank and ns.RulesEngine.RANK_ORDER[entry.rank] or 0
end

-- At large (author, 2026-09-26): WANTED ran out without a catch, newest last kill first
function Wanted:AtLarge()
    local list = {}
    for _, entry in pairs(entries) do
        if entry.atLarge then list[#list + 1] = entry end
    end
    table.sort(list, function(a, b)
        return (a.lastKill and a.lastKill.t or 0) > (b.lastKill and b.lastKill.t or 0)
    end)
    return list
end

-- WANTED now, or at large: an outlaw a catch still ends
function Wanted.Hunted(entry)
    return entry ~= nil and (entry.wanted or entry.atLarge) and true or false
end

-- The rank to show and pay for: the current one, or the last one while at large
function Wanted.CurrentRank(entry)
    return entry and (entry.rank or (entry.atLarge and entry.lastRank)) or nil
end

-- HH-160: the Bullies' order, every place taken once: most bully kills, then the
-- newest bully kill, then the name (and the id, for two entries of one name)
function Wanted.BullyBefore(a, b)
    local ca, cb = a.cowardKills or 0, b.cowardKills or 0
    if ca ~= cb then return ca > cb end
    local ta, tb = a.lastCowardKill or 0, b.lastCowardKill or 0
    if ta ~= tb then return ta > tb end
    local na, nb = a.name or a.id or "", b.name or b.id or ""
    if na ~= nb then return na < nb end
    return tostring(a.id or "") < tostring(b.id or "")
end

-- Currently WANTED, highest rank first, then most kills, then most recent
function Wanted:List()
    local list = {}
    for _, entry in pairs(entries) do
        if entry.wanted then list[#list + 1] = entry end
    end
    table.sort(list, function(a, b)
        local ra, rb = RankOrder(a), RankOrder(b)
        if ra ~= rb then return ra > rb end
        if a.kills ~= b.kills then return a.kills > b.kills end
        return (a.lastKill and a.lastKill.t or 0) > (b.lastKill and b.lastKill.t or 0)
    end)
    return list
end

local function SerialWindow()
    local minutes = ns.db and tonumber(ns.db.settings.serialKillerWindowMin) or 15
    minutes = math.max(5, math.min(15, minutes))
    return minutes * 60
end

-- A step counter for the loops over every entry: calls `yield` (when given) every
-- YIELD_ENTRIES steps, so a long list (the website's bullies) spreads over frames
local function Pacer(yield)
    local steps = 0
    return function()
        steps = steps + 1
        if yield and steps % Wanted.YIELD_ENTRIES == 0 then yield() end
    end
end

-- One enemy's new entry against the one before (either may be nil): adds the events to
-- `fire`, and says whether the list changed
local function Compare(entry, before, fire)
    if not entry then
        if before and before.wanted then fire[#fire + 1] = { "HH_WANTED_EXPIRED", before } end
        return before ~= nil
    end
    if entry.wanted and not (before and before.wanted) then
        fire[#fire + 1] = { "HH_WANTED_ADDED", entry }
        return true
    elseif entry.wanted and before and before.wanted and RankOrder(entry) > RankOrder(before) then
        fire[#fire + 1] = { "HH_WANTED_RANK", entry, before.rank }
        return true
    elseif before and before.wanted and not entry.wanted then
        if entry.lastCaught and entry.lastCaught ~= before.lastCaught then
            fire[#fire + 1] = { "HH_WANTED_CAUGHT", entry, before }
        else
            fire[#fire + 1] = { "HH_WANTED_EXPIRED", entry }
        end
        return true
    elseif before and before.atLarge and not entry.atLarge and not entry.wanted
            and entry.caughtAtLarge and entry.caughtAtLarge ~= before.caughtAtLarge then
        fire[#fire + 1] = { "HH_WANTED_CAUGHT", entry, before }
        return true
    end
    return not before or (entry.wanted and entry.kills ~= before.kills)
        or (entry.atLarge or false) ~= (before.atLarge or false)
        or (entry.badges and entry.badges.coward or false) ~= (before.badges and before.badges.coward or false)
        or (entry.cowardKills or 0) ~= (before.cowardKills or 0)
end

local function Announce(fire, changed)
    for _, event in ipairs(fire) do ns.Events:Fire(unpack(event)) end
    if changed then ns.Events:Fire("HH_WANTED_UPDATED") end
end

-- Compare old and new, then swap the list in and fire the change events at once. The
-- comparison yields now and then; the swap and the events never do, so nobody sees a
-- half-published list.
local function Publish(newEntries, yield)
    local old = entries
    local step = Pacer(yield)
    local fire = {}
    local changed = false
    for id, entry in pairs(newEntries) do
        step()
        if Compare(entry, old[id], fire) then changed = true end
    end
    for id, before in pairs(old) do
        step()
        if not newEntries[id] and Compare(nil, before, fire) then changed = true end
    end
    entries = newEntries
    Announce(fire, changed)
end

-- HH-167: only these enemies (id -> true) take their new entries (nil: gone)
local function PublishSome(ids, newEntries)
    local fire = {}
    local changed = false
    for id in pairs(ids) do
        if Compare(newEntries[id], entries[id], fire) then changed = true end
        entries[id] = newEntries[id]
    end
    Announce(fire, changed)
end

-- HH-047 level window (features.md section 4): the WANTED popup, and the Decline
-- penalty, only for players who can really fight the outlaw: from the outlaw's level
-- - 5 to + 9 (at +10 hunting them would be ganking too). A skull outlaw (level
-- unknown, at least levelMin) has no upper bound. Unknown level: everyone.
-- /hh debug levels off turns it off for testing with high-level characters.
Wanted.LEVEL_BELOW = 5
Wanted.LEVEL_ABOVE = 9

function Wanted.LevelWindowOff()
    return ns.db ~= nil and ns.db.settings.testNoLevelWindow == true
end

function Wanted.InLevelWindow(entry, myLevel)
    if Wanted.LevelWindowOff() then return true end
    myLevel = myLevel or ns.Utils.UnitLevel("player")
    if not myLevel or myLevel < 1 then return true end
    local level = entry.level
    if not level or level == -1 then
        if not entry.levelMin then return true end
        return myLevel >= entry.levelMin - Wanted.LEVEL_BELOW
    end
    return myLevel >= level - Wanted.LEVEL_BELOW and myLevel <= level + Wanted.LEVEL_ABOVE
end

-- Testing override of the WANTED threshold (/hh debug wanted <n|off>); nil = real rule
function Wanted.TestThreshold()
    local n = ns.db and tonumber(ns.db.settings.testWantedKills)
    if n and n >= 1 and n <= 10 then return n end
    return nil
end

local function LastKillAt(entry)
    return entry.lastKill and entry.lastKill.t or 0
end

-- The higher of two known levels; a skull (-1) or unknown level gives way to a known one
local function HigherLevel(a, b)
    if not a or a < 1 then return b or a end
    if not b or b < 1 then return a end
    return math.max(a, b)
end

local function Newest(a, b)
    if a and b then return math.max(a, b) end
    return a or b
end

-- HH-082: the website's WANTED entries (Sync/SiteData.lua) next to ours. Theirs count
-- while their time runs, unless a catch we know of came after their last kill; when we
-- both have the outlaw WANTED, the one with the newer kill wins.
-- entries: id -> entry (changed in place); site: id -> entry; catches: id -> { t... }
function Wanted.MergeSite(entries, site, catches, now, yield)
    local step = Pacer(yield)
    for id, theirs in pairs(site or {}) do
        step()
        local caughtAfter = false
        for _, t in ipairs(catches[id] or {}) do
            if t > LastKillAt(theirs) then caughtAfter = true end
        end
        local ours = entries[id]
        if theirs.wantedUntil > now and not caughtAfter then
            if not ours or not ours.wanted or LastKillAt(theirs) > LastKillAt(ours) then
                local merged = {}
                for k, v in pairs(theirs) do merged[k] = v end
                if ours then
                    merged.guid = ours.guid
                    merged.killCount = math.max(merged.killCount or 0, ours.killCount or 0)
                    merged.cowardKills = math.max(merged.cowardKills or 0, ours.cowardKills or 0)
                    merged.lastCowardKill = Newest(merged.lastCowardKill, ours.lastCowardKill)
                    merged.bullyRecountAt = ours.bullyRecountAt
                end
                entries[id] = merged
            end
        end
    end
    return entries
end

-- The website's Hall of Shame bullies next to ours (author, 2026-09-28): a player we
-- know gets the bully badge and the higher bully count; one we never saw is added, not
-- WANTED. Their alerts and the +3 bounty then work as for our own bullies.
-- HH-160: one whose newest bully kill is older than BULLY_WINDOW is no Bully and left out.
-- entries: id -> entry (changed in place); site: id -> entry (Sync/SiteData.lua)
function Wanted.MergeBullies(entries, site, now, yield)
    now = now or ns.Utils.ServerTime()
    local Engine = ns.RulesEngine
    local step = Pacer(yield)
    for id, theirs in pairs(site or {}) do
        step()
        local ours = entries[id]
        local counts = theirs.lastCowardKill == nil or Engine.BullyKillCounts(theirs.lastCowardKill, now)
        if counts and ours then
            -- A copy: a merged website or test entry shares its badges table with the source
            local badges = {}
            for k, v in pairs(ours.badges or {}) do badges[k] = v end
            badges.coward = true
            ours.badges = badges
            ours.cowardKills = math.max(ours.cowardKills or 0, theirs.cowardKills or 0)
            ours.lastCowardKill = Newest(ours.lastCowardKill, theirs.lastCowardKill)
            ours.level = HigherLevel(ours.level, theirs.level)
        elseif counts then
            local copy = {}
            for k, v in pairs(theirs) do copy[k] = v end
            copy.badges = { coward = true }
            entries[id] = copy
        end
    end
    return entries
end

-- HH-160: the website's WANTED entries keep the badges it sent; one whose newest bully
-- kill fell out of BULLY_WINDOW since the download is no Bully any more.
-- entries: id -> entry (changed in place)
function Wanted.EndBullies(entries, now, yield)
    local step = Pacer(yield)
    for _, entry in pairs(entries) do
        step()
        if entry.badges and entry.badges.coward and not ns.RulesEngine.IsBully(entry, now) then
            local badges = {}
            for k, v in pairs(entry.badges) do badges[k] = v end
            badges.coward = nil
            entry.badges = badges
            entry.cowardKills = 0
        end
    end
    return entries
end

-- HH-118: the targets of the website's players' bounties that we never saw, added as
-- plain entries (not WANTED), so their bounty shows on the WANTED tab and the poster.
-- entries: id -> entry (changed in place); site: id -> entry (Sync/SiteData.lua)
function Wanted.MergeBountyTargets(entries, site, yield)
    local step = Pacer(yield)
    for id, theirs in pairs(site or {}) do
        step()
        if not entries[id] then
            local copy = {}
            for k, v in pairs(theirs) do copy[k] = v end
            copy.badges = {}
            entries[id] = copy
        end
    end
    return entries
end

-- HH-167: the enemies a report names (killer and assists), as id -> true
local function EnemyIdsOf(report)
    local EnemyId = ns.RulesEngine.EnemyId
    local ids = {}
    local id = EnemyId(report.killer)
    if id then ids[id] = true end
    for _, assist in ipairs(report.assists or {}) do
        id = EnemyId(assist)
        if id then ids[id] = true end
    end
    return ids
end

-- HH-167: files a report under the enemies it names now, out of those it named before
-- (a GUID-only enemy completed to a key). Returns both id sets
local function Index(report)
    local before = idsByReport[report] or {}
    local now = EnemyIdsOf(report)
    for id in pairs(before) do
        if not now[id] and reportsByEnemy[id] then reportsByEnemy[id][report] = nil end
    end
    for id in pairs(now) do
        reportsByEnemy[id] = reportsByEnemy[id] or setmetatable({}, WEAK_KEYS)
        reportsByEnemy[id][report] = true
    end
    idsByReport[report] = now
    return before, now
end

-- A relayed report counts only once a second source has it (HH-121); a pruned one never
local function Counts(report)
    return ns.Reports:Get(report.id) == report and ns.Relay.Counts(report)
end

-- The merges after the engine, the same for a full recount and for some enemies:
-- `filter` keeps the website's lists to those enemies (nil: all of them). The website's
-- lists other HeadHunters shared in game merge after our own download (HH-141,
-- Sync/SharedSite.lua)
local function Assemble(result, catches, now, filter, yield)
    filter = filter or function(list) return list end
    Wanted.MergeSite(result, filter(ns.SiteData:Wanted()), catches, now, yield)
    -- Test entries from /hh dev (Core/Dev.lua), this client only
    Wanted.MergeSite(result, filter(ns.Dev.TestEntries("wanted")), catches, now)
    Wanted.MergeBullies(result, filter(ns.SiteData:Bullies()), now, yield)
    Wanted.MergeSite(result, filter(ns.SharedSite:Wanted()), catches, now, yield)
    Wanted.MergeBullies(result, filter(ns.SharedSite:Bullies()), now, yield)
    Wanted.MergeBullies(result, filter(ns.Dev.TestEntries("shame")), now)
    Wanted.EndBullies(result, now, yield)
    Wanted.MergeBountyTargets(result, filter(ns.SiteData:BountyTargets()), yield)
    Wanted.MergeBountyTargets(result, filter(ns.SharedSite:BountyTargets()), yield)
    Wanted.FromSightings(result, function(key) return ns.EnemyCache:ByKey(key) end, yield)
    return result
end

local function EngineOptions(catches, only)
    return { serialWindow = SerialWindow(), wantedKills = Wanted.TestThreshold(), catches = catches, only = only }
end

-- Synchronous recompute (tests, and the coroutine body). Also files every report anew
-- in the index the partial recounts use.
function Wanted:ComputeNow(yield)
    local reports = {}
    reportsByEnemy = {}
    for _, report in ns.Reports:All() do
        Index(report)
        if Counts(report) then reports[#reports + 1] = report end
    end
    local now = ns.Utils.ServerTime()
    local catches = ns.Justice:CatchesByOutlaw()
    local result = ns.RulesEngine.Compute(reports, now, EngineOptions(catches), yield)
    Assemble(result, catches, now, nil, yield)
    Publish(result, yield)
    return result
end

-- HH-167: recounts only these enemies (id -> true) from their own reports
function Wanted:ComputeSome(ids)
    local reports, taken = {}, {}
    for id in pairs(ids) do
        for report in pairs(reportsByEnemy[id] or {}) do
            if not taken[report] and Counts(report) then
                taken[report] = true
                reports[#reports + 1] = report
            end
        end
    end
    local now = ns.Utils.ServerTime()
    local catches = ns.Justice:CatchesByOutlaw()
    local result = ns.RulesEngine.Compute(reports, now, EngineOptions(catches, ids))
    Assemble(result, catches, now, function(list)
        local some = {}
        for id in pairs(ids) do some[id] = list and list[id] end
        return some
    end)
    PublishSome(ids, result)
    return result
end

-- One sighting onto one entry. A known level only ever raises theirs, as levels never
-- go down. A skull seen after their last kill stands for at least our level + 10 then
-- (levelMin), so a level from an old report cannot count them as 10+ below us
-- (Rules/Marks.lua HuntingDown); a later known level clears it.
local function TakeSighting(entry, seen)
    entry.race = seen.race or entry.race
    entry.class = seen.class or entry.class
    entry.sex = seen.sex or entry.sex
    if seen.level == -1 then
        if not entry.level or (seen.lastSeen or 0) >= LastKillAt(entry) then
            entry.level, entry.levelMin = -1, seen.levelMin
        end
    elseif seen.level then
        local level = HigherLevel(entry.level, seen.level)
        if level ~= entry.level then entry.level, entry.levelMin = level, nil end
    end
end

-- What we saw on the player themselves beats what death reports say (author,
-- 2026-10-04: another player's report made a level 30 female hunter "level 20, male"):
-- race, class and sex from our sighting, and the higher level.
-- sighting: key -> the enemy cache record, or nil
function Wanted.FromSightings(entries, sighting, yield)
    local step = Pacer(yield)
    for _, entry in pairs(entries) do
        step()
        local seen = entry.key and sighting(entry.key)
        if type(seen) == "table" then TakeSighting(entry, seen) end
    end
    return entries
end

-- A player on our lists seen on a unit takes that level at once, not at the next
-- recount: the bounty for bringing them down is judged on it (a bully stored at the
-- level of an old kill read as 10+ below a 60 who killed them at 59). The simulator's
-- made-up enemies leave real entries alone.
function Wanted:OnEnemySeen(record, source)
    if source == "sim" then return end
    local entry = self:ForRecord(record)
    if entry then TakeSighting(entry, record) end
end

-- Spread one recompute over frames
local function RunBudgeted()
    local co = coroutine.create(function() Wanted:ComputeNow(coroutine.yield) end)
    local function Step()
        local started = debugprofilestop()
        while coroutine.status(co) ~= "dead" do
            local ok, err = coroutine.resume(co)
            if not ok then
                ns:Error(err)
                break
            end
            if debugprofilestop() - started > Wanted.BUDGET_MS then break end
        end
        if coroutine.status(co) ~= "dead" then
            C_Timer.After(0, Step)
            return
        end
        computing = false
        Wanted:Schedule()
    end
    Step()
end

-- After DEBOUNCE: one full recount when asked for or when too many enemies wait, else only
-- the waiting enemies. A full recount covers what waited before it started.
local function Run()
    scheduled = false
    if computing then return end
    if fullPending or pendingCount > Wanted.PARTIAL_MAX then
        fullPending = false
        pendingIds, pendingCount = {}, 0
        computing = true
        RunBudgeted()
    elseif pendingCount > 0 then
        local ids = pendingIds
        pendingIds, pendingCount = {}, 0
        Wanted:ComputeSome(ids)
    end
end

function Wanted:Schedule()
    if computing or scheduled or not (fullPending or pendingCount > 0) then return end
    scheduled = true
    C_Timer.After(self.DEBOUNCE, Run)
end

-- A full recount: everything may have changed
function Wanted:RequestRecompute()
    fullPending = true
    self:Schedule()
end

-- HH-167: a recount of these enemies only (id -> true)
function Wanted:RequestSome(ids)
    for id in pairs(ids) do
        if not pendingIds[id] then
            pendingIds[id] = true
            pendingCount = pendingCount + 1
        end
    end
    self:Schedule()
end

-- HH-167: a report added or updated: the enemies it names now and named before
function Wanted:OnReport(report)
    local before, now = Index(report)
    self:RequestSome(before)
    self:RequestSome(now)
end

-- HH-167: a full recount is under way (the old list and the new one both live until it ends)
function Wanted:IsComputing()
    return computing
end

-- Timers run out without any new report: re-check against the clock. HH-160: also once
-- a bully kill falls out of BULLY_WINDOW (a Bully count drops or the mark ends).
function Wanted:CheckExpiry()
    local now = ns.Utils.ServerTime()
    for _, entry in pairs(entries) do
        if (entry.wanted and entry.wantedUntil and now > entry.wantedUntil)
                or (entry.bullyRecountAt and now > entry.bullyRecountAt)
                or (entry.badges and entry.badges.coward and not ns.RulesEngine.IsBully(entry, now)) then
            self:RequestRecompute()
            return
        end
    end
end

local function ExpiryTicker()
    C_Timer.After(Wanted.EXPIRY_CHECK, function()
        Wanted:CheckExpiry()
        ExpiryTicker()
    end)
end

-------------------------------------------------
-- Wiring
-------------------------------------------------

ns.Events:Register("HH_INITIALIZED", function()
    local request = function() Wanted:RequestRecompute() end
    local onReport = function(_, report) Wanted:OnReport(report) end
    ns.Events:Register("HH_REPORT_ADDED", onReport, OWNER)
    ns.Events:Register("HH_REPORT_UPDATED", onReport, OWNER)
    ns.Events:Register("HH_ENEMY_SEEN", function(_, record, source) Wanted:OnEnemySeen(record, source) end, OWNER)
    local onCatch = function(_, record)
        if record and record.outlaw then Wanted:RequestSome({ [record.outlaw] = true }) else request() end
    end
    ns.Events:Register("HH_JUSTICE_ADDED", onCatch, OWNER)
    ns.Events:Register("HH_JUSTICE_UPDATED", onCatch, OWNER)
    ns.Events:Register("HH_SETTING_CHANGED", function(_, path)
        if path == "serialKillerWindowMin" or path == "testWantedKills" then request() end
    end, OWNER)
    Wanted:RequestRecompute() -- reports restored from SavedVariables
    ExpiryTicker()
end, OWNER)

-------------------------------------------------
-- Display helpers and commands
-------------------------------------------------

local BADGE_ORDER = { "coward", "gang", "duo", "serialkiller", "gunslinger", "giantslayer" }

function Wanted.RankName(rank)
    return rank and L["RANK_" .. rank:upper()] or L.RANK_NONE
end

function Wanted.BadgeNames(entry)
    local names = {}
    for _, badge in ipairs(BADGE_ORDER) do
        if entry.badges[badge] then names[#names + 1] = L["BADGE_" .. badge:upper()] end
    end
    return table.concat(names, ", ")
end

function Wanted.TimeLeft(entry, now)
    local left = (entry.wantedUntil or 0) - (now or ns.Utils.ServerTime())
    if left <= 0 then return "0m" end
    local hours = math.floor(left / 3600)
    local minutes = math.floor((left % 3600) / 60)
    if hours >= 24 then return string.format("%dd %dh", math.floor(hours / 24), hours % 24) end
    if hours > 0 then return string.format("%dh %dm", hours, minutes) end
    return string.format("%dm", minutes)
end

local function DisplayName(entry)
    if entry.key then return ns.Utils.DisplayName(entry.key) end
    return entry.name
end

ns.SlashCommands:Register("wanted", function()
    local list = Wanted:List()
    ns:Print(string.format(L.WANTED_HEADER, #list))
    local test = Wanted.TestThreshold()
    if test then ns:Print(string.format(L.WANTED_TEST_THRESHOLD, test)) end
    for i = 1, math.min(15, #list) do
        local e = list[i]
        local badges = Wanted.BadgeNames(e)
        local lastKill = e.lastKill and ns.Utils.Ago(ns.Utils.ServerTime() - e.lastKill.t) or "-"
        print(string.format(L.WANTED_LINE, Wanted.RankName(e.rank), DisplayName(e), math.floor(e.kills), lastKill,
            badges ~= "" and ("  · " .. badges) or ""))
    end
end, L.HELP_WANTED)

ns.SlashCommands:Register("outlaw", function(args)
    local query = table.concat(args, " ")
    if query == "" then
        ns:Print(L.OUTLAW_USAGE)
        return
    end
    local key = ns.Utils.PlayerKey(query)
    local entry = Wanted:ByKey(key)
    if not entry then
        -- Given-name-only entries: match by name
        for _, e in pairs(entries) do
            if (e.name or ""):lower() == query:lower() then entry = e break end
        end
    end
    if not entry then
        ns:Print(string.format(L.OUTLAW_UNKNOWN, query))
        return
    end
    ns:Print(string.format(L.OUTLAW_LINE1, DisplayName(entry), entry.wanted and Wanted.RankName(entry.rank) or L.NOT_WANTED,
        entry.wanted and Wanted.TimeLeft(entry) or "-"))
    ns:Print(string.format(L.OUTLAW_LINE2, entry.killCount, entry.exactKills, entry.guessedKills,
        entry.peakRank and Wanted.RankName(entry.peakRank) or "-", Wanted.BadgeNames(entry)))
    if entry.lastKill then
        ns:Print(string.format(L.OUTLAW_LINE3, date("%m-%d %H:%M", entry.lastKill.t),
            ns.Utils.DisplayName(entry.lastKill.victim) or "?", ns.Utils.MapName(entry.lastKill.mapID) or "?"))
    end
end, L.HELP_OUTLAW)

-- /hh sim spree "<name>" <kills> [secondsApart] [killerLevel] [victimLevel]
-- Distinct fake victims, stored as simulated reports (never broadcast).
ns.SlashCommands:Register("spree", function(args)
    local U = ns.Utils
    local key = U.PlayerKey(args[1])
    local count = tonumber(args[2])
    if not key or not count or count < 1 or count > 60 then
        ns:Print(L.SPREE_USAGE)
        return
    end
    local gap = tonumber(args[3]) or 120
    local killerLevel = tonumber(args[4]) or 60
    local victimLevel = tonumber(args[5]) or 40
    local now = U.ServerTime()
    local realm = ns.Features.RealmlessNames and "" or ("-" .. (U.PlayerRealm() or "Realm"))
    for i = 1, count do
        local victim = ns.Features.RealmlessNames and ("Victim Number" .. i) or ("Victim" .. i .. realm)
        local t = now - (count - i) * gap
        ns.Reports:Add({
            -- The killer is part of the id: two sprees at the same moment share victim names
            id = victim .. ":" .. t .. ":spree:" .. key,
            t = t,
            victim = { key = U.PlayerKey(victim), level = victimLevel },
            killer = { key = key, name = key, level = killerLevel, class = "ROGUE", race = "Orc" },
            assists = {},
            mapID = U.PlayerMapID(),
            confidence = "sim",
        }, "sim")
    end
    ns:Print(string.format(L.SPREE_DONE, count, U.DisplayName(key)))
end, L.HELP_SPREE)

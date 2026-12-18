-- HH-082: data from the website, written by the desktop sync app into the separate
-- addon HeadHunter_Data (Data.lua sets HeadHunter_SiteData; listed as OptionalDeps, so
-- it loads before us). The game loads it as addon code, so it also works on WoW
-- Forever, where saved variables are not loaded back.
--
-- The file keeps the website's names (the /api/v1/sync/download answer):
--   worlds["era|eu|Firemaw"] / ["forever|us|pvp"] = { generated_at, wanted = {...},
--     duels = { alliance = {...}, horde = {...} }, deadbeats = {...}, bullies = {...} (HH-160:
--       each with last_coward_kill_at, the newest bully kill, Unix seconds),
--     tournaments = {...} (WEB-080: the Tournaments tab and the organizer stars read them),
--     busted = { { name, realm, caught_at, map_id, hunter, killer_name, glasses } } (the catches),
--     punished = { { name, realm, caught_at, kind, map_id, hunter, killer_name, glasses } } (bullies
--       and Deadbeats brought down while not WANTED, author 2026-10-20),
--     barflies = { { name, realm, glasses, last_glass_at, title, position } } (the most glasses raised),
--     bounties = { { t, owner, target, reason, gold, until } } (HH-118: the running players' bounties),
--     buckles = { { name, realm, buckle, buckle_name, quality } } (HH-161: the buckles players wear and still own) }
--   forever_servers = { ["4620"] = "pve", ... }: WoW Forever server numbers and their realm type
--   characters = { { world, name, deaths, duels, catches, bounty = { total, events },
--     buckles = { { uid, buckle, name, quality, source, found_at, event_at, map_id, quiet, other, tournament } },
--     worn_buckle } } (HH-161: the character's buckle finds, newest first)
-- This module picks our world, maps names to the addon's (player keys, "ROGUE",
-- "Scourge", "mostwanted") and:
--   * gives Wanted and HighNoon the website's lists to merge with what we saw
--     (Rules/Wanted.lua MergeSite, Rules/HighNoon.lua Merge)
--   * restores our own deaths, duels, catches and bounty events at login, marked
--     origin "website" so the sync app never uploads them again
--   * tells us at login when we are on the website's WANTED list ourselves: the other
--     faction's reports never reach our addon, so this is the only way to learn it
--
--   SiteData:Wanted() -> id -> WANTED entry     SiteData:Duelists() -> key -> player
--   SiteData:Bullies() -> id -> Hall of Shame entry (Rules/Wanted.lua MergeBullies)
--   SiteData:Posters() -> id -> players' bounty   SiteData:BountyTargets() -> id -> entry
--   SiteData:GeneratedAt()                      nil when there is no data for our world

local addonName, ns = ...

local SiteData = ns:RegisterModule("SiteData", {})

local OWNER = "SiteData"

SiteData.FORMAT_VERSION = 1
SiteData.ORIGIN = "website"

local RACES = {
    human = "Human", dwarf = "Dwarf", night_elf = "NightElf", gnome = "Gnome", draenei = "Draenei",
    orc = "Orc", undead = "Scourge", tauren = "Tauren", troll = "Troll", blood_elf = "BloodElf",
    skyborne = "Skyborne",
}
local FACTIONS = { alliance = "Alliance", horde = "Horde" }

local world, worldKey, wanted, duelists, deadbeats, bullies, tournaments, busted, glasses, posters, bountyTargets, punished, gangs
ns.Memory:Track("website lists (read for HeadHunter)", function()
    return { wanted, duelists, deadbeats, bullies, tournaments, busted, glasses, posters, bountyTargets, punished, gangs }
end)
local wornBuckles, buckleFinds, wornByOwner

-------------------------------------------------
-- Names
-------------------------------------------------

local function Number(value)
    return type(value) == "number" and value or nil
end

local function Text(value)
    return type(value) == "string" and value ~= "" and value or nil
end

function SiteData.Class(class)
    return Text(class) and class:upper() or nil
end

function SiteData.Race(race)
    return Text(race) and RACES[race] or nil
end

function SiteData.Faction(faction)
    return Text(faction) and FACTIONS[faction] or nil
end

-- "most_wanted" -> "mostwanted", "serial_killer" -> "serialkiller"
function SiteData.Token(value)
    return Text(value) and (value:gsub("_", "")) or nil
end

-- { name, realm } -> the addon's player key
function SiteData.Key(person)
    if type(person) ~= "table" then return nil end
    return ns.Utils.PlayerKey(Text(person.name), Text(person.realm))
end

-------------------------------------------------
-- Our world
-------------------------------------------------

local function Split(key)
    return key:match("^([^|]+)|([^|]+)|(.+)$")
end

local function Data()
    local data = _G.HeadHunter_SiteData
    if type(data) ~= "table" or data.format_version ~= SiteData.FORMAT_VERSION then return nil end
    return data
end

-- WoW Forever (author, 2026-09-29): every realm has the same name, so the website lists
-- server numbers with their realm type ("4620" = "pve"). A server's realm type, or nil
-- when the file has no list or does not know that server yet
function SiteData.ServerRealmType(server, data)
    data = data or Data()
    local servers = type(data) == "table" and data.forever_servers
    if type(servers) ~= "table" or not server then return nil end
    return Text(servers[tostring(server)]) or Text(servers[tonumber(server) or server])
end

-- HH-177: our realm type on Forever: our ruleset (Database:Ruleset: the game rules, else
-- what the home kept), which wins over a website list that voted our server wrong, else
-- our server's on the website's list, else nil (no website world)
function SiteData.OurRealmType(data)
    if not ns.Features.RealmlessNames then return nil end
    return ns.Database:Ruleset() or SiteData.ServerRealmType(ns.Utils.PlayerServer(), data)
end

-- Ours: same client and region (when known) and, on Era, the same realm; on Forever our
-- realm type (HH-177: none while it is unknown)
local function IsOurWorld(key, realmType)
    if type(key) ~= "string" then return false end
    local client, region, place = Split(key)
    if client ~= ns.Expansion.ClientKey then return false end
    local myRegion = (ns.db and ns.db.meta.region) or ns.Utils.Region()
    if myRegion and region ~= myRegion then return false end
    if ns.Features.RealmlessNames then return realmType ~= nil and place == realmType end
    local realm = ns.Utils.PlayerRealm()
    return realm ~= nil and place:gsub("%s", ""):lower() == realm:gsub("%s", ""):lower()
end

-- Our world and its key, the first matching one by key so the choice does not depend on
-- table order; nil when none is ours
local function FindWorld(data)
    if type(data.worlds) ~= "table" then return nil end
    local realmType = SiteData.OurRealmType(data)
    if ns.Features.RealmlessNames and not realmType then
        ns:Debug("Website data: the realm type of our Forever server", tostring(ns.Utils.PlayerServer()), "is not known")
    end
    local keys = {}
    for key in pairs(data.worlds) do
        if IsOurWorld(key, realmType) and type(data.worlds[key]) == "table" then keys[#keys + 1] = key end
    end
    table.sort(keys)
    return keys[1] and data.worlds[keys[1]], keys[1]
end

-- Our characters in the download's list for our world: { { entry, key } }; on Era the
-- key carries the world's realm
local function OurCharacters(data)
    local list = {}
    if not (data and type(data.characters) == "table") then return list end
    local realmType = SiteData.OurRealmType(data)
    for _, c in ipairs(data.characters) do
        if type(c) == "table" and IsOurWorld(c.world, realmType) then
            local _, _, place = Split(c.world)
            local key = ns.Utils.PlayerKey(Text(c.name), not ns.Features.RealmlessNames and place or nil)
            if key then list[#list + 1] = { entry = c, key = key } end
        end
    end
    return list
end

-- One of our characters in the download, or nil
local function OurCharacter(data, me)
    if not me then return nil end
    for _, c in ipairs(OurCharacters(data)) do
        if ns.Utils.SameCharacter(c.key, me) then return c end
    end
    return nil
end

-------------------------------------------------
-- Lists
-------------------------------------------------

function SiteData.WantedEntry(w)
    local key = SiteData.Key(w)
    local rank = SiteData.Token(w.rank)
    local wantedUntil = Number(w.wanted_until)
    if not key or not rank or not ns.RulesEngine.RANK_ORDER[rank] or not wantedUntil then return nil end
    local badges = {}
    for _, badge in ipairs(type(w.badges) == "table" and w.badges or {}) do
        if Text(badge) then badges[SiteData.Token(badge)] = true end
    end
    local kills = Number(w.kills) or 0
    local lastKillAt = Number(w.last_kill_at)
    local race = SiteData.Race(w.race)
    return {
        id = key, key = key, name = key,
        level = Number(w.level), class = SiteData.Class(w.class), race = race, sex = Number(w.sex),
        faction = SiteData.Faction(w.faction) or ns.Utils.RaceFaction(race),
        wanted = true, rank = rank, peakRank = rank, kills = kills,
        wantedSince = Number(w.wanted_since), wantedUntil = wantedUntil,
        timesWanted = Number(w.times_wanted) or 1, timesCaught = Number(w.times_caught) or 0,
        killCount = Number(w.kill_count) or math.floor(kills), cowardKills = Number(w.coward_kills) or 0,
        lastCowardKill = Number(w.last_coward_kill_at),
        badges = badges,
        lastKill = lastKillAt and { t = lastKillAt, mapID = Number(w.last_map_id) } or nil,
        source = SiteData.ORIGIN,
    }
end

-- A Hall of Shame bully from the website: an entry that is not WANTED, with the bully badge.
-- HH-160: last_coward_kill_at ends the mark BULLY_WINDOW later (Wanted.MergeBullies); an older
-- download without it keeps the bully as listed.
function SiteData.BullyEntry(b)
    local key = SiteData.Key(b)
    local cowardKills = Number(b.coward_kills)
    if not key or not cowardKills or cowardKills < 1 then return nil end
    local lastKillAt = Number(b.last_kill_at)
    return {
        id = key, key = key, name = key,
        level = Number(b.level), class = SiteData.Class(b.class), race = SiteData.Race(b.race), sex = Number(b.sex),
        wanted = false, kills = 0, timesWanted = 0, timesCaught = 0,
        killCount = Number(b.kill_count) or cowardKills, cowardKills = cowardKills,
        lastCowardKill = Number(b.last_coward_kill_at),
        badges = { coward = true },
        lastKill = lastKillAt and { t = lastKillAt } or nil,
        source = SiteData.ORIGIN,
    }
end

-- A duelist from the website: wins, losses and duels are the counted record (HH-159),
-- all_wins and all_losses every duel; an older download without them has only the first
function SiteData.Duelist(d, faction)
    local key = SiteData.Key(d)
    local wins, losses = Number(d.wins), Number(d.losses)
    if not key or not wins or not losses then return nil end
    return {
        key = key, faction = faction,
        class = SiteData.Class(d.class), race = SiteData.Race(d.race), sex = Number(d.sex),
        wins = wins, losses = losses, duels = Number(d.duels) or (wins + losses),
        allWins = Number(d.all_wins) or wins, allLosses = Number(d.all_losses) or losses,
        lastT = Number(d.last_duel_at),
        source = SiteData.ORIGIN,
    }
end

-- A tournament from the website (WEB-080): tournaments are made and joined only there
-- (Tournament/Tournaments.lua lists them, Tournament/Organizers.lua marks their hosts)
-- { id, name, venue, teamSize, bestOf, finalBestOf, thirdPlace, bracketSeed, faction,
--   minLevel, maxLevel, places, entrants (count), drawn (entrant ids), people, results,
--   joined (keys of every signed-up character),
--   url, startsAt, days, locksAt, signupsClosed, finished, ended, host = key,
--   hostInfo = { class, race, sex, faction }, organizers = { key ... } }
function SiteData.Tournament(t)
    local id, startsAt = Text(t.id), Number(t.starts_at)
    if not id or not startsAt then return nil end
    local organizers = {}
    for _, person in ipairs(type(t.organizers) == "table" and t.organizers or {}) do
        local key = SiteData.Key(person)
        if key then organizers[#organizers + 1] = key end
    end
    -- Every day's start, day 1 first: a tournament may run over several days (author, 2026-09-30)
    local days = { startsAt }
    for _, day in ipairs(type(t.days) == "table" and t.days or {}) do
        if Number(day) and Number(day) > days[#days] then days[#days + 1] = Number(day) end
    end
    local teamSize = tonumber((Text(t.format) or "1v1"):match("^(%d)v")) or 1
    local places = Number(t.places)
    -- Who is drawn, as the website draws them (TournamentBracketService::entrants): the
    -- players with a place, or the full teams among those with a place, in sign-up
    -- order (author, 2026-10-01). people: entrant id -> { name, key, class, team }
    local drawn, people = {}, {}
    local teams = type(t.teams) == "table" and #t.teams > 0
    for i, e in ipairs(teams and t.teams or (type(t.players) == "table" and t.players or {})) do
        local entrant = type(e) == "table" and Text(e.entrant)
        if entrant and (not places or i <= places) then
            if teams then
                if type(e.members) == "table" and #e.members >= teamSize then drawn[#drawn + 1] = entrant end
                people[entrant] = { name = Text(e.name) or entrant, team = true, faction = SiteData.Faction(e.faction) }
            else
                drawn[#drawn + 1] = entrant
                people[entrant] = { name = Text(e.name) or entrant, key = SiteData.Key(e), class = SiteData.Class(e.class),
                    race = SiteData.Race(e.race), sex = Number(e.sex), faction = SiteData.Faction(e.faction) }
            end
        end
    end
    local results = {}
    for _, r in ipairs(type(t.results) == "table" and t.results or {}) do
        if type(r) == "table" and Number(r.round) and Number(r.match) and Text(r.a) and Text(r.b) then
            results[#results + 1] = { round = r.round, match = r.match, a = r.a, b = r.b,
                winsA = Number(r.wins_a) or 0, winsB = Number(r.wins_b) or 0,
                forfeit = (r.forfeit == "a" or r.forfeit == "b") and r.forfeit or nil }
        end
    end
    -- Every signed-up character, with or without a place: the event view says Event link
    -- instead of Join event for them
    local joined = {}
    for _, e in ipairs(type(t.players) == "table" and t.players or {}) do
        joined[#joined + 1] = type(e) == "table" and SiteData.Key(e) or nil
    end
    for _, team in ipairs(type(t.teams) == "table" and t.teams or {}) do
        for _, member in ipairs(type(team) == "table" and type(team.members) == "table" and team.members or {}) do
            joined[#joined + 1] = type(member) == "table" and SiteData.Key(member) or nil
        end
    end
    -- Players, or teams in team formats
    local entrants = type(t.teams) == "table" and #t.teams > 0 and #t.teams
        or type(t.players) == "table" and #t.players or 0
    return {
        id = id, name = Text(t.name) or "?", venue = Text(t.venue) or "gurubashi",
        teamSize = teamSize,
        bestOf = Number(t.best_of) or 1, finalBestOf = Number(t.final_best_of),
        thirdPlace = t.third_place_match == true, bracketSeed = Number(t.bracket_seed) or 1,
        faction = Text(t.faction) and FACTIONS[t.faction] or nil,
        minLevel = Number(t.min_level), maxLevel = Number(t.max_level),
        places = places, entrants = entrants, drawn = drawn, people = people, results = results,
        joined = joined, url = Text(t.url),
        startsAt = startsAt, days = days, locksAt = Number(t.locks_at) or startsAt - 3600,
        signupsClosed = t.signups_closed == true,
        finished = t.finished == true, ended = t.ended == true,
        host = SiteData.Key(t.host), organizers = organizers,
        hostInfo = type(t.host) == "table" and { class = SiteData.Class(t.host.class), race = SiteData.Race(t.host.race),
            sex = Number(t.host.sex), faction = SiteData.Faction(t.host.faction) } or {},
    }
end

function SiteData:Load()
    ns.Bounties:ResetActive()
    world, wanted, duelists, deadbeats, bullies, tournaments, busted, glasses = nil, nil, nil, nil, nil, nil, nil, nil
    posters, bountyTargets, punished, gangs, wornBuckles = nil, nil, nil, nil, nil
    buckleFinds, wornByOwner, worldKey = nil, nil, nil
    local data = Data()
    if data then world, worldKey = FindWorld(data) end
    if not world then return false end
    wanted = {}
    for _, w in ipairs(type(world.wanted) == "table" and world.wanted or {}) do
        local entry = type(w) == "table" and SiteData.WantedEntry(w)
        if entry then wanted[entry.id] = entry end
    end
    duelists = {}
    for token, faction in pairs(FACTIONS) do
        local list = type(world.duels) == "table" and world.duels[token]
        for _, d in ipairs(type(list) == "table" and list or {}) do
            local player = type(d) == "table" and SiteData.Duelist(d, faction)
            if player then duelists[player.key] = player end
        end
    end
    -- HH-118: both factions' Deadbeats (Classic Era's addon messages do not cross factions)
    deadbeats = {}
    for _, d in ipairs(type(world.deadbeats) == "table" and world.deadbeats or {}) do
        local key = type(d) == "table" and SiteData.Key(d)
        local untilT = key and Number(d.blocked_until)
        if untilT then deadbeats[ns.Utils.CompactName(key)] = { key = key, unpaid = Number(d.unpaid) or 2, blockedUntil = untilT } end
    end
    -- Both factions' bullies with a kill in the last BULLY_WINDOW (author, 2026-09-28)
    bullies = {}
    for _, b in ipairs(type(world.bullies) == "table" and world.bullies or {}) do
        local entry = type(b) == "table" and SiteData.BullyEntry(b)
        if entry then bullies[entry.id] = entry end
    end
    -- WEB-080: the world's open tournaments
    tournaments = {}
    for _, t in ipairs(type(world.tournaments) == "table" and world.tournaments or {}) do
        local tournament = type(t) == "table" and SiteData.Tournament(t)
        if tournament then tournaments[#tournaments + 1] = tournament end
    end
    -- The world's catches, with who busted them and the glasses raised (UI Busted list)
    busted, glasses = {}, {}
    for _, b in ipairs(type(world.busted) == "table" and world.busted or {}) do
        local catch = type(b) == "table" and SiteData.Busted(b)
        if catch then
            busted[#busted + 1] = catch
            glasses[catch.outlaw .. ":" .. catch.t] = catch.glasses
        end
    end
    -- The world's punishments, the same way (UI Punished list)
    punished = {}
    for _, b in ipairs(type(world.punished) == "table" and world.punished or {}) do
        local record = type(b) == "table" and SiteData.Punished(b)
        if record then
            punished[#punished + 1] = record
            glasses[record.outlaw .. ":" .. record.t] = record.glasses
        end
    end
    wornBuckles = {}
    for _, b in ipairs(type(world.buckles) == "table" and world.buckles or {}) do
        local key = type(b) == "table" and SiteData.Key(b)
        local buckle = key and Text(b.buckle)
        if buckle then wornBuckles[ns.Utils.CompactName(key)] = { buckle = buckle, name = Text(b.buckle_name), quality = Text(b.quality) } end
    end
    buckleFinds, wornByOwner = SiteData.ReadBuckles(data)
    gangs = {}
    for _, g in ipairs(type(world.gangs) == "table" and world.gangs or {}) do
        local gang = type(g) == "table" and SiteData.Gang(g)
        if gang then gangs[#gangs + 1] = gang end
    end
    -- HH-118: the running players' bounties, also those we never heard in game
    posters, bountyTargets = {}, {}
    for _, b in ipairs(type(world.bounties) == "table" and world.bounties or {}) do
        local poster = type(b) == "table" and SiteData.Poster(b)
        if poster then
            posters[poster.id] = poster
            bountyTargets[poster.target] = bountyTargets[poster.target] or SiteData.BountyTarget(b.target)
        end
    end
    return true
end

-- A players' bounty from the website as the addon keeps one (Sync/Bounties.lua), or nil
function SiteData.Poster(b)
    local owner, target = SiteData.Key(b.owner), SiteData.Key(b.target)
    local t, untilT, gold, reason = Number(b.t), Number(b["until"]), Number(b.gold), Number(b.reason)
    if not owner or not target or not t or not untilT or not gold or gold <= 0 then return nil end
    if not reason or not ns.Bounties.REASONS[reason] then return nil end
    return { id = owner .. ":" .. t, owner = owner, target = target, reason = reason, gold = gold,
        ["until"] = untilT, t = t, origin = SiteData.ORIGIN }
end

-- A bounty's target we may never have seen: a plain entry, not WANTED; class and race
-- as the addon keeps them (also for Sync/SharedSite.lua, HH-158). killCount: the kills the
-- website knows (HH-176), else killsUnknown, so the WANTED tab shows "-", not a made-up 0
function SiteData.BountyTargetEntry(key, class, race, sex, killCount, level)
    return {
        id = key, key = key, name = key, class = class, race = race, sex = sex, level = level,
        wanted = false, kills = 0, timesWanted = 0, timesCaught = 0, killCount = killCount or 0,
        killsUnknown = killCount == nil or nil, cowardKills = 0, badges = {}, source = SiteData.ORIGIN,
    }
end

-- The download's bounty target (the website's tokens), or nil
function SiteData.BountyTarget(person)
    local key = SiteData.Key(person)
    if not key then return nil end
    return SiteData.BountyTargetEntry(key, SiteData.Class(person.class), SiteData.Race(person.race), Number(person.sex),
        Number(person.kill_count), Number(person.level))
end

-- The website's running players' bounties: poster id -> poster
function SiteData:Posters()
    return posters or {}
end

-- Their targets: id -> entry (Rules/Wanted.lua MergeBountyTargets)
function SiteData:BountyTargets()
    return bountyTargets or {}
end

local function Who(person)
    if type(person) ~= "table" then return nil end
    local race = SiteData.Race(person.race)
    return { class = SiteData.Class(person.class), race = race, sex = Number(person.sex),
        faction = SiteData.Faction(person.faction) or ns.Utils.RaceFaction(race) }
end

-- A catch from the website as the addon keeps one (Sync/Justice.lua): outlaw key and
-- time, where, who landed the blow (the reporting HeadHunter, with race and class), and
-- the glasses raised; or nil
-- HH-169: the website sends `bounty_gold` only on a bounty kill (not WANTED at the catch,
-- a player's bounty on them then), as the addon notes one of its own live catches
local function BountyKill(record, from)
    local gold = Number(from.bounty_gold)
    if gold then record.hunted, record.bountyGold = false, gold end
    return record
end

function SiteData.Busted(b)
    local outlaw, t = SiteData.Key(b), Number(b.caught_at)
    if not outlaw or not t then return nil end
    local hunter = SiteData.Key(b.hunter)
    local killer = hunter or ns.Utils.PlayerKey(Text(b.killer_name))
    local catch = { id = outlaw .. ":" .. t, outlaw = outlaw, t = t, mapID = Number(b.map_id), hunter = hunter,
        killer = killer, outlawWho = Who(b), glasses = Number(b.glasses) or 0, origin = "website" }
    local who = hunter and Who(b.hunter)
    if who then ns.Justice.SetKillerWho(catch, who) end
    return BountyKill(catch, b)
end

-- The website's catches of our world, newest first
function SiteData:BustedList()
    return busted or {}
end

-- A punishment from the website as the addon keeps one (Sync/Punishments.lua), or nil
function SiteData.Punished(b)
    local catch = SiteData.Busted(b)
    local kind = Text(b.kind)
    if not catch or not (kind and ns.Punishments.KINDS[kind]) then return nil end
    catch.kind, catch.by, catch.hunter = kind, catch.hunter, nil
    catch.id = ns.Punishments.Id(catch.outlaw, catch.t, catch.by or catch.killer or "?")
    return catch
end

-- The website's punishments of our world, newest first
function SiteData:PunishedList()
    return punished or {}
end

-- Barflies (author, 2026-10-04): the players who raised the most glasses from the popup,
-- in the last 30 days, most first: { key, class, race, sex, faction, glasses, lastGlass,
-- title ("barfly", "regular", "saloon_legend"), position }
function SiteData:Barflies()
    local data = Data()
    local w = data and world
    local list = {}
    for i, b in ipairs(type(w) == "table" and type(w.barflies) == "table" and w.barflies or {}) do
        local key = type(b) == "table" and SiteData.Key(b)
        local glasses = key and Number(b.glasses)
        if glasses then
            local race = SiteData.Race(b.race)
            list[#list + 1] = { key = key, class = SiteData.Class(b.class), race = race, sex = Number(b.sex),
                faction = SiteData.Faction(b.faction) or ns.Utils.RaceFaction(race), glasses = glasses,
                lastGlass = Number(b.last_glass_at), title = Text(b.title), position = Number(b.position) or i }
        end
    end
    return list
end

-- The website's count of glasses raised to a catch, or nil
function SiteData:Glasses(outlaw, caughtAt)
    return glasses and outlaw and caughtAt and glasses[outlaw .. ":" .. caughtAt] or nil
end

-- A gang of the download (HH-155): { id, name, faction, leader (key), leaderAt, renamedAt
-- (when the website applied them), members = { { key, class, race, sex, level, joinedAt } } },
-- or nil
function SiteData.Gang(g)
    local name = Text(g.name)
    if not name then return nil end
    local members = {}
    for _, m in ipairs(type(g.members) == "table" and g.members or {}) do
        local key = type(m) == "table" and SiteData.Key(m)
        if key then
            members[#members + 1] = { key = key, class = SiteData.Class(m.class), race = SiteData.Race(m.race),
                sex = Number(m.sex), level = Number(m.level), joinedAt = Number(m.joined_at) }
        end
    end
    return { id = Number(g.id), name = name, faction = SiteData.Faction(g.faction),
        leader = ns.Utils.PlayerKey(Text(g.leader)), leaderAt = Number(g.leader_at), renamedAt = Number(g.renamed_at),
        members = members }
end

function SiteData:Gangs()
    return gangs or {}
end

-- Our character's gang chat channel and password (HH-155): { channel, password, at (when the
-- website applied it) } or nil
function SiteData:GangChat(me)
    local c = OurCharacter(Data(), me)
    if not (c and type(c.entry.gang_chat) == "table") then return nil end
    local channel, password = Text(c.entry.gang_chat.channel), Text(c.entry.gang_chat.password)
    if not (channel and password) then return nil end
    return { channel = channel, password = password, at = Number(c.entry.gang_chat.at) }
end

-- What came of our character's gang actions (HH-155): uid -> { kind, status, reason, gang,
-- requested (a create's name that was taken, so the gang got a number) }
function SiteData:GangResults(me)
    local results = {}
    local c = OurCharacter(Data(), me)
    for _, r in ipairs(c and type(c.entry.gang_results) == "table" and c.entry.gang_results or {}) do
        local uid = type(r) == "table" and Text(r.uid)
        if uid then
            results[uid] = { kind = Text(r.kind), status = Text(r.status), reason = Text(r.reason), gang = Text(r.gang),
                requested = Text(r.requested) }
        end
    end
    return results
end

-- HH-161: one buckle find of the download as the addon keeps it, or nil: { uid, buckle,
-- name (English, for a buckle this version does not know), quality, source, foundAt,
-- eventAt, mapID, quiet, other (key), tournament, owner (the character's key) }
function SiteData.BuckleFind(b, owner)
    local uid, buckle = Number(b.uid), Text(b.buckle)
    if not (uid and buckle) then return nil end
    return { uid = uid, buckle = buckle, name = Text(b.name), quality = Text(b.quality), source = Text(b.source),
        foundAt = Number(b.found_at), eventAt = Number(b.event_at), mapID = Number(b.map_id), quiet = b.quiet == true,
        other = type(b.other) == "table" and SiteData.Key(b.other) or nil, tournament = Text(b.tournament), owner = owner }
end

-- HH-161: every find of our characters in this world, newest first, and the buckle each wears
function SiteData.ReadBuckles(data)
    local finds, worn = {}, {}
    for _, c in ipairs(OurCharacters(data)) do
        for _, b in ipairs(type(c.entry.buckles) == "table" and c.entry.buckles or {}) do
            local find = type(b) == "table" and SiteData.BuckleFind(b, c.key)
            if find then finds[#finds + 1] = find end
        end
        worn[c.key] = Text(c.entry.worn_buckle)
    end
    table.sort(finds, function(a, b) return (a.foundAt or 0) > (b.foundAt or 0) end)
    return finds, worn
end

-- /hh sim buckles: made-up finds of our character and the buckle it wears, in memory only
local testBuckles = { finds = {}, worn = nil, owner = nil }

function SiteData:BuckleFinds()
    if #testBuckles.finds == 0 then return buckleFinds or {} end
    local list = {}
    for _, find in ipairs(testBuckles.finds) do list[#list + 1] = find end
    for _, find in ipairs(buckleFinds or {}) do list[#list + 1] = find end
    return list
end

-- The buckle our character wears, by its key
function SiteData:OwnWornBuckle(owner)
    if testBuckles.worn and ns.Utils.SameCharacter(owner, testBuckles.owner) then return testBuckles.worn end
    return wornByOwner and wornByOwner[owner] or nil
end

-- HH-161: the buckle a player of our world wears: { buckle, name, quality } or nil
function SiteData:WornBuckle(key)
    if testBuckles.worn and key and ns.Utils.SameCharacter(key, testBuckles.owner) then
        return { buckle = testBuckles.worn, quality = ns.Buckles.Quality(testBuckles.worn) }
    end
    local id = key and ns.Utils.CompactName(key)
    return id and wornBuckles and wornBuckles[id] or nil
end

-- /hh sim buckles: finds (newest first) of `owner`, who wears `worn`; replaces the last ones
function SiteData:SetTestBuckles(owner, finds, worn)
    testBuckles = { finds = finds or {}, worn = worn, owner = owner }
end

-- Returns the made-up finds removed
function SiteData:ClearTestBuckles()
    local finds = testBuckles.finds
    testBuckles = { finds = {}, worn = nil, owner = nil }
    return finds
end

-- A website page from the download's links ("tournaments", "create_tournament"), or nil
function SiteData:Link(name)
    local data = Data()
    local links = data and type(data.links) == "table" and data.links
    return links and Text(links[name]) or nil
end

-- The website's open tournaments of our world, soonest first
local testTournaments = {} -- /hh sim event (HeadHunter_Dev only): in memory, never saved or sent

function SiteData:Tournaments()
    if #testTournaments == 0 then return tournaments or {} end
    local list = {}
    for _, t in ipairs(tournaments or {}) do list[#list + 1] = t end
    for _, t in ipairs(testTournaments) do list[#list + 1] = t end
    return list
end

-- A made-up event in the website's format, for testing the Events tab in game
function SiteData:AddTestTournament(raw)
    local t = SiteData.Tournament(raw)
    if t then testTournaments[#testTournaments + 1] = t end
    return t
end

function SiteData:ClearTestTournaments()
    local count = #testTournaments
    testTournaments = {}
    return count
end

-- The website's Hall of Shame bullies: id -> entry
function SiteData:Bullies()
    return bullies or {}
end

-- The website's Deadbeat record for a player key: { key, unpaid, blockedUntil } or nil;
-- from our own download, else from the lists other HeadHunters shared (HH-141)
function SiteData:Deadbeat(key)
    local id = key and ns.Utils.CompactName(key)
    local own = id and deadbeats and deadbeats[id] or nil
    return own or (ns.SharedSite and ns.SharedSite:Deadbeat(key)) or nil
end

-- Every Deadbeat the website listed: compact name -> record, with the shared ones (HH-141)
function SiteData:Deadbeats()
    local all = {}
    for id, record in pairs(ns.SharedSite and ns.SharedSite:Deadbeats() or {}) do all[id] = record end
    for id, record in pairs(deadbeats or {}) do all[id] = record end
    return all
end

function SiteData:GeneratedAt()
    return world and Number(world.generated_at)
end

function SiteData:Wanted()
    return wanted
end

function SiteData:Duelists()
    return duelists
end

-------------------------------------------------
-- Our own records
-------------------------------------------------

local function Enemy(attacker)
    local level = attacker.skull and -1 or Number(attacker.level)
    local key = SiteData.Key(attacker)
    if key then
        return { key = key, name = key, level = level, class = SiteData.Class(attacker.class),
            race = SiteData.Race(attacker.race), faction = SiteData.Faction(attacker.faction), sex = Number(attacker.sex) }
    end
    local guid = Text(attacker.guid)
    if not guid then return nil end
    return { guid = guid, name = Text(attacker.given_name), nameIncomplete = true, level = level,
        class = SiteData.Class(attacker.class), race = SiteData.Race(attacker.race), faction = SiteData.Faction(attacker.faction) }
end

function SiteData.Death(d, me)
    local t = Number(d.t)
    if not t or type(d.attackers) ~= "table" then return nil end
    local killer, assists = nil, {}
    for _, attacker in ipairs(d.attackers) do
        local enemy = type(attacker) == "table" and Enemy(attacker)
        if enemy then
            if attacker.role == "killer" and not killer then killer = enemy else assists[#assists + 1] = enemy end
        end
    end
    killer = killer or table.remove(assists, 1)
    if not killer then return nil end
    return {
        id = me .. ":" .. t, t = t,
        victim = { key = me, level = Number(d.victim_level), class = SiteData.Class(d.victim_class),
            race = SiteData.Race(d.victim_race) },
        killer = killer, assists = assists,
        mapID = Number(d.map_id), x = Number(d.x), y = Number(d.y), layer = Number(d.layer),
        confidence = Text(d.confidence) or "inferred", classification = Text(d.classification),
        origin = SiteData.ORIGIN,
    }
end

function SiteData.DuelRecord(d)
    local winner, loser = type(d.winner) == "table" and d.winner, type(d.loser) == "table" and d.loser
    local t = Number(d.t)
    if not winner or not loser or not t then return nil end
    return {
        winner = SiteData.Key(winner), loser = SiteData.Key(loser), t = t,
        mapID = Number(d.map_id), retreat = d.retreat == true or nil, faction = SiteData.Faction(d.faction),
        winnerClass = SiteData.Class(winner.class), winnerRace = SiteData.Race(winner.race),
        winnerSex = Number(winner.sex), winnerLevel = Number(d.winner_level),
        loserClass = SiteData.Class(loser.class), loserRace = SiteData.Race(loser.race),
        loserSex = Number(loser.sex), loserLevel = Number(d.loser_level),
    }
end

function SiteData.Catch(c, me)
    local outlaw, t = SiteData.Key(c.outlaw), Number(c.t)
    if not outlaw or not t then return nil end
    return BountyKill({ id = outlaw .. ":" .. t, outlaw = outlaw, t = t, mapID = Number(c.map_id),
        killer = Text(c.killer_name), hunter = me }, c)
end

function SiteData.MarksEvent(e, me)
    local t, delta = Number(e.t), Number(e.bounty)
    if not t or not delta or not Text(e.type) then return nil end
    return { t = t, delta = delta, reason = e.type, outlaw = Text(e.outlaw_name), rank = SiteData.Token(e.outlaw_rank),
        total = Number(e.total_after), hunter = me, origin = SiteData.ORIGIN }
end

local function RestoreDeaths(list, me)
    local db, added = ns.db, 0
    for _, d in ipairs(list) do
        local report = type(d) == "table" and SiteData.Death(d, me)
        if report and not ns.DeathReports:Find(report.id) then
            db.deaths[#db.deaths + 1] = report
            added = added + 1
        end
    end
    if added > 0 then
        table.sort(db.deaths, function(a, b) return (a.t or 0) < (b.t or 0) end)
        ns.Database:Prune()
    end
    return added
end

-- The website keeps a Bully's and a Deadbeat's +3 as one kind, "punish" (HunterEventType::Punish,
-- the sync app sends both so): it is the same event as our own "bully" or "deadbeat" at that time
function SiteData.MarksKind(reason)
    if reason == "bully" or reason == "deadbeat" then return "punish" end
    return reason
end

-- A website "punish" line an older version restored next to our own bully or deadbeat line
-- of the same time goes: ours knows the kind
local function DropDoublePunish(store)
    local own = {}
    for _, event in ipairs(store.events) do
        if event.reason == "bully" or event.reason == "deadbeat" then own[(event.t or 0) .. "|" .. (event.hunter or "")] = true end
    end
    local kept = {}
    for _, event in ipairs(store.events) do
        if not (event.reason == "punish" and own[(event.t or 0) .. "|" .. (event.hunter or "")]) then kept[#kept + 1] = event end
    end
    if #kept < #store.events then store.events = kept end
end

-- The website's total counts only from a download made after HH-175 counted our saved joins
-- again (store.recountedAt): an older one still has each join at +1, and SetTotalOf takes
-- any total above ours
local function RestoreMarks(bounty, me, generatedAt)
    ns.Marks:Total() -- the character we play owns marks.total
    local store = ns.db.marks
    DropDoublePunish(store)
    local seen, added = {}, 0
    for _, event in ipairs(store.events) do
        seen[table.concat({ event.t or 0, SiteData.MarksKind(event.reason) or "", event.hunter or "" }, "|")] = true
    end
    for _, e in ipairs(type(bounty.events) == "table" and bounty.events or {}) do
        local event = type(e) == "table" and SiteData.MarksEvent(e, me)
        local id = event and table.concat({ event.t, event.reason, me }, "|")
        if event and not seen[id] then
            seen[id] = true
            store.events[#store.events + 1] = event
            added = added + 1
        end
    end
    if added > 0 then
        table.sort(store.events, function(a, b) return (a.t or 0) < (b.t or 0) end)
        ns.Marks.Trim(store)
    end
    -- Each character keeps its own total
    local fresh = (generatedAt or 0) >= (store.recountedAt or 0)
    if fresh and Number(bounty.total) and ns.Marks:SetTotalOf(me, bounty.total) then added = added + 1 end
    return added
end

-- Returns how many records were added
function SiteData:Restore()
    local data = Data()
    if not (data and ns.db) then return 0 end
    local added = 0
    for _, our in ipairs(OurCharacters(data)) do
        local c, me = our.entry, our.key
        do
            added = added + RestoreDeaths(type(c.deaths) == "table" and c.deaths or {}, me)
            for _, d in ipairs(type(c.duels) == "table" and c.duels or {}) do
                local duel = type(d) == "table" and SiteData.DuelRecord(d)
                if duel and ns.Duels:Add(duel, SiteData.ORIGIN) then added = added + 1 end
            end
            for _, j in ipairs(type(c.catches) == "table" and c.catches or {}) do
                local record = type(j) == "table" and SiteData.Catch(j, me)
                if record and ns.Justice:Add(record, SiteData.ORIGIN) then
                    added = added + 1
                elseif record then
                    ns.Justice.LearnWhat(ns.Justice:Get(record.id), record)
                end
            end
            if type(c.bounty) == "table" then
                added = added + RestoreMarks(c.bounty, me, Number(data.generated_at))
            end
        end
    end
    if added > 0 then ns.Events:Fire("HH_MARKS_CHANGED", ns.db.marks.total) end
    return added
end

-------------------------------------------------
-- HH-177: our world changed
-------------------------------------------------

-- Drops a home's records restored from the website (origin "website"): deaths, duels,
-- catches, bounty events and website bounties, but a bounty with a claim (its payment still
-- needs it). Our own, peer and relayed records stay. Returns how many went.
function SiteData.DropWebsiteRecords(home)
    local dropped = 0
    local function FromWebsite(record)
        return type(record) == "table" and record.origin == SiteData.ORIGIN
    end
    local function KeepList(list)
        if type(list) ~= "table" then return list end
        local kept = {}
        for _, record in ipairs(list) do
            if FromWebsite(record) then dropped = dropped + 1 else kept[#kept + 1] = record end
        end
        return kept
    end
    home.deaths = KeepList(home.deaths)
    if type(home.marks) == "table" then home.marks.events = KeepList(home.marks.events) end
    local payments = type(home.bountyPay) == "table" and home.bountyPay or {}
    for _, name in ipairs({ "duels", "justice", "posters" }) do
        local store = type(home[name]) == "table" and home[name] or {}
        for id, record in pairs(store) do
            if FromWebsite(record) and not (name == "posters" and payments[id]) then
                store[id] = nil
                dropped = dropped + 1
            end
        end
    end
    return dropped
end

-- WoW Forever: each home keeps the website world its records came from (siteWorld, a key of
-- the file's worlds). When we use another world now, or none was kept yet (the first login
-- with HH-177), the home's website records go before ours are restored. When no world can
-- be used, a kept world that is not ours (another client, region or realm type) goes too,
-- with its records, but only once our realm type is known (the game rules answered or the
-- home kept them). Returns how many went.
function SiteData:ForgetOtherWorld()
    local DB = ns.Database
    if not ns.Features.RealmlessNames then return 0 end
    DB:ConfirmHome()
    local root = DB.homeConfirmed and DB:Root()
    local home = root and root.homes[DB:HomeKey()]
    if type(home) ~= "table" or (worldKey and home.siteWorld == worldKey) then return 0 end
    if not worldKey then
        local realmType = SiteData.OurRealmType()
        local known = realmType and (DB:Ruleset() or ns.Transport.rulesetSettled)
        if not home.siteWorld or not known or IsOurWorld(home.siteWorld, realmType) then return 0 end
    end
    local dropped = SiteData.DropWebsiteRecords(home)
    ns:Debug("Website world", tostring(worldKey), "after", tostring(home.siteWorld), ":", dropped, "website records dropped")
    home.siteWorld = worldKey
    if dropped > 0 then ns.Duels:Prune() end
    return dropped
end

-- The website's data is there but has no world for us (HH-177: a Forever server whose realm
-- type is not known, once the game rules had their tries: Transport.rulesetSettled): said
-- once a session; never on Classic Era
function SiteData:TellNoWorld()
    if not ns.Features.RealmlessNames or not ns.Transport.rulesetSettled then return false end
    if world or self.toldNoWorld or not Data() then return false end
    self.toldNoWorld = true
    ns:Print(ns.L.SITE_NO_WORLD)
    return true
end

-- Our own entry in the website's WANTED list, while it runs
function SiteData:SelfWanted(now)
    local me = ns.Utils.UnitKey("player")
    if not me then return nil end
    now = now or ns.Utils.ServerTime()
    for _, entry in pairs(wanted or {}) do
        if ns.Utils.SameCharacter(entry.key, me) and entry.wantedUntil > now then return entry end
    end
    return nil
end

SiteData.SELF_WANTED_DELAY = 10  -- after login, once the chat is up

function SiteData:TellSelfWanted()
    local entry = self:SelfWanted()
    if not entry then return false end
    local L, U = ns.L, ns.Utils
    local enemies = U.UnitFaction("player") == "Horde" and "Alliance" or "Horde"
    local rank = ns.Wanted.RankName(entry.rank)
    local age = U.Ago(math.max(0, U.ServerTime() - (self:GeneratedAt() or U.ServerTime())))
    return ns.Alerts:Show({
        key = "self-wanted",
        throttle = 0,
        text = L.SELF_WANTED_CENTER,
        chat = string.format(L.SELF_WANTED, enemies, rank, math.floor(entry.kills or 0), age),
        sound = "soft",
    }) ~= false
end

ns.Events:Register("HH_INITIALIZED", function()
    SiteData:Load()
end, OWNER)

-- Our world's lists and our own records, into the current home's data. Fires
-- HH_WEBSITE_RESTORED when records came back (HH-180: restored deaths can start Vendettas)
local function LoadAndRestore()
    SiteData:Load()
    SiteData:ForgetOtherWorld()
    local added = SiteData:Restore()
    if added > 0 then
        ns:Debug("Website data restored", added, "records")
        ns.Events:Fire("HH_WEBSITE_RESTORED")
    end
    ns.Wanted:RequestRecompute()
    ns.HighNoon:RequestRecompute()
end

-- Our character is known at login
ns.Events:Register("PLAYER_LOGIN", function()
    if not ns.db then return end
    LoadAndRestore()
    C_Timer.After(SiteData.SELF_WANTED_DELAY, function()
        SiteData:TellSelfWanted()
        SiteData:TellNoWorld()
    end)
end, OWNER)

-- The realm became known after the load (Core/Database.lua ConfirmHome)
ns.Events:Register("HH_HOME_CHANGED", LoadAndRestore, OWNER)

-- HH-177: the game rules answered late, or never (Transport): our world again, and the
-- line when there is none
ns.Events:Register("HH_RULESET_SETTLED", function()
    if not ns.db then return end
    LoadAndRestore()
    C_Timer.After(SiteData.SELF_WANTED_DELAY, function() SiteData:TellNoWorld() end)
end, OWNER)

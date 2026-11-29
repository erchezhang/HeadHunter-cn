-- HH-014: how fair was a kill? Pure functions, no WoW API.
-- Rules: docs/addon/features.md section 3 (Coward, Gunslinger, Giant Slayer).
-- The website applies the same rules (docs/website/plan.md), so keep them in sync.

local addonName, ns = ...

local Classify = ns:RegisterModule("Classify", {})

Classify.FAIR_RANGE = 3
Classify.SKULL_GAP = 10

-- Camping (author, 2026-11-29): the victim's 2nd or later death to the same enemy, each
-- within CAMP_WINDOW of the death before it
Classify.CAMP_WINDOW = 10 * 60

-- Pressed (HH-166, author 2026-11-30): the victim was already low, PRESSED_HP percent or
-- less at the enemy player's first hit, or fighting mobs, a mob's hit within
-- PRESSED_MOB_WINDOW seconds before it or during the fight. Only the victim's addon can see
-- it, so it travels in the report: report.pressed = { hp = percent?, mobs = true? }, nil
-- when not pressed or not known (never read as "a clean fight")
Classify.PRESSED_HP = 50
Classify.PRESSED_MOB_WINDOW = 10

-- Highest level that is grey (gives no XP or honor) to a player of this level.
-- Classic formula: 1-5 none; 6-39 L - floor(L/10) - 5; 40+ L - floor(L/5) - 1.
-- At 60 that makes 47 and below grey. Confirm in game (HH-070).
function Classify.GreyLevel(level)
    if level <= 5 then return 0 end
    if level <= 39 then return level - math.floor(level / 10) - 5 end
    return level - math.floor(level / 5) - 1
end

-- killerLevel as the victim saw it: -1 = skull (10+ above the victim), nil = unknown.
-- Returns "coward" | "fair" | "giant" | "normal" | "unknown" (the level judgement; the
-- group size is judged separately, see Classify.Group).
--   coward  10+ levels above the victim, or the victim was grey to the killer
--   fair    within FAIR_RANGE levels
--   giant   the killer was lower level than the victim (beyond FAIR_RANGE)
--   normal  higher level, but neither skull nor grey
function Classify.Kill(killerLevel, victimLevel)
    if killerLevel == -1 then return "coward" end
    if not killerLevel or not victimLevel or killerLevel < 1 or victimLevel < 1 then
        return "unknown"
    end
    local gap = killerLevel - victimLevel
    if gap >= Classify.SKULL_GAP or victimLevel <= Classify.GreyLevel(killerLevel) then
        return "coward"
    end
    if math.abs(gap) <= Classify.FAIR_RANGE then return "fair" end
    if gap < 0 then return "giant" end
    return "normal"
end

-- Group size (author, 2026-09-23), judged next to the levels, never instead of them:
--   duo   2 enemy players on one victim   -> Duo badge
--   gang  3 or more                       -> Gang badge
--   group the victim had group members in the fight (author, 2026-09-26): shown as
--         "Group fight (4 vs 3)", no Duo or Gang badge; still counts toward WANTED
-- A kill with help is never a fair fight (no Gunslinger, no Giant Slayer), but a
-- lowbie kill stays a Coward kill with or without help. Both clients record every
-- attacker (Era: combat log; Forever: Death Recap), so the count travels in every
-- report and all clients agree.
Classify.DUO = 2
Classify.GANG = 3

-- Enemy players on one death: the killer plus the assists
function Classify.Attackers(report)
    return 1 + #(report.assists or {})
end

-- The victim's group members who were in the fight (DeathReports.CountHelpers)
function Classify.Helpers(report)
    return tonumber(report.helpers) or 0
end

-- nil (alone) | "duo" | "gang" | "group"
function Classify.Group(attackers, helpers)
    if (helpers or 0) > 0 then return "group" end
    attackers = attackers or 1
    if attackers >= Classify.GANG then return "gang" end
    if attackers >= Classify.DUO then return "duo" end
    return nil
end

-- One enemy's kill in a death that had `attackers` enemy players and `helpers` on our side
function Classify.Enemy(enemyLevel, victimLevel, attackers, helpers)
    return Classify.Kill(enemyLevel, victimLevel), Classify.Group(attackers, helpers)
end

-- A whole report, as the killer's kill (the level judgement)
function Classify.Report(report)
    return Classify.Kill(report.killer and report.killer.level, report.victim and report.victim.level)
end

-- Counts toward the Coward badge and the Hall of Shame (with help or not)
function Classify.IsCoward(classification)
    return classification == "coward"
end

-- Counts toward Gunslinger / Giant Slayer: only a one-on-one kill
function Classify.IsFair(classification, group)
    return classification == "fair" and group == nil
end

function Classify.IsGiant(classification, group)
    return classification == "giant" and group == nil
end

-- report.pressed from what the victim saw: HP percent at the enemy's first hit (nil when not
-- known) and whether mobs were on them. Nil when neither counts
function Classify.Pressed(hpPercent, mobs)
    local hp = tonumber(hpPercent)
    hp = hp and hp <= Classify.PRESSED_HP and math.max(0, math.floor(hp + 0.5)) or nil
    if not hp and not mobs then return nil end
    return { hp = hp, mobs = mobs and true or nil }
end

-- Whether report.pressed counts: no Gunslinger for that kill (Rules/Engine.lua)
function Classify.IsPressed(pressed)
    if type(pressed) ~= "table" then return false end
    local hp = tonumber(pressed.hp)
    return pressed.mobs == true or (hp ~= nil and hp <= Classify.PRESSED_HP)
end

-- "Pressed (20% HP, mobs)", or nil
function Classify.PressedText(pressed)
    if not Classify.IsPressed(pressed) then return nil end
    local L = ns.L
    local parts = {}
    local hp = tonumber(pressed.hp)
    if hp and hp <= Classify.PRESSED_HP then parts[#parts + 1] = string.format(L.KILL_PRESSED_HP, hp) end
    if pressed.mobs == true then parts[#parts + 1] = L.KILL_PRESSED_MOBS end
    return string.format(L.KILL_PRESSED, table.concat(parts, ", "))
end

-- Did this enemy (Engine.EnemyId) take part in the report, as killer or assist?
function Classify.TookPart(report, enemyId)
    local EnemyId = ns.RulesEngine.EnemyId
    if EnemyId(report.killer) == enemyId then return true end
    for _, assist in ipairs(report.assists or {}) do
        if EnemyId(assist) == enemyId then return true end
    end
    return false
end

-- Was this death camped by enemyId? `reports` holds the victim's other deaths (any
-- list: own deaths, or every report). Returns the number of deaths in the chain and the
-- seconds from its first death to this one, or nil when this is not a repeat. Worked out
-- when shown, never stored, so it needs no protocol or website change.
function Classify.Camped(report, enemyId, reports)
    local victim = report.victim and report.victim.key
    if not victim or not enemyId or not report.t then return nil end
    local times, seen = {}, { [report.id or report] = true }
    for _, other in ipairs(reports or {}) do
        local id = other.id or other
        if not seen[id] and other.victim and other.victim.key == victim and other.t and other.t <= report.t
            and Classify.TookPart(other, enemyId) then
            seen[id] = true
            times[#times + 1] = other.t
        end
    end
    table.sort(times, function(a, b) return a > b end)
    local count, first = 1, report.t
    for _, t in ipairs(times) do
        if first - t > Classify.CAMP_WINDOW then break end
        count, first = count + 1, t
    end
    if count < 2 then return nil end
    return count, report.t - first
end

-- "Camped (3 deaths in 6 min)", or nil
function Classify.CampedText(count, seconds)
    if not count then return nil end
    return string.format(ns.L.KILL_CAMPED, count, math.max(1, math.ceil(seconds / 60)))
end

-- Display text: "Even levels", "Bully kill · Duo (2 vs 1)", "Pack (3 vs 1)",
-- "Group fight (4 vs 3)", ... A fight with help is neither fair nor an Underdog win
-- (author, 2026-10-10: Underdog is for 1 vs 1 only), so then only the group is shown.
-- "fair" reads "Even levels" (author, 2026-11-29): it judges levels and head count
-- only, never HP, mobs or camping. `camped` (CampedText) and `pressed` (PressedText) go
-- after any verdict.
function Classify.Label(classification, attackers, helpers, camped, pressed)
    classification = classification or "unknown"
    attackers = attackers or 1
    local L = ns.L
    local group = Classify.Group(attackers, helpers)
    local text
    if not group then
        text = L["KILL_" .. classification:upper()]
    else
        text = string.format(L["KILL_" .. group:upper()], attackers, 1 + (helpers or 0))
        if classification ~= "fair" and classification ~= "giant" and classification ~= "unknown" then
            text = L["KILL_" .. classification:upper()] .. " · " .. text
        end
    end
    if camped then text = text .. " · " .. camped end
    if pressed then text = text .. " · " .. pressed end
    return text
end

-- Display text for a report; with `reports` (the victim's deaths) it also says Camped
function Classify.ReportLabel(report, reports)
    local camped = reports and Classify.CampedText(Classify.Camped(report, ns.RulesEngine.EnemyId(report.killer), reports))
    return Classify.Label(Classify.Report(report), Classify.Attackers(report), Classify.Helpers(report), camped,
        Classify.PressedText(report.pressed))
end

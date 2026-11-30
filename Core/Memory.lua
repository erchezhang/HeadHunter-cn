-- HH-167: /hh debug memory, what HeadHunter holds, after a garbage collection.
--
-- The game reports one number per addon. This walks the saved data, section by section,
-- and the runtime tables modules register (Memory:Track), each table and string counted
-- once even when shared, and estimates their size the way Lua 5.1 stores them (64-bit: a
-- table 56 bytes, each entry 40, a string 25 plus its length). What is left of the game's
-- number is code, frames and what no module registered. A walk of a few million values
-- may pause the game for a moment: a debug command only.

local addonName, ns = ...
local L = ns.L

local Memory = ns:RegisterModule("Memory", {})

Memory.TABLE_BYTES = 56
Memory.ENTRY_BYTES = 40
Memory.STRING_BYTES = 25
Memory.SHOWN = 15

local tracked = {}

-- getter: returns the table to measure (read at report time, so a replaced table counts)
function Memory:Track(name, getter)
    tracked[#tracked + 1] = { name = name, getter = getter }
end

-- Estimated bytes of `value` not already in `seen` (a table of visited tables and strings)
function Memory.Estimate(value, seen)
    local kind = type(value)
    if kind == "string" then
        if seen[value] then return 0 end
        seen[value] = true
        return Memory.STRING_BYTES + #value
    end
    if kind ~= "table" or seen[value] then return 0 end
    seen[value] = true
    local bytes = Memory.TABLE_BYTES
    local stack, top = { value }, 1
    local function Visit(item)
        local itemKind = type(item)
        if itemKind == "string" and not seen[item] then
            seen[item] = true
            bytes = bytes + Memory.STRING_BYTES + #item
        elseif itemKind == "table" and not seen[item] then
            seen[item] = true
            bytes = bytes + Memory.TABLE_BYTES
            top = top + 1
            stack[top] = item
        end
    end
    while top > 0 do
        local t = stack[top]
        stack[top] = nil
        top = top - 1
        for k, v in pairs(t) do
            bytes = bytes + Memory.ENTRY_BYTES
            Visit(k)
            Visit(v)
        end
    end
    return bytes
end

-- The game's number for HeadHunter in KB, or nil
local function AddOnKB()
    local U = ns.Utils
    U.SafeCall(_G.UpdateAddOnMemoryUsage)
    local get = _G.GetAddOnMemoryUsage or (_G.C_AddOns and _G.C_AddOns.GetAddOnMemoryUsage)
    return tonumber(U.SafeCall(get, addonName))
end

-- { { name, bytes } }, largest first: the saved data by section (the home we play in by
-- its own sections), then the tracked runtime tables
function Memory:Measure()
    local seen = {}
    local rows = {}
    local root = ns.Database and ns.Database:Root()
    if type(root) == "table" then
        for key, value in pairs(root) do
            if key == "homes" and type(value) == "table" then
                for homeKey, data in pairs(value) do
                    if homeKey == ns.Database.homeKey and type(data) == "table" then
                        for section, part in pairs(data) do
                            rows[#rows + 1] = { "saved " .. tostring(section), Memory.Estimate(part, seen) }
                        end
                    else
                        rows[#rows + 1] = { "saved home " .. tostring(homeKey), Memory.Estimate(data, seen) }
                    end
                end
            else
                rows[#rows + 1] = { "saved " .. tostring(key), Memory.Estimate(value, seen) }
            end
        end
    end
    for _, item in ipairs(tracked) do
        local ok, value = pcall(item.getter)
        rows[#rows + 1] = { item.name, ok and Memory.Estimate(value, seen) or 0 }
    end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    return rows
end

function Memory:Report()
    local before = AddOnKB()
    collectgarbage("collect")
    local after = AddOnKB()
    local rows = self:Measure()
    local MB = 1024 * 1024
    ns:Print(string.format(L.MEMORY_HEADER, (before or 0) / 1024, (after or 0) / 1024))
    local total = 0
    for i, row in ipairs(rows) do
        total = total + row[2]
        if i <= self.SHOWN and row[2] >= 0.05 * MB then
            print(string.format("  %s: %.1f MB", row[1], row[2] / MB))
        end
    end
    print(string.format(L.MEMORY_REST, math.max(0, (after or 0) / 1024 - total / MB)))
    if ns.Wanted:IsComputing() or ns.HighNoon:IsComputing() then print(L.MEMORY_BUSY) end
end

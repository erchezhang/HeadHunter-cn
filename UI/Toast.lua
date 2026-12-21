-- A HeadHunter notice in the middle of the screen (author, 2026-11-15: it is rare; it was
-- under the minimap from 2026-10-04): a small parchment poster
-- like the WANTED poster (UI/Poster.lua) with a red stamp over it, and one gold button
-- with an icon below. One at a time: a new one replaces the one on show. It closes
-- itself after `seconds` (30 by default), on the button, or with its x. HH-171: it can be
-- dragged anywhere on screen with the left button; when its time runs out while it is
-- held, it closes as it is let go. The place is kept in the alerts.posterPlace setting,
-- and the settings' Move and Reset buttons call Toast:Sample() and Toast:ResetPlace().
--
--   Toast:Show({ heading, title, titleInfo, stamp, text, textInfo, icon, accept,
--                onAccept, onDecline, seconds, sample })
--     heading: "WANTED" at the top; title and titleInfo: the name and a line of icons
--     and level; stamp: red text in a box ("BUSTED"); text and textInfo: two lines under
--     it; icon and accept: the button under the paper (see-through, gold edge); the x
--     and the time running out call onDecline
--   Toast:Hide(), Toast:IsShown(), Toast:Accept(), Toast:Decline() (the button and x, also for tests)
--   Toast:Sample(): a made-up poster to drag (no glass); Toast:ResetPlace(): back above the middle

local addonName, ns = ...

local Toast = ns:RegisterModule("Toast", {})

Toast.WIDTH = 220
Toast.PAPER_HEIGHT = 262
Toast.BUTTON_HEIGHT = 30
Toast.SECONDS = 30
-- How far above the middle of the screen the card's middle sits, so it stays off the character
Toast.ABOVE_MIDDLE = 60
Toast.SAMPLE_SECONDS = 60
Toast.PLACE_SETTING = "alerts.posterPlace"
Toast.STRATA = "HIGH"
-- The sample shows over the game's options page
Toast.SAMPLE_STRATA = "FULLSCREEN_DIALOG"

local frame, current, expired, dragging
local shownCount = 0

-- The dragged place, { point, relativePoint, x, y } from UIParent, or nil (false when never
-- dragged or reset)
local function SavedPlace()
    local place = ns.Database:GetSetting(Toast.PLACE_SETTING)
    if type(place) ~= "table" or type(place[1]) ~= "string" or type(place[2]) ~= "string"
        or type(place[3]) ~= "number" or type(place[4]) ~= "number" then
        return nil
    end
    return place
end

local function Anchor(f)
    f:ClearAllPoints()
    local place = SavedPlace()
    if place then
        f:SetPoint(place[1], UIParent, place[2], place[3], place[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, Toast.ABOVE_MIDDLE)
    end
end

-- Where a drag left it; the game would keep the place of a named frame itself, so that is
-- turned off and the setting keeps it instead. Let go after its time, it closes
local function SavePlace(f)
    dragging = false
    f:StopMovingOrSizing()
    if f.SetUserPlaced then f:SetUserPlaced(false) end
    local point, _, relativePoint, x, y = f:GetPoint(1)
    if point then
        ns.Database:SetSetting(Toast.PLACE_SETTING, { point, relativePoint or point, x or 0, y or 0 })
    end
    if expired then Toast:Decline() end
end

-- A frame of `size` px lines in `color` around `f`
local function Outline(f, color, alpha, size)
    local sides = {
        { "TOPLEFT", "TOPRIGHT", nil, size }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, size },
        { "TOPLEFT", "BOTTOMLEFT", size, nil }, { "TOPRIGHT", "BOTTOMRIGHT", size, nil },
    }
    for _, side in ipairs(sides) do
        local line = f:CreateTexture(nil, "OVERLAY")
        line:SetColorTexture(color[1], color[2], color[3], alpha)
        line:SetPoint(side[1])
        line:SetPoint(side[2])
        if side[3] then line:SetWidth(side[3]) else line:SetHeight(side[4]) end
    end
end

local function PaperText(paper, role, size, color, relative, y)
    local fs = ns.Theme.Text(paper, role, size, color)
    fs:SetPoint("TOP", relative or paper, relative and "BOTTOM" or "TOP", 0, y)
    fs:SetWidth(Toast.WIDTH - 30)
    fs:SetJustifyH("CENTER")
    return fs
end

-- The poster, made once: the parchment (its burnt rim sets it off from the game world)
-- with the pin, heading, name, the red stamp between the two players, and a thin X in
-- the ink of the text (WANTED red under the mouse, clear of the burnt corner); under it
-- one see-through button with a gold edge, its label moved right for the icon
local function Create()
    local Theme, C = ns.Theme, ns.Theme.COLORS
    local f = CreateFrame("Frame", "HeadHunterToast", UIParent)
    f:SetSize(Toast.WIDTH, Toast.PAPER_HEIGHT + 8 + Toast.BUTTON_HEIGHT)
    f:SetFrameStrata(Toast.STRATA)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        dragging = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", SavePlace)

    local paper = CreateFrame("Frame", nil, f)
    paper:SetPoint("TOPLEFT")
    paper:SetPoint("TOPRIGHT")
    paper:SetHeight(Toast.PAPER_HEIGHT)
    local bg = paper:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(Theme.TEXTURES.poster)
    bg:SetAllPoints(paper)
    local pin = paper:CreateTexture(nil, "ARTWORK")
    pin:SetTexture(Theme.TEXTURES.pin)
    pin:SetSize(14, 14)
    pin:SetPoint("TOP", 0, -6)

    f.heading = PaperText(paper, "western", 30, "wanted", nil, -22)
    local rule = paper:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(C.parchmentText[1], C.parchmentText[2], C.parchmentText[3], 0.3)
    rule:SetSize(Toast.WIDTH - 50, 1)
    rule:SetPoint("TOP", f.heading, "BOTTOM", 0, -6)
    f.title = PaperText(paper, "western", 20, "parchmentText", rule, -10)
    f.titleInfo = PaperText(paper, "bold", 13, "parchmentText", f.title, -4)

    local stamp = CreateFrame("Frame", nil, paper)
    f.stampBox = stamp
    stamp:SetSize(Toast.WIDTH - 50, 44)
    stamp:SetPoint("TOP", f.titleInfo, "BOTTOM", 0, -12)
    stamp:SetFrameLevel(paper:GetFrameLevel() + 2)
    Outline(stamp, C.wanted, 0.9, 3)
    f.stamp = Theme.Text(stamp, "western", 32, "wanted")
    f.stamp:SetPoint("CENTER", 0, 0)
    f.stamp:SetAlpha(0.95)
    f.text = PaperText(paper, "bold", 13, "parchmentText", stamp, -12)
    f.textInfo = PaperText(paper, "bold", 13, "parchmentText", f.text, -4)

    local close = CreateFrame("Button", nil, paper)
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -16, -16)
    local mark = close:CreateTexture(nil, "ARTWORK")
    mark:SetTexture(Theme.TEXTURES.close)
    mark:SetSize(12, 12)
    mark:SetPoint("CENTER")
    mark:SetVertexColor(C.parchmentText[1], C.parchmentText[2], C.parchmentText[3], 0.7)
    close:SetScript("OnClick", function() Toast:Decline() end)
    close:SetScript("OnEnter", function() mark:SetVertexColor(C.wanted[1], C.wanted[2], C.wanted[3], 1) end)
    close:SetScript("OnLeave", function()
        mark:SetVertexColor(C.parchmentText[1], C.parchmentText[2], C.parchmentText[3], 0.7)
    end)

    f.accept = Theme.Button(f, "", "outline", Toast.WIDTH - 60, Toast.BUTTON_HEIGHT)
    f.accept:SetPoint("TOP", paper, "BOTTOM", 0, -8)
    f.accept:SetScript("OnClick", function() Toast:Accept() end)
    local label = f.accept:GetFontString()
    f.icon = f.accept:CreateTexture(nil, "OVERLAY")
    f.icon:SetSize(22, 22)
    if label then
        label:SetPoint("CENTER", 12, 0)
        f.icon:SetPoint("RIGHT", label, "LEFT", -6, 0)
    end

    Theme.ApplyScale(f)
    f:Hide()
    return f
end

function Toast:Show(notice)
    local Theme = ns.Theme
    frame = frame or Create()
    local placing = current ~= nil and current.sample and frame:IsShown()
    current = notice
    local width = self.WIDTH - 30
    Theme.FitText(frame.heading, notice.heading or "", "western", 30, width, 16)
    Theme.FitText(frame.title, notice.title or "", "western", 20, width, 12)
    frame.titleInfo:SetText(notice.titleInfo or "")
    frame.text:SetText(notice.text or "")
    frame.textInfo:SetText(notice.textInfo or "")
    Theme.FitText(frame.stamp, notice.stamp or "", "western", 32, self.WIDTH - 70, 16)
    frame.stampBox:SetShown(notice.stamp ~= nil)
    frame.accept:SetText(notice.accept or "")
    frame.accept:SetShown(notice.accept ~= nil)
    frame.icon:SetTexture(notice.icon)
    frame.icon:SetShown(notice.icon ~= nil)
    local seconds = notice.seconds or self.SECONDS
    expired = false
    shownCount = shownCount + 1
    local shown = shownCount
    C_Timer.After(seconds, function()
        if shown ~= shownCount or not current then return end
        expired = true
        if not dragging then Toast:Decline() end
    end)
    frame:SetFrameStrata(placing and Toast.SAMPLE_STRATA or Toast.STRATA)
    Anchor(frame)
    frame:Show()
    return frame
end

-- A made-up poster over the options page, to drag where the real ones should show. A real
-- poster on show is not replaced: it comes over the options page to be dragged instead; a
-- real one that comes while the sample is on show stays over it too
function Toast:Sample()
    if self:IsShown() and not current.sample then
        frame:SetFrameStrata(self.SAMPLE_STRATA)
        return frame
    end
    local L = ns.L
    self:Show({
        heading = L.POSTER_WANTED,
        title = L.POSTER_SAMPLE_TITLE,
        stamp = L.GLASS_STAMP,
        text = L.POSTER_SAMPLE_TEXT,
        icon = ns.JusticeAlerts.GLASS_ICON,
        accept = OKAY or "OK",
        seconds = self.SAMPLE_SECONDS,
        sample = true,
    })
    frame:SetFrameStrata(self.SAMPLE_STRATA)
    return frame
end

function Toast:ResetPlace()
    ns.Database:SetSetting(self.PLACE_SETTING, false)
    if frame then Anchor(frame) end
end

local function Close(handler)
    local notice = current
    current, expired = nil, false
    if dragging and frame then frame:StopMovingOrSizing() end
    dragging = false
    if frame then frame:Hide() end
    if notice and notice[handler] then notice[handler]() end
end

function Toast:Accept() Close("onAccept") end
function Toast:Decline() Close("onDecline") end
function Toast:Hide() Close(nil) end

function Toast:IsShown()
    return frame ~= nil and frame:IsShown() and current ~= nil
end

-- What is on show (tests): { title, text, ... } or nil
function Toast:Current()
    return current
end

-- Leaving the world for an instance closes it, as the alerts' queue is dropped there
ns.Events:Register("HH_SUSPEND_CHANGED", function(_, suspended)
    if suspended then Toast:Hide() end
end, "Toast")

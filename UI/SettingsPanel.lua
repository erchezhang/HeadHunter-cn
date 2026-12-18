-- HH-063: HeadHunter's page in the game options (Esc > Options > AddOns), instead of
-- /hh commands. /hh options (or the Options button in the main window) opens it.
--
-- The page is our own frame with plain widgets (checkboxes, a dropdown per choice, -/+
-- buttons) so it looks and works the same on both clients; only its registration
-- differs: the Settings API canvas category where it exists (as GudaBags does), else
-- the older InterfaceOptions panel list.
--
-- SettingsPanel.OPTIONS with Get/Set is the pure part (tested offline). Every change
-- goes through Database:SetSetting, so the modules that listen to
-- HH_SETTING_CHANGED react at once (map pins, WANTED recompute, ...).

local addonName, ns = ...
local L = ns.L

local SettingsPanel = ns:RegisterModule("SettingsPanel", {})

local OWNER = "SettingsPanel"

-- Tabs (author, 2026-10-05): General (alerts, HeadHunter Sync, rules) and Display; PvP
-- (author, 2026-11-29): the PvP areas' alerts, map marks and invite whisper; Raise a glass
-- (HH-171, author 2026-12-01): the glass poster and the glasses to our catches
SettingsPanel.PAGES = {
    { id = "general", label = "SET_TAB_GENERAL" },
    { id = "display", label = "SET_TAB_DISPLAY" },
    { id = "pvp", label = "SET_TAB_PVP" },
    { id = "glass", label = "SET_TAB_GLASS" },
}

-- kind: "toggle" | "choice" | "number" | "text" | "buttons" (a label and buttons, each
-- { label, click }, that change no setting); path: Database setting path; tipArgs: the
-- values the tip's format codes take. A section
-- starts a block of its page; the options after it belong to that page. enabledBy: the
-- toggle that must be on for the option to be changed. A text option shows default() when
-- unset, and saves nothing (back to the default) when cleared or set to it
SettingsPanel.OPTIONS = {
    { section = "SET_SECTION_ALERTS", page = "general" },
    { key = "alerts", kind = "toggle", path = "alerts.enabled", label = "SET_ALERTS", tip = "SET_ALERTS_TIP" },
    { key = "sound", kind = "toggle", path = "alerts.sound", label = "SET_SOUND", tip = "SET_SOUND_TIP" },
    { key = "popups", kind = "toggle", path = "alerts.popups", label = "SET_POPUPS", tip = "SET_POPUPS_TIP" },
    { key = "range", kind = "choice", path = "alerts.range", label = "SET_RANGE", tip = "SET_RANGE_TIP",
        choices = { "adjacent", "continent" } },
    { key = "shame", kind = "toggle", path = "alerts.shame", label = "SET_SHAME", tip = "SET_SHAME_TIP" },
    { key = "vendetta", kind = "toggle", path = "alerts.vendetta", label = "SET_VENDETTA", tip = "SET_VENDETTA_TIP" },
    { key = "duelSpots", kind = "toggle", path = "alerts.duelSpots", label = "SET_DUEL_SPOTS", tip = "SET_DUEL_SPOTS_TIP" },
    { section = "SET_SECTION_SYNC", page = "general" },
    -- HH-132: needs HeadHunter Sync, which uploads and deletes the pictures
    { key = "screenshots", kind = "toggle", path = "screenshots", label = "SET_SCREENSHOTS", tip = "SET_SCREENSHOTS_TIP",
        available = function() return ns.Screenshots.SyncInstalled() end, unavailable = "SET_NEEDS_SYNC" },
    { key = "relay", kind = "toggle", path = "relay", label = "SET_RELAY", tip = "SET_RELAY_TIP" },
    { section = "SET_SECTION_RULES", page = "general" },
    { key = "serial", kind = "number", path = "serialKillerWindowMin", min = 5, max = 15, step = 1,
        label = "SET_SERIAL", tip = "SET_SERIAL_TIP" },
    { section = "SET_SECTION_DISPLAY", page = "display" },
    { key = "mapPins", kind = "toggle", path = "mapPins", label = "SET_MAP", tip = "SET_MAP_TIP" },
    { key = "tooltip", kind = "toggle", path = "tooltip", label = "SET_TOOLTIP", tip = "SET_TOOLTIP_TIP" },
    { key = "organizerMarks", kind = "toggle", path = "organizerMarks", label = "SET_ORGANIZER_MARKS",
        tip = "SET_ORGANIZER_MARKS_TIP" },
    { key = "wantedMarks", kind = "toggle", path = "wantedMarks", label = "SET_WANTED_MARKS", tip = "SET_WANTED_MARKS_TIP" },
    { key = "shameMarks", kind = "toggle", path = "shameMarks", label = "SET_SHAME_MARKS", tip = "SET_SHAME_MARKS_TIP" },
    { key = "bountyMarks", kind = "toggle", path = "bountyMarks", label = "SET_BOUNTY_MARKS", tip = "SET_BOUNTY_MARKS_TIP" },
    { key = "vendettaMarks", kind = "toggle", path = "vendettaMarks", label = "SET_VENDETTA_MARKS",
        tip = "SET_VENDETTA_MARKS_TIP" },
    { key = "minimap", kind = "toggle", path = "minimap.hidden", invert = true, label = "SET_MINIMAP",
        tip = "SET_MINIMAP_TIP" },
    -- PvP areas: how far their alerts and map marks reach, the map's areas and the invite
    -- whisper (author, 2026-11-29: a far Battle is marked on the map but not alerted)
    { section = "SET_SECTION_PVP", page = "pvp" },
    { key = "hotspotContinent", kind = "choice", path = "alerts.hotspotContinent", label = "SET_HOTSPOT_CONTINENT",
        tip = "SET_HOTSPOT_CONTINENT_TIP", choices = { "battle", "warzone", "greatwar", "never" },
        tipArgs = function() return ns.Hotspots.GREAT_WAR_SIDE, ns.Hotspots.GREAT_WAR_HOLD / 60 end },
    { key = "hotspotMapContinent", kind = "choice", path = "hotspotMapContinent", label = "SET_HOTSPOT_MAP_CONTINENT",
        tip = "SET_HOTSPOT_MAP_CONTINENT_TIP", choices = { "skirmish", "battle", "warzone", "greatwar", "never" } },
    -- HH-163: the map and the alerts take a zone's hottest 1 to 3 PvP areas
    { key = "hotspotsPerZone", kind = "number", path = "hotspotsPerZone", min = 1, max = ns.Hotspots.MAX_AREAS, step = 1,
        format = "SET_AREAS_VALUE", label = "SET_AREAS", tip = "SET_AREAS_TIP" },
    -- HH-164: how long a PvP area stays on the map after the last fight in it
    { key = "hotspotMapMinutes", kind = "number", path = "hotspotMapMinutes", min = ns.Hotspots.MAP_MINUTES_MIN,
        max = ns.Hotspots.MAP_MINUTES_MAX, step = 1, format = "SET_MINUTES", label = "SET_AREA_TIME", tip = "SET_AREA_TIME_TIP" },
    -- HH-170: a popup for a fight near us, and how near
    { key = "nearFights", kind = "toggle", path = "alerts.nearFights", label = "SET_NEAR", tip = "SET_NEAR_TIP" },
    { key = "nearYards", kind = "number", path = "alerts.nearYards", min = ns.Hotspots.NEAR_MIN, max = ns.Hotspots.NEAR_MAX,
        step = ns.Hotspots.NEAR_STEP, format = "SET_YARDS", label = "SET_NEAR_YARDS", tip = "SET_NEAR_YARDS_TIP",
        enabledBy = "nearFights" },
    { key = "whisper", kind = "toggle", path = "alerts.whisperInvite", label = "SET_WHISPER", tip = "SET_WHISPER_TIP" },
    { key = "whisperText", kind = "text", path = "alerts.whisperText", label = "SET_WHISPER_TEXT", tip = "SET_WHISPER_TEXT_TIP",
        enabledBy = "whisper", maxBytes = ns.Invites.TEXT_MAX,
        clean = function(text) return ns.Invites.Clean(text) end, default = function() return L.INVITE_WHISPER end },
    -- HH-171: the glass poster (where it shows, its cheer) and the glasses to our catches
    { section = "SET_SECTION_GLASS_POSTER", page = "glass" },
    { key = "glassPopup", kind = "toggle", path = "alerts.glassPopup", label = "SET_GLASS_POPUP", tip = "SET_GLASS_POPUP_TIP" },
    { key = "glassGap", kind = "number", path = "alerts.glassPopupGap", min = 3, max = 15, step = 1, format = "SET_MINUTES",
        label = "SET_GLASS_GAP", tip = "SET_GLASS_GAP_TIP", enabledBy = "glassPopup" },
    { key = "posterPlace", kind = "buttons", label = "SET_POSTER_PLACE", tip = "SET_POSTER_PLACE_TIP", enabledBy = "glassPopup",
        buttons = { { label = "SET_POSTER_MOVE", click = function() ns.Toast:Sample() end },
            { label = "SET_POSTER_RESET", click = function() ns.Toast:ResetPlace() end } } },
    { key = "glassPopupSound", kind = "toggle", path = "alerts.glassPopupSound", label = "SET_GLASS_POPUP_SOUND",
        tip = "SET_GLASS_POPUP_SOUND_TIP", enabledBy = "glassPopup" },
    { section = "SET_SECTION_GLASS_MINE", page = "glass" },
    { key = "glassThanks", kind = "toggle", path = "alerts.glassThanks", label = "SET_GLASS_THANKS", tip = "SET_GLASS_THANKS_TIP" },
    { key = "glassThanksSound", kind = "toggle", path = "alerts.glassThanksSound", label = "SET_GLASS_THANKS_SOUND",
        tip = "SET_GLASS_THANKS_SOUND_TIP", enabledBy = "glassThanks" },
}

-- The page an option or section is on: its section's page
function SettingsPanel.PageOf(key)
    local page
    for _, option in ipairs(SettingsPanel.OPTIONS) do
        page = option.page or page
        if option.key == key or option.section == key then return page end
    end
    return nil
end

function SettingsPanel.Option(key)
    for _, option in ipairs(SettingsPanel.OPTIONS) do
        if option.key == key then return option end
    end
    return nil
end

-- false when the option needs something this player does not have (option.available),
-- or its enabledBy toggle is off
function SettingsPanel.Available(option)
    if option.enabledBy and not SettingsPanel.Get(SettingsPanel.Option(option.enabledBy)) then return false end
    return option.available == nil or option.available() == true
end

function SettingsPanel.Get(option)
    local value = ns.Database:GetSetting(option.path)
    if option.invert then return not value end
    if option.kind == "toggle" then return value ~= false end
    if option.kind == "text" then return option.clean(value) or option.default() end
    return value
end

function SettingsPanel.Set(option, value)
    if option.kind == "number" then
        value = math.max(option.min, math.min(option.max, math.floor(tonumber(value) or option.min)))
    elseif option.kind == "choice" then
        local valid = false
        for _, choice in ipairs(option.choices) do valid = valid or choice == value end
        if not valid then return false end
    elseif option.kind == "text" then
        value = option.clean(value)
        if value == option.default() then value = nil end
    elseif option.invert then
        value = not value
    end
    ns.Database:SetSetting(option.path, value)
    return true
end

-------------------------------------------------
-- Page
-------------------------------------------------

local panel
local host           -- the page the widgets are built on
local pages, tabs = {}, {} -- page id -> frame, page id -> its tab button
local widgets = {}   -- key -> { refresh = function() }

local function ShowTip(owner, option)
    if not (GameTooltip and option.tip) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(L[option.label])
    local tip = option.tipArgs and string.format(L[option.tip], option.tipArgs()) or L[option.tip]
    GameTooltip:AddLine(tip, 1, 1, 1, true)
    GameTooltip:Show()
end

local function HideTip()
    if GameTooltip then GameTooltip:Hide() end
end

local function Label(parent, text, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetText(text)
    return fs
end

local function AddToggle(option, y)
    local check = CreateFrame("CheckButton", nil, host, "UICheckButtonTemplate")
    check:SetPoint("TOPLEFT", 20, y)
    local label = Label(host, L[option.label])
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
    local note = option.unavailable and Label(host, L[option.unavailable], "GameFontDisableSmall")
    if note then note:SetPoint("LEFT", label, "RIGHT", 8, 0) end
    check:SetScript("OnClick", function(self)
        SettingsPanel.Set(option, self:GetChecked() and true or false)
    end)
    check:SetScript("OnEnter", function(self) ShowTip(self, option) end)
    check:SetScript("OnLeave", HideTip)
    widgets[option.key] = { refresh = function()
        local available = SettingsPanel.Available(option)
        check:SetChecked(available and SettingsPanel.Get(option))
        if available then check:Enable() else check:Disable() end
        label:SetFontObject(available and "GameFontHighlight" or "GameFontDisable")
        if note then note:SetShown(not available) end
    end }
    return y - 28
end

-- A choice as a dropdown (ns.Select: the game's own, like the options of other addons;
-- author, 2026-11-29), each choice worded by SET_CHOICE_<CHOICE>. The dropdown sits at the
-- page's right edge and the label wraps before it, so a long label is never covered
local function AddChoice(option, y)
    local label = Label(host, L[option.label])
    local choices = {}
    for i, choice in ipairs(option.choices) do
        choices[i] = { value = choice, label = L["SET_CHOICE_" .. choice:upper()] }
    end
    local select = ns.Select.Create(host, { width = SettingsPanel.CHOICE_WIDTH, options = choices,
        get = function() return SettingsPanel.Get(option) end,
        set = function(value) SettingsPanel.Set(option, value) end })
    select:SetPoint("TOPRIGHT", host, "TOPRIGHT", -SettingsPanel.CHOICE_RIGHT, y + 2)
    label:SetPoint("TOPLEFT", 26, y - 6)
    label:SetPoint("RIGHT", select, "LEFT", -12, 0)
    label:SetJustifyH("LEFT")
    local dropdown = select.dropdown
    if dropdown.HookScript then
        dropdown:HookScript("OnEnter", function(self) ShowTip(self, option) end)
        dropdown:HookScript("OnLeave", HideTip)
    end
    widgets[option.key] = { refresh = function() select:Refresh() end }
    return y - 32
end

-- Texts and buttons greyed out while the option cannot be changed (SettingsPanel.Available)
local function Grey(option, texts, buttons)
    local available = SettingsPanel.Available(option)
    for _, text in ipairs(texts) do text:SetFontObject(available and "GameFontHighlight" or "GameFontDisable") end
    for _, button in ipairs(buttons) do
        if available then button:Enable() else button:Disable() end
    end
end

local function AddNumber(option, y)
    local label = Label(host, L[option.label])
    label:SetPoint("TOPLEFT", 26, y - 6)
    local minus = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
    minus:SetSize(24, 22)
    minus:SetPoint("TOPLEFT", 220, y)
    minus:SetText("-")
    local value = Label(host, "", "GameFontHighlight")
    value:SetPoint("LEFT", minus, "RIGHT", 10, 0)
    value:SetWidth(60)
    local plus = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
    plus:SetSize(24, 22)
    plus:SetPoint("LEFT", value, "RIGHT", 10, 0)
    plus:SetText("+")
    local function Step(delta)
        SettingsPanel.Set(option, (SettingsPanel.Get(option) or option.min) + delta)
        widgets[option.key].refresh()
    end
    minus:SetScript("OnClick", function() Step(-option.step) end)
    plus:SetScript("OnClick", function() Step(option.step) end)
    for _, b in ipairs({ minus, plus }) do
        b:SetScript("OnEnter", function(self) ShowTip(self, option) end)
        b:SetScript("OnLeave", HideTip)
    end
    widgets[option.key] = { refresh = function()
        value:SetText(string.format(L[option.format or "SET_MINUTES"], SettingsPanel.Get(option) or option.min))
        Grey(option, { label, value }, { minus, plus })
    end }
    return y - 30
end

-- A label and its buttons side by side, where the -/+ of a number are
local function AddButtons(option, y)
    local label = Label(host, L[option.label])
    label:SetPoint("TOPLEFT", 26, y - 6)
    local previous
    local buttons = {}
    for _, spec in ipairs(option.buttons) do
        local button = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
        button:SetText(L[spec.label])
        local text = button.GetFontString and button:GetFontString()
        button:SetSize(math.max(SettingsPanel.BUTTON_WIDTH, ((text and text:GetStringWidth()) or 0) + 24), 22)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 8, 0)
        else
            button:SetPoint("TOPLEFT", 220, y)
        end
        button:SetScript("OnClick", spec.click)
        button:SetScript("OnEnter", function(self) ShowTip(self, option) end)
        button:SetScript("OnLeave", HideTip)
        previous = button
        buttons[#buttons + 1] = button
    end
    widgets[option.key] = { refresh = function() Grey(option, { label }, buttons) end }
    return y - 30
end

-- A text box under its toggle: Enter or leaving it saves, Escape puts the saved text back.
-- It takes option.maxBytes bytes, as the game's own chat box does (SetMaxBytes counts the
-- closing zero byte too), so a long Russian or Chinese text stops where the game would
local function AddText(option, y)
    local box = CreateFrame("EditBox", nil, host, "InputBoxTemplate")
    box:SetSize(SettingsPanel.TEXT_WIDTH, 20)
    box:SetPoint("TOPLEFT", 58, y + 2)
    box:SetAutoFocus(false)
    box:SetMaxBytes((option.maxBytes or 255) + 1)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText(SettingsPanel.Get(option))
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        SettingsPanel.Set(option, self:GetText())
        widgets[option.key].refresh()
    end)
    box:SetScript("OnEnter", function(self) ShowTip(self, option) end)
    box:SetScript("OnLeave", HideTip)
    widgets[option.key] = { refresh = function()
        local available = SettingsPanel.Available(option)
        if not box:HasFocus() then
            box:SetText(SettingsPanel.Get(option))
            box:SetCursorPosition(0)
        end
        box:SetEnabled(available)
        if available then box:SetTextColor(1, 1, 1) else box:SetTextColor(0.5, 0.5, 0.5) end
    end }
    return y - 30
end

local function CreatePanel()
    panel = CreateFrame("Frame", "HeadHunterSettingsPanel", UIParent)
    panel.name = L.WINDOW_TITLE
    panel:Hide()
    local title = Label(panel, L.WINDOW_TITLE, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    local version = Label(panel, "v" .. tostring(ns.version), "GameFontDisableSmall")
    version:SetPoint("LEFT", title, "RIGHT", 8, 0)

    -- Text tabs like the game's own Game | AddOns: the chosen one gold and underlined
    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, SettingsPanel.TAB_LINE_ALPHA)
    divider:SetPoint("TOPLEFT", 16, -SettingsPanel.TAB_BOTTOM)
    divider:SetPoint("TOPRIGHT", -16, -SettingsPanel.TAB_BOTTOM)
    divider:SetHeight(1)
    local x = 16
    for _, page in ipairs(SettingsPanel.PAGES) do
        local tab = CreateFrame("Button", nil, panel)
        tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        tab.text:SetPoint("CENTER", 0, 1)
        tab.text:SetText(L[page.label])
        local width = (tab.text:GetStringWidth() or 60) + 2 * SettingsPanel.TAB_PADDING
        tab:SetSize(width, SettingsPanel.TAB_HEIGHT)
        tab:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", x, -SettingsPanel.TAB_BOTTOM)
        x = x + width + SettingsPanel.TAB_GAP
        local hover = tab:CreateTexture(nil, "HIGHLIGHT")
        hover:SetColorTexture(1, 1, 1, SettingsPanel.TAB_HOVER_ALPHA)
        hover:SetAllPoints(tab)
        tab.underline = tab:CreateTexture(nil, "OVERLAY")
        tab.underline:SetColorTexture(1, 0.82, 0, 1)
        tab.underline:SetPoint("BOTTOMLEFT", 0, 0)
        tab.underline:SetPoint("BOTTOMRIGHT", 0, 0)
        tab.underline:SetHeight(2)
        tab:SetScript("OnClick", function() SettingsPanel:ShowPage(page.id) end)
        tabs[page.id] = tab
        local frame = CreateFrame("Frame", nil, panel)
        frame:SetPoint("TOPLEFT", 0, -(SettingsPanel.TAB_BOTTOM + 6))
        frame:SetPoint("BOTTOMRIGHT")
        frame:Hide()
        pages[page.id] = frame
    end

    local y = {}
    for _, option in ipairs(SettingsPanel.OPTIONS) do
        if option.section then host = pages[option.page] end
        local top = y[host] or -6
        if option.section then
            local header = Label(host, L[option.section], "GameFontNormal")
            header:SetPoint("TOPLEFT", 16, top - 6)
            y[host] = top - 26
        elseif option.kind == "toggle" then
            y[host] = AddToggle(option, top)
        elseif option.kind == "choice" then
            y[host] = AddChoice(option, top)
        elseif option.kind == "number" then
            y[host] = AddNumber(option, top)
        elseif option.kind == "text" then
            y[host] = AddText(option, top)
        elseif option.kind == "buttons" then
            y[host] = AddButtons(option, top)
        end
    end
    for _, page in pairs(pages) do
        local hint = Label(page, L.SET_HINT, "GameFontDisableSmall")
        hint:SetPoint("TOPLEFT", 16, (y[page] or -6) - 16)
    end
    SettingsPanel:ShowPage(SettingsPanel.page)

    panel:SetScript("OnShow", function() SettingsPanel:Refresh() end)
    -- Old options frames call these
    panel.okay, panel.cancel, panel.default, panel.refresh = function() end, function() end, function() end,
        function() SettingsPanel:Refresh() end
    return panel
end

SettingsPanel.TEXT_WIDTH = 420
SettingsPanel.BUTTON_WIDTH = 80
SettingsPanel.CHOICE_WIDTH = 220
SettingsPanel.CHOICE_RIGHT = 24
SettingsPanel.TAB_HEIGHT = 28
SettingsPanel.TAB_BOTTOM = 76     -- the line under the tabs, from the top of the page
SettingsPanel.TAB_PADDING = 12
SettingsPanel.TAB_GAP = 4
SettingsPanel.TAB_HOVER_ALPHA = 0.08
SettingsPanel.TAB_LINE_ALPHA = 0.2
SettingsPanel.page = "general"

-- Show one tab's options; the tab on show is gold and underlined
function SettingsPanel:ShowPage(id)
    self.page = id
    for pageId, frame in pairs(pages) do
        if pageId == id then frame:Show() else frame:Hide() end
        local tab = tabs[pageId]
        if tab then
            tab.text:SetFontObject(pageId == id and "GameFontNormalLarge" or "GameFontHighlightLarge")
            tab.underline:SetShown(pageId == id)
        end
    end
end

function SettingsPanel:Refresh()
    for _, widget in pairs(widgets) do widget.refresh() end
end

-- Returns "settings", "interface" or nil
function SettingsPanel:Register()
    panel = panel or CreatePanel()
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, L.WINDOW_TITLE)
        if ok and category then
            pcall(Settings.RegisterAddOnCategory, category)
            self.category = category
            return "settings"
        end
    end
    if InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        return "interface"
    end
    return nil
end

-- Opens the page; in combat the game refuses to open it (ADDON_ACTION_BLOCKED, which pcall
-- does not catch), so it says to try after the fight instead.
function SettingsPanel:Open()
    if self.registered and InCombatLockdown and InCombatLockdown() then
        ns:Print(L.SET_COMBAT)
        return true
    end
    if self.registered == "settings" and Settings.OpenToCategory then
        local id = self.category.GetID and self.category:GetID() or self.category.ID
        pcall(Settings.OpenToCategory, id)
        return true
    end
    if self.registered == "interface" and InterfaceOptionsFrame_OpenToCategory then
        -- The old frame needs the call twice the first time it opens
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
        return true
    end
    return false
end

-- Keep the page in step with /hh commands while it is open
ns.Events:Register("HH_INITIALIZED", function()
    SettingsPanel.registered = SettingsPanel:Register()
    ns:Debug("Settings page:", tostring(SettingsPanel.registered))
    ns.Events:Register("HH_SETTING_CHANGED", function()
        if panel and panel:IsShown() then SettingsPanel:Refresh() end
    end, OWNER)
end, OWNER)

ns.SlashCommands:Register("options", function()
    if not SettingsPanel:Open() then ns:Print(L.SET_UNAVAILABLE) end
end, L.HELP_OPTIONS)

-- Gangs (Sync/Gangs.lua, HH-155): our actions are kept for HeadHunter Sync, invites go by
-- addon whisper with a popup to accept, and our gang comes from the website's download
-- with our unanswered actions laid over it. Made-up players only.

return function(T, H)
    local PVP = "4619"

    local function Settle()
        for _ = 1, 5 do H.Advance(1) end
    end

    -- The website's download with one gang on our world and our character's results
    local function Data(gangs, results)
        return {
            format_version = 1,
            forever_servers = { [PVP] = "pvp" },
            worlds = { ["forever|us|pvp"] = { generated_at = H.serverTime - 60, wanted = {},
                duels = { alliance = {}, horde = {} }, gangs = gangs or {} } },
            characters = { { world = "forever|us|pvp", name = "Vati Guda", deaths = {}, duels = {}, catches = {},
                gang_results = results or {} } },
        }
    end

    local function Boot(siteData, savedDB)
        local ns = H.Boot({ client = "forever", playerGUID = "Player-" .. PVP .. "-00ABCDEF", siteData = siteData,
            savedDB = savedDB })
        Settle()
        return ns
    end

    local function Whispers(code)
        local found = {}
        for _, m in ipairs(H.sent) do
            if m.chatType == "WHISPER" and m.message:find(code, 1, true) then found[#found + 1] = m end
        end
        return found
    end

    local function Gang(name, leader, members)
        local list = {}
        for _, member in ipairs(members) do list[#list + 1] = { name = member, faction = "alliance", class = "rogue" } end
        return { id = 1, name = name, faction = "alliance", leader = leader, members = list }
    end

    T.case("names: the website's rule", function()
        local ns = Boot()
        local G = ns.Gangs
        T.ok(G.ValidName("Black Hand"), "letters and a space")
        T.ok(G.ValidName("  Dalton's   Riders "), "cleaned first")
        T.ok(not G.ValidName("X!"), "too short and a sign")
        T.ok(not G.ValidName("-Dash"), "starts with a sign")
        T.ok(not G.ValidName(string.rep("a", 25)), "too long")
        T.ok(G.ValidName("Банда Волков"), "any alphabet")
        T.eq(G.CleanName("  Black   Hand "), "Black Hand", "single spaces")
    end)

    T.case("create: kept for Sync and shown as waiting until the website answers", function()
        local ns = Boot()
        H.Slash("gang create Black Hand")
        local actions = ns.Gangs:Actions()
        T.eq(#actions, 1, "one action")
        T.eq(actions[1].kind, "create", "create")
        T.eq(actions[1].name, "Black Hand", "name")
        T.eq(actions[1].by, "Vati Guda", "by our character")
        local gang = ns.Gangs:Mine()
        T.eq(gang.name, "Black Hand", "our gang")
        T.ok(gang.pending, "waiting for Sync")
        T.ok(ns.Gangs:IsLeader(gang), "we lead it")
        H.Slash("gang create Red Fang")
        T.ok(H.Printed("already"), "one gang at a time")
        T.eq(#ns.Gangs:Actions(), 1, "nothing more kept")
    end)

    T.case("the website's gang and our results: confirmed, refused with a reason, said once", function()
        local data = Data()
        local ns = Boot(data)
        H.Slash("gang create Black Hand")
        local uid = ns.Gangs:Actions()[1].uid
        data.worlds["forever|us|pvp"].gangs = { Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }
        ns.SiteData:Load()
        local gang = ns.Gangs:Mine()
        T.eq(gang.name, "Black Hand", "the website's gang")
        T.eq(#gang.members, 1, "our unanswered create still lays over it")

        data.characters[1].gang_results = { { uid = uid, kind = "create", status = "done", gang = "Black Hand" } }
        ns.SiteData:Load()
        gang = ns.Gangs:Mine()
        T.ok(not gang.pending, "confirmed")
        T.eq(#gang.members, 2, "the website's members")
        T.eq(ns.Gangs:Of("Tobin Ashford"), "Black Hand", "another player's gang")

        H.printed = {}
        ns.Gangs:TellResults()
        T.ok(H.Printed("confirmed"), "said")
        H.printed = {}
        ns.Gangs:TellResults()
        T.ok(not H.Printed("confirmed"), "said once")
    end)

    T.case("a refusal says why and the gang is gone", function()
        local data = Data()
        local ns = Boot(data)
        H.Slash("gang create Black Hand")
        local uid = ns.Gangs:Actions()[1].uid
        data.characters[1].gang_results = { { uid = uid, kind = "create", status = "refused", reason = "name_taken" } }
        ns.SiteData:Load()
        T.eq(ns.Gangs:Mine(), nil, "no gang")
        ns.Gangs:TellResults()
        T.ok(H.Printed("taken"), "the reason")
    end)

    T.case("invite: a whisper and a kept action; the answer is said", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        H.sent = {}
        H.Slash("gang invite Tobin Ashford")
        Settle()
        local sent = Whispers("i;Black Hand")
        T.eq(#sent, 1, "one invite whisper")
        T.eq(sent[1].target, "Tobin Ashford", "to them")
        local actions = ns.Gangs:Actions()
        T.eq(actions[#actions].kind, "invite", "kept")
        T.eq(actions[#actions].player, "Tobin Ashford", "who")
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "a" }), "Tobin Ashford")
        T.ok(H.Printed("accepted"), "the accept is said")
    end)

    T.case("invite: the gang takes up to 20 members", function()
        local members = { "Vati Guda" }
        for i = 1, 19 do members[#members + 1] = "Member" .. i .. " Test" end
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", members) }))
        H.printed = {}
        H.Slash("gang invite One Toomany")
        T.ok(H.Printed("full %(20"), "full at 20")
        local room = { "Vati Guda" }
        for i = 1, 18 do room[#room + 1] = "Member" .. i .. " Test" end
        ns = Boot(Data({ Gang("Black Hand", "Vati Guda", room) }))
        H.printed = {}
        H.Slash("gang invite One More")
        T.ok(not H.Printed("full"), "room for the twentieth")
    end)

    T.case("invite: only the leader, at most 5 a minute", function()
        local ns = Boot(Data({ Gang("Black Hand", "Tobin Ashford", { "Tobin Ashford", "Vati Guda" }) }))
        H.Slash("gang invite Rowan Fairhill")
        T.ok(H.Printed("leader"), "not the leader")

        ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        for i = 1, 6 do H.Slash("gang invite Player" .. i .. " Test") end
        local invites = 0
        for _, action in ipairs(ns.Gangs:Actions()) do
            if action.kind == "invite" then invites = invites + 1 end
        end
        T.eq(invites, 5, "five, then wait")
    end)

    T.case("an invite to us: the popup, accept kept and answered", function()
        local ns = Boot()
        H.popups, H.sent = {}, {}
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "i;Black Hand" }), "Kira Dawnblade")
        T.eq(#H.popups, 1, "a popup")
        T.ok(H.popups[1].text:find("Black Hand", 1, true), "names the gang")
        StaticPopupDialogs[ns.Gangs.POPUP].OnAccept()
        Settle()
        local action = ns.Gangs:Actions()[1]
        T.eq(action.kind, "accept", "accept kept")
        T.eq(action.leader, "Kira Dawnblade", "the inviter")
        T.eq(#Whispers("a"), 1, "answered")
        T.eq(ns.Gangs:Mine().name, "Black Hand", "waiting to join")
        T.ok(H.Printed("/gang hello"), "told how to write in gang chat")
    end)

    T.case("an invite to us is declined quietly when off, when in a gang, or on Classic Era", function()
        local ns = Boot()
        ns.Database:SetSetting("gangInvites", false)
        H.popups, H.sent = {}, {}
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "i;Black Hand" }), "Kira Dawnblade")
        Settle()
        T.eq(#H.popups, 0, "no popup when off")
        T.eq(#Whispers("d"), 1, "declined")

        local era = H.Boot({ client = "era" })
        H.Slash("gang create Black Hand")
        T.ok(H.Printed("WoW Forever"), "Forever only")
        T.eq(#era.Gangs:Actions(), 0, "nothing kept on Classic Era")
    end)

    T.case("leave, kick and lead: the leader's, kept for Sync", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        H.Slash("gang kick Rowan Fairhill")
        T.ok(H.Printed("not in your gang"), "only members")
        H.Slash("gang lead Tobin Ashford")
        H.Slash("gang leave")
        local kinds = {}
        for _, action in ipairs(ns.Gangs:Actions()) do kinds[#kinds + 1] = action.kind end
        T.eq(table.concat(kinds, ","), "lead,leave", "kept in order")
        T.eq(ns.Gangs:Mine(), nil, "out once we left")
        T.noErrors()
    end)

    T.case("tooltip: a gang member's gang on any player", function()
        local ns = Boot(Data({ Gang("Black Hand", "Tobin Ashford", { "Tobin Ashford" }) }))
        H.units.target = { name = "Tobin Ashford", isPlayer = true, faction = "Alliance", class = "WARRIOR" }
        local line = ns.TooltipLine.GangLine("target")
        T.ok(line and line[1]:find("Black Hand", 1, true), "Gang: Black Hand")
        H.units.target = { name = "Rowan Fairhill", isPlayer = true, faction = "Alliance" }
        T.eq(ns.TooltipLine.GangLine("target"), nil, "nothing for others")
    end)

    T.case("window: the Gang view lists the members, leader first", function()
        local ns = Boot(Data({ Gang("Black Hand", "Tobin Ashford", { "Vati Guda", "Tobin Ashford" }) }))
        local rows = ns.MainWindow.Rows("gang")
        T.eq(#rows, 2, "two members")
        T.eq(rows[1].plain, "Tobin Ashford", "the leader first")
        T.ok(rows[1].role:find("Leader", 1, true), "leader")
        ns.MainWindow:Toggle()
        ns.MainWindow:SelectSection("gang")
        local note = _G.HeadHunterMainFrame.gangNote
        T.ok(note.shown and note.shownText:find("HeadHunter Sync", 1, true), "the Sync note on the Gang tab")
        T.ok(not _G.HeadHunterMainFrame.count.shownText or not _G.HeadHunterMainFrame.count.shownText:find("HeadHunter Sync", 1, true),
            "not in the row count, where it ran out of the window")
        T.noErrors()
    end)

    T.case("Social window tab: on by default (off when turned off), our own tab after Raid that hides Blizzard's pages and never writes its tab state", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        _G.FriendsFrame = CreateFrame("Frame")
        FriendsFrame.hooks = {}
        FriendsFrame.HookScript = function(self, script, fn) self.hooks[script] = fn end
        FriendsFrame.Inset = CreateFrame("Frame")
        for _, i in ipairs({ 1, 3, 4 }) do
            local button = CreateFrame("Button")
            button.shown = i ~= 4
            local id = ({ [1] = 1, [3] = 2, [4] = 3 })[i]
            button.GetID = function() return id end
            button.hooks = {}
            button.HookScript = function(self, script, fn) self.hooks[script] = fn end
            _G["FriendsFrameTab" .. i] = button
        end
        _G.FriendsListFrame = CreateFrame("Frame")
        FriendsListFrame:Show()
        _G.RaidFrame = CreateFrame("Frame")
        RaidFrame:Show()
        RaidFrame.GetParent = function() return FriendsFrame end
        local looks = {}
        _G.PanelTemplates_SelectTab = function(button) looks[button] = "selected" end
        _G.PanelTemplates_DeselectTab = function(button) looks[button] = "deselected" end
        local hooked = {}
        _G.FriendsFrame_OnShow, _G.FriendsFrame_Update = function() end, function() end
        local secure = _G.hooksecurefunc
        _G.hooksecurefunc = function(name, fn) hooked[name] = fn end
        H.Slash("gang socialtab off")
        T.ok(not ns.SocialTab:Install(), "not when turned off")

        H.Slash("gang socialtab on")
        T.ok(ns.SocialTab:Install(), "added once on")
        _G.hooksecurefunc = secure
        local tab, panel = ns.SocialTab:Parts()
        T.ok(tab.point[2] == FriendsFrameTab3, "after Raid, the last tab on show; no tab 2, Quick Join hidden")
        T.eq(tab.point[4], 3, "the game's own gap between tabs")

        FriendsFrame.selectedTab = 2
        local title = CreateFrame("Frame")
        title.SetText = function(self, text) self.value = text end
        title.GetText = function(self) return self.value end
        title:SetText("Raid")
        FriendsFrame.GetTitleText = function() return title end
        local portrait = CreateFrame("Frame")
        local portraitChanged = false
        FriendsFrame.GetPortrait = function() return portrait end
        FriendsFrame.SetPortraitToAsset = function() portraitChanged = true end
        tab:GetScript("OnClick")()
        T.ok(not portraitChanged, "the game's portrait is never changed")
        T.eq(title.value, "Gang - Black Hand", "the window's title names our gang once the website confirmed it")
        T.ok(panel:IsShown(), "our page shows")
        T.ok(panel.note.shownText:find("HeadHunter Sync", 1, true), "the note that members need Sync for the ranking")
        T.ok(panel.note.point[2] == FriendsFrame, "the note sits on the window, not on the portrait the game moves")
        T.ok(panel.point[2] == FriendsFrame, "the list sits on the window, not on the inset the Raid page moves")
        T.ok(panel.lines[1].shownText:find("Interface\\WorldStateFrame\\ICONS-CLASSES", 1, true), "a class icon")
        T.ok(panel.lines[1].shownText:find("|cff", 1, true), "the name in its class colour")
        T.ok(panel.borders[1].shown and panel.borders[2].shown and not panel.borders[3].shown, "a border under each member")
        T.eq(looks[tab], "selected", "our tab looks selected")
        T.eq(looks[FriendsFrameTab3], "deselected", "Raid does not, though its id is 2 and its button Tab3")
        T.eq(looks[FriendsFrameTab1], "deselected", "nor Contacts")
        T.ok(not FriendsListFrame:IsShown(), "the friends list hidden")
        T.ok(not RaidFrame:IsShown(), "the Raid page hidden out of combat")
        T.eq(FriendsFrame.selectedTab, 2, "Blizzard's selected tab never written")
        T.eq(rawget(FriendsFrame, "numTabs"), nil, "nor its tab count")

        FriendsListFrame:Show()
        hooked.FriendsFrame_Update()
        T.ok(not FriendsListFrame:IsShown(), "a refresh of the window hides its page again while ours is open")

        FriendsFrameTab3.hooks.OnClick(FriendsFrameTab3)
        T.ok(not panel:IsShown(), "a click on Raid closes ours")
        T.eq(looks[tab], "deselected", "and our tab looks unselected")
        T.ok(FriendsListFrame:IsShown() and RaidFrame:IsShown(), "Raid was Blizzard's tab all along: its page comes back from us")
        T.eq(looks[FriendsFrameTab3], "selected", "and Raid looks selected")
        T.eq(title.value, "Raid", "and its title is back")

        FriendsFrame.selectedTab = 1
        RaidFrame:Hide()
        FriendsListFrame:Show()
        tab:GetScript("OnClick")()
        T.ok(panel:IsShown(), "ours again, opened from Contacts")
        FriendsFrame.selectedTab = 2
        RaidFrame:Show()
        title:SetText("Raid")
        hooked.FriendsFrame_Update()
        hooked.FriendsFrame_OnShow()
        FriendsFrameTab3.hooks.OnClick(FriendsFrameTab3)
        T.ok(not panel:IsShown(), "a click on Raid closes ours")
        T.ok(RaidFrame:IsShown(), "the Raid page the game showed during the click is back")
        T.ok(not FriendsListFrame:IsShown(), "the Contacts page stays hidden")
        T.eq(title.value, "Raid", "the game's new title is back")
        T.eq(looks[FriendsFrameTab3], "selected", "Raid looks selected")

        tab:GetScript("OnClick")()
        hooked.FriendsFrame_OnShow()
        T.ok(not panel:IsShown(), "reopening the window closes ours, and our icon with it")
        T.ok(not portraitChanged, "the game's portrait still untouched")
        T.noErrors()
    end)

    T.case("Social window of 1.60 (side tabs): our Gang tab under Blizzard's last, its page and title, Blizzard's state never written", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        local frame = CreateFrame("Frame")
        _G.SocialUIFrame = frame
        _G.SocialUIControl = { IsEnabled = function() return true end }
        frame.hooks = {}
        frame.HookScript = function(self, script, fn) self.hooks[script] = fn end
        frame.BattleNetBar = CreateFrame("Frame")
        frame.SetTitle = function(self, text) self.title = text end
        local function SideTab(tabType)
            local button = CreateFrame("Button")
            button.tabData = { tabType = tabType }
            button.SetChecked = function(self, checked) self.checked = checked end
            return button
        end
        local tabs = { [1] = SideTab(1), [6] = SideTab(6) }
        frame.availableTabData = { { tabType = 1 }, { tabType = 6 } }
        frame.GetTabByType = function(_, tabType) return tabs[tabType] end
        frame.FriendsList = CreateFrame("Frame")
        frame.RaidFrame = CreateFrame("Frame")
        frame.selectedTab = 1
        frame.activeContentFrame = frame.FriendsList
        frame.FriendsList:Show()
        frame.GetSelectedTab = function(self) return self.selectedTab end
        frame.RefreshTitle = function(self) self.title = ({ [1] = "Friends", [6] = "Raid" })[self.selectedTab] end
        frame.SelectTab = function(self, tabType)
            if self.selectedTab == tabType then return end
            self.selectedTab = tabType
            self:RefreshContentFrame()
            for t, button in pairs(tabs) do button:SetChecked(t == tabType) end
            self:RefreshTitle()
        end
        frame.RefreshContentFrame = function(self)
            local page = self.selectedTab == 6 and self.RaidFrame or self.FriendsList
            self.FriendsList:SetShown(page == self.FriendsList)
            self.RaidFrame:SetShown(page == self.RaidFrame)
            self.activeContentFrame = page
        end
        frame.RefreshTabs = function() end
        frame:RefreshTitle()

        H.Slash("gang socialtab off")
        T.ok(not ns.SocialTab:InstallSide(), "not when turned off")
        H.Slash("gang socialtab on")
        T.ok(ns.SocialTab:InstallSide(), "added once on")
        local tab, panel = ns.SocialTab:SideParts()
        T.ok(tab.point[2] == tabs[6] and tab.point[3] == "BOTTOMLEFT", "under Raid, Blizzard's last tab")
        T.eq(tab.point[5], -3, "with Blizzard's gap")
        T.eq(panel.rows, 20, "every member of a full gang at once")

        tab:GetScript("OnClick")()
        T.ok(panel:IsShown(), "our page shows")
        T.ok(not frame.FriendsList:IsShown(), "Blizzard's page hidden")
        T.eq(frame.title, "Gang - Black Hand", "our title")
        T.ok(not tabs[1].checked and not tabs[6].checked, "Blizzard's tabs look unselected")
        T.eq(frame.selectedTab, 1, "Blizzard's selected tab never written")
        T.ok(panel.lines[2].shownText:find("Tobin Ashford", 1, true), "the members")

        frame:SelectTab(1)
        T.ok(not panel:IsShown(), "a click on the tab Blizzard had selected closes ours")
        T.ok(frame.FriendsList:IsShown(), "and its page comes back from us")
        T.ok(tabs[1].checked, "and its tab looks selected")
        T.eq(frame.title, "Friends", "and its title")

        tab:GetScript("OnClick")()
        frame:SelectTab(6)
        T.ok(not panel:IsShown(), "a click on Raid closes ours")
        T.ok(frame.RaidFrame:IsShown() and not frame.FriendsList:IsShown(), "the Raid page shows")
        T.eq(frame.title, "Raid", "with its title")

        H.inCombat = true
        _G.InCombatLockdown = function() return true end
        tab:GetScript("OnClick")()
        T.ok(frame.RaidFrame:IsShown(), "in combat the Raid page is never hidden: our page covers it")
        T.ok(panel:IsShown(), "ours on top")
        _G.InCombatLockdown = function() return false end

        frame.hooks.OnHide(frame)
        T.ok(not panel:IsShown(), "closing the window closes ours")
        T.noErrors()
    end)

    T.case("Create gang: a popup asks for the name, then the usual checks; none when in a gang", function()
        local ns = Boot()
        H.popups = {}
        ns.Gangs:PromptCreate()
        T.eq(#H.popups, 1, "the name popup")
        T.eq(H.popups[1].which, ns.Gangs.CREATE_POPUP, "the create popup")
        T.ok(H.popups[1].text:find("headhunterwow.com/gangs", 1, true), "with the link to check taken names")
        local popup = { editBox = { GetText = function() return "  Black   Hand " end } }
        StaticPopupDialogs[ns.Gangs.CREATE_POPUP].OnAccept(popup)
        local action = ns.Gangs:Actions()[1]
        T.eq(action.kind, "create", "kept for Sync")
        T.eq(action.name, "Black Hand", "cleaned name")
        H.popups = {}
        ns.Gangs:PromptCreate()
        T.eq(#H.popups, 0, "no popup once in a gang")
        T.ok(H.Printed("already"), "said why")
        local bad = Boot()
        StaticPopupDialogs[bad.Gangs.CREATE_POPUP].OnAccept({ editBox = { GetText = function() return "X!" end } })
        T.eq(#bad.Gangs:Actions(), 0, "a bad name is refused")
    end)

    T.case("invite: the invited addon confirms at once; silence says not online or no HeadHunter", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        H.printed = {}
        H.Slash("gang invite Rowan Fairhill")
        H.Advance(ns.Gangs.ACK_WAIT + 1)
        T.ok(H.Printed("no HeadHunter"), "told when nobody answers")

        H.printed = {}
        H.Slash("gang invite Tobin Ashford")
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "r" }), "Tobin Ashford")
        H.Advance(ns.Gangs.ACK_WAIT + 1)
        T.ok(not H.Printed("no HeadHunter"), "their addon answered")
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "a" }), "Tobin Ashford")
        local names = {}
        for _, member in ipairs(ns.Gangs:Mine().members) do names[#names + 1] = member.key end
        T.eq(table.concat(names, ","), "Vati Guda,Tobin Ashford", "the accepted player is in our list at once, waiting for Sync")
    end)

    T.case("an invite to us is confirmed to the inviter at once", function()
        local ns = Boot()
        H.sent = {}
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "i;Black Hand" }), "Kira Dawnblade")
        Settle()
        T.eq(#Whispers("r"), 1, "received")
    end)

    local function To(code, target)
        local found = {}
        for _, m in ipairs(Whispers(code)) do
            if m.target == target then found[#found + 1] = m end
        end
        return found
    end

    local function Note(ns, code, from)
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { code }), from)
        Settle()
    end

    T.case("no reload: create makes the gang's chat channel and joins it, invites go out at once, who accepts gets the channel", function()
        local ns = Boot()
        H.joinWorks = true
        H.Slash("gang create Black Hand")
        local create = ns.Gangs:Actions()[1]
        T.ok(create.chatChannel:match("^GangHH%l+$") and #create.chatChannel == 18, "the create carries the channel for the website")
        T.eq(#create.chatPassword, ns.Gangs.CHAT_PASSWORD_LENGTH, "and its password")
        T.eq(ns.GangChat:Channel(), create.chatChannel, "joined at once")

        H.sent = {}
        H.Slash("gang invite Tobin Ashford")
        Settle()
        T.eq(#To("i;Black Hand", "Tobin Ashford"), 1, "invited before the website has the gang")
        Note(ns, "a", "Tobin Ashford")
        T.eq(#To("p;" .. create.chatChannel .. ";" .. create.chatPassword, "Tobin Ashford"), 1, "the channel whispered to who accepted")
    end)

    T.case("no reload: who accepts joins the leader's channel at once and keeps it; only the leader's notes count", function()
        local ns = Boot()
        H.joinWorks = true
        Note(ns, "i;Black Hand", "Kira Dawnblade")
        StaticPopupDialogs[ns.Gangs.POPUP].OnAccept()
        Settle()
        Note(ns, "p;GangHHzzzzzzzzzzzz;Other1", "Rowan Fairhill")
        T.eq(ns.Gangs:SavedChat(), nil, "not from someone else")
        Note(ns, "p;GangHHabcdefghijkl;Secret123", "Kira Dawnblade")
        T.eq(ns.GangChat:Channel(), "GangHHabcdefghijkl", "joined")
        T.eq(ns.db.gangLocal["Vati Guda"].channel, "GangHHabcdefghijkl", "kept for the next login")

        Note(ns, "n;Red Fang", "Kira Dawnblade")
        T.eq(ns.Gangs:Mine().name, "Red Fang", "renamed by the leader")
        Note(ns, "k;Rowan Fairhill", "Kira Dawnblade")
        T.ok(H.Printed("Rowan Fairhill"), "a kick is said")
        Note(ns, "x", "Kira Dawnblade")
        T.eq(ns.Gangs:Mine(), nil, "kicked: out at once")
        T.eq(ns.GangChat:Channel(), nil, "and out of the channel")
        T.ok(ns.Gangs:CooldownLeft() ~= nil, "a day before joining again")
    end)

    T.case("no reload: what the leader whispered wins until the website applied it, not a newer download", function()
        local t = H.serverTime
        local data = Data({ Gang("Black Hand", "Kira Dawnblade", { "Kira Dawnblade", "Vati Guda" }) })
        data.worlds["forever|us|pvp"].gangs[1].members[2].joined_at = t - 500
        data.worlds["forever|us|pvp"].gangs[1].renamed_at = t - 400
        data.characters[1].gang_chat = { channel = "GangHHoldoldoldold", password = "Old1", at = t - 400 }
        data.worlds["forever|us|pvp"].generated_at = t + 1000
        local ns = Boot(data)
        Note(ns, "p;GangHHnewnewnewnew;New1;" .. (t - 100), "Kira Dawnblade")
        Note(ns, "n;Red Fang;" .. (t - 100), "Kira Dawnblade")
        T.eq(ns.GangChat.Credentials().channel, "GangHHnewnewnewnew", "the whispered channel, though the download is newer")
        T.eq(ns.Gangs:Mine().name, "Red Fang", "the whispered name")

        data.characters[1].gang_chat = { channel = "GangHHnewnewnewnew", password = "New1", at = t - 100 }
        data.worlds["forever|us|pvp"].gangs[1].name = "Red Fang 2"
        data.worlds["forever|us|pvp"].gangs[1].renamed_at = t - 50
        ns.SiteData:Load()
        T.eq(ns.Gangs:Mine().name, "Red Fang 2", "the website's once it applied a newer rename")

        Note(ns, "x;" .. (t - 10), "Kira Dawnblade")
        ns.SiteData:Load()
        T.eq(ns.Gangs:Mine(), nil, "kicked: a download that still lists us does not bring the gang back")
        data.worlds["forever|us|pvp"].gangs[1].members[2].joined_at = t + 10
        ns.SiteData:Load()
        T.ok(ns.Gangs:Mine() ~= nil, "joined again after the kick")
    end)

    T.case("no reload: a new leader is told", function()
        local ns = Boot()
        Note(ns, "i;Black Hand", "Kira Dawnblade")
        StaticPopupDialogs[ns.Gangs.POPUP].OnAccept()
        Settle()
        Note(ns, "m;Vati Guda", "Kira Dawnblade")
        T.ok(ns.Gangs:IsLeader(), "we lead now")
    end)

    T.case("the leader's kick makes a new channel, tells the kicked member and the others", function()
        _G.ERR_CHAT_PLAYER_NOT_FOUND_S = _G.ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford", "Rowan Fairhill" }) }))
        H.joinWorks = true
        H.sent = {}
        H.Slash("gang kick Rowan Fairhill")
        Settle()
        local kick = ns.Gangs:Actions()[1]
        T.ok(kick.chatChannel and kick.chatPassword, "the kick carries the new channel")
        T.eq(ns.GangChat:Channel(), kick.chatChannel, "we moved to it")
        T.eq(#To("x", "Rowan Fairhill"), 1, "the kicked member is told")
        T.eq(#To("k;Rowan Fairhill", "Tobin Ashford"), 1, "the others hear who left")
        T.eq(#To("p;" .. kick.chatChannel, "Tobin Ashford"), 1, "and get the new channel")
        T.eq(#To("p;", "Rowan Fairhill"), 0, "never the kicked member")
        T.ok(ns.Transport.NotFoundFilter(nil, "CHAT_MSG_SYSTEM", string.format(ERR_CHAT_PLAYER_NOT_FOUND_S, "Tobin Ashford")),
            "no 'not playing' line for an offline member we told")
        T.ok(not ns.Transport.NotFoundFilter(nil, "CHAT_MSG_SYSTEM", string.format(ERR_CHAT_PLAYER_NOT_FOUND_S, "Ellis Brightwood")),
            "others keep it")
    end)

    T.case("rename: once the website has the gang, with a popup that says to check the name; members are told", function()
        local ns = Boot()
        H.Slash("gang create Black Hand")
        H.printed = {}
        H.Slash("gang rename Red Fang")
        T.ok(H.Printed("once the website has it"), "not before the website has the gang")

        local confirmed = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        H.popups, H.sent = {}, {}
        confirmed.Gangs:PromptRename()
        T.ok(H.popups[1].text:find("nobody has it", 1, true), "the popup says to check the name on the website")
        StaticPopupDialogs[confirmed.Gangs.RENAME_POPUP].OnAccept({ editBox = { GetText = function() return "Red Fang" end } })
        Settle()
        T.eq(confirmed.Gangs:Actions()[1].kind, "rename", "renamed")
        T.eq(#To("n;Red Fang", "Tobin Ashford"), 1, "members told")
    end)

    T.case("a taken name: the website's number is said and a rename offered", function()
        local data = Data()
        local ns = Boot(data)
        H.Slash("gang create Black Hand")
        local uid = ns.Gangs:Actions()[1].uid
        data.worlds["forever|us|pvp"].gangs = { Gang("Black Hand 2", "Vati Guda", { "Vati Guda" }) }
        data.characters[1].gang_results = { { uid = uid, kind = "create", status = "done", gang = "Black Hand 2",
            requested = "Black Hand" } }
        ns.SiteData:Load()
        H.popups = {}
        ns.Gangs:TellResults()
        T.eq(H.popups[1].which, ns.Gangs.SUFFIX_POPUP, "Rename or Keep")
        T.ok(H.popups[1].text:find("Black Hand 2", 1, true), "names the new name")
        T.eq(ns.Gangs:Mine().name, "Black Hand 2", "the gang goes on under it")
    end)

    T.case("Make leader asks first", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        H.popups = {}
        local items = ns.GangMenu.Items("Tobin Ashford")
        for _, item in ipairs(items) do
            if item.label == ns.L.GANG_MENU_LEAD then item.run() end
        end
        T.ok(H.popups[1].text:find("no longer be able to invite", 1, true), "asks")
        T.eq(#ns.Gangs:Actions(), 0, "nothing kept before yes")
        StaticPopupDialogs[ns.GangMenu.LEAD_POPUP].OnAccept()
        T.eq(ns.Gangs:Actions()[1].kind, "lead", "after yes")
    end)

    T.case("Leave from a button asks first; the leader is told the lead passes on", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        H.popups = {}
        ns.Gangs:PromptLeave()
        T.eq(#H.popups, 1, "asks")
        T.ok(H.popups[1].text:find("longest member", 1, true), "the leader hears who leads next")
        T.eq(#ns.Gangs:Actions(), 0, "nothing kept before yes")
        StaticPopupDialogs[ns.Gangs.LEAVE_POPUP].OnAccept()
        T.eq(ns.Gangs:Actions()[1].kind, "leave", "left after yes")
    end)

    T.case("Social window title: the gang's name, and not on the website yet until the website confirmed it", function()
        local ns = Boot()
        T.eq(ns.SocialTab.Title(), "Gang", "no gang")
        H.Slash("gang create Western Gods")
        T.eq(ns.SocialTab.Title(), "Gang - Western Gods (not on the website yet)", "not on the website yet")
        local confirmed = Boot(Data({ Gang("Western Gods", "Vati Guda", { "Vati Guda" }) }))
        T.eq(confirmed.SocialTab.Title(), "Gang - Western Gods", "confirmed")
    end)

    T.case("gang chat: an ordinary channel labelled [Gang], shown in the main window once, /gang sends or opens it", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) })
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        local ns = Boot(data)
        H.joinWorks = true
        local added = {}
        _G.DEFAULT_CHAT_FRAME = { AddChannel = function(_, name) added[#added + 1] = name end }
        ns.db.settings.gangChatWindow = false
        T.ok(ns.GangChat:Join(), "joined")
        T.eq(added[1], "GangHHabcdefghijkl", "shown in the main chat window")
        ns.GangChat:Join()
        T.eq(#added, 1, "only once: the player's chat settings decide after that")
        H.chatSent = {}
        SlashCmdList.HEADHUNTERGANGCHAT("  hello  ")
        T.eq(H.chatSent[1].chatType, "CHANNEL", "sent to the channel")
        T.eq(H.chatSent[1].text, "hello", "trimmed")
        local opened
        _G.ChatFrame_OpenChat = function(text) opened = text end
        SlashCmdList.HEADHUNTERGANGCHAT("")
        T.eq(opened, "/5 ", "/gang alone opens the chat box on the gang channel")
        T.eq(_G.SLASH_HEADHUNTERGANGCHAT2, "/gg", "/gg too, but no /gc (GudaChat has it)")
        local hidden = false
        for _, fn in ipairs(H.chatFilterList.CHAT_MSG_CHANNEL or {}) do
            if fn(nil, "CHAT_MSG_CHANNEL", "hi", "Tobin Ashford", "", "5. GangHHabcdefghijkl", "", "", 0, 5, "GangHHabcdefghijkl") then
                hidden = true
            end
        end
        T.ok(hidden, "the game's own line is hidden")
        local shown = {}
        _G.ChatFrame1 = { AddMessage = function(_, text) shown[#shown + 1] = text end }
        _G.ChatFrame3 = { AddMessage = function(_, text) shown[#shown + 1] = "tab3:" .. text end }
        _G.GetChatWindowChannels = function(i)
            if i == 1 or i == 3 then return "Trade", 2, "GangHHabcdefghijkl", 0 end
            return "Trade", 2
        end
        ns.GangChat:OnChannelText("hi all", "Tobin Ashford", "GangHHabcdefghijkl", "5. GangHHabcdefghijkl")
        T.eq(#shown, 2, "printed into every window that lists the gang channel")
        T.ok(shown[1]:find("[Gang]", 1, true) and shown[1]:find("hi all", 1, true), "as [Gang]")
        T.ok(shown[1]:find("|Hchannel:channel:5|h", 1, true), "[Gang] opens gang chat")
        T.ok(shown[2]:find("^tab3:"), "also in the tab the player gave it")
        T.ok(not ns.GangChat.LabelFilter(nil, "CHAT_MSG_CHANNEL", "x", "y", "", "6. Trade", "", "", 0, 6, "Trade"), "other channels untouched")
        local header = { SetText = function(self, text) self.text = text end, SetTextColor = function() end, GetWidth = function() return 40 end }
        local box = { header = header, GetAttribute = function(_, name) return ({ chatType = "CHANNEL", channelTarget = 5 })[name] end }
        ns.GangChat.OnHeaderUpdate(box)
        T.eq(header.text, "Gang: ", "the chat box says Gang:")
        local hooks = {}
        local updateHeader = function() header:SetText("[5. GangHHabcdefghijkl]: ") end
        local tab = { header = header, GetAttribute = box.GetAttribute, UpdateHeader = updateHeader,
            HookScript = function(self, script, fn) hooks[script] = fn end }
        _G.ChatFrame4EditBox = tab
        T.ok(ns.GangChat.HookHeaders() >= 1, "every chat box hooked")
        T.ok(rawequal(tab.UpdateHeader, updateHeader), "the box's own method is left alone")
        header:SetText("[5. GangHHabcdefghijkl]: ")
        hooks.OnShow(tab)
        T.eq(header.text, "Gang: ", "a new window's box says Gang: when it shows")
        header:SetText("[5. GangHHabcdefghijkl]: ")
        H.Advance(0)
        T.eq(header.text, "Gang: ", "and again right after, over the game's own header")
    end)

    T.case("gang chat colour and class names: the game's chat settings, our defaults once, kept for a new channel", function()
        local function HexOf(info) return string.format("%02x%02x%02x", info.r * 255 + 0.5, info.g * 255 + 0.5, info.b * 255 + 0.5) end
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) })
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        local ns = Boot(data, { schemaVersion = 5, settings = { gangChatColor = "ff9f40" } })
        _G.ChatTypeInfo = {}
        local changes = {}
        _G.ChangeChatColor = function(chatType, r, g, b)
            changes[#changes + 1] = chatType
            _G.ChatTypeInfo[chatType] = _G.ChatTypeInfo[chatType] or {}
            _G.ChatTypeInfo[chatType].r, _G.ChatTypeInfo[chatType].g, _G.ChatTypeInfo[chatType].b = r, g, b
        end
        _G.SetChatColorNameByClass = function(chatType, on)
            _G.ChatTypeInfo[chatType] = _G.ChatTypeInfo[chatType] or {}
            _G.ChatTypeInfo[chatType].colorNameByClass = on
        end
        H.joinWorks = true
        ns.GangChat:Join()
        local r, g, b = ns.GangChat.Color()
        T.eq(HexOf({ r = r, g = g, b = b }), "d4ffb6", "the old orange nobody chose gives way to light green")
        T.eq(_G.ChatTypeInfo.CHANNEL5.colorNameByClass, true, "class-coloured names on")
        ns.GangChat:Join()
        T.eq(#changes, 1, "set once: the game's chat settings decide after that")

        local shown = {}
        _G.ChatFrame1 = { AddMessage = function(_, text, red) shown[#shown + 1] = { text = text, r = red } end }
        _G.GetChatWindowChannels = function(i) if i == 1 then return "GangHHabcdefghijkl", 0 end end
        H.guidInfo["Player-1-0000BEEF"] = { class = "MAGE", race = "Human", sex = 2, name = "Tobin Ashford", realm = "" }
        ns.GangChat:OnChannelText("hi", "Tobin Ashford", "GangHHabcdefghijkl", "5. GangHHabcdefghijkl", "Player-1-0000BEEF")
        local mage = RAID_CLASS_COLORS.MAGE
        T.ok(shown[1].text:find(string.format("|cff%02x%02x%02x", mage.r * 255, mage.g * 255, mage.b * 255), 1, true), "the game's class for the sender")
        ns.GangChat:OnChannelText("hi", "Tobin Ashford", "GangHHabcdefghijkl", "5. GangHHabcdefghijkl")
        local rogue = RAID_CLASS_COLORS.ROGUE
        T.ok(shown[2].text:find(string.format("|cff%02x%02x%02x", rogue.r * 255, rogue.g * 255, rogue.b * 255), 1, true), "else the gang member's class we know")

        H.Fire("UPDATE_CHAT_COLOR", "channel5", 1, 0.62, 0.25)
        _G.ChatTypeInfo.CHANNEL5.r, _G.ChatTypeInfo.CHANNEL5.g, _G.ChatTypeInfo.CHANNEL5.b = 1, 0.62, 0.25
        ns.GangChat:OnChannelsChanged()
        T.eq(HexOf(_G.ChatTypeInfo.CHANNEL5), "ff9e40", "an orange chosen now stays, the game's lower-case chat type too")
        H.Fire("UPDATE_CHAT_COLOR", "CHANNEL5", 1, 0, 0)
        _G.ChatTypeInfo.CHANNEL5.r, _G.ChatTypeInfo.CHANNEL5.g, _G.ChatTypeInfo.CHANNEL5.b = 1, 0, 0
        H.Fire("UPDATE_CHAT_COLOR_NAME_BY_CLASS", "CHANNEL5", false)
        _G.ChatTypeInfo.CHANNEL5.colorNameByClass = false
        ns.GangChat:OnChannelText("plain", "Tobin Ashford", "GangHHabcdefghijkl", "5. GangHHabcdefghijkl", "Player-1-0000BEEF")
        T.eq(shown[3].r, 1, "printed in the colour chosen in the game's chat settings")
        T.ok(not shown[3].text:find("|cff", 1, true), "no class colour once turned off")
        H.Fire("UPDATE_CHAT_COLOR", "CHANNEL7", 0, 1, 0)
        T.eq(ns.db.settings.gangChatColor, "ff0000", "another channel's colour is not ours")

        H.channels = {}
        _G.ChatTypeInfo = {}
        data.characters[1].gang_chat = { channel = "GangHHzyxwvutsrqpo", password = "secret" }
        _G.HeadHunter_SiteData = data
        ns.SiteData:Load()
        ns.GangChat:Join()
        T.eq(HexOf(_G.ChatTypeInfo.CHANNEL5), "ff0000", "a new channel after a kick keeps the colour")
        T.eq(_G.ChatTypeInfo.CHANNEL5.colorNameByClass, false, "and the class-name choice")

        T.ok(ns.GangChat.SetColor("#00FF00"), "/hh gang color still works")
        T.eq(_G.ChatTypeInfo.CHANNEL5.g, 1, "and sets the game's chat settings")
    end)

    T.case("gang chat waits for our sync channel, so it never takes /1 ahead of the game's channels", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) })
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        H.Install({ client = "forever", playerGUID = "Player-" .. PVP .. "-00ABCDEF" })
        H.channels = {}
        local joins = {}
        local ns = H.Load()
        _G.JoinChannelByName = function(name) joins[#joins + 1] = name end
        H.Fire("ADDON_LOADED", "HeadHunter")
        _G.HeadHunter_SiteData = nil
        H.Fire("PLAYER_LOGIN")
        H.Fire("PLAYER_ENTERING_WORLD", true, false)
        H.Advance(10)
        for _, name in ipairs(joins) do T.ok(not name:find("^GangHH"), "no gang channel before ours") end
        ns.Events:Fire("HH_SYNC_CHANNEL_JOINED")
        H.Advance(ns.GangChat.JOIN_DELAY)
        T.noErrors()
    end)

    T.case("gang chat: a new gang's channel goes to the main window once the game joined it, and a refused join says why", function()
        local ns = Boot(Data())
        H.Advance(ns.GangChat.JOIN_DELAY)
        H.joinWorks = false
        local added = {}
        _G.DEFAULT_CHAT_FRAME = { AddChannel = function(_, name) added[#added + 1] = name end }
        H.Slash("gang create Western Gods")
        local channel = ns.GangChat:Channel()
        T.ok(channel ~= nil, "the leader's addon joins the new channel at once")
        T.eq(#added, 0, "not given to the window before the game joined it")
        T.eq(ns.db.settings.gangChatWindow, false, "so it is tried again")
        H.channels[channel] = 6
        H.Fire("CHANNEL_UI_UPDATE")
        T.eq(added[1], channel, "in the main window once joined")
        H.Fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "6. " .. channel, "", "", 0, 6, channel)
        T.eq(#added, 1, "only once")
        T.ok(ns.GangChat.NoticeFilter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "6. " .. channel, "", "", 0, 6, channel),
            "our own join notice is hidden")
        T.ok(not ns.GangChat.NoticeFilter(nil, "CHAT_MSG_CHANNEL_NOTICE", "WRONG_PASSWORD", "", "", channel, "", "", 0, 0, channel),
            "a refusal is shown")
    end)

    T.case("gang chat: none without the website's channel, and leaving the gang leaves it", function()
        local ns = Boot(Data())
        T.ok(not ns.GangChat:Join(), "no channel before the website confirmed the gang")
        H.chatSent = {}
        SlashCmdList.HEADHUNTERGANGCHAT("hello")
        T.eq(#H.chatSent, 0, "nothing sent")
        T.ok(H.Printed("not in a gang"), "said why")
    end)

    T.case("classes travel with the invite and the answer, so every member shows its class at once", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        H.sent = {}
        H.Slash("gang invite Tobin Ashford")
        Settle()
        T.ok(Whispers("i;Black Hand;ROGUE")[1] ~= nil, "our class goes with the invite")
        T.ok(Whispers(";Human;2")[1] ~= nil, "and our race and sex")
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "a;MAGE;24;Scourge;3" }), "Tobin Ashford")
        local tobin
        for _, member in ipairs(ns.Gangs:Mine().members) do
            if member.key == "Tobin Ashford" then tobin = member end
        end
        T.eq(ns.Gangs:MemberClass(tobin), "MAGE", "their class from the answer")
        local race, sex = ns.Gangs:MemberRace(tobin)
        T.eq(race, "Scourge", "their race from the answer")
        T.eq(sex, 3, "and sex")

        local member = Boot()
        H.sent = {}
        H.Deliver(member.Protocol.Pack("A", member.Protocol.TYPES.GANG, { "i;Black Hand;WARRIOR;30;Tauren;2" }), "Kira Dawnblade")
        StaticPopupDialogs[member.Gangs.POPUP].OnAccept()
        Settle()
        T.ok(Whispers("a;ROGUE")[1] ~= nil, "our class goes with the accept")
        local leader = member.Gangs:Mine().members[1]
        T.eq(member.Gangs:MemberClass(leader), "WARRIOR", "the leader's class from the invite")
        T.eq(select(1, member.Gangs:MemberRace(leader)), "Tauren", "and the leader's race")
    end)

    T.case("Invite target: the target's class is known at once", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        H.units.target = { name = "Mira Vale", isPlayer = true, faction = "Alliance", class = "PRIEST" }
        ns.Gangs:Command({ "invite" })
        local action = ns.Gangs:Actions()[#ns.Gangs:Actions()]
        T.eq(action.player, "Mira Vale", "the target invited")
        T.eq(action.memberClass, "PRIEST", "with its class")
    end)

    T.case("a member who leaves is off the others' lists at once; a kick too", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford", "Mira Vale" }) }))
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "l" }), "Tobin Ashford")
        local function Names()
            local names = {}
            for _, member in ipairs(ns.Gangs:Mine().members) do names[#names + 1] = member.key end
            return table.concat(names, ",")
        end
        T.eq(Names(), "Vati Guda,Mira Vale", "Tobin off our list")
        T.ok(H.Printed("left the gang"), "said")
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "l" }), "Somebody Else")
        T.eq(Names(), "Vati Guda,Mira Vale", "a stranger's leave changes nothing")
        H.Slash("gang kick Mira Vale")
        T.eq(Names(), "Vati Guda", "the kicked member off our list at once")

        local member = Boot(Data({ Gang("Black Hand", "Tobin Ashford", { "Tobin Ashford", "Vati Guda" }) }))
        H.sent = {}
        H.Slash("gang leave")
        Settle()
        T.ok(Whispers("l")[1] ~= nil and Whispers("l")[1].target == "Tobin Ashford", "we tell the others when we leave")
    end)

    T.case("invite: a member already in the gang is not invited again", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        H.printed, H.sent = {}, {}
        H.Slash("gang invite Tobin Ashford")
        Settle()
        T.ok(H.Printed("already in your gang"), "said")
        T.eq(#Whispers("i;"), 0, "no invite sent")
    end)

    T.case("gang rules: within an hour of leaving, another gang's invite is turned down at once and both are told", function()
        local member = Boot(Data({ Gang("Old Crew", "Kira Dawnblade", { "Kira Dawnblade", "Vati Guda" }) }))
        H.Slash("gang leave")
        H.printed, H.sent, H.popups = {}, {}, {}
        H.Deliver(member.Protocol.Pack("A", member.Protocol.TYPES.GANG, { "i;Black Hand;WARRIOR" }), "Tobin Ashford")
        Settle()
        T.eq(#H.popups, 0, "no popup")
        T.ok(H.Printed("Gang rules: you left a gang less than an hour ago"), "we are told")
        T.ok(H.Printed("1 h"), "with the time left")
        T.ok(Whispers("c;")[1] ~= nil, "the inviter is told")

        local leader = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        H.printed = {}
        H.Slash("gang invite Gang Ster")
        H.Deliver(leader.Protocol.Pack("A", leader.Protocol.TYPES.GANG, { "c;1800" }), "Gang Ster")
        T.ok(H.Printed("Gang rules: Gang Ster left a gang less than an hour ago and can join another gang in 30 min"), "the leader hears why")
    end)

    T.case("gang rules: coming back to the gang we left or were kicked from needs no wait", function()
        local member = Boot(Data({ Gang("Old Crew", "Kira Dawnblade", { "Kira Dawnblade", "Vati Guda" }) }))
        H.Slash("gang leave")
        H.popups = {}
        H.Deliver(member.Protocol.Pack("A", member.Protocol.TYPES.GANG, { "i;Old Crew;WARRIOR" }), "Kira Dawnblade")
        Settle()
        T.eq(#H.popups, 1, "the invite back to the gang we left")
        T.ok(member.Gangs:CooldownLeft() ~= nil, "another gang still waits")

        local kicked = Boot(Data({ Gang("Old Crew", "Kira Dawnblade", { "Kira Dawnblade", "Vati Guda" }) }))
        H.Deliver(kicked.Protocol.Pack("A", kicked.Protocol.TYPES.GANG, { "x" }), "Kira Dawnblade")
        Settle()
        T.eq(kicked.Gangs:Mine(), nil, "kicked")
        H.popups, H.sent = {}, {}
        H.Deliver(kicked.Protocol.Pack("A", kicked.Protocol.TYPES.GANG, { "i;Old Crew;WARRIOR" }), "Kira Dawnblade")
        Settle()
        T.eq(#H.popups, 1, "the leader who kicked us may invite us back at once")
        T.eq(Whispers("c;")[1], nil, "no wait said")

        local leader = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        H.Deliver(leader.Protocol.Pack("A", leader.Protocol.TYPES.GANG, { "l" }), "Tobin Ashford")
        H.sent = {}
        H.Slash("gang invite Tobin Ashford")
        Settle()
        T.eq(#Whispers("i;"), 1, "and a member who left our gang may be invited back at once")
    end)

    T.case("testreset (HeadHunter_Dev only) clears the gang waiting time on this character", function()
        local ns = H.Boot({ client = "forever", playerGUID = "Player-" .. PVP .. "-00ABCDEF", dev = { trust = {} } })
        Settle()
        H.Slash("gang create Black Hand")
        H.Slash("gang leave")
        T.ok(ns.Gangs:CooldownLeft() ~= nil, "waiting after leaving")
        H.Slash("gang testreset")
        T.eq(ns.Gangs:CooldownLeft(), nil, "cleared")
        local player = Boot()
        H.Slash("gang create Black Hand")
        H.Slash("gang leave")
        H.printed = {}
        H.Slash("gang testreset")
        T.ok(player.Gangs:CooldownLeft() ~= nil, "not without HeadHunter_Dev")
    end)

    T.case("create: a name another gang of our world has is refused at once, and the waiting time too", function()
        local ns = Boot(Data({ Gang("Western Gods", "Andy Gue", { "Andy Gue" }) }))
        H.printed = {}
        H.Slash("gang create western   gods")
        T.ok(H.Printed("already taken"), "said")
        T.eq(#ns.Gangs:Actions(), 0, "nothing kept")
        H.Slash("gang create Black Hand")
        H.Slash("gang leave")
        H.printed = {}
        H.Slash("gang create Red Fang")
        T.ok(H.Printed("Gang rules: you left a gang"), "the waiting time")
    end)

    T.case("not in a gang: the Gang page says where to check that a name is free", function()
        local ns = Boot()
        local text = ns.Gangs.EmptyText()
        local link, create = text:find("headhunterwow.com/gangs", 1, true), text:find("/hh gang create", 1, true)
        T.ok(link and create and link < create, "first where to check the name, then how to make one")
    end)

    T.case("an invite to a player already in a gang: both are told why", function()
        local member = Boot(Data({ Gang("Old Crew", "Kira Dawnblade", { "Kira Dawnblade", "Vati Guda" }) }))
        H.printed, H.sent, H.popups = {}, {}, {}
        H.Deliver(member.Protocol.Pack("A", member.Protocol.TYPES.GANG, { "i;Black Hand;WARRIOR" }), "Tobin Ashford")
        Settle()
        T.eq(#H.popups, 0, "no popup")
        T.ok(H.Printed("but you are in a gang"), "we are told")
        T.ok(Whispers("g")[1] ~= nil, "the inviter is told")

        local leader = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }))
        H.printed = {}
        H.Slash("gang invite Gang Ster")
        H.Deliver(leader.Protocol.Pack("A", leader.Protocol.TYPES.GANG, { "g" }), "Gang Ster")
        T.ok(H.Printed("Gang Ster is already in a gang"), "the leader hears why")
    end)

    T.case("right-click menu: whisper and group invite for anyone, make leader and kick for the leader", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        local labels = {}
        for _, item in ipairs(ns.GangMenu.Items("Tobin Ashford")) do labels[#labels + 1] = item.label end
        T.eq(table.concat(labels, ","), "Whisper,Invite to group,Make leader,Kick", "the leader's menu")
        T.eq(#ns.GangMenu.Items("Vati Guda"), 0, "none for ourselves")
        local member = Boot(Data({ Gang("Black Hand", "Tobin Ashford", { "Tobin Ashford", "Vati Guda" }) }))
        labels = {}
        for _, item in ipairs(member.GangMenu.Items("Tobin Ashford")) do labels[#labels + 1] = item.label end
        T.eq(table.concat(labels, ","), "Whisper,Invite to group", "a member's menu")
        H.popups = {}
        ns.GangMenu.Items("Tobin Ashford")[4].run()
        T.ok(H.popups[1] and H.popups[1].text:find("Tobin Ashford", 1, true), "kick asks first")
    end)

    T.case("level and online: from the website or the invite, online from the gang channel", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) })
        data.worlds["forever|us|pvp"].gangs[1].members[2].level = 27
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        local ns = Boot(data)
        H.joinWorks = true
        ns.GangChat:Join()
        local tobin = ns.Gangs:Mine().members[2]
        T.eq(ns.Gangs:MemberLevel(tobin), 27, "the website's level")
        T.ok(not ns.Gangs:IsOnline("Tobin Ashford"), "not seen: offline")
        ns.GangChat:OnJoinLeave(true, "Tobin Ashford", "GangHHabcdefghijkl", "6. GangHHabcdefghijkl")
        T.ok(ns.Gangs:IsOnline("Tobin Ashford"), "joined the gang channel: online")
        T.ok(ns.SocialTab.MemberDetails(tobin, ns.Gangs:Mine()):find("Level 27", 1, true), "level on the Social page")
        ns.GangChat:OnJoinLeave(false, "Tobin Ashford", "GangHHabcdefghijkl", "6. GangHHabcdefghijkl")
        T.ok(not ns.Gangs:IsOnline("Tobin Ashford"), "left it: offline")
        H.Advance(5)
        ns.Presence:Heard("Tobin Ashford", "Alliance", "1.0.0")
        T.ok(ns.Gangs:IsOnline("Tobin Ashford"), "heard on the HeadHunter channel after leaving the gang channel: online")
        T.ok(ns.Gangs:IsOnline("Vati Guda"), "we are online")
    end)

    T.case("right-click menu: Blizzard's menu at the cursor with our entries, else our own at the cursor", function()
        local ns = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda", "Tobin Ashford" }) }))
        local built = {}
        _G.MenuUtil = { CreateContextMenu = function(owner, generator)
            local root = {
                CreateTitle = function(_, text) built.title = text end,
                CreateButton = function(_, label) built[#built + 1] = label end,
            }
            generator(owner, root)
        end }
        ns.GangMenu:Open("Tobin Ashford")
        T.eq(built.title, "Tobin Ashford", "titled with the member")
        T.eq(table.concat(built, ","), "Whisper,Invite to group,Make leader,Kick", "our entries in Blizzard's menu")
        _G.MenuUtil = nil
        _G.GetCursorPosition = function() return 400, 300 end
        ns.GangMenu:Open("Tobin Ashford")
        local menu = _G.HeadHunterGangMenu
        T.eq(menu.point[1], "TOPLEFT", "our own menu")
        T.eq(menu.point[4], 400, "at the cursor's x")
        T.eq(menu.point[5], 300, "and y, not the screen's centre")
    end)

    T.case("gang chat: /gang right after login joins the channel on the spot", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) })
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        Boot(data)
        H.joinWorks = true
        H.chatSent = {}
        SlashCmdList.HEADHUNTERGANGCHAT("hello")
        T.eq(#H.chatSent, 1, "joined and sent at once")
    end)

    T.case("gang chat: /gang + space switches the chat box, unless turned off", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) })
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        local ns = Boot(data)
        H.joinWorks = true
        ns.GangChat:Join()
        local box = { text = "/gang ", GetText = function(self) return self.text end, SetText = function(self, t) self.text = t end,
            SetChatType = function(self, t) self.chatType = t end, SetStickyType = function(self, t) self.sticky = t end,
            SetChannelTarget = function(self, id) self.target = id end, UpdateHeader = function() end }
        T.ok(ns.GangChat.SwitchOnSlash(box), "switched, on by default")
        T.eq(box.chatType, "CHANNEL", "channel chat")
        T.eq(box.target, 5, "the gang channel")
        T.eq(box.text, "", "the box cleared for typing")
        box.text, box.chatType = "/gg ", nil
        T.ok(ns.GangChat.SwitchOnSlash(box), "/gg and a space too")
        T.ok(ns.GangChat.ClaimShortcut(), "/gg stays ours while no other addon has it")
        _G.SLASH_OTHERADDON1 = "/GG"
        T.ok(not ns.GangChat.ClaimShortcut(), "another addon's /gg wins")
        _G.SLASH_OTHERADDON1 = nil
        T.eq(_G.SLASH_HEADHUNTERGANGCHAT2, nil, "our /gg command is gone")
        box.text, box.chatType = "/gg ", nil
        T.ok(not ns.GangChat.SwitchOnSlash(box), "and /gg and a space no longer switches")
        ns.GangChat.SWITCH_TEXTS["/gg "] = true
        _G.SLASH_HEADHUNTERGANGCHAT2 = "/gg"
        H.Slash("gang slashswitch off")
        box.text = "/gang "
        T.ok(not ns.GangChat.SwitchOnSlash(box), "off when the player turns it off")
    end)

    T.case("gang chat channels: GangHH names, and old GangHH and HHG ones are left", function()
        local ns = Boot()
        T.ok(ns.GangChat.IsGangChannel("GangHHookesogmvmab"), "a gang channel")
        T.ok(ns.GangChat.IsGangChannel("Gang_HHook1esog2mvm"), "a 1.0.0 one, to leave")
        T.ok(ns.GangChat.IsGangChannel("HHGenahnifl42vu"), "an old one, to leave")
        T.ok(not ns.GangChat.IsGangChannel("Trade"), "not Trade")
    end)

    T.case("gang chat: a Gang_HH channel of 1.0.0, which the game calls invalid, is never joined", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) })
        data.characters[1].gang_chat = { channel = "Gang_HHabcdefghijkl", password = "secret" }
        local ns = Boot(data)
        ns.Gangs:SaveChat("Gang_HHmnopqrstuvwx", "secret", H.serverTime)
        T.eq(ns.GangChat.Credentials(), nil, "neither the saved one nor the download's")
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret", at = H.serverTime - 10 }
        ns.SiteData:Load()
        T.eq(ns.GangChat.Credentials().channel, "GangHHabcdefghijkl", "the website's renewed one")
    end)

    T.case("/hh sim gang: the Wild Bunch as our confirmed gang for screenshots, this session only", function()
        local ns = Boot()
        local shown = {}
        _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) shown[#shown + 1] = text end }
        H.Slash("sim gang")
        local gang = ns.Gangs:Mine()
        T.eq(gang.name, "Wild Bunch", "the Wild Bunch")
        T.ok(gang.confirmed, "confirmed: no waiting for Sync on the screenshot")
        T.eq(gang.leader, "Butch Cassidy", "Butch Cassidy leads")
        T.eq(#gang.members, 10, "nine outlaws and us")
        T.eq(ns.Gangs:MemberLevel(gang.members[1]), 60, "with levels")
        T.eq(gang.members[1].faction, "Horde", "Horde")
        T.eq(gang.members[1].race, "Orc", "with Horde races")
        T.ok(not ns.Gangs:IsOnline("Elzy Lay") and ns.Gangs:IsOnline("Sundance Kid"), "some online, some not")
        T.eq(ns.SocialTab.Title(), "Gang - Wild Bunch", "the Social window's title")
        T.ok(#shown == 4 and shown[1]:find("[Gang]", 1, true), "gang chat lines")
        T.eq(#ns.Gangs:Actions(), 0, "nothing kept for Sync")
        H.Slash("sim gang me")
        T.ok(ns.Gangs:IsLeader(), "me: we lead it")
        H.Slash("sim gang clear")
        T.eq(ns.Gangs:Mine(), nil, "cleared")
        H.units.player.name = "Butch Cassidy"
        H.Slash("sim gang")
        T.ok(ns.Gangs:IsLeader(), "a character named Butch Cassidy leads it")
        local mine = ns.Gangs:Mine().members[1]
        T.eq(mine.faction, H.units.player.faction, "our own entry has our faction, not a guessed one")
        T.eq(ns.Gangs:MemberFaction({ key = "Someone" }, { faction = "Horde" }), "Horde", "a member without one gets the gang's")
        T.eq(#ns.Gangs:Mine().members, 9, "and is not there twice")
        H.Slash("sim gang clear")
        H.Slash("gang create Western Gods")
        local race = ns.Gangs:MemberRace(ns.Gangs:Mine().members[1])
        T.eq(race, H.units.player.race, "our own race while the website has not sent it")
    end)

    T.case("gang chat: no channel once we left the gang, though the download still has it", function()
        local data = Data({ Gang("Black Hand", "Tobin Ashford", { "Tobin Ashford", "Vati Guda" }) })
        data.characters[1].gang_chat = { channel = "GangHHabcdefghijkl", password = "secret" }
        local ns = Boot(data)
        H.joinWorks = true
        T.ok(ns.GangChat:Join(), "a member joins")
        H.Slash("gang leave")
        T.eq(ns.GangChat:Channel(), nil, "left at once")
        T.ok(not ns.GangChat:Join(), "and not joined again from the old download")
    end)

    T.case("a kick holds after the website refuses it for a member it never had", function()
        local data = Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) })
        local ns = Boot(data)
        H.Slash("gang invite Tobin Ashford")
        H.Deliver(ns.Protocol.Pack("A", ns.Protocol.TYPES.GANG, { "a;MAGE;24;Scourge;3" }), "Tobin Ashford")
        local function Names()
            local names = {}
            for _, member in ipairs(ns.Gangs:Mine().members) do names[#names + 1] = member.key end
            return table.concat(names, ",")
        end
        T.eq(Names(), "Vati Guda,Tobin Ashford", "joined in game")
        H.serverTime = H.serverTime + 60
        H.Slash("gang kick Tobin Ashford")
        T.eq(Names(), "Vati Guda", "kicked")

        local results = {}
        for _, action in ipairs(ns.Gangs:Actions()) do
            if action.kind == "invite" then
                results[#results + 1] = { uid = action.uid, kind = "invite", status = "waiting", gang = "Black Hand" }
            elseif action.kind == "kick" then
                results[#results + 1] = { uid = action.uid, kind = "kick", status = "refused", reason = "not_member" }
            end
        end
        local relogged = Boot(Data({ Gang("Black Hand", "Vati Guda", { "Vati Guda" }) }, results), ns.db)
        local names = {}
        for _, member in ipairs(relogged.Gangs:Mine().members) do names[#names + 1] = member.key end
        T.eq(table.concat(names, ","), "Vati Guda", "still gone after a login and the website's answer")
        T.noErrors()
    end)
end

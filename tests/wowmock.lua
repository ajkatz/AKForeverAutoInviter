-- A small stand-in for the WoW: Forever client, enough to run AKForeverAutoInviter's scenarios: frames,
-- events, timers, chat lines, a group, a guild roster and a friends list, invites, and the who API behind a
-- key press. Nothing here is the real client; what the real client does with invites, who queries and key
-- presses was measured in game and is written in the addon's comments.
local Mock = {}

local realPrint = print
Mock.realPrint = realPrint

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
Mock.SECRET = SECRET

local G = _G

local FILES = { "Core.lua", "Roster.lua", "Who.lua", "Inviter.lua", "GuildInvites.lua", "Promote.lua", "Panel.lua" }

------------------------------------------------------------------------
-- Widgets: what the addon reads back is real; everything else does nothing
------------------------------------------------------------------------
local widgetMethods = {}

-- A protected frame - a secure button, and the frame it hangs on - may not be shown, hidden, moved or given
-- an attribute by an addon during a fight: the client refuses it ("Interface action failed because of an
-- AddOn"). Counted as a forbidden thing, and nothing changes.
local function lockedOut(self, what)
    if Mock.combat and self.__protected then
        Mock.forbidden = Mock.forbidden + 1
        Mock.refused[#Mock.refused + 1] = what
        return true
    end
    return false
end

function widgetMethods.SetPoint(self, ...)
    if lockedOut(self, "SetPoint") then return end
    self.__points[#self.__points + 1] = { ... }
end
function widgetMethods.SetAttribute(self, key, value)
    if lockedOut(self, "SetAttribute") then return end
    self.__attributes = self.__attributes or {}
    self.__attributes[key] = value
end
function widgetMethods.GetAttribute(self, key) return self.__attributes and self.__attributes[key] or nil end
function widgetMethods.ClearAllPoints(self) self.__points = {} end
function widgetMethods.GetPoint(self, index)
    local p = self.__points[index or 1]
    if not p then return nil end
    return p[1], p[2], p[3], p[4], p[5]
end
function widgetMethods.SetSize(self, w, h) self.__width, self.__height = w, h end
function widgetMethods.SetWidth(self, w) self.__width = w end
function widgetMethods.SetHeight(self, h) self.__height = h end
function widgetMethods.GetWidth(self) return self.__width or 0 end
function widgetMethods.GetHeight(self) return self.__height or 0 end
function widgetMethods.Show(self)
    if lockedOut(self, "Show") then return end
    self.__shown = true; local s = self.__scripts.OnShow; if s then s(self) end
end
function widgetMethods.Hide(self)
    if lockedOut(self, "Hide") then return end
    self.__shown = false; local s = self.__scripts.OnHide; if s then s(self) end
end
function widgetMethods.SetShown(self, shown) if shown then self:Show() else self:Hide() end end
function widgetMethods.IsShown(self) return self.__shown end
function widgetMethods.SetScript(self, name, fn) self.__scripts[name] = fn end
function widgetMethods.GetScript(self, name) return self.__scripts[name] end
function widgetMethods.RegisterEvent(self, event) self.__events[event] = true end
function widgetMethods.UnregisterEvent(self, event) self.__events[event] = nil end
function widgetMethods.GetParent(self) return self.__parent end
function widgetMethods.GetName(self) return self.__name end
function widgetMethods.SetText(self, text) self.__text = text end
function widgetMethods.GetText(self) return self.__text end
function widgetMethods.SetChecked(self, on) self.__checked = on and true or false end
function widgetMethods.GetChecked(self) return self.__checked or false end
function widgetMethods.HasFocus(self) return self.__focus or false end
function widgetMethods.SetFocus(self)
    if not self.__focus then
        self.__focus = true
        local s = self.__scripts.OnEditFocusGained
        if s then s(self) end
    end
end
function widgetMethods.ClearFocus(self)
    if self.__focus then
        self.__focus = false
        local s = self.__scripts.OnEditFocusLost
        if s then s(self) end
    end
end
function widgetMethods.EnableKeyboard(self, on) self.__keyboard = on and true or false end
function widgetMethods.SetPropagateKeyboardInput(self, on) self.__propagate = on and true or false end
function widgetMethods.GetPropagateKeyboardInput(self) return self.__propagate or false end
function widgetMethods.StartMoving(self)
    if lockedOut(self, "StartMoving") then return end
    self.__moving = true
end
function widgetMethods.StopMovingOrSizing(self) self.__moving = false end
-- a click: the template's toggle first, then the script
function widgetMethods.Click(self, button)
    if self.__kind == "CheckButton" then
        self.__checked = not self.__checked
    end
    local script = self.__scripts.OnClick
    if script then
        script(self, button or "LeftButton")
    end
end

local function noop() end

local function newWidget(kind, name, parent)
    local w = { __kind = kind, __name = name, __parent = parent, __points = {}, __scripts = {}, __events = {}, __shown = true }
    setmetatable(w, { __index = function(_, key)
        if string.sub(key, 1, 2) == "__" then
            return nil -- the mock's own state, unset
        end
        return widgetMethods[key] or noop
    end })
    w.CreateFontString = function(self, fsName)
        local fs = newWidget("FontString", fsName, self)
        Mock.fontStrings[#Mock.fontStrings + 1] = fs
        return fs
    end
    w.CreateTexture = function(self, tName)
        return newWidget("Texture", tName, self)
    end
    return w
end

------------------------------------------------------------------------
-- Install: a fresh client with the addon loaded
------------------------------------------------------------------------
local CLASSES = {
    { "Warrior", "WARRIOR" }, { "Paladin", "PALADIN" }, { "Hunter", "HUNTER" }, { "Rogue", "ROGUE" }, { "Priest", "PRIEST" },
    { "Shaman", "SHAMAN" }, { "Mage", "MAGE" }, { "Warlock", "WARLOCK" }, { "Druid", "DRUID" },
}

local state

function Mock.install(options)
    options = options or {}
    for _, name in ipairs(Mock.globalNames or {}) do
        G[name] = nil
    end
    Mock.globalNames = {}
    Mock.now = 1000
    Mock.timers = {}
    Mock.frames = {}
    Mock.fontStrings = {}
    Mock.printed = {}
    Mock.errors = {}
    Mock.forbidden = 0
    Mock.hardware = false
    Mock.secure, Mock.combat, Mock.shift, Mock.ctrl = false, false, false, false
    Mock.refused = {} -- what the client refused a protected frame during a fight
    Mock.macros = {}  -- macro lines the client ran for a click on a secure button
    Mock.chatLocked, Mock.lockdownUnsaid = false, false
    Mock.invites = {}
    Mock.guildInvites = {}
    Mock.guildSaid = {}
    Mock.whoQueries = {}
    Mock.chatFilters = {}
    Mock.chatLines = {} -- system lines that reached the chat (not swallowed)
    Mock.raidConversions = 0
    -- the server's word on a party invite, when a test asks for it: "You have invited ...", or for a name in
    -- Mock.elsewhere "... is already in a group.", in Mock.offline "Cannot find player ..."
    Mock.serverAnswers, Mock.elsewhere, Mock.offline = false, {}, {}
    -- join requests waiting for the leader's answer ({ id, name, guid, level, type, convert }), the answers
    -- given, whether the client refuses an addon's answer, and the client's own popup for the request
    Mock.requests, Mock.requestAnswers, Mock.requestsRefused = {}, {}, false
    Mock.popup, Mock.popupsClosed = nil, 0
    state = {
        playerName = options.playerName or "Purrdee", surname = options.surname or "Bubson", realm = "TestRealm",
        group = { members = {}, leader = true, raid = false, assistant = false },
        guild = options.guild or {},     -- { { "First-Last", level, "TOKEN" } ... }
        friends = options.friends or {}, -- the same
        guids = options.guids or {},     -- [guid] = "TOKEN"
        -- [number] = the channel's name as GetChannelName words it (a zone channel carries its zone)
        channels = options.channels or { [1] = "General - Elwynn Forest", [2] = "Trade - City", [4] = "LookingForGroup", [5] = "world" },
    }
    Mock.state = state
    G.GetChannelName = function(id)
        if type(id) == "number" and state.channels[id] then
            return id, state.channels[id], 0, false
        end
        return 0, nil, 0, false
    end
    G.GetChannelList = function() -- id, name, disabled for each channel, in number order; zone channels by their base name
        local out, numbers = {}, {}
        for number in pairs(state.channels) do
            numbers[#numbers + 1] = number
        end
        table.sort(numbers)
        for _, number in ipairs(numbers) do
            out[#out + 1] = number
            out[#out + 1] = (string.gsub(state.channels[number], "%s+%-%s+.*$", ""))
            out[#out + 1] = false
        end
        return (table.unpack or unpack)(out)
    end
    G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = tostring((select(i, ...)))
        end
        Mock.printed[#Mock.printed + 1] = table.concat(parts, " ")
    end
    G.issecretvalue = function(value) return value == SECRET end
    G.geterrorhandler = function()
        return function(err)
            Mock.errors[#Mock.errors + 1] = tostring(err)
        end
    end
    G.GetTime = function() return Mock.now end
    G.time = function() return 1760000000 + math.floor(Mock.now - 1000) end
    G.date = os.date
    G.InCombatLockdown = function() return Mock.combat == true end
    G.IsShiftKeyDown = function() return Mock.shift == true end
    G.IsModifierKeyDown = function() return Mock.shift == true end
    G.IsControlKeyDown = function() return Mock.ctrl == true end
    G.ATTRIBUTE_NOOP = ""
    G.SLASH_GUILD_INVITE1 = "/ginvite"
    G.UIParent = newWidget("Frame", "UIParent")
    G.UISpecialFrames = {}
    G.BackdropTemplateMixin = {}
    G.RAID_CLASS_COLORS = { MAGE = { colorStr = "ff69ccf0" }, ROGUE = { colorStr = "fffff569" }, DRUID = { colorStr = "ffff7d0a" } }
    G.LOCALIZED_CLASS_NAMES_MALE, G.LOCALIZED_CLASS_NAMES_FEMALE = {}, {}
    for _, class in ipairs(CLASSES) do
        G.LOCALIZED_CLASS_NAMES_MALE[class[2]] = class[1]
        G.LOCALIZED_CLASS_NAMES_FEMALE[class[2]] = class[1]
    end
    G.GetNumClasses = function() return #CLASSES end
    G.GetClassInfo = function(id) local c = CLASSES[id]; if c then return c[1], c[2], id end end
    G.C_AddOns = { GetAddOnMetadata = function() return "@project-version@" end }
    G.CreateFrame = function(kind, name, parent, template)
        local w = newWidget(kind, name, parent or G.UIParent)
        w.__template = template
        if type(template) == "string" and string.find(template, "SecureActionButtonTemplate", 1, true) then
            w.__protected = true -- and so is what it hangs on, short of the screen itself
            if parent and parent ~= G.UIParent then
                parent.__protected = true
            end
        end
        if name then
            G[name] = w
            Mock.globalNames[#Mock.globalNames + 1] = name
        end
        Mock.frames[#Mock.frames + 1] = w
        return w
    end
    G.C_Timer = {
        After = function(delay, fn) Mock.timers[#Mock.timers + 1] = { at = Mock.now + delay, fn = fn } end,
        NewTicker = function(interval, fn)
            local ticker = { at = Mock.now + interval, fn = fn, interval = interval }
            ticker.Cancel = function() ticker.cancelled = true end
            Mock.timers[#Mock.timers + 1] = ticker
            return ticker
        end,
    }
    -- who you are
    G.UnitName = function(unit) if unit == "player" then return state.playerName, state.surname end end
    G.GetUnitName = function(unit, full)
        if unit == "player" then
            return full and (state.playerName .. " " .. state.surname) or state.playerName
        end
        local member = Mock.unitMember(unit)
        if member == "player" then
            return state.playerName .. " " .. state.surname
        end
        if member then
            return (string.gsub(member, "%-", " "))
        end
        return nil
    end
    -- the group's classes: state.group.classes[name], WARRIOR when not given; you are a shaman
    G.UnitClass = function(unit)
        local member = unit == "player" and "player" or Mock.unitMember(unit)
        if member == "player" then
            return "Shaman", "SHAMAN"
        end
        if member then
            local token = state.group.classes[member] or "WARRIOR"
            return token:sub(1, 1) .. token:sub(2):lower(), token
        end
        return nil
    end
    G.GetRealmName = function() return state.realm end
    -- your group: members are the others (party1..)
    G.IsInGroup = function() return #state.group.members > 0 end
    G.IsInRaid = function() return state.group.raid end
    G.GetNumGroupMembers = function() return #state.group.members > 0 and (#state.group.members + 1) or 0 end
    G.UnitIsGroupLeader = function(unit) return unit == "player" and state.group.leader end
    G.UnitIsGroupAssistant = function(unit) return unit == "player" and state.group.assistant end
    -- ranks: [name] = 1 (assistant); the leader (you) is 2, everyone else 0
    state.group.ranks, state.group.everyone, state.group.classes = {}, false, {}
    Mock.promotions = {}
    G.C_PartyInfo = {
        InviteUnit = function(name)
            Mock.invites[#Mock.invites + 1] = name
            if Mock.serverAnswers then -- the server answers a moment later, with a system line
                local line = "You have invited " .. name .. " to join your group."
                if Mock.elsewhere[name] then
                    line = name .. " is already in a group."
                elseif Mock.offline[name] then
                    line = "Cannot find player '" .. name .. "'."
                end
                Mock.timers[#Mock.timers + 1] = { at = Mock.now + 0.1, fn = function() Mock.system(line) end }
            end
        end,
        ConvertToRaid = function() Mock.raidConversions = Mock.raidConversions + 1; state.group.raid = true end,
        PromoteToAssistant = function(name)
            Mock.promotions[#Mock.promotions + 1] = name
            state.group.ranks[name] = 1
        end,
        SetEveryoneIsAssistant = function(on) state.group.everyone = on and true or false; return true end,
        IsEveryoneAssistant = function() return state.group.everyone end,
    }
    -- raid1 is you, raid2.. the others
    G.GetRaidRosterInfo = function(index)
        if not state.group.raid then return nil end
        if index == 1 then
            return state.playerName .. "-" .. state.surname, 2
        end
        local name = state.group.members[index - 1]
        if name then
            return name, state.group.everyone and 1 or (state.group.ranks[name] or 0)
        end
    end
    G.GetPlayerInfoByGUID = function(guid)
        local class = state.guids[guid]
        if class then
            return class:sub(1, 1) .. class:sub(2):lower(), class, "Human", "Human", 2, "Someone", ""
        end
        return nil
    end
    -- guild and friends
    G.IsInGuild = function() return #state.guild > 0 end
    G.GetNumGuildMembers = function() return #state.guild, #state.guild, #state.guild end
    G.GetGuildRosterInfo = function(index)
        local m = state.guild[index]
        if m then
            return m[1], "Member", 1, m[2], m[3]:sub(1, 1) .. m[3]:sub(2):lower(), "Westfall", "", "", true, 0, m[3]
        end
    end
    -- The guild invite: refused to an addon's own code wherever it calls from - from a chat line (the game,
    -- 2026-11-13) and inside a key press too (2026-12-11), ADDON_ACTION_FORBIDDEN both times - and to a
    -- macro line as well, a secure button's included (Mock.runMacro; the game, 2026-12-23). It goes out for
    -- one thing only: a /ginvite line the player sends from the chat box themself (Mock.typeInChat).
    G.C_GuildInfo = { GuildRoster = function() end,
        Invite = function(name)
            if not Mock.secure then
                Mock.forbidden = Mock.forbidden + 1
                Mock.fire("ADDON_ACTION_FORBIDDEN", "AKForeverAutoInviter", "UNKNOWN()")
                return
            end
            Mock.guildInvites[#Mock.guildInvites + 1] = name
        end }
    G.CanGuildInvite = function() return state.canGuildInvite ~= false end
    -- chat from an addon: only inside a key press on this realm, else the client refuses it
    -- And in the client's chat lockdown (a battleground match, a boss fight: Mock.chatLocked) not even
    -- there: the client refuses it with ADDON_ACTION_BLOCKED and no Lua error (AKForeverNiceWarstomp in
    -- Alterac Valley, 2026-12-11). The client says so beforehand - C_ChatInfo.InChatMessagingLockdown and
    -- the PvPMatch / Chat restrictions, measured there 2026-12-12 - unless Mock.lockdownUnsaid.
    G.C_ChatInfo = {
        SendChatMessage = function(text, kind)
            if not Mock.hardware then
                Mock.forbidden = Mock.forbidden + 1
                error("blocked: chat outside a key press")
            end
            if Mock.chatLocked then
                Mock.forbidden = Mock.forbidden + 1
                Mock.fire("ADDON_ACTION_BLOCKED", "AKForeverAutoInviter", "UNKNOWN()")
                return
            end
            Mock.guildSaid[#Mock.guildSaid + 1] = kind .. ": " .. text
        end,
        InChatMessagingLockdown = function()
            return Mock.chatLocked == true and not Mock.lockdownUnsaid
        end,
    }
    G.Enum = { AddOnRestrictionType = { Combat = 0, Encounter = 1, ChallengeMode = 2, PvPMatch = 3, Map = 4, Chat = 5 } }
    G.C_RestrictedActions = { IsAddOnRestrictionActive = function(kind)
        return Mock.chatLocked == true and not Mock.lockdownUnsaid and (kind == 3 or kind == 4 or kind == 5)
    end }
    if options.noLockdownApi then -- an older client: neither question exists
        G.C_ChatInfo.InChatMessagingLockdown, G.C_RestrictedActions = nil, nil
    end
    G.ERR_GUILD_INVITE_S = "You have invited %s to join your guild."
    G.ERR_ALREADY_IN_GUILD_S = "%s is already in a guild."
    G.ERR_ALREADY_INVITED_TO_GUILD_S = "%s has already been invited to a guild."
    G.ERR_GUILD_PLAYER_NOT_FOUND_S = "\"%s\" not found."
    G.ERR_ALREADY_IN_GROUP_S = "%s is already in a group."
    G.ERR_INVITE_PLAYER_S = "You have invited %s to join your group."
    G.ERR_DECLINE_GROUP_S = "%s declines your group invitation."
    G.ERR_BAD_PLAYER_NAME_S = "Cannot find player '%s'."
    -- Join requests. That the real client lets an addon answer one is NOT measured: Mock.requestsRefused is the
    -- client that does not (ADDON_ACTION_FORBIDDEN, as for a guild invite).
    G.LE_INVITE_CONFIRMATION_REQUEST, G.LE_INVITE_CONFIRMATION_SUGGEST = 1, 2
    G.GetNextPendingInviteConfirmation = function()
        return Mock.requests[1] and Mock.requests[1].id or nil
    end
    G.GetInviteConfirmationInfo = function(id)
        for _, request in ipairs(Mock.requests) do
            if request.id == id then
                return request.type or 1, request.name, request.guid, false, request.convert or false, request.level
            end
        end
    end
    G.RespondToInviteConfirmation = function(id, accept)
        if Mock.requestsRefused then
            Mock.forbidden = Mock.forbidden + 1
            Mock.fire("ADDON_ACTION_FORBIDDEN", "AKForeverAutoInviter", "UNKNOWN()")
            return
        end
        Mock.requestAnswers[#Mock.requestAnswers + 1] = { id = id, accept = accept }
        for index, request in ipairs(Mock.requests) do
            if request.id == id then
                table.remove(Mock.requests, index)
                break
            end
        end
    end
    G.StaticPopup_FindVisible = function(which)
        if Mock.popup and Mock.popup.which == which then
            return Mock.popup
        end
    end
    G.StaticPopup_Hide = function(which, data)
        if Mock.popup and Mock.popup.which == which and (data == nil or Mock.popup.data == data) then
            Mock.popup = nil
            Mock.popupsClosed = Mock.popupsClosed + 1
        end
    end
    G.ChatFrame_AddMessageEventFilter = function(event, fn)
        if event == "CHAT_MSG_SYSTEM" then Mock.chatFilters[#Mock.chatFilters + 1] = fn end
    end
    G.WHO_NUM_RESULTS = "%d |4player:players; total"
    G.C_FriendList = {
        GetNumFriends = function() return #state.friends end,
        GetFriendInfoByIndex = function(index)
            local f = state.friends[index]
            if f then
                return { name = f[1], level = f[2], className = f[3]:sub(1, 1) .. f[3]:sub(2):lower(), connected = true }
            end
        end,
        IsFriend = function() return false end,
        ShowFriends = function() end,
        -- /who: a key press or a click, or the client's "blocked" popup; the answer comes with Mock.whoAnswer
        SendWho = function(filter)
            if not Mock.hardware then
                Mock.forbidden = Mock.forbidden + 1
                return
            end
            Mock.whoQueries[#Mock.whoQueries + 1] = filter
        end,
        GetNumWhoResults = function() return 0, 0 end,
        GetWhoInfo = function() return nil end,
    }
    G.SlashCmdList = {}
    -- load the addon in TOC order
    local ns = {}
    for _, file in ipairs(FILES) do
        local chunk, err = loadfile(file)
        if not chunk then
            error("cannot load " .. file .. ": " .. tostring(err))
        end
        chunk("AKForeverAutoInviter", ns)
    end
    G.AKForeverAutoInviterDB = options.db
    Mock.ns = ns
    return ns, state
end

------------------------------------------------------------------------
-- Events, time, the player
------------------------------------------------------------------------
-- who a unit is: "player", a member's name, or nil. party1.. are the others; in a raid, raid1 is you
-- and raid2.. the others, as GetRaidRosterInfo orders them
function Mock.unitMember(unit)
    local party = tonumber(string.match(unit, "^party(%d)$") or "")
    if party then
        return not state.group.raid and state.group.members[party] or nil
    end
    local raid = tonumber(string.match(unit, "^raid(%d+)$") or "")
    if raid and state.group.raid then
        if raid == 1 then
            return "player"
        end
        return state.group.members[raid - 1]
    end
    return nil
end

function Mock.fire(event, ...)
    for _, frame in ipairs(Mock.frames) do
        if frame.__events[event] and frame.__scripts.OnEvent then
            frame.__scripts.OnEvent(frame, event, ...)
        end
    end
end

-- a login, or with { reload = true } a /reload: the first world's two flags (first login, reloading) tell them
-- apart; { noFlags = true } is a client that names neither
function Mock.login(options)
    Mock.fire("ADDON_LOADED", "AKForeverAutoInviter")
    Mock.fire("PLAYER_LOGIN")
    local reload = options and options.reload or false
    if options and options.noFlags then
        Mock.fire("PLAYER_ENTERING_WORLD")
    else
        Mock.fire("PLAYER_ENTERING_WORLD", not reload, reload)
    end
    Mock.advance(0.2)
end

function Mock.advance(seconds)
    local target = Mock.now + seconds
    while true do
        local soonest, index
        for i, timer in ipairs(Mock.timers) do
            if not timer.cancelled and timer.at <= target and (not soonest or timer.at < soonest.at) then
                soonest, index = timer, i
            end
        end
        if not soonest then
            break
        end
        Mock.now = soonest.at
        if soonest.interval then
            soonest.at = soonest.at + soonest.interval
        else
            table.remove(Mock.timers, index)
        end
        soonest.fn()
    end
    Mock.now = target
end

function Mock.slash(text)
    Mock.hardware = true
    G.SlashCmdList.AKFOREVERAUTOINVITER(text)
    Mock.hardware = false
end

function Mock.click(widget)
    Mock.hardware = true
    widget:Click()
    Mock.hardware = false
end

-- the fight begins or ends: protected frames are locked to addons in between
function Mock.setCombat(on)
    Mock.combat = on and true or false
    Mock.fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end

-- The client running a macro line. Only its secure slash commands run untainted there; /ginvite is not one
-- of them, so its invite is a macro script's call, and refused: "A macro script has been blocked from an action only available to the Blizzard UI"
-- (MACRO_ACTION_FORBIDDEN - an event that names no addon). The game, 2026-12-23, and three other addons.
function Mock.runMacro(text)
    Mock.macros[#Mock.macros + 1] = text
    if type(text) == "string" and string.match(text, "^/ginvite") then
        Mock.forbidden = Mock.forbidden + 1
        Mock.refused[#Mock.refused + 1] = "macro: " .. text
        Mock.fire("MACRO_ACTION_FORBIDDEN", "UNKNOWN()")
    end
end

-- A line the player sends from the chat box themself - typed, or pasted: the client's own /ginvite, and the
-- one way a guild invite goes out. The server's answer is the test's to give (Mock.system).
function Mock.typeInChat(text)
    local name = type(text) == "string" and string.match(text, "^/ginvite%s+(.+)$")
    if name then
        Mock.secure = true
        G.C_GuildInfo.Invite(name)
        Mock.secure = false
    end
end

-- You, at a line to copy: a click on it (the keyboard goes to it, the click lands), then Ctrl+C. Returns
-- what is on the clipboard: the picked text. Only a line on the screen can be clicked.
function Mock.copyFrom(box)
    local frame = box
    while frame do
        if frame.__shown == false then
            error("clicked a line that is not on the screen", 2)
        end
        frame = frame.__parent
    end
    box:SetFocus()
    local up = box.__scripts.OnMouseUp
    if up then up(box, "LeftButton") end
    local clipboard = box:GetText()
    Mock.hardware, Mock.ctrl = true, true
    local down = box.__scripts.OnKeyDown
    if down then down(box, "C") end
    Mock.hardware, Mock.ctrl = false, false
    return clipboard
end

-- you, typing into a box: the text changes under the addon's hands
function Mock.typeInto(box, text)
    box:SetText(text)
    local changed = box.__scripts.OnTextChanged
    if changed then changed(box, true) end
end

-- an attribute the way the client's secure code looks it up: by modifier and mouse button, most exact first
local function modified(attributes, name, number, shift)
    local prefix = shift and "shift-" or ""
    local value = attributes[prefix .. name .. number]
    if value == nil then value = attributes["*" .. name .. number] end
    if value == nil then value = attributes[prefix .. name .. "*"] end
    if value == nil then value = attributes["*" .. name .. "*"] end
    if value == nil then value = attributes[name] end
    if value == "" then value = nil end -- ATTRIBUTE_NOOP
    return value
end

-- A real click on a secure button, down and up: the addon's PreClick, the button's action run by the client's
-- own code on the way up, the addon's PostClick. Only a button on the screen can be clicked. `shift`: with
-- Shift held. Works in a fight - a click is yours, not the addon's.
function Mock.secureClick(widget, mouseButton, shift)
    mouseButton = mouseButton or "LeftButton"
    if not widget or not widget.__protected then
        error("not a secure button", 2)
    end
    local frame = widget
    while frame do
        if frame.__shown == false then
            error("clicked a button that is not on the screen", 2)
        end
        frame = frame.__parent
    end
    Mock.hardware, Mock.shift = true, shift and true or false
    local number = mouseButton == "RightButton" and "2" or "1"
    for _, down in ipairs({ true, false }) do
        local pre = widget.__scripts.PreClick
        if pre then pre(widget, mouseButton, down) end
        if not down then
            local attributes = widget.__attributes or {}
            if modified(attributes, "type", number, Mock.shift) == "macro" then
                Mock.runMacro(modified(attributes, "macrotext", number, Mock.shift))
            end
        end
        local post = widget.__scripts.PostClick
        if post then post(widget, mouseButton, down) end
    end
    Mock.hardware, Mock.shift = false, false
end

-- a key going down: every frame that takes the keyboard hears it
function Mock.key(key)
    Mock.hardware = true
    for _, frame in ipairs(Mock.frames) do
        if frame.__keyboard and frame.__scripts.OnKeyDown then
            frame.__scripts.OnKeyDown(frame, key)
        end
    end
    Mock.hardware = false
end

-- a chat line: CHAT_MSG_* with the sender and the GUID in the client's places (1, 2 ... 12)
function Mock.chat(event, text, sender, guid)
    Mock.fire(event, text, sender, "Common", "", sender, "", 0, 0, "", 0, 1, guid)
end

-- a line in a numbered channel, with the channel's name the three ways the client gives it: "4. LookingForGroup"
-- (arg 4), its number (arg 8) and its base name (arg 9; a zone channel's without the zone). `zone` words a zone
-- channel as heard somewhere else ("General - Stormwind City"); a `base` of Mock.SECRET is a name not readable.
function Mock.channel(text, sender, number, guid, zone, base)
    local name = zone or state.channels[number] or ""
    if base == nil then
        base = (string.gsub(name, "%s+%-%s+.*$", ""))
    end
    Mock.fire("CHAT_MSG_CHANNEL", text, sender, "Common", base == SECRET and SECRET or (number .. ". " .. name), sender, "", 0, number, base, 0, 1, guid)
end

-- a system line through the chat filters, as the client would send it to the chat window
-- someone asks to join: the request waits for the leader, the client puts its popup up (for the first one
-- waiting) and says so
function Mock.request(request)
    Mock.requests[#Mock.requests + 1] = request
    Mock.popup = Mock.popup or { which = "GROUP_INVITE_CONFIRMATION", data = Mock.requests[1].id }
    Mock.fire("GROUP_INVITE_CONFIRMATION")
end

function Mock.system(text)
    Mock.fire("CHAT_MSG_SYSTEM", text) -- every frame registered for the event hears it, filters or not
    for _, filter in ipairs(Mock.chatFilters) do
        if filter(nil, "CHAT_MSG_SYSTEM", text) then
            return true
        end
    end
    Mock.chatLines[#Mock.chatLines + 1] = text
    return false
end

-- the server's answer to a /who: { { "First-Last", level, "Race", "Class" } ... }
function Mock.whoAnswer(results)
    for _, r in ipairs(results) do
        Mock.system(string.format("|Hplayer:%s|h[%s]|h: Level %d %s %s - Westfall", r[1], r[1], r[2], r[3], r[4]))
    end
    Mock.system(#results .. (#results == 1 and " player" or " players") .. " total")
end

return Mock

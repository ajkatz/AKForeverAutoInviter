-- GuildInvites: someone in guild chat asks you to invite a person to the guild - the line that invites them
-- comes up ready to copy, and the guild chat hears how it went.
--
-- The user, 2026-11-07: "track guild chat for messages like: can you invite "first last" and send a guild
-- invite"; anyone in guild or officer chat may ask (the user's pick). The invite was to go out at once, on
-- its own; the client allows that to no addon and to no macro, so since 2026-12-26 the addon hands you the
-- line and you send it (the user's pick of three, that day: "Copy box").
--
-- A request is a line in guild or officer chat with "invite" (or "ginv", "ginvite", "guild invite") and a
-- name after it - in quotes ("First Last", 'First Last') or the one or two words that follow, past "my alt",
-- "please" and the like ("invite Purr Gola to the guild pls" -> Purr Gola). "invite me", "can someone inv",
-- a bare "invite" name nobody: they are no guild requests, and stay the party keyword's business. A line
-- that is a guild request is never also a party request (Inviter.lua asks Claims first).
--
-- Not offered - and said, with the reason: when the switch is off (`/autoinv ginv on`, its own, account-wide,
-- starts off - independent of party inviting), when your rank may not invite (CanGuildInvite), for someone
-- already on the guild roster, for yourself, for your own lines, and for a name asked for again within a
-- minute. The line is the client's /ginvite with the name as "First Last", the way it was typed, capitalised.
--
-- THE INVITE IS A LINE YOU SEND YOURSELF. The client lets a guild invite out for one thing only: a
-- "/ginvite First Last" the player typed or pasted into the chat box. Everything else was tried, and refused:
--   - the addon's own call, from the guild chat line (the game, 2026-11-13) and inside a key press
--     (2026-12-11): ADDON_ACTION_FORBIDDEN, the "blocked from an action only available to the Blizzard UI"
--     error - and, the server never answering, the addon took the silence for an invite and said "auto
--     invited" in the guild chat;
--   - a macro line on a secure button the player clicks (built 2026-12-19, clicked in the game 2026-12-23):
--     "A macro script has been blocked from an action only available to the Blizzard UI". Only the client's
--     SECURE slash commands run untainted from a macro, and /ginvite is not one (Blizzard_ChatFrameBase
--     SlashCommands.lua, build 71619: GUILD_INVITE comes in through CheckAddSlashCommand; /gremove, /gpromote
--     and the like through CheckAddSecureSlashCommand) - so its call to the invite is a macro script's, and
--     refused like an addon's. That refusal is a MACRO_ACTION_FORBIDDEN, which names no addon - so the addon
--     took the silence for an invite once more;
--   - a line an addon wrote into the chat box for you is refused as well when you press Enter (three other
--     addons' authors, November and December 2026) - so nothing here ever touches a chat box.
-- So a request brings up a small window with the line in it. Click the line (it is picked whole), Ctrl+C -
-- then Enter, Ctrl+V, Enter in the chat. Typing the line yourself does the same. The window never takes the
-- keyboard before your click on the line and gives it back once you copied; the little x drops the request,
-- and one left alone for INVITE_WAIT_SECONDS goes away, said so. One request in the window at a time, the
-- others behind it. Nothing in it is a protected frame: a fight changes nothing.
--
-- WHAT COUNTS AS AN INVITE: the server's own answer, and nothing else. It answers a guild invite with a
-- system line - "You have invited %s to join your guild." (ERR_GUILD_INVITE_S), "%s is already in a guild."
-- (ERR_ALREADY_IN_GUILD_S) and the like, read through the client's own global strings. Silence is never an
-- invite: twice it was taken for one, and twice the guild chat heard "auto invited" of somebody nobody had
-- invited.
--
-- THE ANSWER IN THE GUILD CHAT (the user, 2026-11-07: "auto invited: first last" / "could not invite: first last
-- is in a guild"; option guildFeedback, on - `/autoinv ginv say on|off`): the server's answer, in those
-- words. An addon may not chat on this realm on its own, only inside a key press (AKForeverNiceWarstomp's
-- yell, proven 2026-10-01), so the line waits for your next key press (Who.lua's key rider fires KEY_PRESS) -
-- SAY_WAIT_SECONDS at most, then it is let go. Lines in those two shapes are never read as requests, so two
-- members running this addon do not set each other off.
--
-- THE CLIENT'S CHAT LOCKDOWN. In a battleground match (and, by the client's documentation, a boss fight or a
-- keystone run) the client takes no chat from an addon at all, key press or not: every try is refused with
-- ADDON_ACTION_BLOCKED - AKForeverNiceWarstomp's yells in Alterac Valley, 2026-12-11. The client says so
-- beforehand (C_ChatInfo.InChatMessagingLockdown, and the restrictions PvPMatch and Chat of
-- C_RestrictedActions: all answered in a match, measured 2026-12-12), so the line is kept in while that
-- holds and goes out on the first key press after it - or is let go when it grows old, like any line. A
-- refusal the client did not announce makes the line a failed one, never "said".
local _, ns = ...

local GuildInvites = {}
ns.GuildInvites = GuildInvites

local REPEAT_SECONDS = 60     -- the same name asked for again within this: one request is in already
local SAY_WAIT_SECONDS = 120  -- a line for the guild chat waits this long for a key press
local SAY_GAP = 1.5           -- one line per key press, this far apart at the least
local INVITE_WAIT_SECONDS = 120 -- a request stays in the copy box this long, from when it came up or was copied
local MAX_PENDING = 8         -- requests waiting to be sent; one more is turned away

-- invited: the server said so. answers: server lines read for a waiting request, good or bad.
GuildInvites.stats = { heard = 0, requests = 0, invited = 0, skipped = 0, answers = 0, said = 0,
    sayExpired = 0, sayFailed = 0 }
GuildInvites.outbox = {}  -- lines for the guild chat, waiting for a key press: { text, at }
GuildInvites.pending = {} -- requests waiting for you to send their line, the first one in the copy box:
                          -- { name, key, asker, at, shownAt, picked, copied, copiedAt }
GuildInvites.stats.inviteExpired = 0
GuildInvites.stats.dropped = 0 -- closed with the little x
GuildInvites.stats.sayHeld = 0 -- lines kept in by the client's chat lockdown (each counted once)

local refusals = 0 -- the client's refusals of an action of this addon: two in one frame are two

local lastAsked = {} -- [name key] = GetTime()
local lastSaid

------------------------------------------------------------------------
-- Reading a request
------------------------------------------------------------------------
-- the words that ask for an invite, longest first
local TRIGGERS = { "guild invite", "ginvite", "ginv", "invite" }

-- skipped before the name: "invite my alt Purr Gola", "invite please Purr Gola"
local LEADING = {
    ["my"] = true, ["alt"] = true, ["friend"] = true, ["buddy"] = true, ["mate"] = true, ["main"] = true,
    ["please"] = true, ["pls"] = true, ["plz"] = true, ["to"] = true, ["the"] = true, ["our"] = true,
    ["into"] = true, ["guild"] = true, ["player"] = true, ["named"] = true, ["called"] = true,
}
-- a name ends at these: "invite Purr Gola to the guild"
local STOP = {
    ["to"] = true, ["into"] = true, ["in"] = true, ["please"] = true, ["pls"] = true, ["plz"] = true,
    ["thanks"] = true, ["thx"] = true, ["ty"] = true, ["for"] = true, ["when"] = true, ["if"] = true,
    ["and"] = true, ["or"] = true, ["guild"] = true, ["the"] = true, ["now"] = true, ["again"] = true,
}
-- not a name at all: no guild request
local NOBODY = {
    ["me"] = true, ["him"] = true, ["her"] = true, ["them"] = true, ["us"] = true, ["you"] = true,
    ["someone"] = true, ["somebody"] = true, ["anyone"] = true, ["anybody"] = true, ["everyone"] = true,
    ["people"] = true, ["back"] = true, ["all"] = true, ["it"] = true, ["that"] = true, ["this"] = true,
    ["here"] = true, ["more"] = true, ["others"] = true, ["friends"] = true, ["alts"] = true,
}

-- talk ABOUT an invite, not a name: "raid invite is up" (the game, 2026-12-11: "Is Up" was taken for a player
-- and an invite tried for it), "the invite was sent", "invite at 8", "discord invite link". Such a word in the
-- name's first place makes the line no request; behind a name it ends the name ("invite Bob is he on"). Only
-- words that are no first names: "will", "may", "mark" stay out of it. A name in quotes is never judged.
local TALK = {
    ["is"] = true, ["are"] = true, ["was"] = true, ["were"] = true, ["be"] = true, ["been"] = true,
    ["isnt"] = true, ["isn't"] = true, ["wasnt"] = true, ["wasn't"] = true, ["has"] = true, ["have"] = true,
    ["had"] = true, ["do"] = true, ["does"] = true, ["did"] = true, ["didnt"] = true, ["didn't"] = true,
    ["would"] = true, ["should"] = true, ["could"] = true, ["not"] = true, ["no"] = true,
    ["up"] = true, ["out"] = true, ["sent"] = true, ["go"] = true, ["goes"] = true, ["going"] = true,
    ["went"] = true, ["coming"] = true, ["comes"] = true, ["starts"] = true, ["starting"] = true,
    ["at"] = true, ["on"] = true, ["of"] = true, ["from"] = true, ["with"] = true, ["by"] = true,
    ["then"] = true, ["so"] = true, ["but"] = true, ["a"] = true, ["an"] = true, ["any"] = true,
    ["some"] = true, ["only"] = true, ["just"] = true, ["still"] = true, ["yet"] = true, ["soon"] = true,
    ["later"] = true, ["tonight"] = true, ["today"] = true, ["tomorrow"] = true,
    ["link"] = true, ["links"] = true, ["macro"] = true, ["code"] = true, ["list"] = true, ["timer"] = true,
    ["window"] = true, ["request"] = true, ["requests"] = true, ["message"] = true, ["msg"] = true,
    ["button"] = true, ["spam"] = true, ["works"] = true, ["working"] = true,
}

local function clean(text)
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    text = string.gsub(text, "|H.-|h(.-)|h", "%1")
    return text
end

-- "purr gola" -> "Purr Gola"
local function nameOf(words)
    local out = {}
    for _, word in ipairs(words) do
        word = string.lower(word)
        out[#out + 1] = string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
    end
    return table.concat(out, " ")
end

-- the name a line asks a guild invite for, or nil
function GuildInvites.Parse(text)
    if type(text) ~= "string" or ns.IsSecret(text) then
        return nil
    end
    local line = clean(text)
    local lower = string.lower(line)
    if string.find(lower, "^%s*auto invited:") or string.find(lower, "^%s*could not invite:") then
        return nil -- another member's answer (this addon's own words): never a request
    end
    local stop
    for _, trigger in ipairs(TRIGGERS) do
        local escaped = string.gsub(trigger, " ", "%%s+")
        local _, finish = string.find(lower, "%f[%w]" .. escaped .. "%f[%W]")
        if finish then
            stop = finish
            break
        end
    end
    if not stop then
        return nil
    end
    local rest = string.sub(line, stop + 1)
    -- a quoted name wins: "First Last", 'First Last', or curly quotes
    local quoted = string.match(rest, '"%s*([^"]-)%s*"') or string.match(rest, "\226\128\156%s*(.-)%s*\226\128\157")
        or string.match(rest, "'%s*([^']-)%s*'")
    local words = {}
    if quoted and quoted ~= "" then
        for word in string.gmatch(quoted, "[^%s%-]+") do
            words[#words + 1] = word
        end
    else
        local started = false
        for word in string.gmatch(rest, "[%a\128-\255][%a\128-\255']*") do
            local low = string.lower(word)
            if not started then
                if NOBODY[low] or TALK[low] then
                    return nil
                end
                if not LEADING[low] then
                    if STOP[low] then
                        return nil -- "invite for the raid", "invite when you can": what ends a name starts none
                    end
                    started = true
                    words[1] = word
                end
            elseif STOP[low] or NOBODY[low] or TALK[low] then
                break
            else
                words[#words + 1] = word
            end
            if #words == 2 then
                break
            end
        end
    end
    if #words == 0 or #words > 2 then
        return nil
    end
    for _, word in ipairs(words) do
        if NOBODY[string.lower(word)] or #word < 2 then
            return nil
        end
    end
    return nameOf(words)
end

-- is this line a guild invite request this addon acts on? (then it is no party request)
function GuildInvites:Claims(text)
    return ns:GetOption("guildInvites") == true and GuildInvites.Parse(text) ~= nil
end

------------------------------------------------------------------------
-- Saying it in the guild chat, on your next key press
------------------------------------------------------------------------
function GuildInvites:Say(text)
    if not ns:GetOption("guildFeedback") then
        return
    end
    self.outbox[#self.outbox + 1] = { text = text, at = GetTime() }
end

-- Does the client take chat from an addon right now? Not in its chat lockdown. Asked, never guessed: an
-- answer that is secret, an error or a client without the question count as "not locked".
local LOCKS = { "Encounter", "ChallengeMode", "PvPMatch", "Chat" }
local function chatLocked()
    local answer = ns.Readable(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)
    if answer and answer[1] == true then
        return true
    end
    local actions, kinds = C_RestrictedActions, type(Enum) == "table" and Enum.AddOnRestrictionType or nil
    if type(actions) == "table" and type(kinds) == "table" then
        for _, name in ipairs(LOCKS) do
            if kinds[name] ~= nil then
                answer = ns.Readable(actions.IsAddOnRestrictionActive, kinds[name])
                if answer and answer[1] == true then
                    return true
                end
            end
        end
    end
    return false
end

local function sayNext()
    local outbox = GuildInvites.outbox
    local now = GetTime()
    while outbox[1] and now - outbox[1].at > SAY_WAIT_SECONDS do
        table.remove(outbox, 1)
        GuildInvites.stats.sayExpired = GuildInvites.stats.sayExpired + 1
    end
    if not outbox[1] or (lastSaid and now - lastSaid < SAY_GAP) then
        return
    end
    if chatLocked() then
        -- kept in: it goes out on the first key press after the match or the fight, if it is not old by then
        if not outbox[1].held then
            outbox[1].held = true
            GuildInvites.stats.sayHeld = GuildInvites.stats.sayHeld + 1
            ns:Log("guild_say_held", { text = outbox[1].text })
        end
        return
    end
    local api = (C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" and C_ChatInfo.SendChatMessage)
        or (type(SendChatMessage) == "function" and SendChatMessage) or nil
    local line = table.remove(outbox, 1)
    lastSaid = now
    local before = refusals
    local ok = api ~= nil and pcall(api, line.text, "GUILD")
    if ok and refusals ~= before then
        ok = false -- refused by the client, with no error: not said
    end
    if ok then
        GuildInvites.stats.said = GuildInvites.stats.said + 1
    else
        GuildInvites.stats.sayFailed = GuildInvites.stats.sayFailed + 1
    end
    ns:Log("guild_say", { text = line.text, ok = ok and true or false })
end

------------------------------------------------------------------------
-- The request
------------------------------------------------------------------------
local function record(name, asker, outcome, reason)
    local entry = { name = name, key = ns.NameKey(name), source = "guildInvite", asker = ns.DisplayName(asker), at = time() }
    ns.Inviter:Record(entry, outcome, reason)
    return entry
end

-- "could not invite: Purr Gola is in a guild"
local function couldNot(name, why)
    GuildInvites:Say("could not invite: " .. name .. " " .. why)
end

local function skip(name, asker, reason, said)
    GuildInvites.stats.skipped = GuildInvites.stats.skipped + 1
    record(name, asker, "skipped", reason)
    ns:Print("not guild-inviting " .. name .. " (asked by " .. ns.DisplayName(asker) .. "): " .. reason .. ".")
    if said then
        couldNot(name, said)
    end
end

local function canInvite()
    local answer = ns.Readable(CanGuildInvite)
    return answer ~= nil and answer[1] == true
end

------------------------------------------------------------------------
-- The copy box: the line you send yourself (see the top of the file)
------------------------------------------------------------------------
local holder, box, close -- the window, the line in it, the little x
local shown              -- the waiting invite the window is set up for
local moving = false     -- a Shift-drag of yours is under way

-- What became of each request, kept in the saved file as it happens (db.guildButton.events, the last 40 -
-- the key is the old button's, so the place you dragged it to carries over). The report of '/autoinv diag'
-- is only written on that command.
local function note(what, name, text)
    ns:Log("guild_box", { what = what, name = name, text = text })
    local db = ns.db
    if type(db) ~= "table" then
        return
    end
    db.guildButton = type(db.guildButton) == "table" and db.guildButton or {}
    local events = type(db.guildButton.events) == "table" and db.guildButton.events or {}
    db.guildButton.events = events
    events[#events + 1] = { at = time(), what = what, name = name, text = text }
    while #events > 40 do
        table.remove(events, 1)
    end
end

-- the client's own word for its guild invite command ("/ginvite")
local function slashWord()
    local word = SLASH_GUILD_INVITE1
    if not ns.IsSecret(word) and type(word) == "string" and string.find(word, "^/%S+$") then
        return word
    end
    return "/ginvite"
end

-- "/ginvite First Last": the line that invites them, for you to send
local function lineFor(item)
    return slashWord() .. " " .. item.name
end

local function removePending(item)
    for index, other in ipairs(GuildInvites.pending) do
        if other == item then
            table.remove(GuildInvites.pending, index)
            return
        end
    end
end

-- the words around the line
local function texts()
    local item = shown
    if not holder or not item then
        return
    end
    local behind = #GuildInvites.pending - 1
    holder.top:SetText("Guild invite - asked by " .. ns.DisplayName(item.asker) .. (behind > 0 and ("  (+" .. behind .. " waiting)") or ""))
    if item.copied then
        holder.bottom:SetText("copied - now Enter, Ctrl+V, Enter")
    elseif item.picked then
        holder.bottom:SetText("Ctrl+C - then Enter, Ctrl+V, Enter")
    else
        holder.bottom:SetText("click the line, Ctrl+C - then Enter, Ctrl+V, Enter")
    end
end

-- the line as it should read, picked whole when asked: it cannot be typed over or half picked
local function restore(pick)
    if not box or not shown then
        return
    end
    local line = lineFor(shown)
    if box:GetText() ~= line then
        box:SetText(line)
    end
    if pick then
        box:HighlightText()
    end
end

local function place()
    holder:ClearAllPoints()
    local at = ns.db and type(ns.db.guildButton) == "table" and ns.db.guildButton.at
    if type(at) == "table" and type(at[1]) == "string" and tonumber(at[3]) and tonumber(at[4]) then
        holder:SetPoint(at[1], UIParent, type(at[2]) == "string" and at[2] or at[1], tonumber(at[3]), tonumber(at[4]))
    else
        holder:SetPoint("TOP", UIParent, "TOP", 0, -170)
    end
end

local function savePlace()
    local point, _, relativePoint, x, y = holder:GetPoint(1)
    if type(point) == "string" and ns.db then
        ns.db.guildButton = type(ns.db.guildButton) == "table" and ns.db.guildButton or {}
        ns.db.guildButton.at = { point, relativePoint or point, x or 0, y or 0 }
    end
end

local refresh -- below

local function unfocus()
    if box and box:HasFocus() then
        box:ClearFocus()
    end
end

-- Ctrl+C (or Ctrl+X; Cmd on a Mac) with the line picked: the client has it on the clipboard. The keyboard
-- goes back to the game a moment later - the client copies on this same key press - so that your next Enter
-- opens the chat box. The two minutes begin again: you are at it.
local function copied()
    local item = shown
    if not item then
        return
    end
    if not item.copied then
        item.copied = true
        note("copied", item.name)
    end
    item.copiedAt = GetTime()
    texts()
    C_Timer.After(0.05, function()
        ns.SafeCall(unfocus)
    end)
end

local function copyKeyHeld()
    if IsControlKeyDown() then
        return true
    end
    return type(IsMetaKeyDown) == "function" and IsMetaKeyDown() and true or false
end

local function onBoxKey(_, key)
    if (key == "C" or key == "X") and copyKeyHeld() then
        ns.SafeCall(copied)
    end
end

-- the little x: not this one
local function dropShown()
    local item = shown
    if not item or item ~= GuildInvites.pending[1] then
        return
    end
    removePending(item)
    GuildInvites.stats.dropped = GuildInvites.stats.dropped + 1
    skip(item.name, item.asker, "you passed on it")
    note("dropped", item.name)
    refresh()
end

-- A plain window: no secure button, no chat frame's edit box - nothing the client guards.
local function build()
    if holder then
        return
    end
    holder = CreateFrame("Frame", "AKForeverAutoInviterGuildInvite", UIParent)
    holder:Hide() -- before the line exists: an edit box takes the keyboard when it is first shown
    holder:SetSize(320, 64)
    holder:SetFrameStrata("HIGH")
    holder:SetClampedToScreen(true)
    holder:SetMovable(true)
    holder:EnableMouse(true)
    holder:RegisterForDrag("LeftButton")
    holder:SetScript("OnDragStart", function(self) -- Shift-drag by the words above or below the line
        if IsShiftKeyDown() then
            moving = true
            self:StartMoving()
        end
    end)
    holder:SetScript("OnDragStop", function(self)
        if moving then
            moving = false
            self:StopMovingOrSizing()
            ns.SafeCall(savePlace)
        end
    end)
    local back = holder:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(holder)
    back:SetColorTexture(0.05, 0.05, 0.12, 0.92)
    holder.top = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    holder.top:SetPoint("TOP", holder, "TOP", 0, -6)
    holder.bottom = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    holder.bottom:SetPoint("BOTTOM", holder, "BOTTOM", 0, 6)

    box = CreateFrame("EditBox", "AKForeverAutoInviterGuildInviteLine", holder)
    box:SetAutoFocus(false) -- never the keyboard before your click on the line
    box:SetSize(300, 22)
    box:SetPoint("TOP", holder, "TOP", 0, -20)
    box:SetFontObject("GameFontHighlight")
    box:SetJustifyH("CENTER")
    local face = box:CreateTexture(nil, "BACKGROUND")
    face:SetAllPoints(box)
    face:SetColorTexture(0.10, 0.34, 0.14, 0.95)
    -- the key script is on the line only while the keyboard is: no key of yours passes through here otherwise
    box:SetScript("OnEditFocusGained", function(self)
        self:SetScript("OnKeyDown", onBoxKey)
        ns.SafeCall(function()
            local item = shown
            if item and not item.picked then
                item.picked = true
                note("picked", item.name)
            end
            restore(true)
            texts()
        end)
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self:SetScript("OnKeyDown", nil)
        self:HighlightText(0, 0)
    end)
    box:SetScript("OnMouseUp", function() -- the click itself puts the cursor somewhere: pick the whole line again
        if box:HasFocus() then
            ns.SafeCall(restore, true)
        end
    end)
    box:SetScript("OnTextChanged", function(_, userInput)
        if userInput then
            ns.SafeCall(restore, true)
        end
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    close = CreateFrame("Button", "AKForeverAutoInviterGuildInviteClose", holder)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -2, -2)
    close.label = close:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    close.label:SetPoint("CENTER", close, "CENTER", 0, 0)
    close.label:SetText("x")
    close:SetScript("OnClick", function()
        ns.SafeCall(dropShown)
    end)
    place()
    GuildInvites.holder, GuildInvites.box, GuildInvites.close = holder, box, close
end

-- The window shows the first waiting invite, or is away.
refresh = function()
    local item = GuildInvites.pending[1]
    if not item then
        shown = nil
        if holder then
            unfocus()
            holder:Hide()
        end
        return
    end
    build()
    if shown ~= item then
        unfocus() -- the next line is not picked for you: no key is taken unasked
        shown = item
        item.shownAt = GetTime()
        box:SetText(lineFor(item))
        box:SetCursorPosition(0)
        note("shown", item.name)
    end
    texts()
    holder:Show()
end

-- the one in the window, left alone too long, goes away - said so; the ones behind it have not begun to wait
local function expireBox()
    local item = GuildInvites.pending[1]
    if not item or item ~= shown or not item.shownAt then
        return
    end
    if GetTime() - (item.copiedAt or item.shownAt) > INVITE_WAIT_SECONDS then
        local minutes = math.floor(INVITE_WAIT_SECONDS / 60)
        removePending(item)
        GuildInvites.stats.inviteExpired = GuildInvites.stats.inviteExpired + 1
        if item.copied then
            skip(item.name, item.asker, "the line was copied, but the game gave no answer within " .. minutes .. " minutes")
        else
            skip(item.name, item.asker, "not sent within " .. minutes .. " minutes")
        end
        note("expired", item.name)
        refresh()
    end
end

-- switched off: what was waiting is gone, and the window with it
local function clearPending()
    if #GuildInvites.pending == 0 then
        return
    end
    for index = #GuildInvites.pending, 1, -1 do
        GuildInvites.pending[index] = nil
    end
    refresh()
end

function GuildInvites:Consider(text, sender)
    if not ns:GetOption("guildInvites") then
        return
    end
    local name = GuildInvites.Parse(text)
    if not name then
        return
    end
    local me = ns.NameKey(ns.playerName)
    if ns.NameKey(sender) == me then
        return -- your own line: you can invite them yourself
    end
    self.stats.requests = self.stats.requests + 1
    local key = ns.NameKey(name)
    local now = GetTime()
    if lastAsked[key] and now - lastAsked[key] < REPEAT_SECONDS then
        return
    end
    lastAsked[key] = now
    if key == me then
        return skip(name, sender, "that is you")
    end
    if not canInvite() then
        return skip(name, sender, "your guild rank may not invite", "- my guild rank may not invite")
    end
    if ns.Roster.guild[key] then
        return skip(name, sender, "already in the guild", "is already in the guild")
    end
    if #self.pending >= MAX_PENDING then
        return skip(name, sender, "too many guild invites are waiting to be sent")
    end
    -- the client lets the invite out only as a line you send yourself: it waits in the copy box
    local item = { name = name, key = key, asker = sender, at = now }
    self.pending[#self.pending + 1] = item
    refresh()
    local how = "it waits its turn in the box."
    if shown == item then
        how = "click the line in the box, Ctrl+C - then Enter, Ctrl+V, Enter."
    end
    ns:Print("guild invite for " .. name .. " (asked by " .. ns.DisplayName(sender) .. "): " .. how .. " Or type " .. lineFor(item))
end

------------------------------------------------------------------------
-- The server's answer: a system line, read through the client's own words for it. It alone says whether an
-- invite went out - for a line you pasted from the box, and for one you typed yourself.
------------------------------------------------------------------------
-- { global string, outcome, what is said after the name } - "ok" = invited
local ANSWERS = {
    { "ERR_GUILD_INVITE_S", "ok" },
    { "ERR_ALREADY_IN_GUILD_S", "in a guild", "is in a guild" },
    { "ERR_ALREADY_INVITED_TO_GUILD_S", "invited elsewhere", "already has a guild invite" },
    { "ERR_GUILD_PLAYER_NOT_FOUND_S", "not found", "is not online" },
    { "ERR_CHAT_PLAYER_NOT_FOUND_S", "not found", "is not online" },
    { "ERR_ALREADY_IN_YOUR_GUILD_S", "in your guild", "is already in the guild" },
}

-- "%s is already in a guild." -> "^(.+) is already in a guild%.$"
local function patternOf(format)
    if type(format) ~= "string" or ns.IsSecret(format) or not string.find(format, "%s", 1, true) then
        return nil
    end
    local escaped = string.gsub(format, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    escaped = string.gsub(escaped, "%%%%s", "(.+)", 1)
    escaped = string.gsub(escaped, "%%%%d", "%%d+")
    return "^" .. escaped .. "$"
end

-- The waiting invite the server's line is about. Asked for by one name only ("invite Tauri") and sent by you
-- with both ("/ginvite Tauri Hoof"): the one waiting under that first name, when it is the only one.
local function pendingFor(key)
    if not key then
        return nil
    end
    for _, item in ipairs(GuildInvites.pending) do
        if item.key == key then
            return item
        end
    end
    local first = string.match(key, "^%S+")
    local found
    for _, item in ipairs(GuildInvites.pending) do
        if item.key == first then
            if found then
                return nil
            end
            found = item
        end
    end
    return found
end

local function answered(item, outcome, said)
    removePending(item)
    GuildInvites.stats.answers = GuildInvites.stats.answers + 1
    if outcome == "ok" then
        GuildInvites.stats.invited = GuildInvites.stats.invited + 1
        record(item.name, item.asker, "invited", "guild invite, asked by " .. ns.DisplayName(item.asker))
        ns:Print("guild-invited " .. item.name .. " - asked by " .. ns.DisplayName(item.asker) .. ".")
        note("invited", item.name)
        GuildInvites:Say("auto invited: " .. item.name)
    else
        GuildInvites.stats.skipped = GuildInvites.stats.skipped + 1
        record(item.name, item.asker, "skipped", "the server: " .. outcome)
        ns:Print("the guild invite for " .. item.name .. " did not go through: " .. outcome .. ".")
        note("failed", item.name, outcome)
        couldNot(item.name, said)
    end
    refresh()
end

local function onSystem(_, text)
    if #GuildInvites.pending == 0 or type(text) ~= "string" or ns.IsSecret(text) then
        return
    end
    for _, answer in ipairs(ANSWERS) do
        local pattern = patternOf(_G[answer[1]])
        local who = pattern and string.match(text, pattern)
        if who then
            who = string.gsub(string.gsub(who, "^[\"']", ""), "[\"']$", "")
            local item = pendingFor(ns.NameKey(who))
            if item then
                answered(item, answer[2], answer[3])
                return
            end
        end
    end
    -- a line of the game that names someone waiting here, in words this addon does not know: kept in the
    -- saved file (three a request at most), to learn the server's wording from
    local lower = string.lower(text)
    for _, item in ipairs(GuildInvites.pending) do
        local first = string.match(item.key, "^%S+")
        if first and (item.unmatched or 0) < 3 and string.find(lower, first, 1, true) then
            item.unmatched = (item.unmatched or 0) + 1
            note("unmatched", item.name, string.sub(text, 1, 120))
            return
        end
    end
end

------------------------------------------------------------------------
-- Listening
------------------------------------------------------------------------
local function onGuildChat(_, text, sender)
    if not ns:GetOption("guildInvites") then
        return
    end
    GuildInvites.stats.heard = GuildInvites.stats.heard + 1
    if ns.AnySecret(text, sender) then
        return
    end
    GuildInvites:Consider(text, sender)
end

ns:On("CHAT_MSG_GUILD", onGuildChat)
ns:On("CHAT_MSG_OFFICER", onGuildChat)
ns:On("CHAT_MSG_SYSTEM", function(...)
    ns.SafeCall(onSystem, ...)
end)
ns:Listen("KEY_PRESS", function()
    sayNext()
end)
ns:Listen("OPTION_CHANGED", function()
    if not ns:GetOption("guildInvites") then
        ns.SafeCall(clearPending)
    end
end)
for _, event in ipairs({ "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
    ns:On(event, function(_, addon)
        if not ns.IsSecret(addon) and addon == ns.name then
            refusals = refusals + 1 -- the guild chat line, refused: sayNext reads this
        end
    end)
end
ns:Listen("LOGIN", function()
    C_Timer.NewTicker(1, function()
        ns.SafeCall(expireBox)
    end)
end)

function GuildInvites:Describe()
    return { on = ns:GetOption("guildInvites"), say = ns:GetOption("guildFeedback"), stats = self.stats,
        outbox = #self.outbox, pending = #self.pending, chatLocked = chatLocked(),
        box = { built = holder ~= nil, name = shown and shown.name or nil, line = shown and lineFor(shown) or nil,
            picked = shown and shown.picked or nil, copied = shown and shown.copied or nil, slash = slashWord() } }
end

ns:RegisterCommand("ginv", "on|off - when someone in guild chat asks 'can you invite First Last', the line '/ginvite First Last' comes up to copy: you paste it into the chat and send it; 'ginv say on|off' - the answer in the guild chat", function(rest)
    local word, more = string.match(string.lower(rest or ""), "^%s*(%S*)%s*(%S*)")
    if word == "say" then
        if more == "on" or more == "off" then
            ns:SetOption("guildFeedback", more == "on")
        end
        ns:Print("answers in the guild chat ('auto invited: First Last' / 'could not invite: ...'): " .. (ns:GetOption("guildFeedback") and "on, on your next key press." or "off."))
        return
    end
    if word == "on" or word == "off" then
        ns:SetOption("guildInvites", word == "on")
    elseif word ~= "" then
        ns:Print("'/autoinv ginv on', '/autoinv ginv off', '/autoinv ginv say on|off'.")
        return
    end
    ns:Print("guild invites from guild chat: " .. (ns:GetOption("guildInvites") and "|cff40ff40on|r - 'can you invite First Last' in guild chat brings up the line '/ginvite First Last': copy it, paste it into the chat, send it." or "|cffff4040off|r ('/autoinv ginv on')."))
end)

-- GuildInvites: someone in guild chat asks you to invite a person to the guild - the invite goes out, and
-- the guild chat hears how it went.
--
-- The user, 2026-11-07: "track guild chat for messages like: can you invite "first last" and send a guild
-- invite"; anyone in guild or officer chat may ask, and the invite goes out at once (the user's picks).
--
-- A request is a line in guild or officer chat with "invite" (or "ginv", "ginvite", "guild invite") and a
-- name after it - in quotes ("First Last", 'First Last') or the one or two words that follow, past "my alt",
-- "please" and the like ("invite Purr Gola to the guild pls" -> Purr Gola). "invite me", "can someone inv",
-- a bare "invite" name nobody: they are no guild requests, and stay the party keyword's business. A line
-- that is a guild request is never also a party request (Inviter.lua asks Claims first).
--
-- Not sent - and said, with the reason: when the switch is off (`/autoinv ginv on`, its own, account-wide,
-- starts off - independent of party inviting), when your rank may not invite (CanGuildInvite), for someone
-- already on the guild roster, for yourself, for your own lines, and for a name asked for again within a
-- minute. Sent with C_GuildInfo.Invite; the name as "First Last", the way it was typed, capitalised.
--
-- THE INVITE WAITS FOR YOUR NEXT KEY PRESS. The first try in the game, 2026-11-13 (report 18:12): sent the
-- moment the guild chat line came, the client refused it - ADDON_ACTION_FORBIDDEN, the "blocked from an action
-- only available to the Blizzard UI" error - and, the server never answering, the addon took the silence for
-- an invite and said "auto invited" in the guild chat. C_GuildInfo.Invite needs a key press or a click, like
-- the chat line does. So the invite waits for your next key press (Who.lua's key rider), INVITE_WAIT_SECONDS
-- at most, then is let go and said so. And a refusal from the client while an invite is out (heard on
-- ADDON_ACTION_FORBIDDEN / _BLOCKED, for this addon) makes it a failed invite - never "auto invited".
--
-- THE ANSWER IN THE GUILD CHAT (the user, 2026-11-07: "auto invited: first last" / "could not invite: first last
-- is in a guild"; option guildFeedback, on - `/autoinv ginv say on|off`). The server answers a guild invite
-- with a system line - "You have invited %s to join your guild." (ERR_GUILD_INVITE_S), "%s is already in a
-- guild." (ERR_ALREADY_IN_GUILD_S) and the like, read through the client's own global strings - and that
-- answer is what is said; with no answer within ANSWER_SECONDS the invite is taken as sent. An addon may not
-- chat on this realm on its own, only inside a key press (AKForeverNiceWarstomp's yell, proven 2026-10-01),
-- so the line waits for your next key press (Who.lua's key rider fires KEY_PRESS) - SAY_WAIT_SECONDS at most,
-- then it is let go. Lines in those two shapes are never read as requests, so two members running this addon
-- do not set each other off.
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

local REPEAT_SECONDS = 60     -- the same name asked for again within this: one invite is out already
local ANSWER_SECONDS = 4      -- the server's answer to an invite comes at once; none by then: taken as sent
local SAY_WAIT_SECONDS = 120  -- a line for the guild chat waits this long for a key press
local SAY_GAP = 1.5           -- one line per key press, this far apart at the least
local INVITE_WAIT_SECONDS = 120 -- an invite waits this long for a key press

GuildInvites.stats = { heard = 0, requests = 0, invited = 0, skipped = 0, answers = 0, unanswered = 0, said = 0,
    sayExpired = 0, sayFailed = 0 }
GuildInvites.waiting = {} -- invites sent, the server's answer not yet heard: { name, key, asker, at, entry }
GuildInvites.outbox = {}  -- lines for the guild chat, waiting for a key press: { text, at }
GuildInvites.pending = {} -- invites waiting for a key press: { name, key, asker, at }
GuildInvites.stats.blocked, GuildInvites.stats.inviteExpired = 0, 0
GuildInvites.stats.sayHeld = 0 -- lines kept in by the client's chat lockdown (each counted once)

local blockedAt -- GetTime() of the client's last refusal of an action of this addon
local refusals = 0 -- how many of them: two in one frame are two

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
                if NOBODY[low] then
                    return nil
                end
                if not LEADING[low] then
                    started = true
                    words[1] = word
                end
            elseif STOP[low] or NOBODY[low] then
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

local function send(name)
    local api = (C_GuildInfo and type(C_GuildInfo.Invite) == "function" and C_GuildInfo.Invite)
        or (type(GuildInvite) == "function" and GuildInvite) or nil
    if not api then
        return false, "this client has no C_GuildInfo.Invite"
    end
    local before = GetTime()
    local ok, err = pcall(api, name)
    if not ok then
        return false, "the invite failed (" .. tostring(err) .. ")"
    end
    if blockedAt and blockedAt >= before then
        GuildInvites.stats.blocked = GuildInvites.stats.blocked + 1
        return false, "the game blocked the invite"
    end
    return true
end

-- the invite itself, inside a key press
local function invite(item)
    local ok, why = send(item.name)
    if not ok then
        skip(item.name, item.asker, why, why == "the game blocked the invite" and "- the game blocked it" or nil)
        return
    end
    GuildInvites.stats.invited = GuildInvites.stats.invited + 1
    local entry = record(item.name, item.asker, "invited", "guild invite, asked by " .. ns.DisplayName(item.asker))
    GuildInvites.waiting[#GuildInvites.waiting + 1] = { name = item.name, key = item.key, asker = item.asker, at = GetTime(), entry = entry }
    ns:Print("guild-invited " .. item.name .. " - asked by " .. ns.DisplayName(item.asker) .. ".")
end

-- one waiting invite per key press; one nobody pressed a key for is let go
local function sendPending()
    local pending = GuildInvites.pending
    local now = GetTime()
    while pending[1] and now - pending[1].at > INVITE_WAIT_SECONDS do
        local item = table.remove(pending, 1)
        GuildInvites.stats.inviteExpired = GuildInvites.stats.inviteExpired + 1
        skip(item.name, item.asker, "no key press within " .. math.floor(INVITE_WAIT_SECONDS / 60) .. " minutes")
    end
    if pending[1] then
        invite(table.remove(pending, 1))
    end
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
    -- the client lets the invite out only inside a key press: it waits for your next one
    self.pending[#self.pending + 1] = { name = name, key = key, asker = sender, at = now }
    ns:Print("guild invite for " .. name .. " (asked by " .. ns.DisplayName(sender) .. ") goes out on your next key press.")
end

------------------------------------------------------------------------
-- The server's answer: a system line, read through the client's own words for it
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

local function waitingFor(key)
    for index, item in ipairs(GuildInvites.waiting) do
        if item.key == key then
            return index, item
        end
    end
end

local function answered(index, item, outcome, said)
    table.remove(GuildInvites.waiting, index)
    GuildInvites.stats.answers = GuildInvites.stats.answers + 1
    if outcome == "ok" then
        GuildInvites:Say("auto invited: " .. item.name)
        return
    end
    ns.Inviter:Record(item.entry, "skipped", "the server: " .. outcome)
    ns:Print("the guild invite for " .. item.name .. " did not go through: " .. outcome .. ".")
    couldNot(item.name, said)
end

local function onSystem(_, text)
    if #GuildInvites.waiting == 0 or type(text) ~= "string" or ns.IsSecret(text) then
        return
    end
    for _, answer in ipairs(ANSWERS) do
        local pattern = patternOf(_G[answer[1]])
        local who = pattern and string.match(text, pattern)
        if who then
            who = string.gsub(string.gsub(who, "^[\"']", ""), "[\"']$", "")
            local index, item = waitingFor(ns.NameKey(who))
            if index then
                answered(index, item, answer[2], answer[3])
                return
            end
        end
    end
end

-- no answer in time: the invite went
local function expire()
    local now = GetTime()
    for index = #GuildInvites.waiting, 1, -1 do
        local item = GuildInvites.waiting[index]
        if blockedAt and blockedAt >= item.at and blockedAt - item.at <= ANSWER_SECONDS then
            GuildInvites.stats.blocked = GuildInvites.stats.blocked + 1
            answered(index, item, "blocked by the game", "- the game blocked it")
        elseif now - item.at > ANSWER_SECONDS then
            GuildInvites.stats.unanswered = GuildInvites.stats.unanswered + 1
            answered(index, item, "ok")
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
    sendPending()
    expire()
    sayNext()
end)
for _, event in ipairs({ "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
    ns:On(event, function(_, addon)
        if not ns.IsSecret(addon) and addon == ns.name then
            blockedAt = GetTime()
            refusals = refusals + 1
        end
    end)
end
ns:Listen("LOGIN", function()
    C_Timer.NewTicker(1, function()
        ns.SafeCall(expire)
    end)
end)

function GuildInvites:Describe()
    return { on = ns:GetOption("guildInvites"), say = ns:GetOption("guildFeedback"), stats = self.stats,
        waiting = #self.waiting, outbox = #self.outbox, pending = #self.pending, chatLocked = chatLocked() }
end

ns:RegisterCommand("ginv", "on|off - when someone in guild chat asks 'can you invite First Last', guild-invite them; 'ginv say on|off' - the answer in the guild chat", function(rest)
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
    ns:Print("guild invites from guild chat: " .. (ns:GetOption("guildInvites") and "|cff40ff40on|r - 'can you invite First Last' in guild chat sends the invite." or "|cffff4040off|r ('/autoinv ginv on')."))
end)

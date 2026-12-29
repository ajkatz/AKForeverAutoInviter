-- Inviter: hears the keyword, weighs the rules, sends the invite.
--
-- A line in one of the chats you listen to (whispers, guild + officer, say + yell, public channels - each
-- a setting; the channels all of them, or only the ones you name) that is one of your keywords - the whole line, or with `anywhere` a word in it, case aside -
-- makes its sender a candidate, unless the line also holds one of your exclusion words. The candidate is then
-- weighed, in this order:
--   1. you can invite: ungrouped, or the group's leader (a raid's assistant too), with room left - a full
--      party is made a raid first when you let it (`raid on`);
--   2. guild / friends: when either list is switched on, the sender must be on one that is;
--   3. class: from the guild roster or friends list, else from the whisper's GUID (GetPlayerInfoByGUID);
--   4. level: from the guild roster or friends list, else by a /who on your next key press (Who.lua).
-- Before any of it, with `once` on: someone already invited this play session is left alone, unless they whisper.
-- After it: the server's answer is read - "already in a group" is tried again for two minutes - and a join
-- request (the game's Accept / Decline popup) goes through the same rules when `acceptRequests` is on.
-- What is not known and not asked for is not looked up: with every class allowed and no level range, a
-- stranger is invited the moment the line arrives. Each decision is kept (the window's Recent list, and
-- `/autoinv log`) with its reason; an invite is said in the chat, and so is a refusal to someone who whispered
-- you - the addon cannot answer them itself (an addon may not chat on this realm, measured 2026-10-01).
local _, ns = ...

local Inviter = {}
ns.Inviter = Inviter

local RECENT_MAX = 30
local REPEAT_SECONDS = 10 -- the same person saying the keyword again within this is one request
local RAID_SETTLE = 1     -- a moment for the new raid to form before the invite

local SOURCE_EVENTS = {
    whisper = { "CHAT_MSG_WHISPER" },
    guild = { "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER" },
    say = { "CHAT_MSG_SAY", "CHAT_MSG_YELL" },
    channel = { "CHAT_MSG_CHANNEL" },
}
Inviter.SOURCES = { "whisper", "guild", "say", "channel" }
Inviter.SOURCE_LABELS = { whisper = "Whispers", guild = "Guild", say = "Say / Yell", channel = "Channels", guildInvite = "Guild invite", request = "Join request" }

Inviter.stats = { heard = 0, matched = 0, invited = 0, skipped = 0, secretLines = 0, lookedUp = 0, otherChannel = 0, excluded = 0, once = 0,
    inGroup = 0, retries = 0, gaveUp = 0, declined = 0, notFound = 0, requests = 0, accepted = 0, requestsLeft = 0 }

local lastHeard = {}    -- [name key] = GetTime()
local lastExcluded = {} -- [name key] = GetTime(): a keyword line turned away for an exclusion word

------------------------------------------------------------------------
-- The keyword
------------------------------------------------------------------------
-- a chat line as it reads: colour codes out, a link as its text
local function plain(text)
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    return (string.gsub(text, "|H.-|h(.-)|h", "%1"))
end

-- Small letters in any alphabet, and classes spelled out in bytes: see "Text in any alphabet" in Core.lua
-- (field report 2026-12-26: the keyword "порт" did not invite).
local function clean(text)
    return ns.Lower(plain(text))
end

-- what may stand around a keyword that is the whole line: ASCII spaces, punctuation and control bytes
local EDGE = "[\1-\47\58-\64\91-\96\123-\127]"
local BARE = "^" .. EDGE .. "*(.-)" .. EDGE .. "*$"

-- a word with the pattern characters in it made plain
local function literal(word)
    return (string.gsub(word, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- the word as a pattern: a whole word wherever it starts / ends in a letter or a digit
local function wordPattern(word)
    local pattern = literal(word)
    if string.find(word, "^[" .. ns.WORD .. "]") then
        pattern = "%f[" .. ns.WORD .. "]" .. pattern
    end
    if string.find(word, "[" .. ns.WORD .. "]$") then
        pattern = pattern .. "%f[^" .. ns.WORD .. "]"
    end
    return pattern
end

function Inviter:Matches(text)
    if type(text) ~= "string" or ns.IsSecret(text) then
        return false
    end
    local line = clean(text)
    local bare = string.match(line, BARE) or line
    local anywhere = ns:GetOption("anywhere")
    for _, keyword in ipairs(ns:GetOption("keywords")) do
        local word = ns.Lower(keyword)
        if word ~= "" then
            if bare == word then
                return true
            end
            if anywhere and string.find(line, wordPattern(word)) then
                return true
            end
        end
    end
    return false
end

------------------------------------------------------------------------
-- Exclusion words (field report 2026-12-07: "LF Enchanter to do enchant XYZ in IF/Ironforge" - invite on "LF
-- Enchanter", but not those who want the enchanter in Ironforge). A line that matched a keyword and holds one
-- of these words, as a whole word, is turned away with the word as its reason. Case aside - except a word
-- typed in CAPITALS, which counts only in capitals (the user's pick, 2026-12-07): "IF" is the city, "if" is
-- in every other line. The list keeps a word as it is matched: small letters, or the capitals typed. The
-- capitals rule goes by the English letters of a word; a word in another alphabet counts whatever its case.
------------------------------------------------------------------------
local function capitals(word)
    return string.find(word, "[A-Z]") ~= nil and string.find(word, "[a-z]") == nil
end

-- the exclusion word this line holds, or nil
function Inviter:Excluded(text)
    local list = ns:GetOption("exclude")
    if type(text) ~= "string" or ns.IsSecret(text) or type(list) ~= "table" or #list == 0 then
        return nil
    end
    local shown = plain(text)
    local lowered = ns.Lower(shown)
    for _, word in ipairs(list) do
        if type(word) == "string" and word ~= "" then
            if string.find(capitals(word) and shown or lowered, wordPattern(word)) then
                return word
            end
        end
    end
    return nil
end

-- "Ironforge, IF, ironforge" -> { "ironforge", "IF" }; an empty text clears the list
function Inviter:SetExclusions(text)
    local list, seen = {}, {}
    for word in string.gmatch(type(text) == "string" and text or "", "[^,]+") do
        word = ns.Trim(word)
        if not capitals(word) then
            word = ns.Lower(word)
        end
        if word ~= "" and not seen[word] then
            seen[word] = true
            list[#list + 1] = word
        end
    end
    ns:SetOption("exclude", list)
    return list
end

------------------------------------------------------------------------
-- Channel picks (field report 2026-11-30: "/autoinv listen Lookingforgroup" was typed to hear the LFG channel
-- alone). With Channels on and nothing picked, every numbered channel is heard; with picks, only those are.
-- A pick is a channel's NAME: its number differs from character to character and the rules are shared, so a
-- number typed is turned into the name it stands for on this character. Names are compared by their base
-- ("General - Elwynn Forest", "1. General" and "general" are one channel), case and spaces aside.
------------------------------------------------------------------------
local CHANNEL_SHORT = { lfg = "lookingforgroup" }

local function channelBase(name)
    name = string.gsub(name, "^%s*%d+%.%s*", "") -- "4. LookingForGroup"
    name = string.gsub(name, "%s+%-%s+.*$", "")  -- "General - Elwynn Forest"
    return (string.match(name, "^%s*(.-)%s*$"))
end

local function channelKey(name)
    if ns.IsSecret(name) or type(name) ~= "string" then
        return nil
    end
    local key = string.lower((string.gsub(channelBase(name), "%s+", "")))
    if key == "" then
        return nil
    end
    return CHANNEL_SHORT[key] or key
end

-- the channels this character is in: { { number, name } ... } (GetChannelList: number, name, disabled for each)
local function joinedChannels()
    local list = {}
    local answer = ns.Readable(GetChannelList)
    if answer then
        for i = 1, #answer - 1 do
            if type(answer[i]) == "number" and type(answer[i + 1]) == "string" then
                list[#list + 1] = { number = answer[i], name = answer[i + 1] }
            end
        end
    end
    return list
end

local function pickIndex(picks, key)
    for index, pick in ipairs(picks) do
        if channelKey(pick) == key then
            return index
        end
    end
    return nil
end

local function hearChannels(on)
    local sources = ns:GetOption("sources")
    if (sources.channel and true or false) ~= on then
        sources.channel = on
        ns:SetOption("sources", sources)
    end
end

-- What was typed -> the name to keep, and whether this character is in that channel (nil: not known). A number
-- that stands for no channel here gives nothing.
function Inviter:ResolveChannel(word)
    word = type(word) == "string" and string.match(word, "^%s*(.-)%s*$") or ""
    local joined = joinedChannels()
    local number = tonumber(word)
    if number then
        for _, channel in ipairs(joined) do
            if channel.number == number then
                return channelBase(channel.name), true
            end
        end
        local answer = ns.Readable(GetChannelName, number) -- number, name
        if answer and type(answer[2]) == "string" and answer[2] ~= "" then
            return channelBase(answer[2]), true
        end
        return nil
    end
    local key = channelKey(word)
    if not key then
        return nil
    end
    for _, channel in ipairs(joined) do
        if channelKey(channel.name) == key then
            return channelBase(channel.name), true -- spelled as the client spells it
        end
    end
    if #joined == 0 then
        return word, nil
    end
    return word, false
end

-- Is a line from this channel one to weigh? By the channel's base name, else its "4. Name" form.
function Inviter:ChannelHeard(base, name)
    local picks = ns:GetOption("channels")
    if #picks == 0 then
        return true
    end
    local key = channelKey(base) or channelKey(name)
    return key ~= nil and pickIndex(picks, key) ~= nil
end

-- Pick a channel, or drop the pick; true when the picks changed.
function Inviter:PickChannel(name, on)
    local key = channelKey(name)
    if not key then
        return false
    end
    local picks = ns:GetOption("channels")
    local index = pickIndex(picks, key)
    if on and not index then
        picks[#picks + 1] = name
    elseif not on and index then
        table.remove(picks, index)
    else
        return false
    end
    ns:SetOption("channels", picks)
    return true
end

-- The window's box: "lfg, world, 4" replaces the picks (empty: none, so every channel). Picks that changed and
-- are not empty switch Channels on - a box left as it was does not. Returns whether they changed, and the
-- numbers that stand for no channel here.
function Inviter:SetChannelPicks(text)
    local picks, seen, unknown = {}, {}, {}
    for word in string.gmatch(type(text) == "string" and text or "", "[^,]+") do
        word = string.match(word, "^%s*(.-)%s*$")
        if word ~= "" then
            local name = self:ResolveChannel(word)
            local key = name and channelKey(name)
            if not key then
                unknown[#unknown + 1] = word
            elseif not seen[key] then
                seen[key] = true
                picks[#picks + 1] = name
            end
        end
    end
    local old = ns:GetOption("channels")
    local changed = #old ~= #picks
    for index, pick in ipairs(old) do
        changed = changed or channelKey(pick) ~= channelKey(picks[index])
    end
    if changed then
        ns:SetOption("channels", picks)
        if #picks > 0 then
            hearChannels(true)
        end
    end
    return changed, unknown
end

-- for the report: the picks, the channels this character is in, and the last channel line's name as it came
function Inviter:DescribeChannels()
    local picked, joined = {}, {}
    for index, pick in ipairs(ns:GetOption("channels")) do
        picked[index] = pick
    end
    for _, channel in ipairs(joinedChannels()) do
        joined[#joined + 1] = channel.number .. " " .. channel.name
    end
    return { picked = picked, joined = joined, last = Inviter.lastChannel }
end

------------------------------------------------------------------------
-- The rules
------------------------------------------------------------------------
function Inviter:ClassAllowed(token)
    return ns:GetOption("classes")[token] ~= false
end

function Inviter:ClassFilterOn()
    for _, class in ipairs(ns.Classes()) do
        if not self:ClassAllowed(class.token) then
            return true
        end
    end
    return false
end

function Inviter:LevelRange()
    local min = tonumber(ns:GetOption("minLevel")) or 1
    local max = tonumber(ns:GetOption("maxLevel"))
    return min, max
end

function Inviter:LevelFilterOn()
    local min, max = self:LevelRange()
    return min > 1 or max ~= nil
end

-- Class caps (the user, 2026-10-23: "no more than 6 of each class or something or no more than 3 druids"): one
-- number for every class and one per class, the class's own winning. The group is counted - you too - and
-- so is anyone invited in the last INVITE_PENDING seconds who has not joined yet, so a burst of asks cannot
-- go past the cap before the first of them has accepted.
local INVITE_PENDING = 120 -- an invite stands about two minutes
Inviter.pending = {}       -- [name key] = { class, at (GetTime()) }: invited, not in the group yet

function Inviter:ClassCap(token)
    local own = tonumber(ns:GetOption("classCaps")[token])
    if own then
        return own
    end
    return tonumber(ns:GetOption("capAll"))
end

function Inviter:CapsOn()
    if tonumber(ns:GetOption("capAll")) then
        return true
    end
    return next(ns:GetOption("classCaps")) ~= nil
end

-- a stranger's class must be known when a class is left off the list, or any class has a cap
function Inviter:NeedsClass()
    return self:ClassFilterOn() or self:CapsOn()
end

-- the group's members by class token, and their name keys
local function groupMembers()
    local members = {}
    local raid = ns.Readable(IsInRaid)
    local units = {}
    if raid and raid[1] then
        for i = 1, 40 do units[#units + 1] = "raid" .. i end -- a raid's units hold you too
    else
        units[1] = "player"
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    for _, unit in ipairs(units) do
        local name = ns.Readable(GetUnitName, unit, true)
        local key = name and ns.NameKey(name[1])
        if key then
            local class = ns.Readable(UnitClass, unit)
            members[key] = class and type(class[2]) == "string" and class[2] or false
        end
    end
    return members
end

-- how many of a class are in the group or on their way into it
function Inviter:ClassCount(token, exceptKey)
    local members = groupMembers()
    local count = 0
    for key, class in pairs(members) do
        if class == token and key ~= exceptKey then
            count = count + 1
        end
    end
    local now = GetTime()
    for key, pending in pairs(self.pending) do
        if members[key] ~= nil or now - pending.at > INVITE_PENDING then
            self.pending[key] = nil -- joined (counted above), or the invite has lapsed
        elseif pending.class == token and key ~= exceptKey then
            count = count + 1
        end
    end
    return count
end

-- a full party may become a raid: asked for, or every party you lead is made one anyway
function Inviter:RaidWhenFull()
    return ns:GetOption("autoRaid") or ns:GetOption("raidAlways")
end

local function rangeText(min, max)
    if max then
        return min .. "-" .. max
    end
    return min .. "+"
end

-- the group's members' name keys
local function groupKeys()
    local keys = {}
    local raid = ns.Readable(IsInRaid)
    local prefix, count = "party", 4
    if raid and raid[1] then
        prefix, count = "raid", 40
    end
    for i = 1, count do
        local name = ns.Readable(GetUnitName, prefix .. i, true)
        local key = name and ns.NameKey(name[1])
        if key then
            keys[key] = true
        end
    end
    return keys
end

-- nil when you may invite now; else the reason you may not, and whether a raid conversion would help
local function groupProblem(key)
    if groupKeys()[key] then
        return "already in your group"
    end
    local grouped = ns.Readable(IsInGroup)
    if not (grouped and grouped[1]) then
        return nil
    end
    local leader = ns.Readable(UnitIsGroupLeader, "player")
    local raid = ns.Readable(IsInRaid)
    raid = raid and raid[1]
    local assistant = raid and ns.Readable(UnitIsGroupAssistant, "player")
    if not ((leader and leader[1]) or (assistant and assistant[1])) then
        return "you are not the group's leader"
    end
    local members = ns.Readable(GetNumGroupMembers)
    members = members and members[1] or 0
    if raid then
        if members >= 40 then
            return "your raid is full"
        end
    elseif members >= 5 then
        return "your party is full", true
    end
    return nil
end
Inviter.GroupProblem = groupProblem

------------------------------------------------------------------------
-- Decisions, kept
------------------------------------------------------------------------
function Inviter:Record(record, outcome, reason)
    record.outcome, record.reason = outcome, reason
    local recent = ns.db.recent
    local found = false
    for _, kept in ipairs(recent) do
        if kept == record then
            found = true
        end
    end
    if not found then
        recent[#recent + 1] = record
        while #recent > RECENT_MAX do
            table.remove(recent, 1)
        end
    end
    ns:Log("decision", { name = record.name, source = record.source, outcome = outcome, reason = reason })
    ns:Fire("RECENT_CHANGED")
end

local function describe(record)
    local who = ns.ClassColored(record.class, ns.DisplayName(record.name))
    if record.level then
        who = who .. " (" .. record.level .. ")"
    end
    return who
end

-- What happened, written as it happens (the report is only written on '/autoinv diag'): the server's answers
-- to invites, the retries, the join requests. Newest last.
local EVENTS_MAX = 60

local function note(kind, name, text)
    local db = ns.db
    if not db then
        return
    end
    if type(db.invites) ~= "table" then
        db.invites = {}
    end
    if type(db.invites.events) ~= "table" then
        db.invites.events = {}
    end
    local events = db.invites.events
    events[#events + 1] = { at = time(), kind = kind, name = name, text = text }
    while #events > EVENTS_MAX do
        table.remove(events, 1)
    end
    ns:Log("invite_" .. kind, { name = name, text = text })
end

local function skip(record, reason)
    Inviter.stats.skipped = Inviter.stats.skipped + 1
    if record.request then
        -- a join request the rules turn away is not declined: the game's popup stays, for you to answer
        reason = reason .. " - their request is yours to answer"
        Inviter.stats.requestsLeft = Inviter.stats.requestsLeft + 1
        note("request_left", record.name, reason)
    end
    Inviter:Record(record, "skipped", reason)
    if record.source == "whisper" or record.request then
        ns:Print("not inviting " .. describe(record) .. ": " .. reason .. ".")
    end
end

------------------------------------------------------------------------
-- Once per person (field report 2026-12-09: a keyword that also stands in a seller's advertisement invited the
-- seller again every time the line came round). With `once` on, someone this addon has invited is not invited
-- a second time. The user's picks (2026-12-28):
--   - for this play session: the list is emptied at login and kept through a /reload;
--   - a whisper always invites: someone whispering the keyword again is asking you;
--   - joining resets it: whoever is seen in your group is off the list, so a member who dropped out can come
--     back - the rule holds for those who never joined, which is what an advertisement looks like.
-- Every invite is noted whether the rule is on or not, so switching it on covers the seller invited a minute
-- ago. The first line turned away is a decision in Recent; the same person's later lines are only counted, or
-- one advertiser would push everybody else out of the list.
------------------------------------------------------------------------
local ONCE_STALE = 24 * 3600 -- an entry this old is dropped at load, whatever the client says about a reload

local function onceList()
    local db = ns.db
    if not db then
        return {}
    end
    if type(db.once) ~= "table" then
        db.once = {}
    end
    return db.once
end

function Inviter:OnceOn()
    return ns:GetOption("once") == true
end

local function noteInvited(record)
    onceList()[record.key] = { name = ns.DisplayName(record.name), at = time(), turned = 0 }
end

-- Is this line from someone invited before, and so not to be weighed? Says so the first time.
local function invitedAlready(record)
    if record.source == "whisper" or record.request or not Inviter:OnceOn() then
        return false
    end
    local entry = onceList()[record.key]
    if type(entry) ~= "table" then
        return false
    end
    entry.turned = (tonumber(entry.turned) or 0) + 1
    Inviter.stats.once = Inviter.stats.once + 1
    if entry.turned == 1 then
        skip(record, "invited once already")
    end
    return true
end

-- Forget one person, or with no name everyone; how many were forgotten, and the name as it was kept.
function Inviter:OnceForget(name)
    local list = onceList()
    if name == nil then
        local gone = 0
        for key in pairs(list) do
            list[key] = nil
            gone = gone + 1
        end
        return gone
    end
    local key = ns.NameKey(name)
    local entry = key and list[key]
    if not entry then
        return 0
    end
    list[key] = nil
    return 1, type(entry) == "table" and entry.name or name
end

-- for the report and the chat: the switch, who is on the list, how many lines it turned away, the last load
function Inviter:DescribeOnce()
    local names = {}
    for key, entry in pairs(onceList()) do
        names[#names + 1] = type(entry) == "table" and entry.name or key
    end
    table.sort(names)
    return { on = self:OnceOn(), remembered = #names, names = names, turnedAway = self.stats.once, load = ns.db and ns.db.onceLoad }
end

-- whoever is in your group has joined: off the list
ns:On("GROUP_ROSTER_UPDATE", function()
    local list = ns.db and ns.db.once
    if type(list) ~= "table" or next(list) == nil then
        return
    end
    for key in pairs(groupKeys()) do
        if list[key] then
            list[key] = nil
            ns:Log("once_joined", { key = key })
        end
    end
end)

-- The first world after the addon loaded: a login empties the list, a /reload keeps it (the event's two flags:
-- first login, reloading). A client that names neither counts as a login. What was done is kept for the report.
local worldSeen = false
ns:On("PLAYER_ENTERING_WORLD", function(_, initialLogin, reloading)
    if worldSeen or not ns.db then
        return
    end
    worldSeen = true
    initialLogin = not ns.IsSecret(initialLogin) and initialLogin == true
    reloading = not ns.IsSecret(reloading) and reloading == true
    local list, now = onceList(), time()
    local kept, dropped = 0, 0
    for key, entry in pairs(list) do
        if reloading and type(entry) == "table" and type(entry.at) == "number" and now - entry.at <= ONCE_STALE then
            kept = kept + 1
        else
            list[key] = nil
            dropped = dropped + 1
        end
    end
    ns.db.onceLoad = { at = now, initialLogin = initialLogin, reloading = reloading, kept = kept, dropped = dropped }
    ns:Log("once_load", ns.db.onceLoad)
end)

local SENT_KEPT = 300 -- an invite is remembered this long for the server's word on it (a decline comes late)
local sent = {}       -- [name key] = { record, at (GetTime()) }: invites that went out
local retries = {}    -- [name key] = { record, since, tries, answered, hidden, turn }: in another group, tried again
local acceptRequest   -- (with the join requests, below)

local function invite(record)
    if record.request then
        acceptRequest(record)
        return
    end
    local api = C_PartyInfo and C_PartyInfo.InviteUnit
    if type(api) ~= "function" then
        skip(record, "this client has no C_PartyInfo.InviteUnit")
        return
    end
    local ok, err = pcall(api, record.name)
    if not ok then
        skip(record, "the invite failed (" .. tostring(err) .. ")")
        return
    end
    local now = GetTime()
    for key, out in pairs(sent) do
        if now - out.at > SENT_KEPT then
            sent[key] = nil
        end
    end
    sent[record.key] = { record = record, at = now }
    if retries[record.key] then
        return -- another try for someone in another group: what came of it is said when the server answers
    end
    Inviter.stats.invited = Inviter.stats.invited + 1
    Inviter.pending[record.key] = { class = record.class, at = GetTime() }
    noteInvited(record)
    Inviter:Record(record, "invited", Inviter.SOURCE_LABELS[record.source] or record.source)
    ns:Print("invited " .. describe(record) .. " - " .. string.lower(Inviter.SOURCE_LABELS[record.source] or record.source) .. ".")
end

-- the last steps, once class and level are known as far as they can be
local function decide(record)
    if record.class and not Inviter:ClassAllowed(record.class) then
        skip(record, ns.ClassName(record.class) .. " is not on your class list")
        return
    end
    if not record.class and Inviter:NeedsClass() then
        skip(record, "class unknown")
        return
    end
    local cap = record.class and Inviter:ClassCap(record.class)
    if cap then
        local have = Inviter:ClassCount(record.class, record.key)
        if have >= cap then
            skip(record, string.format("%d %ss already (max %d)", have, ns.ClassName(record.class), cap))
            return
        end
    end
    local min, max = Inviter:LevelRange()
    if record.level then
        if record.level < min or (max and record.level > max) then
            skip(record, "level " .. record.level .. ", you invite " .. rangeText(min, max))
            return
        end
    elseif Inviter:LevelFilterOn() then
        skip(record, "level unknown")
        return
    end
    -- the group may have changed while a /who was out
    local problem, raidWouldHelp = groupProblem(record.key)
    if problem and raidWouldHelp and Inviter:RaidWhenFull() then
        local convert = C_PartyInfo and C_PartyInfo.ConvertToRaid
        if type(convert) == "function" and pcall(convert) then
            ns:Log("raid_converted", { name = record.name })
            Inviter:Record(record, "waiting", "making the party a raid")
            C_Timer.After(RAID_SETTLE, function()
                ns.SafeCall(invite, record)
            end)
            return
        end
    end
    if problem then
        skip(record, problem)
        return
    end
    invite(record)
end

------------------------------------------------------------------------
-- The server's answer to an invite (CurseForge report, 2026-12-15: someone who asks while still in another
-- party is not invited - and not once they have left it either). An invite that goes out is answered with a
-- system line, read through the client's own words for it:
--   "%s is already in a group."   the invite did not reach them: it counts for nothing (class caps, the once
--                                 rule, the repeat window), and with `retryGrouped` on (the user's pick,
--                                 2026-12-29) it is sent again every RETRY_EVERY seconds for RETRY_FOR - the
--                                 addon cannot see them leave their group, only try. The first such line
--                                 shows in your chat as ever; the retries' lines are kept out of it.
--   "You have invited %s ..."     it went out: said for someone tried again. A retry that draws no answer at
--                                 all by the next look counts as gone out too.
--   "%s declines ..."             noted on the decision; their place under a class cap is free again.
--   "Cannot find player '%s'."    nobody by that name: no invite, said so.
-- Whether Forever words these lines this way is unmeasured: the client's texts are written to the saved file
-- at login (`invites.api`), and every answer read is an event there (`invites.events`).
------------------------------------------------------------------------
local ANSWER_SECONDS = 10 -- the server's word on an invite comes at once; a line later than this is about another
local RETRY_EVERY, RETRY_FOR = 15, 120
local ANSWERS = {
    { "ERR_ALREADY_IN_GROUP_S", "in_group" },
    { "ERR_INVITE_PLAYER_S", "invited" },
    { "ERR_DECLINE_GROUP_S", "declined" },
    { "ERR_BAD_PLAYER_NAME_S", "not_found" },
    { "ERR_CHAT_PLAYER_NOT_FOUND_S", "not_found" },
}
local answerPatterns = {}

-- a system line about an invite -> what it says, and whom it names (key, name)
local function readAnswer(text)
    if type(text) ~= "string" or ns.IsSecret(text) then
        return nil
    end
    local line
    for _, answer in ipairs(ANSWERS) do
        local pattern = answerPatterns[answer[1]]
        if pattern == nil then
            pattern = ns.FormatPattern(_G[answer[1]]) or false
            answerPatterns[answer[1]] = pattern
        end
        if pattern then
            line = line or plain(text)
            local name = string.match(line, pattern)
            if name then
                return answer[2], ns.NameKey(name), name
            end
        end
    end
    return nil
end

local function sourceLabel(record)
    return Inviter.SOURCE_LABELS[record.source] or record.source
end

-- the invite did not reach them: it counts for nothing, and they may ask again at once
local function undoInvited(record)
    Inviter.stats.invited = math.max(0, Inviter.stats.invited - 1)
    Inviter.pending[record.key] = nil
    onceList()[record.key] = nil
    lastHeard[record.key] = nil
end

-- a try reached them at last
local function wentOut(key, retry)
    retries[key] = nil
    local record = retry.record
    Inviter.stats.invited = Inviter.stats.invited + 1
    Inviter.pending[key] = { class = record.class, at = GetTime() }
    noteInvited(record)
    note("invited_after", record.name, retry.tries .. " tries")
    Inviter:Record(record, "invited", sourceLabel(record) .. ", once they left their group")
    ns:Print("invited " .. describe(record) .. " - they have left their other group.")
end

local retryTick

local function retryLater(key, retry)
    retry.turn = (retry.turn or 0) + 1
    local turn = retry.turn
    C_Timer.After(RETRY_EVERY, function()
        if retries[key] == retry and retry.turn == turn then
            ns.SafeCall(retryTick, key, retry)
        end
    end)
end

retryTick = function(key, retry)
    local record = retry.record
    if not retry.answered then
        wentOut(key, retry) -- the last try drew no "already in a group": it reached them
        return
    end
    if not ns:IsEnabled() or not ns:GetOption("retryGrouped") then
        retries[key] = nil
        skip(record, "still in another group when you switched " .. (ns:IsEnabled() and "the retries" or "inviting") .. " off")
        return
    end
    if GetTime() - retry.since >= RETRY_FOR - 1 then
        retries[key] = nil
        Inviter.stats.gaveUp = Inviter.stats.gaveUp + 1
        Inviter.stats.skipped = Inviter.stats.skipped + 1
        note("gave_up", record.name, retry.tries .. " tries")
        Inviter:Record(record, "skipped", "still in another group after two minutes")
        ns:Print("gave up on " .. describe(record) .. ": still in another group after two minutes.")
        return
    end
    retry.answered, retry.hidden, retry.tries = false, true, retry.tries + 1
    Inviter.stats.retries = Inviter.stats.retries + 1
    note("retry", record.name, "try " .. retry.tries)
    decide(record)
    if record.outcome == "skipped" then
        retries[key] = nil -- a rule turned them away meanwhile (a class cap reached, your group full): the rule said so
        return
    end
    retryLater(key, retry)
end

-- they asked again while being tried: no need to wait out the quarter minute
local function askedAgain(key)
    local retry = retries[key]
    if retry and retry.answered then
        retryTick(key, retry)
    end
end

ns:On("CHAT_MSG_SYSTEM", function(_, text)
    local kind, key, name = readAnswer(text)
    if not kind or not key then
        return
    end
    local retry, out = retries[key], sent[key]
    local fresh = out ~= nil and GetTime() - out.at <= ANSWER_SECONDS
    if kind == "in_group" then
        Inviter.stats.inGroup = Inviter.stats.inGroup + 1
        if retry then
            retry.answered = true
            note("in_group", name, "try " .. retry.tries)
        elseif not fresh then
            note("unmatched", name, "in a group, and no invite of ours just sent")
        else
            local record = out.record
            undoInvited(record)
            if not ns:GetOption("retryGrouped") then
                sent[key] = nil
                note("in_group", name, "not tried again")
                skip(record, "already in another group")
                return
            end
            retry = { record = record, since = GetTime(), tries = 1, answered = true, hidden = false }
            retries[key] = retry
            note("in_group", name, "trying again")
            Inviter:Record(record, "waiting", "in another group - trying again for two minutes")
            ns:Print(describe(record) .. " is in another group - trying again every " .. RETRY_EVERY .. " seconds for two minutes.")
            retryLater(key, retry)
        end
    elseif kind == "invited" then
        if retry then
            wentOut(key, retry)
        elseif fresh then
            note("invited", name)
        end
    elseif kind == "declined" then
        if out and out.record.outcome == "invited" then
            sent[key] = nil
            Inviter.pending[key] = nil
            Inviter.stats.declined = Inviter.stats.declined + 1
            note("declined", name)
            Inviter:Record(out.record, "invited", sourceLabel(out.record) .. " - declined")
        end
    elseif kind == "not_found" then
        if retry or fresh then
            local record = retry and retry.record or out.record
            if retry then
                retries[key] = nil
            else
                undoInvited(record)
            end
            sent[key] = nil
            Inviter.stats.notFound = Inviter.stats.notFound + 1
            note("not_found", name)
            skip(record, "the game finds nobody by that name")
        end
    end
end)

-- The line the server answers a retry with is no news: kept out of the chat. (A chat filter runs once per chat
-- window, before or after the handler above: it only reads.)
local function hideAnswer(_, _, text)
    local kind, key = readAnswer(text)
    local retry = kind == "in_group" and key and retries[key]
    return retry and retry.hidden or false
end
Inviter.HideAnswer = hideAnswer

------------------------------------------------------------------------
-- Join requests (CurseForge request, 2026-12-15: "auto accept whoever request to join party/raid"). Someone
-- who picks Request Invite on you or your group reaches the leader as an Accept / Decline popup:
-- GROUP_INVITE_CONFIRMATION, GetNextPendingInviteConfirmation, GetInviteConfirmationInfo and
-- RespondToInviteConfirmation - the client's own popup code (Blizzard_LFGUtil, Blizzard_StaticPopup_Game,
-- build 71619). With `acceptRequests` on (off by default) the requester goes through the SAME RULES as someone
-- who said the keyword (the user's pick, 2026-12-29): class list, class caps, level range, only guild /
-- friends. Who passes is accepted, and the client's popup for that request closed; who does not is LEFT TO YOU -
-- the popup stays, the addon never declines. The once rule does not apply: a request is asked of you, like a
-- whisper. A suggestion by a group member ("X suggests inviting Y") is not a request and is left alone.
--
-- UNMEASURED on Forever: that the event comes, what the info holds, and that the client lets an addon answer.
-- A refusal (ADDON_ACTION_FORBIDDEN during the call) is tried once: the request stays yours, it is said, and
-- nothing is tried again until the next /reload. Everything seen is an event in the saved file.
------------------------------------------------------------------------
local REQUEST_TYPE = 1 -- LE_INVITE_CONFIRMATION_REQUEST, where the client names it
local POPUP = "GROUP_INVITE_CONFIRMATION"
local handledRequests = {} -- [invite id] = true: looked at once
local answering            -- the record whose request is being answered: a refusal during the call is about it
local requestsBlocked = false

for _, event in ipairs({ "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
    ns:On(event, function(_, addon)
        if answering and not ns.IsSecret(addon) and addon == ns.name then
            answering.blocked = true
        end
    end)
end

-- the client's own popup for a request we answered: closed (closing it answers nothing)
local function closePopup(id)
    if type(StaticPopup_FindVisible) ~= "function" or type(StaticPopup_Hide) ~= "function" then
        return "no popup functions"
    end
    local ok, dialog = pcall(StaticPopup_FindVisible, POPUP, id)
    if not ok then
        return "popup look failed"
    end
    if type(dialog) ~= "table" or dialog.data ~= id then
        return "no popup"
    end
    return pcall(StaticPopup_Hide, POPUP, id) and "popup closed" or "popup close failed"
end

acceptRequest = function(record)
    local respond = RespondToInviteConfirmation
    if type(respond) ~= "function" then
        skip(record, "this client has no RespondToInviteConfirmation")
        return
    end
    if requestsBlocked then
        skip(record, "the game lets no addon answer a join request")
        return
    end
    answering = record
    local ok, err = pcall(respond, record.request, true)
    answering = nil
    if record.blocked then
        requestsBlocked = true
        if ns.db and type(ns.db.invites) == "table" then
            ns.db.invites.requestsBlocked = { at = time(), version = ns.version }
        end
        note("request_blocked", record.name)
        skip(record, "the game blocked the answer")
        ns:Print("the game does not let an addon answer a join request - not tried again until your next /reload.")
        return
    end
    if not ok then
        skip(record, "the answer failed (" .. tostring(err) .. ")")
        return
    end
    Inviter.stats.accepted = Inviter.stats.accepted + 1
    Inviter.stats.invited = Inviter.stats.invited + 1
    Inviter.pending[record.key] = { class = record.class, at = GetTime() }
    noteInvited(record)
    local id = record.request
    note("request_accepted", record.name, closePopup(id))
    Inviter:Record(record, "invited", sourceLabel(record))
    ns:Print("accepted " .. describe(record) .. "'s request to join.")
    C_Timer.After(0.2, function() -- the client's popup may come up after our answer
        ns.SafeCall(function()
            local late = closePopup(id)
            if late ~= "no popup" then
                note("request_popup", record.name, late .. ", late")
            end
        end)
    end)
end

-- type, name, guid, makes-a-raid, level - or nothing when the client will not say
local function requestInfo(id)
    if type(GetInviteConfirmationInfo) ~= "function" then
        return nil
    end
    local ok, kind, name, guid, _, convert, level = pcall(GetInviteConfirmationInfo, id)
    if not ok or ns.AnySecret(kind, name, guid, convert, level) then
        return nil
    end
    return kind, name, guid, convert, level
end

local function lookAtRequests()
    if type(GetNextPendingInviteConfirmation) ~= "function" then
        return
    end
    for _ = 1, 5 do
        local ok, id = pcall(GetNextPendingInviteConfirmation)
        if not ok or id == nil or ns.IsSecret(id) or handledRequests[id] then
            return -- none, or the one at the head is waiting for you
        end
        handledRequests[id] = true
        local kind, name, guid, convert, level = requestInfo(id)
        Inviter.stats.requests = Inviter.stats.requests + 1
        note("request_seen", type(name) == "string" and name or nil,
            "type " .. tostring(kind) .. ", level " .. tostring(level) .. (convert and ", makes a raid" or ""))
        local wanted = type(LE_INVITE_CONFIRMATION_REQUEST) == "number" and LE_INVITE_CONFIRMATION_REQUEST or REQUEST_TYPE
        if kind ~= wanted or type(name) ~= "string" then
            return
        end
        if not ns:IsEnabled() or not ns:GetOption("acceptRequests") then
            return
        end
        Inviter:Consider(name, guid, "request", { id = id, level = type(level) == "number" and level > 0 and level or nil })
    end
end

ns:On("GROUP_INVITE_CONFIRMATION", function()
    lookAtRequests()
end)

ns:Listen("LOGIN", function()
    -- what this client has for the two features, for the saved file
    local function text(value)
        return type(value) == "string" and not ns.IsSecret(value) and value or tostring(type(value))
    end
    ns.db.invites.api = {
        version = ns.version,
        nextRequest = type(GetNextPendingInviteConfirmation), requestInfo = type(GetInviteConfirmationInfo),
        respond = type(RespondToInviteConfirmation), requestType = tostring(LE_INVITE_CONFIRMATION_REQUEST),
        popupFind = type(StaticPopup_FindVisible), popupHide = type(StaticPopup_Hide),
        inGroup = text(ERR_ALREADY_IN_GROUP_S), invited = text(ERR_INVITE_PLAYER_S),
        declined = text(ERR_DECLINE_GROUP_S), notFound = text(ERR_BAD_PLAYER_NAME_S),
    }
    if type(ChatFrame_AddMessageEventFilter) == "function" then
        pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_SYSTEM", function(...)
            local hide = false
            ns.SafeCall(function(...)
                hide = hideAnswer(...)
            end, ...)
            return hide
        end)
    end
end)

-- for the report: the two switches, who is being tried again, whether the game refused a request's answer
function Inviter:DescribeInvites()
    local trying = {}
    for _, retry in pairs(retries) do
        trying[#trying + 1] = ns.DisplayName(retry.record.name) .. " (" .. retry.tries .. ")"
    end
    table.sort(trying)
    return { retry = ns:GetOption("retryGrouped") and true or false, requests = ns:GetOption("acceptRequests") and true or false,
        trying = trying, requestsBlocked = requestsBlocked }
end

-- `request`: a join request's { id, level } - weighed like a keyword line, accepted instead of invited
function Inviter:Consider(name, guid, source, request)
    if not ns:IsEnabled() then
        return
    end
    local key = ns.NameKey(name)
    if not key or key == ns.NameKey(ns.playerName) then
        return
    end
    local now = GetTime()
    if lastHeard[key] and now - lastHeard[key] < REPEAT_SECONDS then
        return
    end
    lastHeard[key] = now
    self.stats.matched = self.stats.matched + 1

    local record = { name = name, key = key, source = source, at = time(), request = request and request.id or nil }
    if retries[key] and not record.request then
        askedAgain(key) -- in another group and being tried again: tried now, no second round beside it
        return
    end
    if invitedAlready(record) then
        return
    end
    local problem, raidWouldHelp = groupProblem(key)
    if problem and not (raidWouldHelp and Inviter:RaidWhenFull()) then
        skip(record, problem)
        return
    end

    local known = ns.Roster:Find(name, guid)
    record.guild, record.friend = known.guild, known.friend
    local onlyGuild, onlyFriends = ns:GetOption("onlyGuild"), ns:GetOption("onlyFriends")
    if onlyGuild or onlyFriends then
        if not ((onlyGuild and known.guild) or (onlyFriends and known.friend)) then
            local lists = onlyGuild and onlyFriends and "your guild or friends" or (onlyGuild and "your guild" or "your friends")
            skip(record, "not in " .. lists)
            return
        end
    end

    record.level, record.class = known.level, known.class
    if request and not record.level then
        record.level = request.level -- a join request names the level
    end
    if not record.class and guid and not ns.IsSecret(guid) and type(GetPlayerInfoByGUID) == "function" then
        local info = ns.Readable(GetPlayerInfoByGUID, guid)
        record.class = info and type(info[2]) == "string" and info[2] or nil
    end

    local needLevel = self:LevelFilterOn() and not record.level
    local needClass = self:NeedsClass() and not record.class
    if needLevel or needClass then
        self.stats.lookedUp = self.stats.lookedUp + 1
        self:Record(record, "waiting", "/who on your next key press")
        if source == "whisper" then
            ns:Print(describe(record) .. " asked for an invite - their " .. (needLevel and "level" or "class") .. " comes by /who on your next key press.")
        end
        ns.Who:Want(name, function(info, why)
            if not info then
                skip(record, why == "no key press" and "no key press to /who them in time" or "the /who found nobody by that name")
                return
            end
            record.level = record.level or info.level
            record.class = record.class or info.class
            decide(record)
        end)
        return
    end
    decide(record)
end

-- A keyword line that holds an exclusion word: a decision like any other skip, but the person is not "heard" -
-- the same person asking again without the word is weighed at once.
function Inviter:TurnAway(name, source, word)
    local key = ns.NameKey(name)
    if not key or key == ns.NameKey(ns.playerName) then
        return
    end
    self.stats.excluded = self.stats.excluded + 1
    local now = GetTime()
    if lastExcluded[key] and now - lastExcluded[key] < REPEAT_SECONDS then
        return -- the same line again: one decision
    end
    lastExcluded[key] = now
    skip({ name = name, key = key, source = source, at = time() }, 'their line said "' .. word .. '"')
end

------------------------------------------------------------------------
-- Listening
------------------------------------------------------------------------
local function onChat(source)
    -- a channel line also names its channel: "4. LookingForGroup" (arg 4) and its base name (arg 9)
    return function(_, text, sender, _, channelName, _, _, _, _, channelBaseName, _, _, guid)
        if not ns:IsEnabled() or not ns:GetOption("sources")[source] then
            return
        end
        Inviter.stats.heard = Inviter.stats.heard + 1
        if ns.AnySecret(text, sender) then
            Inviter.stats.secretLines = Inviter.stats.secretLines + 1 -- a fight's chat: not readable, not ours
            return
        end
        if source == "channel" then
            Inviter.lastChannel = {
                name = not ns.IsSecret(channelName) and type(channelName) == "string" and channelName or nil,
                base = not ns.IsSecret(channelBaseName) and type(channelBaseName) == "string" and channelBaseName or nil,
            }
            if not Inviter:ChannelHeard(channelBaseName, channelName) then
                Inviter.stats.otherChannel = Inviter.stats.otherChannel + 1 -- a channel you did not pick
                return
            end
        end
        if source == "guild" and ns.GuildInvites and ns.GuildInvites:Claims(text) then
            return -- a guild invite request for someone else (GuildInvites.lua), not a party request
        end
        if Inviter:Matches(text) then
            local word = Inviter:Excluded(text)
            if word then
                Inviter:TurnAway(sender, source, word)
            else
                Inviter:Consider(sender, guid, source)
            end
        end
    end
end

for source, events in pairs(SOURCE_EVENTS) do
    for _, event in ipairs(events) do
        ns:On(event, onChat(source))
    end
end

------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------
local function onOff(word)
    word = string.lower(word or "")
    if word == "on" or word == "yes" or word == "1" then
        return true
    end
    if word == "off" or word == "no" or word == "0" then
        return false
    end
    return nil
end

function Inviter:Summary()
    local parts = {}
    parts[#parts + 1] = ns:IsEnabled() and "|cff40ff40on|r" or "|cffff4040off|r"
    parts[#parts + 1] = "keywords: " .. table.concat(ns:GetOption("keywords"), ", ") .. (ns:GetOption("anywhere") and " (anywhere)" or "")
    if #ns:GetOption("exclude") > 0 then
        parts[#parts + 1] = "not with: " .. table.concat(ns:GetOption("exclude"), ", ")
    end
    if self:OnceOn() then
        parts[#parts + 1] = "each person once"
    end
    if ns:GetOption("acceptRequests") then
        parts[#parts + 1] = "join requests accepted"
    end
    if not ns:GetOption("retryGrouped") then
        parts[#parts + 1] = "no retry"
    end
    local heard = {}
    for _, source in ipairs(self.SOURCES) do
        if ns:GetOption("sources")[source] then
            local label = string.lower(self.SOURCE_LABELS[source])
            if source == "channel" and #ns:GetOption("channels") > 0 then
                label = label .. " (" .. table.concat(ns:GetOption("channels"), ", ") .. ")"
            end
            heard[#heard + 1] = label
        end
    end
    parts[#parts + 1] = "from: " .. (#heard > 0 and table.concat(heard, ", ") or "nothing")
    local excluded = {}
    for _, class in ipairs(ns.Classes()) do
        if not self:ClassAllowed(class.token) then
            excluded[#excluded + 1] = class.name
        end
    end
    parts[#parts + 1] = #excluded > 0 and ("not: " .. table.concat(excluded, ", ")) or "every class"
    if self:CapsOn() then
        parts[#parts + 1] = "max " .. self:CapsText()
    end
    parts[#parts + 1] = "level " .. rangeText(self:LevelRange())
    if ns:GetOption("onlyGuild") or ns:GetOption("onlyFriends") then
        parts[#parts + 1] = "only " .. ((ns:GetOption("onlyGuild") and ns:GetOption("onlyFriends")) and "guild + friends" or (ns:GetOption("onlyGuild") and "guild" or "friends"))
    end
    if ns:GetOption("guildInvites") then
        parts[#parts + 1] = "guild invites from guild chat"
    end
    return table.concat(parts, " | ")
end

-- "6 of each, 3 Druids"
function Inviter:CapsText()
    local parts = {}
    local all = tonumber(ns:GetOption("capAll"))
    if all then
        parts[#parts + 1] = all .. " of each"
    end
    local caps = ns:GetOption("classCaps")
    for _, class in ipairs(ns.Classes()) do
        if caps[class.token] then
            parts[#parts + 1] = caps[class.token] .. " " .. class.name .. "s"
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or "none"
end

local function say()
    ns:Print(Inviter:Summary())
end

ns:RegisterCommand("on", "invite on this character", function()
    ns:SetEnabled(true)
    say()
end)
ns:RegisterCommand("off", "stop inviting on this character", function()
    ns:SetEnabled(false)
    say()
end)
ns:RegisterCommand("status", "the rules in one line", say)

ns:RegisterCommand("keywords", "<word, word ...> - the keywords, comma separated", function(rest)
    local list = {}
    for word in string.gmatch(rest, "[^,]+") do
        word = ns.Trim(word)
        if word ~= "" then
            list[#list + 1] = ns.Lower(word)
        end
    end
    if #list == 0 then
        ns:Print("keywords: " .. table.concat(ns:GetOption("keywords"), ", "))
        return
    end
    ns:SetOption("keywords", list)
    say()
end)

ns:RegisterCommand("exclude", "<word, word ...> - a keyword line holding one of these words is turned away; a word in CAPITALS counts only in capitals; 'off' clears them", function(rest)
    local typed = ns.Trim(rest or "")
    if typed == "" then
        local list = ns:GetOption("exclude")
        ns:Print(#list > 0 and ("not with: " .. table.concat(list, ", "))
            or "no exclusion words. '/autoinv exclude ironforge, IF' turns away a keyword line holding either.")
        return
    end
    local word = string.lower(typed)
    Inviter:SetExclusions((word == "off" or word == "none") and "" or typed)
    say()
end)

ns:RegisterCommand("once", "on|off - invite the same person only once per play session (a whisper always invites, and joining your group resets it); 'clear' forgets everyone, 'clear <name>' one person", function(rest)
    -- (ASCII spaces spelled out, as in the dispatcher: a name may be in any alphabet)
    local word, name = string.match(rest or "", "^([^ ]*) *(.-)$")
    word, name = string.lower(word or ""), ns.Trim(name or "")
    if word == "clear" or word == "forget" or word == "reset" then
        if name == "" then
            ns:Print("once per person: forgot " .. Inviter:OnceForget() .. " - anyone may be invited again.")
            return
        end
        local gone, kept = Inviter:OnceForget(name)
        ns:Print(gone > 0 and ("once per person: forgot " .. kept .. " - they may be invited again.")
            or ("once per person: nobody called " .. name .. " was invited this session."))
        return
    end
    local value = onOff(word)
    if value ~= nil then
        ns:SetOption("once", value)
    elseif word ~= "" then
        ns:Print("once on, once off, once clear or once clear <name>")
        return
    end
    local state = Inviter:DescribeOnce()
    local shown = {}
    for index = 1, math.min(#state.names, 8) do
        shown[index] = state.names[index]
    end
    local who = #state.names == 0 and "nobody invited this session yet"
        or (#state.names .. " invited this session: " .. table.concat(shown, ", ") .. (#state.names > 8 and ", ..." or ""))
    ns:Print("once per person: " .. (state.on and "|cff40ff40on|r - a guild, say or channel line invites nobody a second time; a whisper always invites"
        or "|cffff4040off|r - '/autoinv once on' invites the same person one time only") .. " | " .. who)
end)

ns:RegisterCommand("retry", "on|off - someone who is still in another group is invited again every 15 seconds for two minutes (on)", function(rest)
    local value = onOff(rest)
    if value ~= nil then
        ns:SetOption("retryGrouped", value)
    end
    local trying = Inviter:DescribeInvites().trying
    ns:Print("someone in another group: " .. (ns:GetOption("retryGrouped") and "|cff40ff40tried again|r every 15 seconds for two minutes"
        or "|cffff4040not tried again|r - they have to ask once more") .. (#trying > 0 and (" | trying now: " .. table.concat(trying, ", ")) or ""))
end)

ns:RegisterCommand("requests", "on|off - accept a join request (the game's Accept / Decline popup) from someone your rules let in; anyone else is left for you to answer (off)", function(rest)
    local value = onOff(rest)
    if value ~= nil then
        ns:SetOption("acceptRequests", value)
    end
    ns:Print("join requests: " .. (ns:GetOption("acceptRequests") and "|cff40ff40accepted|r for whoever passes your rules - anyone else is yours to answer"
        or "|cffff4040left to you|r - '/autoinv requests on' accepts whoever passes your rules")
        .. (Inviter:DescribeInvites().requestsBlocked and " | the game refused the addon's answer this session" or ""))
end)

ns:RegisterCommand("anywhere", "on|off - the keyword as a word anywhere in the line, not only on its own", function(rest)
    local value = onOff(rest)
    if value == nil then
        value = not ns:GetOption("anywhere")
    end
    ns:SetOption("anywhere", value)
    say()
end)

ns:RegisterCommand("listen", "whisper|guild|say|channel on|off - where the keyword is heard; a channel's name or number (LookingForGroup, 4) on|off hears only the channels you name, 'channel all' every one again", function(rest)
    local typed, word = string.match(rest, "^(%S+)%s*(%S*)")
    local source = typed and string.lower(typed)
    if source == "whispers" then source = "whisper" elseif source == "yell" then source = "say" elseif source == "channels" then source = "channel" end
    if not source then
        ns:Print("listen to what? whisper, guild, say or channel - or a channel's name or number (LookingForGroup, 4) to hear only that channel")
        return
    end
    if source == "channel" and string.lower(word) == "all" then
        ns:SetOption("channels", {})
        hearChannels(true)
        say()
        return
    end
    if not SOURCE_EVENTS[source] then -- not a kind of chat: a channel to pick, by name or number
        local name, joined = Inviter:ResolveChannel(typed)
        if not name then
            ns:Print("this character is in no channel " .. typed .. " - type the channel's name instead.")
            return
        end
        local on = onOff(word)
        if on == nil then
            on = not Inviter:ChannelHeard(name) or #ns:GetOption("channels") == 0
        end
        local changed = Inviter:PickChannel(name, on)
        if not on and not changed then -- never picked: nothing to drop, and no way to hear "all but this one"
            ns:Print(name .. " is not one of the picked channels - nothing changed. A channel can be picked, not left out.")
            return
        end
        if on then
            hearChannels(true)
            if joined == false then
                ns:Print("note: this character is in no channel called " .. name .. " right now - kept all the same.")
            end
        elseif #ns:GetOption("channels") == 0 and ns:GetOption("sources").channel then
            hearChannels(false) -- not suddenly every channel
            ns:Print("no channel picked any more - channels switched off ('/autoinv listen channel on' hears every channel).")
        end
        say()
        return
    end
    local sources = ns:GetOption("sources")
    local value = onOff(word)
    if value == nil then
        value = not sources[source]
    end
    sources[source] = value
    ns:SetOption("sources", sources)
    say()
end)

ns:RegisterCommand("class", "<class> on|off, or all - which classes are invited", function(rest)
    local word, value = string.match(rest, "^(%S+)%s*(%S*)")
    local classes = ns:GetOption("classes")
    if word and string.lower(word) == "all" then
        for token in pairs(classes) do
            classes[token] = nil
        end
        ns:SetOption("classes", classes)
        say()
        return
    end
    local token = ns.ClassToken(word)
    if not token then
        ns:Print("which class? " .. (word or ""))
        return
    end
    local on = onOff(value)
    if on == nil then
        on = not Inviter:ClassAllowed(token)
    end
    if on then classes[token] = nil else classes[token] = false end
    ns:SetOption("classes", classes)
    say()
end)

ns:RegisterCommand("max", "<n> | <class> <n|off> | off - no more than n of each class, or of one class", function(rest)
    local first, second = string.match(rest, "^(%S*)%s*(%S*)")
    first = string.lower(first or "")
    local caps = ns:GetOption("classCaps")
    if first == "" then
        ns:Print("class caps: " .. Inviter:CapsText())
        return
    end
    if first == "off" or first == "none" then
        ns:SetOption("capAll", nil)
        for token in pairs(caps) do
            caps[token] = nil
        end
        ns:SetOption("classCaps", caps)
    elseif tonumber(first) then
        ns:SetOption("capAll", math.max(0, math.floor(tonumber(first))))
    else
        local token = ns.ClassToken(first) or ns.ClassToken((string.gsub(first, "s$", ""))) -- "druids" too
        if not token then
            ns:Print("which class? " .. first)
            return
        end
        local n = tonumber(second)
        caps[token] = n and math.max(0, math.floor(n)) or nil -- "off" (or nothing) takes the class's own cap away
        ns:SetOption("classCaps", caps)
    end
    ns:Print("class caps: " .. Inviter:CapsText())
end)

ns:RegisterCommand("level", "<min> [max] - the levels invited ('level 1' for any)", function(rest)
    local min, max = string.match(rest, "^(%d+)%s*%-?%s*(%d*)")
    min, max = tonumber(min), tonumber(max)
    if not min then
        ns:Print("level " .. rangeText(Inviter:LevelRange()))
        return
    end
    if max and max < min then
        min, max = max, min
    end
    ns:SetOption("minLevel", math.max(1, min))
    ns:SetOption("maxLevel", max)
    say()
end)

ns:RegisterCommand("only", "guild|friends|both|none - invite only your guild and/or friends", function(rest)
    local word = string.lower(rest or "")
    local guild, friends
    if word == "guild" then guild, friends = true, false
    elseif word == "friends" or word == "friend" then guild, friends = false, true
    elseif word == "both" then guild, friends = true, true
    elseif word == "none" or word == "off" or word == "anyone" then guild, friends = false, false
    else
        ns:Print("only guild, friends, both or none")
        return
    end
    ns:SetOption("onlyGuild", guild)
    ns:SetOption("onlyFriends", friends)
    say()
end)

ns:RegisterCommand("raid", "full|always|off - make a full party (or any party you lead) a raid", function(rest)
    local word = string.lower(rest or "")
    if word == "always" then
        ns:SetOption("autoRaid", true)
        ns:SetOption("raidAlways", true)
    elseif word == "full" or word == "on" then
        ns:SetOption("autoRaid", true)
        ns:SetOption("raidAlways", false)
    elseif word == "off" then
        ns:SetOption("autoRaid", false)
        ns:SetOption("raidAlways", false)
    end
    local mode = ns:GetOption("raidAlways") and "any party you lead" or (ns:GetOption("autoRaid") and "a full party" or "off")
    ns:Print("party -> raid: " .. mode)
end)

ns:RegisterCommand("setup", "save <name> | load <name> | delete <name> - every rule saved under a name and loaded in one go; '/autoinv setup' lists them, '/autoinv setup <name>' loads one", function(rest)
    local Setups = ns.Setups
    local word, name = string.match(rest or "", "^%s*(%S*)%s*(.-)%s*$")
    local verb = string.lower(word or "")
    if verb == "" then
        local names = Setups:Names()
        ns:Print(#names > 0 and ("setups: " .. table.concat(names, ", ") .. " - '/autoinv setup <name>' loads one, 'setup save <name>' saves the rules as they are.")
            or "no setups yet - '/autoinv setup save <name>' saves the rules as they are.")
        return
    end
    if verb == "save" then
        local setup, replaced = Setups:Save(name)
        if not setup then
            ns:Print("'/autoinv setup save <name>'.")
            return
        end
        ns:Print((replaced and "setup replaced: " or "setup saved: ") .. setup.name .. " - " .. Inviter:Summary())
        return
    end
    if verb == "delete" or verb == "remove" then
        local setup = Setups:Delete(name)
        ns:Print(setup and ("setup deleted: " .. setup.name) or ("no setup named " .. name .. "."))
        return
    end
    if verb == "load" then
        word = name
    else
        word = rest -- '/autoinv setup Raid night': the whole rest is the name
    end
    local setup = Setups:Load(word)
    if not setup then
        ns:Print("no setup named " .. tostring(word) .. ". '/autoinv setup' lists them.")
        return
    end
    ns:Print("setup loaded: " .. setup.name .. " - " .. Inviter:Summary())
end)

ns:RegisterCommand("log", "the last decisions", function()
    local recent = ns.db.recent
    if #recent == 0 then
        ns:Print("nobody has asked yet.")
        return
    end
    ns:Print("the last " .. math.min(#recent, 10) .. ":")
    for index = math.max(1, #recent - 9), #recent do
        local record = recent[index]
        print("   " .. date("%H:%M", record.at) .. " " .. describe(record) .. " - " .. tostring(record.outcome) .. (record.reason and (": " .. record.reason) or ""))
    end
end)

ns:RegisterCommand("diag", "write a report into the saved file (and say the short of it)", function()
    local errors = {}
    for err, count in pairs(ns.errors) do
        errors[#errors + 1] = { error = err, count = count }
    end
    ns.db.diag = {
        version = ns.version, at = time(), character = ns.characterKey, savedState = ns.savedStateSource,
        summary = Inviter:Summary(), stats = Inviter.stats, who = ns.Who:Describe(), roster = ns.Roster.stats, promote = ns.Promote:Describe(),
        guildInvites = ns.GuildInvites and ns.GuildInvites:Describe() or nil, channels = Inviter:DescribeChannels(),
        once = Inviter:DescribeOnce(), invites = Inviter:DescribeInvites(),
        text = ns.TextTable(),
        unknownEvents = ns.unknownEvents, blocked = ns.blocked, errors = errors, log = ns.sessionLog,
    }
    local who = ns.Who.stats
    ns:Print(string.format("heard %d, matched %d, invited %d, skipped %d; /who asked %d, found %d, missing %d, expired %d; guild %d, friends %d; %d errors, %d blocked - written to the saved file at logout or /reload.",
        Inviter.stats.heard, Inviter.stats.matched, Inviter.stats.invited, Inviter.stats.skipped, who.asked, who.found, who.missing, who.expired,
        ns.Roster.stats.guildSize, ns.Roster.stats.friendCount, #errors, #ns.blocked))
end)

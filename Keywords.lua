-- Alerts for chosen words in chat.
--
-- When a keyword (or your own name, if turned on) comes up in public, group
-- or guild chat, a notice pops up near the top of the screen with who said
-- it and where, and a sound plays. The word is also coloured in the chat
-- window so it is easy to find in the scrollback.
--
-- Keywords match whole words, ignoring case (A-Z plus Å, Ä and Ö): "mount"
-- matches "Mount?" but not "mountain". A * at either end stands for the rest
-- of the word:
--   heal*   words starting with "heal": heal, healer, healing
--   *heal   words ending in "heal": heal, overheal
--   *heal*  words containing "heal": all of the above, and unhealthy
-- The whole word is what gets coloured and shown in the alert.
--
-- Each keyword has its own set of chats it is checked in (Keywords.CHATS),
-- and so does your name. New keywords start with DEFAULT_CHATS.
--
-- Whispers are left out: they get their own window (see Whispers.lua).

local _, ns = ...

local Keywords = {};
ns.Keywords = Keywords;

local SOURCES = {
    CHAT_MSG_SAY = "Say",
    CHAT_MSG_YELL = "Yell",
    CHAT_MSG_EMOTE = "Emote",
    CHAT_MSG_GUILD = "Guild",
    CHAT_MSG_OFFICER = "Officer",
    CHAT_MSG_PARTY = "Party",
    CHAT_MSG_PARTY_LEADER = "Party",
    CHAT_MSG_RAID = "Raid",
    CHAT_MSG_RAID_LEADER = "Raid",
    CHAT_MSG_RAID_WARNING = "Raid Warning",
    CHAT_MSG_INSTANCE_CHAT = "Instance",
    CHAT_MSG_INSTANCE_CHAT_LEADER = "Instance",
    CHAT_MSG_CHANNEL = "Channel",
    CHAT_MSG_COMMUNITIES_CHANNEL = "Community",
};

local CHAT_TYPES = {
    CHAT_MSG_SAY = "SAY", CHAT_MSG_YELL = "YELL", CHAT_MSG_EMOTE = "EMOTE",
    CHAT_MSG_GUILD = "GUILD", CHAT_MSG_OFFICER = "OFFICER",
    CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY",
    CHAT_MSG_RAID = "RAID", CHAT_MSG_RAID_LEADER = "RAID", CHAT_MSG_RAID_WARNING = "RAID_WARNING",
    CHAT_MSG_INSTANCE_CHAT = "INSTANCE_CHAT", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE_CHAT",
};

-- The same person repeating a keyword only alerts once in this many seconds.
local SENDER_COOLDOWN = 20;

-- The chats a keyword can be checked in, in the order the settings show them.
Keywords.CHATS = {
    { key = "guild", label = "Guild and officer", short = "Guild" },
    { key = "party", label = "Party", short = "Party" },
    { key = "raid", label = "Raid and raid warning", short = "Raid" },
    { key = "say", label = "Say, yell and emotes", short = "Say" },
    { key = "general", label = "General", short = "General" },
    { key = "trade", label = "Trade", short = "Trade" },
    { key = "lfg", label = "LookingForGroup", short = "LFG" },
    { key = "other", label = "Other channels", short = "Other" },
};

local DEFAULT_CHATS = { guild = true, party = true, raid = true };

local EVENT_CHAT = {
    CHAT_MSG_SAY = "say", CHAT_MSG_YELL = "say", CHAT_MSG_EMOTE = "say",
    CHAT_MSG_GUILD = "guild", CHAT_MSG_OFFICER = "guild",
    CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party",
    CHAT_MSG_INSTANCE_CHAT = "party", CHAT_MSG_INSTANCE_CHAT_LEADER = "party",
    CHAT_MSG_RAID = "raid", CHAT_MSG_RAID_LEADER = "raid", CHAT_MSG_RAID_WARNING = "raid",
};

-- Which of Keywords.CHATS a message belongs to. General and Trade are known
-- by their channel ids; the name check covers clients where they differ and
-- LookingForGroup. Channel names are only recognised in English.
local function ChatFor(event, zoneChannelID, channelBaseName)
    local chat = EVENT_CHAT[event];
    if chat then
        return chat;
    end
    if event == "CHAT_MSG_CHANNEL" then
        if zoneChannelID == 1 then
            return "general";
        elseif zoneChannelID == 2 then
            return "trade";
        end
        local name = type(channelBaseName) == "string" and channelBaseName:match("^%a+");
        if name == "General" then
            return "general";
        elseif name == "Trade" then
            return "trade";
        elseif name == "LookingForGroup" then
            return "lfg";
        end
    end
    return "other";
end

local patterns = {}; -- { pattern = Lua pattern, chats = set } per keyword
local lastAlert = {}; -- [sender] = GetTime()

-- Letters and digits, including the bytes of letters like å, ä and ö, so
-- "mount" does not match inside "mountåsen" and "smör" not inside "smörgås".
local WORD_CHAR = "[%w\128-\255]";
local NOT_WORD_CHAR = "[^%w\128-\255]";

local function Escape(text)
    return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"));
end

local function Compile(word)
    local openEnd = word:sub(-1) == "*";
    if openEnd then
        word = word:sub(1, -2);
    end
    local openStart = word:sub(1, 1) == "*";
    if openStart then
        word = word:sub(2);
    end
    if word == "" then
        return nil;
    end

    local pattern = Escape(ns.Lower(word));

    -- Each open end takes in the rest of the word on that side.
    if openStart then
        pattern = WORD_CHAR .. "*" .. pattern;
    end
    if openEnd then
        pattern = pattern .. WORD_CHAR .. "*";
    end

    -- Then the match has to start and end on word boundaries.
    if openStart or word:find("^" .. WORD_CHAR) then
        pattern = "%f" .. WORD_CHAR .. pattern;
    end
    if openEnd or word:find(WORD_CHAR .. "$") then
        pattern = pattern .. "%f" .. NOT_WORD_CHAR;
    end
    return pattern;
end

local function AddPattern(word, chats)
    local pattern = Compile(word);
    if pattern then
        table.insert(patterns, { pattern = pattern, chats = chats });
    end
end

function Keywords.Rebuild()
    wipe(patterns);
    for _, entry in ipairs(ns.db.keywords) do
        AddPattern(entry.word, entry.chats);
    end
    if ns.db.alertOnName and ns.playerName then
        AddPattern(ns.playerName, ns.db.nameChats);
    end
end

-- "Guild, Party, Raid", "all chats" or "no chats".
function Keywords.ChatSummary(chats)
    local names = {};
    for _, chat in ipairs(Keywords.CHATS) do
        if chats[chat.key] then
            table.insert(names, chat.short);
        end
    end
    if #names == #Keywords.CHATS then
        return "all chats";
    elseif #names == 0 then
        return "no chats";
    end
    return table.concat(names, ", ");
end

-- Normalises user input: trimmed, lower case. Returns nil if empty.
local function Clean(word)
    word = ns.Lower(strtrim(word or ""));
    return word ~= "" and word or nil;
end

-- The saved entry for a word, and its place in the list.
function Keywords.Get(word)
    word = Clean(word);
    for index, entry in ipairs(ns.db.keywords) do
        if entry.word == word then
            return entry, index;
        end
    end
end

-- Returns the new entry, or nil if the word is empty or already there.
function Keywords.Add(word)
    word = Clean(word);
    if not word or Keywords.Get(word) then
        return nil;
    end
    local entry = { word = word, chats = CopyTable(DEFAULT_CHATS) };
    table.insert(ns.db.keywords, entry);
    table.sort(ns.db.keywords, function(a, b) return a.word < b.word; end);
    Keywords.Rebuild();
    return entry;
end

function Keywords.Remove(word)
    local _, index = Keywords.Get(word);
    if not index then
        return false;
    end
    table.remove(ns.db.keywords, index);
    Keywords.Rebuild();
    return true;
end

--------------------------------------------------------------------------------
-- Matching
--------------------------------------------------------------------------------

-- The readable text of a chat message: link targets, colour codes and
-- textures removed, link labels kept.
local function PlainText(text)
    text = text:gsub("|H.-|h", ""):gsub("|h", "");
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "");
    text = text:gsub("|T.-|t", " "):gsub("|A.-|a", " ");
    return text;
end

-- Returns the word that matched, as written in the message, or nil. Only
-- keywords checked in the given chat count.
local function FindKeyword(text, chat)
    local plain = PlainText(text);
    local lower = ns.Lower(plain);
    for _, keyword in ipairs(patterns) do
        if keyword.chats[chat] then
            local first, last = lower:find(keyword.pattern);
            if first then
                return plain:sub(first, last);
            end
        end
    end
end

-- [first, last] ranges of every keyword in a piece of plain text.
local function FindRanges(text, chat)
    local lower = ns.Lower(text);
    local ranges = {};
    for _, keyword in ipairs(patterns) do
        local init = 1;
        while keyword.chats[chat] do
            local first, last = lower:find(keyword.pattern, init);
            if not first or last < first then
                break;
            end
            table.insert(ranges, { first, last });
            init = last + 1;
        end
    end
    table.sort(ranges, function(a, b) return a[1] < b[1]; end);
    return ranges;
end

local function HighlightPlain(text, chat)
    local ranges = FindRanges(text, chat);
    if #ranges == 0 then
        return text;
    end

    local open = "|cff" .. ns.db.highlightColor;
    local parts = {};
    local pos = 1;
    for _, range in ipairs(ranges) do
        if range[1] >= pos then -- skip overlaps
            table.insert(parts, text:sub(pos, range[1] - 1));
            table.insert(parts, open .. text:sub(range[1], range[2]) .. "|r");
            pos = range[2] + 1;
        end
    end
    table.insert(parts, text:sub(pos));
    return table.concat(parts);
end

-- The end of the escape sequence that starts at text[i] (which is "|").
local function EscapeEnd(text, i)
    local kind = text:sub(i + 1, i + 1);
    local closers = { H = "|h.-|h", T = "|t", A = "|a", K = "|k" };
    if closers[kind] then
        local _, last = text:find(closers[kind], i + 2);
        return last or #text;
    end
    if kind == "c" then
        return i + 9; -- |cAARRGGBB
    end
    return i + 1; -- |r, |n, || and so on
end

-- Colours keywords in a chat message, leaving links, textures and colour
-- codes alone.
local function Highlight(text, chat)
    local parts = {};
    local pos = 1;
    while pos <= #text do
        local bar = text:find("|", pos, true);
        if not bar then
            table.insert(parts, HighlightPlain(text:sub(pos), chat));
            break;
        end
        if bar > pos then
            table.insert(parts, HighlightPlain(text:sub(pos, bar - 1), chat));
        end
        local last = EscapeEnd(text, bar);
        table.insert(parts, text:sub(bar, last));
        pos = last + 1;
    end
    return table.concat(parts);
end

--------------------------------------------------------------------------------
-- Alerts
--------------------------------------------------------------------------------

local function SourceLabel(event, channelBaseName)
    if (event == "CHAT_MSG_CHANNEL" or event == "CHAT_MSG_COMMUNITIES_CHANNEL")
        and type(channelBaseName) == "string" and channelBaseName ~= "" then
        return channelBaseName;
    end
    return SOURCES[event];
end

local function SenderText(sender, guid)
    local name = ns.ShortName(sender);
    if guid and guid ~= "" then
        local _, class = GetPlayerInfoByGUID(guid);
        if class then
            return "|cff" .. ns.ClassColorHex(class) .. name .. "|r";
        end
    end
    return name;
end

function Keywords.Alert(event, text, sender, guid, word, channelBaseName)
    local isGuild = event == "CHAT_MSG_GUILD" or event == "CHAT_MSG_OFFICER";
    local r, g, b = ns.ChatColor(CHAT_TYPES[event] or "CHANNEL", 1, 0.75, 0.75);

    ns.ShowToast({
        title = format("\"%s\" in %s", word, SourceLabel(event, channelBaseName)),
        text = SenderText(sender, guid) .. ": " .. text,
        color = { r, g, b },
        onClick = isGuild and ns.GuildTab.Select or nil,
    });

    if ns.db.alertSound then
        PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master");
    end
    ns.FlashTaskbar();

    if isGuild then
        ns.GuildTab.MarkMention();
    end
end

local function OnChat(event, text, sender, _, _, _, _, zoneChannelID, _, channelBaseName, _, _, guid)
    if #patterns == 0 or ns.AnySecret(text, sender, guid, zoneChannelID, channelBaseName) then
        return;
    end
    if type(text) ~= "string" or type(sender) ~= "string" or ns.IsMe(sender, guid) then
        return;
    end

    local word = FindKeyword(text, ChatFor(event, zoneChannelID, channelBaseName));
    if not word then
        return;
    end

    local now = GetTime();
    if lastAlert[sender] and now - lastAlert[sender] < SENDER_COOLDOWN then
        return;
    end
    lastAlert[sender] = now;

    Keywords.Alert(event, text, sender, guid, word, channelBaseName);
end

local function ChatFilter(_, event, text, sender, ...)
    -- ... starts at the third event argument.
    local zoneChannelID, channelBaseName = select(5, ...), select(7, ...);
    if not ns.db or not ns.db.highlight or #patterns == 0 or type(text) ~= "string"
        or ns.AnySecret(text, sender, zoneChannelID, channelBaseName) then
        return false;
    end

    local chat = ChatFor(event, zoneChannelID, channelBaseName);
    local ok, highlighted = pcall(Highlight, text, chat);
    if ok and highlighted ~= text then
        return false, highlighted, sender, ...;
    end
    return false;
end

local AddMessageEventFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
    or ChatFrame_AddMessageEventFilter;

ns.OnLoad(function()
    -- Keywords used to be plain words checked in every chat.
    for index, entry in ipairs(ns.db.keywords) do
        if type(entry) == "string" then
            ns.db.keywords[index] = { word = entry, chats = CopyTable(DEFAULT_CHATS) };
        end
    end

    Keywords.Rebuild();
    for event in pairs(SOURCES) do
        ns.On(event, OnChat);
        AddMessageEventFilter(event, ChatFilter);
    end
end);

-- Your name is only known for sure once in the world.
ns.On("PLAYER_LOGIN", function()
    ns.playerName = UnitName("player");
    Keywords.Rebuild();
end);

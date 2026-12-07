-- Zartock Chat Herald
--
-- Keeps the chat that matters from drowning in everything else:
--
--   GuildTab.lua  guild chat in its own chat tab, with an unread counter on
--                 the tab that stays visible while the tabs are faded out
--   Keywords.lua  alerts (pop-up, sound, highlight) when chosen words or your
--                 own name come up in public, group or guild chat
--   Whispers.lua  whispers and Battle.net messages in a window of their own
--                 that opens when one arrives
--
-- This file holds the saved settings, event dispatch and small helpers that
-- the others share.

local ADDON_NAME, ns = ...

local DEFAULTS = {
    -- Guild tab
    guildBadge = true,        -- unread counter on the guild tab
    solidTabs = true,         -- chat tabs stay fully visible instead of fading

    -- Keyword alerts
    keywords = {},            -- { word = "lower case", chats = { guild = true, ... } }
    nameChats = { guild = true, party = true, raid = true, say = true },
    alertOnName = true,       -- your character name counts as a keyword
    highlight = true,         -- colour keywords inside chat messages
    alertSound = true,
    highlightColor = "ff8000",

    -- Whispers
    popup = true,             -- open the window when a whisper arrives
    popupInCombat = false,    -- ...even in combat (otherwise after combat)
    hideWhispersInChat = false,
    alwaysShowButton = false, -- show the envelope button with no unread too
    historyLines = 200,       -- kept per conversation

    -- Shared
    flashTaskbar = true,      -- flash the game's taskbar icon when tabbed out
    positions = {},
};

local CHAR_DEFAULTS = {
    conversations = {},
    guildTabDone = false,     -- the guild tab was set up once already
    guildFrameID = nil,
};

ns.name = ADDON_NAME;

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff4da6ffZartock Chat Herald:|r " .. msg);
end

--------------------------------------------------------------------------------
-- Secret values
--
-- During some encounters the game hands addons "secret" chat values that they
-- can show but not read or compare. Everything that inspects chat text checks
-- for them first and leaves those messages alone.
--------------------------------------------------------------------------------

function ns.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value);
end

function ns.AnySecret(...)
    if hasanysecretvalues then
        return hasanysecretvalues(...);
    end
    if not issecretvalue then
        return false;
    end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then
            return true;
        end
    end
    return false;
end

function ns.InChatLockdown()
    return C_ChatInfo ~= nil and C_ChatInfo.InChatMessagingLockdown ~= nil
        and C_ChatInfo.InChatMessagingLockdown() == true;
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local handlers = {};
local eventFrame = CreateFrame("Frame");

eventFrame:SetScript("OnEvent", function(_, event, ...)
    for _, handler in ipairs(handlers[event]) do
        handler(event, ...);
    end
end);

function ns.On(event, handler)
    if not handlers[event] then
        handlers[event] = {};
        eventFrame:RegisterEvent(event);
    end
    table.insert(handlers[event], handler);
end

-- Run once the saved settings are loaded (ns.db / ns.charDB are set).
local loadCallbacks = {};
function ns.OnLoad(callback)
    table.insert(loadCallbacks, callback);
end

-- Run once after login, when the chat windows have their saved setup.
local loginCallbacks = {};
function ns.OnLogin(callback)
    table.insert(loginCallbacks, callback);
end

local function ApplyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then
            target[key] = type(value) == "table" and CopyTable(value) or value;
        end
    end
end

ns.On("ADDON_LOADED", function(_, name)
    if name ~= ADDON_NAME then
        return;
    end

    ZartockChatHeraldDB = ZartockChatHeraldDB or {};
    ZartockChatHeraldCharDB = ZartockChatHeraldCharDB or {};
    ApplyDefaults(ZartockChatHeraldDB, DEFAULTS);
    ApplyDefaults(ZartockChatHeraldCharDB, CHAR_DEFAULTS);
    ns.db = ZartockChatHeraldDB;
    ns.charDB = ZartockChatHeraldCharDB;

    for _, callback in ipairs(loadCallbacks) do
        callback();
    end
end);

local loggedIn = false;
ns.On("PLAYER_ENTERING_WORLD", function()
    if loggedIn then
        return;
    end
    loggedIn = true;

    -- The chat windows get their saved layout a moment after login; changing
    -- them before that would be undone.
    C_Timer.After(3, function()
        for _, callback in ipairs(loginCallbacks) do
            callback();
        end
    end);
end);

--------------------------------------------------------------------------------
-- Names and colours
--------------------------------------------------------------------------------

ns.playerName = UnitName("player");

-- "Name" -> "Name-Realm", so whispers to and from the same person match up.
-- Some servers report an empty realm name: then the name stays as it is,
-- because "Name-" (with a trailing dash) is not a player anyone can whisper.
function ns.FullName(name)
    name = name:gsub("%-+$", "");
    if name:find("-", 1, true) then
        return name;
    end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName();
    if not realm or realm == "" then
        return name;
    end
    return name .. "-" .. realm;
end

-- "Name-Realm" -> "Name" for people on your own realm.
function ns.ShortName(name)
    return Ambiguate and Ambiguate(name, "none") or name:match("^[^-]+");
end

-- Whether a chat message was sent by you. Unknown (secret) counts as no.
function ns.IsMe(sender, guid)
    if guid and not ns.IsSecret(guid) and guid ~= "" then
        return guid == UnitGUID("player");
    end
    if type(sender) ~= "string" or ns.IsSecret(sender) then
        return false;
    end
    return ns.ShortName(sender) == ns.playerName;
end

-- Lower case that also covers Å, Ä and Ö. string.lower only knows A-Z.
-- Each pair has the same length in bytes, so positions found in the lowered
-- text still line up with the original.
local EXTRA_LOWER = {
    ["\195\133"] = "\195\165", -- Å -> å
    ["\195\132"] = "\195\164", -- Ä -> ä
    ["\195\150"] = "\195\182", -- Ö -> ö
};

function ns.Lower(text)
    return (text:lower():gsub("\195[\132\133\150]", EXTRA_LOWER));
end

function ns.ClassColorHex(class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class];
    if not color then
        return "ffffff";
    end
    return format("%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255);
end

function ns.ChatColor(chatType, fallbackR, fallbackG, fallbackB)
    local info = ChatTypeInfo and ChatTypeInfo[chatType];
    if info and info.r then
        return info.r, info.g, info.b;
    end
    return fallbackR, fallbackG, fallbackB;
end

--------------------------------------------------------------------------------
-- Getting attention
--------------------------------------------------------------------------------

function ns.FlashTaskbar()
    if ns.db.flashTaskbar and FlashClientIcon then
        FlashClientIcon();
    end
end

--------------------------------------------------------------------------------
-- Saved frame positions
--------------------------------------------------------------------------------

function ns.SavePosition(frame, key, withSize)
    local point, _, relativePoint, x, y = frame:GetPoint(1);
    local saved = { point, relativePoint, x, y };
    if withSize then
        saved[5], saved[6] = frame:GetWidth(), frame:GetHeight();
    end
    ns.db.positions[key] = saved;
end

-- Returns false when nothing was saved, so the caller places it by default.
function ns.RestorePosition(frame, key)
    local saved = ns.db.positions[key];
    if not saved then
        return false;
    end
    frame:ClearAllPoints();
    frame:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4]);
    if saved[5] then
        frame:SetSize(saved[5], saved[6]);
    end
    return true;
end

function ns.MakeDraggable(frame, key, withSize)
    frame:SetMovable(true);
    frame:SetClampedToScreen(true);
    frame:RegisterForDrag("LeftButton");
    frame:SetScript("OnDragStart", frame.StartMoving);
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing();
        ns.SavePosition(self, key, withSize);
    end);
end

--------------------------------------------------------------------------------
-- Unread counter bubble, used on the guild tab, the conversation list and
-- the envelope button.
--------------------------------------------------------------------------------

local BADGE_HEIGHT = 16;

function ns.CreateBadge(parent)
    local badge = CreateFrame("Frame", nil, parent);
    badge:SetSize(BADGE_HEIGHT, BADGE_HEIGHT);
    badge:SetFrameLevel(parent:GetFrameLevel() + 5);

    local background = badge:CreateTexture(nil, "BACKGROUND");
    background:SetAllPoints();
    local mask = badge:CreateMaskTexture();
    mask:SetAllPoints();
    mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE");
    background:AddMaskTexture(mask);

    local text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    text:SetPoint("CENTER", 0, 0);
    text:SetTextColor(1, 1, 1);

    local pulse = badge:CreateAnimationGroup();
    pulse:SetLooping("BOUNCE");
    local fade = pulse:CreateAnimation("Alpha");
    fade:SetFromAlpha(1);
    fade:SetToAlpha(0.45);
    fade:SetDuration(0.7);

    function badge:SetColor(r, g, b)
        background:SetColorTexture(r, g, b, 1);
    end

    function badge:SetCount(count, animate)
        if not count or count <= 0 then
            pulse:Stop();
            self:Hide();
            return;
        end
        text:SetText(count > 99 and "99+" or tostring(count));
        self:SetWidth(math.max(BADGE_HEIGHT, text:GetStringWidth() + 8));
        self:Show();
        if animate and not pulse:IsPlaying() then
            pulse:Play();
        elseif not animate then
            pulse:Stop();
        end
    end

    badge:SetColor(0.85, 0.1, 0.1);
    badge:Hide();
    return badge;
end

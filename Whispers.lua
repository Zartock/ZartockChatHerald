-- Whispers and Battle.net messages in a window of their own.
--
-- One window holds every conversation: a list of people on the left (newest
-- first, with an unread counter each) and the selected conversation on the
-- right, with a box to reply. When a whisper comes in, or you send one from
-- the normal chat box, the window opens on that conversation without taking
-- the keyboard, so you can keep playing. In combat it waits until combat
-- ends, unless set to open right away.
--
-- While there are unread whispers and the window is closed, an envelope
-- button with a counter shows on screen. Click it to open the window.
--
-- Conversations are kept per character between sessions, up to
-- db.historyLines lines each. Battle.net friends are stored by BattleTag,
-- since the game's account ids and real-name text only last one session.
--
-- Outgoing lines are recorded from the game's "you whispered" events, so
-- whispers sent from the normal chat box show up here too.
--
-- Names are player links, as in the normal chat: right-click one (or a
-- conversation in the list) for the game's menu to invite, add as a friend,
-- ignore, report and so on.

local _, ns = ...

local Whispers = {};
ns.Whispers = Whispers;

local MAX_CONVERSATIONS = 60;
local LIST_WIDTH = 150;
local ROW_HEIGHT = 22;
local TITLE_HEIGHT = 26;
local INPUT_HEIGHT = 24;
local PAD = 8;
local BN_COLOR = "82c5ff";

local conversations; -- [key] = { kind, name, class, lines, unread, last }
local bnIDs = {};    -- [key] = bnetAccountID, this session only
local bnNames = {};  -- [key] = account name text, this session only
-- [line] = the game's chat line id, for lines received this session. Lets
-- the player menu offer to report that message.
local lineIDs = setmetatable({}, { __mode = "k" });

local window, button;
local selectedKey;
local listOffset = 0;
local popupAfterCombat = false;

--------------------------------------------------------------------------------
-- Conversations
--------------------------------------------------------------------------------

local function CharKey(name)
    return "c:" .. ns.FullName(name);
end

local function BNKey(bnID)
    local info = C_BattleNet and C_BattleNet.GetAccountInfoByID and C_BattleNet.GetAccountInfoByID(bnID);
    local tag = info and info.battleTag;
    local key;
    if type(tag) == "string" and tag ~= "" and not ns.IsSecret(tag) then
        key = "b:" .. tag;
    else
        tag = nil;
        key = "b#" .. bnID;
    end
    bnIDs[key] = bnID;
    if info and info.accountName and not ns.IsSecret(info.accountName) then
        bnNames[key] = info.accountName;
    end
    return key, tag;
end

local function GetConversation(key, kind, name)
    local convo = conversations[key];
    if not convo then
        convo = { kind = kind, name = name, lines = {}, unread = 0, last = time() };
        conversations[key] = convo;
    end
    return convo;
end

local function TotalUnread()
    local total = 0;
    for _, convo in pairs(conversations) do
        total = total + convo.unread;
    end
    return total;
end

local function SortedKeys()
    local keys = {};
    for key in pairs(conversations) do
        table.insert(keys, key);
    end
    table.sort(keys, function(a, b)
        return conversations[a].last > conversations[b].last;
    end);
    return keys;
end

-- Drops the oldest conversations past MAX_CONVERSATIONS.
local function Prune()
    local keys = SortedKeys();
    for index = MAX_CONVERSATIONS + 1, #keys do
        conversations[keys[index]] = nil;
    end
end

-- The bnetAccountID to send to, looked up by BattleTag in the friends list
-- when this session has not seen one yet.
local function ResolveBNID(key, convo)
    if bnIDs[key] then
        return bnIDs[key];
    end
    if not convo.name or not C_BattleNet or not C_BattleNet.GetFriendAccountInfo then
        return nil;
    end
    for index = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(index);
        if info and info.battleTag == convo.name then
            bnIDs[key] = info.bnetAccountID;
            bnNames[key] = info.accountName;
            return info.bnetAccountID;
        end
    end
end

local function DisplayName(key, convo)
    if convo.kind == "bn" then
        local name = bnNames[key] or (convo.name and convo.name:match("^[^#]+")) or "Battle.net friend";
        return "|cff" .. BN_COLOR .. name .. "|r";
    end
    return "|cff" .. ns.ClassColorHex(convo.class) .. ns.ShortName(convo.name) .. "|r";
end

-- A player link for the person in a conversation, as the normal chat makes
-- them, or nil for a Battle.net friend not seen in this session's friends list.
local function PlayerLink(key, convo, lineID)
    local extra = lineID and (":" .. lineID .. ":" .. (convo.kind == "bn" and "BN_WHISPER" or "WHISPER")) or "";
    if convo.kind == "bn" then
        local bnID = ResolveBNID(key, convo);
        local name = bnNames[key];
        if not bnID or not name then
            return nil;
        end
        return "BNplayer:" .. name .. ":" .. bnID .. extra;
    end
    if not convo.name then
        return nil;
    end
    return "player:" .. convo.name .. extra;
end

-- Opens the game's player menu (invite, add friend, ignore...) for a
-- conversation, at the cursor.
local function OpenPlayerMenu(key)
    local convo = key and conversations[key];
    local link = convo and PlayerLink(key, convo);
    if link then
        SetItemRef(link, DisplayName(key, convo), "RightButton", DEFAULT_CHAT_FRAME);
    end
end

local function FormatLine(key, convo, line)
    local stamp, dir, text = line[1], line[2], line[3];
    local sameDay = date("%Y%m%d", stamp) == date("%Y%m%d");
    local prefix = "|cff808080" .. date(sameDay and "%H:%M" or "%d/%m %H:%M", stamp) .. "|r ";

    if dir == "sys" then
        return prefix .. text, 1, 0.82, 0;
    end

    local chatType = (convo.kind == "bn" and "BN_WHISPER" or "WHISPER") .. (dir == "out" and "_INFORM" or "");
    local r, g, b = ns.ChatColor(chatType, 1, 0.5, 1);
    local who;
    if dir == "in" then
        who = DisplayName(key, convo);
        local link = PlayerLink(key, convo, lineIDs[line]);
        if link then
            who = "|H" .. link .. "|h" .. who .. "|h";
        end
    else
        local _, class = UnitClass("player");
        who = "|cff" .. ns.ClassColorHex(class) .. ns.playerName .. "|r";
    end
    return prefix .. who .. ": " .. text, r, g, b;
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------

local UpdateButton, RefreshList, ShowConversation;

local function AddLine(key, convo, dir, text, lineID)
    local line = { time(), dir, text };
    if type(lineID) == "number" and not ns.IsSecret(lineID) then
        lineIDs[line] = lineID;
    end
    table.insert(convo.lines, line);
    while #convo.lines > ns.db.historyLines do
        table.remove(convo.lines, 1);
    end
    convo.last = line[1];

    if window and window:IsShown() and selectedKey == key then
        window.messages:AddMessage(FormatLine(key, convo, line));
    end
end

local function Select(key)
    selectedKey = key;
    local convo = conversations[key];
    if convo then
        convo.unread = 0;
    end
    if window then
        ShowConversation();
        RefreshList();
    end
    UpdateButton();
end

local function Remove(key)
    conversations[key] = nil;
    if selectedKey == key then
        selectedKey = SortedKeys()[1];
        if window then
            ShowConversation();
        end
    end
    if window then
        RefreshList();
    end
    UpdateButton();
end

function ShowConversation()
    local messages = window.messages;
    messages:Clear();

    local convo = selectedKey and conversations[selectedKey];
    if not convo then
        window.header:SetText("No conversations yet.");
        window.input:Hide();
        return;
    end

    window.header:SetText(DisplayName(selectedKey, convo)
        .. (convo.kind == "bn" and "  |cff808080Battle.net|r" or ""));
    window.input:Show();
    for _, line in ipairs(convo.lines) do
        messages:AddMessage(FormatLine(selectedKey, convo, line));
    end
    messages:ScrollToBottom();
end

local function Send(text)
    local convo = selectedKey and conversations[selectedKey];
    if not convo or text == "" then
        return;
    end

    if ns.InChatLockdown() then
        ns.Print("Chat is locked right now (encounter in progress). Try again in a moment.");
        return;
    end

    if convo.kind == "bn" then
        local bnID = ResolveBNID(selectedKey, convo);
        if not bnID then
            AddLine(selectedKey, convo, "sys", "Could not find this person in your friends list.");
            return;
        end
        local sendBN = (C_BattleNet and C_BattleNet.SendWhisper) or BNSendWhisper;
        sendBN(bnID, text);
    else
        local sendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage;
        sendChat(text, "WHISPER", nil, convo.name);
    end
end

local function CreateRow(parent)
    local row = CreateFrame("Button", nil, parent);
    row:SetHeight(ROW_HEIGHT);
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp");

    local selected = row:CreateTexture(nil, "BACKGROUND");
    selected:SetAllPoints();
    selected:SetColorTexture(1, 1, 1, 0.12);
    row.selected = selected;

    local highlight = row:CreateTexture(nil, "HIGHLIGHT");
    highlight:SetAllPoints();
    highlight:SetColorTexture(1, 1, 1, 0.07);

    row.badge = ns.CreateBadge(row);
    row.badge:SetPoint("RIGHT", -4, 0);

    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    name:SetPoint("LEFT", 6, 0);
    name:SetPoint("RIGHT", -26, 0);
    name:SetJustifyH("LEFT");
    name:SetWordWrap(false);
    row.name = name;

    row:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" and IsShiftKeyDown() then
            Remove(self.key);
        elseif mouseButton == "RightButton" then
            OpenPlayerMenu(self.key);
        elseif mouseButton == "LeftButton" then
            Select(self.key);
        end
    end);
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
        GameTooltip:AddLine(DisplayName(self.key, conversations[self.key]));
        local convo = conversations[self.key];
        if convo.kind == "bn" and convo.name then
            GameTooltip:AddLine(convo.name, 0.6, 0.6, 0.6);
        end
        GameTooltip:AddLine("Right-click for the player menu (invite, add friend, ignore...).", 0.6, 0.6, 0.6, true);
        GameTooltip:AddLine("Shift + right-click to remove the conversation and its history.", 0.6, 0.6, 0.6, true);
        GameTooltip:Show();
    end);
    row:SetScript("OnLeave", GameTooltip_Hide);
    return row;
end

function RefreshList()
    if not window then
        return;
    end

    local list = window.list;
    local keys = SortedKeys();
    local visible = math.max(1, math.floor((list:GetHeight() - 4) / ROW_HEIGHT));
    listOffset = math.max(0, math.min(listOffset, #keys - visible));

    for index = 1, math.max(visible, #list.rows) do
        local row = list.rows[index];
        local key = keys[index + listOffset];
        if index <= visible and key then
            if not row then
                row = CreateRow(list);
                row:SetPoint("TOPLEFT", 2, -2 - (index - 1) * ROW_HEIGHT);
                row:SetPoint("RIGHT", -2, 0);
                list.rows[index] = row;
            end
            local convo = conversations[key];
            row.key = key;
            row.name:SetText(DisplayName(key, convo));
            row.selected:SetShown(key == selectedKey);
            row.badge:SetCount(convo.unread, true);
            row:Show();
        elseif row then
            row:Hide();
        end
    end
end

-- Shift-clicking an item, quest or spell while the reply box has focus puts
-- a link to it in the box, as it would for the normal chat box.
local lastInsert;
local function OnInsertLink(link)
    if not window or not window:IsShown() or not window.input:HasFocus() or type(link) ~= "string" then
        return;
    end
    -- Both of the hooked functions may run for one click.
    local stamp = GetTime() .. link;
    if lastInsert == stamp then
        return;
    end
    lastInsert = stamp;
    window.input:Insert(link);
end

local function CreateWindow()
    local frame = CreateFrame("Frame", "ZartockChatHeraldWindow", UIParent, "BackdropTemplate");
    frame:SetSize(560, 300);
    frame:SetPoint("CENTER", 300, 60);
    ns.RestorePosition(frame, "window");
    frame:SetFrameStrata("HIGH");
    frame:SetToplevel(true);
    frame:EnableMouse(true);
    frame:SetResizable(true);
    if frame.SetResizeBounds then
        frame:SetResizeBounds(400, 200);
    elseif frame.SetMinResize then
        frame:SetMinResize(400, 200);
    end
    ns.MakeDraggable(frame, "window", true);
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    });
    frame:SetBackdropColor(0.04, 0.04, 0.07, 0.94);
    frame:SetBackdropBorderColor(0.55, 0.55, 0.6, 1);
    frame:Hide();
    tinsert(UISpecialFrames, frame:GetName()); -- Esc closes it

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    title:SetPoint("TOPLEFT", 12, -10);
    title:SetText("Whispers");

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton");
    close:SetPoint("TOPRIGHT", 2, 2);

    -- Conversation list
    local list = CreateFrame("Frame", nil, frame);
    list:SetPoint("TOPLEFT", PAD, -TITLE_HEIGHT - 4);
    list:SetPoint("BOTTOMLEFT", PAD, PAD);
    list:SetWidth(LIST_WIDTH);
    list.rows = {};
    local listBackground = list:CreateTexture(nil, "BACKGROUND");
    listBackground:SetAllPoints();
    listBackground:SetColorTexture(0, 0, 0, 0.35);
    list:EnableMouseWheel(true);
    list:SetScript("OnMouseWheel", function(_, delta)
        listOffset = listOffset - delta;
        RefreshList();
    end);
    frame.list = list;

    -- Selected conversation
    local header = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
    header:SetPoint("TOPLEFT", list, "TOPRIGHT", 10, -2);
    header:SetPoint("RIGHT", -30, 0);
    header:SetJustifyH("LEFT");
    frame.header = header;

    -- Right-clicking the name at the top opens the player menu too.
    local headerButton = CreateFrame("Button", nil, frame);
    headerButton:SetPoint("TOPLEFT", header, "TOPLEFT", 0, 2);
    headerButton:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, -2);
    headerButton:RegisterForClicks("RightButtonUp");
    headerButton:SetScript("OnClick", function()
        OpenPlayerMenu(selectedKey);
    end);

    local input = CreateFrame("EditBox", nil, frame, "BackdropTemplate");
    input:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 8, 0);
    input:SetPoint("BOTTOMRIGHT", -PAD - 12, PAD);
    input:SetHeight(INPUT_HEIGHT);
    input:SetFontObject(ChatFontNormal);
    input:SetTextInsets(6, 6, 0, 0);
    input:SetAutoFocus(false);
    input:SetMaxLetters(255);
    input:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    });
    input:SetBackdropColor(0, 0, 0, 0.6);
    input:SetBackdropBorderColor(0.4, 0.4, 0.45, 1);
    input:SetScript("OnEnterPressed", function(self)
        local text = strtrim(self:GetText());
        if text == "" then
            self:ClearFocus();
            return;
        end
        Send(text);
        self:SetText("");
        -- Keep the focus for the next line; Esc leaves the box.
    end);
    input:SetScript("OnEscapePressed", input.ClearFocus);
    input:SetScript("OnEditFocusGained", function(self)
        self:SetBackdropBorderColor(1, 0.82, 0, 1);
    end);
    input:SetScript("OnEditFocusLost", function(self)
        self:SetBackdropBorderColor(0.4, 0.4, 0.45, 1);
    end);
    frame.input = input;

    local hint = input:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall");
    hint:SetPoint("LEFT", 8, 0);
    hint:SetText("Click here to reply...");
    input:HookScript("OnTextChanged", function(self)
        hint:SetShown(self:GetText() == "" and not self:HasFocus());
    end);
    input:HookScript("OnEditFocusGained", function() hint:Hide(); end);
    input:HookScript("OnEditFocusLost", function(self)
        hint:SetShown(self:GetText() == "");
    end);

    local messages = CreateFrame("ScrollingMessageFrame", nil, frame);
    messages:SetPoint("TOPLEFT", list, "TOPRIGHT", 10, -22);
    messages:SetPoint("BOTTOMRIGHT", input, "TOPRIGHT", -2, 6);
    messages:SetFontObject(ChatFontNormal);
    messages:SetJustifyH("LEFT");
    messages:SetFading(false);
    messages:SetMaxLines(1000);
    messages:SetHyperlinksEnabled(true);
    messages:SetScript("OnHyperlinkClick", function(self, link, text, mouseButton)
        local isPlayer = link:find("^player:") or link:find("^BNplayer:");
        if not isPlayer then
            SetItemRef(link, text, mouseButton, self);
        elseif mouseButton == "LeftButton" and not IsModifiedClick() then
            -- In the normal chat this starts a whisper; here the reply box
            -- is already for them (OnMouseUp below puts you in it).
        else
            -- The player menu and shift-click expect a real chat frame.
            SetItemRef(link, text, mouseButton, DEFAULT_CHAT_FRAME);
        end
    end);
    messages:EnableMouseWheel(true);
    messages:SetScript("OnMouseWheel", function(self, delta)
        local steps = IsShiftKeyDown() and 10 or 2;
        for _ = 1, steps do
            if delta > 0 then
                self:ScrollUp();
            else
                self:ScrollDown();
            end
        end
    end);
    -- Clicking the history puts you in the reply box.
    messages:EnableMouse(true);
    messages:SetScript("OnMouseUp", function(_, mouseButton)
        if mouseButton == "LeftButton" and input:IsShown() then
            input:SetFocus();
        end
    end);
    frame.messages = messages;

    local grip = CreateFrame("Button", nil, frame);
    grip:SetSize(16, 16);
    grip:SetPoint("BOTTOMRIGHT", -4, 4);
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up");
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight");
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down");
    grip:SetScript("OnMouseDown", function()
        frame:StartSizing("BOTTOMRIGHT");
    end);
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing();
        ns.SavePosition(frame, "window", true);
    end);

    frame:SetScript("OnSizeChanged", function()
        RefreshList();
    end);
    frame:SetScript("OnShow", function()
        if selectedKey and conversations[selectedKey] then
            conversations[selectedKey].unread = 0;
        end
        ShowConversation();
        RefreshList();
        UpdateButton();
    end);
    frame:SetScript("OnHide", function()
        input:ClearFocus();
        UpdateButton();
    end);

    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink);
    end
    if ChatEdit_InsertLink then
        hooksecurefunc("ChatEdit_InsertLink", OnInsertLink);
    end

    return frame;
end

-- Opens the window on a conversation: the given one, else the newest with
-- unread lines, else the one shown last time, else the newest.
function Whispers.Open(key)
    window = window or CreateWindow();

    if not key then
        for _, candidate in ipairs(SortedKeys()) do
            if conversations[candidate].unread > 0 then
                key = candidate;
                break;
            end
        end
    end
    key = key or (selectedKey and conversations[selectedKey] and selectedKey) or SortedKeys()[1];

    if window:IsShown() then
        Select(key);
    else
        selectedKey = key;
        window:Show(); -- OnShow fills it in
    end
end

function Whispers.Toggle()
    if window and window:IsShown() then
        window:Hide();
    else
        Whispers.Open();
    end
end

--------------------------------------------------------------------------------
-- Envelope button
--------------------------------------------------------------------------------

local function NewestUnreadName()
    for _, key in ipairs(SortedKeys()) do
        if conversations[key].unread > 0 then
            return DisplayName(key, conversations[key]);
        end
    end
end

local function CreateButton()
    local frame = CreateFrame("Button", "ZartockChatHeraldButton", UIParent);
    frame:SetSize(40, 40);
    frame:SetPoint("TOP", 280, -120);
    ns.RestorePosition(frame, "button");
    frame:SetFrameStrata("HIGH");
    frame:RegisterForClicks("LeftButtonUp");
    ns.MakeDraggable(frame, "button");

    local icon = frame:CreateTexture(nil, "ARTWORK");
    icon:SetAllPoints();
    icon:SetTexture("Interface\\Icons\\INV_Letter_15");
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93);

    local border = frame:CreateTexture(nil, "OVERLAY");
    border:SetPoint("TOPLEFT", -2, 2);
    border:SetPoint("BOTTOMRIGHT", 2, -2);
    border:SetTexture("Interface\\Buttons\\UI-Quickslot2");
    border:SetTexCoord(0.2, 0.8, 0.2, 0.8);
    border:SetAlpha(0.6);

    local glow = frame:CreateTexture(nil, "OVERLAY");
    glow:SetPoint("TOPLEFT", -10, 10);
    glow:SetPoint("BOTTOMRIGHT", 10, -10);
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border");
    glow:SetBlendMode("ADD");
    glow:SetVertexColor(1, 0.4, 1);
    local pulse = glow:CreateAnimationGroup();
    pulse:SetLooping("BOUNCE");
    local fade = pulse:CreateAnimation("Alpha");
    fade:SetFromAlpha(1);
    fade:SetToAlpha(0.2);
    fade:SetDuration(0.8);
    frame.glow, frame.pulse = glow, pulse;

    frame:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD");

    frame.badge = ns.CreateBadge(frame);
    frame.badge:SetPoint("CENTER", frame, "TOPRIGHT", -2, -2);

    local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall");
    label:SetPoint("TOP", frame, "BOTTOM", 0, -4);
    frame.label = label;

    frame:SetScript("OnClick", Whispers.Toggle);
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT");
        GameTooltip:AddLine("Whispers");
        for _, key in ipairs(SortedKeys()) do
            local convo = conversations[key];
            if convo.unread > 0 then
                GameTooltip:AddDoubleLine(DisplayName(key, convo), convo.unread .. " new", 1, 1, 1, 1, 1, 1);
            end
        end
        GameTooltip:AddLine("Click to open, drag to move.", 0.6, 0.6, 0.6);
        GameTooltip:Show();
    end);
    frame:SetScript("OnLeave", GameTooltip_Hide);
    return frame;
end

function UpdateButton()
    if not conversations then
        return;
    end
    local unread = TotalUnread();
    local windowShown = window and window:IsShown();
    local show = ns.db.alwaysShowButton or (unread > 0 and not windowShown);

    if not show then
        if button then
            button:Hide();
        end
        return;
    end

    button = button or CreateButton();
    button.badge:SetCount(unread, false);
    button.label:SetText(unread > 0 and NewestUnreadName() or "");
    button.glow:SetShown(unread > 0);
    if unread > 0 then
        button.pulse:Play();
    else
        button.pulse:Stop();
    end
    button:Show();
end

Whispers.UpdateButton = function()
    UpdateButton();
end;

function Whispers.ResetPositions()
    ns.db.positions.window = nil;
    ns.db.positions.button = nil;
    if window then
        window:ClearAllPoints();
        window:SetSize(560, 300);
        window:SetPoint("CENTER", 300, 60);
    end
    if button then
        button:ClearAllPoints();
        button:SetPoint("TOP", 280, -120);
    end
end

--------------------------------------------------------------------------------
-- Incoming and outgoing messages
--------------------------------------------------------------------------------

local function OnIncoming(key)
    local convo = conversations[key];
    local windowShown = window and window:IsShown();

    if windowShown and selectedKey == key then
        convo.unread = 0;
    else
        convo.unread = convo.unread + 1;
    end

    ns.FlashTaskbar();

    if not windowShown and ns.db.popup then
        if ns.db.popupInCombat or not InCombatLockdown() then
            Whispers.Open(key);
        else
            popupAfterCombat = true;
        end
    elseif windowShown and not (selectedKey and conversations[selectedKey]) then
        Select(key);
    end
end

-- event is one of the four whisper events; the rest are plain values.
local function Handle(event, text, sender, guid, bnID, lineID)
    local isBN = event:find("^CHAT_MSG_BN_") ~= nil;
    local incoming = not event:find("_INFORM$");
    local key, convo;

    if isBN then
        if type(bnID) ~= "number" then
            return;
        end
        local tag;
        key, tag = BNKey(bnID);
        convo = GetConversation(key, "bn", tag);
    else
        if type(sender) ~= "string" or sender == "" then
            return;
        end
        key = CharKey(sender);
        convo = GetConversation(key, "char", ns.FullName(sender));
        if incoming and guid and guid ~= "" and not convo.class then
            local _, class = GetPlayerInfoByGUID(guid);
            convo.class = class;
        end
    end

    AddLine(key, convo, incoming and "in" or "out", text, incoming and lineID or nil);

    if incoming then
        OnIncoming(key);
    else
        convo.unread = 0;
        -- A whisper sent from the normal chat box opens its conversation too.
        local windowShown = window and window:IsShown();
        if windowShown then
            if not (selectedKey and conversations[selectedKey]) then
                Select(key);
            end
        elseif ns.db.popup and (ns.db.popupInCombat or not InCombatLockdown()) then
            Whispers.Open(key);
        end
    end

    RefreshList();
    UpdateButton();
end

-- Messages that arrive as secret values are read back once chat is no
-- longer locked, by their line id. Ones that cannot be recovered stay in the
-- normal chat window only (they are never hidden from it).
local deferred = {};
local deferTicker;

local function ProcessDeferred()
    if ns.InChatLockdown() then
        return;
    end

    local getText = C_ChatInfo and C_ChatInfo.GetChatLineText;
    local getSender = C_ChatInfo and C_ChatInfo.GetChatLineSenderName;
    local getGUID = C_ChatInfo and C_ChatInfo.GetChatLineSenderGUID;

    while #deferred > 0 do
        local entry = table.remove(deferred, 1);
        local event, lineID, bnID = entry[1], entry[2], entry[3];
        local text = getText and getText(lineID);
        local sender = getSender and getSender(lineID);
        local guid = getGUID and getGUID(lineID);
        if type(text) == "string" and not ns.AnySecret(text, sender, guid) then
            Handle(event, text, sender, guid, bnID, lineID);
        end
    end

    deferTicker:Cancel();
    deferTicker = nil;
end

local function Defer(event, lineID, bnID)
    -- A chat line only knows its sender, so for whispers you sent it cannot
    -- say who they went to.
    if event == "CHAT_MSG_WHISPER_INFORM" or ns.AnySecret(lineID) or type(lineID) ~= "number" then
        return;
    end
    if ns.AnySecret(bnID) then
        if event:find("^CHAT_MSG_BN_") then
            return; -- no way to know who it was
        end
        bnID = nil;
    end
    table.insert(deferred, { event, lineID, bnID });
    deferTicker = deferTicker or C_Timer.NewTicker(1, ProcessDeferred);
end

local function OnWhisperEvent(event, text, sender, _, _, _, _, _, _, _, _, lineID, guid, bnID)
    if not conversations then
        return;
    end
    if ns.AnySecret(text, sender, guid, bnID) then
        Defer(event, lineID, bnID);
        return;
    end
    Handle(event, text, sender, guid, bnID, lineID);
end

-- Auto-replies ("is away", "does not want to be disturbed") go into the
-- conversation if there is one.
local function OnAwayReply(event, text, sender)
    if not conversations or ns.AnySecret(text, sender) or type(sender) ~= "string" then
        return;
    end
    local key = CharKey(sender);
    local convo = conversations[key];
    if convo then
        local what = event == "CHAT_MSG_AFK" and "is away" or "does not want to be disturbed";
        AddLine(key, convo, "sys", ns.ShortName(sender) .. " " .. what
            .. ((text and text ~= "") and (": " .. text) or "."));
    end
end

-- "No player named 'X' is currently playing." after a whisper to someone
-- offline goes into that conversation too.
local notFoundPattern;
local function OnSystemMessage(_, text)
    if not conversations or type(text) ~= "string" or ns.IsSecret(text) then
        return;
    end
    if not notFoundPattern then
        local template = ERR_CHAT_PLAYER_NOT_FOUND_S;
        if type(template) ~= "string" then
            return;
        end
        notFoundPattern = "^" .. template:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)") .. "$";
    end
    local name = text:match(notFoundPattern);
    local key = name and CharKey(name);
    if key and conversations[key] then
        AddLine(key, conversations[key], "sys", text);
    end
end

local WHISPER_EVENTS = {
    "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
    "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM",
};

-- Hides whispers from the normal chat windows when asked to. Secret ones
-- are never hidden, as they may not make it into the window.
local function HideFilter(_, _, text, sender)
    return ns.db.hideWhispersInChat and not ns.AnySecret(text, sender);
end

local AddMessageEventFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
    or ChatFrame_AddMessageEventFilter;

ns.OnLoad(function()
    conversations = ns.charDB.conversations;

    -- Older versions saved names as "Name-" when the server's realm name was
    -- empty. Fix them, merging into an existing conversation if there is one.
    local broken = {};
    for key, convo in pairs(conversations) do
        if convo.kind == "char" and type(convo.name) == "string" and convo.name:find("%-$") then
            broken[key] = convo;
        end
    end
    for key, convo in pairs(broken) do
        local fixedName = ns.FullName(convo.name);
        local fixedKey = CharKey(fixedName);
        conversations[key] = nil;
        local existing = conversations[fixedKey];
        if existing then
            for _, line in ipairs(convo.lines) do
                table.insert(existing.lines, line);
            end
            existing.unread = (existing.unread or 0) + (convo.unread or 0);
            existing.last = math.max(existing.last or 0, convo.last or 0);
        else
            convo.name = fixedName;
            conversations[fixedKey] = convo;
        end
    end
    Prune();

    for _, event in ipairs(WHISPER_EVENTS) do
        ns.On(event, OnWhisperEvent);
        AddMessageEventFilter(event, HideFilter);
    end
    ns.On("CHAT_MSG_AFK", OnAwayReply);
    ns.On("CHAT_MSG_DND", OnAwayReply);
    ns.On("CHAT_MSG_SYSTEM", OnSystemMessage);
end);

ns.OnLogin(UpdateButton);

ns.On("PLAYER_REGEN_ENABLED", function()
    if popupAfterCombat and not (window and window:IsShown()) and TotalUnread() > 0 then
        Whispers.Open();
    end
    popupAfterCombat = false;
end);

-- Battle.net names come and go with the friends list.
ns.On("BN_FRIEND_INFO_CHANGED", function()
    if window and window:IsShown() then
        RefreshList();
    end
end);

-- For /zch test.
function Whispers.Test()
    Handle("CHAT_MSG_WHISPER", "Hi! This is a test whisper. Shift + right-click me in the list to remove me.",
        ns.FullName("Testwhisper"), nil, nil);
end

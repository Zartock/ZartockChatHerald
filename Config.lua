-- Settings window, opened with /zch.
--
-- Everything here can also be set with /zch commands (see /zch help). The
-- window re-reads every setting each time it opens, so changes made with
-- commands show up in it.

local _, ns = ...

local WINDOW_WIDTH = 440;
local PADDING = 20;
local CONTENT_WIDTH = WINDOW_WIDTH - PADDING * 2;
local KEYWORD_ROWS = 6;
local KEYWORD_ROW_HEIGHT = 20;
local CHECKBOX_HEIGHT = 24;

local window;
local controls = {}; -- refresh functions, run when the window opens
local keywordOffset = 0;

local function Refresh()
    for _, refresh in ipairs(controls) do
        refresh();
    end
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

local function CreateHeader(parent, text, anchorY)
    local header = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal");
    header:SetPoint("TOPLEFT", PADDING, anchorY);
    header:SetText(text);
    return header;
end

-- options: label, get(), set(checked), tooltip (optional)
local function CreateCheckbox(parent, anchorY, options)
    local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate");
    checkbox:SetPoint("TOPLEFT", PADDING - 4, anchorY);
    checkbox:SetSize(26, 26);

    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
    label:SetPoint("LEFT", checkbox, "RIGHT", 2, 0);
    label:SetText(options.label);

    checkbox:SetScript("OnClick", function(self)
        options.set(self:GetChecked() and true or false);
        Refresh(); -- one setting can change what another shows
    end);

    if options.tooltip then
        checkbox:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
            GameTooltip:AddLine(options.label);
            GameTooltip:AddLine(options.tooltip, 1, 1, 1, true);
            GameTooltip:Show();
        end);
        checkbox:SetScript("OnLeave", GameTooltip_Hide);
    end

    table.insert(controls, function()
        checkbox:SetChecked(options.get());
    end);
    return checkbox;
end

-- A db setting that is just a true/false value.
local function SettingCheckbox(parent, anchorY, key, label, tooltip, after)
    return CreateCheckbox(parent, anchorY, {
        label = label,
        tooltip = tooltip,
        get = function() return ns.db[key]; end,
        set = function(checked)
            ns.db[key] = checked;
            if after then
                after();
            end
        end,
    });
end

local function CreateButton(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate");
    button:SetSize(width, 22);
    button:SetText(text);
    button:SetScript("OnClick", onClick);
    return button;
end

--------------------------------------------------------------------------------
-- Chat picker: a small panel beside the window with a checkbox per chat, for
-- one keyword (or your name) at a time.
--------------------------------------------------------------------------------

local picker;

local function IsPickerFor(chats)
    return picker ~= nil and picker:IsShown() and picker.chats == chats;
end

local function CreatePicker()
    local frame = CreateFrame("Frame", "ZartockChatHeraldChatPicker", UIParent, "BackdropTemplate");
    frame:SetWidth(220);
    frame:SetFrameStrata("DIALOG");
    frame:SetToplevel(true);
    frame:SetClampedToScreen(true);
    frame:EnableMouse(true);
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    });
    frame:SetBackdropColor(0.05, 0.05, 0.07, 0.97);
    frame:SetBackdropBorderColor(1, 0.82, 0, 1);
    table.insert(UISpecialFrames, "ZartockChatHeraldChatPicker");

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal");
    title:SetPoint("TOPLEFT", 14, -12);
    title:SetPoint("RIGHT", -14, 0);
    title:SetJustifyH("LEFT");
    title:SetWordWrap(false);
    frame.title = title;

    frame.checkboxes = {};
    local y = -32;
    for _, chat in ipairs(ns.Keywords.CHATS) do
        local checkbox = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate");
        checkbox:SetPoint("TOPLEFT", 10, y);
        checkbox:SetSize(24, 24);

        local label = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
        label:SetPoint("LEFT", checkbox, "RIGHT", 2, 0);
        label:SetText(chat.label);

        checkbox:SetScript("OnClick", function(self)
            frame.chats[chat.key] = self:GetChecked() and true or nil;
            ns.Keywords.Rebuild();
            Refresh();
        end);
        frame.checkboxes[chat.key] = checkbox;
        y = y - 22;
    end
    y = y - 6;

    local all = CreateButton(frame, "All", 60, function()
        for _, chat in ipairs(ns.Keywords.CHATS) do
            frame.chats[chat.key] = true;
            frame.checkboxes[chat.key]:SetChecked(true);
        end
        ns.Keywords.Rebuild();
        Refresh();
    end);
    all:SetPoint("TOPLEFT", 14, y);

    local done = CreateButton(frame, "Done", 70, function()
        frame:Hide();
    end);
    done:SetPoint("TOPRIGHT", -14, y);

    frame:SetHeight(-y + 22 + 14);
    frame:Hide();
    return frame;
end

-- Opens the picker beside the settings window, level with the given row.
local function OpenPicker(row, title, chats)
    picker = picker or CreatePicker();
    picker.chats = chats;
    picker.title:SetText(title);
    for key, checkbox in pairs(picker.checkboxes) do
        checkbox:SetChecked(chats[key] == true);
    end
    picker:ClearAllPoints();
    picker:SetPoint("TOPLEFT", window, "TOPRIGHT", 4, row:GetTop() - window:GetTop() + 12);
    picker:Show();
end

--------------------------------------------------------------------------------
-- Keyword list
--------------------------------------------------------------------------------

local function CreateKeywordEditor(parent, anchorY)
    local status;

    -- Input and Add button
    local input = CreateFrame("EditBox", nil, parent, "InputBoxTemplate");
    input:SetPoint("TOPLEFT", PADDING + 6, anchorY);
    input:SetSize(CONTENT_WIDTH - 96, 22);
    input:SetAutoFocus(false);
    input:SetMaxLetters(60);

    local placeholder = input:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall");
    placeholder:SetPoint("LEFT", 2, 0);
    placeholder:SetText("Type a word, then press Enter");

    local function UpdatePlaceholder()
        placeholder:SetShown(input:GetText() == "" and not input:HasFocus());
    end
    input:HookScript("OnTextChanged", UpdatePlaceholder);
    input:HookScript("OnEditFocusGained", UpdatePlaceholder);
    input:HookScript("OnEditFocusLost", UpdatePlaceholder);

    local function AddFromInput()
        local word = strtrim(input:GetText());
        if word == "" then
            return;
        end
        local entry = ns.Keywords.Add(word);
        if entry then
            status:SetText("|cff00ff00Added \"" .. entry.word .. "\". Click it in the list to choose its chats.|r");
            input:SetText("");
        else
            status:SetText("|cffff5555\"" .. ns.Lower(word) .. "\" is already in the list.|r");
        end
        Refresh();
    end

    input:SetScript("OnEnterPressed", AddFromInput);
    input:SetScript("OnEscapePressed", input.ClearFocus);

    local add = CreateButton(parent, "Add", 80, AddFromInput);
    add:SetPoint("LEFT", input, "RIGHT", 8, 0);

    local y = anchorY - 28;

    -- The list
    local listHeight = KEYWORD_ROWS * KEYWORD_ROW_HEIGHT + 4;
    local list = CreateFrame("Frame", nil, parent, "BackdropTemplate");
    list:SetPoint("TOPLEFT", PADDING, y);
    list:SetSize(CONTENT_WIDTH, listHeight);
    list:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    });
    list:SetBackdropColor(0, 0, 0, 0.4);
    list:SetBackdropBorderColor(0.4, 0.4, 0.45, 1);

    local empty = list:CreateFontString(nil, "ARTWORK", "GameFontDisable");
    empty:SetPoint("CENTER");
    empty:SetText("No keywords yet.");

    local more = list:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall");
    more:SetPoint("BOTTOMRIGHT", -8, 5);

    local rows = {};
    local RefreshList;

    for index = 1, KEYWORD_ROWS do
        local row = CreateFrame("Button", nil, list);
        row:SetPoint("TOPLEFT", 4, -2 - (index - 1) * KEYWORD_ROW_HEIGHT);
        row:SetPoint("RIGHT", -4, 0);
        row:SetHeight(KEYWORD_ROW_HEIGHT);

        local highlight = row:CreateTexture(nil, "HIGHLIGHT");
        highlight:SetAllPoints();
        highlight:SetColorTexture(1, 1, 1, 0.08);

        local remove = CreateFrame("Button", nil, row, "UIPanelCloseButton");
        remove:SetSize(22, 22);
        remove:SetPoint("RIGHT", 2, 0);
        remove:SetScript("OnClick", function()
            local entry = ns.Keywords.Get(row.word);
            if entry and IsPickerFor(entry.chats) then
                picker:Hide();
            end
            ns.Keywords.Remove(row.word);
            status:SetText("Removed \"" .. row.word .. "\".");
            Refresh();
        end);

        local chats = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall");
        chats:SetPoint("RIGHT", remove, "LEFT", -4, 0);
        chats:SetJustifyH("RIGHT");
        row.chats = chats;

        local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
        text:SetPoint("LEFT", 6, 0);
        text:SetPoint("RIGHT", chats, "LEFT", -8, 0);
        text:SetJustifyH("LEFT");
        text:SetWordWrap(false);
        row.text = text;

        row:SetScript("OnClick", function(self)
            local entry = ns.Keywords.Get(self.word);
            if entry then
                OpenPicker(self, "\"" .. entry.word .. "\" is checked in", entry.chats);
            end
        end);
        row:SetScript("OnEnter", function(self)
            local entry = ns.Keywords.Get(self.word);
            if not entry then
                return;
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
            GameTooltip:AddLine(entry.word);
            local word = entry.word;
            local openStart = word:sub(1, 1) == "*" and #word > 1;
            local openEnd = word:sub(-1) == "*";
            if openStart and openEnd then
                GameTooltip:AddLine("Matches words containing it.", 1, 1, 1);
            elseif openEnd then
                GameTooltip:AddLine("Matches words starting with it.", 1, 1, 1);
            elseif openStart then
                GameTooltip:AddLine("Matches words ending with it.", 1, 1, 1);
            end
            GameTooltip:AddLine("Checked in: " .. ns.Keywords.ChatSummary(entry.chats), 1, 1, 1, true);
            GameTooltip:AddLine("Click to choose the chats.", 0.6, 0.6, 0.6);
            GameTooltip:Show();
        end);
        row:SetScript("OnLeave", GameTooltip_Hide);
        remove:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
            GameTooltip:AddLine("Remove \"" .. row.word .. "\"");
            GameTooltip:Show();
        end);
        remove:SetScript("OnLeave", GameTooltip_Hide);

        rows[index] = row;
    end

    list:EnableMouseWheel(true);
    list:SetScript("OnMouseWheel", function(_, delta)
        keywordOffset = keywordOffset - delta;
        RefreshList();
    end);

    function RefreshList()
        local words = ns.db.keywords;
        keywordOffset = math.max(0, math.min(keywordOffset, #words - KEYWORD_ROWS));

        for index, row in ipairs(rows) do
            local entry = words[index + keywordOffset];
            row.word = entry and entry.word;
            if entry then
                row.text:SetText(entry.word);
                local summary = ns.Keywords.ChatSummary(entry.chats);
                row.chats:SetText(summary == "no chats" and "|cffff5555no chats|r" or summary);
                row:Show();
            else
                row:Hide();
            end
        end

        empty:SetShown(#words == 0);
        local below = #words - KEYWORD_ROWS - keywordOffset;
        more:SetText(below > 0 and (below .. " more, scroll down") or "");
    end

    table.insert(controls, RefreshList);
    y = y - listHeight - 4;

    status = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall");
    status:SetPoint("TOPLEFT", PADDING + 2, y);
    status:SetText("");

    local hint = parent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall");
    hint:SetPoint("TOPLEFT", PADDING + 2, y - 14);
    hint:SetWidth(CONTENT_WIDTH);
    hint:SetJustifyH("LEFT");
    hint:SetText("Click a word to choose the chats it is checked in. "
        .. "Whole words, any case: \"mount\" does not match \"mountain\". "
        .. "A * stands for the rest of the word: \"heal*\" matches \"healer\", "
        .. "\"*heal\" matches \"overheal\", \"*heal*\" matches \"unhealthy\".");

    return anchorY - y + 68;
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------

local function CreateWindow()
    local frame = CreateFrame("Frame", "ZartockChatHeraldConfig", UIParent, "BackdropTemplate");
    frame:SetWidth(WINDOW_WIDTH);
    frame:SetPoint("CENTER");
    frame:SetFrameStrata("DIALOG");
    frame:SetToplevel(true);
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    });
    frame:SetBackdropColor(0.05, 0.05, 0.07, 0.95);
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1);

    frame:EnableMouse(true);
    frame:SetMovable(true);
    frame:SetClampedToScreen(true);
    frame:RegisterForDrag("LeftButton");
    frame:SetScript("OnDragStart", frame.StartMoving);
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing);

    -- Lets Escape close the window.
    table.insert(UISpecialFrames, "ZartockChatHeraldConfig");

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge");
    title:SetPoint("TOP", 0, -14);
    title:SetText("Zartock Chat Herald");

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton");
    close:SetPoint("TOPRIGHT", -2, -2);

    local y = -46;

    -- Keywords
    CreateHeader(frame, "Keyword alerts", y);
    y = y - 22;
    y = y - CreateKeywordEditor(frame, y);

    local nameCheckbox = SettingCheckbox(frame, y, "alertOnName", "Alert when my name comes up",
        "Your character's name counts as a keyword.", ns.Keywords.Rebuild);
    local nameChats = CreateButton(frame, "Chats...", 80, function(self)
        OpenPicker(self, "Your name is checked in", ns.db.nameChats);
    end);
    nameChats:SetPoint("RIGHT", frame, "RIGHT", -PADDING, 0);
    nameChats:SetPoint("TOP", nameCheckbox, "TOP", 0, -2);
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "highlight", "Colour keywords in the chat window",
        "Only messages that arrive after turning this on are coloured.");
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "alertSound", "Play a sound with each alert");
    y = y - CHECKBOX_HEIGHT - 6;

    local test = CreateButton(frame, "Test alert", 120, function()
        ns.Keywords.Alert("CHAT_MSG_GUILD", "Anyone up for a dungeon? Looking for a healer.",
            ns.playerName or "You", UnitGUID("player"), "healer");
    end);
    test:SetPoint("TOPLEFT", PADDING, y);

    local move = CreateButton(frame, "Move alerts", 120, nil);
    move:SetPoint("LEFT", test, "RIGHT", 8, 0);
    move:SetScript("OnClick", function(self)
        self:SetText(ns.ToggleAlertAnchor() and "Lock alerts" or "Move alerts");
    end);
    y = y - 38;

    -- Guild tab
    CreateHeader(frame, "Guild tab", y);
    y = y - 20;

    SettingCheckbox(frame, y, "guildBadge", "Unread counter on the Guild tab", nil,
        ns.GuildTab.UpdateBadge);
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "solidTabs", "Keep all chat tabs fully visible",
        "Stops the chat tabs from fading out when the mouse is not over the chat.",
        ns.GuildTab.ApplyTabAlpha);
    y = y - CHECKBOX_HEIGHT;
    CreateCheckbox(frame, y, {
        label = "Also show guild chat in the main tab",
        tooltip = "Turn off to have guild chat only in the Guild tab.",
        get = ns.GuildTab.IsInMainTab,
        set = ns.GuildTab.SetInMainTab,
    });
    y = y - CHECKBOX_HEIGHT - 6;

    local setup = CreateButton(frame, "Make or repair the Guild tab", 220, function()
        if ns.GuildTab.Setup() then
            ns.Print("The Guild tab shows guild, officer and guild achievement messages.");
        end
        Refresh();
    end);
    setup:SetPoint("TOPLEFT", PADDING, y);
    y = y - 38;

    -- Whispers
    CreateHeader(frame, "Whispers", y);
    y = y - 20;

    SettingCheckbox(frame, y, "popup", "Open the whisper window when a whisper arrives or is sent");
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "popupInCombat", "Open it in combat too",
        "When off, it opens as soon as combat ends.");
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "hideWhispersInChat", "Hide whispers from the normal chat",
        "They are then only in the whisper window. Only affects new messages.");
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "alwaysShowButton", "Always show the envelope button",
        "When off, it only shows while you have unread whispers.", ns.Whispers.UpdateButton);
    y = y - CHECKBOX_HEIGHT;
    SettingCheckbox(frame, y, "flashTaskbar", "Flash the taskbar icon when WoW is in the background");
    y = y - CHECKBOX_HEIGHT - 6;

    local open = CreateButton(frame, "Open whisper window", 160, function()
        ns.Whispers.Open();
    end);
    open:SetPoint("TOPLEFT", PADDING, y);

    local reset = CreateButton(frame, "Reset positions", 130, function()
        ns.ResetAlertAnchor();
        ns.Whispers.ResetPositions();
        ns.Print("Positions reset.");
    end);
    reset:SetPoint("TOPRIGHT", -PADDING, y);
    y = y - 22;

    frame:SetHeight(-y + PADDING);
    frame:SetScript("OnShow", Refresh);
    frame:SetScript("OnHide", function()
        if picker then
            picker:Hide();
        end
    end);
    frame:Hide();
    return frame;
end

function ns.ToggleConfig()
    window = window or CreateWindow();
    window:SetShown(not window:IsShown());
end

-- Called after slash commands change settings while the window is open.
function ns.RefreshConfig()
    if window and window:IsShown() then
        Refresh();
    end
end

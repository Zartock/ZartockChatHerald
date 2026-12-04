-- Guild chat in a chat tab of its own, with an unread counter.
--
-- On the first login of each character in a guild, a "Guild" chat tab is
-- made that shows guild chat, officer chat and guild achievements. After
-- that the tab belongs to the player: if it is closed or changed, it is not
-- made again unless asked for with /zch guildtab.
--
-- While the tab is not being looked at, every guild or officer message from
-- someone else adds one to a counter bubble on the tab. The bubble ignores the
-- fading of the chat tabs, so it stays visible. It turns red and pulses when
-- one of the unread messages mentions a keyword. Looking at the tab clears it.

local _, ns = ...

local GuildTab = {};
ns.GuildTab = GuildTab;

local TAB_NAME = "Guild";
local MESSAGE_GROUPS = { "GUILD", "OFFICER", "GUILD_ACHIEVEMENT" };

local guildFrame;
local badge;
local unread = 0;
local mentioned = false;

-- Chat frame setup functions have moved around between game versions: try
-- the old global, the newer ChatFrameUtil and the frame's own method.
local function CallChatFunction(name, frame, ...)
    local global = _G["ChatFrame_" .. name];
    if global then
        return global(frame, ...);
    end
    if ChatFrameUtil and ChatFrameUtil[name] then
        return ChatFrameUtil[name](frame, ...);
    end
    if frame[name] then
        return frame[name](frame, ...);
    end
end

local function IsWindowInUse(index)
    local frame = _G["ChatFrame" .. index];
    if not frame then
        return false;
    end
    local shown = select(7, FCF_GetChatWindowInfo(index));
    return shown or frame.isDocked;
end

local function FindFrame()
    local savedID = ns.charDB.guildFrameID;
    if savedID and IsWindowInUse(savedID) then
        return _G["ChatFrame" .. savedID];
    end

    for index = 1, NUM_CHAT_WINDOWS or 10 do
        if FCF_GetChatWindowInfo(index) == TAB_NAME and IsWindowInUse(index) then
            return _G["ChatFrame" .. index];
        end
    end
end

local function UpdateBadge()
    if not badge then
        return;
    end
    if not ns.db.guildBadge then
        badge:SetCount(0);
        return;
    end
    if mentioned then
        badge:SetColor(0.85, 0.1, 0.1);
    else
        badge:SetColor(0.15, 0.6, 0.15);
    end
    badge:SetCount(unread, mentioned);
end

local function MarkRead()
    unread = 0;
    mentioned = false;
    UpdateBadge();
end

local function Attach(frame)
    if guildFrame == frame then
        return;
    end
    guildFrame = frame;
    ns.charDB.guildFrameID = frame:GetID();

    local tab = _G[frame:GetName() .. "Tab"];
    if not tab then
        return;
    end

    badge = badge or ns.CreateBadge(tab);
    badge:SetParent(tab);
    badge:SetFrameLevel(tab:GetFrameLevel() + 5);
    -- The chat tabs fade out when the mouse is away; the bubble must not.
    badge:SetIgnoreParentAlpha(true);

    local text = tab.Text or _G[tab:GetName() .. "Text"];
    badge:ClearAllPoints();
    if text then
        badge:SetPoint("CENTER", text, "TOPRIGHT", 4, 6);
    else
        badge:SetPoint("CENTER", tab, "TOPRIGHT", -6, -6);
    end

    if not frame.zartockChatHeraldHooked then
        frame.zartockChatHeraldHooked = true;
        frame:HookScript("OnShow", function(self)
            if self == guildFrame then
                MarkRead();
            end
        end);
    end

    MarkRead();
end

-- Makes the guild tab (or repairs the one there is) and returns its frame.
function GuildTab.Setup()
    local frame = FindFrame();

    if not frame then
        if not FCF_OpenNewWindow then
            ns.Print("This game version does not let addons open chat tabs.");
            return;
        end
        FCF_OpenNewWindow(TAB_NAME);
        ns.charDB.guildFrameID = nil;
        frame = FindFrame();
    end

    if not frame then
        ns.Print("Could not open a new chat tab. Close one you don't need and try /zch guildtab again.");
        return;
    end

    CallChatFunction("RemoveAllMessageGroups", frame);
    CallChatFunction("RemoveAllChannels", frame);
    for _, group in ipairs(MESSAGE_GROUPS) do
        CallChatFunction("AddMessageGroup", frame, group);
    end

    -- Opening a tab selects it; go back to the main one.
    if frame.isDocked and DEFAULT_CHAT_FRAME ~= frame and FCF_SelectDockFrame then
        FCF_SelectDockFrame(DEFAULT_CHAT_FRAME);
    end

    ns.charDB.guildTabDone = true;
    Attach(frame);
    return frame;
end

-- Whether guild chat also shows in the main chat tab.
function GuildTab.IsInMainTab()
    local groups = { GetChatWindowMessages(DEFAULT_CHAT_FRAME:GetID()) };
    for _, group in ipairs(groups) do
        if group == "GUILD" then
            return true;
        end
    end
    return false;
end

function GuildTab.SetInMainTab(show)
    for _, group in ipairs({ "GUILD", "OFFICER" }) do
        CallChatFunction(show and "AddMessageGroup" or "RemoveMessageGroup", DEFAULT_CHAT_FRAME, group);
    end
end

function GuildTab.Select()
    if guildFrame and guildFrame.isDocked and FCF_SelectDockFrame then
        FCF_SelectDockFrame(guildFrame);
    elseif guildFrame then
        guildFrame:Show();
    end
end

-- Called by the keyword alerts for guild and officer messages.
function GuildTab.MarkMention()
    if guildFrame and not guildFrame:IsVisible() then
        mentioned = true;
        UpdateBadge();
    end
end

GuildTab.UpdateBadge = UpdateBadge;

--------------------------------------------------------------------------------
-- Tab visibility
--
-- The default chat fades its tabs: the selected one to 40% and the others to
-- 20% while the mouse is away, and the others to 60% even with the mouse on
-- the chat. These globals hold those levels and are read each time a tab
-- fades, so setting them to 1 keeps every tab fully visible. They are only
-- touched once the setting has been on, and turning it off puts the game's
-- own values back.
--------------------------------------------------------------------------------

local TAB_ALPHA_GLOBALS = {
    "CHAT_FRAME_TAB_SELECTED_MOUSEOVER_ALPHA",
    "CHAT_FRAME_TAB_SELECTED_NOMOUSE_ALPHA",
    "CHAT_FRAME_TAB_ALERTING_MOUSEOVER_ALPHA",
    "CHAT_FRAME_TAB_ALERTING_NOMOUSE_ALPHA",
    "CHAT_FRAME_TAB_NORMAL_MOUSEOVER_ALPHA",
    "CHAT_FRAME_TAB_NORMAL_NOMOUSE_ALPHA",
};

local originalTabAlpha; -- the game's values, saved before the first change

function GuildTab.ApplyTabAlpha()
    if not ns.db.solidTabs and not originalTabAlpha then
        return; -- never changed, nothing to undo
    end

    if not originalTabAlpha then
        originalTabAlpha = {};
        for _, name in ipairs(TAB_ALPHA_GLOBALS) do
            originalTabAlpha[name] = _G[name];
        end
    end

    for _, name in ipairs(TAB_ALPHA_GLOBALS) do
        if type(originalTabAlpha[name]) == "number" then
            _G[name] = ns.db.solidTabs and 1 or originalTabAlpha[name];
        end
    end

    -- Tabs keep their current alpha until they fade again; update them now.
    for index = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. index];
        local tab = _G["ChatFrame" .. index .. "Tab"];
        if frame and tab then
            if FCFTab_UpdateAlpha then
                FCFTab_UpdateAlpha(frame);
            elseif ns.db.solidTabs then
                tab:SetAlpha(1);
            end
        end
    end
end

-- For /zch test: pretend some guild messages came in.
function GuildTab.Test()
    if not guildFrame then
        ns.Print("There is no guild tab yet. Type /zch guildtab to make one.");
        return;
    end
    guildFrame:AddMessage("[Test] This line only shows in your guild tab.", ns.ChatColor("GUILD", 0.25, 1, 0.25));
    if guildFrame:IsVisible() then
        ns.Print("Switch to another chat tab, then run /zch test again to see the unread counter.");
        return;
    end
    unread = unread + 3;
    mentioned = true;
    UpdateBadge();
end

local function OnGuildMessage(_, _, sender, _, _, _, _, _, _, _, _, _, guid)
    if not guildFrame or guildFrame:IsVisible() or ns.IsMe(sender, guid) then
        return;
    end
    unread = unread + 1;
    UpdateBadge();
end

ns.On("CHAT_MSG_GUILD", OnGuildMessage);
ns.On("CHAT_MSG_OFFICER", OnGuildMessage);

local function SetUpOrAttach()
    if not ns.charDB.guildTabDone then
        if IsInGuild() then
            GuildTab.Setup();
        end
        return;
    end

    local frame = FindFrame();
    if frame then
        Attach(frame);
    end
end

ns.OnLogin(SetUpOrAttach);
ns.OnLogin(GuildTab.ApplyTabAlpha);

-- Joining a guild later on also gets the tab, once.
ns.On("PLAYER_GUILD_UPDATE", function()
    if ns.charDB and not ns.charDB.guildTabDone and IsInGuild() then
        C_Timer.After(1, SetUpOrAttach);
    end
end);

-- Tabs can be closed, docked and undocked; keep the bubble on the right one.
ns.On("UPDATE_CHAT_WINDOWS", function()
    if ns.charDB and ns.charDB.guildTabDone then
        local frame = FindFrame();
        if frame then
            Attach(frame);
        elseif guildFrame then
            -- The tab was closed.
            guildFrame = nil;
            MarkRead();
        end
    end
end);

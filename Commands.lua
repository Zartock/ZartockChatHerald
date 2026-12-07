-- /zch slash command and key binding.

local _, ns = ...

local TOGGLE_BUTTON = "ZartockChatHeraldToggle";

-- Bound in Bindings.xml; a click binding needs a named button to click.
local toggle = CreateFrame("Button", TOGGLE_BUTTON, UIParent);
toggle:SetScript("OnClick", function()
    ns.Whispers.Toggle();
end);

BINDING_HEADER_ZARTOCKCHATHERALD = "Zartock Chat Herald";
_G["BINDING_NAME_CLICK " .. TOGGLE_BUTTON .. ":LeftButton"] = "Open or close the whisper window";

local function OnOff(value)
    return value and "|cff00ff00on|r" or "|cffff5555off|r";
end

local function Toggle(key, description)
    ns.db[key] = not ns.db[key];
    ns.Print(description .. ": " .. OnOff(ns.db[key]));
end

local function ListKeywords()
    local entries = ns.db.keywords;
    if #entries == 0 then
        ns.Print("No keywords yet. Add one with /zch add <word>.");
    else
        ns.Print("Keywords:");
        for _, entry in ipairs(entries) do
            print("  " .. entry.word .. " |cff808080- " .. ns.Keywords.ChatSummary(entry.chats) .. "|r");
        end
    end
    ns.Print("Your name (" .. (ns.playerName or "?") .. ") counts as a keyword: " .. OnOff(ns.db.alertOnName)
        .. " |cff808080- " .. ns.Keywords.ChatSummary(ns.db.nameChats) .. "|r");
    ns.Print("To choose the chats for a word, open /zch and click the word.");
end

local function Help()
    local db = ns.db;
    ns.Print("Commands:");
    print("  /zch - open the settings window");
    print("  /zch w - open or close the whisper window (can also be bound to a key)");
    print("  /zch add <word> - alert when <word> comes up in chat (* for the rest of a word: heal*, *heal, *heal*)");
    print("  /zch remove <word> - stop alerting for <word>");
    print("  /zch keywords - list your keywords");
    print("  /zch name - alert when your name comes up (now " .. OnOff(db.alertOnName) .. ")");
    print("  /zch highlight - colour keywords in chat (now " .. OnOff(db.highlight) .. ")");
    print("  /zch sound - sound for keyword alerts (now " .. OnOff(db.alertSound) .. ")");
    print("  /zch guildtab - make or repair the Guild chat tab");
    print("  /zch guildmain - guild chat also in the main tab (now "
        .. OnOff(ns.GuildTab.IsInMainTab()) .. ")");
    print("  /zch badge - unread counter on the guild tab (now " .. OnOff(db.guildBadge) .. ")");
    print("  /zch tabs - keep all chat tabs fully visible (now " .. OnOff(db.solidTabs) .. ")");
    print("  /zch popup - open the whisper window when a whisper arrives or is sent (now " .. OnOff(db.popup) .. ")");
    print("  /zch combat - ...even in combat, not after it (now " .. OnOff(db.popupInCombat) .. ")");
    print("  /zch hide - hide whispers from the normal chat (now " .. OnOff(db.hideWhispersInChat) .. ")");
    print("  /zch button - always show the envelope button (now " .. OnOff(db.alwaysShowButton) .. ")");
    print("  /zch flash - flash the taskbar icon when tabbed out (now " .. OnOff(db.flashTaskbar) .. ")");
    print("  /zch move - unlock or lock the keyword alert position");
    print("  /zch reset - put the window, button and alerts back in their default places");
    print("  /zch test - try everything out");
end

local COMMANDS = {};

COMMANDS.w = function() ns.Whispers.Toggle(); end;
COMMANDS.whispers = COMMANDS.w;

COMMANDS.add = function(arg)
    if arg == "" then
        ns.Print("Usage: /zch add <word>");
    elseif ns.Keywords.Add(arg) then
        ns.Print("Now alerting for \"" .. ns.Lower(arg) .. "\" in "
            .. ns.Keywords.ChatSummary(ns.Keywords.Get(arg).chats)
            .. ". To change the chats, open /zch and click the word.");
    else
        ns.Print("\"" .. ns.Lower(arg) .. "\" is already a keyword.");
    end
end;

COMMANDS.remove = function(arg)
    if ns.Keywords.Remove(arg) then
        ns.Print("No longer alerting for \"" .. ns.Lower(arg) .. "\".");
    else
        ns.Print("\"" .. arg .. "\" is not a keyword.");
        ListKeywords();
    end
end;
COMMANDS.del = COMMANDS.remove;

COMMANDS.keywords = ListKeywords;
COMMANDS.list = ListKeywords;

COMMANDS.name = function()
    Toggle("alertOnName", "Alert when your name comes up");
    ns.Keywords.Rebuild();
end;
COMMANDS.highlight = function()
    Toggle("highlight", "Colour keywords in chat (new messages only)");
end;
COMMANDS.sound = function()
    Toggle("alertSound", "Sound for keyword alerts");
end;

COMMANDS.guildtab = function()
    if ns.GuildTab.Setup() then
        ns.Print("The Guild tab shows guild, officer and guild achievement messages.");
    end
end;
COMMANDS.guildmain = function()
    local show = not ns.GuildTab.IsInMainTab();
    ns.GuildTab.SetInMainTab(show);
    ns.Print("Guild chat in the main chat tab: " .. OnOff(show));
end;
COMMANDS.tabs = function()
    Toggle("solidTabs", "Keep all chat tabs fully visible");
    ns.GuildTab.ApplyTabAlpha();
end;
COMMANDS.badge = function()
    Toggle("guildBadge", "Unread counter on the guild tab");
    ns.GuildTab.UpdateBadge();
end;

COMMANDS.popup = function()
    Toggle("popup", "Open the whisper window when a whisper arrives or is sent");
end;
COMMANDS.combat = function()
    Toggle("popupInCombat", "Open it in combat too");
end;
COMMANDS.hide = function()
    Toggle("hideWhispersInChat", "Hide whispers from the normal chat (new messages only)");
end;
COMMANDS.button = function()
    Toggle("alwaysShowButton", "Always show the envelope button");
    ns.Whispers.UpdateButton();
end;
COMMANDS.flash = function()
    Toggle("flashTaskbar", "Flash the taskbar icon");
end;

COMMANDS.move = function()
    if ns.ToggleAlertAnchor() then
        ns.Print("Drag the blue box to where keyword alerts should appear, then /zch move again.");
    else
        ns.Print("Alert position locked.");
    end
end;
COMMANDS.reset = function()
    ns.ResetAlertAnchor();
    ns.Whispers.ResetPositions();
    ns.Print("Positions reset.");
end;

COMMANDS.test = function()
    ns.Keywords.Alert("CHAT_MSG_GUILD", "Anyone up for a dungeon? Looking for a healer.",
        ns.playerName or "You", UnitGUID("player"), "healer");
    ns.GuildTab.Test();
    ns.Whispers.Test();
end;

SLASH_ZARTOCKCHATHERALD1 = "/zch";
SLASH_ZARTOCKCHATHERALD2 = "/zartockchatherald";
SlashCmdList["ZARTOCKCHATHERALD"] = function(msg)
    local cmd, arg = strtrim(msg or ""):match("^(%S*)%s*(.-)$");
    local handler = COMMANDS[cmd:lower()];
    if cmd == "" then
        ns.ToggleConfig();
    elseif handler then
        handler(arg);
        ns.RefreshConfig();
    else
        Help();
    end
end;

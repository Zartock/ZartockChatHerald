-- Pop-up notices near the top of the screen, used for keyword alerts.
--
-- Up to MAX_TOASTS show at once, newest on top. Each one goes away after
-- TOAST_SECONDS unless the mouse is over it. Left-click runs the notice's
-- action (such as opening the guild tab), right-click just dismisses it.

local _, ns = ...

local MAX_TOASTS = 4;
local TOAST_SECONDS = 12;
local TOAST_WIDTH = 380;
local TOAST_HEIGHT = 52;
local GAP = 4;

local anchor;
local active = {}; -- newest first
local pool = {};

local function CreateAnchor()
    anchor = CreateFrame("Frame", "ZartockChatHeraldAlertAnchor", UIParent, "BackdropTemplate");
    anchor:SetSize(TOAST_WIDTH, TOAST_HEIGHT);
    anchor:SetFrameStrata("HIGH");
    anchor:SetPoint("TOP", 0, -150);
    ns.RestorePosition(anchor, "alerts");
    ns.MakeDraggable(anchor, "alerts");
    anchor:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    });
    anchor:SetBackdropColor(0.1, 0.4, 0.8, 0.6);

    local label = anchor:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    label:SetPoint("CENTER");
    label:SetText("Keyword alerts appear here. Drag to move, /zch move to lock.");

    -- Only shown (and so only draggable) while unlocked.
    anchor:EnableMouse(true);
    anchor:Hide();
    return anchor;
end

local function Layout()
    for index, toast in ipairs(active) do
        toast:ClearAllPoints();
        toast:SetPoint("TOP", anchor, "TOP", 0, -(index - 1) * (TOAST_HEIGHT + GAP));
    end
end

local function Release(toast)
    for index, other in ipairs(active) do
        if other == toast then
            table.remove(active, index);
            break;
        end
    end
    toast.token = nil;
    toast:Hide();
    table.insert(pool, toast);
    Layout();
end

local function CreateToast()
    local toast = CreateFrame("Button", nil, UIParent, "BackdropTemplate");
    toast:SetSize(TOAST_WIDTH, TOAST_HEIGHT);
    toast:SetFrameStrata("HIGH");
    toast:RegisterForClicks("LeftButtonUp", "RightButtonUp");
    toast:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    });
    toast:SetBackdropColor(0.05, 0.05, 0.08, 0.95);

    local bar = toast:CreateTexture(nil, "ARTWORK");
    bar:SetPoint("TOPLEFT", 5, -5);
    bar:SetPoint("BOTTOMLEFT", 5, 5);
    bar:SetWidth(4);
    toast.bar = bar;

    local title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    title:SetPoint("TOPLEFT", 16, -9);
    title:SetPoint("RIGHT", -10, 0);
    title:SetJustifyH("LEFT");
    toast.title = title;

    local body = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
    body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4);
    body:SetPoint("RIGHT", -10, 0);
    body:SetJustifyH("LEFT");
    body:SetJustifyV("TOP");
    body:SetWordWrap(true);
    body:SetMaxLines(2);
    toast.body = body;

    local fadeIn = toast:CreateAnimationGroup();
    local alpha = fadeIn:CreateAnimation("Alpha");
    alpha:SetFromAlpha(0);
    alpha:SetToAlpha(1);
    alpha:SetDuration(0.2);
    toast.fadeIn = fadeIn;

    toast:SetScript("OnClick", function(self, button)
        local onClick = self.onClick;
        Release(self);
        if button == "LeftButton" and onClick then
            onClick();
        end
    end);
    toast:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM");
        GameTooltip:AddLine(self.title:GetText());
        GameTooltip:AddLine(self.fullText, 1, 1, 1, true);
        GameTooltip:AddLine(" ");
        GameTooltip:AddLine(self.onClick and "Left-click to go there, right-click to dismiss."
            or "Click to dismiss.", 0.6, 0.6, 0.6);
        GameTooltip:Show();
    end);
    toast:SetScript("OnLeave", GameTooltip_Hide);

    return toast;
end

local function ExpireLater(toast, token)
    C_Timer.After(TOAST_SECONDS, function()
        if toast.token ~= token then
            return; -- already gone or reused
        end
        if toast:IsMouseOver() then
            ExpireLater(toast, token);
        else
            Release(toast);
        end
    end);
end

-- options: title, text, color = {r, g, b}, onClick
function ns.ShowToast(options)
    anchor = anchor or CreateAnchor();

    if #active >= MAX_TOASTS then
        Release(active[#active]);
    end

    local toast = table.remove(pool) or CreateToast();
    local color = options.color or { 1, 0.5, 0 };
    toast.bar:SetColorTexture(color[1], color[2], color[3], 1);
    toast.title:SetText(options.title);
    toast.title:SetTextColor(color[1], color[2], color[3]);
    toast.body:SetText(options.text);
    toast.fullText = options.text;
    toast.onClick = options.onClick;

    local token = {};
    toast.token = token;
    table.insert(active, 1, toast);
    Layout();
    toast:Show();
    toast.fadeIn:Play();
    ExpireLater(toast, token);
end

-- Shows or hides the drag handle for the alert position. Returns true when
-- now unlocked.
function ns.ToggleAlertAnchor()
    anchor = anchor or CreateAnchor();
    anchor:SetShown(not anchor:IsShown());
    return anchor:IsShown();
end

function ns.ResetAlertAnchor()
    ns.db.positions.alerts = nil;
    if anchor then
        anchor:ClearAllPoints();
        anchor:SetPoint("TOP", 0, -150);
        Layout();
    end
end

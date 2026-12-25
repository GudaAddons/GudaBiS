-- The wishlist toggle other addons' item rows get (GB-072): the GudaBiS shield at the
-- right end of the row (author, 2026-10-28: on the icon it was too small, and the gold
-- glow drew a square). Its colour says what the item is to this character (GB-169, a
-- user's ask, 2026-12-26: see at a glance whether a boss drops your BiS), from
-- Match:Item with owned items included:
--   gold (the shield's own colours)  on the MS list, BiS or alternative, or a tier token
--   blue                             on the OS list
--   pink                             on the wishlist only
--   grey                             none of these
-- An item the character already has (Owned:Has) is shown half transparent. Hovering
-- lights the shield up; the tooltip names the match ("BiS · Tier 1"), says where the
-- owned copy is, and what a click does: a click adds or removes the wishlist entry.
--
-- The integrations (AtlasLoot, ForeverDungeonJournal) reuse their rows, so the toggle is
-- made once per row, the first time that row shows an item, and placed and repainted on
-- every fill. Shown toggles repaint when the wishlist changes anywhere.
--
-- Also here: "On your GudaBiS wishlist" on any item tooltip for a wished item.
--
--   WishToggle.Paint(owner, point, relativeTo, relativePoint, x, y, itemID[, source])
--   WishToggle.Hide(owner)

local addonName, ns = ...
local L = ns.L

local WishToggle = ns:RegisterModule("WishToggle")

WishToggle.SIZE = 18
local ICON = ns.Theme.LOGO
local OFF_ALPHA = 0.6
local OWNED_ALPHA = 0.5
local TOOLTIP_COLOR = ns.Theme.BADGE_COLORS.wish
local TITLE_COLORS = ns.Theme.TITLE_COLORS
local TINTS = { os = ns.Theme.BADGE_COLORS.os, wish = ns.Theme.BADGE_COLORS.wish }
local WHITE = { 1, 1, 1 }

local toggles = setmetatable({}, { __mode = "k" })

local function ListOf(match)
    if match.token then return nil end
    if match.role == "ms" then return ns.Lists:MainSpec() end
    if match.role == "os" then return ns.Lists:OffSpec() end
    return nil
end

local function PaintState(toggle)
    local match = ns.Match:Item(toggle.itemID, true)
    local owned = ns.Owned:Has(toggle.itemID)
    local tint = match and TINTS[match.role]
    toggle.icon:SetDesaturated(match == nil or tint ~= nil)
    local color = tint or WHITE
    toggle.icon:SetVertexColor(color[1], color[2], color[3])
    local alpha = match and (owned and OWNED_ALPHA or 1) or OFF_ALPHA
    toggle.icon:SetAlpha(toggle.hovered and 1 or alpha)
    toggle.match = match
    toggle.on = ns.Wishlist:Has(toggle.itemID)
end

local function ShowTooltip(toggle)
    toggle.hovered = true
    PaintState(toggle)
    GameTooltip:SetOwner(toggle, "ANCHOR_RIGHT")
    local match = toggle.match
    if match then
        local label = ns.Match.Label(match)
        local list = ListOf(match)
        if list then label = label .. " · " .. (list.custom and list.name or list.set) end
        local color = TITLE_COLORS[match.role] or TOOLTIP_COLOR
        GameTooltip:SetText(label, color[1], color[2], color[3])
        local text, r, g, b = ns.Owned:Describe(toggle.itemID)
        if text then GameTooltip:AddLine(text, r, g, b) end
        GameTooltip:AddLine(toggle.on and L.WISH_REMOVE or L.WISH_ADD, 1, 1, 1)
    else
        GameTooltip:SetText(L.WISH_ADD)
    end
    GameTooltip:Show()
end

local function HideTooltip(toggle)
    toggle.hovered = false
    PaintState(toggle)
    GameTooltip:Hide()
end

local function OnClick(toggle)
    ns.Wishlist:Toggle(toggle.itemID, toggle.source)
    PaintState(toggle)
    if GameTooltip:IsOwned(toggle) then ShowTooltip(toggle) end
end

local function Create(owner)
    local toggle = CreateFrame("Button", nil, owner)
    toggle:SetSize(WishToggle.SIZE, WishToggle.SIZE)
    toggle:SetFrameLevel((owner:GetFrameLevel() or 0) + 5)
    toggle.icon = toggle:CreateTexture(nil, "OVERLAY")
    toggle.icon:SetTexture(ICON)
    toggle.icon:SetAllPoints()
    toggle:SetScript("OnClick", OnClick)
    toggle:SetScript("OnEnter", ShowTooltip)
    toggle:SetScript("OnLeave", HideTooltip)
    owner.gudaBiSWish = toggle
    toggles[toggle] = true
    return toggle
end

function WishToggle.Paint(owner, point, relativeTo, relativePoint, x, y, itemID, source)
    local toggle = owner.gudaBiSWish or Create(owner)
    toggle:ClearAllPoints()
    toggle:SetPoint(point, relativeTo or owner, relativePoint, x, y)
    toggle.itemID = itemID
    toggle.source = source
    PaintState(toggle)
    toggle:Show()
    return toggle
end

function WishToggle.Hide(owner)
    local toggle = owner and owner.gudaBiSWish
    if toggle then toggle:Hide() end
end

-- Shown shields repaint when what they show changes: the wishlist, what the character
-- has (every bag update, so only shields on screen), the level bracket.
local function RepaintShown()
    for toggle in pairs(toggles) do
        if toggle.itemID and toggle:IsVisible() then PaintState(toggle) end
    end
end

ns.Events:Register("GBIS_WISHLIST_CHANGED", RepaintShown, "WishToggle")
ns.Events:Register("GBIS_OWNED_CHANGED", RepaintShown, "WishToggle")
ns.Events:Register("GBIS_PHASE_CHANGED", RepaintShown, "WishToggle")

local function AddTooltipLine(tooltip)
    if not (tooltip and tooltip.GetItem) then return end
    local _, link = tooltip:GetItem()
    local itemID = ns.Match.ItemIDFromLink(link)
    if itemID and ns.Wishlist:Has(itemID) then
        tooltip:AddLine(L.WISHLIST_TOOLTIP, TOOLTIP_COLOR[1], TOOLTIP_COLOR[2], TOOLTIP_COLOR[3])
    end
end

ns.Events:Register("GBIS_INITIALIZED", function()
    ns.Compat.HookItemTooltips(AddTooltipLine)
end, "WishToggle")

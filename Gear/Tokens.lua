-- Tier tokens (GB-167): a boss drops a token, not the set piece the guide lists, so the
-- piece's item ID never matches. A token is recognised by its own data instead:
--   - epic or better, not equippable (no equip location)
--   - its tooltip's "Classes:" line (Blizzard's ITEM_CLASSES_ALLOWED) lists the player's
--     class as the client writes it (Compat.PlayerClassNames), compared as whole names
--     ("Hunter" is not "Demon Hunter"), so it reads the same in every language (Rule 6)
-- An item is judged when it drops (Match) or is hovered, once per session; while its
-- data or tooltip is not loaded it is judged again next time. Owned's bag scan only
-- looks up the verdict (Tokens:Known), so it never reads a tooltip (Rule 1).
--
-- A token counts only for the lists the character plays: MS and OS of every talent group
-- (Lists:PlayedLists; author, 2026-12-25: Holy and Protection gloves owned, no alert for
-- a gloves token though Retribution's are missing). It matches while one of them has a
-- set piece (the client's item set ID) in a tier slot that the character does not have
-- (Owned:Has). Those items are asked to load on entering the world, and when found not
-- loaded, so the next drop can read them.
--
-- Which slot a token buys is not in its data: it is learned when the player trades one in
-- at an NPC (a gossip, quest or merchant window open, the bank closed): a known token
-- leaves the bags and a set piece arrives within LEARN_WINDOW seconds. Kept account-wide
-- in GudaBiS_DB.tokens[tokenID] = INVSLOT; /gbis tokens reset forgets them. A learned
-- token matches only that slot and names it; auto-roll rolls only for learned tokens.
--
--   Tokens:IsForMe(itemID) -> bool        Tokens:Known(itemID) -> bool (no lookup)
--   Tokens:Match(itemID) -> nil | { role, rank = 1, slot (learned) | nil, token = true, learned = bool }
--   Tokens:BagsScanned(bags, held)       Owned's bag scan: equippable IDs, known token counts
--   Tokens.ClassesIn(text), Tokens.NamesClass(list, ...)   pure, tested offline

local addonName, ns = ...
local L = ns.L

local Tokens = ns:RegisterModule("Tokens")

local GetItemInfo = ns.GetItemInfo
local GetItemInfoInstant = ns.GetItemInfoInstant

local QUALITY_EPIC = 4
local LEARN_WINDOW = 10
local SET_ID_RETURN = 16
local NOT_EQUIPPABLE = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true }

local TIER_SLOTS = { 1, 3, 5, 10, 7, 8, 9, 6 }
local ROLES = { "ms", "os" }

local NPC_OPEN = { "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "MERCHANT_SHOW" }
local NPC_CLOSED = { "GOSSIP_CLOSED", "QUEST_FINISHED", "MERCHANT_CLOSED" }

local verdicts = {}
local classesPattern
local atNpc = false
local seenBags, seenHeld
local lastBags, lastHeld = {}, {}
local spent, spentAt

-- The class list of a "Classes: %s" line, or nil.
function Tokens.ClassesIn(text)
    if type(text) ~= "string" then return nil end
    if not classesPattern then
        local format = ITEM_CLASSES_ALLOWED
        if type(format) ~= "string" then return nil end
        local escaped = format:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
        classesPattern = "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
    end
    return text:match(classesPattern)
end

-- Whether a class list names one of the given class names as a whole entry. Lists are
-- comma separated; Chinese clients use "，" or "、".
function Tokens.NamesClass(list, ...)
    local normalized = list:gsub("，", ","):gsub("、", ",")
    for entry in (normalized .. ","):gmatch("([^,]*),") do
        local name = entry:match("^%s*(.-)%s*$")
        for i = 1, select("#", ...) do
            if name == select(i, ...) then return true end
        end
    end
    return false
end

-- true / false, or nil while the item's data or tooltip is not loaded.
local function Check(itemID)
    local _, _, _, equipLoc = GetItemInfoInstant(itemID)
    if not NOT_EQUIPPABLE[equipLoc or ""] then return false end
    local name, _, quality = GetItemInfo(itemID)
    if not name then return nil end
    if (quality or 0) < QUALITY_EPIC then return false end
    local lines = ns.Compat.ItemTooltipLines(itemID)
    if not lines then return nil end
    for _, text in ipairs(lines) do
        local list = Tokens.ClassesIn(text)
        if list then return Tokens.NamesClass(list, ns.Compat.PlayerClassNames()) end
    end
    return false
end

function Tokens:IsForMe(itemID)
    if not itemID then return false end
    local verdict = verdicts[itemID]
    if verdict == nil then
        verdict = Check(itemID)
        verdicts[itemID] = verdict
    end
    return verdict == true
end

function Tokens:Known(itemID)
    return verdicts[itemID] == true
end

local function LearnedSlot(itemID)
    local learned = ns.db and ns.db.tokens
    return learned and learned[itemID]
end

local function IsSetPiece(itemID)
    local name = GetItemInfo(itemID)
    if not name then
        ns.Compat.RequestItem(itemID)
        return false
    end
    return (select(SET_ID_RETURN, GetItemInfo(itemID))) ~= nil
end

local function Missing(list, slot)
    local itemID = list.items[slot]
    return itemID ~= nil and IsSetPiece(itemID) and not ns.Owned:Has(itemID)
end

local function MissingSlot(list, learned)
    if learned then return Missing(list, learned) end
    for _, slot in ipairs(TIER_SLOTS) do
        if Missing(list, slot) then return true end
    end
    return false
end

function Tokens:Match(itemID)
    if not self:IsForMe(itemID) then return nil end
    local learned = LearnedSlot(itemID)
    local roles, lists = ns.Lists:PlayedLists()
    for _, role in ipairs(ROLES) do
        for i, list in ipairs(lists) do
            if roles[i] == role and MissingSlot(list, learned) then
                return { role = role, rank = 1, slot = learned, token = true, learned = learned ~= nil }
            end
        end
    end
    return nil
end

local function RequestPlayedPieces()
    local _, lists = ns.Lists:PlayedLists()
    for _, list in ipairs(lists) do
        for _, slot in ipairs(TIER_SLOTS) do
            local itemID = list.items[slot]
            if itemID and not GetItemInfo(itemID) then ns.Compat.RequestItem(itemID) end
        end
    end
end

-- A set piece's tier slot from its equip location, or nil.
local function TierSlot(itemID)
    local _, _, _, equipLoc = GetItemInfoInstant(itemID)
    for _, slot in ipairs(TIER_SLOTS) do
        if ns.Lists.FitsSlot(equipLoc, slot) then return IsSetPiece(itemID) and slot or nil end
    end
    return nil
end

local function Learn(bags, now)
    if not spent or now - spentAt > LEARN_WINDOW then return end
    for itemID in pairs(bags) do
        if not lastBags[itemID] then
            local slot = TierSlot(itemID)
            if slot then
                ns.db.tokens[spent] = slot
                ns:Debug("token", spent, "-> slot", slot)
                spent = nil
                return
            end
        end
    end
end

local function Remember(bags, held)
    wipe(lastBags)
    for itemID in pairs(bags) do lastBags[itemID] = true end
    wipe(lastHeld)
    for tokenID, count in pairs(held) do lastHeld[tokenID] = count end
end

-- After each bag scan. Only at an NPC (or while a spent token waits for its piece) are
-- the bags compared and remembered; elsewhere this only keeps the scan's tables.
function Tokens:BagsScanned(bags, held)
    seenBags, seenHeld = bags, held
    local now = GetTime()
    if spent and now - spentAt > LEARN_WINDOW then spent = nil end
    if not (atNpc or spent) then return end
    if atNpc and not ns.Owned:IsBankOpen() then
        for tokenID, count in pairs(lastHeld) do
            if (held[tokenID] or 0) < count then spent, spentAt = tokenID, now end
        end
    end
    Learn(bags, now)
    Remember(bags, held)
end

local function OnNpcOpen()
    if atNpc then return end
    atNpc = true
    if seenBags then Remember(seenBags, seenHeld) end
end

local function OnHover(tooltip)
    if not (tooltip and tooltip.GetItem) then return end
    local _, link = tooltip:GetItem()
    local itemID = ns.Match.ItemIDFromLink(link)
    if itemID then Tokens:IsForMe(itemID) end
end

ns.Events:Register("GBIS_INITIALIZED", function()
    local events = ns.Events
    for _, event in ipairs(NPC_OPEN) do events:Register(event, OnNpcOpen, "Tokens") end
    for _, event in ipairs(NPC_CLOSED) do events:Register(event, function() atNpc = false end, "Tokens") end
    events:Register("PLAYER_ENTERING_WORLD", RequestPlayedPieces, "Tokens")
    ns.Compat.HookItemTooltips(OnHover)
end, "Tokens")

ns.SlashCommands:Register("tokens", function(args)
    if (args[1] or ""):lower() ~= "reset" then
        print(L.HELP_TOKENS)
        return
    end
    local count = 0
    for tokenID in pairs(ns.db.tokens) do
        ns.db.tokens[tokenID] = nil
        count = count + 1
    end
    ns:Print(string.format(L.TOKENS_RESET, count))
end, L.HELP_TOKENS)

-- Tier tokens (GB-167): a boss drops a token, not the set piece the guide lists, so the
-- piece's item ID never matches. A token is recognised by its own data instead:
--   - epic or better, not equippable (no equip location)
--   - its tooltip's "Classes:" line (Blizzard's ITEM_CLASSES_ALLOWED) names the player's
--     class as the client writes it (UnitClass, LOCALIZED_CLASS_NAMES_*), so it reads
--     the same in every language (RULES.md Rule 6)
-- Each item is checked once per session; an item whose data is not loaded yet is asked
-- again next time.
--
-- A token counts only for the lists the character plays: MS and OS of every talent group
-- (Lists:PlayedLists; author, 2026-12-25: Holy and Protection gloves owned, no alert for
-- a gloves token though Retribution's are missing). It matches while one of them has a
-- set piece (the client's item set ID) in a tier slot that the character does not have
-- (Owned:Has). Which slot a token buys is not in its data: it is learned when the player
-- trades one in, as a token leaving the bags and a set piece arriving in them within
-- LEARN_WINDOW seconds, and kept account-wide in GudaBiS_DB.tokens[tokenID] = INVSLOT.
-- A learned token matches only that slot and names it; auto-roll rolls only for learned
-- tokens (AutoRoll.Decide).
--
--   Tokens:IsForMe(itemID) -> bool
--   Tokens:Match(itemID) -> nil | { role, rank = 1, slot (learned) | nil, token = true, learned = bool }
--   Tokens:BagsScanned(bags, held)   Owned's bag scan: equippable IDs, token counts
--   Tokens.ClassesIn(text) -> the class list of a "Classes:" line, or nil

local addonName, ns = ...

local Tokens = ns:RegisterModule("Tokens")

local QUALITY_EPIC = 4
local LEARN_WINDOW = 10
local SET_ID_RETURN = 16

local TIER_SLOTS = { 1, 3, 5, 10, 7, 8, 9, 6 }
local SLOT_OF_EQUIP_LOC = {
    INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6,
    INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10,
}
local ROLES = { "ms", "os" }

local verdicts = {}
local classesPattern
local scanTooltip
local lastBags, lastHeld = {}, {}
local scanned = false
local spent, spentAt

local function LearnedSlots()
    local db = ns.db
    if not db then return nil end
    db.tokens = db.tokens or {}
    return db.tokens
end

-- "Classes: %s" as a Lua pattern that captures the list.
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

local function NamesPlayerClass(list)
    local shown, class = UnitClass("player")
    local names = { shown, LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class],
        LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[class] }
    for i = 1, 3 do
        local name = names[i]
        if name and list:find(name, 1, true) then return true end
    end
    return false
end

-- The tooltip's left-hand lines: from tooltip data where the client has it (Retail
-- engine: Forever, MoP), else from a hidden tooltip.
local function TooltipLines(itemID)
    local api = C_TooltipInfo
    if api and api.GetItemByID then
        local ok, data = pcall(api.GetItemByID, itemID)
        local out = {}
        for _, line in ipairs(ok and data and data.lines or {}) do out[#out + 1] = line.leftText end
        return out
    end
    if not scanTooltip then
        scanTooltip = CreateFrame("GameTooltip", "GudaBiSTokenScan", nil, "GameTooltipTemplate")
        if not (scanTooltip and scanTooltip.SetOwner and scanTooltip.NumLines) then return {} end
        scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    if not scanTooltip.NumLines then return {} end
    scanTooltip:ClearLines()
    scanTooltip:SetItemByID(itemID)
    local out = {}
    for i = 1, scanTooltip:NumLines() do
        local left = _G["GudaBiSTokenScanTextLeft" .. i]
        out[#out + 1] = left and left:GetText() or nil
    end
    return out
end

-- true / false, or nil while the item's data is not loaded.
local function Check(itemID)
    local _, _, _, equipLoc = ns.GetItemInfoInstant(itemID)
    if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then return false end
    local name, _, quality = ns.GetItemInfo(itemID)
    if not name then return nil end
    if (quality or 0) < QUALITY_EPIC then return false end
    for _, text in ipairs(TooltipLines(itemID)) do
        local list = Tokens.ClassesIn(text)
        if list then return NamesPlayerClass(list) end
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

local function IsSetPiece(itemID)
    return (select(SET_ID_RETURN, ns.GetItemInfo(itemID))) ~= nil
end

local function Missing(list, slot)
    local itemID = list.items[slot]
    return itemID ~= nil and IsSetPiece(itemID) and not ns.Owned:Has(itemID)
end

local function MissingSlot(list, learned)
    if learned then return Missing(list, learned) and learned or nil end
    for _, slot in ipairs(TIER_SLOTS) do
        if Missing(list, slot) then return slot end
    end
    return nil
end

function Tokens:Match(itemID)
    if not self:IsForMe(itemID) then return nil end
    local learned = (LearnedSlots() or {})[itemID]
    local played = ns.Lists:PlayedLists()
    for _, role in ipairs(ROLES) do
        for _, entry in ipairs(played) do
            if entry.role == role and MissingSlot(entry.list, learned) then
                return { role = role, rank = 1, slot = learned, token = true, learned = learned ~= nil }
            end
        end
    end
    return nil
end

-- A set piece's tier slot from its equip location, or nil.
local function TierSlot(itemID)
    local _, _, _, equipLoc = ns.GetItemInfoInstant(itemID)
    local slot = SLOT_OF_EQUIP_LOC[equipLoc or ""]
    return slot and IsSetPiece(itemID) and slot or nil
end

local function Learn(newBags, now)
    if not spent or now - spentAt > LEARN_WINDOW then return end
    for itemID in pairs(newBags) do
        if not lastBags[itemID] then
            local slot = TierSlot(itemID)
            if slot then
                LearnedSlots()[spent] = slot
                ns:Debug("token", spent, "-> slot", slot)
                spent = nil
                return
            end
        end
    end
end

-- After each bag scan: a token of the player's that left the bags is remembered for
-- LEARN_WINDOW seconds, and the first new set piece in that time names its slot.
function Tokens:BagsScanned(bags, held)
    local now = GetTime()
    if scanned then
        for tokenID, count in pairs(lastHeld) do
            if (held[tokenID] or 0) < count then spent, spentAt = tokenID, now end
        end
        Learn(bags, now)
    end
    scanned = true
    wipe(lastBags)
    for itemID in pairs(bags) do lastBags[itemID] = true end
    wipe(lastHeld)
    for tokenID, count in pairs(held) do lastHeld[tokenID] = count end
end

-- Registry for the generated BiS data of the loaded flavor (RULES.md Rules 2 and 7).
-- Exactly one flavor's Data/<Flavor>/Lists.lua registers here per client. Shared code
-- reads guide lists only through this module, never the generated table.
--
-- A list: id ("SPEC:phase:set"; Forever "SPEC:cap[:set][:faction]"), spec, class,
-- specID (nil where unmeasured), tree, phase, set (the guide's tab name), faction
-- (nil = both), url, updated, items/enchants/gems/alts keyed by INVSLOT, and on Forever
-- treeName (the talent tab's English name, the label's fallback where the client gives
-- none), author (the guide's writer, shown in grey), and on twink lists twinkLevel (the
-- level they are for: Lists offers them first at it, after the bracket's own lists
-- elsewhere; GB-170). A resistance list has anyPhase = true, no phase and the id "SPEC:res:set"; it
-- is offered in every phase, after that phase's own lists.
--
-- phaseKind "level" (Forever, GB-152): the phases are level caps (20, 30 ... 60), and the
-- default is the one that fits the character's level (Lists:Phase).
-- order (Forever, GB-164): a spec's lists in one phase sort by it, lowest first, and a
-- list without one comes after them; the first is the default (Pre-Raid at level 60).
-- pairsShareAlts (Forever): a ring or trinket pair whose second slot (12, 14) has no
-- alternatives of its own gets the first slot's (11, 13) table here, so every reader
-- still finds alts[slot]; a second slot with its own (the level-60 sets) keeps them.

local addonName, ns = ...

local Data = ns:RegisterModule("Data")

local ANY = "any"

local lists = {}
local byId = {}
local bySpec = {}
local phaseSet = {}

-- Ring and trinket pairs, first slot -> second; Lists reads them both ways.
Data.PAIRS = { [11] = 12, [13] = 14 }

local function SharePairAlts(list)
    local alts = list.alts
    if not alts then return end
    for first, second in pairs(Data.PAIRS) do
        if alts[first] and not alts[second] and list.items[second] then alts[second] = alts[first] end
    end
end

function Data:Register(def)
    assert(self.flavor == nil, "a second flavor registered data: " .. tostring(def.flavor))
    self.flavor = def.flavor
    self.defaultPhase = def.defaultPhase
    self.phaseLabels = def.phaseLabels
    self.phaseKind = def.phaseKind
    self.source = def.source
    for _, list in ipairs(def.lists) do
        if def.pairsShareAlts then SharePairAlts(list) end
        lists[#lists + 1] = list
        byId[list.id] = list
        local phases = bySpec[list.spec]
        if not phases then
            phases = {}
            bySpec[list.spec] = phases
        end
        local key = list.anyPhase and ANY or list.phase
        local forPhase = phases[key]
        if not forPhase then
            forPhase = {}
            phases[key] = forPhase
        end
        forPhase[#forPhase + 1] = list
        if not list.anyPhase then phaseSet[list.phase] = true end
    end
end

local function Allowed(list, faction)
    return list.faction == nil or list.faction == faction
end

function Data:Get(id)
    return byId[id]
end

function Data:Count()
    return #lists
end

-- Every guide list of the loaded flavor, in registration order. Read only.
function Data:All()
    return lists
end

-- The guide lists for a spec and phase that a character of `faction` may use, in
-- the guide's tab order, then the spec's resistance lists. A list without a faction
-- is for both. Nothing for a phase the data does not have.
-- A flavor whose lists have no phases (Retail: anyPhase only) offers them for any phase.
local function PhaseOffered(phase)
    return next(phaseSet) == nil or phaseSet[phase] == true
end

function Data:ForSpec(spec, phase, faction)
    local out = {}
    local phases = bySpec[spec]
    if not phases or not PhaseOffered(phase) then return out end
    for _, key in ipairs({ phase, ANY }) do
        for _, list in ipairs(phases[key] or {}) do
            if Allowed(list, faction) then out[#out + 1] = list end
        end
    end
    return out
end

-- Every guide list of a class for a phase that `faction` may use, ordered by talent
-- tree, then the phase's lists before the resistance lists, then spec, order and ID.
--
-- Asked on every loot line in a group (Match, via Lists:MainSpec), so the answer for a
-- class, phase and faction is worked out once and kept: the data never changes after
-- it registers. The returned table is shared and read only; copy it to add to it.
local NONE = {}
local forClass = {}
local NO_ORDER = math.huge

local function ListOrder(a, b)
    if a.tree ~= b.tree then return a.tree < b.tree end
    if (a.anyPhase or false) ~= (b.anyPhase or false) then return not a.anyPhase end
    if a.spec ~= b.spec then return a.spec < b.spec end
    local orderA, orderB = a.order or NO_ORDER, b.order or NO_ORDER
    if orderA ~= orderB then return orderA < orderB end
    return a.id < b.id
end

local function Kept(class, phase, faction)
    local byPhase = forClass[class]
    local byFaction = byPhase and byPhase[phase or false]
    return byFaction and byFaction[faction or false]
end

local function Keep(class, phase, faction, out)
    forClass[class] = forClass[class] or {}
    local byPhase = forClass[class]
    byPhase[phase or false] = byPhase[phase or false] or {}
    byPhase[phase or false][faction or false] = out
end

function Data:ForClass(class, phase, faction)
    if not PhaseOffered(phase) or class == nil then return NONE end
    local out = Kept(class, phase, faction)
    if out then return out end
    out = {}
    for _, list in ipairs(lists) do
        if list.class == class and (list.phase == phase or list.anyPhase) and Allowed(list, faction) then
            out[#out + 1] = list
        end
    end
    table.sort(out, ListOrder)
    Keep(class, phase, faction, out)
    return out
end

-- The data's phases in order; shared and read only, like ForClass.
local phaseList

function Data:Phases()
    if not phaseList then
        phaseList = {}
        for phase in pairs(phaseSet) do phaseList[#phaseList + 1] = phase end
        table.sort(phaseList)
    end
    return phaseList
end

function Data:HasPhase(phase)
    return phaseSet[phase] == true
end

function Data:Specs()
    local out = {}
    for spec in pairs(bySpec) do out[#out + 1] = spec end
    table.sort(out)
    return out
end

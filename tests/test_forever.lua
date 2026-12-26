-- M12: the WoW: Forever client loads its own TOC with wowtbc.gg's lists, whose phases
-- are level caps (GB-150-153): the bracket follows the character's level, a pick by
-- hand holds until the next bracket, chosen lists and roles carry across brackets, and
-- each faction gets its own lists. GudaBiS is a tab at the end of the Character
-- frame's mode tabs.

return function(T, H)
    local function Forever(opts)
        opts = opts or {}
        opts.client = "forever"
        return H.Boot(opts)
    end

    local function LevelUp(level)
        H.level = level
        H.Fire("PLAYER_LEVEL_UP", level)
    end

    T.case("Forever loads its own TOC and data, phases on", function()
        local ns = Forever()
        T.eq(H.toc, "GudaBiS_Camelot.toc", "Forever TOC")
        T.eq(ns.Expansion.ClientKey, "Forever", "client")
        T.eq(ns.Data.flavor, "Forever", "data")
        T.ok(ns.Features.HasPhases, "phases on")
        T.eq(table.concat(ns.Data:Phases(), ","), "20,30,40,50,60", "level caps")
        T.noErrors()
    end)

    T.case("the bracket follows the level and is labelled as a level", function()
        local ns = Forever({ level = 34 })
        T.eq(ns.Lists:Phase(), 40, "level 34 -> Level 40")
        T.eq(ns.Panel.PhaseLabel(40), "Level 40", "label")
        T.eq(ns.Lists:Current().id, "PALADIN_PROTECTION:40:Alliance", "Protection, Alliance")
        LevelUp(40)
        T.eq(ns.Lists:Phase(), 40, "a cap is its own bracket")
        LevelUp(70)
        T.eq(ns.Lists:Phase(), 60, "past the last cap")
        T.noErrors()
    end)

    T.case("the bracket is kept between level-ups: UnitLevel is not asked per loot line", function()
        local ns = Forever({ level = 34 })
        T.eq(ns.Lists:Phase(), 40, "worked out once")
        H.level = 55
        T.eq(ns.Lists:Phase(), 40, "kept until PLAYER_LEVEL_UP")
        H.Fire("PLAYER_LEVEL_UP", 55)
        T.eq(ns.Lists:Phase(), 60, "the event's level")
        T.noErrors()
    end)

    T.case("a pick by hand holds until the character levels into another bracket", function()
        local ns = Forever({ level = 34 })
        ns.Lists:SetPhase(20)
        T.eq(ns.Lists:Phase(), 20, "picked")
        LevelUp(39)
        T.eq(ns.Lists:Phase(), 20, "same bracket: still the pick")
        LevelUp(41)
        T.eq(ns.Lists:Phase(), 50, "next bracket: follows the level again")
        T.noErrors()
    end)

    T.case("the chosen list and MS/OS carry to the spec's first list in the next bracket", function()
        local ns = Forever({ level = 18, class = "DRUID", talentPoints = { 0, 31, 0 } })
        ns.Lists:Select("DRUID_FERAL_TANK:20:Alliance")
        ns.Lists:ToggleRole("ms", "DRUID_FERAL_TANK:20:Alliance")
        ns.Lists:ToggleRole("os", "DRUID_RESTORATION:20:Alliance")
        LevelUp(45)
        T.eq(ns.Lists:Current().id, "DRUID_FERAL_TANK:50:Alliance", "still Feral Tank")
        T.eq(ns.Lists:MainSpec().id, "DRUID_FERAL_TANK:50:Alliance", "MS in the new bracket")
        T.eq(ns.Lists:OffSpec().id, "DRUID_RESTORATION:50:Alliance", "OS in the new bracket")
        T.eq(ns.Lists:RoleOf("DRUID_FERAL_TANK:50:Alliance"), "ms", "labelled MS")
        LevelUp(55)
        T.eq(ns.Lists:Current().id, "DRUID_FERAL_TANK:60:preraid:Alliance", "Pre-Raid at 60, not leveling")
        T.eq(ns.Lists:MainSpec().id, "DRUID_FERAL_TANK:60:preraid:Alliance", "MS at 60")
        T.eq(ns.Lists:OffSpec().id, "DRUID_RESTORATION:60:preraid:Alliance", "OS at 60")
        T.noErrors()
    end)

    T.case("each faction sees its own lists only", function()
        local ns = Forever({ level = 60, faction = "Horde" })
        T.eq(ns.Lists:Current().id, "PALADIN_PROTECTION:60:preraid:Horde", "Horde list")
        for _, list in ipairs(ns.Data:ForClass("PALADIN", 60, "Horde")) do
            T.ok(list.faction == nil or list.faction == "Horde", "no Alliance list: " .. list.id)
        end
        T.noErrors()
    end)

    T.case("ring and trinket alternatives are written once and shared by the pair", function()
        local ns = Forever()
        local shared = 0
        for _, list in ipairs(ns.Data:All()) do
            if not list.order and list.alts[11] and list.items[12] then
                T.ok(list.alts[12] == list.alts[11], "same table: " .. list.id)
                shared = shared + 1
            end
            for _, slot in ipairs({ 12, 14 }) do
                if list.alts[slot - 1] and list.items[slot] then
                    T.ok(list.alts[slot] ~= nil, "second slot has alternatives: " .. list.id)
                end
            end
        end
        T.ok(shared > 0, "pairs with alternatives exist")
        T.noErrors()
    end)

    T.case("level 60 opens Pre-Raid, then Pre-Raid (realistic), Tier 1 and the leveling list", function()
        local ns = Forever({ level = 60 })
        T.eq(ns.Lists:Current().id, "PALADIN_PROTECTION:60:preraid:Alliance", "Pre-Raid by default")
        T.eq(ns.Lists:MainSpec().id, "PALADIN_PROTECTION:60:preraid:Alliance", "MS too")
        local sets = {}
        for _, list in ipairs(ns.Data:ForClass("PALADIN", 60, "Alliance")) do
            if list.spec == "PALADIN_PROTECTION" then sets[#sets + 1] = list.set end
        end
        T.eq(table.concat(sets, ","), "Pre-Raid,Pre-Raid (realistic),Tier 1,BiS", "menu order")
        T.noErrors()
    end)

    T.case("below 60 the bracket has only the leveling list", function()
        local ns = Forever({ level = 50 })
        for _, list in ipairs(ns.Data:ForClass("PALADIN", 50, "Alliance")) do
            T.ok(list.order == nil, "no level-60 set: " .. list.id)
        end
        T.eq(ns.Lists:Current().id, "PALADIN_PROTECTION:50:Alliance", "leveling list")
        T.noErrors()
    end)

    T.case("a pick of Tier 1 at 60 is kept", function()
        local ns = Forever({ level = 60 })
        ns.Lists:Select("PALADIN_PROTECTION:60:tier1:Alliance")
        T.eq(ns.Lists:Current().id, "PALADIN_PROTECTION:60:tier1:Alliance", "kept")
        T.noErrors()
    end)

    T.case("the level-60 sets carry enchants and their own ring alternatives", function()
        local ns = Forever()
        local sets, enchanted = 0, 0
        for _, list in ipairs(ns.Data:All()) do
            if list.order and not list.twinkLevel then
                sets = sets + 1
                if list.enchants and next(list.enchants) then enchanted = enchanted + 1 end
                for slot in pairs(list.enchants or {}) do
                    T.ok(list.items[slot] ~= nil, "enchant on a listed slot: " .. list.id)
                end
                for _, alt in ipairs(list.alts[11] or {}) do
                    T.ok(alt ~= list.items[12], "other ring not an alternative: " .. list.id)
                end
            else
                T.ok(list.enchants == nil or list.twinkLevel ~= nil, "leveling lists have no enchants: " .. list.id)
            end
        end
        T.eq(sets, 180, "3 sets x 30 specs x 2 factions")
        T.ok(enchanted > 0, "enchants present")
        T.noErrors()
    end)

    T.case("Survival melee is a list of its own on the Survival tree", function()
        local ns = Forever({ level = 60 })
        local melee = ns.Data:Get("HUNTER_SURVIVAL_MELEE:60:tier1:Alliance")
            or ns.Data:Get("HUNTER_SURVIVAL_MELEE:60:tier1")
        T.ok(melee ~= nil, "listed")
        T.eq(melee.tree, 3, "Survival tree")
        T.eq(melee.set, "Tier 1", "named after its set")
        T.noErrors()
    end)

    T.case("without C_SpecializationInfo answers, the talent tabs name the tree and pick the spec", function()
        local ns = Forever({ level = 60 })
        _G.C_SpecializationInfo.GetSpecializationInfo = function() return nil end
        local tabs = { { "Holy", 0 }, { "Protection", 31 }, { "Retribution", 5 } }
        _G.GetTalentTabInfo = function(i)
            local tab = tabs[i]
            if tab then return 800 + i, tab[1], "", 0, tab[2] end
        end
        T.eq(ns.Spec:TreeName(2), "Protection", "tree name from the talent tab")
        T.eq(ns.Spec:ActiveTree(), 2, "most points")
        _G.GetTalentTabInfo = function(i)
            local tab = tabs[i]
            if tab then return tab[1], 0, tab[2] end
        end
        T.eq(ns.Spec:ActiveTree(), 2, "older return order")
        T.noErrors()
    end)

    T.case("a C_SpecializationInfo answer named after the class is not a tree: the talent tab names it", function()
        local ns = Forever({ level = 60 })
        _G.C_SpecializationInfo.GetSpecializationInfo = function(tree)
            if tree == 1 then return 1451, "Paladin", "", 0, nil, nil, 0 end
        end
        local tabs = { { "Holy", 0 }, { "Protection", 31 }, { "Retribution", 5 } }
        _G.GetTalentTabInfo = function(i)
            local tab = tabs[i]
            if tab then return 800 + i, tab[1], "", 0, tab[2] end
        end
        T.eq(ns.Spec:TreeName(1), "Holy", "not the class name")
        local labels = {}
        for _, entry in ipairs(ns.Lists:SpecChoices()) do
            labels[entry.spec] = ns.Panel.SpecLabel(entry, ns.Spec:TreeName(entry.tree))
        end
        T.eq(labels.PALADIN_HOLY, "Holy", "Spec dropdown")
        T.eq(ns.Spec:ActiveTree(), 2, "points from the talent tabs")
        _G.GetTalentTabInfo = nil
        T.eq(ns.Spec:TreeName(1), nil, "Forever has no talent-tab API (author, 2026-12-25)")
        for _, entry in ipairs(ns.Lists:SpecChoices()) do
            if entry.spec == "PALADIN_HOLY" then
                T.eq(ns.Panel.SpecLabel(entry, ns.Spec:TreeName(entry.tree)), "Holy", "the data's tree name")
            end
        end
        T.noErrors()
    end)

    T.case("with no tree name from the client, the spec is labelled with the data's tree name", function()
        local ns = Forever({ level = 60 })
        _G.C_SpecializationInfo.GetSpecializationInfo = function() return nil end
        _G.GetTalentTabInfo = nil
        T.eq(ns.Spec:TreeName(2), nil, "client gives none")
        for _, entry in ipairs(ns.Lists:SpecChoices()) do
            if entry.spec == "PALADIN_PROTECTION" then
                T.eq(ns.Panel.SpecLabel(entry, ns.Spec:TreeName(entry.tree)), "Protection", "label")
            end
        end
        T.eq(ns.Panel.ListLabel(ns.Data:Get("PALADIN_PROTECTION:60:Alliance")), "BiS", "list named by its set")
        H.Slash("")
        T.noErrors()
    end)

    T.case("spec dropdown: specs sharing a tree get their own names; a pick opens Pre-Raid", function()
        local ns = Forever({ level = 60 })
        local labels = {}
        for _, entry in ipairs(ns.Lists:SpecChoices()) do
            labels[entry.spec] = ns.Panel.SpecLabel(entry, ns.Spec:TreeName(entry.tree))
        end
        T.eq(labels.PALADIN_SHOCKADIN, "Shockadin", "own name")
        T.eq(labels.PALADIN_HOLY, ns.Spec:TreeName(1) or "Holy", "tree name")
        T.eq(labels.PALADIN_PROTECTION, ns.Spec:TreeName(2) or "Protection", "tree name")
        ns.Lists:SelectSpec("PALADIN_SHOCKADIN")
        T.eq(ns.Lists:Current().id, "PALADIN_SHOCKADIN:60:preraid:Alliance", "Pre-Raid")
        local sets = {}
        for _, list in ipairs(ns.Lists:ChoicesFor("PALADIN_SHOCKADIN")) do sets[#sets + 1] = list.set end
        T.eq(table.concat(sets, ","), "Pre-Raid,Pre-Raid (realistic),Tier 1,BiS",
            "the spec's lists")
        local entry = { spec = "PALADIN_HOLY", tree = 1, treeName = "Holy" }
        T.eq(ns.Panel.SpecLabel(entry, nil), "Holy", "data's tree name when the client has none")
        T.noErrors()
    end)

    T.case("GB-170: at level 19 the twink lists come first; below and above they come after", function()
        local ns = Forever({ level = 19 })
        T.eq(ns.Lists:Phase(), 20, "level 20 bracket")
        local current = ns.Lists:Current()
        T.eq(current.twinkLevel, 19, "a twink list opens")
        T.eq(current.spec, "PALADIN_PROTECTION", "for the spec played")
        T.eq(current.set, "Twink 19 · Ret Spell Power", "the guide's first set")
        T.eq(current.author, "Mocha", "credited")
        T.ok(next(current.enchants) ~= nil, "with enchants")
        local names = {}
        for _, list in ipairs(ns.Lists:ChoicesFor("PALADIN_HOLY")) do names[#names + 1] = list.set end
        T.eq(table.concat(names, ","),
            "Twink 19 · Ret Spell Power,Twink 19 · Ret Strength / AP,Twink 19 · Holy,Twink 19 · Ret FC,Twink 19 · Holy FC,BiS",
            "every set of the class under each spec, twink first")
        T.eq(ns.Match:Item(current.items[1]).role, "ms", "the twink list is the default MS")
        LevelUp(20)
        T.eq(ns.Lists:Current().set, "BiS", "level 20: the bracket's own list")
        local ns18 = Forever({ level = 18 })
        local sets = {}
        for _, list in ipairs(ns18.Lists:ChoicesFor("PALADIN_HOLY")) do sets[#sets + 1] = list.set end
        T.eq(sets[1], "BiS", "level 18: BiS first")
        T.eq(sets[#sets], "Twink 19 · Holy FC", "twink lists after it")
        T.noErrors()
    end)

    T.case("Holy comes before Shockadin on the first tab", function()
        local ns = Forever({ level = 60, talentPoints = { 31, 0, 20 } })
        T.eq(ns.Lists:Current().spec, "PALADIN_HOLY", "Holy first")
        local shockadin = false
        for _, list in ipairs(ns.Data:ForClass("PALADIN", 60, "Alliance")) do
            if list.spec == "PALADIN_SHOCKADIN" then shockadin = true end
        end
        T.ok(shockadin, "Shockadin offered")
        T.noErrors()
    end)

    -- Forever's Character frame: a column of mode tabs (CharacterFrame.ModeTabs.Tabs, also
    -- among its children, as in the client). AddTab adds another addon's tab anchored
    -- under `under`, as Overlord does.
    local function WithModeTabs(blizzardCount, right)
        local base = _G.CreateFrame
        _G.CreateFrame = function(kind, name, parent, template)
            local made = base(kind, name, parent, template)
            if template == "LargeSideTabButtonTemplate" then
                made.Icon = base("Frame")
                made.SetFillToInterior = function() end
                made.SetChecked = function(self, checked) self.checked = checked end
                made.SetCustomOnMouseUpHandler = function(self, fn) self.onMouseUp = fn end
                if parent and parent.children then parent.children[#parent.children + 1] = made end
            end
            return made
        end
        local host = base("Frame")
        host.Tabs, host.children = {}, {}
        for i = 1, blizzardCount do
            local blizzard = base("Frame")
            blizzard.shown = true
            blizzard.SetCustomOnMouseUpHandler = function() end
            if i > 1 then blizzard:SetPoint("TOPLEFT", host.Tabs[i - 1], "BOTTOMLEFT", 0, -2) end
            host.Tabs[i] = blizzard
            host.children[#host.children + 1] = blizzard
        end
        function host.AddTab(under)
            local other = base("Frame")
            other.shown = true
            other.SetCustomOnMouseUpHandler = function() end
            other:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -2)
            host.children[#host.children + 1] = other
            return other
        end
        host.GetChildren = function() return unpack(host.children) end
        host.GetRight = function() return right end
        _G.CharacterFrame.GetRight = function() return 384 end
        _G.CharacterFrame.ModeTabs = host
        return host
    end

    T.case("the GudaBiS tab is the last of the Character frame's mode tabs", function()
        local ns = Forever({ level = 60 })
        local host = WithModeTabs(3, 384)
        _G.CharacterFrame:Show()
        local tab = ns.Panel.tab
        T.ok(ns.Panel.tabIsMode, "a mode tab")
        T.eq(tab.tooltipText, ns.L.TOOLTIP_TOGGLE, "tooltip")
        T.eq(tab.point[2], host.Tabs[3], "under Blizzard's last tab")
        T.eq(tab.point[3], "BOTTOMLEFT", "below it")
        T.ok(not tab.checked, "closed")
        tab.onMouseUp(tab, "LeftButton", true)
        T.ok(ns.Panel:IsShown(), "click opens the panel")
        T.ok(tab.checked, "checked while open")
        T.eq(_G.GudaBiSPanel.point[2], _G.CharacterFrame, "docked")
        tab.onMouseUp(tab, "LeftButton", true)
        T.ok(not ns.Panel:IsShown(), "click closes it")
        T.ok(not tab.checked, "unchecked")
        T.noErrors()
    end)

    T.case("the GudaBiS tab goes under another addon's tab, placed again after OnShow", function()
        local ns = Forever({ level = 60 })
        local host = WithModeTabs(2, 420)
        ns.Database:SetSetting("panelOpen", true)
        _G.CharacterFrame:Show()
        local overlord = host.AddTab(host.Tabs[2])
        H.Advance(0.1)
        T.eq(ns.Panel.tab.point[2], overlord, "under Overlord's tab, added after our OnShow")
        T.eq(_G.GudaBiSPanel.point[4], 36, "panel placed again after the column (420 - 384)")
        T.noErrors()
    end)

    T.case("a tab another addon hung under ours is never followed: no anchor loop", function()
        local ns = Forever({ level = 60 })
        local host = WithModeTabs(2, 384)
        _G.CharacterFrame:Show()
        host.AddTab(ns.Panel.tab)
        H.Advance(0.1)
        T.eq(ns.Panel.tab.point[2], host.Tabs[2], "still under Blizzard's last tab")
        T.noErrors()
    end)

    T.case("without mode tabs the side tab stays", function()
        local ns = Forever({ level = 60 })
        _G.CharacterFrame:Show()
        T.ok(not ns.Panel.tabIsMode, "side tab")
        T.eq(ns.Panel.tab.point[3], "TOPRIGHT", "on the Character frame's edge")
        T.noErrors()
    end)

    T.case("the panel opens with a level dropdown and repaints on a level up", function()
        local ns = Forever({ level = 29 })
        H.Slash("")
        T.ok(ns.Panel:IsShown(), "panel")
        LevelUp(31)
        T.eq(ns.Lists:Phase(), 40, "next bracket")
        T.noErrors()
    end)

    T.case("other flavors do not listen for level-ups", function()
        H.Boot({ client = "tbc" })
        T.ok(not H.Registered("PLAYER_LEVEL_UP"), "TBC: no PLAYER_LEVEL_UP")
        Forever()
        T.ok(H.Registered("PLAYER_LEVEL_UP"), "Forever listens")
    end)
end

-- GB-167: tier tokens. A token of the player's class matches while a list the character
-- plays (MS and OS of every talent group) is missing a set piece; its slot is learned
-- from a trade-in at an NPC; auto-roll waits for a learned slot.

return function(T, H)
    local TOKEN, OTHER_CLASS, HOLY_GLOVES, PROT_GLOVES, RET_GLOVES, HOLY_HELM = 900, 901, 500, 501, 502, 510

    local function Token(itemID, classes)
        H.cached[itemID] = true
        H.equipLoc[itemID] = ""
        H.itemClass[itemID] = 15
        H.tooltipLines[itemID] = { "Item" .. itemID, "Classes: " .. classes }
    end

    local function SetPiece(itemID, equipLoc)
        H.cached[itemID] = true
        H.itemSet[itemID] = 2098
        H.equipLoc[itemID] = equipLoc
    end

    local function CustomList(ns, name, slots)
        local list = ns.Lists:CreateCustom(name)
        for slot, itemID in pairs(slots) do ns.Lists:SetSlot(list.id, slot, itemID) end
        return list
    end

    -- Holy MS and Protection OS in the active group, Retribution chosen by nobody.
    local function Paladin()
        local ns = H.Boot()
        Token(TOKEN, "Paladin, Warrior")
        Token(OTHER_CLASS, "Mage")
        for _, itemID in ipairs({ HOLY_GLOVES, PROT_GLOVES, RET_GLOVES }) do SetPiece(itemID, "INVTYPE_HAND") end
        SetPiece(HOLY_HELM, "INVTYPE_HEAD")
        local holy = CustomList(ns, "Holy", { [10] = HOLY_GLOVES, [1] = HOLY_HELM })
        local prot = CustomList(ns, "Protection", { [10] = PROT_GLOVES })
        CustomList(ns, "Retribution", { [10] = RET_GLOVES })
        ns.Lists:ToggleRole("ms", holy.id)
        ns.Lists:ToggleRole("os", prot.id)
        ns.Tokens:IsForMe(TOKEN)
        return ns, holy, prot
    end

    local function AtNpc()
        H.Fire("GOSSIP_SHOW")
    end

    local function Bags(...)
        H.containers[0] = { ... }
        H.Fire("BAG_UPDATE_DELAYED")
    end

    T.case("ClassesIn reads Blizzard's Classes: line, nothing else", function()
        local ns = H.Boot()
        T.eq(ns.Tokens.ClassesIn("Classes: Paladin, Warrior"), "Paladin, Warrior", "list")
        T.eq(ns.Tokens.ClassesIn("Requires Level 60"), nil, "other line")
        T.eq(ns.Tokens.ClassesIn(nil), nil, "no text")
    end)

    T.case("NamesClass compares whole names: a Hunter is not a Demon Hunter", function()
        local ns = H.Boot()
        local NamesClass = ns.Tokens.NamesClass
        T.ok(not NamesClass("Demon Hunter, Warlock, Death Knight", "Hunter"), "Demon Hunter")
        T.ok(NamesClass("Hunter, Rogue", "Hunter"), "Hunter")
        T.ok(NamesClass("Chasseur de démons, Chasseresse", "Chasseur", "Chasseresse"), "female form")
        T.ok(not NamesClass("Chasseur de démons", "Chasseur", "Chasseresse"), "French Demon Hunter")
        T.ok(NamesClass("圣骑士，战士", "战士"), "Chinese separator")
        T.ok(NamesClass("圣骑士、战士", "圣骑士"), "Chinese enumeration comma")
    end)

    T.case("a token is epic, not equippable, and names the player's class", function()
        local ns = Paladin()
        T.ok(ns.Tokens:IsForMe(TOKEN), "Paladin token")
        T.ok(not ns.Tokens:IsForMe(OTHER_CLASS), "Mage token")
        T.ok(not ns.Tokens:IsForMe(HOLY_GLOVES), "equippable")
        Token(902, "Paladin")
        H.quality[902] = 3
        T.ok(not ns.Tokens:IsForMe(902), "rare")
        Token(903, "Paladin")
        H.cached[903] = nil
        T.ok(not ns.Tokens:IsForMe(903), "not loaded yet")
        H.cached[903] = true
        T.ok(ns.Tokens:IsForMe(903), "asked again once loaded")
        T.noErrors()
    end)

    T.case("an unlearned token alerts while a played list misses a set piece; no auto-roll", function()
        local ns = Paladin()
        local match = ns.Match:Item(TOKEN)
        T.ok(match and match.token, "token match")
        T.eq(match.role, "ms", "Holy MS misses its pieces")
        T.eq(match.slot, nil, "slot not known")
        T.eq(ns.Match.Label(match), "Tier token", "label")
        T.eq(ns.AutoRoll.Decide(match, true, true), nil, "no Need for an unlearned token")
        T.eq(ns.AutoRoll.RollRange(match), nil, "no /roll either")
        T.eq(ns.Match:Item(OTHER_CLASS), nil, "another class's token")
        T.noErrors()
    end)

    T.case("Holy and Protection pieces owned: no alert, though Retribution's are missing", function()
        local ns = Paladin()
        Bags(HOLY_GLOVES, HOLY_HELM, PROT_GLOVES)
        T.eq(ns.Match:Item(TOKEN), nil, "nothing the character plays is missing")
        Bags(HOLY_GLOVES, HOLY_HELM)
        local match = ns.Match:Item(TOKEN)
        T.eq(match and match.role, "os", "Protection OS misses its gloves")
        T.eq(ns.Match.Label(match), "OS tier token", "label")
        T.noErrors()
    end)

    T.case("the other talent group's MS counts too", function()
        local ns, holy, prot = Paladin()
        ns.Lists:ToggleRole("os", prot.id)
        Bags(HOLY_GLOVES, HOLY_HELM)
        T.eq(ns.Match:Item(TOKEN), nil, "only Holy played, all owned")
        ns.Database:Char().roles[2] = { ms = prot.id }
        local match = ns.Match:Item(TOKEN)
        T.eq(match and match.role, "ms", "Protection is the second group's MS")
        T.ok(holy ~= nil, "Holy kept")
        T.noErrors()
    end)

    T.case("a trade-in teaches the token's slot; then only that slot counts and auto-roll may Need", function()
        local ns = Paladin()
        Bags(TOKEN, HOLY_HELM)
        AtNpc()
        H.clock = H.clock + 1
        Bags(HOLY_HELM, PROT_GLOVES)
        T.eq(ns.db.tokens[TOKEN], 10, "learned: hands")
        local match = ns.Match:Item(TOKEN)
        T.eq(match.slot, 10, "names the slot")
        T.ok(match.learned, "learned")
        T.eq(ns.AutoRoll.Decide(match, true, true), ns.AutoRoll.NEED, "Need on a learned MS token")
        Bags(HOLY_GLOVES, PROT_GLOVES)
        T.eq(ns.Match:Item(TOKEN), nil, "gloves owned: the missing helm does not count")
        T.noErrors()
    end)

    T.case("a piece that arrives after the window, or a non-set item, teaches nothing", function()
        local ns = Paladin()
        AtNpc()
        Bags(TOKEN)
        H.clock = H.clock + 1
        Bags()
        H.clock = H.clock + 11
        Bags(PROT_GLOVES)
        T.eq(ns.db.tokens[TOKEN], nil, "too late")
        Bags(TOKEN)
        H.cached[700] = true
        H.equipLoc[700] = "INVTYPE_HAND"
        H.clock = H.clock + 1
        Bags(700)
        T.eq(ns.db.tokens[TOKEN], nil, "not a set piece")
        T.noErrors()
    end)

    T.case("away from an NPC, or with the bank open, a token leaving teaches nothing", function()
        local ns = Paladin()
        Bags(TOKEN)
        H.clock = H.clock + 1
        Bags(PROT_GLOVES)
        T.eq(ns.db.tokens[TOKEN], nil, "no NPC: moved or sold, not traded")
        Bags(TOKEN)
        AtNpc()
        H.Fire("BANKFRAME_OPENED")
        Bags(PROT_GLOVES)
        T.eq(ns.db.tokens[TOKEN], nil, "put in the bank")
        H.Fire("BANKFRAME_CLOSED")
        H.Fire("GOSSIP_CLOSED")
        T.noErrors()
    end)

    T.case("the bag scan never judges an item: only tokens already seen count", function()
        local ns = Paladin()
        Token(904, "Paladin")
        Bags(904)
        T.ok(not ns.Tokens:Known(904), "not judged by the scan")
        T.ok(ns.Tokens:IsForMe(904), "judged when it drops or is hovered")
        T.ok(ns.Tokens:Known(904), "then known")
        T.noErrors()
    end)

    T.case("/gbis tokens reset forgets the learned slots", function()
        local ns = Paladin()
        ns.db.tokens[TOKEN] = 10
        H.Slash("tokens reset")
        T.eq(next(ns.db.tokens), nil, "forgotten")
        T.noErrors()
    end)

    T.case("a learned token on the wishlist still names its slot and can be rolled", function()
        local ns = Paladin()
        ns.db.tokens[TOKEN] = 10
        ns.Wishlist:Add(TOKEN)
        local match = ns.Match:Item(TOKEN)
        T.ok(match and match.token, "token, not wishlist")
        T.eq(match.slot, 10, "slot")
        T.eq(ns.AutoRoll.Decide(match, true, true), ns.AutoRoll.NEED, "Need")
        T.noErrors()
    end)

    T.case("History labels a token drop as a tier token", function()
        local ns = Paladin()
        H.SetGroup(true)
        H.instance = { "Hyjal", "raid", "", 9001 }
        H.Fire("PLAYER_ENTERING_WORLD", false, false)
        H.Fire("CHAT_MSG_LOOT", "Boss receives loot: |cffa335ee|Hitem:" .. TOKEN .. "::::::::60:::::|h[Token]|h|r.")
        local sessions = ns.History:Sessions("raids")
        local drop = sessions[1] and sessions[1].drops[1]
        T.ok(drop and drop.token, "token kept")
        T.eq(drop and ns.Match.Label(drop), "Tier token", "label")
        T.noErrors()
    end)
end

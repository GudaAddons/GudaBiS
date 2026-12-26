"""Build Data/Forever/Lists.lua (the WoW: Forever TOCs' data) from the BiS lists of
wowtbc.gg's Warcraft Forever section (M12, GB-151).

Usage (WSL):
  python3 -B tools/topplayers/forever.py            # cached pages where present
  python3 -B tools/topplayers/forever.py --refresh  # fetch every page again

Each spec page (https://wowtbc.gg/warcraftforever/bis-list/<slug>/) loads its data from
/page-data/warcraftforever/bis-list/<slug>/page-data.json: under result.pageContext,
bisList.caps["20".."60"][slot] is a ranked list of item IDs, and gearData describes
each item (source_type "Quest (Horde)" / "Quest (Alliance)" marks a faction's quest).
There are no phases on Forever: the level caps 20-60 are the addon's phases, and the
addon picks the one that fits the character's level (author, 2026-11-11).

Since the raids opened (2026-12-09) a page also has level-60 sets: bisList["t1"],
["pre-raid"] and ["pre-raid-realistic"], each with gear[slot] = ranked [{id, ...}]
(slots "finger 1", "weapon", "off hand" ...), enchants[slot] = {id} (spell IDs, the
same as enchantsData's id), and t1 sometimes a legendary = {id}. They become more
lists in the level-60 bracket, Pre-Raid first, which the addon opens by default (GB-164).

Rules (author, 2026-11-11):
- the site's order is the rank: #1 is the slot's item, every other item an alternative
- leveling lists' rings and trinkets: #1 and #2 fill the pair, both slots share the
  rest; the sets rank each slot of a pair apart, so each keeps its own alternatives,
  without the item picked for the other slot
- no off hand when the main hand's #1 is two-handed (GB-155)
- the level-60 sets carry their enchants; no gems or source text (GB-164)
- a set's legendary is its slot's first alternative, never #1 (GB-164)
- not read (GB-164): delta, pinned, realisticPinned, simmed, offHandOptions (other off
  hands to pair with the weapon), note.swaps (situational swaps)
- a spec and level cap with any one-faction item becomes one list per faction, each
  without the other faction's items (the addon offers a list only to its faction)

Level-19 twink sets (GB-170) come from Mocha's guide on the XPOff forum (twink.py reads
it): every set of a class (Resto, FC ...) becomes a list in the level-20 bracket for
each spec of that class, "Twink 19 · <set>", with its enchants, credited to the guide's
writer (author). twinkLevel = 19 tells the addon to offer them first at that level and
after the bracket's own list below it (twinks cannot turn XP off on Forever, so the
level is the sign). A set with one faction's option becomes a list per faction.

Pages are fetched one at a time, PAUSE seconds apart, and cached under DATA_DIR. The
output is sorted, so an unchanged result gives no diff. Never edit it by hand (RULES.md
Rule 7): change the tool and rerun it.
"""

import argparse
import datetime
import json
import os
import re
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import build  # noqa: E402
import twink  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
DATA_DIR = "/mnt/g/addon-data/GudaBis"
URL = "https://wowtbc.gg/page-data/warcraftforever/bis-list/{slug}/page-data.json"
PAGE = "https://wowtbc.gg/warcraftforever/bis-list/{slug}/"
USER_AGENT = "GudaBiS-data-tool/1.0"
PAUSE = 2.0
SOURCE = "wowtbc.gg (Warcraft Forever BiS lists)"

# The level caps the site lists, as the addon's phases; the newest is the fallback.
PHASES = [20, 30, 40, 50, 60]
DEFAULT_PHASE = 60

# Site slug -> spec key (Era's keys) and talent tab. Two specs on one tab (Shockadin after
# Holy, Feral DPS and Feral Tank on the second druid tab) are told apart by the Spec
# dropdown's names (GB-165), so every list is named after its set alone: "BiS" while
# levelling, "Pre-Raid" / "Pre-Raid (realistic)" / "Tier 1" at 60.
SPECS = {
    "balance-druid": ("DRUID_BALANCE", 1),
    "feral-dps-druid": ("DRUID_FERAL", 2),
    "feral-tank-druid": ("DRUID_FERAL_TANK", 2),
    "restoration-druid": ("DRUID_RESTORATION", 3),
    "beast-mastery-hunter": ("HUNTER_BEASTMASTERY", 1),
    "marksmanship-hunter": ("HUNTER_MARKSMANSHIP", 2),
    "survival-hunter": ("HUNTER_SURVIVAL", 3),
    "survival-melee-hunter": ("HUNTER_SURVIVAL_MELEE", 3),
    "arcane-mage": ("MAGE_ARCANE", 1),
    "fire-mage": ("MAGE_FIRE", 2),
    "frost-mage": ("MAGE_FROST", 3),
    "holy-paladin": ("PALADIN_HOLY", 1),
    "shockadin-paladin": ("PALADIN_SHOCKADIN", 1),
    "protection-paladin": ("PALADIN_PROTECTION", 2),
    "retribution-paladin": ("PALADIN_RETRIBUTION", 3),
    "discipline-priest": ("PRIEST_DISCIPLINE", 1),
    "holy-priest": ("PRIEST_HOLY", 2),
    "shadow-priest": ("PRIEST_SHADOW", 3),
    "assassination-rogue": ("ROGUE_ASSASSINATION", 1),
    "combat-rogue": ("ROGUE_COMBAT", 2),
    "subtlety-rogue": ("ROGUE_SUBTLETY", 3),
    "elemental-shaman": ("SHAMAN_ELEMENTAL", 1),
    "enhancement-shaman": ("SHAMAN_ENHANCEMENT", 2),
    "restoration-shaman": ("SHAMAN_RESTORATION", 3),
    "affliction-warlock": ("WARLOCK_AFFLICTION", 1),
    "demonology-warlock": ("WARLOCK_DEMONOLOGY", 2),
    "destruction-warlock": ("WARLOCK_DESTRUCTION", 3),
    "arms-warrior": ("WARRIOR_ARMS", 1),
    "fury-warrior": ("WARRIOR_FURY", 2),
    "protection-warrior": ("WARRIOR_PROTECTION", 3),
}

ARMOR_SLOTS = {
    "head": 1, "neck": 2, "shoulder": 3, "back": 15, "chest": 5, "wrist": 9, "hands": 10,
    "waist": 6, "legs": 7, "feet": 8,
}

# A leveling list's slot -> INVSLOT numbers; a pair gets #1 and #2.
SLOTS = {
    **{name: (slot,) for name, slot in ARMOR_SLOTS.items()},
    "finger": (11, 12), "trinket": (13, 14),
    "main-hand": (16,), "off-hand": (17,), "ranged": (18,),
}

# A level-60 set's slot -> INVSLOT; the pairs are ranked one slot at a time.
SET_SLOTS = {
    **ARMOR_SLOTS, "finger 1": 11, "finger 2": 12, "trinket 1": 13, "trinket 2": 14,
    "weapon": 16, "off hand": 17, "ranged": 18,
}
PAIRS = ((11, 12), (13, 14))

# gearData's slot -> INVSLOT, to place a legendary (every value the pages use).
GEAR_SLOTS = {
    **ARMOR_SLOTS, "finger": 11, "trinket": 13, "two-hand": 16, "one-hand": 16, "main hand": 16,
    "off hand": 17, "held in off-hand": 17, "ranged": 18, "relic": 18, "thrown": 18,
}

# The level-60 sets (GB-164): site key, list name, ID tag, and order in the bracket.
# Data sorts a spec's lists by order, and the first is the default: Pre-Raid (author,
# 2026-12-25). The leveling list has no order and comes last.
GEAR_SETS = (
    ("pre-raid", "Pre-Raid", "preraid", 1),
    ("pre-raid-realistic", "Pre-Raid (realistic)", "realistic", 2),
    ("t1", "Tier 1", "tier1", 3),
)
GEAR_SET_PHASE = 60

FACTIONS = ("Alliance", "Horde")

# The talent tabs' English names, per class: shown before the list name only when the
# client gives no tree name of its own (Forever before its talent API is known).
TREE_NAMES = {
    "DRUID": ("Balance", "Feral Combat", "Restoration"),
    "HUNTER": ("Beast Mastery", "Marksmanship", "Survival"),
    "MAGE": ("Arcane", "Fire", "Frost"),
    "PALADIN": ("Holy", "Protection", "Retribution"),
    "PRIEST": ("Discipline", "Holy", "Shadow"),
    "ROGUE": ("Assassination", "Combat", "Subtlety"),
    "SHAMAN": ("Elemental", "Enhancement", "Restoration"),
    "WARLOCK": ("Affliction", "Demonology", "Destruction"),
    "WARRIOR": ("Arms", "Fury", "Protection"),
}

FIELD_ORDER = ["id", "spec", "class", "tree", "treeName", "phase", "set", "order", "twinkLevel",
               "faction", "author", "url", "updated", "items", "enchants", "alts"]

# The bracket a twink level's lists go in: the lowest level cap at or above it.
TWINK_PHASE = min(phase for phase in PHASES if phase >= twink.LEVEL)


class SourceError(Exception):
    pass


# The site marks only quest rewards with a faction ("Quest (Horde)"). PvP rank gear and
# battleground reputation gear are one faction's too but carry no mark, and the site's
# single list per spec mixes both (author, 2026-11-11: a Horde paladin was offered
# Field Marshal's plate). Their faction comes from these rules instead.
#
# Rank titles, longest first so "Field Marshal's" is not read as "Marshal's". They are
# read only on the PvP vendors' new items: names starting "Premier ", or new IDs
# (>= NEW_ITEM_IDS) with no source. Older items share some titles ("General's
# Ceremonial Plate" drops in Blackrock Depths, "Champion's Legplates" is crafted).
RANKS = {
    "Alliance": ("Knight-Lieutenant's", "Knight-Captain's", "Knight-Champion's",
                 "Lieutenant Commander's", "Field Marshal's", "Grand Marshal's", "Marshal's",
                 "Commander's", "Corporal's", "Private's", "Sergeant's Cape"),
    "Horde": ("Senior Sergeant's", "First Sergeant's", "Stone Guard's", "Blood Guard's",
              "Legionnaire's", "Centurion's", "Champion's", "Lieutenant General's", "General's",
              "High Warlord's", "Warlord's", "Sergeant's Cloak"),
}
NEW_ITEM_IDS = 200000
# Battleground vendors and reputations, read from the item's source text.
SOURCES = {
    "Alliance": ("League of Arathor", "Stormpike", "Silverwing", "Illiyana Moonblaze",
                 "Thanthaldis Snowgleam"),
    "Horde": ("Defilers", "Frostwolf", "Warsong Outriders", "Kelm Hargunth", "Grunnda Wolfheart"),
}
# A PvP set's name tells its faction even where the piece's own title does not.
SET_PREFIXES = {
    "Alliance": ("Field Marshal's", "Marshal's", "Lieutenant Commander's", "Knight-"),
    "Horde": ("Warlord's", "General's", "Champion's", "Legionnaire's", "Centurion's"),
}


def pvp_faction(item):
    """"Alliance" / "Horde" for one faction's PvP or battleground item, else None."""
    name = item.get("name") or ""
    source = item.get("source") or ""
    premier = name.startswith("Premier ")
    title = name[len("Premier "):] if premier else name
    if premier or (item.get("id", 0) >= NEW_ITEM_IDS and not source):
        for faction in FACTIONS:
            if any(title.startswith(rank) for rank in RANKS[faction]):
                return faction
    for faction in FACTIONS:
        if any(word in source for word in SOURCES[faction]):
            return faction
    set_name = item.get("set") or ""
    for faction in FACTIONS:
        if any(set_name.startswith(prefix) for prefix in SET_PREFIXES[faction]):
            return faction
    return None


def item_factions(gear):
    """item ID -> "Alliance" / "Horde" for the items only one faction can get."""
    out = {}
    for item in gear:
        kind = item.get("source_type") or ""
        for faction in FACTIONS:
            if f"({faction})" in kind:
                out[item["id"]] = faction
        if item["id"] not in out:
            faction = pvp_faction(item)
            if faction:
                out[item["id"]] = faction
    return out


def unique(ids):
    seen, out = set(), []
    for item in ids:
        if isinstance(item, int) and item not in seen:
            seen.add(item)
            out.append(item)
    return out


def two_handers(gear):
    """IDs of the items gearData marks as two-handed."""
    return {item["id"] for item in gear if item.get("slot") == "two-hand"}


def slots_for(cap, keep, two_handed=frozenset()):
    """items and alts by INVSLOT from one level cap's ranked lists; keep(id) filters.

    Some pages (Beast Mastery) rank two-handers apart from the one-handers: they go into
    the main hand after the one-handers (or are the main hand when none is listed).
    The site ranks main and off hand apart and mixes staves into the main hand, so its
    two #1s can be a staff and an orb, which no one can hold together: when the main
    hand's #1 is two-handed, the list has no off hand (GB-155).
    A pair's shared alternatives are written once, on its first slot; the data's
    pairsShareAlts tells the addon to give the second slot the same table.
    """
    items, alts = {}, {}
    cap = dict(cap)
    two_hand = cap.pop("two-hand", None) or []
    cap["main-hand"] = list(cap.get("main-hand") or []) + list(two_hand)
    for site_slot, ranked in cap.items():
        slots = SLOTS.get(site_slot)
        if slots is None:
            raise SourceError(f"unknown slot {site_slot!r}")
        ranked = [i for i in unique(ranked) if keep(i)]
        if not ranked:
            continue
        lead = ranked[:len(slots)]
        rest = ranked[len(slots):]
        for slot, item in zip(slots, lead):
            items[slot] = item
        if rest:
            alts[slots[0]] = list(rest)
    if items.get(16) in two_handed:
        items.pop(17, None)
        alts.pop(17, None)
    return items, alts


def make_keep(factions, faction):
    """keep(id): whether a list for faction (None: both) may hold the item."""
    def keep(item):
        owner = factions.get(item)
        return isinstance(item, int) and (faction is None or owner is None or owner == faction)
    return keep


def faction_lists(ids, factions, build):
    """build(faction, keep) once per faction when ids hold a one-faction item, else once
    for both factions; the entries it makes, empty ones left out."""
    split = any(i in factions for i in ids)
    made = (build(faction, make_keep(factions, faction)) for faction in (FACTIONS if split else (None,)))
    return [entry for entry in made if entry]


def list_entry(slug, phase, tag, faction, updated, **fields):
    """One list's fields; its ID is SPEC:phase[:tag][:faction]."""
    key, tree = SPECS[slug]
    cls = key.split("_")[0]
    parts = [key, str(phase)] + ([tag] if tag else []) + ([faction] if faction else [])
    return {"id": ":".join(parts), "spec": key, "class": cls, "tree": tree,
            "treeName": TREE_NAMES[cls][tree - 1], "phase": phase, "faction": faction,
            "url": PAGE.format(slug=slug), "updated": updated, **fields}


def set_ids(gear_set):
    """Every item ID a level-60 set names, its legendary included."""
    ids = {entry.get("id") for ranked in (gear_set.get("gear") or {}).values() for entry in ranked}
    legendary = (gear_set.get("legendary") or {}).get("id")
    if legendary:
        ids.add(legendary)
    return ids


def place_legendary(items, alts, legendary, slot, report):
    """Put the legendary first among its slot's alternatives, never #1: when the site ranks
    it #1, its next item takes the slot. Reported when the list cannot take it."""
    ranked = [i for i in [items.get(slot)] + alts.get(slot, []) if i and i != legendary]
    if slot not in items or not ranked:
        report.append(f"legendary {legendary} left out: no other item in its slot ({slot})")
        return
    items[slot] = ranked[0]
    alts[slot] = [legendary] + ranked[1:]


def set_slots(gear_set, keep, two_handed, legendary_slot, known_enchants, report):
    """items, alts and enchants by INVSLOT from one level-60 set; keep(id) filters.

    Each slot's first kept item is its pick and the rest its alternatives, the legendary
    first among them (place_legendary). A ring's or trinket's alternatives leave out the
    item picked for the other slot of the pair. The second slot's alternatives are left
    out when they equal the first's (Data's pairsShareAlts gives it the first slot's
    table), and written as an empty table when only the first slot has any, so Data
    does not give it the first slot's. The off hand and its enchant go when the main
    hand is two-handed (GB-155). Enchants the list cannot carry are reported.
    """
    items, alts = {}, {}
    for site_slot, ranked in (gear_set.get("gear") or {}).items():
        slot = SET_SLOTS.get(site_slot)
        if slot is None:
            raise SourceError(f"unknown set slot {site_slot!r}")
        ids = [i for i in unique([entry.get("id") for entry in ranked]) if keep(i)]
        if ids:
            items[slot] = ids[0]
            alts[slot] = ids[1:]
    legendary = (gear_set.get("legendary") or {}).get("id")
    if legendary and keep(legendary):
        place_legendary(items, alts, legendary, legendary_slot(legendary), report)
    for first, second in PAIRS:
        for slot, other in ((first, second), (second, first)):
            if slot in alts and other in items:
                alts[slot] = [i for i in alts[slot] if i != items[other]]
        if alts.get(second) == alts.get(first) or not (alts.get(first) or alts.get(second)):
            alts.pop(second, None)
    dropped = set()
    if items.get(16) in two_handed and 17 in items:
        del items[17]
        alts.pop(17, None)
        dropped.add(17)
    alts = {slot: ids for slot, ids in alts.items() if ids or (slot in (12, 14) and alts.get(slot - 1))}
    enchants = {}
    for site_slot, enchant in (gear_set.get("enchants") or {}).items():
        slot = SET_SLOTS.get(site_slot)
        spell = (enchant or {}).get("id")
        name = (enchant or {}).get("name")
        if slot in dropped:
            continue
        if slot not in items:
            report.append(f"enchant {spell} ({name}) left out: no item in {site_slot}")
        elif not isinstance(spell, int) or (known_enchants and spell not in known_enchants):
            report.append(f"enchant {spell} ({name}) left out: not in enchantsData")
        else:
            enchants[slot] = spell
    return items, alts, enchants


def lists_for(slug, context, updated, report=None):
    """The lists of one spec page's pageContext; report collects what was left out."""
    report = [] if report is None else report
    key = SPECS[slug][0]
    bis = context.get("bisList") or {}
    caps = bis.get("caps") or {}
    expected_class = key.split("_")[0].lower()
    if (bis.get("class") or "").lower() != expected_class:
        raise SourceError(f"{slug}: page is for class {bis.get('class')!r}")
    gear_data = context.get("gearData") or []
    factions = item_factions(gear_data)
    two_handed = two_handers(gear_data)
    out = []
    for phase in PHASES:
        cap = caps.get(str(phase))
        if not cap:
            continue

        def leveling(faction, keep, cap=cap, phase=phase):
            items, alts = slots_for(cap, keep, two_handed)
            return items and list_entry(slug, phase, None, faction, updated,
                                        set="BiS", items=items, alts=alts)
        out += faction_lists({i for ranked in cap.values() for i in ranked}, factions, leveling)

    gear = {item["id"]: item for item in gear_data if "id" in item}
    known_enchants = {item.get("id") for item in context.get("enchantsData") or []}

    def legendary_slot(item_id):
        return GEAR_SLOTS.get((gear.get(item_id) or {}).get("slot"))

    for site_key, title, tag, order in GEAR_SETS:
        gear_set = bis.get(site_key)
        if not gear_set:
            continue
        notes = []

        def level_60(faction, keep, gear_set=gear_set, name=title, tag=tag, order=order, notes=notes):
            items, alts, enchants = set_slots(gear_set, keep, two_handed, legendary_slot,
                                              known_enchants, notes)
            return items and list_entry(slug, GEAR_SET_PHASE, tag, faction, updated, set=name,
                                        order=order, items=items, alts=alts, enchants=enchants)
        out += faction_lists(set_ids(gear_set), factions, level_60)
        report += sorted({f"{slug} {site_key}: {note}" for note in notes})
    return out


def tag_of(name):
    return "twink-" + "-".join(re.findall(r"[a-z0-9]+", name.lower()))


def twink_set_lists(cls, gear_set, order, updated):
    """A twink set's lists for every spec of the class: #1 of a slot is the guide's first
    option the faction can take, the rest its alternatives."""
    options = [o for found in gear_set["slots"].values() for o in found]
    factions = [None] if all(f is None for _, f in options) else list(FACTIONS)
    out = []
    for faction in factions:
        items, alts = {}, {}
        for slot, found in gear_set["slots"].items():
            ids = unique([i for i, f in found if faction is None or f in (None, faction)])
            if ids:
                items[slot] = ids[0]
                if ids[1:]:
                    alts[slot] = ids[1:]
        for first, second in PAIRS:
            if alts.get(first) and not alts.get(second):
                alts[second] = []
        enchants = {slot: spell for slot, spell in gear_set["enchants"].items() if slot in items}
        for slug, (key, _) in sorted(SPECS.items()):
            if key.split("_")[0] != cls:
                continue
            out.append(list_entry(slug, TWINK_PHASE, tag_of(gear_set["name"]), faction, updated,
                                  set=f"Twink {twink.LEVEL} · {gear_set['name']}", order=order,
                                  twinkLevel=twink.LEVEL, author=twink.AUTHOR, url=twink.URL,
                                  items=items, alts=alts, enchants=enchants))
    return out


def twink_lists(sets, updated):
    """Every class's twink lists from twink.parse's sets; a class without sets stops the build."""
    out = []
    for cls in sorted(TREE_NAMES):
        found = sets.get(cls)
        if not found:
            raise SourceError(f"twink guide: no sets for {cls}")
        for order, gear_set in enumerate(found, 1):
            out += twink_set_lists(cls, gear_set, order, updated)
    return out


def render(lists, updated):
    labels = ", ".join(str(p) for p in PHASES)
    out = [
        "-- Generated by tools/topplayers/forever.py from wowtbc.gg's Warcraft Forever BiS",
        f"-- lists ({updated}). Do not edit by hand: change the tool and rerun it (RULES.md Rule 7).",
        f"-- Phases are level caps ({labels}); the addon picks the one that fits the character's",
        "-- level. Slots are INVSLOT numbers; alts are the site's other items for the slot, in",
        "-- its order. A ring or trinket pair's second slot without alts shares the first slot's",
        "-- (pairsShareAlts). A list with a faction leaves out the other faction's quest rewards",
        "-- and PvP gear. A list whose main-hand #1 is two-handed has no off hand.",
        f"-- Level {GEAR_SET_PHASE} also has the site's Pre-Raid, Pre-Raid (realistic) and Tier 1 sets, in",
        "-- that order (order), with enchants (spell IDs) and a legendary as its slot's first",
        "-- alternative; the first is the addon's default at that level.",
        f"-- Level {TWINK_PHASE} also has the level-{twink.LEVEL} twink sets of Mocha's XPOff guide (twinkLevel),",
        "-- each for every spec of its class, with enchants; offered first at that level.",
        "",
        "local addonName, ns = ...",
        "",
        "ns.Data:Register({",
        '    flavor = "Forever",',
        f"    defaultPhase = {DEFAULT_PHASE},",
        '    phaseKind = "level",',
        '    pairsShareAlts = true,',
        f'    source = "{SOURCE}",',
        "    lists = {",
    ]
    for entry in sorted(lists, key=lambda e: e["id"]):
        out.append("        {")
        for field in FIELD_ORDER:
            value = entry.get(field)
            if value is None or value == {}:
                continue
            out.append(f"            {field} = {build.lua_value(value, 3)},")
        out.append("        },")
    out += ["    },", "})", ""]
    return "\n".join(out)


def fetch(slug, cache_dir, refresh):
    """One page's pageContext, from the cache unless refresh; True when fetched."""
    path = os.path.join(cache_dir, f"{slug}.json")
    if not refresh and os.path.exists(path):
        with open(path, encoding="utf-8") as handle:
            return json.load(handle), False
    request = urllib.request.Request(URL.format(slug=slug), headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=30) as response:
        page = json.load(response)
    context = page["result"]["pageContext"]
    os.makedirs(cache_dir, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(context, handle)
    return context, True


def fetch_twink(cache_dir, refresh):
    """The twink guide's page, from the cache unless refresh; True when fetched."""
    path = os.path.join(cache_dir, f"twink-{twink.LEVEL}.html")
    if not refresh and os.path.exists(path):
        with open(path, encoding="utf-8") as handle:
            return handle.read(), False
    request = urllib.request.Request(twink.URL, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=30) as response:
        page = response.read().decode("utf-8")
    os.makedirs(cache_dir, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(page)
    return page, True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", default=os.path.join(DATA_DIR, "Forever", "cache"))
    parser.add_argument("--refresh", action="store_true", help="fetch every page again")
    args = parser.parse_args()
    updated = datetime.date.today().isoformat()
    lists, fetched, tagged, left_out = [], 0, {}, []
    for slug in sorted(SPECS):
        try:
            context, was_fetched = fetch(slug, args.cache, args.refresh)
        except Exception as error:  # noqa: BLE001 - report the page and stop
            sys.exit(f"error: {slug}: {error}")
        if was_fetched:
            fetched += 1
            time.sleep(PAUSE)
        try:
            made = lists_for(slug, context, updated, left_out)
        except SourceError as error:
            sys.exit(f"error: {error}")
        phases = sorted({entry["phase"] for entry in made})
        print(f"ok {slug}: {len(made)} list(s), levels {phases}", file=sys.stderr)
        lists += made
        gear = context.get("gearData") or []
        names = {item["id"]: item.get("name") for item in gear}
        for item_id, faction in item_factions(gear).items():
            tagged[item_id] = (faction, names.get(item_id))
    try:
        page, was_fetched = fetch_twink(args.cache, args.refresh)
        made = twink_lists(twink.parse(page), updated)
    except Exception as error:  # noqa: BLE001 - report the guide and stop
        sys.exit(f"error: twink guide: {error}")
    fetched += was_fetched
    print(f"ok twink guide: {len(made)} list(s)", file=sys.stderr)
    lists += made
    report = os.path.join(args.cache, "..", "factions.txt")
    with open(report, "w", encoding="utf-8") as handle:
        for item_id, (faction, name) in sorted(tagged.items(), key=lambda e: (e[1][0], e[1][1] or "")):
            handle.write(f"{faction}\t{item_id}\t{name}\n")
    counts = {f: sum(1 for v in tagged.values() if v[0] == f) for f in FACTIONS}
    print(f"one-faction items: {counts}; listed in {os.path.normpath(report)}", file=sys.stderr)
    for line in left_out:
        print(line, file=sys.stderr)
    out_dir = os.path.join(ROOT, "Data", "Forever")
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, "Lists.lua")
    with open(out_path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(render(lists, updated))
    print(f"wrote {out_path}: {len(lists)} list(s); {fetched} page(s) fetched")


if __name__ == "__main__":
    main()

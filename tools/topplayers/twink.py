"""Read Mocha's level-19 twink guide for WoW: Forever (XPOff forum, first post) into
gear sets per class (GB-170).

https://xpoff.com/threads/mochas-19-twink-forever-bis-all-classes-master-guide.103698/
Each class has a "Gear" block, then an "Enchants" block, then "Quest Gear Route":
  4. Druid
  Gear
  Resto:
  Head: [item 19972] / [item 4385] (Engineering 150)
  Neck: A: [item 279870] / H: [item 277203]
  ...
  Enchants
  Resto:
  Head: [spell 15389]+150 Health
Items and enchants are Wowhead Forever links (item=ID, spell=ID). " / " outside brackets
separates a slot's options in the guide's order; "A:" / "H:" marks an option as one
faction's. A header line ("Resto:") opens a set; a header whose lines are no slots
("Weapon choices:") makes no set. A gear header naming two sets ("Ret FC / Holy FC")
gives both the same gear when the enchants name each apart. Prose between the lines is
skipped.

  parse(html) -> {class: [{"name", "slots": {INVSLOT: [(itemID, faction|None)]},
                           "enchants": {INVSLOT: spellID}}]}
"""

import html as html_lib
import re

URL = "https://xpoff.com/threads/mochas-19-twink-forever-bis-all-classes-master-guide.103698/"
AUTHOR = "Mocha"
LEVEL = 19

CLASSES = ("Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior")

SLOTS = {
    "Head": 1, "Neck": 2, "Shoulders": 3, "Back": 15, "Chest": 5, "Wrist": 9, "Gloves": 10,
    "Belt": 6, "Legs": 7, "Feet": 8, "Ring 1": 11, "Ring 2": 12, "Trinket 1": 13,
    "Trinket 2": 14, "Main Hand": 16, "Weapon": 16, "Off Hand": 17, "Ranged": 18, "Relic": 18,
}
NOT_SLOTS = ("Ammo", "Quiver")
FACTION_MARKS = {"A": "Alliance", "H": "Horde"}

LINK = re.compile(r'<a [^>]*href="https://www\.wowhead\.com/forever/(item|spell)=(\d+)[^"]*"[^>]*>')
CLASS_LINE = re.compile(r"^\d+\.\s+(%s)$" % "|".join(CLASSES))
SLOT_LINE = re.compile(r"^([A-Z][A-Za-z0-9 ]+?):\s*(.+)$")
HEADER_LINE = re.compile(r"^([^{}:]+):$")
ITEM = re.compile(r"\{i:(\d+)\}")
SPELL = re.compile(r"\{s:(\d+)\}")


def first_post_lines(page):
    """The first post's text, one line per line, links as {i:ID} / {s:ID}."""
    start = page.find("bbWrapper")
    if start < 0:
        raise ValueError("no forum post in the page")
    body = page[page.find(">", start) + 1:]
    end = body.find("</article>")
    body = body[:end] if end >= 0 else body
    body = LINK.sub(lambda m: "{%s:%s}" % (m.group(1)[0], m.group(2)), body)
    body = re.sub(r"<br\s*/?>", "\n", body)
    body = re.sub(r"</(div|p|li|h\d)>", "\n", body)
    body = html_lib.unescape(re.sub(r"<[^>]+>", "", body))
    return [line.strip() for line in body.split("\n") if line.strip()]


def split_options(text):
    """text split on " / " outside brackets."""
    parts, depth, current, i = [], 0, "", 0
    while i < len(text):
        char = text[i]
        depth += char in "([" and 1 or 0
        depth -= char in ")]" and 1 or 0
        if depth == 0 and text.startswith(" / ", i):
            parts.append(current)
            current, i = "", i + 3
            continue
        current += char
        i += 1
    return parts + [current]


def options(text):
    """[(itemID, faction|None)] of a gear line's value, in order."""
    out = []
    for part in split_options(text):
        part = part.strip()
        faction = None
        mark = re.match(r"^([AH]):\s*", part)
        if mark:
            faction = FACTION_MARKS[mark.group(1)]
            part = part[mark.end():]
        item = ITEM.search(part)
        if item:
            out.append((int(item.group(1)), faction))
    return out


def display_name(name):
    name = re.sub(r"^Mocha's\s+", "", name)
    return re.sub(r"\s+Set$", "", name).strip()


def read_blocks(lines):
    """{class: {"gear": [(name, {slot: options})], "enchants": {name: {slot: spell}}}}."""
    classes, current, mode, name = {}, None, None, None
    for line in lines:
        found = CLASS_LINE.match(line)
        if found:
            current = classes.setdefault(found.group(1), {"gear": [], "enchants": {}})
            mode, name = None, None
            continue
        if current is None:
            continue
        if line in ("Gear", "Enchants"):
            mode, name = line.lower(), None
            continue
        if line == "Quest Gear Route":
            mode, name = None, None
            continue
        if mode is None:
            continue
        header = HEADER_LINE.match(line)
        if header:
            name = display_name(header.group(1))
            if mode == "gear":
                current["gear"].append((name, {}))
            continue
        slot_line = SLOT_LINE.match(line)
        if not (slot_line and name) or slot_line.group(1) in NOT_SLOTS:
            continue
        slot = SLOTS.get(slot_line.group(1))
        if slot is None:
            continue
        value = slot_line.group(2)
        if mode == "gear":
            found_options = options(value)
            if found_options:
                current["gear"][-1][1][slot] = found_options
        else:
            spell = SPELL.search(value)
            if spell:
                current["enchants"].setdefault(name, {})[slot] = int(spell.group(1))
    return classes


def parse(page):
    out = {}
    for cls, blocks in read_blocks(first_post_lines(page)).items():
        enchants = blocks["enchants"]
        sets = []
        for name, slots in blocks["gear"]:
            if not slots:
                continue
            names = [n.strip() for n in split_options(name)]
            if len(names) < 2 or not all(n in enchants for n in names):
                names = [name]
            for each in names:
                sets.append({"name": each, "slots": slots, "enchants": dict(enchants.get(each, {}))})
        out[cls.upper()] = sets
    return out

"""Writes Data.lua: the biomes, the areas each one covers, and the gear whose bonus depends on where you stand.

Everything comes from the game's own tables (wago.tools CSV exports of the installed build) plus the
client's hotfix cache (DBCache.bin), where every item Forever added or re-statted lives:

  * a biome is an AREA GROUP: the spell that carries a biome bonus has a row in SpellCastingRequirements
    whose RequiredAreasID names the group, and AreaGroupMember lists the group's areas;
  * an item belongs to a biome when one of its spells (ItemXItemEffect -> ItemEffect), a spell that spell
    triggers, or a spell its text names needs such a group - or when its text says "in ... areas" /
    "in Strongholds and Cities" (some bonuses are switched on by the server with no area group to read);
  * a group that is not a biome is a list of named zones ("in Elwynn Forest, Westfall, ...").

Usage:  python gen_data.py <dir with the CSVs> <dir with the .dbd layouts> <out Data.lua>
CSVs:   AreaGroupMember SpellCastingRequirements AreaTable ItemSparse ItemEffect ItemXItemEffect Spell
        SpellEffect ItemSet ItemSetSpell   (https://wago.tools/db2/<Table>/csv?build=<build>)
Layouts (WoWDBDefs): ItemSparse ItemEffect ItemXItemEffect Spell SpellEffect
The cache reader (cache_probe.py, dbd.py) is not part of this repository: point FOREVER_HOTFIX_TOOLS at
the folder that holds it.
"""
import sys, os, re, collections, datetime

HOTFIX_TOOLS = os.environ.get("FOREVER_HOTFIX_TOOLS")
if not HOTFIX_TOOLS:
    sys.exit("set FOREVER_HOTFIX_TOOLS to the folder holding cache_probe.py and dbd.py")
sys.path.insert(0, HOTFIX_TOOLS)
from cache_probe import entries  # noqa: E402
from dbd import load_layout, decode, read_csv  # noqa: E402

D, DBD, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
BUILD = sys.argv[4] if len(sys.argv) > 4 else "unknown"
HASH = {"ItemSparse": 0x919BE54E, "ItemEffect": 0x4002A5B1, "ItemXItemEffect": 0x00CB674F,
        "SpellEffect": 0xF04238A5, "Spell": 0xE111669E}

# key, the game's wording, the short word for the minimap, the area group, the words that name it in a tooltip
BIOMES = [
    ("forest", "Forest and Grassland", "Forest", 9161, ("forest", "grassland")),
    ("swamp", "Marsh and Swamp", "Swamp", 9162, ("marsh", "swamp")),
    ("wasteland", "Wasteland", "Wasteland", 9163, ("wasteland",)),
    ("desert", "Desert", "Desert", 9097, ("desert",)),
    ("snowy", "Snowy", "Snowy", 9164, ("snowy",)),
    ("mountain", "Mountainous", "Mountain", 9165, ("mountainous",)),
    ("haunted", "Haunted", "Haunted", 9202, ("haunted",)),
    ("cave", "Cavernous or Underground", "Cavern", 9324, ("cavernous", "underground")),
    ("city", "Strongholds and Cities", "City", 9326, ("stronghold",)),
    ("volcanic", "Volcanic", "Volcanic", None, ("volcanic",)),  # named on one item; no area group yet
]
GROUP_KEY = {g: k for k, _, _, g, _ in BIOMES if g}
WORD_KEY = {w: k for k, _, _, _, ws in BIOMES for w in ws}

version, cache_build, ents = entries()
ents.sort(key=lambda e: e[0])


def merged(table):
    fields = load_layout(os.path.join(DBD, table + ".dbd"))
    rows = {}
    for r in read_csv(os.path.join(D, table + ".csv")):
        d = {}
        for f in fields:
            n = f["name"]
            d[n] = [r[n + "_" + str(i)] for i in range(f["count"])] if f["array"] else r.get(n)
            if f["type"] not in ("string", "locstring"):
                conv = float if f["type"] == "float" else int
                d[n] = [conv(x) for x in d[n]] if isinstance(d[n], list) else conv(d[n])
        rows[int(r["ID"])] = d
    for push, h, rec, status, body in ents:
        if h != HASH[table]:
            continue
        if status == 1:
            try:
                d, used = decode(fields, body)
            except Exception:
                continue
            if used == len(body):
                rows[rec] = d
        elif status in (2, 3):
            rows.pop(rec, None)
    return rows


items, ixe, ieff = merged("ItemSparse"), merged("ItemXItemEffect"), merged("ItemEffect")
spell, seff = merged("Spell"), merged("SpellEffect")
areas = {int(r["ID"]): r for r in read_csv(D + "/AreaTable.csv")}
members = collections.defaultdict(list)
for r in read_csv(D + "/AreaGroupMember.csv"):
    a = int(r["AreaID"])
    if a not in members[int(r["AreaGroupID"])]:
        members[int(r["AreaGroupID"])].append(a)
req = {int(r["SpellID"]): int(r["RequiredAreasID"]) for r in read_csv(D + "/SpellCastingRequirements.csv")
       if int(r["RequiredAreasID"])}
trig = collections.defaultdict(set)
for e in seff.values():
    if e.get("EffectTriggerSpell"):
        trig[e["SpellID"]].add(e["EffectTriggerSpell"])

REF = re.compile(r"\$@?(?:spelldesc|spellaura)?(\d{3,})")
WORDS = "|".join(sorted(WORD_KEY, key=len, reverse=True))
AREAS = re.compile(r"\bin (?:an? )?((?:%s)(?:(?:,? (?:and|or) |, )(?:%s))*) areas?\b" % (WORDS, WORDS), re.I)
CITY = re.compile(r"\bstrongholds? (?:and|or) cit(?:y|ies)\b", re.I)


def text(s):
    r = spell.get(s)
    return ((r.get("Description_lang") or "") + " " + (r.get("AuraDescription_lang") or "")) if r else ""


def reach(s, depth=0, seen=None):
    seen = seen if seen is not None else set()
    if s in seen or depth > 3:
        return set()
    seen.add(s)
    out = {req[s]} if s in req else set()
    for n in set(int(x) for x in REF.findall(text(s))) | trig.get(s, set()):
        out |= reach(n, depth + 1, seen)
    return out


def said(s):
    keys = set()
    t = text(s)
    for m in AREAS.finditer(t):
        for w in re.findall(WORDS, m.group(1), re.I):
            keys.add(WORD_KEY[w.lower()])
    if CITY.search(t):
        keys.add("city")
    return keys


def where_of(spell_ids):
    keys, zones = set(), set()
    for s in spell_ids:
        for g in reach(s):
            if g in GROUP_KEY:
                keys.add(GROUP_KEY[g])
            else:
                zones.add(g)
        keys |= said(s)
    return keys, zones


item_spells = collections.defaultdict(list)
for x in ixe.values():
    e = ieff.get(x["ItemEffectID"])
    if e and e["SpellID"]:
        item_spells[x["ItemID"]].append(e["SpellID"])

ORDER = [k for k, _, _, _, _ in BIOMES]
out_items, zone_groups = {}, set()
for iid, sp in item_spells.items():
    it = items.get(iid)
    if not it or not it.get("InventoryType"):
        continue  # gear only: what is worn
    keys, zones = where_of(sp)
    if keys or zones:
        out_items[iid] = (it.get("Display_lang") or "?", sorted(keys, key=ORDER.index), sorted(zones))
        zone_groups |= zones

out_sets = []
setrows = {int(r["ID"]): r for r in read_csv(D + "/ItemSet.csv")}
for r in read_csv(D + "/ItemSetSpell.csv"):
    keys, zones = where_of([int(r["SpellID"])])
    sr = setrows.get(int(r["ItemSetID"]))
    if (keys or zones) and sr:
        ids = [int(v) for k, v in sr.items() if k.startswith("ItemID_") and int(v)]
        out_sets.append((sr["Name_lang"], int(r["Threshold"]), ids, sorted(keys, key=ORDER.index), sorted(zones)))
        zone_groups |= zones
out_sets.sort()


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def area_name(a):
    r = areas.get(a)
    return r["AreaName_lang"] if r else None


used_areas = set()
for k, _, _, g, _ in BIOMES:
    if g:
        used_areas |= set(members[g])
for g in zone_groups:
    used_areas |= set(members[g])

L = []
w = L.append
w("-- GENERATED by tools/gen_data.py - do not edit by hand.")
w("-- Source: the game's own tables of build %s (AreaGroupMember, SpellCastingRequirements, AreaTable," % BUILD)
w("-- ItemSparse, ItemEffect, ItemXItemEffect, Spell, SpellEffect, ItemSet, ItemSetSpell) and the client's")
w("-- hotfix cache. A biome is an area group; an area is an AreaTable id, named at run time by the client")
w("-- (C_Map.GetAreaInfo) - the English names here are the fallback and the reading aid.")
w("local _, ns = ...")
w("")
w("ns.Data = {")
w("    build = %s," % lua_str(BUILD))
w("    readOn = %s," % lua_str(datetime.date.today().isoformat()))
w("")
w("    -- the biomes, in the order they are shown: key, the game's wording, the short word, its areas")
w("    biomes = {")
for k, name, short, g, ws in BIOMES:
    w("        {")
    w("            key = %s, name = %s, short = %s, group = %s," % (lua_str(k), lua_str(name), lua_str(short), g or "false"))
    w("            words = { %s }," % ", ".join(lua_str(x) for x in ws))
    w("            areas = {")
    for a in (members[g] if g else []):
        n = area_name(a)
        w("                %d, -- %s" % (a, n or "(an area this build does not name)"))
    w("            },")
    w("        },")
w("    },")
w("")
w("    -- zone lists that are not a biome: [area group] = its areas")
w("    zones = {")
for g in sorted(zone_groups):
    w("        [%d] = { %s }, -- %s" % (g, ", ".join(str(a) for a in members[g]), "; ".join(area_name(a) or "?" for a in members[g])))
w("    },")
w("")
w("    -- an area that lies inside another: [area] = the zone it is part of")
w("    parents = {")
for a in sorted(used_areas):
    r = areas.get(a)
    if r and int(r["ParentAreaID"]):
        w("        [%d] = %d, -- %s, in %s" % (a, int(r["ParentAreaID"]), r["AreaName_lang"], area_name(int(r["ParentAreaID"])) or "?"))
w("    },")
w("")
w("    -- an area with a map of its own (a dungeon, a raid, a battleground): [area] = the instance map id")
w("    maps = {")
for a in sorted(used_areas):
    r = areas.get(a)
    if r and int(r["ContinentID"]) not in (0, 1) and not int(r["ParentAreaID"]):
        w("        [%d] = %d, -- %s" % (a, int(r["ContinentID"]), r["AreaName_lang"]))
w("    },")
w("")
w("    -- English names, used when the client names no such area")
w("    names = {")
named = set(used_areas)
for a in list(used_areas):
    r = areas.get(a)
    if r and int(r["ParentAreaID"]):
        named.add(int(r["ParentAreaID"]))
for a in sorted(named):
    n = area_name(a)
    if n:
        w("        [%d] = %s," % (a, lua_str(n)))
w("    },")
w("")
w("    -- gear: [item] = { biome keys and / or zone-list ids }")
w("    items = {")
for iid in sorted(out_items):
    name, keys, zones = out_items[iid]
    parts = [lua_str(k) for k in keys] + [str(z) for z in zones]
    w("        [%d] = { %s }, -- %s" % (iid, ", ".join(parts), name))
w("    },")
w("")
w("    -- set bonuses: the pieces, how many must be worn, and where the bonus counts")
w("    sets = {")
for name, need, ids, keys, zones in out_sets:
    parts = [lua_str(k) for k in keys] + [str(z) for z in zones]
    w("        { name = %s, need = %d, items = { %s }, where = { %s } }," % (lua_str(name), need, ", ".join(str(i) for i in ids), ", ".join(parts)))
w("    },")
w("}")
w("")
open(OUT, "w", encoding="utf-8", newline="\n").write("\n".join(L))
print("biomes %d, zone lists %d, items %d, sets %d, areas %d (cache build %s)" % (
    len(BIOMES), len(zone_groups), len(out_items), len(out_sets), len(used_areas), cache_build))

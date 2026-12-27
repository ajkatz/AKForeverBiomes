# Listing text - AKForeverBiomes

**Summary (one line):** Which biome are you standing in? Forest, Snowy, Desert, City ... shown under the minimap and on the world map, with a glowing border on the gear whose biome bonus counts right there.

**Category:** Map & Minimap (also: Bags & Inventory, Tooltip)

## Description

**Biomes** - for WoW: Forever.

Forever's gear can be stronger "in Snowy areas", "in Forest and Grassland areas", "in Strongholds and
Cities" ... and the game never tells you which of those the ground under your feet is. This addon does.

- **Under the minimap (Shift-drag to move):** the biomes of the place you stand in, always - a small banner in the manner of
  the game's own zone banners: each biome's name in its own colour, gold diamonds between. It fades in
  afresh when you cross into other biomes. Hover it for the full names and for what you carry that counts
  there.
- **A second banner, wherever you look:** `/biome second on` adds a second copy of the banner that you
  Shift-drag anywhere - by the target frame, by your own frame, over the bars - while the first one
  stays under the minimap.
- **On the world map:** the biomes of the zone you are looking at, and the towns inside that add one
  (Winterspring: Forest and Grassland, Snowy, Mountainous / Everlook: Strongholds and Cities) - at the
  bottom of the full-screen map, just under the small map window.
- **A green border on boosted gear, and a glow that breathes over it:** in the bags, in the bank and on
  the character sheet - the gear whose bonus counts right here. Leave the biome and it goes.
- **A line on the item's tooltip:** "Biome bonus active here (Snowy)", in green, when the bonus counts
  where you stand.
- Gear tied to **named zones** (Staff of Westfall: Elwynn Forest, Westfall, Redridge Mountains, The
  Deadmines) and **set bonuses** of that kind are handled the same way.

**The biomes:** Forest and Grassland, Marsh and Swamp, Wasteland, Desert, Snowy, Mountainous, Haunted,
Cavernous or Underground, Strongholds and Cities. A zone can be several at once; a town can add one to its
zone; dungeons, raids and battlegrounds have theirs too.

It only reads the game: nothing of Blizzard's is moved, hidden or hooked, and no timer runs. The lists of
places come from the game's own tables (build 1.60.1.71309); gear newer than those is read from its own
tooltip (English wording only).

## Commands

`/biome` (or `/biomes`):

| Command | What it does |
| --- | --- |
| `/biome` | the biomes where you stand, and your gear that is boosted there |
| `/biome zones <biome>` | the places of a biome (`forest`, `swamp`, `wasteland`, `desert`, `snowy`, `mountain`, `haunted`, `cavern`, `city`, `volcanic`) |
| `/biome minimap on/off` | the banner under the minimap |
| `/biome place reset` | a moved banner back under the minimap |
| `/biome second on/off` | a second banner to Shift-drag anywhere (it starts under the target frame) |
| `/biome place reset second` | the second banner back where it started |
| `/biome grow middle/right/left` | which way the banner grows when its words get longer: from its middle out, to the right (its left edge stays put) or to the left |
| `/biome rows 1`-`9`, `/biome rows off` | the most biomes in one row, the rest on new rows underneath (`1`: a list; `off`: one row) |
| `/biome grow ... second`, `/biome rows ... second` | the same two for the second banner |
| `/biome map on/off` | the label on the world map |
| `/biome bags on/off`, `/biome bank on/off`, `/biome character on/off` | the borders in each window |
| `/biome tooltip on/off` | the line on an item's tooltip |
| `/biome motion on/off` | the moving parts: the glow on boosted gear, the banner's fade |

Settings are account-wide.

## Community

Questions, bugs, ideas: the AK Addons Discord - https://discord.gg/cFvvvHVm4J - or the comments here.

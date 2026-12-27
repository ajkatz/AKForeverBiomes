# AKForeverBiomes

*Part of a small family of addons built for the WoW: Forever game mode, with one mission: minimalistic UI
additions that bring out the utility Blizzard's UI does not give - minimal in nature, no Lua errors, always
smooth.*

Forever's gear can be stronger "in Snowy areas", "in Forest and Grassland areas", "in Strongholds and
Cities" ... and the game never tells you which of those the ground under your feet is. This addon does.

Install: [CurseForge](https://www.curseforge.com/wow/addons/akforeverbiomes), [Wago](https://addons.wago.io/addons/akforeverbiomes),
or the zip from the [GitHub release](https://github.com/ajkatz/AKForeverBiomes/releases) into `Interface\AddOns\AKForeverBiomes`.

## What it does

- **Under the minimap:** the biomes of the place you stand in, always - a small banner in the manner of
  the game's own zone banners: each biome's name in its own colour, gold diamonds between, on a faint
  plate that fades out to the sides. It fades in afresh when you cross into other biomes. Hover it for
  the full names and for what you carry that counts there. Hold Shift and drag it to put it somewhere
  else.
- **A second banner, wherever you look:** `/biome second on` adds a second copy of the banner that you
  Shift-drag anywhere - by the target frame, by your own frame, over the bars - while the first one
  stays under the minimap. It starts just under the target frame and keeps its own place.
- **On the world map:** the biomes of the zone you are looking at, and the towns inside that add one
  (`Winterspring: Forest and Grassland, Snowy, Mountainous` / `Everlook: Strongholds and Cities`) - at
  the bottom of the full-screen map, just under the small map window.
- **A green border on boosted gear, and a glow that breathes over it:** in the bags, in the bank and on
  the character sheet - the gear whose bonus counts *right here*. The border stays steady while green
  light swells and ebbs over the slot: a halo round it, a glow inside it, a wash over the icon. Leave the
  biome and all of it goes.
- **A line on the item's tooltip:** `Biome bonus active here (Snowy)`, in green, when the bonus counts
  where you stand. Gear whose bonus does not count here gets no line.
- Gear tied to **named zones** (Staff of Westfall: Elwynn Forest, Westfall, Redridge Mountains, The
  Deadmines) and **set bonuses** of that kind (they count once enough pieces are worn) are handled the
  same way.

## The biomes

Forest and Grassland, Marsh and Swamp, Wasteland, Desert, Snowy, Mountainous, Haunted, Cavernous or
Underground, Strongholds and Cities - and Volcanic, which one item names and no place has yet. A zone can
be several at once (Winterspring is Forest and Grassland, Snowy and Mountainous); a town can add one to its
zone (Everlook is a City). `/biome zones snowy` lists the places of a biome.

## Commands

| Command | |
| --- | --- |
| `/biome` | the biomes where you stand, and your gear that is boosted there |
| `/biome zones <biome>` | the places of a biome (`forest`, `swamp`, `wasteland`, `desert`, `snowy`, `mountain`, `haunted`, `cavern`, `city`, `volcanic`) |
| `/biome minimap on\|off` | the banner under the minimap |
| `/biome place reset` | a moved banner back under the minimap |
| `/biome second on\|off` | a second banner to Shift-drag anywhere (it starts under the target frame) |
| `/biome place reset second` | the second banner back where it started |
| `/biome grow middle\|right\|left` | which way the banner grows when its words get longer: from its middle out, to the right (its left edge stays put) or to the left |
| `/biome rows 1`-`9`, `/biome rows off` | the most biomes in one row, the rest on new rows underneath (`1`: a list; `off`: one row) |
| `/biome grow ... second`, `/biome rows ... second` | the same two for the second banner |
| `/biome map on\|off` | the label on the world map |
| `/biome bags on\|off` | the borders in the bags |
| `/biome bank on\|off` | the borders in the bank |
| `/biome character on\|off` | the borders on the character sheet |
| `/biome tooltip on\|off` | the line on an item's tooltip |
| `/biome motion on\|off` | the moving parts: the glow on boosted gear, the fade of the banner (off: all still) |
| `/biome diag` | write a report into the saved file (read after `/reload`) |

`/biomes` is the same command. Settings are account-wide.

## Where the answers come from

The game has no call that names a biome, so the addon carries the game's own lists (`Data.lua`, written by
`tools/gen_data.py` from the client's tables): a biome is an *area group* - the spell behind a biome bonus
names the group of areas it needs, and the group lists its zones, towns, dungeons, raids and
battlegrounds. The place you are in is matched by the names the client itself gives those areas, so it
works in every language, by the instance's map inside a dungeon, and by the spot you stand on inside a
building.

Gear is known three ways: the items the tables tie to an area group; set bonuses of that kind; and, for
gear newer than the data, the item's own tooltip (a sentence saying "... in Snowy areas" - English wording
only).

When the game changes the lists, `Data.lua` has to be written again from the new build.

## House rules

It only reads the game. Nothing of Blizzard's is moved, hidden, resized, re-parented or scripted, and no
method of a Blizzard frame is hooked; the line, the label and the borders are frames of its own. No timer
runs: everything is redone on the game's own events (a zone change, a bag change, the bags being laid
out), and what moves - the banner's fade, the glow on gear - is an animation of the addon's own frames
(one glow animation per window, however many slots glow). Values the client keeps secret are never
looked at. No art file ships with it: the banner is drawn with plain textures, and the glow is made of
the game's own art - its bag glow and the soft frame it drew round an action button; the client is asked
whether it has each before it is drawn, and a plain green light does the work where it has neither.

## Tests

`lua tests/run.lua` from this folder (Lua 5.4; the addon's files run with the game's Lua 5.1 table
library). The mock records every change the addon tries to make to one of Blizzard's frames as a failure.

## License

MIT

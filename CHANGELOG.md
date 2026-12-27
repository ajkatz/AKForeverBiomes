# Changelog

## 0.1.2

*The second banner and the banner shapes are new in this release and not yet checked in the game.*

- A second banner: `/biome second on` shows a second copy of the banner that you Shift-drag wherever you
  like - by the target frame, by your own frame, over the bars - while the first one stays under the
  minimap. It starts just under the target frame, keeps its own place, and has its own switch
  (`/biome second off`); `/biome place reset second` puts it back where it started.
- Which way a banner grows: `/biome grow right` keeps its left edge where it is and lets longer words
  reach to the right, `/biome grow left` keeps its right edge, `/biome grow middle` is the banner as it
  was (from its middle out to both sides). Switching does not move the banner.
- Rows: `/biome rows 2` puts at most two biomes in a row and the rest on new rows underneath;
  `/biome rows 1` makes the banner a list; `/biome rows off` is one row, as before. The top row stays
  where it is - more rows reach down.
- Each banner has its own shape: add `second` for the second banner (`/biome grow right second`,
  `/biome rows 1 second`).
- For other addons: `AKForeverBiomesAPI.Area(area)` answers which biomes a raid, dungeon or zone is, by
  its id - so a gear set made for a raid can count the raid's place and not the one you stand in.

## 0.1.1

- The dark plate behind the banner's words is now a faint tint, and its gold lines are softer.
- Hold Shift and drag the banner to put it anywhere on the screen, off whatever it covered under the
  minimap; `/biome place reset` puts it back.
- The label on the world map no longer sits over the area name the game writes at the top: on the
  full-screen map it is at the bottom of the map, and on the small map window it hangs just under the
  window, clear of the game's coordinates. Its plate is a faint tint as well.
- For other addons: `AKForeverBiomesAPI`, a small read-only table that answers which biomes you stand
  in and where a piece of gear's bonus counts.

## 0.1.0

The first version.

- The biomes of the place you stand in, under the minimap; the full names and your boosted gear on hover.
- That line is a banner: coloured names, gold diamonds, a plate that fades out to the sides. It fades in
  when the biomes change.
- The biomes of the zone the world map shows, and the towns inside that add one.
- A green border on gear whose bonus counts where you stand, with green light breathing over the slot (a
  halo round it, a glow inside it, a wash over the icon): bags, bank, character sheet. `/biome motion off`
  stills every moving part.
- A green line on the item's tooltip when its bonus counts here.
- Gear tied to named zones, and set bonuses of that kind.
- `/biome`, `/biome zones <biome>`, a switch per part, `/biome diag`.
- Data read from the game's tables of build 1.60.1.71309.

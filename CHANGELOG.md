# Changelog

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

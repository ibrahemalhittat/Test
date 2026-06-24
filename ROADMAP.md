# Roadmap

## v0.5 — Playable prototype ✅ (current)

- [x] Procedural tile map (grass / dirt / stone / ore / water + trees)
- [x] Camera pan (WASD / middle-mouse) and cursor-anchored zoom
- [x] 3 starting colonists with `AStarGrid2D` pathfinding
- [x] Job system: priority queue of mine / build / haul jobs
- [x] Construction: walls + floors, paid from stockpiled resources
- [x] Stockpile zones with auto-hauling of loose resources
- [x] Resources: wood / stone / ore — mined, hauled, stored, spent
- [x] Time control: pause / 1x / 2x / 3x
- [x] Selection: click + box-select, live status panel
- [x] JSON save / load
- [x] Headless smoke test of the full gameplay loop

## v0.9 — Feature complete (planned)

Built on top of v0.5's systems. Suggested order:

1. **Needs** — hunger, rest, recreation per colonist; mood derived from needs.
   *New:* `entities/Needs.gd` (component on Colonist), needs bars in the panel.
2. **Food chain** — growing zones, plant growth ticks, harvest jobs, a cooking
   workbench that turns crops into meals colonists eat.
   *New:* `JobType.SOW/HARVEST/COOK`, `world/GrowZone.gd`, `Res.FOOD/MEAL`.
3. **Crafting & workbenches** — generic `Workbench` building with recipes
   (smelt ore → metal, cut stone, tailor). Reuses the job queue.
   *New:* `systems/Recipe.gd` (`Resource`), `entities/Workbench.gd`.
4. **Power grid** — solar panels, batteries, conduits; buildings need power.
   *New:* `systems/PowerNet.gd` (flood-fill networks), `Building.SOLAR/BATTERY/CONDUIT`.
5. **Combat & health** — health/injury model, melee + ranged weapons,
   enemy AI that paths to attack colonists.
   *New:* `entities/Health.gd`, `entities/Enemy.gd`, `JobType.HUNT/ATTACK`.
6. **Events** — a director (`systems/EventDirector.gd`) that fires raids,
   trader visits, and disasters on a timer, scaled to colony wealth.
7. **Research tree** — spend research points (from a research bench) to unlock
   buildings/recipes. *New:* `systems/ResearchTree.gd` (`Resource` graph).
8. **Mood & mental breaks** — thoughts stack into a mood value; low mood
   triggers breaks (wandering, tantrum). Builds on the Needs system.
9. **Biomes & seasons** — per-map biome affects flora/temperature; seasonal
   temperature swings affect crops and (later) colonist comfort.

### Refactors to do before v0.9 grows

- Promote balance tables in `Defs.gd` to `Resource` (`.tres`) files so designers
  can tweak without touching code.
- Swap the procedural `_draw()` tiles for a real `TileSet` + `TileMapLayer`
  once pixel-art assets exist (16px tiles already assumed throughout).
- Add an object pool for ground-item nodes if stack counts get large.

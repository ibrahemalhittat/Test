extends Node
## Defs — global constants, enums, and lookup tables.
## Autoload singleton. Pure data, no behaviour. Everything balance-related lives here.

const TILE_SIZE := 16            # pixels per tile (pixel-art grid)
const MAP_W := 80                # tiles wide
const MAP_H := 60                # tiles tall

# ---------------------------------------------------------------------------
# Terrain — the base ground layer of every tile.
# ---------------------------------------------------------------------------
enum Terrain { GRASS, DIRT, STONE, ORE, WATER }

# Terrain that blocks walking until mined/removed.
const SOLID_TERRAIN := [Terrain.STONE, Terrain.ORE]
# Terrain you can never path through.
const IMPASSABLE_TERRAIN := [Terrain.WATER]

const TERRAIN_COLOR := {
	Terrain.GRASS: Color("4a7a3a"),
	Terrain.DIRT:  Color("6b5236"),
	Terrain.STONE: Color("6e6e76"),
	Terrain.ORE:   Color("8a6f4a"),
	Terrain.WATER: Color("2f5d8a"),
}

# Flecks of accent colour drawn on each terrain for texture (RimWorld-ish noise).
const TERRAIN_ACCENT := {
	Terrain.GRASS: Color("5c9148"),
	Terrain.DIRT:  Color("7d6242"),
	Terrain.STONE: Color("83838c"),
	Terrain.ORE:   Color("c9a24a"),
	Terrain.WATER: Color("3a6f9e"),
}

# ---------------------------------------------------------------------------
# Resources — items that can be stored in stockpiles.
# ---------------------------------------------------------------------------
enum Res { WOOD, STONE, ORE }

const RES_NAME := {
	Res.WOOD:  "Wood",
	Res.STONE: "Stone",
	Res.ORE:   "Ore",
}

const RES_COLOR := {
	Res.WOOD:  Color("9c6b3f"),
	Res.STONE: Color("9a9aa2"),
	Res.ORE:   Color("d6b24e"),
}

# What a mined terrain tile drops.
const TERRAIN_DROP := {
	Terrain.STONE: { "res": Res.STONE, "amount": 2 },
	Terrain.ORE:   { "res": Res.ORE,  "amount": 2 },
}

# ---------------------------------------------------------------------------
# Buildings — things colonists construct.
# ---------------------------------------------------------------------------
enum Building { WALL, FLOOR }

const BUILDING_NAME := {
	Building.WALL:  "Wall",
	Building.FLOOR: "Floor",
}

const BUILDING_COLOR := {
	Building.WALL:  Color("8d8678"),
	Building.FLOOR: Color("a89c84"),
}

# Resource cost to build, and whether it blocks movement once built.
const BUILDING_DEF := {
	Building.WALL:  { "cost": { Res.STONE: 1 }, "blocks": true,  "work": 1.2 },
	Building.FLOOR: { "cost": { Res.WOOD: 1 },  "blocks": false, "work": 0.8 },
}

# ---------------------------------------------------------------------------
# Jobs — units of work in the global queue.
# ---------------------------------------------------------------------------
enum JobType { MINE, BUILD, HAUL }

# Higher number = picked first by idle colonists.
const JOB_PRIORITY := {
	JobType.HAUL:  1,
	JobType.BUILD: 2,
	JobType.MINE:  3,
}

# Seconds of "work" (at 1x speed) needed to finish a job.
const MINE_WORK := 1.5
const HAUL_PICKUP_WORK := 0.3

# ---------------------------------------------------------------------------
# Stockpiles
# ---------------------------------------------------------------------------
const STOCKPILE_CELL_CAP := 75          # items a single stockpile cell holds
const STOCKPILE_COLOR := Color(0.85, 0.78, 0.35, 0.18)
const STOCKPILE_BORDER := Color(0.9, 0.83, 0.4, 0.6)

# ---------------------------------------------------------------------------
# Game time
# ---------------------------------------------------------------------------
const SPEEDS := [0.0, 1.0, 2.0, 3.0]   # index 0 = paused
const COLONIST_SPEED := 48.0            # pixels / second at 1x

# Convenience: world-space centre of a tile cell.
static func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * TILE_SIZE + TILE_SIZE * 0.5, cell.y * TILE_SIZE + TILE_SIZE * 0.5)

static func world_to_cell(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE_SIZE), floori(pos.y / TILE_SIZE))

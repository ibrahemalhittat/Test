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
enum Res { WOOD, STONE, ORE, CROP, MEAL }

const RES_NAME := {
	Res.WOOD:  "Wood",
	Res.STONE: "Stone",
	Res.ORE:   "Ore",
	Res.CROP:  "Crops",
	Res.MEAL:  "Meals",
}

const RES_COLOR := {
	Res.WOOD:  Color("9c6b3f"),
	Res.STONE: Color("9a9aa2"),
	Res.ORE:   Color("d6b24e"),
	Res.CROP:  Color("7bbf4a"),
	Res.MEAL:  Color("e08a3c"),
}

# What a mined terrain tile drops.
const TERRAIN_DROP := {
	Terrain.STONE: { "res": Res.STONE, "amount": 2 },
	Terrain.ORE:   { "res": Res.ORE,  "amount": 2 },
}

# ---------------------------------------------------------------------------
# Buildings — things colonists construct.
# ---------------------------------------------------------------------------
enum Building { WALL, FLOOR, STOVE, BED }

const BUILDING_NAME := {
	Building.WALL:  "Wall",
	Building.FLOOR: "Floor",
	Building.STOVE: "Stove",
	Building.BED:   "Bed",
}

const BUILDING_COLOR := {
	Building.WALL:  Color("8d8678"),
	Building.FLOOR: Color("a89c84"),
	Building.STOVE: Color("b5483a"),
	Building.BED:   Color("5a6fae"),
}

# Resource cost to build, and whether it blocks movement once built.
const BUILDING_DEF := {
	Building.WALL:  { "cost": { Res.STONE: 1 }, "blocks": true,  "work": 1.2 },
	Building.FLOOR: { "cost": { Res.WOOD: 1 },  "blocks": false, "work": 0.8 },
	Building.STOVE: { "cost": { Res.WOOD: 8, Res.STONE: 4 }, "blocks": true,  "work": 2.5 },
	Building.BED:   { "cost": { Res.WOOD: 6 }, "blocks": false, "work": 2.0 },
}

# Buildings the player can place via the build menu (wall/floor handled separately).
const PLACEABLE_BUILDINGS := [Building.STOVE, Building.BED]

# ---------------------------------------------------------------------------
# Jobs — units of work in the global queue.
# ---------------------------------------------------------------------------
enum JobType { MINE, BUILD, HAUL, SOW, HARVEST, COOK }

# Higher number = picked first by idle colonists.
const JOB_PRIORITY := {
	JobType.HAUL:    1,
	JobType.SOW:     2,
	JobType.BUILD:   2,
	JobType.COOK:    3,
	JobType.HARVEST: 3,
	JobType.MINE:    3,
}

# Seconds of "work" (at 1x speed) needed to finish a job.
const MINE_WORK := 1.5
const HAUL_PICKUP_WORK := 0.3
const SOW_WORK := 0.8
const HARVEST_WORK := 0.6
const COOK_WORK := 2.0

# ---------------------------------------------------------------------------
# Farming
# ---------------------------------------------------------------------------
const PLANT_GROW_TIME := 30.0      # seconds (at 1x) from sown to harvestable
const CROPS_PER_HARVEST := 4
const GROWZONE_COLOR := Color(0.35, 0.6, 0.25, 0.18)
const GROWZONE_BORDER := Color(0.45, 0.75, 0.3, 0.6)

# Cooking: crops -> meals at a stove.
const CROPS_PER_MEAL := 3
const MEALS_PER_COOK := 2

# ---------------------------------------------------------------------------
# Needs & mood (0..1; 1 == fully satisfied)
# ---------------------------------------------------------------------------
enum Need { HUNGER, REST, RECREATION }

const NEED_NAME := {
	Need.HUNGER:     "Hunger",
	Need.REST:       "Rest",
	Need.RECREATION: "Recreation",
}

# Per-second decay at 1x speed. A full day is DAY_LENGTH seconds (see below).
const NEED_DECAY := {
	Need.HUNGER:     1.0 / 80.0,
	Need.REST:       1.0 / 110.0,
	Need.RECREATION: 1.0 / 140.0,
}

const HUNGER_EAT_THRESHOLD := 0.30     # below this, seek food
const REST_SLEEP_THRESHOLD := 0.30     # below this, seek sleep
const MEAL_RESTORE := 0.65             # hunger restored per meal
const REST_RESTORE_PER_SEC := 1.0 / 18.0   # sleeping refills rest in ~18s at 1x
const REC_RESTORE_PER_SEC := 1.0 / 25.0    # idle recreation slow refill

# Mood is the average of needs minus penalties. Below break threshold ->
# mental break (wander). Work speed scales with mood.
const MOOD_BREAK_THRESHOLD := 0.25
const MOOD_MIN_WORK_SPEED := 0.4       # work speed multiplier at mood 0
const MENTAL_BREAK_DURATION := 12.0    # seconds of wandering

# ---------------------------------------------------------------------------
# Health & combat
# ---------------------------------------------------------------------------
const COLONIST_MAX_HP := 100.0
const ENEMY_MAX_HP := 70.0
const COLONIST_DOWNED_HP := 15.0       # below this -> downed (can't act)

const MELEE_RANGE := 12.0              # pixels
const COLONIST_DPS := 14.0            # damage per second at 1x
const ENEMY_DPS := 10.0
const ENEMY_SPEED := 40.0             # pixels/sec at 1x
const ENEMY_COLOR := Color("c0392b")
const AGGRO_RADIUS := 140.0            # colonists engage enemies within this
const STARVE_DAMAGE_PER_SEC := 1.5     # HP lost per sec at 0 hunger
const DOWNED_HEAL_PER_SEC := 1.2       # HP regained per sec while downed & safe

# ---------------------------------------------------------------------------
# Events
# ---------------------------------------------------------------------------
const EVENT_MIN_INTERVAL := 45.0       # seconds between director rolls
const EVENT_MAX_INTERVAL := 90.0
const RAID_BASE_SIZE := 1              # raiders = base + wealth scaling
const CARGO_DROP_AMOUNT := 20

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

# A day is DAY_LENGTH real seconds at 1x, divided into 24 hours.
const DAY_LENGTH := 240.0
const HOURS_PER_DAY := 24
const NIGHT_START_HOUR := 22            # 22:00 .. 06:00 is "night"
const NIGHT_END_HOUR := 6
const DAY_TINT := Color(1, 1, 1, 0)            # no overlay in daytime
const NIGHT_TINT := Color(0.05, 0.06, 0.18, 0.45)  # dark-blue dusk overlay

# Convenience: world-space centre of a tile cell.
static func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * TILE_SIZE + TILE_SIZE * 0.5, cell.y * TILE_SIZE + TILE_SIZE * 0.5)

static func world_to_cell(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE_SIZE), floori(pos.y / TILE_SIZE))

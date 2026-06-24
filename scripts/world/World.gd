extends Node2D
class_name World
## World — owns terrain, trees, completed buildings, and the pathfinding grid.
## Draws everything procedurally (no texture assets needed).
##
## Coordinate vocabulary:
##   cell  : Vector2i tile coordinate (0..MAP_W, 0..MAP_H)
##   world : Vector2 pixel position; tile centre = Defs.cell_to_world(cell)

const W := Defs.MAP_W
const H := Defs.MAP_H

# terrain[x + y*W] -> Defs.Terrain
var _terrain: PackedInt32Array = PackedInt32Array()
# Set of cells that currently hold a tree (choppable -> wood).
var _trees: Dictionary = {}          # Vector2i -> true
# Completed buildings.
var _buildings: Dictionary = {}      # Vector2i -> Defs.Building
# Cached per-cell accent pattern for stable drawing.
var _accent_mask: PackedByteArray = PackedByteArray()

var _astar := AStarGrid2D.new()
var map_seed: int = 0

# ---------------------------------------------------------------------------
# Generation
# ---------------------------------------------------------------------------
func generate(seed_value: int = 0) -> void:
	map_seed = seed_value if seed_value != 0 else randi()
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed

	_terrain.resize(W * H)
	_accent_mask.resize(W * H)
	_trees.clear()
	_buildings.clear()

	# Two noise fields: one for rock/ore veins, one for water ponds.
	var rock := FastNoiseLite.new()
	rock.seed = map_seed
	rock.frequency = 0.06
	rock.noise_type = FastNoiseLite.TYPE_PERLIN

	var wet := FastNoiseLite.new()
	wet.seed = map_seed + 7919
	wet.frequency = 0.045

	for y in H:
		for x in W:
			var i := x + y * W
			var r := rock.get_noise_2d(x, y)        # -1..1
			var w := wet.get_noise_2d(x, y)
			var t: int
			if w > 0.55:
				t = Defs.Terrain.WATER
			elif r > 0.55:
				# Rocky region: occasional ore embedded in stone.
				t = Defs.Terrain.ORE if rng.randf() < 0.18 else Defs.Terrain.STONE
			elif r > 0.30:
				t = Defs.Terrain.DIRT
			else:
				t = Defs.Terrain.GRASS
			_terrain[i] = t
			_accent_mask[i] = _hash_accent(x, y)

			# Scatter trees on open grass only.
			if t == Defs.Terrain.GRASS and rng.randf() < 0.07:
				_trees[Vector2i(x, y)] = true

	_rebuild_astar()
	queue_redraw()

func _hash_accent(x: int, y: int) -> int:
	# Deterministic 0..3 accent index from coords + seed (stable across redraws).
	var h := (x * 73856093) ^ (y * 19349663) ^ (map_seed * 83492791)
	return absi(h) % 4

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------
func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < W and cell.y < H

func get_terrain(cell: Vector2i) -> int:
	return _terrain[cell.x + cell.y * W]

func has_tree(cell: Vector2i) -> bool:
	return _trees.has(cell)

func get_building(cell: Vector2i) -> int:
	return _buildings.get(cell, -1)

## A cell blocks pathing if water, solid rock, a tree, or a wall building sits on it.
func is_blocking(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return true
	var t := get_terrain(cell)
	if t in Defs.IMPASSABLE_TERRAIN or t in Defs.SOLID_TERRAIN:
		return true
	if _trees.has(cell):
		return true
	var b: int = _buildings.get(cell, -1)
	if b != -1 and Defs.BUILDING_DEF[b]["blocks"]:
		return true
	return false

func is_walkable(cell: Vector2i) -> bool:
	return in_bounds(cell) and not is_blocking(cell)

## Can this cell be mined/chopped? (solid rock/ore or a tree)
func is_minable(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	if _trees.has(cell):
		return true
	return get_terrain(cell) in Defs.SOLID_TERRAIN

## What a successful mine job on this cell yields. {} if nothing.
func mine_yield(cell: Vector2i) -> Dictionary:
	if _trees.has(cell):
		return { "res": Defs.Res.WOOD, "amount": 3 }
	var t := get_terrain(cell)
	return Defs.TERRAIN_DROP.get(t, {})

# ---------------------------------------------------------------------------
# Mutations (each updates astar + emits tile_changed)
# ---------------------------------------------------------------------------
func _set_terrain(cell: Vector2i, t: int) -> void:
	_terrain[cell.x + cell.y * W] = t
	_post_mutate(cell)

## Apply the result of a completed mine job. Returns the yield dict.
func apply_mine(cell: Vector2i) -> Dictionary:
	var drop := mine_yield(cell)
	if _trees.has(cell):
		_trees.erase(cell)
	elif get_terrain(cell) in Defs.SOLID_TERRAIN:
		_set_terrain(cell, Defs.Terrain.DIRT)
	_post_mutate(cell)
	return drop

func place_building(cell: Vector2i, building: int) -> void:
	_buildings[cell] = building
	_post_mutate(cell)

func remove_building(cell: Vector2i) -> void:
	_buildings.erase(cell)
	_post_mutate(cell)

func _post_mutate(cell: Vector2i) -> void:
	_astar.set_point_solid(cell, is_blocking(cell))
	EventBus.tile_changed.emit(cell)
	queue_redraw()

# ---------------------------------------------------------------------------
# Pathfinding
# ---------------------------------------------------------------------------
func _rebuild_astar() -> void:
	_astar.region = Rect2i(0, 0, W, H)
	_astar.cell_size = Vector2(Defs.TILE_SIZE, Defs.TILE_SIZE)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.update()
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			_astar.set_point_solid(c, is_blocking(c))

## Path of cell coordinates from -> to (inclusive). Empty if unreachable.
func find_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	if not in_bounds(from_cell) or not in_bounds(to_cell):
		return []
	if is_blocking(to_cell):
		return []
	var raw := _astar.get_id_path(from_cell, to_cell)
	var out: Array[Vector2i] = []
	for p in raw:
		out.append(p)
	return out

## Find a walkable cell adjacent to `target` that is reachable from `from`,
## choosing the one whose path is shortest. Used for mining/building, where the
## worker must stand next to (not on) the target. Returns the stand cell, or
## the sentinel Vector2i(-1,-1) if none reachable.
func nearest_stand_cell(from_cell: Vector2i, target: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_len := INF
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
			Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1), Vector2i(1,1)]:
		var c: Vector2i = target + d
		if not is_walkable(c):
			continue
		var path := find_path(from_cell, c)
		if path.is_empty() and c != from_cell:
			continue
		var l := float(path.size())
		if l < best_len:
			best_len = l
			best = c
	return best

# ---------------------------------------------------------------------------
# Drawing — procedural pixel-art tiles.
# ---------------------------------------------------------------------------
func _draw() -> void:
	var ts := float(Defs.TILE_SIZE)
	for y in H:
		for x in W:
			var i := x + y * W
			var t := _terrain[i]
			var rect := Rect2(x * ts, y * ts, ts, ts)
			draw_rect(rect, Defs.TERRAIN_COLOR[t], true)
			# Accent fleck for texture.
			var a: int = _accent_mask[i]
			var fleck := Rect2(
				x * ts + (a % 2) * ts * 0.5 + 2,
				y * ts + (a / 2) * ts * 0.5 + 2,
				ts * 0.25, ts * 0.25)
			draw_rect(fleck, Defs.TERRAIN_ACCENT[t], true)

	# Trees on top of terrain.
	for cell in _trees:
		var c: Vector2i = cell
		var cx := c.x * ts + ts * 0.5
		var cy := c.y * ts + ts * 0.5
		draw_rect(Rect2(cx - 1, cy + 1, 2, ts * 0.35), Color("5b3d20"), true)  # trunk
		draw_circle(Vector2(cx, cy - 1), ts * 0.38, Color("2f5e2b"))            # canopy

	# Buildings on top.
	for cell in _buildings:
		var c2: Vector2i = cell
		var b: int = _buildings[c2]
		var r := Rect2(c2.x * ts, c2.y * ts, ts, ts)
		draw_rect(r, Defs.BUILDING_COLOR[b], true)
		if b == Defs.Building.WALL:
			draw_rect(r, Color(0, 0, 0, 0.35), false, 1.0)

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------
func to_dict() -> Dictionary:
	var trees := []
	for c in _trees:
		trees.append([c.x, c.y])
	var builds := []
	for c in _buildings:
		builds.append([c.x, c.y, _buildings[c]])
	return {
		"seed": map_seed,
		"w": W, "h": H,
		"terrain": Array(_terrain),
		"trees": trees,
		"buildings": builds,
	}

func from_dict(d: Dictionary) -> void:
	map_seed = int(d.get("seed", 0))
	_terrain = PackedInt32Array(d.get("terrain", []))
	_accent_mask.resize(W * H)
	for y in H:
		for x in W:
			_accent_mask[x + y * W] = _hash_accent(x, y)
	_trees.clear()
	for t in d.get("trees", []):
		_trees[Vector2i(int(t[0]), int(t[1]))] = true
	_buildings.clear()
	for b in d.get("buildings", []):
		_buildings[Vector2i(int(b[0]), int(b[1]))] = int(b[2])
	_rebuild_astar()
	queue_redraw()

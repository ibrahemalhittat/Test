extends Node2D
class_name Farm
## Farm — grow zones the player paints. Each zone cell cycles through:
##   EMPTY  -> needs sowing (posts a SOW job)
##   GROWING-> a plant maturing over PLANT_GROW_TIME
##   GROWN  -> harvestable (posts a HARVEST job; yields crops on the ground)
## After harvest the cell returns to EMPTY and the loop repeats.
##
## Growth is ticked through GameClock so pause/fast-forward apply.

enum Plot { EMPTY, GROWING, GROWN }

# cell -> { "state": Plot, "growth": float }
var _plots: Dictionary = {}
var world: World          # injected
var _job_cooldown: float = 0.0

func _ready() -> void:
	z_index = 2

func is_grow_zone(cell: Vector2i) -> bool:
	return _plots.has(cell)

func add_cell(cell: Vector2i) -> bool:
	if _plots.has(cell):
		return false
	if world and (world.is_blocking(cell) or world.is_minable(cell)):
		return false
	if world and world.get_terrain(cell) in Defs.IMPASSABLE_TERRAIN:
		return false
	_plots[cell] = { "state": Plot.EMPTY, "growth": 0.0 }
	queue_redraw()
	return true

func remove_cell(cell: Vector2i) -> void:
	if _plots.erase(cell):
		queue_redraw()

# --- job result callbacks (called by Colonist) ---
func set_sown(cell: Vector2i) -> void:
	if _plots.has(cell):
		_plots[cell] = { "state": Plot.GROWING, "growth": 0.0 }
		queue_redraw()

func is_harvestable(cell: Vector2i) -> bool:
	return _plots.has(cell) and _plots[cell]["state"] == Plot.GROWN

func set_harvested(cell: Vector2i) -> void:
	if _plots.has(cell):
		_plots[cell] = { "state": Plot.EMPTY, "growth": 0.0 }
		queue_redraw()

# --- growth + job posting ---
func _physics_process(delta: float) -> void:
	var sd := GameClock.scaled_delta(delta)
	if sd <= 0.0:
		return
	var dirty := false
	for cell in _plots:
		var p: Dictionary = _plots[cell]
		if p["state"] == Plot.GROWING:
			p["growth"] += sd
			if p["growth"] >= Defs.PLANT_GROW_TIME:
				p["state"] = Plot.GROWN
				dirty = true
	if dirty:
		queue_redraw()

	# Throttle job (re)posting to ~3x/sec.
	_job_cooldown -= sd
	if _job_cooldown <= 0.0:
		_job_cooldown = 0.33
		_post_jobs()

func _post_jobs() -> void:
	for cell in _plots:
		if JobManager.has_designation(cell):
			continue
		var s: int = _plots[cell]["state"]
		if s == Plot.EMPTY:
			JobManager.add_farm_job(cell, Defs.JobType.SOW, world)
		elif s == Plot.GROWN:
			JobManager.add_farm_job(cell, Defs.JobType.HARVEST, world)

func _draw() -> void:
	var ts := float(Defs.TILE_SIZE)
	for cell in _plots:
		var c: Vector2i = cell
		var rect := Rect2(c.x * ts, c.y * ts, ts, ts)
		draw_rect(rect, Defs.GROWZONE_COLOR, true)
		draw_rect(rect, Defs.GROWZONE_BORDER, false, 1.0)
		var p: Dictionary = _plots[cell]
		var cx := c.x * ts + ts * 0.5
		var cy := c.y * ts + ts * 0.5
		match p["state"]:
			Plot.GROWING:
				var t: float = clampf(p["growth"] / Defs.PLANT_GROW_TIME, 0.0, 1.0)
				var rr: float = lerpf(1.0, ts * 0.32, t)
				draw_circle(Vector2(cx, cy), rr, Color(0.45, 0.7, 0.3).lerp(Color(0.5, 0.85, 0.35), t))
			Plot.GROWN:
				draw_circle(Vector2(cx, cy), ts * 0.34, Color(0.55, 0.85, 0.35))
				draw_circle(Vector2(cx, cy), ts * 0.16, Color(0.85, 0.8, 0.3))

func to_dict() -> Dictionary:
	var arr := []
	for cell in _plots:
		var c: Vector2i = cell
		arr.append([c.x, c.y, _plots[cell]["state"], _plots[cell]["growth"]])
	return { "plots": arr }

func from_dict(d: Dictionary) -> void:
	_plots.clear()
	for p in d.get("plots", []):
		_plots[Vector2i(int(p[0]), int(p[1]))] = { "state": int(p[2]), "growth": float(p[3]) }
	queue_redraw()

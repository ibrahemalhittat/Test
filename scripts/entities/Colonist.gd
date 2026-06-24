extends Node2D
class_name Colonist
## Colonist — an autonomous worker driven by a finite state machine.
##
## States:
##   IDLE      no job; periodically asks JobManager for work, wanders a little
##   GOTO      walking along an A* path toward the job's stand cell
##   WORK      standing at the target, accumulating work until the job finishes
##   HAUL_GET  walking to a loose item to pick it up
##   HAUL_PUT  carrying an item to a stockpile to drop it off
##
## All timing flows through GameClock.scaled_delta() so pause / fast-forward work.

enum State { IDLE, GOTO, WORK, HAUL_GET, HAUL_PUT }

@export var colonist_name: String = "Colonist"

var state: int = State.IDLE
var job: Job = null
var selected: bool = false

# Movement
var _path: Array[Vector2i] = []
var _path_idx: int = 0
var _move_target: Vector2 = Vector2.ZERO
var _has_move_target: bool = false

# Carry (for hauling)
var _carry_res: int = -1
var _carry_amount: int = 0

# Idle bookkeeping
var _idle_cooldown: float = 0.0
var _color: Color = Color.WHITE

# Injected dependencies
var world: World
var ground: GroundItems
var stockpiles: Stockpiles

func setup(w: World, g: GroundItems, s: Stockpiles) -> void:
	world = w
	ground = g
	stockpiles = s

func _ready() -> void:
	z_index = 10
	# Deterministic-ish colour from the name so saves look stable.
	var h: int = absi(colonist_name.hash())
	_color = Color.from_hsv((h % 360) / 360.0, 0.55, 0.95)

func cell() -> Vector2i:
	return Defs.world_to_cell(position)

# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	var sdelta := GameClock.scaled_delta(delta)
	if sdelta <= 0.0:
		return
	match state:
		State.IDLE:      _tick_idle(sdelta)
		State.GOTO:      _tick_goto(sdelta)
		State.WORK:      _tick_work(sdelta)
		State.HAUL_GET:  _tick_haul_get(sdelta)
		State.HAUL_PUT:  _tick_haul_put(sdelta)

# ---------------------------------------------------------------------------
# IDLE
# ---------------------------------------------------------------------------
func _tick_idle(sdelta: float) -> void:
	_idle_cooldown -= sdelta
	if _idle_cooldown > 0.0:
		_maybe_wander(sdelta)
		return
	_idle_cooldown = 0.4
	var j: Job = JobManager.claim_best_job(self, world)
	if j == null:
		return
	job = j
	if job.type == Defs.JobType.HAUL:
		_begin_path_to(job.source_cell)
		state = State.HAUL_GET
	else:
		_begin_path_to(job.stand_cell)
		state = State.GOTO
	_notify_if_selected()

func _maybe_wander(_sdelta: float) -> void:
	# Gentle drift so colonists don't overlap perfectly while idle.
	if _has_move_target:
		_step_toward_target(_sdelta)
		return

# ---------------------------------------------------------------------------
# GOTO (mine/build): walk to stand cell, then WORK
# ---------------------------------------------------------------------------
func _tick_goto(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return  # still walking
	# Arrived at stand cell.
	if job == null:
		_go_idle()
		return
	# Validate the target is still actionable.
	if job.type == Defs.JobType.MINE and not world.is_minable(job.cell):
		_abandon_job()
		return
	state = State.WORK

func _tick_work(sdelta: float) -> void:
	if job == null:
		_go_idle()
		return
	job.work_done += sdelta
	if job.progress() < 1.0:
		queue_redraw()
		return
	# Job finished — resolve effect by type.
	match job.type:
		Defs.JobType.MINE:  _finish_mine()
		Defs.JobType.BUILD: _finish_build()
	_notify_if_selected()

func _finish_mine() -> void:
	var drop := world.apply_mine(job.cell)
	if not drop.is_empty():
		ground.drop(job.cell, drop["res"], drop["amount"])
	JobManager.complete(job)
	job = null
	_go_idle()

func _finish_build() -> void:
	var cost: Dictionary = Defs.BUILDING_DEF[job.building]["cost"]
	if not ResourceLedger.spend(cost):
		# Can't afford yet — wait and retry; release so others can try too.
		EventBus.toast.emit("Not enough resources for %s" % Defs.BUILDING_NAME[job.building])
		JobManager.release(job)
		job = null
		_go_idle()
		return
	world.place_building(job.cell, job.building)
	JobManager.complete(job)
	job = null
	_go_idle()

# ---------------------------------------------------------------------------
# HAUL: walk to item -> pick up -> walk to stockpile -> deposit
# ---------------------------------------------------------------------------
func _tick_haul_get(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return
	if job == null:
		_go_idle()
		return
	# Pick up whatever is actually there (may have shrunk since posting).
	var got := ground.take(job.source_cell, job.carry_res, job.carry_amount)
	if got <= 0:
		_abandon_job()
		return
	_carry_res = job.carry_res
	_carry_amount = got
	_begin_path_to(job.cell)   # job.cell is the stockpile dest
	state = State.HAUL_PUT
	queue_redraw()

func _tick_haul_put(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return
	if job == null:
		_drop_carry_here()
		_go_idle()
		return
	if stockpiles.is_stockpile(job.cell):
		stockpiles.deposit(job.cell, _carry_res, _carry_amount)
	else:
		# Stockpile vanished mid-haul; set it back down (re-posts a haul).
		_drop_carry_here()
	_carry_res = -1
	_carry_amount = 0
	JobManager.complete(job)
	job = null
	queue_redraw()
	_go_idle()

func _drop_carry_here() -> void:
	if _carry_amount > 0:
		ground.drop(cell(), _carry_res, _carry_amount)
		_carry_res = -1
		_carry_amount = 0

# ---------------------------------------------------------------------------
# Movement helpers
# ---------------------------------------------------------------------------
func _begin_path_to(target_cell: Vector2i) -> void:
	_path = world.find_path(cell(), target_cell)
	_path_idx = 0
	_has_move_target = false
	# If already on the target (or adjacent path empty), nothing to walk.

## Advance along the current path. Returns true once the path is exhausted.
func _follow_path(sdelta: float) -> bool:
	if _path.is_empty():
		return true
	if not _has_move_target:
		# Lock onto the next cell centre.
		if _path_idx >= _path.size():
			_path.clear()
			return true
		_move_target = Defs.cell_to_world(_path[_path_idx])
		_has_move_target = true
	if _step_toward_target(sdelta):
		_path_idx += 1
		_has_move_target = false
		if _path_idx >= _path.size():
			_path.clear()
			return true
	return false

## Move toward _move_target. Returns true when reached.
func _step_toward_target(sdelta: float) -> bool:
	var to := _move_target - position
	var dist := to.length()
	var step := Defs.COLONIST_SPEED * sdelta
	if dist <= step or dist < 0.5:
		position = _move_target
		return true
	position += to / dist * step
	return false

func _abandon_job() -> void:
	if job != null:
		JobManager.release(job)
		job = null
	_drop_carry_here()
	_go_idle()

func _go_idle() -> void:
	state = State.IDLE
	_idle_cooldown = 0.2
	_path.clear()
	_has_move_target = false
	queue_redraw()
	_notify_if_selected()

func _notify_if_selected() -> void:
	if selected:
		EventBus.colonist_selected.emit(self)

# ---------------------------------------------------------------------------
# Status text (for the selection panel)
# ---------------------------------------------------------------------------
func status_text() -> String:
	match state:
		State.IDLE:      return "Idle"
		State.GOTO:      return job.label() if job else "Moving"
		State.WORK:      return "%s (%d%%)" % [job.label() if job else "Working", int(job.progress()*100) if job else 0]
		State.HAUL_GET:  return "Fetching %s" % (Defs.RES_NAME.get(job.carry_res,"?") if job else "?")
		State.HAUL_PUT:  return "Hauling %s" % Defs.RES_NAME.get(_carry_res, "?")
	return "—"

# ---------------------------------------------------------------------------
# Drawing — body, selection ring, carry pip, work bar
# ---------------------------------------------------------------------------
func _draw() -> void:
	var r := 5.0
	if selected:
		draw_circle(Vector2.ZERO, r + 3.0, Color(1, 1, 1, 0.9), false, 1.5)
	draw_circle(Vector2.ZERO, r, _color)
	draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.6), false, 1.0)

	# Carried resource pip.
	if _carry_amount > 0:
		draw_rect(Rect2(Vector2(-2, -r - 6), Vector2(4, 4)), Defs.RES_COLOR[_carry_res], true)

	# Work progress bar while actively working.
	if state == State.WORK and job != null:
		var w := 12.0
		draw_rect(Rect2(Vector2(-w/2, r + 3), Vector2(w, 2)), Color(0,0,0,0.6))
		draw_rect(Rect2(Vector2(-w/2, r + 3), Vector2(w * job.progress(), 2)), Color(0.4, 0.9, 0.4))

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------
func to_dict() -> Dictionary:
	return {
		"name": colonist_name,
		"x": position.x, "y": position.y,
		"carry_res": _carry_res, "carry_amount": _carry_amount,
	}

func from_dict(d: Dictionary) -> void:
	colonist_name = String(d.get("name", "Colonist"))
	position = Vector2(float(d.get("x", 0)), float(d.get("y", 0)))
	_carry_res = int(d.get("carry_res", -1))
	_carry_amount = int(d.get("carry_amount", 0))
	# Loaded colonists start idle and re-claim jobs from the restored queue.
	_go_idle()

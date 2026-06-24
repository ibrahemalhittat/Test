extends Node2D
class_name Colonist
## Colonist — an autonomous worker driven by a finite state machine.
##
## Work states (v0.5):
##   IDLE      no job; periodically asks JobManager for work
##   GOTO      walking along an A* path toward the job's stand cell
##   WORK      standing at the target, accumulating work until the job finishes
##   HAUL_GET  walking to a loose item to pick it up
##   HAUL_PUT  carrying an item to a stockpile to drop it off
##
## Survival/combat states (v0.9):
##   EAT       walking to a meal then consuming it (restores hunger)
##   SLEEP     walking to a bed/spot then sleeping (restores rest)
##   BREAK     mental break — wandering randomly for a while
##   FIGHT     engaging a nearby enemy in melee
##
## Need-driven behaviour PRE-EMPTS work: each idle re-evaluation checks combat,
## hunger, rest, and mood before claiming a job. All timing flows through
## GameClock.scaled_delta() so pause / fast-forward apply uniformly.

enum State { IDLE, GOTO, WORK, HAUL_GET, HAUL_PUT, EAT, SLEEP, BREAK, FIGHT }

@export var colonist_name: String = "Colonist"

var state: int = State.IDLE
var job: Job = null
var selected: bool = false

var needs: Needs
var health: Health

# Movement
var _path: Array[Vector2i] = []
var _path_idx: int = 0
var _move_target: Vector2 = Vector2.ZERO
var _has_move_target: bool = false

# Carry (for hauling)
var _carry_res: int = -1
var _carry_amount: int = 0

# Survival/combat bookkeeping
var _idle_cooldown: float = 0.0
var _eat_timer: float = 0.0
var _sleep_spot: Vector2i = Vector2i(-1, -1)
var _break_timer: float = 0.0
var _target_enemy: Node2D = null
var _color: Color = Color.WHITE

# Injected dependencies
var world: World
var ground: GroundItems
var stockpiles: Stockpiles
var farm: Node            # Farm system (grow zones); set by Main
var buildings_ref: Node   # BuildingRegistry (stoves/beds); set by Main

func setup(w: World, g: GroundItems, s: Stockpiles, f: Node = null, b: Node = null) -> void:
	world = w
	ground = g
	stockpiles = s
	farm = f
	buildings_ref = b

func _ready() -> void:
	z_index = 10
	add_to_group("colonists")
	if needs == null:
		needs = Needs.new()
	if health == null:
		health = Health.new(Defs.COLONIST_MAX_HP, Defs.COLONIST_DOWNED_HP)
	var h: int = absi(colonist_name.hash())
	_color = Color.from_hsv((h % 360) / 360.0, 0.55, 0.95)

func cell() -> Vector2i:
	return Defs.world_to_cell(position)

func is_incapacitated() -> bool:
	return health.dead or health.downed

# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	var sdelta := GameClock.scaled_delta(delta)
	if sdelta <= 0.0:
		return

	if health.dead:
		return

	# Needs decay continuously (even while working).
	needs.tick(sdelta)
	_apply_starvation(sdelta)

	# Downed colonists slowly recover but cannot act.
	if health.downed:
		_tick_downed(sdelta)
		return

	match state:
		State.IDLE:      _tick_idle(sdelta)
		State.GOTO:      _tick_goto(sdelta)
		State.WORK:      _tick_work(sdelta)
		State.HAUL_GET:  _tick_haul_get(sdelta)
		State.HAUL_PUT:  _tick_haul_put(sdelta)
		State.EAT:       _tick_eat(sdelta)
		State.SLEEP:     _tick_sleep(sdelta)
		State.BREAK:     _tick_break(sdelta)
		State.FIGHT:     _tick_fight(sdelta)

func _apply_starvation(sdelta: float) -> void:
	if needs.is_starving():
		health.damage(Defs.STARVE_DAMAGE_PER_SEC * sdelta)
		if health.dead:
			_die("starved")

func _tick_downed(sdelta: float) -> void:
	# Heal only if no enemy is close; otherwise lie helpless.
	if _nearest_enemy(Defs.AGGRO_RADIUS) == null:
		health.heal(Defs.DOWNED_HEAL_PER_SEC * sdelta)
		needs.restore(Defs.Need.REST, Defs.REST_RESTORE_PER_SEC * 0.5 * sdelta)
	queue_redraw()
	_notify_if_selected()

# ---------------------------------------------------------------------------
# IDLE — the decision hub. Priority: fight > eat > sleep > break > work.
# ---------------------------------------------------------------------------
func _tick_idle(sdelta: float) -> void:
	_idle_cooldown -= sdelta
	if _idle_cooldown > 0.0:
		return
	_idle_cooldown = 0.4

	# 1) Combat — engage a nearby threat.
	var enemy := _nearest_enemy(Defs.AGGRO_RADIUS)
	if enemy != null:
		_target_enemy = enemy
		state = State.FIGHT
		return

	# 2) Mental break — overrides everything except self-defence.
	if needs.mood_critical():
		_begin_break()
		return

	# 3) Hunger.
	if needs.is_hungry() and _try_begin_eat():
		return

	# 4) Rest (tired, or it's night and reasonably tired).
	if needs.is_tired() or (GameClock.is_night() and needs.get_need(Defs.Need.REST) < 0.6):
		if _try_begin_sleep():
			return

	# 5) Work.
	var j: Job = JobManager.claim_best_job(self, world)
	if j == null:
		# Idle recreation slowly recovers.
		needs.restore(Defs.Need.RECREATION, Defs.REC_RESTORE_PER_SEC * sdelta)
		return
	job = j
	if job.type == Defs.JobType.HAUL:
		_begin_path_to(job.source_cell)
		state = State.HAUL_GET
	else:
		_begin_path_to(job.stand_cell)
		state = State.GOTO
	_notify_if_selected()

# ---------------------------------------------------------------------------
# GOTO + WORK (mine/build/farm/cook)
# ---------------------------------------------------------------------------
func _tick_goto(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return
	if job == null:
		_go_idle()
		return
	if job.type == Defs.JobType.MINE and not world.is_minable(job.cell):
		_abandon_job()
		return
	state = State.WORK

func _tick_work(sdelta: float) -> void:
	if job == null:
		_go_idle()
		return
	# Mood scales work speed.
	job.work_done += sdelta * needs.work_speed()
	if job.progress() < 1.0:
		queue_redraw()
		return
	match job.type:
		Defs.JobType.MINE:    _finish_mine()
		Defs.JobType.BUILD:   _finish_build()
		Defs.JobType.SOW:     _finish_sow()
		Defs.JobType.HARVEST: _finish_harvest()
		Defs.JobType.COOK:    _finish_cook()
		_:                    _abandon_job()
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
		EventBus.toast.emit("Not enough resources for %s" % Defs.BUILDING_NAME[job.building])
		JobManager.release(job)
		job = null
		_go_idle()
		return
	world.place_building(job.cell, job.building)
	if buildings_ref and job.building in Defs.PLACEABLE_BUILDINGS:
		buildings_ref.register(job.cell, job.building)
	JobManager.complete(job)
	job = null
	_go_idle()

func _finish_sow() -> void:
	if farm:
		farm.set_sown(job.cell)
	JobManager.complete(job)
	job = null
	_go_idle()

func _finish_harvest() -> void:
	if farm and farm.is_harvestable(job.cell):
		farm.set_harvested(job.cell)
		ground.drop(job.cell, Defs.Res.CROP, Defs.CROPS_PER_HARVEST)
	JobManager.complete(job)
	job = null
	_go_idle()

func _finish_cook() -> void:
	# Consume crops from the ledger, produce meals onto the stove cell.
	if ResourceLedger.get_amount(Defs.Res.CROP) >= Defs.CROPS_PER_MEAL:
		ResourceLedger.add(Defs.Res.CROP, -Defs.CROPS_PER_MEAL)
		ground.drop(job.cell, Defs.Res.MEAL, Defs.MEALS_PER_COOK)
	JobManager.complete(job)
	job = null
	_go_idle()

# ---------------------------------------------------------------------------
# HAUL
# ---------------------------------------------------------------------------
func _tick_haul_get(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return
	if job == null:
		_go_idle()
		return
	var got := ground.take(job.source_cell, job.carry_res, job.carry_amount)
	if got <= 0:
		_abandon_job()
		return
	_carry_res = job.carry_res
	_carry_amount = got
	_begin_path_to(job.cell)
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
# EAT
# ---------------------------------------------------------------------------
func _try_begin_eat() -> bool:
	# Prefer a cooked meal lying on the ground; fall back to raw crops.
	var src := ground.find_nearest(cell(), Defs.Res.MEAL)
	var res := Defs.Res.MEAL
	if src == Vector2i(-1, -1):
		src = ground.find_nearest(cell(), Defs.Res.CROP)
		res = Defs.Res.CROP
	if src == Vector2i(-1, -1):
		return false
	job = null
	_carry_res = res        # reuse carry slot to remember what we're eating
	_sleep_spot = src       # reuse as eat target cell
	_begin_path_to(src)
	state = State.EAT
	_eat_timer = 0.0
	_notify_if_selected()
	return true

func _tick_eat(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return
	# Arrived at the food.
	var got := ground.take(_sleep_spot, _carry_res, 1)
	if got <= 0:
		# Food gone; bail.
		_carry_res = -1
		_go_idle()
		return
	_eat_timer += sdelta
	if _eat_timer >= 0.6:
		var restore := Defs.MEAL_RESTORE if _carry_res == Defs.Res.MEAL else Defs.MEAL_RESTORE * 0.5
		needs.restore(Defs.Need.HUNGER, restore)
		needs.restore(Defs.Need.RECREATION, 0.05)
		_carry_res = -1
		_go_idle()

# ---------------------------------------------------------------------------
# SLEEP
# ---------------------------------------------------------------------------
func _try_begin_sleep() -> bool:
	var spot := cell()
	if buildings_ref:
		var bed: Vector2i = buildings_ref.find_free_bed(cell())
		if bed != Vector2i(-1, -1):
			spot = bed
	if not world.is_walkable(spot):
		spot = cell()
	_sleep_spot = spot
	_begin_path_to(spot)
	state = State.SLEEP
	_notify_if_selected()
	return true

func _tick_sleep(sdelta: float) -> void:
	if not _follow_path(sdelta):
		return
	# Asleep at spot — restore rest until full or interrupted by a threat/morning.
	needs.restore(Defs.Need.REST, Defs.REST_RESTORE_PER_SEC * sdelta)
	queue_redraw()
	if _nearest_enemy(Defs.AGGRO_RADIUS) != null:
		_go_idle()
		return
	if needs.get_need(Defs.Need.REST) >= 0.99 or (not GameClock.is_night() and needs.get_need(Defs.Need.REST) > 0.7):
		_go_idle()

# ---------------------------------------------------------------------------
# BREAK (mental)
# ---------------------------------------------------------------------------
func _begin_break() -> void:
	_break_timer = Defs.MENTAL_BREAK_DURATION
	state = State.BREAK
	EventBus.colonist_mental_break.emit(self)
	EventBus.toast.emit("%s is having a mental break!" % colonist_name)
	_wander_step()
	_notify_if_selected()

func _tick_break(sdelta: float) -> void:
	_break_timer -= sdelta
	# Slowly recover recreation while breaking down.
	needs.restore(Defs.Need.RECREATION, Defs.REC_RESTORE_PER_SEC * 1.5 * sdelta)
	if not _follow_path(sdelta):
		return
	if _break_timer <= 0.0:
		_go_idle()
	else:
		_wander_step()

func _wander_step() -> void:
	# Pick a random nearby walkable cell to stumble toward.
	for _i in 8:
		var off := Vector2i(randi_range(-4, 4), randi_range(-4, 4))
		var c := cell() + off
		if world.is_walkable(c):
			_begin_path_to(c)
			return

# ---------------------------------------------------------------------------
# FIGHT
# ---------------------------------------------------------------------------
func _tick_fight(sdelta: float) -> void:
	if _target_enemy == null or not is_instance_valid(_target_enemy) or _target_enemy.health.dead:
		_target_enemy = _nearest_enemy(Defs.AGGRO_RADIUS)
		if _target_enemy == null:
			_go_idle()
			return
	var to := _target_enemy.position - position
	var dist := to.length()
	if dist > Defs.MELEE_RANGE:
		# Close in (re-path occasionally toward the enemy's cell).
		_begin_path_to(_target_enemy.cell())
		_follow_path(sdelta)
		queue_redraw()
		return
	# In range — attack.
	var killed: bool = _target_enemy.health.damage(Defs.COLONIST_DPS * sdelta)
	if killed:
		_target_enemy.die()
		_target_enemy = null
	queue_redraw()

# ---------------------------------------------------------------------------
# Combat helpers
# ---------------------------------------------------------------------------
func _nearest_enemy(radius: float) -> Node2D:
	var best: Node2D = null
	var best_d := radius
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as Node2D
		if en == null or not is_instance_valid(en):
			continue
		if en.health.dead:
			continue
		var d := en.position.distance_to(position)
		if d < best_d:
			best_d = d
			best = en
	return best

## Called by enemies when they hit us.
func take_damage(amount: float) -> void:
	var killed := health.damage(amount)
	queue_redraw()
	if killed:
		_die("killed")
	_notify_if_selected()

func _die(_reason: String) -> void:
	if job != null:
		JobManager.release(job)
		job = null
	_drop_carry_here()
	EventBus.colonist_died.emit(self)
	EventBus.toast.emit("%s has died." % colonist_name)
	queue_redraw()

# ---------------------------------------------------------------------------
# Movement helpers (unchanged from v0.5)
# ---------------------------------------------------------------------------
func _begin_path_to(target_cell: Vector2i) -> void:
	_path = world.find_path(cell(), target_cell)
	_path_idx = 0
	_has_move_target = false

func _follow_path(sdelta: float) -> bool:
	if _path.is_empty():
		return true
	if not _has_move_target:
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
	_target_enemy = null
	queue_redraw()
	_notify_if_selected()

func _notify_if_selected() -> void:
	if selected:
		EventBus.colonist_selected.emit(self)

# ---------------------------------------------------------------------------
# Status text (for the selection panel)
# ---------------------------------------------------------------------------
func status_text() -> String:
	if health.dead:
		return "Dead"
	if health.downed:
		return "Downed (recovering)"
	match state:
		State.IDLE:      return "Idle"
		State.GOTO:      return job.label() if job else "Moving"
		State.WORK:      return "%s (%d%%)" % [job.label() if job else "Working", int(job.progress()*100) if job else 0]
		State.HAUL_GET:  return "Fetching %s" % (Defs.RES_NAME.get(job.carry_res,"?") if job else "?")
		State.HAUL_PUT:  return "Hauling %s" % Defs.RES_NAME.get(_carry_res, "?")
		State.EAT:       return "Getting food" if not _path.is_empty() else "Eating"
		State.SLEEP:     return "Sleeping" if _path.is_empty() else "Going to bed"
		State.BREAK:     return "Mental break!"
		State.FIGHT:     return "Fighting!"
	return "—"

# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------
func _draw() -> void:
	var r := 5.0
	if selected:
		draw_circle(Vector2.ZERO, r + 3.0, Color(1, 1, 1, 0.9), false, 1.5)

	if health.dead:
		# A small grave marker.
		draw_rect(Rect2(Vector2(-3, -4), Vector2(6, 8)), Color(0.3, 0.3, 0.33))
		draw_line(Vector2(-3, -1), Vector2(3, -1), Color(0.6, 0.6, 0.6), 1.0)
		return

	var body := _color
	if health.downed:
		body = _color.darkened(0.5)
	draw_circle(Vector2.ZERO, r, body)
	draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.6), false, 1.0)

	# State glyphs.
	if state == State.SLEEP and _path.is_empty():
		draw_string(ThemeDB.fallback_font, Vector2(2, -6), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color.WHITE)
	elif state == State.FIGHT:
		draw_circle(Vector2.ZERO, r + 1.5, Color(1, 0.4, 0.3, 0.9), false, 1.0)
	elif state == State.BREAK:
		draw_circle(Vector2.ZERO, r + 1.5, Color(1, 0.2, 0.8, 0.9), false, 1.0)

	# Carried resource pip.
	if _carry_amount > 0:
		draw_rect(Rect2(Vector2(-2, -r - 6), Vector2(4, 4)), Defs.RES_COLOR[_carry_res], true)

	# Work progress bar.
	if state == State.WORK and job != null:
		var w := 12.0
		draw_rect(Rect2(Vector2(-w/2, r + 3), Vector2(w, 2)), Color(0,0,0,0.6))
		draw_rect(Rect2(Vector2(-w/2, r + 3), Vector2(w * job.progress(), 2)), Color(0.4, 0.9, 0.4))

	# Health bar when hurt.
	if health.fraction() < 1.0:
		var w2 := 12.0
		draw_rect(Rect2(Vector2(-w2/2, -r - 4), Vector2(w2, 2)), Color(0,0,0,0.6))
		draw_rect(Rect2(Vector2(-w2/2, -r - 4), Vector2(w2 * health.fraction(), 2)), Color(0.9, 0.3, 0.3))

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------
func to_dict() -> Dictionary:
	return {
		"name": colonist_name,
		"x": position.x, "y": position.y,
		"carry_res": _carry_res, "carry_amount": _carry_amount,
		"needs": needs.to_dict(),
		"health": health.to_dict(),
	}

func from_dict(d: Dictionary) -> void:
	colonist_name = String(d.get("name", "Colonist"))
	position = Vector2(float(d.get("x", 0)), float(d.get("y", 0)))
	_carry_res = int(d.get("carry_res", -1))
	_carry_amount = int(d.get("carry_amount", 0))
	if needs == null:
		needs = Needs.new()
	needs.from_dict(d.get("needs", {}))
	if health == null:
		health = Health.new(Defs.COLONIST_MAX_HP, Defs.COLONIST_DOWNED_HP)
	health.from_dict(d.get("health", {}))
	_go_idle()

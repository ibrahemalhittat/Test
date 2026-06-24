extends Node2D
class_name Enemy
## Enemy — a raider that paths to the nearest living colonist and attacks in
## melee. Mirrors the colonist combat model (shared Health component) so either
## side can damage the other through `.health.damage()`.
##
## States: SEEK (move toward target) and ATTACK (in melee range, deal damage).

enum State { SEEK, ATTACK }

var state: int = State.SEEK
var health: Health
var world: World
var _target: Node2D = null

var _path: Array[Vector2i] = []
var _path_idx: int = 0
var _move_target: Vector2 = Vector2.ZERO
var _has_move_target: bool = false
var _repath_cooldown: float = 0.0

func setup(w: World) -> void:
	world = w

func _ready() -> void:
	z_index = 11
	add_to_group("enemies")
	if health == null:
		health = Health.new(Defs.ENEMY_MAX_HP, 0.0)

func cell() -> Vector2i:
	return Defs.world_to_cell(position)

func _physics_process(delta: float) -> void:
	var sd := GameClock.scaled_delta(delta)
	if sd <= 0.0 or health.dead:
		return

	_acquire_target()
	if _target == null:
		queue_redraw()
		return

	var dist := _target.position.distance_to(position)
	if dist <= Defs.MELEE_RANGE:
		state = State.ATTACK
		_target.take_damage(Defs.ENEMY_DPS * sd)
	else:
		state = State.SEEK
		_repath_cooldown -= sd
		if _repath_cooldown <= 0.0 or _path.is_empty():
			_repath_cooldown = 0.5
			_begin_path_to(_target.cell())
		_follow_path(sd)
	queue_redraw()

func _acquire_target() -> void:
	if _target != null and is_instance_valid(_target) and not _target.is_incapacitated():
		return
	# Pick the nearest colonist that is up (not downed/dead).
	var best: Node2D = null
	var best_d := INF
	for c in get_tree().get_nodes_in_group("colonists"):
		var col := c as Node2D
		if col == null or not is_instance_valid(col):
			continue
		if col.is_incapacitated():
			continue
		var d := col.position.distance_to(position)
		if d < best_d:
			best_d = d
			best = col
	_target = best

func die() -> void:
	if health.dead:
		health.dead = true
	EventBus.enemy_died.emit(self)
	queue_free()

# --- movement (same approach as Colonist) ---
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
	var to := _move_target - position
	var dist := to.length()
	var step := Defs.ENEMY_SPEED * sdelta
	if dist <= step or dist < 0.5:
		position = _move_target
		_path_idx += 1
		_has_move_target = false
		if _path_idx >= _path.size():
			_path.clear()
			return true
	else:
		position += to / dist * step
	return false

func _draw() -> void:
	var r := 5.0
	draw_circle(Vector2.ZERO, r, Defs.ENEMY_COLOR)
	draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.7), false, 1.0)
	# Hostile marker (little spikes).
	draw_line(Vector2(0, -r - 3), Vector2(0, -r), Color(1, 0.5, 0.4), 1.0)
	if health.fraction() < 1.0:
		var w := 12.0
		draw_rect(Rect2(Vector2(-w/2, -r - 5), Vector2(w, 2)), Color(0,0,0,0.6))
		draw_rect(Rect2(Vector2(-w/2, -r - 5), Vector2(w * health.fraction(), 2)), Color(1.0, 0.6, 0.2))

func to_dict() -> Dictionary:
	return { "x": position.x, "y": position.y, "health": health.to_dict() }

func from_dict(d: Dictionary) -> void:
	position = Vector2(float(d.get("x", 0)), float(d.get("y", 0)))
	if health == null:
		health = Health.new(Defs.ENEMY_MAX_HP, 0.0)
	health.from_dict(d.get("health", {}))

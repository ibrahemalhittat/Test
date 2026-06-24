extends Node
class_name BuildingRegistry
## BuildingRegistry — tracks "functional" buildings (stoves, beds) after they're
## constructed, so systems can query them without scanning the whole map.
##
## - Stoves: periodically post a COOK job while enough crops exist and meals are
##   running low, turning crops -> meals.
## - Beds: hand out a free bed to a sleepy colonist (one sleeper per bed).
##
## Walls/floors are NOT tracked here — they live purely in World.

var _stoves: Dictionary = {}     # cell -> true
var _beds: Dictionary = {}       # cell -> claimant Colonist (or null = free)
var world: World                 # injected
var _cook_cooldown: float = 0.0

func _ready() -> void:
	EventBus.request_new_game.connect(clear)

func clear() -> void:
	_stoves.clear()
	_beds.clear()

## Called by a colonist when a STOVE/BED finishes construction.
func register(cell: Vector2i, building: int) -> void:
	match building:
		Defs.Building.STOVE: _stoves[cell] = true
		Defs.Building.BED:   _beds[cell] = null

func unregister(cell: Vector2i) -> void:
	_stoves.erase(cell)
	_beds.erase(cell)

func stove_count() -> int:
	return _stoves.size()

func bed_count() -> int:
	return _beds.size()

# --- beds ---
## Find a free bed nearest `from`, claim it, and return its cell. (-1,-1) if none.
func find_free_bed(from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF
	for cell in _beds:
		var claimant = _beds[cell]
		if claimant != null and is_instance_valid(claimant):
			continue
		var d := from.distance_to(cell)
		if d < best_d:
			best_d = d
			best = cell
	return best

func release_bed_of(_colonist: Object) -> void:
	for cell in _beds:
		if _beds[cell] == _colonist:
			_beds[cell] = null

# --- stoves: post cook jobs ---
func _physics_process(delta: float) -> void:
	var sd := GameClock.scaled_delta(delta)
	if sd <= 0.0:
		return
	_cook_cooldown -= sd
	if _cook_cooldown > 0.0:
		return
	_cook_cooldown = 1.0
	if _stoves.is_empty():
		return
	# Cook when we have spare crops and meals are not plentiful.
	if ResourceLedger.get_amount(Defs.Res.CROP) < Defs.CROPS_PER_MEAL:
		return
	if ResourceLedger.get_amount(Defs.Res.MEAL) >= 6:
		return
	for cell in _stoves:
		if not JobManager.has_designation(cell):
			JobManager.add_cook_job(cell, world)
			return  # one at a time

func to_dict() -> Dictionary:
	var stoves := []
	for c in _stoves:
		stoves.append([c.x, c.y])
	var beds := []
	for c in _beds:
		beds.append([c.x, c.y])
	return { "stoves": stoves, "beds": beds }

func from_dict(d: Dictionary) -> void:
	clear()
	for s in d.get("stoves", []):
		_stoves[Vector2i(int(s[0]), int(s[1]))] = true
	for b in d.get("beds", []):
		_beds[Vector2i(int(b[0]), int(b[1]))] = null

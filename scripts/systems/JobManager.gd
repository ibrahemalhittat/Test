extends Node
## JobManager — global priority queue of Jobs.
## Autoload singleton. Colonists ask for work; the player/build system posts it.
##
## Design notes:
## - "Open" jobs are unclaimed. claim_best_job() hands out the highest-priority
##   reachable one and marks it claimed.
## - Mine/Build jobs are keyed by cell so we never double-post on the same tile.
## - Completed jobs are removed; HAUL jobs are spawned by the world when loose
##   resources need moving to a stockpile (see Main.gd).

var _jobs: Array[Job] = []          # all live jobs (open + claimed)
var _by_cell: Dictionary = {}       # Vector2i -> Job  (mine/build dedupe)
var _next_id: int = 1

func _ready() -> void:
	EventBus.request_new_game.connect(clear)

func clear() -> void:
	_jobs.clear()
	_by_cell.clear()
	_next_id = 1
	EventBus.jobs_changed.emit()

# ---------------------------------------------------------------------------
# Posting jobs
# ---------------------------------------------------------------------------
func _add(job: Job) -> Job:
	job.id = _next_id
	_next_id += 1
	_jobs.append(job)
	EventBus.job_added.emit(job)
	EventBus.jobs_changed.emit()
	return job

## Designate a cell for mining/chopping. No-op if already queued or not minable.
func add_mine_job(cell: Vector2i, world: World) -> Job:
	if _by_cell.has(cell):
		return _by_cell[cell]
	if not world.is_minable(cell):
		return null
	var j := Job.new(Defs.JobType.MINE, cell)
	j.work_required = Defs.MINE_WORK
	_by_cell[cell] = j
	return _add(j)

## Queue construction of a building on a cell. Cost is reserved at completion.
func add_build_job(cell: Vector2i, building: int, world: World) -> Job:
	if _by_cell.has(cell):
		return _by_cell[cell]
	if not world.in_bounds(cell) or world.get_building(cell) != -1:
		return null
	if world.is_minable(cell) or world.get_terrain(cell) in Defs.IMPASSABLE_TERRAIN:
		return null
	var j := Job.new(Defs.JobType.BUILD, cell)
	j.building = building
	j.work_required = Defs.BUILDING_DEF[building]["work"]
	_by_cell[cell] = j
	return _add(j)

## Queue hauling loose resources from `source` to the nearest stockpile cell.
func add_haul_job(source: Vector2i, res: int, amount: int, dest: Vector2i) -> Job:
	var j := Job.new(Defs.JobType.HAUL, dest)
	j.source_cell = source
	j.carry_res = res
	j.carry_amount = amount
	j.work_required = Defs.HAUL_PICKUP_WORK
	return _add(j)

## Queue a farm action (SOW or HARVEST) on a grow-zone cell.
func add_farm_job(cell: Vector2i, job_type: int, world: World) -> Job:
	if _by_cell.has(cell):
		return _by_cell[cell]
	if not world.is_walkable(cell):
		return null
	var j := Job.new(job_type, cell)
	j.work_required = Defs.SOW_WORK if job_type == Defs.JobType.SOW else Defs.HARVEST_WORK
	_by_cell[cell] = j
	return _add(j)

## Queue cooking crops into meals at a stove cell. Deduped per stove.
func add_cook_job(cell: Vector2i, world: World) -> Job:
	if _by_cell.has(cell):
		return _by_cell[cell]
	var j := Job.new(Defs.JobType.COOK, cell)
	j.work_required = Defs.COOK_WORK
	_by_cell[cell] = j
	return _add(j)

# ---------------------------------------------------------------------------
# Claiming / completing
# ---------------------------------------------------------------------------
## Hand the best reachable open job to `colonist`. Resolves a stand cell for
## mine/build jobs. Returns the Job or null if none available.
func claim_best_job(colonist: Object, world: World) -> Job:
	var from_cell: Vector2i = colonist.cell()
	var best: Job = null
	var best_key := -INF

	for j in _jobs:
		if j.is_claimed():
			continue
		# Resolve where the worker must stand.
		var stand: Vector2i
		if j.type == Defs.JobType.HAUL:
			stand = j.source_cell  # walk onto the loose item
			if not world.is_walkable(stand):
				continue
		else:
			stand = world.nearest_stand_cell(from_cell, j.cell)
			if stand == Vector2i(-1, -1):
				continue  # unreachable right now; leave it for later

		# Score: priority dominates, nearer breaks ties.
		var dist := from_cell.distance_to(stand)
		var key := float(j.priority()) * 1000.0 - dist
		if key > best_key:
			best_key = key
			best = j
			best.stand_cell = stand

	if best:
		best.claimed_by = colonist
		EventBus.jobs_changed.emit()
	return best

## Release a claimed job back to the open pool (e.g. colonist gave up).
func release(job: Job) -> void:
	if job == null:
		return
	job.claimed_by = null
	job.stand_cell = Vector2i(-1, -1)
	EventBus.jobs_changed.emit()

## Remove a finished job from the system.
func complete(job: Job) -> void:
	if job == null:
		return
	_jobs.erase(job)
	if _by_cell.get(job.cell) == job:
		_by_cell.erase(job.cell)
	EventBus.job_completed.emit(job)
	EventBus.jobs_changed.emit()

func open_count() -> int:
	var n := 0
	for j in _jobs:
		if not j.is_claimed():
			n += 1
	return n

func total_count() -> int:
	return _jobs.size()

func has_designation(cell: Vector2i) -> bool:
	return _by_cell.has(cell)

# --- save/load ---
func to_dict() -> Dictionary:
	var arr := []
	for j in _jobs:
		arr.append(j.to_dict())   # claims are dropped; reassigned on load
	return { "next_id": _next_id, "jobs": arr }

func from_dict(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	for jd in d.get("jobs", []):
		var j := Job.from_dict(jd)
		_jobs.append(j)
		if j.type != Defs.JobType.HAUL:
			_by_cell[j.cell] = j
	EventBus.jobs_changed.emit()

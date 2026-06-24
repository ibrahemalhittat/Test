extends RefCounted
class_name Job
## Job — one unit of assignable work. Lives in JobManager's queue until a
## colonist claims it. Plain data + helpers; no node, no _process.

var type: int                      # Defs.JobType
var cell: Vector2i                 # target tile (thing being acted on)
var stand_cell: Vector2i = Vector2i(-1, -1)  # resolved when claimed
var claimed_by: Object = null      # Colonist or null
var work_done: float = 0.0         # seconds of work accumulated
var work_required: float = 1.0     # seconds needed to finish

# Type-specific payload:
var building: int = -1             # for BUILD: Defs.Building
var carry_res: int = -1            # for HAUL: Defs.Res being moved
var carry_amount: int = 0          # for HAUL
var source_cell: Vector2i = Vector2i(-1, -1)  # for HAUL: where item sits

var id: int = 0

func _init(_type: int = 0, _cell: Vector2i = Vector2i.ZERO) -> void:
	type = _type
	cell = _cell

func priority() -> int:
	return Defs.JOB_PRIORITY.get(type, 0)

func is_claimed() -> bool:
	return claimed_by != null

func progress() -> float:
	return clampf(work_done / work_required, 0.0, 1.0) if work_required > 0.0 else 1.0

func label() -> String:
	match type:
		Defs.JobType.MINE:  return "Mining"
		Defs.JobType.BUILD: return "Building %s" % Defs.BUILDING_NAME.get(building, "?")
		Defs.JobType.HAUL:  return "Hauling %s" % Defs.RES_NAME.get(carry_res, "?")
	return "Working"

func to_dict() -> Dictionary:
	return {
		"id": id, "type": type,
		"cell": [cell.x, cell.y],
		"work_done": work_done, "work_required": work_required,
		"building": building,
		"carry_res": carry_res, "carry_amount": carry_amount,
		"source_cell": [source_cell.x, source_cell.y],
	}

static func from_dict(d: Dictionary) -> Job:
	var j := Job.new(int(d["type"]), Vector2i(int(d["cell"][0]), int(d["cell"][1])))
	j.id = int(d.get("id", 0))
	j.work_done = float(d.get("work_done", 0.0))
	j.work_required = float(d.get("work_required", 1.0))
	j.building = int(d.get("building", -1))
	j.carry_res = int(d.get("carry_res", -1))
	j.carry_amount = int(d.get("carry_amount", 0))
	var sc = d.get("source_cell", [-1, -1])
	j.source_cell = Vector2i(int(sc[0]), int(sc[1]))
	return j

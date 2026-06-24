extends Node
## ResourceLedger — global tally of resources resting in stockpiles.
## Autoload singleton. This is what the build system spends from.
## Items lying on the ground (not yet hauled) do NOT count here.

var _totals: Dictionary = {}   # Defs.Res -> int

func _ready() -> void:
	reset()

func reset() -> void:
	_totals = {
		Defs.Res.WOOD: 0,
		Defs.Res.STONE: 0,
		Defs.Res.ORE: 0,
	}
	_emit()

func get_amount(res: int) -> int:
	return _totals.get(res, 0)

func totals() -> Dictionary:
	return _totals.duplicate()

func add(res: int, amount: int) -> void:
	_totals[res] = _totals.get(res, 0) + amount
	_emit()

## True only if every resource in `cost` { Res: int } is available.
func can_afford(cost: Dictionary) -> bool:
	for res in cost:
		if get_amount(res) < cost[res]:
			return false
	return true

## Spend a cost dict. Returns false (and spends nothing) if unaffordable.
func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for res in cost:
		_totals[res] -= cost[res]
	_emit()
	return true

func _emit() -> void:
	EventBus.resources_changed.emit(totals())

# --- save/load ---
func to_dict() -> Dictionary:
	return { "wood": get_amount(Defs.Res.WOOD),
			 "stone": get_amount(Defs.Res.STONE),
			 "ore": get_amount(Defs.Res.ORE) }

func from_dict(d: Dictionary) -> void:
	_totals[Defs.Res.WOOD] = int(d.get("wood", 0))
	_totals[Defs.Res.STONE] = int(d.get("stone", 0))
	_totals[Defs.Res.ORE] = int(d.get("ore", 0))
	_emit()

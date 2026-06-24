extends Node2D
class_name GroundItems
## GroundItems — loose resource stacks lying on the map, waiting to be hauled.
## Drawn as little coloured pips. One stack per (cell,res). When a stack lands
## outside a stockpile, a HAUL job is posted to move it in.

# items[cell] -> { Defs.Res : int }
var _items: Dictionary = {}
var stockpiles: Stockpiles            # injected by Main
var world: World                      # injected by Main

func _ready() -> void:
	z_index = 5

## Drop `amount` of `res` at `cell`. Merges with any existing stack.
## Spawns a haul job if the drop is not already on a stockpile.
func drop(cell: Vector2i, res: int, amount: int) -> void:
	var stack: Dictionary = _items.get(cell, {})
	stack[res] = stack.get(res, 0) + amount
	_items[cell] = stack
	queue_redraw()
	if stockpiles and not stockpiles.is_stockpile(cell):
		_request_haul(cell, res)

func _request_haul(cell: Vector2i, res: int) -> void:
	var dest := stockpiles.find_free_cell(res)
	if dest == Vector2i(-1, -1):
		return  # nowhere to put it yet; will retry when stockpiles change
	var stack: Dictionary = _items.get(cell, {})
	var amount: int = stack.get(res, 0)
	if amount <= 0:
		return
	JobManager.add_haul_job(cell, res, amount, dest)

## Remove up to `amount` of `res` from a cell. Returns amount actually taken.
func take(cell: Vector2i, res: int, amount: int) -> int:
	var stack: Dictionary = _items.get(cell, {})
	var have: int = stack.get(res, 0)
	var taken: int = min(have, amount)
	if taken <= 0:
		return 0
	stack[res] = have - taken
	if stack[res] <= 0:
		stack.erase(res)
	if stack.is_empty():
		_items.erase(cell)
	else:
		_items[cell] = stack
	queue_redraw()
	return taken

func amount_at(cell: Vector2i, res: int) -> int:
	return _items.get(cell, {}).get(res, 0)

func has_any(cell: Vector2i) -> bool:
	return _items.has(cell)

## Cell of the nearest loose stack containing `res` (by grid distance).
## Sentinel (-1,-1) if none exist. Used by hungry colonists to find food.
func find_nearest(from_cell: Vector2i, res: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF
	for cell in _items:
		if _items[cell].get(res, 0) <= 0:
			continue
		var d := from_cell.distance_to(cell)
		if d < best_d:
			best_d = d
			best = cell
	return best

## Re-post haul jobs for every loose stack sitting outside a stockpile.
## Called when a new stockpile is created so existing piles get collected.
func repost_hauls() -> void:
	for cell in _items.keys():
		if stockpiles.is_stockpile(cell):
			continue
		for res in _items[cell].keys():
			if not JobManager.has_designation(cell):
				_request_haul(cell, res)

func _draw() -> void:
	var ts := float(Defs.TILE_SIZE)
	for cell in _items:
		var c: Vector2i = cell
		var idx := 0
		for res in _items[c]:
			var ox := (idx % 2) * 5.0
			var oy := (idx / 2) * 5.0
			var p := Vector2(c.x * ts + 3 + ox, c.y * ts + 3 + oy)
			draw_rect(Rect2(p, Vector2(4, 4)), Defs.RES_COLOR[res], true)
			draw_rect(Rect2(p, Vector2(4, 4)), Color(0,0,0,0.5), false, 1.0)
			idx += 1

func to_dict() -> Dictionary:
	var arr := []
	for cell in _items:
		for res in _items[cell]:
			arr.append([cell.x, cell.y, res, _items[cell][res]])
	return { "stacks": arr }

func from_dict(d: Dictionary) -> void:
	_items.clear()
	for s in d.get("stacks", []):
		var cell := Vector2i(int(s[0]), int(s[1]))
		var stack: Dictionary = _items.get(cell, {})
		stack[int(s[2])] = int(s[3])
		_items[cell] = stack
	queue_redraw()

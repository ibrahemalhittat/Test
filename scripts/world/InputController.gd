extends Node2D
class_name InputController
## InputController — translates mouse into selection or build designations.
##
## Modes:
##   SELECT  left-click a colonist to select; drag to box-select; click empty
##           ground to deselect.
##   MINE    left-drag paints mine/chop designations on solid tiles & trees.
##   WALL    left-drag queues wall construction.
##   FLOOR   left-drag queues floor construction.
##   STOCK   left-drag paints stockpile zones.
##   ERASE   left-drag removes designations / buildings / stockpiles.
##
## Right-click or Esc cancels the active build mode and returns to SELECT.
## Draws the live cursor highlight and box-select rectangle.

enum Mode { SELECT, MINE, WALL, FLOOR, STOCK, ERASE }

var mode: int = Mode.SELECT

var world: World
var stockpiles: Stockpiles
var ground: GroundItems
var colonists: Node           # parent node holding Colonist children

var _painting: bool = false
var _last_cell: Vector2i = Vector2i(-1, -1)

# Box select
var _box_selecting: bool = false
var _box_start: Vector2 = Vector2.ZERO
var _box_end: Vector2 = Vector2.ZERO

var _selected: Array[Colonist] = []

func _ready() -> void:
	z_index = 50
	set_process(true)

func set_mode(m: int) -> void:
	mode = m
	EventBus.build_mode_changed.emit(mode, null)

func _hovered_cell() -> Vector2i:
	return Defs.world_to_cell(get_global_mouse_position())

func _process(_delta: float) -> void:
	queue_redraw()   # keep cursor highlight following the mouse

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cancel_mode"):
		_cancel()
		return

	if event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if mode != Mode.SELECT:
			_cancel()
		else:
			_clear_selection()   # right-click empties selection in select mode
		return

	if event.button_index != MOUSE_BUTTON_LEFT:
		return

	if event.pressed:
		if mode == Mode.SELECT:
			_box_selecting = true
			_box_start = get_global_mouse_position()
			_box_end = _box_start
		else:
			_painting = true
			_last_cell = Vector2i(-1, -1)
			_paint(_hovered_cell())
	else:
		# Release
		if mode == Mode.SELECT and _box_selecting:
			_finish_box_select(event.shift_pressed)
			_box_selecting = false
		_painting = false

func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if _box_selecting:
		_box_end = get_global_mouse_position()
	elif _painting:
		_paint(_hovered_cell())

# ---------------------------------------------------------------------------
# Build / designate painting
# ---------------------------------------------------------------------------
func _paint(cell: Vector2i) -> void:
	if cell == _last_cell or not world.in_bounds(cell):
		return
	_last_cell = cell
	match mode:
		Mode.MINE:
			JobManager.add_mine_job(cell, world)
		Mode.WALL:
			JobManager.add_build_job(cell, Defs.Building.WALL, world)
		Mode.FLOOR:
			JobManager.add_build_job(cell, Defs.Building.FLOOR, world)
		Mode.STOCK:
			if stockpiles.add_cell(cell):
				ground.repost_hauls()
		Mode.ERASE:
			_erase(cell)

func _erase(cell: Vector2i) -> void:
	stockpiles.remove_cell(cell)
	if world.get_building(cell) != -1:
		world.remove_building(cell)

# ---------------------------------------------------------------------------
# Selection
# ---------------------------------------------------------------------------
func _finish_box_select(additive: bool) -> void:
	var dragged := _box_start.distance_to(_box_end) > 6.0
	if not additive:
		_clear_selection_flags()
		_selected.clear()

	if dragged:
		var r := Rect2(_box_start, Vector2.ZERO).expand(_box_end).abs()
		for child in colonists.get_children():
			if child is Colonist and r.has_point((child as Colonist).position):
				_select(child as Colonist)
	else:
		# Single click: pick the nearest colonist within a small radius.
		var mp := get_global_mouse_position()
		var best: Colonist = null
		var best_d := 12.0
		for child in colonists.get_children():
			if child is Colonist:
				var col := child as Colonist
				var d := col.position.distance_to(mp)
				if d < best_d:
					best_d = d
					best = col
		if best:
			_select(best)

	if _selected.is_empty():
		EventBus.selection_cleared.emit()
		EventBus.colonist_selected.emit(null)
	else:
		EventBus.colonist_selected.emit(_selected[0])

func _select(c: Colonist) -> void:
	if c in _selected:
		return
	c.selected = true
	c.queue_redraw()
	_selected.append(c)

func _clear_selection_flags() -> void:
	for c in _selected:
		if is_instance_valid(c):
			c.selected = false
			c.queue_redraw()

func _clear_selection() -> void:
	_clear_selection_flags()
	_selected.clear()
	EventBus.selection_cleared.emit()
	EventBus.colonist_selected.emit(null)

func _cancel() -> void:
	if mode != Mode.SELECT:
		set_mode(Mode.SELECT)
	_painting = false
	_box_selecting = false

# ---------------------------------------------------------------------------
# Drawing — cursor highlight, designation tints, box-select rect
# ---------------------------------------------------------------------------
func _draw() -> void:
	var ts := float(Defs.TILE_SIZE)

	# Highlight all current mine designations so the player sees pending work.
	# (Cheap enough for v0.5; JobManager owns the source of truth.)
	# Cursor cell highlight.
	var cell := _hovered_cell()
	if world and world.in_bounds(cell):
		var col := _cursor_color()
		var rect := Rect2(cell.x * ts, cell.y * ts, ts, ts)
		draw_rect(rect, Color(col.r, col.g, col.b, 0.25), true)
		draw_rect(rect, col, false, 1.0)

	# Box-select rectangle.
	if _box_selecting:
		var r := Rect2(_box_start, Vector2.ZERO).expand(_box_end).abs()
		draw_rect(r, Color(0.4, 0.8, 1.0, 0.15), true)
		draw_rect(r, Color(0.5, 0.85, 1.0, 0.9), false, 1.0)

func _cursor_color() -> Color:
	match mode:
		Mode.MINE:  return Color(1.0, 0.6, 0.2)
		Mode.WALL:  return Color(0.8, 0.8, 0.85)
		Mode.FLOOR: return Color(0.7, 0.65, 0.5)
		Mode.STOCK: return Color(0.9, 0.83, 0.4)
		Mode.ERASE: return Color(1.0, 0.3, 0.3)
	return Color(0.5, 0.85, 1.0)

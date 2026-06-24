extends CanvasLayer
class_name HUD
## HUD — all on-screen UI, constructed in code so there is no fragile .tscn
## wiring. Talks to the game only through EventBus + the injected controllers.
##
## Layout:
##   top bar    : resources, job count, speed buttons (pause/1x/2x/3x)
##   bottom bar : build tools (Mine, Wall, Floor, Stockpile, Erase) + Save/Load
##   right panel: appears when a colonist is selected (name + status)
##   toast      : transient messages, auto-fade

var input_ctrl: InputController     # injected by Main

var _res_labels: Dictionary = {}    # Defs.Res -> Label
var _jobs_label: Label
var _speed_buttons: Array[Button] = []
var _tool_buttons: Dictionary = {}  # Mode -> Button
var _panel: PanelContainer
var _panel_name: Label
var _panel_status: Label
var _toast_label: Label
var _toast_t: float = 0.0
var _selected_colonist = null     # currently shown in the panel

func _ready() -> void:
	layer = 100
	_build_top_bar()
	_build_bottom_bar()
	_build_selection_panel()
	_build_toast()
	_connect_events()
	_refresh_resources(ResourceLedger.totals())
	_refresh_speed(GameClock.speed_index)

func _connect_events() -> void:
	EventBus.resources_changed.connect(_refresh_resources)
	EventBus.speed_changed.connect(_refresh_speed)
	EventBus.jobs_changed.connect(_refresh_jobs)
	EventBus.colonist_selected.connect(_on_colonist_selected)
	EventBus.selection_cleared.connect(func(): _panel.visible = false)
	EventBus.build_mode_changed.connect(_on_mode_changed)
	EventBus.toast.connect(_show_toast)

# ---------------------------------------------------------------------------
# Top bar
# ---------------------------------------------------------------------------
func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.add_theme_stylebox_override("panel", _bg(Color(0.1, 0.11, 0.13, 0.92)))
	add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.custom_minimum_size = Vector2(0, 34)
	var m := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 6)
	m.add_child(row)
	bar.add_child(m)

	for res in [Defs.Res.WOOD, Defs.Res.STONE, Defs.Res.ORE]:
		var lbl := Label.new()
		lbl.add_theme_color_override("font_color", Defs.RES_COLOR[res])
		_res_labels[res] = lbl
		row.add_child(lbl)

	var sep := VSeparator.new()
	row.add_child(sep)

	_jobs_label = Label.new()
	_jobs_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	row.add_child(_jobs_label)

	# Spacer pushes speed controls to the right.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var speed_names := ["⏸", "▶", "▶▶", "▶▶▶"]
	for i in speed_names.size():
		var b := Button.new()
		b.text = speed_names[i]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(40, 0)
		b.pressed.connect(func(): GameClock.set_speed(i))
		_speed_buttons.append(b)
		row.add_child(b)

# ---------------------------------------------------------------------------
# Bottom bar (build tools)
# ---------------------------------------------------------------------------
func _build_bottom_bar() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.add_theme_stylebox_override("panel", _bg(Color(0.1, 0.11, 0.13, 0.92)))
	add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.custom_minimum_size = Vector2(0, 40)
	var m := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 6)
	m.add_child(row)
	bar.add_child(m)

	_add_tool(row, "Mine (Chop)", InputController.Mode.MINE)
	_add_tool(row, "Wall", InputController.Mode.WALL)
	_add_tool(row, "Floor", InputController.Mode.FLOOR)
	_add_tool(row, "Stockpile", InputController.Mode.STOCK)
	_add_tool(row, "Erase", InputController.Mode.ERASE)

	row.add_child(VSeparator.new())

	var hint := Label.new()
	hint.text = "  RMB / Esc: cancel   •   WASD: pan   •   Wheel: zoom   •   Space: pause"
	hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.66))
	row.add_child(hint)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(func(): SaveManager.save_game())
	row.add_child(save_btn)

	var load_btn := Button.new()
	load_btn.text = "Load"
	load_btn.pressed.connect(func(): SaveManager.load_game())
	row.add_child(load_btn)

func _add_tool(row: HBoxContainer, text: String, m: int) -> void:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.pressed.connect(func(): _on_tool_pressed(m))
	_tool_buttons[m] = b
	row.add_child(b)

func _on_tool_pressed(m: int) -> void:
	# Toggle off if re-pressing the active tool.
	if input_ctrl and input_ctrl.mode == m:
		input_ctrl.set_mode(InputController.Mode.SELECT)
	elif input_ctrl:
		input_ctrl.set_mode(m)

func _on_mode_changed(m: int, _payload) -> void:
	for key in _tool_buttons:
		_tool_buttons[key].button_pressed = (key == m)

# ---------------------------------------------------------------------------
# Selection panel
# ---------------------------------------------------------------------------
func _build_selection_panel() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _bg(Color(0.12, 0.13, 0.16, 0.95)))
	_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_panel.position = Vector2(-180, -40)
	_panel.custom_minimum_size = Vector2(170, 0)
	_panel.visible = false
	add_child(_panel)

	var vb := VBoxContainer.new()
	var m := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 8)
	m.add_child(vb)
	_panel.add_child(m)

	_panel_name = Label.new()
	_panel_name.add_theme_font_size_override("font_size", 16)
	vb.add_child(_panel_name)

	_panel_status = Label.new()
	_panel_status.add_theme_color_override("font_color", Color(0.75, 0.85, 0.95))
	vb.add_child(_panel_status)

func _on_colonist_selected(c) -> void:
	_selected_colonist = c
	if c == null:
		_panel.visible = false
		return
	_panel.visible = true
	_panel_name.text = c.colonist_name
	_panel_status.text = c.status_text()

# ---------------------------------------------------------------------------
# Live refreshers
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	# Keep the selection panel status fresh while something is selected.
	if _panel.visible and is_instance_valid(_selected_colonist):
		_panel_status.text = _selected_colonist.status_text()
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast_label.modulate.a = clampf(_toast_t, 0.0, 1.0)
		if _toast_t <= 0.0:
			_toast_label.visible = false

func _refresh_resources(totals: Dictionary) -> void:
	for res in _res_labels:
		_res_labels[res].text = "%s: %d" % [Defs.RES_NAME[res], totals.get(res, 0)]

func _refresh_speed(idx: int) -> void:
	for i in _speed_buttons.size():
		_speed_buttons[i].button_pressed = (i == idx)

func _refresh_jobs() -> void:
	_jobs_label.text = "Jobs: %d open / %d total" % [JobManager.open_count(), JobManager.total_count()]

# ---------------------------------------------------------------------------
# Toast
# ---------------------------------------------------------------------------
func _build_toast() -> void:
	_toast_label = Label.new()
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.position = Vector2(-100, 44)
	_toast_label.custom_minimum_size = Vector2(200, 0)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_toast_label.visible = false
	add_child(_toast_label)

func _show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_t = 2.5

func _bg(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	return sb

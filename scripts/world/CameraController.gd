extends Camera2D
class_name CameraController
## CameraController — WASD / arrow / middle-mouse-drag pan, scroll-wheel zoom.
## Pans in screen-space pixels regardless of zoom, and zooms toward the cursor.

@export var pan_speed: float = 380.0
@export var zoom_min: float = 0.5
@export var zoom_max: float = 4.0
@export var zoom_step: float = 1.12

var _dragging: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # camera moves even while paused
	make_current()
	# Centre on the map at start.
	position = Vector2(Defs.MAP_W, Defs.MAP_H) * Defs.TILE_SIZE * 0.5
	zoom = Vector2(2, 2)

func _process(delta: float) -> void:
	var dir := Vector2.ZERO
	dir.x = Input.get_axis("pan_left", "pan_right")
	dir.y = Input.get_axis("pan_up", "pan_down")
	if dir != Vector2.ZERO:
		# Divide by zoom so pan feels constant in screen pixels.
		position += dir.normalized() * pan_speed * delta / zoom.x

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, zoom_step)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 1.0 / zoom_step)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = event.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= event.relative / zoom.x

func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var before := get_global_mouse_position()
	var z := clampf(zoom.x * factor, zoom_min, zoom_max)
	zoom = Vector2(z, z)
	var after := get_global_mouse_position()
	# Keep the world point under the cursor fixed.
	position += before - after

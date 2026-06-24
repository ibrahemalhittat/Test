extends Node
## GameClock — owns simulation speed (pause / 1x / 2x / 3x).
## Autoload singleton.
##
## Other systems should multiply their per-frame deltas by `scaled_delta(delta)`
## rather than reading Engine time, so pause and fast-forward "just work".

var speed_index: int = 1          # index into Defs.SPEEDS; 1 == normal speed
var _prev_running_index: int = 1  # remembers speed to restore after unpause

func _ready() -> void:
	# Allow pausing/speed input to be handled while the tree is paused too.
	process_mode = Node.PROCESS_MODE_ALWAYS

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_pause"):
		toggle_pause()
	elif event.is_action_pressed("speed_1"):
		set_speed(1)
	elif event.is_action_pressed("speed_2"):
		set_speed(2)
	elif event.is_action_pressed("speed_3"):
		set_speed(3)

func speed_factor() -> float:
	return Defs.SPEEDS[speed_index]

func is_paused() -> bool:
	return speed_index == 0

## Multiply a frame `delta` by the current sim speed. Returns 0 while paused.
func scaled_delta(delta: float) -> float:
	return delta * speed_factor()

func set_speed(idx: int) -> void:
	idx = clampi(idx, 0, Defs.SPEEDS.size() - 1)
	if idx == speed_index:
		return
	if idx != 0:
		_prev_running_index = idx
	speed_index = idx
	EventBus.speed_changed.emit(speed_index)

func toggle_pause() -> void:
	if speed_index == 0:
		set_speed(_prev_running_index)
	else:
		set_speed(0)

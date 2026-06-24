extends Node
## GameClock — owns simulation speed (pause / 1x / 2x / 3x).
## Autoload singleton.
##
## Other systems should multiply their per-frame deltas by `scaled_delta(delta)`
## rather than reading Engine time, so pause and fast-forward "just work".

var speed_index: int = 1          # index into Defs.SPEEDS; 1 == normal speed
var _prev_running_index: int = 1  # remembers speed to restore after unpause

# --- Calendar ---
var time_of_day: float = 8.0 * Defs.DAY_LENGTH / Defs.HOURS_PER_DAY  # start 08:00
var day: int = 1
var _was_night: bool = false

func _ready() -> void:
	# Allow pausing/speed input to be handled while the tree is paused too.
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(delta: float) -> void:
	var sd := scaled_delta(delta)
	if sd <= 0.0:
		return
	time_of_day += sd
	if time_of_day >= Defs.DAY_LENGTH:
		time_of_day -= Defs.DAY_LENGTH
		day += 1
		EventBus.day_passed.emit(day)
	var night := is_night()
	if night != _was_night:
		_was_night = night
		EventBus.night_changed.emit(night)

## Current hour in 0..24 (float).
func hour() -> float:
	return time_of_day / Defs.DAY_LENGTH * Defs.HOURS_PER_DAY

func is_night() -> bool:
	var h := hour()
	return h >= Defs.NIGHT_START_HOUR or h < Defs.NIGHT_END_HOUR

## "Day 3  14:30" style label.
func clock_text() -> String:
	var h := hour()
	var hh := int(h)
	var mm := int((h - hh) * 60.0)
	return "Day %d   %02d:%02d" % [day, hh, mm]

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

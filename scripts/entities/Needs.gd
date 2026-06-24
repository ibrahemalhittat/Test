extends RefCounted
class_name Needs
## Needs — a colonist's hunger / rest / recreation, plus derived mood.
## Owned by a Colonist and ticked through its scaled delta (so pause/speed apply).
## Values are 0..1 where 1 == fully satisfied.

var values: Dictionary = {}     # Defs.Need -> float

func _init() -> void:
	values = {
		Defs.Need.HUNGER:     0.85,
		Defs.Need.REST:       0.85,
		Defs.Need.RECREATION: 0.7,
	}

## Decay every need by its per-second rate.
func tick(sdelta: float) -> void:
	for need in values:
		values[need] = clampf(values[need] - Defs.NEED_DECAY[need] * sdelta, 0.0, 1.0)

func get_need(need: int) -> float:
	return values.get(need, 1.0)

func restore(need: int, amount: float) -> void:
	values[need] = clampf(values[need] + amount, 0.0, 1.0)

## Mood is the average satisfaction across all needs (0..1).
func mood() -> float:
	var sum := 0.0
	for need in values:
		sum += values[need]
	return sum / float(values.size())

## Work speed multiplier from mood: ranges MOOD_MIN_WORK_SPEED..1.0.
func work_speed() -> float:
	return lerpf(Defs.MOOD_MIN_WORK_SPEED, 1.0, mood())

func is_hungry() -> bool:
	return get_need(Defs.Need.HUNGER) < Defs.HUNGER_EAT_THRESHOLD

func is_tired() -> bool:
	return get_need(Defs.Need.REST) < Defs.REST_SLEEP_THRESHOLD

func is_starving() -> bool:
	return get_need(Defs.Need.HUNGER) <= 0.0

func mood_critical() -> bool:
	return mood() < Defs.MOOD_BREAK_THRESHOLD

func to_dict() -> Dictionary:
	return {
		"hunger": get_need(Defs.Need.HUNGER),
		"rest": get_need(Defs.Need.REST),
		"rec": get_need(Defs.Need.RECREATION),
	}

func from_dict(d: Dictionary) -> void:
	values[Defs.Need.HUNGER] = float(d.get("hunger", 0.85))
	values[Defs.Need.REST] = float(d.get("rest", 0.85))
	values[Defs.Need.RECREATION] = float(d.get("rec", 0.7))

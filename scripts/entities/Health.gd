extends RefCounted
class_name Health
## Health — HP pool with downed/dead thresholds. Owned by colonists & enemies.
## Plain data; the owner decides what "downed"/"dead" means behaviourally.

var max_hp: float = 100.0
var hp: float = 100.0
var downed_at: float = 0.0     # hp <= this -> downed (0 disables downing)
var dead: bool = false
var downed: bool = false

func _init(_max_hp: float = 100.0, _downed_at: float = 0.0) -> void:
	max_hp = _max_hp
	hp = _max_hp
	downed_at = _downed_at

## Apply damage. Returns true if this hit killed the owner.
func damage(amount: float) -> bool:
	if dead:
		return false
	hp = maxf(hp - amount, 0.0)
	_reassess()
	return dead

func heal(amount: float) -> void:
	if dead:
		return
	hp = minf(hp + amount, max_hp)
	_reassess()

func _reassess() -> void:
	if hp <= 0.0:
		dead = true
		downed = false
	elif downed_at > 0.0:
		downed = hp <= downed_at

func fraction() -> float:
	return hp / max_hp if max_hp > 0.0 else 0.0

func to_dict() -> Dictionary:
	return { "hp": hp, "max": max_hp, "downed_at": downed_at,
			 "dead": dead, "downed": downed }

func from_dict(d: Dictionary) -> void:
	max_hp = float(d.get("max", 100.0))
	hp = float(d.get("hp", max_hp))
	downed_at = float(d.get("downed_at", 0.0))
	dead = bool(d.get("dead", false))
	downed = bool(d.get("downed", false))

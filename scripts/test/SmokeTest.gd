extends Node
class_name SmokeTest
## Headless gameplay smoke test, launched by Main when the game is run with:
##   godot --headless -- --test
## Boots the REAL scene (so all autoloads load normally), then drives a full
## mine -> haul -> stockpile loop and a save/load round-trip, asserting that
## the systems actually do work — not just that they parse.

var main: Node
var _ok := true

func run(_main: Node) -> void:
	main = _main
	GameClock.set_speed(3)   # fast-forward
	await _phase_setup()
	await _phase_mine_and_haul()
	await _phase_saveload()
	print("\n[test] RESULT: %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)

func _phase_setup() -> void:
	var world = main.world
	var c := Vector2i(Defs.MAP_W / 2, Defs.MAP_H / 2)
	var stock := _find_walkable_near(c)
	main.stockpiles.add_cell(stock)
	var posted := 0
	for y in range(c.y - 8, c.y + 8):
		for x in range(c.x - 8, c.x + 8):
			if world.is_minable(Vector2i(x, y)):
				if JobManager.add_mine_job(Vector2i(x, y), world) != null:
					posted += 1
	print("[test] posted %d mine jobs; stockpile at %s" % [posted, stock])
	_assert(main.colonists.get_child_count() == 3, "3 colonists spawned")
	_assert(posted > 0, "found minable tiles to designate")
	await get_tree().process_frame

func _phase_mine_and_haul() -> void:
	var start_total := _stockpiled_total()
	var frames := 0
	# Run until something new is stockpiled or the queue drains.
	while frames < 3000:
		frames += 1
		await get_tree().process_frame
		if _stockpiled_total() > start_total:
			break
		if JobManager.total_count() == 0:
			break
	var gained := _stockpiled_total() - start_total
	print("[test] stockpiled gain after mining: %d (stone=%d ore=%d wood=%d)" % [
		gained,
		ResourceLedger.get_amount(Defs.Res.STONE),
		ResourceLedger.get_amount(Defs.Res.ORE),
		ResourceLedger.get_amount(Defs.Res.WOOD)])
	_assert(gained > 0, "mining produced resources that reached the stockpile")

func _phase_saveload() -> void:
	var before: Dictionary = main.gather_save()
	_assert(SaveManager.save_game("user://_smoketest.json"), "save_game() succeeded")
	ResourceLedger.add(Defs.Res.STONE, 999)   # mutate
	await get_tree().process_frame
	_assert(SaveManager.load_game("user://_smoketest.json"), "load_game() succeeded")
	await get_tree().process_frame
	var after: Dictionary = main.gather_save()
	_assert(int(after["resources"]["stone"]) == int(before["resources"]["stone"]),
		"stone restored by load (%d == %d)" % [after["resources"]["stone"], before["resources"]["stone"]])
	_assert(int(after["colonists"].size()) == int(before["colonists"].size()),
		"colonist count restored (%d)" % after["colonists"].size())

# --- helpers ---
func _stockpiled_total() -> int:
	return ResourceLedger.get_amount(Defs.Res.STONE) \
		+ ResourceLedger.get_amount(Defs.Res.ORE) \
		+ ResourceLedger.get_amount(Defs.Res.WOOD)

func _find_walkable_near(c: Vector2i) -> Vector2i:
	for r in range(0, 20):
		for y in range(c.y - r, c.y + r + 1):
			for x in range(c.x - r, c.x + r + 1):
				var cell := Vector2i(x, y)
				if main.world.is_walkable(cell) and not main.world.is_minable(cell):
					return cell
	return c

func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("[test]   ok: %s" % msg)
	else:
		_ok = false
		printerr("[test]   FAIL: %s" % msg)

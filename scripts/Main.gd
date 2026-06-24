extends Node2D
## Main — top-level orchestrator. Builds the game world, wires the systems
## together (dependency injection), spawns the starting colonists, and owns
## the full-game save/load snapshot.
##
## Node layout (created in code so the .tscn stays trivial):
##   Main (this)
##   ├─ World            (terrain + buildings + pathfinding)
##   ├─ Stockpiles
##   ├─ GroundItems
##   ├─ Colonists        (container; Colonist children)
##   ├─ InputController  (selection + build painting)
##   ├─ CameraController
##   └─ HUD              (CanvasLayer)

const COLONIST_NAMES := [
	"Vera", "Tomas", "Iris", "Bex", "Cole", "Mara", "Dane", "Juno",
]

var world: World
var stockpiles: Stockpiles
var ground: GroundItems
var colonists: Node2D
var input_ctrl: InputController
var camera: CameraController
var hud: HUD

func _ready() -> void:
	randomize()
	SaveManager.main = self
	_build_scene()
	new_game()
	# Headless test hook: `godot --headless -- --smoke`
	if "--smoke" in OS.get_cmdline_user_args():
		var t := SmokeTest.new()
		add_child(t)
		t.run(self)

func _build_scene() -> void:
	world = World.new()
	world.name = "World"
	add_child(world)

	stockpiles = Stockpiles.new()
	stockpiles.name = "Stockpiles"
	stockpiles.world = world
	add_child(stockpiles)

	ground = GroundItems.new()
	ground.name = "GroundItems"
	ground.world = world
	ground.stockpiles = stockpiles
	add_child(ground)

	colonists = Node2D.new()
	colonists.name = "Colonists"
	add_child(colonists)

	input_ctrl = InputController.new()
	input_ctrl.name = "InputController"
	input_ctrl.world = world
	input_ctrl.stockpiles = stockpiles
	input_ctrl.ground = ground
	input_ctrl.colonists = colonists
	add_child(input_ctrl)

	camera = CameraController.new()
	camera.name = "Camera"
	add_child(camera)

	hud = HUD.new()
	hud.name = "HUD"
	hud.input_ctrl = input_ctrl
	add_child(hud)

# ---------------------------------------------------------------------------
# New game
# ---------------------------------------------------------------------------
func new_game() -> void:
	EventBus.request_new_game.emit()
	_clear_colonists()
	ResourceLedger.reset()
	world.generate(0)
	# A small starter kit so the player can build immediately.
	ResourceLedger.add(Defs.Res.WOOD, 25)
	ResourceLedger.add(Defs.Res.STONE, 25)
	_spawn_starting_colonists(3)
	GameClock.set_speed(1)
	EventBus.toast.emit("New colony founded")

func _spawn_starting_colonists(n: int) -> void:
	var center := Vector2i(Defs.MAP_W / 2, Defs.MAP_H / 2)
	var spots := _find_open_cells_near(center, n)
	var names := COLONIST_NAMES.duplicate()
	names.shuffle()
	for i in n:
		var c := Colonist.new()
		c.colonist_name = names[i % names.size()]
		c.setup(world, ground, stockpiles)
		c.position = Defs.cell_to_world(spots[i])
		colonists.add_child(c)

func _find_open_cells_near(center: Vector2i, count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var radius := 0
	while out.size() < count and radius < max(Defs.MAP_W, Defs.MAP_H):
		for y in range(center.y - radius, center.y + radius + 1):
			for x in range(center.x - radius, center.x + radius + 1):
				var c := Vector2i(x, y)
				if world.is_walkable(c) and not (c in out):
					out.append(c)
					if out.size() >= count:
						return out
		radius += 1
	return out

func _clear_colonists() -> void:
	for child in colonists.get_children():
		child.queue_free()

# ---------------------------------------------------------------------------
# Save / load snapshot
# ---------------------------------------------------------------------------
func gather_save() -> Dictionary:
	var col_arr := []
	for child in colonists.get_children():
		if child is Colonist:
			col_arr.append(child.to_dict())
	return {
		"version": "0.5",
		"speed": GameClock.speed_index,
		"world": world.to_dict(),
		"stockpiles": stockpiles.to_dict(),
		"ground": ground.to_dict(),
		"resources": ResourceLedger.to_dict(),
		"jobs": JobManager.to_dict(),
		"colonists": col_arr,
	}

func apply_save(d: Dictionary) -> void:
	EventBus.request_new_game.emit()
	_clear_colonists()
	world.from_dict(d.get("world", {}))
	stockpiles.from_dict(d.get("stockpiles", {}))
	ground.from_dict(d.get("ground", {}))
	ResourceLedger.from_dict(d.get("resources", {}))
	JobManager.from_dict(d.get("jobs", {}))
	for cd in d.get("colonists", []):
		var c := Colonist.new()
		c.setup(world, ground, stockpiles)
		colonists.add_child(c)
		c.from_dict(cd)
	GameClock.set_speed(int(d.get("speed", 1)))

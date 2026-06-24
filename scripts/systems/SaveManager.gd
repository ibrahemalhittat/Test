extends Node
## SaveManager — JSON save/load to user://.
## Autoload singleton. The live Main node registers itself here on ready;
## SaveManager just asks Main to gather/apply the full game snapshot.

const SAVE_PATH := "user://colony_save.json"

var main: Node = null     # registered by Main._ready()

func save_game(path: String = SAVE_PATH) -> bool:
	if main == null:
		push_warning("SaveManager: no Main registered")
		return false
	var data: Dictionary = main.gather_save()
	var json := JSON.stringify(data, "\t")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		EventBus.toast.emit("Save failed")
		return false
	f.store_string(json)
	f.close()
	EventBus.game_saved.emit(path)
	EventBus.toast.emit("Game saved")
	return true

func load_game(path: String = SAVE_PATH) -> bool:
	if main == null:
		return false
	if not FileAccess.file_exists(path):
		EventBus.toast.emit("No save file found")
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		EventBus.toast.emit("Save file corrupt")
		return false
	main.apply_save(parsed)
	EventBus.game_loaded.emit(path)
	EventBus.toast.emit("Game loaded")
	return true

func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)

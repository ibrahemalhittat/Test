extends Node
## EventBus — global signal hub for decoupled system communication.
## Autoload singleton. Systems emit and connect here instead of referencing
## each other directly. Keep signals coarse and data-light.

# --- Time -------------------------------------------------------------------
signal speed_changed(speed_index: int)        # 0..3 (see Defs.SPEEDS)

# --- Resources --------------------------------------------------------------
signal resources_changed(totals: Dictionary)  # { Defs.Res: int }

# --- Jobs -------------------------------------------------------------------
signal job_added(job: Object)
signal job_completed(job: Object)
signal jobs_changed()                          # queue size/contents changed

# --- Selection / UI ---------------------------------------------------------
signal colonist_selected(colonist: Object)     # null = deselected
signal selection_cleared()
signal build_mode_changed(mode: int, payload)  # see InputController.Mode
signal toast(message: String)                  # transient on-screen message

# --- World ------------------------------------------------------------------
signal tile_changed(cell: Vector2i)            # terrain/building mutated

# --- Save / Load ------------------------------------------------------------
signal game_saved(path: String)
signal game_loaded(path: String)
signal request_new_game()

# Colony — a RimWorld-like (Godot 4)

A top-down colony survival simulation built in **Godot 4.3+** with GDScript.
This is **v0.5 — the playable prototype**.

![icon](icon.svg)

## Run it

1. Install [Godot 4.3 or newer](https://godotengine.org/download).
2. Open this folder as a project (`project.godot`) and press **Play** (F5).

No art assets are required — every tile, colonist, and resource is drawn
procedurally, so the project runs straight from a clone.

## How to play

You don't control colonists directly — you **designate work** and they decide
what to do, RimWorld-style.

| Action | How |
|---|---|
| Pan camera | `WASD` / arrow keys / middle-mouse drag |
| Zoom | Mouse wheel |
| Pause / resume | `Space` |
| Game speed | `1` `2` `3` (or the top-right buttons) |
| Select colonist | Left-click; drag a box to multi-select |
| Designate mining / chopping | **Mine** tool, then drag over rock/ore/trees |
| Build walls / floors | **Wall** / **Floor** tool, then drag |
| Create storage | **Stockpile** tool, then drag over open ground |
| Remove things | **Erase** tool |
| Cancel a tool | Right-click or `Esc` |
| Save / Load | Buttons in the bottom bar (`user://colony_save.json`) |

**Loop:** designate rock to mine → colonists mine it → dropped resources are
auto-hauled to your stockpile → stockpiled resources can be spent on walls and
floors. You start with 25 wood + 25 stone so you can build immediately.

## Architecture

Everything is wired up in code from a one-node scene (`scenes/Main.tscn`), so
there are no fragile editor connections.

```
Autoloads (singletons)
  Defs            constants, enums, colours, balance tables
  EventBus        global signals — systems never reference each other directly
  GameClock       pause / 1x / 2x / 3x; scaled_delta() drives all sim timing
  ResourceLedger  global tally of stockpiled resources (what you can spend)
  JobManager      priority queue of Jobs (mine / build / haul)
  SaveManager     JSON save/load

scripts/
  Main.gd                 builds the scene, spawns colonists, save/load snapshot
  core/                   Defs, EventBus, GameClock
  systems/                Job, JobManager, ResourceLedger, SaveManager
  world/                  World (gen + pathfinding), Stockpiles, GroundItems,
                          CameraController, InputController
  entities/Colonist.gd    finite-state-machine worker
  ui/HUD.gd               all UI, built in code
  test/SmokeTest.gd       headless gameplay test
```

### Key ideas

- **Pathfinding** uses `AStarGrid2D`. The world rebuilds solidity whenever a
  tile is mined or a wall is built.
- **Jobs** are decoupled data. Colonists pull the best reachable job from the
  queue; the player/UI only ever *posts* jobs.
- **Colonist AI** is a small FSM: `IDLE → GOTO → WORK` for mine/build, and
  `IDLE → HAUL_GET → HAUL_PUT` for hauling.
- **Time** flows through `GameClock.scaled_delta(delta)` so pause and
  fast-forward affect every system uniformly.

## Headless test

The core mine → haul → stockpile loop and save/load are covered by a smoke test:

```bash
godot --headless -- --smoke
```

It boots the real scene, designates mining, runs the simulation, and asserts
that resources actually reach the stockpile and that save/load round-trips.

See [`ROADMAP.md`](ROADMAP.md) for the v0.9 plan.

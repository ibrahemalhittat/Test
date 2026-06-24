extends Node2D
class_name Stockpiles
## Stockpiles — player-painted zones where hauled resources are stored.
## When a HAUL job deposits into a stockpile cell, the amount is added to the
## global ResourceLedger (i.e. stockpiled == spendable).
##
## Each cell tracks its own contents so we can cap capacity and draw counts.

# cells[cell] -> { Defs.Res : int }   (a cell exists in the dict iff zoned)
var _cells: Dictionary = {}
var world: World     # injected

func _ready() -> void:
	z_index = 1

func is_stockpile(cell: Vector2i) -> bool:
	return _cells.has(cell)

## Paint a cell as stockpile. No-op on blocking/solid tiles.
func add_cell(cell: Vector2i) -> bool:
	if _cells.has(cell):
		return false
	if world and (world.is_blocking(cell) or world.is_minable(cell)):
		return false
	_cells[cell] = {}
	queue_redraw()
	return true

func remove_cell(cell: Vector2i) -> void:
	if not _cells.has(cell):
		return
	_cells.erase(cell)
	queue_redraw()

func _free_space(cell: Vector2i) -> int:
	var used := 0
	for r in _cells.get(cell, {}):
		used += _cells[cell][r]
	return Defs.STOCKPILE_CELL_CAP - used

## Find a zoned cell with room to accept `res`. Sentinel (-1,-1) if none.
func find_free_cell(_res: int) -> Vector2i:
	for cell in _cells:
		if _free_space(cell) > 0:
			return cell
	return Vector2i(-1, -1)

## Deposit hauled resources into a stockpile cell -> credits the ledger.
func deposit(cell: Vector2i, res: int, amount: int) -> void:
	if not _cells.has(cell):
		# Zone was removed mid-haul; drop on ground instead handled by caller.
		return
	var stack: Dictionary = _cells[cell]
	stack[res] = stack.get(res, 0) + amount
	_cells[cell] = stack
	ResourceLedger.add(res, amount)
	queue_redraw()

func _draw() -> void:
	var ts := float(Defs.TILE_SIZE)
	for cell in _cells:
		var c: Vector2i = cell
		var rect := Rect2(c.x * ts, c.y * ts, ts, ts)
		draw_rect(rect, Defs.STOCKPILE_COLOR, true)
		draw_rect(rect, Defs.STOCKPILE_BORDER, false, 1.0)

func to_dict() -> Dictionary:
	var arr := []
	for cell in _cells:
		var contents := []
		for res in _cells[cell]:
			contents.append([res, _cells[cell][res]])
		arr.append([cell.x, cell.y, contents])
	return { "cells": arr }

func from_dict(d: Dictionary) -> void:
	_cells.clear()
	for c in d.get("cells", []):
		var cell := Vector2i(int(c[0]), int(c[1]))
		var stack := {}
		for kv in c[2]:
			stack[int(kv[0])] = int(kv[1])
		_cells[cell] = stack
	queue_redraw()

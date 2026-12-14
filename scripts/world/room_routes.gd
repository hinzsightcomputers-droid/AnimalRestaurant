# RoomRoutes: walking routes for customers through the restaurant, round the
# furniture wherever it stands (the seating is placed loosely, not on a grid:
# SeatingLayout). A grid over the dining room, the doorway and the path out
# front marks the squares a customer doesn't fit in (anything solid between
# their knees and their head, chairs and benches included, people not), then
# A* finds the way and the corners are cut where the line is clear, so they
# walk in a few straight legs. Built the first time it's asked, and again if
# it's older than REBUILD_SECONDS (decor moves).
class_name RoomRoutes
extends Node3D

const AREA := Rect2(-12.6, -11.2, 20.2, 21.4)  # x, z: the dining room (as big as it grows), the doorways, the patio and the walk out front, and the back deck.
const CELL := 0.2
const BODY_RADIUS := 0.26
const BODY_BOTTOM := 0.12
const BODY_TOP := 1.5
const REBUILD_SECONDS := 20.0
const IGNORE := ["DoorBarrier"]  # Solid only to keep chefs in during service: customers go through.

var _grid: AStarGrid2D = null
var _built_at := -INF


# The points to walk through from `from` to `to`, ending at `to` (not
# starting at `from`). Straight there if there's no way round.
func route(from: Vector3, to: Vector3) -> Array[Vector3]:
	_ensure_grid()
	var out: Array[Vector3] = []
	var start := _open_cell(from)
	var goal := _open_cell(to)
	if _grid == null or start.x < 0 or goal.x < 0:
		out.append(to)
		return out
	var cells := _grid.get_id_path(start, goal, true)
	if cells.size() < 2:
		out.append(to)
		return out
	# String-pull: from each corner, go as far along the path as the line stays clear.
	var here := 0
	while here < cells.size() - 1:
		var next := cells.size() - 1
		while next > here + 1 and not _clear_line(cells[here], cells[next]):
			next -= 1
		if next < cells.size() - 1:
			out.append(_world(cells[next]))
		here = next
	out.append(to)
	return out


# The whole route as above, but from the first point of `stops` through each in turn.
func through(from: Vector3, stops: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var here := from
	for stop in stops:
		out.append_array(route(here, stop))
		here = stop
	return out


func _ensure_grid() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _grid != null and now - _built_at < REBUILD_SECONDS:
		return
	if not is_inside_tree():
		return
	_built_at = now
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, ceili(AREA.size.x / CELL), ceili(AREA.size.y / CELL))
	grid.cell_size = Vector2.ONE
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var shape := CylinderShape3D.new()
	shape.radius = BODY_RADIUS
	shape.height = BODY_TOP - BODY_BOTTOM
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	var space := get_world_3d().direct_space_state
	for x in grid.region.size.x:
		for y in grid.region.size.y:
			query.transform = Transform3D(Basis(), _world(Vector2i(x, y)) + Vector3(0.0, (BODY_TOP + BODY_BOTTOM) / 2.0, 0.0))
			for hit in space.intersect_shape(query, 6):
				var body = hit["collider"]
				if body is CharacterBody3D or (body is Node and String(body.name) in IGNORE):
					continue
				grid.set_point_solid(Vector2i(x, y))
				break
	_grid = grid


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori((at.x - AREA.position.x) / CELL), floori((at.z - AREA.position.y) / CELL))


func _world(cell: Vector2i) -> Vector3:
	return Vector3(AREA.position.x + (cell.x + 0.5) * CELL, 0.0, AREA.position.y + (cell.y + 0.5) * CELL)


# The nearest square someone can stand on (a seat's own spot is inside the chair).
func _open_cell(at: Vector3) -> Vector2i:
	if _grid == null:
		return Vector2i(-1, -1)
	var cell := _cell(at)
	for ring in 10:
		var best := Vector2i(-1, -1)
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				var c := cell + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == ring and _grid.is_in_boundsv(c) and not _grid.is_point_solid(c):
					if best.x < 0 or _world(c).distance_to(at) < _world(best).distance_to(at):
						best = c
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


func _clear_line(a: Vector2i, b: Vector2i) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y)) * 2
	for s in steps + 1:
		var t := float(s) / maxf(steps, 1)
		var c := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if _grid.is_point_solid(c):
			return false
	return true

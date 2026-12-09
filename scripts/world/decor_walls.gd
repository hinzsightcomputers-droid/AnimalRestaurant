# DecorWalls: where wall decor can hang. Anywhere along the room's walls
# (data/decor.json "walls"), at any of a few heights, where the wall is solid
# (not a window, doorway or the pass) and nothing is already there: furniture
# against it, things on it (a sconce, a shelf, the phone), other wall decor.
# It works that out from the room itself, so stages that move or stretch the
# walls, and new furniture, need nothing here.
#
# A wall: { name, axis ("x" or "z": the way it runs), plane (its face, the
# other coordinate), lo..hi along it, turn (what faces out of it), grows }.
# grows says what a stage does to it: "dining_plane" (the dining room's left
# wall steps out), "dining_lo" (its back wall gets longer to the left),
# "kitchen_plane" (the kitchen's left wall steps out). An explicit "surface"
# ([[lo, hi, bottom, top]], along and up) is for something that's not a room
# wall, like the chimney breast; "ignore" names nodes that aren't in the way of
# that wall (the fireplace, for the chimney on it).
#
# Placed wall decor: { id, x, z, turn, spot: -1, wall, y }: x and z where it
# hangs (along a wall that runs in x, x is what counts; in z, z), y the height
# of the item's middle (its own origin).
class_name DecorWalls
extends RefCounted

const HEIGHTS := [1.1, 1.4, 1.7, 2.0, 2.3]  # Where the middle of wall decor can go; 1.7 to start.
const START_HEIGHT := 2
const STEP := 0.05       # Along the wall, positions go in steps this big.
const SLIDE := 0.45      # How far it slides along to find a gap near where it's aimed.
const DEPTH := 0.45      # Anything this close in front of a wall is in the way.
const GAP := 0.04        # Kept between wall decor and whatever's beside it.
const TOP := 2.95        # Nothing hangs above this (the walls are 3 m).
const BOTTOM := 0.6      # ...or below this.
const TRIM_LONG := 2.5   # Something longer than this along a wall, high up, is trim (the vines and fairy lights): decor can hang over it.
const TRIM_FROM := 1.5

var _room: Node3D
var _surfaces := {}   # Wall name -> Array of Rect2 (along, up) where the wall is solid.
var _blockers := {}   # Wall name -> Array of Rect2 in the way.
var _extents := {}    # Item id -> Rect2 of the item around its origin (x across, y up).
var _collected := false


func _init(room: Node3D) -> void:
	_room = room


# The walls as they stand at this stage.
static func walls() -> Array:
	var out := []
	for record in Decor.settings().get("walls", []):
		var wall: Dictionary = record.duplicate(true)
		wall["plane"] = float(wall["plane"])
		wall["lo"] = float(wall["lo"])
		wall["hi"] = float(wall["hi"])
		match String(wall.get("grows", "")):
			"dining_plane":
				wall["plane"] -= Stages.grown_left()
			"dining_lo":
				wall["lo"] -= Stages.grown_left()
			"kitchen_plane":
				wall["plane"] -= Stages.kitchen_grown_left()
			"kitchen_lo":
				wall["lo"] -= Stages.kitchen_grown_left()
		out.append(wall)
	return out


static func wall_named(wall_name: String) -> Dictionary:
	for wall in walls():
		if wall["name"] == wall_name:
			return wall
	return {}


# The point on `wall` at `along`, `y` up.
static func point(wall: Dictionary, along: float, y: float) -> Vector3:
	return Vector3(along, y, wall["plane"]) if wall["axis"] == "x" else Vector3(wall["plane"], y, along)


# How far along `wall` the floor point `at` is (clamped to the wall).
static func along_of(wall: Dictionary, at: Vector2) -> float:
	var along := at.x if wall["axis"] == "x" else at.y
	return clampf(snappedf(along, STEP), wall["lo"], wall["hi"])


# How far the floor point `at` is from `wall`: out in front of it, or past
# its ends. Behind its face counts as on it (inside the chimney breast, by it).
static func distance_to(wall: Dictionary, at: Vector2) -> float:
	var along := at.x if wall["axis"] == "x" else at.y
	var out := (at.y if wall["axis"] == "x" else at.x) - float(wall["plane"])
	var past := maxf(float(wall["lo"]) - along, along - float(wall["hi"]))
	return Vector2(maxf(out, 0.0), maxf(past, 0.0)).length()


# The wall nearest the floor point `at`.
static func nearest(at: Vector2) -> Dictionary:
	var best := {}
	var best_distance := INF
	for wall in walls():
		var distance := distance_to(wall, at)
		if distance < best_distance:
			best = wall
			best_distance = distance
	return best


# Where placed wall decor hangs, and which way it faces.
static func placed_position(placed: Dictionary) -> Vector3:
	var wall := wall_named(String(placed.get("wall", "")))
	var at := Vector2(float(placed.get("x", 0.0)), float(placed.get("z", 0.0)))
	if wall.is_empty():
		return Vector3(at.x, float(placed.get("y", 1.7)), at.y)
	return point(wall, at.x if wall["axis"] == "x" else at.y, float(placed.get("y", 1.7)))


static func placed_turn(placed: Dictionary) -> int:
	var wall := wall_named(String(placed.get("wall", "")))
	return int(wall.get("turn", placed.get("turn", 0)))


static func is_on_wall(placed: Dictionary) -> bool:
	return placed.has("wall") and not String(placed["wall"]).is_empty()


# Decor from before walls (on a numbered wall spot) goes onto the wall that spot was on.
static func from_spot(placed: Dictionary) -> void:
	var spot := int(placed.get("spot", -1))
	if spot < 0 or spot >= Decor.settings().get("wall_spots", []).size():
		return
	var at := Decor.spot_position(spot)
	var turn := Decor.spot_turn(spot)
	var best := {}
	var best_distance := INF
	for wall in walls():
		var along := at.x if wall["axis"] == "x" else at.z
		if int(wall.get("turn", 0)) != turn or along < float(wall["lo"]) - 0.3 or along > float(wall["hi"]) + 0.3:
			continue
		var distance := absf((at.z if wall["axis"] == "x" else at.x) - float(wall["plane"]))
		if distance < best_distance:
			best = wall
			best_distance = distance
	if best.is_empty():
		return
	placed["wall"] = best["name"]
	placed["x"] = at.x
	placed["z"] = at.z
	placed["y"] = at.y
	placed["turn"] = turn
	placed["spot"] = -1


# Call when what's in the room may have moved, before the next fits().
func invalidate() -> void:
	_collected = false


# Whether `item_id` can hang on `wall` at `along`, `y` up. `skip` is the index
# in decor_placed of something not to count (what's being moved).
func fits(item_id: String, wall: Dictionary, along: float, y: float, skip := -1) -> bool:
	if wall.is_empty():
		return false
	_collect()
	var rect := _rect(item_id, along, y)
	if rect.position.x < float(wall["lo"]) - 0.001 or rect.end.x > float(wall["hi"]) + 0.001:
		return false
	if rect.position.y < BOTTOM or rect.end.y > TOP:
		return false
	var surfaces: Array = _surfaces.get(wall["name"], [])
	var inset := rect.grow(-0.03)
	for x in [inset.position.x, inset.get_center().x, inset.end.x]:
		for up in [inset.position.y, inset.get_center().y, inset.end.y]:
			if not surfaces.any(func(s: Rect2): return s.grow(0.005).has_point(Vector2(x, up))):
				return false
	var room_rect := rect.grow(GAP)
	for blocker in _blockers.get(wall["name"], []):
		if (blocker as Rect2).intersects(room_rect):
			return false
	for blocker in _floor_decor_in_the_way(wall):
		if (blocker as Rect2).intersects(room_rect):
			return false
	for i in GameState.decor_placed.size():
		var placed: Dictionary = GameState.decor_placed[i]
		if i == skip or not is_on_wall(placed) or String(placed["wall"]) != wall["name"]:
			continue
		var at := placed_position(placed)
		if _rect(String(placed["id"]), at.x if wall["axis"] == "x" else at.z, at.y).intersects(room_rect):
			return false
	return true


# The nearest place along `wall` to `along` where it fits at `y`, within SLIDE,
# or NAN if there isn't one.
func find_fit(item_id: String, wall: Dictionary, along: float, y: float, skip := -1) -> float:
	var start := snappedf(along, STEP)
	for i in roundi(SLIDE / STEP) + 1:
		for side in ([0.0] if i == 0 else [-1.0, 1.0]):
			var at: float = start + side * i * STEP
			if fits(item_id, wall, at, y, skip):
				return at
	return NAN


# The item's outline on the wall, at `along`, `y` up.
func _rect(item_id: String, along: float, y: float) -> Rect2:
	var extent := extent(item_id)
	return Rect2(Vector2(along, y) + extent.position, extent.size)


# The item's outline around its origin, as it's built (x across, y up).
func extent(item_id: String) -> Rect2:
	if _extents.has(item_id):
		return _extents[item_id]
	var item := Decor.get_item(item_id)
	var width := float(item.get("size", [0.6, 0.1])[0])
	var outline := Rect2(-width / 2.0, -0.3, width, 0.6)
	if not item.is_empty() and _room != null and _room.is_inside_tree():
		var built := Decor.build(item)
		built.visible = false
		_room.add_child(built)
		built.global_transform = Transform3D.IDENTITY
		var box := AABB()
		var first := true
		for mesh in built.find_children("*", "VisualInstance3D", true, false):
			var part: AABB = (mesh as VisualInstance3D).global_transform * (mesh as VisualInstance3D).get_aabb()
			box = part if first else box.merge(part)
			first = false
		built.free()
		if not first and box.size.x > 0.01 and box.size.y > 0.01:
			outline = Rect2(box.position.x, box.position.y, box.size.x, box.size.y)
	_extents[item_id] = outline
	return outline


# Where each wall is solid, and what's in front of it, read from the room.
func _collect() -> void:
	if _collected or _room == null or not _room.is_inside_tree():
		return
	_collected = true
	_surfaces.clear()
	_blockers.clear()
	var scene := _room.get_tree().current_scene
	var places := []
	for place_name in ["Furniture", "RestaurantRoom"]:
		var place := scene.find_child(place_name, true, false) if scene != null else null
		if place != null:
			places.append(place)
	var parts := []  # [mesh, box, is a strip of room wall]
	var seen := {}
	for place in places:
		for mesh in (place as Node).find_children("*", "GeometryInstance3D", true, false) + _internal_meshes(place):
			var instance := mesh as GeometryInstance3D
			if instance == null or seen.has(instance.get_instance_id()) or not instance.is_visible_in_tree() or _under_named(instance, ["Outside"]):
				continue
			seen[instance.get_instance_id()] = true
			var box: AABB = instance.global_transform * instance.get_aabb()
			if box.size.length() > 40.0:
				continue
			parts.append([instance, box, _is_wall_strip(instance)])
	for wall in walls():
		var surfaces := []
		var blockers := []
		var ignore: Array = wall.get("ignore", [])
		for record in wall.get("surface", []):
			surfaces.append(Rect2(float(record[0]), float(record[2]), float(record[1]) - float(record[0]), float(record[3]) - float(record[2])))
		var plane := float(wall["plane"])
		var normal_axis := 2 if wall["axis"] == "x" else 0  # The way out of the wall: z for a wall along x.
		var along_axis := 0 if wall["axis"] == "x" else 2
		for part in parts:
			var box: AABB = part[1]
			var front := box.end[normal_axis] - plane
			var back := box.position[normal_axis] - plane
			var span := Rect2(box.position[along_axis], box.position.y, box.size[along_axis], box.size.y)
			if span.end.x < float(wall["lo"]) - 0.5 or span.position.x > float(wall["hi"]) + 0.5:
				continue
			if part[2] and absf(front) < 0.08 and not wall.has("surface"):
				surfaces.append(span)  # This wall's own face.
				continue
			if front < 0.02 or back > DEPTH:
				continue  # Behind the wall, or well out in the room.
			if _under_named(part[0], ignore):
				continue
			if span.size.x > TRIM_LONG and span.position.y > TRIM_FROM:
				continue
			blockers.append(span)
		_surfaces[wall["name"]] = surfaces
		_blockers[wall["name"]] = blockers


# Floor decor standing in front of the wall (it moves, so it's read each time).
func _floor_decor_in_the_way(wall: Dictionary) -> Array:
	var out := []
	if _room == null or not _room.is_inside_tree():
		return out
	var plane := float(wall["plane"])
	var normal_axis := 2 if wall["axis"] == "x" else 0
	var along_axis := 0 if wall["axis"] == "x" else 2
	for child in _room.get_children():
		if not child is Node3D or not (child as Node3D).visible or child.get_meta("wall_decor", false):
			continue
		for mesh in (child as Node).find_children("*", "VisualInstance3D", true, false):
			var box: AABB = (mesh as VisualInstance3D).global_transform * (mesh as VisualInstance3D).get_aabb()
			if box.end[normal_axis] - plane < 0.02 or box.position[normal_axis] - plane > DEPTH:
				continue
			out.append(Rect2(box.position[along_axis], box.position.y, box.size[along_axis], box.size.y))
	return out


# RoomPanel keeps its boxes as internal children, which find_children skips.
func _internal_meshes(place: Node) -> Array:
	var out := []
	for panel in place.find_children("*", "RoomPanel", true, false):
		for child in panel.get_children(true):
			out.append_array(_all_geometry(child))
	if place is RoomPanel:
		for child in place.get_children(true):
			out.append_array(_all_geometry(child))
	return out


func _all_geometry(node: Node) -> Array:
	var out := []
	if node is GeometryInstance3D:
		out.append(node)
	for child in node.get_children(true):
		out.append_array(_all_geometry(child))
	return out


# A plain box of a room wall (not a window in it, not the floor).
func _is_wall_strip(instance: GeometryInstance3D) -> bool:
	if not instance is MeshInstance3D or not (instance as MeshInstance3D).mesh is BoxMesh or not instance.material_override is ShaderMaterial:
		return false
	var node := instance.get_parent()
	while node != null and not node is RoomPanel:
		node = node.get_parent()
	return node != null and (node as RoomPanel).kind == RoomPanel.Kind.WALL


func _under_named(node: Node, names: Array) -> bool:
	if names.is_empty():
		return false
	var at := node
	while at != null:
		if String(at.name) in names:
			return true
		at = at.get_parent()
	return false


# Why `item_id` doesn't fit there (for checks), or "" if it does.
func why_not(item_id: String, wall: Dictionary, along: float, y: float) -> String:
	_collect()
	var rect := _rect(item_id, along, y)
	if rect.position.x < float(wall["lo"]) - 0.001 or rect.end.x > float(wall["hi"]) + 0.001 or rect.position.y < BOTTOM or rect.end.y > TOP:
		return "off the wall %s" % rect
	var surfaces: Array = _surfaces.get(wall["name"], [])
	var inset := rect.grow(-0.03)
	for x in [inset.position.x, inset.get_center().x, inset.end.x]:
		for up in [inset.position.y, inset.get_center().y, inset.end.y]:
			if not surfaces.any(func(s: Rect2): return s.grow(0.005).has_point(Vector2(x, up))):
				return "no wall at (%.2f, %.2f); wall is %s" % [x, up, surfaces]
	for blocker in _blockers.get(wall["name"], []) + _floor_decor_in_the_way(wall):
		if (blocker as Rect2).intersects(rect.grow(GAP)):
			return "in the way: %s" % blocker
	return ""

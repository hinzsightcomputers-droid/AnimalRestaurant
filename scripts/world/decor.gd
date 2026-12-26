# Decor: the rules for decor (data/decor.json): what the shop has today, what
# counts toward the star rating, where things can go, and how an item is built.
# What's owned is in GameState: decor_stored (id -> how many are in storage) and
# decor_placed ({ id, x, z, turn, spot }; spot is a wall_spots index, or -1 on
# the floor). DecorRoom shows what's placed; DecorateMode places it.
# Floor decor goes on the room's grid or out in the yards round the
# restaurant (data/decor.json "yards"; areas()), each its own grid of squares.
class_name Decor
extends RefCounted


# data/decor.json, with the floor grow by what stages knocked through
# (Stages.grown_left): the grid and the paths along the room reach the new
# left wall, and the new tables are kept clear. The stages' own wall spots
# ("stage_wall_spots", each with the stage that builds its wall) go on the end
# of wall_spots, so the spot numbers saved with placed decor never change.
static var _staged: Dictionary = {}
static var _staged_for := ""

static func settings() -> Dictionary:
	var grown := Stages.grown_left()
	var key := "%s/%d" % [grown, GameState.stage]
	if _staged_for != key or _staged.is_empty():
		_staged_for = key
		_staged = GameData.decor.duplicate(true)
		var spots: Array = _staged.get("wall_spots", [])
		for spot in _staged.get("stage_wall_spots", []):
			if int(spot.get("stage", 99)) <= GameState.stage:
				spots.append(spot)
		_staged["wall_spots"] = spots
		_staged["grid"]["min"][0] = float(_staged["grid"]["min"][0]) - grown
		var clear: Array = _staged.get("keep_clear", [])
		for rect in clear:
			if float(rect[0]) <= LEFT_WALL_X:
				rect[0] = float(rect[0]) - grown
		clear.append_array(SeatingLayout.keep_clear(GameState.stage))  # The seating and the walk round it.
		_staged["keep_clear"] = clear
	return _staged


static func items() -> Array:
	return settings().get("items", [])


static func get_item(item_id: String) -> Dictionary:
	for item in items():
		if item["id"] == item_id:
			return item
	return {}


# The chefs already have `decor_id`, in storage or out in the restaurant.
static func owned(decor_id: String) -> bool:
	return int(GameState.decor_stored.get(decor_id, 0)) > 0 or GameState.decor_placed.any(func(p): return p["id"] == decor_id)


# A gift from `from_name`: `decor_id` goes into the decor storage, with the news.
static func give_gift(decor_id: String, from_name: String) -> void:
	var item := get_item(decor_id)
	if item.is_empty():
		push_warning("No decor item %s for %s's gift" % [decor_id, from_name])
		return
	GameState.decor_stored[decor_id] = int(GameState.decor_stored.get(decor_id, 0)) + 1
	GameEvents.announce("%s gave you %s! It's in your decor storage." % [from_name, item.get("name", decor_id)])


# Today's shop: shop_per_day of the items the stars allow, the same all day.
static func stock() -> Array:
	var open := items().filter(func(item): return int(item.get("tier", 1)) <= GameState.stars and not item.get("gift", false))  # Gifts come from people.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(GameState.date)
	for i in range(open.size() - 1, 0, -1):
		var other := rng.randi_range(0, i)
		var swap = open[i]
		open[i] = open[other]
		open[other] = swap
	return open.slice(0, int(settings().get("shop_per_day", 6)))


# The Decor area of the star rating: points by category (each id up to
# max_copies times, each category up to category_cap), plus set_points a full set.
static func score() -> int:
	var copies := {}
	var categories := {}
	for placed in GameState.decor_placed:
		var item := get_item(String(placed.get("id", "")))
		if item.is_empty():
			continue
		var id: String = item["id"]
		copies[id] = int(copies.get(id, 0)) + 1
		if copies[id] <= int(settings().get("max_copies", 2)):
			var category: String = item.get("category", "")
			categories[category] = int(categories.get(category, 0)) + int(item.get("points", 1))
	var total := 0
	for category in categories:
		total += mini(categories[category], int(settings().get("category_cap", 8)))
	for set_name in _set_names():
		var members := items().filter(func(item): return item.get("set", "") == set_name)
		if members.all(func(item): return copies.has(item["id"])):
			total += int(settings().get("set_points", 4))
	return total


# Whether every piece of some set is placed.
static func has_full_set() -> bool:
	var placed := GameState.decor_placed.map(func(p): return p.get("id", ""))
	for set_name in _set_names():
		if items().filter(func(item): return item.get("set", "") == set_name).all(func(item): return item["id"] in placed):
			return true
	return false


# A set's name to show (data/decor.json "set_names", or a catalogue theme's
# set_name), e.g. "Cozy Corner".
static func set_title(set_id: String) -> String:
	return String(settings().get("set_names", {}).get(set_id, set_id.capitalize()))


# [pieces of `set_id` out in the restaurant, pieces in it].
static func set_progress(set_id: String) -> Array:
	var placed := GameState.decor_placed.map(func(p): return p.get("id", ""))
	var members := items().filter(func(item): return item.get("set", "") == set_id)
	return [members.filter(func(item): return item["id"] in placed).size(), members.size()]


# "Cozy Corner set: 2 of 4 out" for an item in a set, else "".
static func set_note(item: Dictionary) -> String:
	var set_id := String(item.get("set", ""))
	if set_id.is_empty():
		return ""
	var progress := set_progress(set_id)
	var template := String(settings().get("set_note", "{set} set: {placed} of {total} out"))
	return template.format({ "set": set_title(set_id), "placed": progress[0], "total": progress[1] })


# After placing: a set with every piece out for the first time is announced
# (once ever: GameState.decor_sets_done).
static func check_sets() -> void:
	for set_id in _set_names():
		if set_id in GameState.decor_sets_done:
			continue
		var progress := set_progress(set_id)
		if int(progress[1]) > 0 and progress[0] == progress[1]:
			GameState.decor_sets_done.append(set_id)
			var template := String(settings().get("set_done", "The {set} set is complete!"))
			GameEvents.announce(template.format({ "set": set_title(set_id), "points": int(settings().get("set_points", 4)) }))


static func _set_names() -> Array:
	var names := []
	for item in items():
		if item.has("set") and not item["set"] in names:
			names.append(item["set"])
	return names


# Where floor decor can go: the room's grid first ("inside"), then each yard
# outside that's there at this stage (data/decor.json "yards": from_stage; a
# yard that "grows": "kitchen" gets narrower as a stage knocks the kitchen
# through to the left). Each is { id, name, min, max, camera, keep_clear,
# paths }: min and max are the middles of its corner squares (on the same
# half-meter squares as the grid), camera where Decorate mode looks from
# while the cursor's there, and keep_clear (rectangles) and paths ([x1, z1,
# x2, z2, width] strips) are kept free like the room's keep_clear.
static var _areas: Array = []
static var _areas_for := ""

static func areas() -> Array:
	var key := "%s/%s/%d/%d" % [Stages.grown_left(), Stages.kitchen_grown_left(), GameState.stage, GameData.decor.get("yards", []).size()]
	if _areas_for == key and not _areas.is_empty():
		return _areas
	_areas_for = key
	var grid: Dictionary = settings()["grid"]
	_areas = [{ "id": "inside", "name": "Inside", "min": Vector2(grid["min"][0], grid["min"][1]), "max": Vector2(grid["max"][0], grid["max"][1]),
		"camera": settings().get("camera", {}), "keep_clear": [], "paths": [] }]
	for yard: Dictionary in GameData.decor.get("yards", []):
		if int(yard.get("from_stage", 1)) > GameState.stage:
			continue
		if BackGarden.has_deck() and yard.has("deck_area"):  # Stage 3's back deck and pond take the old spot.
			yard = yard.merged(yard["deck_area"], true)
			yard.erase("grows")
		var low := Vector2(yard["min"][0], yard["min"][1])
		var high := Vector2(yard["max"][0], yard["max"][1])
		if String(yard.get("grows", "")) == "kitchen":
			high.x -= Stages.kitchen_grown_left()
		if high.x < low.x or high.y < low.y:
			continue
		_areas.append({ "id": String(yard["id"]), "name": String(yard.get("name", yard["id"])), "min": low, "max": high,
			"camera": yard.get("camera", {}), "keep_clear": yard.get("keep_clear", []),
			"paths": yard.get("deck_paths", yard.get("paths", [])) if BackGarden.has_deck() else yard.get("paths", []) })  # (Stage 3's back deck moves the stepping stones.)
	return _areas


# The area `point` is in (its squares, out to their edges, plus `margin`), or {}.
static func area_at(point: Vector2, margin := 0.0) -> Dictionary:
	var half := float(settings()["grid"]["cell"]) * 0.5 + margin
	for area: Dictionary in areas():
		if point.x >= area["min"].x - half and point.x <= area["max"].x + half and point.y >= area["min"].y - half and point.y <= area["max"].y + half:
			return area
	return {}


# The area nearest `point` (the one it's in, if any).
static func nearest_area(point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	for area: Dictionary in areas():
		var distance := point.distance_to(point.clamp(area["min"], area["max"]))
		if distance < best_distance:
			best = area
			best_distance = distance
	return best


# An area's squares: its top-left corner and how many there are each way
# (the room's grid unless another area is given).
static func grid_origin(area: Dictionary = {}) -> Vector2:
	if area.is_empty():
		area = areas()[0]
	return Vector2(area["min"]) - Vector2.ONE * float(settings()["grid"]["cell"]) * 0.5


static func grid_cells(area: Dictionary = {}) -> Vector2i:
	if area.is_empty():
		area = areas()[0]
	var cell := float(settings()["grid"]["cell"])
	return Vector2i(roundi((area["max"].x - area["min"].x) / cell) + 1, roundi((area["max"].y - area["min"].y) / cell) + 1)


# The middle of where `item` goes nearest `point`, in the area it's nearest:
# it always fills whole squares, so a two-square item sits on a line and a
# one-square item in a square.
static func snap(item: Dictionary, point: Vector2, turn: int) -> Vector2:
	var cell := float(settings()["grid"]["cell"])
	var size := footprint(item, turn)
	var area := nearest_area(point)
	var origin := grid_origin(area)
	var cells := grid_cells(area)
	var wide := maxi(roundi(size.x / cell), 1)
	var deep := maxi(roundi(size.y / cell), 1)
	var left := clampi(roundi((point.x - size.x * 0.5 - origin.x) / cell), 0, cells.x - wide)
	var top := clampi(roundi((point.y - size.y * 0.5 - origin.y) / cell), 0, cells.y - deep)
	return origin + Vector2(left * cell + wide * cell * 0.5, top * cell + deep * cell * 0.5)


# Where the cursor goes to be on `item` sitting at `at`: a square, so moving on
# from there goes one square at a time.
static func cursor_on(item: Dictionary, at: Vector2, turn: int) -> Vector2:
	var cell := float(settings()["grid"]["cell"])
	var size := footprint(item, turn)
	var even_x := roundi(size.x / cell) % 2 == 0
	var even_y := roundi(size.y / cell) % 2 == 0
	return at - Vector2(cell * 0.5 if even_x else 0.0, cell * 0.5 if even_y else 0.0)


# Puts loaded floor decor onto the squares. Anything that no longer fits tries
# the squares beside it, then goes back into storage. Wall decor from before
# it could go anywhere (on a numbered spot) goes onto that spot's wall.
static func settle_on_grid() -> void:
	var cell := float(settings()["grid"]["cell"])
	var loaded: Array = GameState.decor_placed
	GameState.decor_placed = []
	for placed in loaded:
		var item := get_item(String(placed.get("id", "")))
		if int(placed.get("spot", -1)) >= 0:
			DecorWalls.from_spot(placed)
		if item.is_empty() or int(placed.get("spot", -1)) >= 0 or DecorWalls.is_on_wall(placed):
			GameState.decor_placed.append(placed)
			continue
		var turn := int(placed.get("turn", 0))
		var wanted := Vector2(float(placed.get("x", 0.0)), float(placed.get("z", 0.0)))
		var settled := false
		for step in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var at := snap(item, wanted + step * cell, turn)
			if fits(item, at, turn):
				placed["x"] = at.x
				placed["z"] = at.y
				GameState.decor_placed.append(placed)
				settled = true
				break
		if not settled:
			GameState.decor_stored[item["id"]] = int(GameState.decor_stored.get(item["id"], 0)) + 1


# Whether `point` is in a keep_clear rectangle (the room's or a yard's), or on a yard's path.
static func kept_clear(point: Vector2) -> bool:
	for rect in settings().get("keep_clear", []):
		if point.x >= rect[0] and point.x <= rect[2] and point.y >= rect[1] and point.y <= rect[3]:
			return true
	for area: Dictionary in areas():
		for rect in area["keep_clear"]:
			if point.x >= rect[0] and point.x <= rect[2] and point.y >= rect[1] and point.y <= rect[3]:
				return true
		for path in area["paths"]:
			var from := Vector2(path[0], path[1])
			var to := Vector2(path[2], path[3])
			if point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to)) <= float(path[4]) * 0.5:
				return true
	return false


# An item's [width, depth] once turned.
static func footprint(item: Dictionary, turn: int) -> Vector2:
	var size: Array = item.get("size", [0.5, 0.5])
	return Vector2(size[1], size[0]) if posmod(turn, 180) == 90 else Vector2(size[0], size[1])


# Whether the footprint of `item` at `point`, turned `turn`, stays out of the
# rectangles and off the decor already placed.
static func fits(item: Dictionary, point: Vector2, turn: int) -> bool:
	var size := footprint(item, turn)
	var area := area_at(point)
	if area.is_empty():
		return false
	var low: Vector2 = area["min"]
	var high: Vector2 = area["max"]
	var edge := float(settings()["grid"]["cell"]) * 0.5
	var half := size * 0.5
	if point.x - half.x < low.x - edge - 0.01 or point.y - half.y < low.y - edge - 0.01 or point.x + half.x > high.x + edge + 0.01 or point.y + half.y > high.y + edge + 0.01:
		return false
	for corner in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(-half.x, half.y), Vector2(half.x, half.y), Vector2.ZERO]:
		if kept_clear(point + corner * 0.98):
			return false
	var mine := Rect2(point - half, size).grow(-0.01)
	for placed in GameState.decor_placed:
		if int(placed.get("spot", -1)) >= 0:
			continue
		var other := get_item(String(placed["id"]))
		if other.is_empty():
			continue
		var other_size := footprint(other, int(placed.get("turn", 0)))
		var at := Vector2(float(placed["x"]), float(placed["z"]))
		if mine.intersects(Rect2(at - other_size * 0.5, other_size)):
			return false
	return true


static func spot_taken(spot: int) -> bool:
	return GameState.decor_placed.any(func(placed): return int(placed.get("spot", -1)) == spot)


# Spots on the dining room's left wall move out with it when a stage knocks it
# through (Stages.grown_left), and spots on the kitchen's left wall with that
# (Stages.kitchen_grown_left). A stage's own spots are where its wall is already.
const LEFT_WALL_X := -6.5

static func spot_position(spot: int) -> Vector3:
	var info: Dictionary = settings().get("wall_spots", [])[spot]
	var at: Array = info["at"]
	var x := float(at[0])
	var z := float(at[2])
	if not info.has("stage"):
		if x < LEFT_WALL_X:
			x -= Stages.grown_left()
		elif _on_kitchen_left_wall(x, z):
			x -= Stages.kitchen_grown_left()
	return Vector3(x, at[1], z)


static func _on_kitchen_left_wall(x: float, z: float) -> bool:
	return x > StageLayout.KITCHEN_LEFT - 0.2 and x < StageLayout.AGAINST_KITCHEN_WALL.y and z < StageLayout.KITCHEN_FRONT and z > StageLayout.KITCHEN_BACK


static func spot_turn(spot: int) -> int:
	return int(settings().get("wall_spots", [])[spot].get("turn", 0))


# The item's look: its parts under a new node, bottom middle at the node.
static func build(item: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = String(item.get("id", "Decor"))
	for part in item.get("parts", []):
		var at: Array = part.get("at", [0, 0, 0])
		var position := Vector3(at[0], at[1], at[2])
		if part.has("model"):
			var size: Array = part.get("size", [0, 0, 0])
			var fit := ModelFit.place(String(part["model"]), root, position, Vector3(size[0], size[1], size[2]))
			if fit == null:
				push_warning("Decor model not found: %s" % part["model"])
			else:
				fit.tilt_degrees = float(part.get("tilt", 0.0))
				fit.max_depth = float(part.get("max_depth", 0.0))
			continue
		var mesh_node := MeshInstance3D.new()
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(String(part.get("color", "#ffffff")))
		if part.has("box"):
			var box := BoxMesh.new()
			box.size = Vector3(part["box"][0], part["box"][1], part["box"][2])
			box.material = material
			mesh_node.mesh = box
			position.y += box.size.y * 0.5
		else:
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = part["cylinder"][0]
			cylinder.bottom_radius = part["cylinder"][0]
			cylinder.height = part["cylinder"][1]
			cylinder.material = material
			mesh_node.mesh = cylinder
			position.y += cylinder.height * 0.5
		mesh_node.position = position
		root.add_child(mesh_node)
	if item.get("meshy", false):
		root.ready.connect(ToonStyle.apply_bare.bind(root), CONNECT_ONE_SHOT)  # Meshy models get the soft toon look, without the outline (it speckles their dense meshes).
	return root

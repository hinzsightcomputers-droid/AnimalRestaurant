# StageLayout: builds what the restaurant's stages change in the room, when
# the main scene loads (RestaurantGrounds calls it first thing, so the walls it
# adds get the right render layers). Stage 2 knocks the dining room through to
# the left (Stages.grown_left meters): the left wall moves out, and the back
# and front walls, the floor and new tables fill the strip. Decor spots on the
# left wall move with it (Decor.spot_position), and RestaurantGrounds.outdoors
# counts the strip as indoors. Stage 3 knocks the kitchen through to the left
# (Stages.kitchen_grown_left) the same way: its left wall, the counters and
# shelves along it step out, the back wall and the tiles carry on, and the
# stage's "kitchen" stations (a second freezer, another board) stand in the
# new strip.
class_name StageLayout
extends RefCounted

const TABLE_SCENE := "res://scenes/furniture/table.tscn"
const CHAIR_SCENE := "res://scenes/furniture/chair.tscn"
const LAMP_SCENE := "res://scenes/style/pendant_lamp.tscn"
const LAMP_HEIGHT := 3.0  # As PendantLamp1-4 over the first tables.
const DINING_LEFT := -7.15   # The dining room's left wall before any stage...
const DINING_BACK := -5.15   # ...and its back and front walls.
const DINING_FRONT := 5.15
const WALL_THICK := 0.3
const CHAIR_FROM_TABLE := 1.1  # Chairs either side of a table, as in the main scene.
const TREE_REACH := 3.3  # How far a yard tree's branches spread from its trunk (the oaks are about 6 m across).
const AGAINST_LEFT_WALL := -6.0  # Furniture and plants left of this stand against the left wall, and move out with it.
const KITCHEN_LEFT := 0.85   # The kitchen's left wall before any stage...
const KITCHEN_BACK := -11.45  # ...its back wall...
const KITCHEN_FRONT := -5.15  # ...and the dining room's back wall in front of it.
const AGAINST_KITCHEN_WALL := Vector2(0.85, 1.8)  # Kitchen furniture and shelves with x in here stand against its left wall.


static func apply(main: Node) -> void:
	var room := main.get_node_or_null("RestaurantRoom") as Node3D
	if room == null:
		return
	_grow_dining(main, room)
	_grow_kitchen(main, room)


static func _grow_dining(main: Node, room: Node3D) -> void:
	var grow := Stages.grown_left()
	if grow <= 0.0:
		return
	var left := DINING_LEFT - grow
	var left_wall := room.get_node_or_null("Walls/LeftWall") as Node3D
	if left_wall != null:
		left_wall.position.x = left
	_add_wall(room.get_node("Walls"), "BackWallStage", Vector3((DINING_LEFT + left) / 2.0, 0.0, DINING_BACK), grow, 3.0, Vector3.FORWARD)
	var front := room.get_node_or_null("Walls/FrontWall") as Node3D
	if front != null:  # The front wall is low from inside (see RestaurantGrounds), so its new stretch is too.
		_add_wall(front, "PiecesStage", Vector3((DINING_LEFT + left) / 2.0, 0.0, 0.0), grow, 0.6, Vector3.BACK, 3.0)
	_add_floor(room, left, grow)
	var furniture := main.get_node_or_null("Furniture")
	for group in [furniture, room.get_node_or_null("Decor")]:
		if group != null:
			for child in group.get_children():
				if child is Node3D and (child as Node3D).position.x < AGAINST_LEFT_WALL:
					(child as Node3D).position.x -= grow
	_clear_yard(room.get_node_or_null("Outside"), left)
	if furniture != null:
		for stage in range(2, GameState.stage + 1):
			for table in Stages.info(stage).get("tables", []):
				_add_table(furniture, table)
				_add_lamp(main.get_node_or_null("Lamps"), table)


# The kitchen knocked through to the left by Stages.kitchen_grown_left.
static func _grow_kitchen(main: Node, room: Node3D) -> void:
	var grow := Stages.kitchen_grown_left()
	var kitchen := room.get_node_or_null("Kitchen") as Node3D
	if grow <= 0.0 or kitchen == null:
		return
	var left := KITCHEN_LEFT - grow
	var middle_z := (KITCHEN_BACK + KITCHEN_FRONT) / 2.0
	var left_wall := kitchen.get_node_or_null("LeftWall") as Node3D
	if left_wall != null:
		left_wall.position.x = left
	_add_wall(kitchen, "BackWallStage", Vector3(KITCHEN_LEFT - 0.15 - grow / 2.0, 0.0, KITCHEN_BACK), grow, 3.0, Vector3.FORWARD)
	# The dining room's back wall now has kitchen behind it: plain on that side too.
	var lining := RoomPanel.new()
	lining.name = "KitchenLiningStage"
	lining.size = Vector3(grow, 3.0, 0.04)
	lining.position = Vector3(KITCHEN_LEFT - 0.15 - grow / 2.0, 0.0, KITCHEN_FRONT - WALL_THICK / 2.0 - 0.03)
	kitchen.add_child(lining)
	var floor_body := StaticBody3D.new()
	floor_body.name = "FloorStage"
	var width := grow + 0.15
	floor_body.position = Vector3(left - 0.15 + width / 2.0, -0.1, middle_z)
	kitchen.add_child(floor_body)
	var tiles := RoomPanel.new()
	tiles.kind = RoomPanel.Kind.FLOOR
	tiles.kitchen_tiles = true
	tiles.size = Vector3(width, 0.2, KITCHEN_FRONT - KITCHEN_BACK)
	tiles.position.y = -0.1
	floor_body.add_child(tiles)
	var floor_shape := BoxShape3D.new()
	floor_shape.size = tiles.size
	var floor_collision := CollisionShape3D.new()
	floor_collision.shape = floor_shape
	floor_body.add_child(floor_collision)
	var light := kitchen.get_node_or_null("Light") as OmniLight3D
	if light != null:  # A second one over the new strip, the same.
		var more := light.duplicate() as OmniLight3D
		more.name = "LightStage"
		more.position.x = left + grow / 2.0
		kitchen.add_child(more)
	# What stood against the old wall steps out with it.
	var decor := room.get_node_or_null("Decor")
	for group in [main.get_node_or_null("Furniture"), decor, kitchen.get_node_or_null("Cozy")]:
		if group == null:
			continue
		for child in group.get_children():
			var node := child as Node3D
			if node != null and node.position.z < KITCHEN_FRONT - 0.3 and node.position.z > KITCHEN_BACK and node.position.x > AGAINST_KITCHEN_WALL.x and node.position.x < AGAINST_KITCHEN_WALL.y:
				node.position.x -= grow
	var runner := kitchen.get_node_or_null("Cozy/Runner") as Node3D
	if runner != null:  # The rug down the kitchen stays in the middle of the walk.
		runner.position.x -= grow / 2.0
	# Yard scenery the kitchen now covers goes.
	var outside := room.get_node_or_null("Outside")
	if outside != null:
		for child in outside.get_children():
			var plant := child as Node3D
			if plant != null and plant.position.x > left - 0.8 and plant.position.x < KITCHEN_LEFT + 0.2 and plant.position.z > KITCHEN_BACK - 0.3 and plant.position.z < KITCHEN_FRONT:
				plant.visible = false
				plant.process_mode = Node.PROCESS_MODE_DISABLED
	var furniture := main.get_node_or_null("Furniture")
	if furniture != null:
		for stage in range(2, GameState.stage + 1):
			for record in Stages.info(stage).get("kitchen", []):
				_add_station(main, furniture, record)


# A kitchen station a stage adds: { scene, name, at: [x, z], facing (degrees: 0 faces the room from the back wall) }.
static func _add_station(main: Node, furniture: Node, record: Dictionary) -> void:
	var path := String(record.get("scene", ""))
	if not ResourceLoader.exists(path):
		push_warning("A stage's kitchen station needs a scene: %s" % path)
		return
	var station := (load(path) as PackedScene).instantiate() as Node3D
	station.name = String(record.get("name", "StationStage"))
	var at: Array = record.get("at", [0.0, 0.0])
	station.position = Vector3(float(at[0]), 0.0, float(at[1]))
	station.rotation.y = deg_to_rad(float(record.get("facing", 0.0)))
	if "order_board" in station:
		station.set("order_board", main.get_node_or_null("OrderBoard"))
	if "view_manager" in station:
		station.set("view_manager", main.get_node_or_null("Views"))
	furniture.add_child(station)


# A stretch of plain wall `width` wide and `height` tall (solid to
# `solid_height`), its bottom middle at `at` in `parent`'s terms, its brick
# side facing `outside`.
static func _add_wall(parent: Node, wall_name: String, at: Vector3, width: float, height: float, outside: Vector3, solid_height := -1.0) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.position = at
	parent.add_child(body)
	var panel := RoomPanel.new()
	panel.size = Vector3(width, height, WALL_THICK)
	panel.outside = outside
	body.add_child(panel)
	var shape := BoxShape3D.new()
	var solid := solid_height if solid_height > 0.0 else height
	shape.size = Vector3(width, solid, WALL_THICK)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = solid / 2.0
	body.add_child(collision)


# Floor for the new strip, the dining floor carried on.
static func _add_floor(room: Node3D, left: float, grow: float) -> void:
	var body := StaticBody3D.new()
	body.name = "FloorStage"
	var width := grow + 0.3
	body.position = Vector3(left + width / 2.0 - 0.15, -0.1, 0.0)
	room.add_child(body)
	var panel := RoomPanel.new()
	panel.kind = RoomPanel.Kind.FLOOR
	panel.size = Vector3(width, 0.2, DINING_FRONT - DINING_BACK)
	panel.position.y = -0.1  # Its top level with the floor.
	body.add_child(panel)
	var shape := BoxShape3D.new()
	shape.size = panel.size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)


# A table with a chair either side (as Table1-4 in the main scene).
static func _add_table(furniture: Node, record: Dictionary) -> void:
	var at: Array = record.get("at", [0.0, 0.0])
	var table := (load(TABLE_SCENE) as PackedScene).instantiate() as DiningTable
	table.name = "TableStage_%s" % record.get("spot", "new")
	table.spot = String(record.get("spot", ""))
	table.position = Vector3(float(at[0]), 0.0, float(at[1]))
	furniture.add_child(table)
	for side in [-1.0, 1.0]:
		var chair := (load(CHAIR_SCENE) as PackedScene).instantiate()
		chair.name = "%s%s" % [table.name, "Left" if side < 0.0 else "Right"]
		chair.set("table", table)
		chair.position = table.position + Vector3(side * CHAIR_FROM_TABLE, 0.0, 0.0)
		chair.rotation.y = deg_to_rad(-90.0 if side < 0.0 else 90.0)  # Facing the table, as Chair1Left/Right.
		furniture.add_child(chair)


# The yard scenery the room has grown over (bushes, rocks, a tree outside the
# old left wall) steps out the same distance; a tree would land in the
# neighbour's house there, so it goes.
static func _clear_yard(outside: Node, left: float) -> void:
	if outside == null:
		return
	var grow := DINING_LEFT - left
	for child in outside.get_children():
		var plant := child as Node3D
		if plant == null:
			continue
		var at := plant.position
		if at.x > left - 1.3 and at.x < DINING_LEFT + 0.2 and at.z > DINING_BACK - 0.3 and at.z < DINING_FRONT + 0.3:
			if String(plant.name).begins_with("Tree"):
				plant.visible = false
				plant.process_mode = Node.PROCESS_MODE_DISABLED
			else:
				plant.position.x -= grow
		elif String(plant.name).begins_with("Tree") and at.x < DINING_LEFT + 0.2 and at.x > left - TREE_REACH and at.z > DINING_BACK - TREE_REACH and at.z < DINING_FRONT + TREE_REACH:
			plant.position.x -= grow  # Its branches would reach in over the new walls: it steps back with them.


# A pendant lamp over a new table, like the ones over the first four.
static func _add_lamp(lamps: Node, record: Dictionary) -> void:
	if lamps == null or not ResourceLoader.exists(LAMP_SCENE):
		return
	var at: Array = record.get("at", [0.0, 0.0])
	var lamp := (load(LAMP_SCENE) as PackedScene).instantiate() as Node3D
	lamp.name = "PendantLampStage_%s" % record.get("spot", "new")
	lamp.position = Vector3(float(at[0]), LAMP_HEIGHT, float(at[1]))
	lamps.add_child(lamp)

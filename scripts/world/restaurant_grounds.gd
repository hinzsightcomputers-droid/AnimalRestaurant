# RestaurantGrounds: the outdoors the chefs can walk around after hours, and
# the doors to it. Builds solid ground outside, an invisible fence around the
# grounds (the street and the trees past it stay scenery), the back door (a
# door in the dining room's back wall that swings open), the front doorway,
# and the open/closed sign by the front door. During service the doors keep
# the chefs in (customers walk through as always); once the day's done
# (DayCycle.doors_open) they're open. The sign flips with the day, and once
# 5 AM has been it opens up for the new day.
class_name RestaurantGrounds
extends Node3D

const FRONT_DOOR := Vector3(5.0, 0.0, 5.15)   # The gap in the front wall.
const FRONT_DOOR_WIDTH := 1.4
const BACK_DOOR := Vector3(-3.3, 0.0, -5.15)  # The doorway in the dining room's back wall.
const BACK_DOOR_WIDTH := 1.2
const DOOR_MODEL := "res://design/restaurant/kitchen_door.glb"  # Meshy (design/restaurant).
const DOOR_SIZE := Vector3(1.1, 0.0, 0.0)  # Fit by width; it keeps its proportions.
const DOOR_OPEN_DEGREES := 95.0  # Swings out, away from the room.
# The grounds: walkable ground and the fence around them (x and z, meters).
const GROUNDS_MIN := Vector2(-22.0, -20.0)
const GROUNDS_MAX := Vector2(22.0, 10.6)   # Up to the curb; wide enough for the regulars' houses either side.
const SIGN_SPOT := Vector3(3.9, 0.0, 5.75)  # Outside, just left of the front door.
const TALL_FRONT_LAYER := 15  # Render layers: the full-height front wall, for views outside...
const LOW_FRONT_LAYER := 16   # ...and the room's low one, for views inside.
const SIDE_WALL_LAYER := 18   # The right-hand walls, hidden from inside views when the camera looks in over them (CameraRig.VIEW_YAW).
const SIDE_WALLS := ["RestaurantRoom/Walls/RightWall", "RestaurantRoom/Kitchen/RightWall"]
# Inside the restaurant (x and z): the dining room, then the kitchen (before
# any stage: outdoors() adds what Stages.grown_left and kitchen_grown_left
# knocked through).
const INDOORS: Array[Rect2] = [Rect2(-7.15, -5.15, 14.3, 10.3), Rect2(0.85, -11.45, 6.3, 6.3)]

@export var day_manager: DayManager

var _barriers: Array[CollisionShape3D] = []  # One per door: solid during service.
var _back_door_hinge: Node3D
var _sign_board: Node3D
var _sign_open := false
var _name_board: Node3D          # The carved name sign over the front door, with the stars under it.
var _shown_stars := -1
var _doors_open := false


func _ready() -> void:
	StageLayout.apply(get_parent())  # First: the walls a stage adds get their layers below.
	_build_ground()
	_build_fence()
	_barriers.append(_door_barrier(FRONT_DOOR, FRONT_DOOR_WIDTH))
	_barriers.append(_door_barrier(BACK_DOOR, BACK_DOOR_WIDTH))
	_build_back_door()
	_build_sign()
	_build_tall_front_wall()
	_build_cottage()
	HolidayDecor.build(self)  # Dressed for the holiday, in its season.
	_refresh(true)


func _process(_delta: float) -> void:
	_refresh(false)


# Doors and sign to match the day (at once on the first call).
func _refresh(instant: bool) -> void:
	var doors_open := DayCycle.doors_open()
	if doors_open != _doors_open or instant:
		_doors_open = doors_open
		for barrier in _barriers:
			barrier.disabled = doors_open
		if SeatingLayout.for_stage(GameState.stage).has("patio"):
			_barriers[0].disabled = true  # The front door: chefs serve the patio out there (stage 3).
		var deck := SeatingLayout.for_stage(GameState.stage).has("back_deck")
		if deck:
			_barriers[1].disabled = true  # The back door: out to the deck's tables (stage 3), so it stands open.
		var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tween.tween_property(_back_door_hinge, "rotation:y", deg_to_rad(DOOR_OPEN_DEGREES) if doors_open or deck else 0.0, 0.01 if instant else 0.7)
	if _name_board != null and GameState.stars != _shown_stars:  # A star just earned shows on the sign.
		_shown_stars = GameState.stars
		CottageDressing.sign_stars(_name_board, _shown_stars)
		_put_on_layer(_name_board, TALL_FRONT_LAYER)  # Outdoor views only, like the rest of the cottage.
	var sign_open := DayCycle.is_open()
	if sign_open != _sign_open or instant:
		_sign_open = sign_open
		_paint_sign(instant)


func _build_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	for rect in walk_rects():
		var grown := rect.grow(2.0)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(grown.size.x, 0.2, grown.size.y)
		shape.shape = box
		shape.position = Vector3(grown.get_center().x, -0.1, grown.get_center().y)
		body.add_child(shape)
	add_child(body)


# An invisible fence round the grounds and the places past them, open where they meet.
func _build_fence() -> void:
	var body := StaticBody3D.new()
	body.name = "Fence"
	for wall in fence_walls(walk_rects()):
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(wall.size.x, 0.3), 3.0, maxf(wall.size.y, 0.3))
		shape.shape = box
		shape.position = Vector3(wall.get_center().x, 1.5, wall.get_center().y)
		body.add_child(shape)
	add_child(body)


# Everywhere the chefs can walk outside (x, z): the grounds, then the pond,
# the woods and their trails (OutdoorAreas).
static func walk_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = [Rect2(GROUNDS_MIN, GROUNDS_MAX - GROUNDS_MIN)]
	rects.append_array(OutdoorAreas.walk_rects())
	rects.append_array(Cafe.walk_rects())  # Across the street to the café.
	return rects


# The fence round a set of rects: each rect's sides, less the stretches where
# another rect carries on past them. Each wall a thin rect (x, z), zero thick.
static func fence_walls(rects: Array[Rect2]) -> Array[Rect2]:
	const PROBE := 0.05
	var walls: Array[Rect2] = []
	for rect in rects:
		for side in [[rect.position, Vector2(rect.end.x, rect.position.y), Vector2(0.0, -PROBE)],
				[Vector2(rect.position.x, rect.end.y), rect.end, Vector2(0.0, PROBE)],
				[rect.position, Vector2(rect.position.x, rect.end.y), Vector2(-PROBE, 0.0)],
				[Vector2(rect.end.x, rect.position.y), rect.end, Vector2(PROBE, 0.0)]]:
			var from: Vector2 = side[0]
			var to: Vector2 = side[1]
			var length := from.distance_to(to)
			# Walk the side in short steps, keeping the stretches with nothing past them.
			var steps := maxi(ceili(length / 0.1), 1)
			var open_from := -1.0
			for i in steps + 1:
				var t := float(i) / steps
				var probe: Vector2 = from.lerp(to, minf(t + 0.5 / steps, 1.0)) + side[2]
				var covered := i == steps
				if not covered:
					for other in rects:
						if other != rect and other.has_point(probe):
							covered = true
							break
				if not covered and open_from < 0.0:
					open_from = t
				elif covered and open_from >= 0.0:
					var a := from.lerp(to, open_from)
					var b := from.lerp(to, t)
					walls.append(Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs()))
					open_from = -1.0
	return walls


# An invisible wall across a doorway, for while the chefs should stay in.
func _door_barrier(at: Vector3, width: float) -> CollisionShape3D:
	var body := StaticBody3D.new()
	body.name = "DoorBarrier"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, 3.0, 0.3)
	shape.shape = box
	shape.position = at + Vector3(0.0, 1.5, 0.0)
	body.add_child(shape)
	add_child(body)
	return shape


# A door hung on the left of the back doorway, swinging out into the yard.
func _build_back_door() -> void:
	_back_door_hinge = Node3D.new()
	_back_door_hinge.name = "BackDoor"
	_back_door_hinge.position = BACK_DOOR + Vector3(-DOOR_SIZE.x / 2.0, 0.0, 0.0)
	add_child(_back_door_hinge)
	var door := ModelFit.place(DOOR_MODEL, _back_door_hinge, Vector3(DOOR_SIZE.x / 2.0, 0.0, 0.0), DOOR_SIZE)
	if door != null:
		door.max_depth = 0.1
		ToonStyle.apply_bare(door)


# A little board on a post, with OPEN or CLOSED on both faces.
func _build_sign() -> void:
	var spot := Node3D.new()
	spot.name = "OpenSign"
	spot.position = SIGN_SPOT
	add_child(spot)
	var post := MeshInstance3D.new()
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.08, 1.2, 0.08)
	post.mesh = post_mesh
	post.position.y = 0.6
	post.material_override = _material(Color(0.36, 0.25, 0.17))
	spot.add_child(post)
	_sign_board = Node3D.new()
	_sign_board.position.y = 1.35
	spot.add_child(_sign_board)
	var board := MeshInstance3D.new()
	var board_mesh := BoxMesh.new()
	board_mesh.size = Vector3(0.9, 0.42, 0.05)
	board.mesh = board_mesh
	board.material_override = _material(Color(0.95, 0.9, 0.78))
	_sign_board.add_child(board)
	for facing in [1.0, -1.0]:
		var label := Label3D.new()
		label.name = "Front" if facing > 0.0 else "Back"
		label.font_size = 64
		label.pixel_size = 0.004
		label.outline_size = 0
		label.position.z = 0.03 * facing
		label.rotation.y = 0.0 if facing > 0.0 else PI
		_sign_board.add_child(label)
	var interactable := Interactable.new()
	interactable.prompt_for_player = func(_player_index: int) -> String:
		return "Open up for a new day" if DayCycle.is_new_day_waiting() else ""
	interactable.interacted.connect(func(_player_index: int):
		if day_manager != null:
			day_manager.start_next_day())
	spot.add_child(interactable)


# OPEN in green or CLOSED in red, flipping the board over unless `instant`.
func _paint_sign(instant: bool) -> void:
	for label in _sign_board.get_children():
		if label is Label3D:
			label.text = "OPEN" if _sign_open else "CLOSED"
			label.modulate = Color(0.2, 0.6, 0.25) if _sign_open else Color(0.8, 0.2, 0.18)
	if instant:
		return
	var tween := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_sign_board.rotation.x = 0.0
	tween.tween_property(_sign_board, "rotation:x", TAU, 0.6)
	tween.tween_callback(func(): _sign_board.rotation.x = 0.0)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material


# The front wall at full height, with windows and a lintel over the doorway,
# for the views of chefs who are outside (the room's own front wall is low, so
# the camera can see in from the front). Each wall is on its own render layer
# and CameraRig shows one or the other.
func _build_tall_front_wall() -> void:
	var tall := Node3D.new()
	tall.name = "TallFrontWall"
	add_child(tall)
	var left_end := -7.3 - Stages.grown_left()
	var door_left := FRONT_DOOR.x - FRONT_DOOR_WIDTH / 2.0
	var door_right := FRONT_DOOR.x + FRONT_DOOR_WIDTH / 2.0
	var windows := 4 + roundi(Stages.grown_left() / 3.0)  # About 3 m a window, as before a stage.
	var side_x := StageLayout.side_door()
	if not is_nan(side_x):  # Stage 3's doorway onto the patio: wall, the doorway with a lintel, then the windows.
		var side_left := side_x - StageLayout.SIDE_DOOR_WIDTH / 2.0
		var side_right := side_x + StageLayout.SIDE_DOOR_WIDTH / 2.0
		_front_panel(tall, Vector3((left_end + side_left) / 2.0, 0.0, FRONT_DOOR.z), Vector3(side_left - left_end, 3.0, 0.32))
		_front_panel(tall, Vector3(side_x, 2.2, FRONT_DOOR.z), Vector3(StageLayout.SIDE_DOOR_WIDTH, 0.8, 0.32))
		left_end = side_right
	_front_panel(tall, Vector3((left_end + door_left) / 2.0, 0.0, FRONT_DOOR.z), Vector3(door_left - left_end, 3.0, 0.32), windows)
	_front_panel(tall, Vector3((door_right + 7.3) / 2.0, 0.0, FRONT_DOOR.z), Vector3(7.3 - door_right, 3.0, 0.32))
	_front_panel(tall, FRONT_DOOR + Vector3(0.0, 2.2, 0.0), Vector3(FRONT_DOOR_WIDTH, 0.8, 0.32))  # Over the doorway.
	_put_on_layer(tall, TALL_FRONT_LAYER)
	var low := get_parent().get_node_or_null("RestaurantRoom/Walls/FrontWall")
	if low != null:
		_put_on_layer(low, LOW_FRONT_LAYER)
	for path in SIDE_WALLS:
		var side := get_parent().get_node_or_null(path)
		if side != null:
			_put_on_layer(side, SIDE_WALL_LAYER)


# The restaurant's outside as a woodland cottage (CottageDressing): a roof
# over the dining room and the kitchen with a smoking chimney, the carved sign
# over the door, striped awnings, lanterns, flower boxes under the windows,
# barrels of flowers, a chalkboard and ivy. Only outdoor views see it (the
# tall front wall's layer), so it never gets between the camera and the room.
func _build_cottage() -> void:
	var cottage := Node3D.new()
	cottage.name = "Cottage"
	add_child(cottage)
	var grow := Stages.grown_left()
	var left_end := -7.3 - grow
	var face := FRONT_DOOR.z + 0.16
	var door_left := FRONT_DOOR.x - FRONT_DOOR_WIDTH / 2.0
	var windows := 4 + roundi(grow / 3.0)  # As _build_tall_front_wall.
	var side_door := StageLayout.side_door()
	var wall_end := left_end
	if not is_nan(side_door):  # The windows start past stage 3's side doorway, which gets an awning and a lantern of its own.
		left_end = side_door + StageLayout.SIDE_DOOR_WIDTH / 2.0
		CottageDressing.awning(cottage, Vector3(side_door, 2.88, face), StageLayout.SIDE_DOOR_WIDTH + 0.5, 0.7, 0.36)
		CottageDressing.lantern(cottage, Vector3(left_end + 0.3, 2.05, face))
	var step := (door_left - left_end) / windows
	for i in windows:
		var middle := left_end + (i + 0.5) * step
		CottageDressing.flower_box(cottage, Vector3(middle, RoomPanel.SILL - 0.14, face), 1.3)
		CottageDressing.awning(cottage, Vector3(middle, RoomPanel.HEAD + 0.38, face), 1.7, 0.55, 0.32)
	CottageDressing.awning(cottage, Vector3(FRONT_DOOR.x, 2.88, face), 2.1, 0.85, 0.4)
	var board := CottageDressing.sign_board(cottage, Vector3(FRONT_DOOR.x, 3.48, face + 0.42),
		GameState.restaurant_name if not GameState.restaurant_name.is_empty() else "Dinner Time", 2.6, Color(GameState.restaurant_color))
	board.rotation.x = -0.12
	_name_board = board
	for side in [-1.0, 1.0]:
		CottageDressing.lantern(cottage, Vector3(FRONT_DOOR.x + side * (FRONT_DOOR_WIDTH / 2.0 + 0.35), 2.05, face))
	CottageDressing.flower_barrel(cottage, Vector3(FRONT_DOOR.x + 1.55, 0.0, face + 0.5))
	if is_nan(side_door):  # (By the side doorway it would stand in the way.)
		CottageDressing.flower_barrel(cottage, Vector3(left_end + 0.7, 0.0, face + 0.5))
	CottageDressing.chalkboard(cottage, Vector3(FRONT_DOOR.x + 2.1, 0.0, face + 1.1), -0.5)
	CottageDressing.ivy(cottage, Vector3(wall_end + 0.05, 0.0, face), 2.7, 3)
	CottageDressing.ivy(cottage, Vector3(7.2, 0.0, face), 2.5, 7)
	CottageDressing.ivy(cottage, Vector3(door_left - 0.35, 0.0, face), 2.0, 11)
	var top := 3.0
	CottageDressing.roof(cottage, Vector3((wall_end + 7.3) / 2.0, top, 0.0), Vector2(7.3 - wall_end, 10.6), 2.0)
	var kitchen_grow := Stages.kitchen_grown_left()
	CottageDressing.roof(cottage, Vector3(4.0 - kitchen_grow / 2.0, top, -8.4), Vector2(6.6 + kitchen_grow, 6.4), 1.5, true)
	CottageDressing.chimney(cottage, Vector3(wall_end + 3.0, top + 0.6, -2.6), 1.7)
	_put_on_layer(cottage, TALL_FRONT_LAYER)


func _front_panel(parent: Node3D, at: Vector3, box: Vector3, windows := 0) -> void:
	var panel := RoomPanel.new()
	panel.position = at
	panel.size = box
	panel.outside = Vector3.BACK
	panel.windows = windows
	parent.add_child(panel)


# Every mesh under `node` only on render layer `layer`, and the tall one casts no shadow into the room.
static func _put_on_layer(node: Node, layer: int) -> void:
	for mesh in node.find_children("*", "VisualInstance3D", true, false):
		(mesh as VisualInstance3D).layers = 1 << (layer - 1)
		if layer == TALL_FRONT_LAYER and mesh is GeometryInstance3D:
			(mesh as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# Whether a point's outdoors (not in the dining room or the kitchen).
static func outdoors(point: Vector3) -> bool:
	var grown := Stages.grown_left()
	var kitchen_grown := Stages.kitchen_grown_left()
	for area: Rect2 in INDOORS:
		if grown > 0.0 and area == INDOORS[0]:
			area = Rect2(area.position.x - grown, area.position.y, area.size.x + grown, area.size.y)
		elif kitchen_grown > 0.0 and area == INDOORS[1]:
			area = Rect2(area.position.x - kitchen_grown, area.position.y, area.size.x + kitchen_grown, area.size.y)
		if area.has_point(Vector2(point.x, point.z)):
			return false
	return true

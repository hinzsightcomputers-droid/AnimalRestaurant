# DecorRoom: shows the decor that's placed in the restaurant (GameState.decor_placed).
# Floor decor is solid to the chefs (a box its footprint, as tall as it is),
# except what's flat or low enough to step over (a rug: under SOLID_FROM) and
# anything marked "walk_through". Customers and staff walk their own lanes,
# which the rules in Decor keep clear.
class_name DecorRoom
extends Node3D

const GROUP := "decor_room"
const SOLID_FROM := 0.25   # Floor decor this tall or more is solid.
const SOLID_INSET := 0.05  # The solid box is this much in from the footprint each side, so chefs can brush past.

static var _heights := {}  # Item id -> how tall it's built.

var _stations: Array[Node3D] = []
var walls := DecorWalls.new(self)  # Where wall decor can hang.


func _ready() -> void:
	add_to_group(GROUP)
	refresh()


# Finds the stations for can_go(): call before moving anything.
func collect_stations() -> void:
	walls.invalidate()
	_stations.clear()
	_add_stations(get_tree().current_scene)


func _add_stations(node: Node) -> void:
	if node is Station:
		_stations.append(node)
	for child in node.get_children():
		_add_stations(child)


# Whether floor decor can go at `point`: it fits, it's clear of the stations,
# and it isn't in the furniture.
func can_go(item: Dictionary, point: Vector2, turn: int) -> bool:
	if not Decor.fits(item, point, turn):
		return false
	for station in _stations:
		if Vector2(station.global_position.x, station.global_position.z).distance_to(point) < float(Decor.settings().get("station_gap", 1.1)):
			return false
	var size := Decor.footprint(item, turn)
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 1.6, size.y)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = Transform3D(Basis.IDENTITY, Vector3(point.x, 0.9, point.y))
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 16):
		if not hit["collider"] is CharacterBody3D or hit["collider"] is Player:  # (Not on a chef: it's solid, they'd be stuck in it.)
			return false
	return true


func refresh() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for placed in GameState.decor_placed:
		var item := Decor.get_item(String(placed.get("id", "")))
		if item.is_empty():
			continue  # Taken out of data/decor.json.
		var node := Decor.build(item)
		add_child(node)
		var spot := int(placed.get("spot", -1))
		if DecorWalls.is_on_wall(placed):
			node.position = DecorWalls.placed_position(placed)
			node.rotation_degrees.y = DecorWalls.placed_turn(placed)
			node.set_meta("wall_decor", true)
		elif spot >= 0:
			node.position = Decor.spot_position(spot)
			node.rotation_degrees.y = Decor.spot_turn(spot)
			node.set_meta("wall_decor", true)
		else:
			node.position = Vector3(float(placed["x"]), 0.0, float(placed["z"]))
			node.rotation_degrees.y = int(placed.get("turn", 0))
			_make_solid(node, item)


# A box the chefs bump into, unless it's flat or low.
func _make_solid(node: Node3D, item: Dictionary) -> void:
	if item.get("lie_flat", false) or item.get("walk_through", false):
		return
	var tall := height_of(node, String(item["id"]))
	if tall < SOLID_FROM:
		return
	var size: Array = item.get("size", [0.5, 0.5])
	var body := StaticBody3D.new()
	body.name = "Solid"
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(float(size[0]) - SOLID_INSET * 2.0, 0.1), tall, maxf(float(size[1]) - SOLID_INSET * 2.0, 0.1))
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = tall / 2.0
	body.add_child(collision)
	node.add_child(body)


# How tall the built item `node` is (measured once per item).
static func height_of(node: Node3D, item_id: String) -> float:
	if _heights.has(item_id):
		return _heights[item_id]
	var top := 0.0
	for mesh in node.find_children("*", "VisualInstance3D", true, false):
		var box: AABB = (mesh as VisualInstance3D).global_transform * (mesh as VisualInstance3D).get_aabb()
		top = maxf(top, box.end.y - node.global_position.y)
	_heights[item_id] = top
	return top

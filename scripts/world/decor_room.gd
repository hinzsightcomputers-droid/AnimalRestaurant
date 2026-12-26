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

const TRUNK := 0.8           # Out in a yard, a tree keeps this square round its trunk clear (a bench can go under its branches).
const FORAGE_CLEAR := 1.0    # ...and a forage spot this square.
const SCENERY_FLAT := 0.12   # Scenery lower than this (stepping stones, paths, the lawn) doesn't get in the way.
const SCENERY_BIG := 7.0     # ...nor anything this wide (the ground, a forest chunk, a house, which is solid anyway).

static var _heights := {}  # Item id -> how tall it's built.
var _scenery: Array[Rect2] = []  # Out in the yards: footprints of what's growing or standing there (collect_stations).

var _stations: Array[Node3D] = []
var walls := DecorWalls.new(self)  # Where wall decor can hang.
var _radio_out := false  # A radio was out at the last refresh (Radio).


func _ready() -> void:
	add_to_group(GROUP)
	refresh()


# Finds the stations for can_go(): call before moving anything.
func collect_stations() -> void:
	walls.invalidate()
	_stations.clear()
	_add_stations(get_tree().current_scene)
	_collect_scenery()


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
	var size_here := Decor.footprint(item, turn)
	if Decor.area_at(point).get("id", "inside") != "inside":
		var mine := Rect2(point - size_here * 0.5, size_here).grow(-0.02)
		if _scenery.any(func(rect: Rect2) -> bool: return rect.intersects(mine)):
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


# The footprints of what stands in the yards (Decor.areas past the first):
# trees by their trunks, forage spots, and every other bit of scenery that
# isn't flat, huge, a character or decor itself.
func _collect_scenery() -> void:
	_scenery.clear()
	var yards: Array[Rect2] = []
	var cell := float(Decor.settings()["grid"]["cell"])
	for area: Dictionary in Decor.areas().slice(1):
		yards.append(Rect2(area["min"], area["max"] - area["min"]).grow(cell))
	if yards.is_empty():
		return
	var in_a_yard := func(rect: Rect2) -> bool: return yards.any(func(yard: Rect2) -> bool: return yard.intersects(rect))
	var scene := get_tree().current_scene
	for node in scene.find_children("*", "ForageSpot", true, false):
		var at := Vector2((node as Node3D).global_position.x, (node as Node3D).global_position.z)
		var rect := Rect2(at - Vector2.ONE * FORAGE_CLEAR * 0.5, Vector2.ONE * FORAGE_CLEAR)
		if in_a_yard.call(rect):
			_scenery.append(rect)
	for node in scene.find_children("*", "GeometryInstance3D", true, false):
		if not (node as GeometryInstance3D).visible or _is_decor_or_moving(node):
			continue
		var tree := _tree_of(node)
		if tree != null:
			var at := Vector2(tree.global_position.x, tree.global_position.z)
			var trunk := Rect2(at - Vector2.ONE * TRUNK * 0.5, Vector2.ONE * TRUNK)
			if in_a_yard.call(trunk) and not _scenery.has(trunk):
				_scenery.append(trunk)
			continue
		var box: AABB = (node as GeometryInstance3D).global_transform * (node as GeometryInstance3D).get_aabb()
		if box.size.y < SCENERY_FLAT or box.end.y < SCENERY_FLAT or box.size.x > SCENERY_BIG or box.size.z > SCENERY_BIG:
			continue
		var rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		if in_a_yard.call(rect):
			_scenery.append(rect)


# Whether `node` is placed decor, something being placed, or on a character (they move about).
func _is_decor_or_moving(node: Node) -> bool:
	var up := node
	while up != null:
		if up == self or up is CharacterBody3D or up.has_meta("decor_preview") or up is CanvasLayer:
			return true
		up = up.get_parent()
	return false


# The tree (a wood_tree WoodPiece) `node` is part of, or null.
static func _tree_of(node: Node) -> WoodPiece:
	var up := node.get_parent()
	for i in 5:
		if up == null:
			return null
		if up is WoodPiece:
			return up if String((up as WoodPiece).piece).begins_with("wood_tree") else null
		up = up.get_parent()
	return null


# The yards' scenery footprints (for checks).
func scenery() -> Array[Rect2]:
	return _scenery


func refresh() -> void:
	if Radio.placed() != _radio_out:  # A radio put out or packed away: the music follows (not at load: the day starts it).
		_radio_out = Radio.placed()
		if is_node_ready():
			Music.play_hour_themes()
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
		if item.get("radio", false):
			_add_radio_dial(node)


# A radio (Radio): walk up to it to change the station.
func _add_radio_dial(node: Node3D) -> void:
	var dial := Interactable.new()
	dial.name = "RadioDial"
	dial.radius = 1.1
	dial.prompt_height = 1.2
	dial.priority = -1  # Anything else close by comes first (a table, a customer).
	dial.prompt_for_player = func(player_index: int) -> String:
		var player := Player.find(dial.get_tree(), player_index)
		return Radio.prompt() if player != null and player.held_item == null else ""  # Free hands only, so serving past it never retunes it.
	dial.interacted.connect(func(_player_index: int): Radio.switch())
	node.add_child(dial)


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

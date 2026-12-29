# BackDeck: stage 3's wooden deck out the back door (data/seating.json
# "back_deck"): boards from the dining room's back wall out toward a pond, a
# rail round its far edge and left end with steps down at the left (to the
# stepping stones) and at the far right (to the kitchen garden), string lights
# on posts that glow from evening like the patio's, and the pond itself past
# the rail: an oval of water with a bank, reeds, lily pads and a few rocks.
# Its tables are ordinary seating records marked "outdoor"; customers come out
# through the back door, which stays open during service (RestaurantGrounds).
class_name BackDeck
extends Node3D

const DECK_TEXTURE := "res://assets/textures/room/floor_dining.png"
const DECK_TINT := Color(0.8, 0.66, 0.52)  # Warmer and more weathered than the patio's.
const RAIL_HEIGHT := 0.95
const POST_HEIGHT := 2.7
const WALL_HOOK := 2.75
const BULB_GAP := 0.42
const SAG := 0.32
const STEPS_WIDE := 1.3     # Each gap in the rail, with a step down.
const LIT_HOURS := ["evening", "late_night", "early_morning"]
const WOOD := Color(0.5, 0.33, 0.21)
const WOOD_DARK := Color(0.38, 0.25, 0.16)
const WATER_COLOR := Color(0.28, 0.52, 0.62)
const BANK_COLOR := Color(0.42, 0.36, 0.25)

var record: Dictionary = {}
var _bulb_material := StandardMaterial3D.new()
var _lights: Array[OmniLight3D] = []
var _check_left := 0.0
var _lit := -1
var _rng := RandomNumberGenerator.new()


static func make(from_record: Dictionary) -> BackDeck:
	var deck := BackDeck.new()
	deck.name = "BackDeck"
	deck.record = from_record
	return deck


# The deck's floor rectangle [x1, z1, x2, z2] for `from_record`.
static func rect_of(from_record: Dictionary) -> Array:
	var at: Array = from_record.get("at", [0.0, 0.0])
	var size: Array = from_record.get("size", [0.0, 0.0])
	return [float(at[0]) - float(size[0]) * 0.5, float(at[1]) - float(size[1]) * 0.5, float(at[0]) + float(size[0]) * 0.5, float(at[1]) + float(size[1]) * 0.5]


# The pond's bounding rectangle, likewise (or [] without one).
static func pond_rect_of(from_record: Dictionary) -> Array:
	if not from_record.has("pond"):
		return []
	return rect_of(from_record["pond"])


func _ready() -> void:
	_rng.seed = 11
	var at: Array = record.get("at", [-6.0, -8.0])
	var size: Array = record.get("size", [7.0, 5.0])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	var half := Vector2(float(size[0]), float(size[1])) * 0.5
	_build_deck(middle, half)
	_build_rail(middle, half)
	_build_lights(middle, half)
	if record.has("pond"):
		_build_pond(record["pond"])
	MeshMerge.gather(self)  # (The bulbs glow and the water shines: they stay apart.)
	_refresh(true)


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = 2.0
		_refresh(false)


func is_lit() -> bool:
	return _lit == 1


func _refresh(instant: bool) -> void:
	var lit := 1 if GameClock.hour_block() in LIT_HOURS else 0
	if lit == _lit and not instant:
		return
	_lit = lit
	_bulb_material.emission_energy_multiplier = 2.4 if lit == 1 else 0.35
	for light in _lights:
		light.visible = lit == 1


# The boards, level with the ground like the patio, on a frame edge that sits on the grass.
func _build_deck(middle: Vector3, half: Vector2) -> void:
	var boards := WoodGround.new()
	boards.name = "Boards"
	if ResourceLoader.exists(DECK_TEXTURE):
		boards.texture = load(DECK_TEXTURE)
	boards.size = half * 2.0
	boards.tile = 1.4
	boards.tint = DECK_TINT
	boards.position = middle + Vector3(0.0, 0.015, 0.0)
	add_child(boards)
	var edge := _box(self, Vector3(half.x * 2.0 + 0.12, 0.08, half.y * 2.0 + 0.12), WOOD_DARK)
	edge.position = middle + Vector3(0.0, -0.035, 0.0)


# Along the far (pond) edge and the left end, with a gap and a step at the
# left end's middle and at the far edge's right end.
func _build_rail(middle: Vector3, half: Vector2) -> void:
	var left := middle.x - half.x
	var right := middle.x + half.x
	var near := middle.z + half.y   # At the back wall.
	var far := middle.z - half.y
	var garden_gap := Vector2(right - STEPS_WIDE, right)  # Far edge, by the kitchen: down to the garden beds.
	_rail(Vector3(left, 0.0, far), Vector3(garden_gap.x, 0.0, far))
	var stones_middle := far + (near - far) * 0.62  # Left end: down to the stepping stones (BackGarden.STONES_FROM_DECK) and the path to Mabel's.
	_rail(Vector3(left, 0.0, far), Vector3(left, 0.0, stones_middle - STEPS_WIDE * 0.5))
	_rail(Vector3(left, 0.0, stones_middle + STEPS_WIDE * 0.5), Vector3(left, 0.0, near - 0.2))
	var step := _box(self, Vector3(STEPS_WIDE, 0.06, 0.4), WOOD)
	step.position = Vector3((garden_gap.x + garden_gap.y) * 0.5, 0.0, far - 0.25)
	var step2 := _box(self, Vector3(0.4, 0.06, STEPS_WIDE), WOOD)
	step2.position = Vector3(left - 0.25, 0.0, stones_middle)


# A rail from `a` to `b`: posts, a top rail and a middle rail, solid to walk into.
func _rail(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < 0.1:
		return
	var along := (b - a).normalized()
	var across_x := absf(along.x) > 0.5
	var body := StaticBody3D.new()
	body.name = "Rail"
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(length if across_x else 0.12, RAIL_HEIGHT, 0.12 if across_x else length)
	shape.shape = box
	shape.position = (a + b) * 0.5 + Vector3(0.0, RAIL_HEIGHT * 0.5, 0.0)
	body.add_child(shape)
	var posts := maxi(int(length / 1.2), 1) + 1
	for i in posts:
		var post := _box(body, Vector3(0.09, RAIL_HEIGHT, 0.09), WOOD_DARK)
		post.position = a.lerp(b, float(i) / (posts - 1)) + Vector3(0.0, RAIL_HEIGHT * 0.5, 0.0)
	for height in [RAIL_HEIGHT, RAIL_HEIGHT * 0.5]:
		var bar := _box(body, Vector3(length if across_x else 0.07, 0.06, 0.07 if across_x else length), WOOD)
		bar.position = (a + b) * 0.5 + Vector3(0.0, height, 0.0)


# Posts on the far edge, each strung back to the wall, one string along them
# and one more down the middle.
func _build_lights(middle: Vector3, half: Vector2) -> void:
	_bulb_material.albedo_color = Color(1.0, 0.86, 0.55)
	_bulb_material.emission_enabled = true
	_bulb_material.emission = Color(1.0, 0.78, 0.42)
	var far_z := middle.z - half.y + 0.1
	var wall_z := middle.z + half.y - 0.05
	var xs := [middle.x - half.x + 0.12, middle.x + half.x - STEPS_WIDE - 0.12]
	var tops: Array[Vector3] = []
	for x in xs:
		var post := _box(self, Vector3(0.12, POST_HEIGHT, 0.12), WOOD_DARK)
		post.position = Vector3(x, POST_HEIGHT * 0.5, far_z)
		tops.append(Vector3(x, POST_HEIGHT, far_z))
	_string(tops[0], tops[1])
	for top in tops:
		_string(top, Vector3(top.x, WALL_HOOK, wall_z))
	_string(Vector3(middle.x, WALL_HOOK, wall_z), Vector3(middle.x, POST_HEIGHT - SAG * 0.5, far_z))
	for i in 3:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.8, 0.5)
		light.light_energy = 1.3
		light.omni_range = 4.2
		light.position = Vector3(middle.x + (i - 1) * half.x * 0.62, 2.3, middle.z - 0.3)
		add_child(light)
		_lights.append(light)


func _string(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	var count := maxi(int(length / BULB_GAP), 2)
	var wire_material := _material(Color(0.15, 0.13, 0.12))
	var previous := a
	for i in range(1, count + 1):
		var t := float(i) / count
		var point := a.lerp(b, t) + Vector3.DOWN * SAG * 4.0 * t * (1.0 - t)
		var wire := MeshInstance3D.new()
		var piece := CylinderMesh.new()
		piece.top_radius = 0.008
		piece.bottom_radius = 0.008
		piece.height = previous.distance_to(point)
		wire.mesh = piece
		wire.material_override = wire_material
		add_child(wire)
		wire.transform = Transform3D(Patio._basis_along(point - previous), (previous + point) * 0.5)
		if i < count:
			var bulb := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 0.045
			sphere.height = 0.09
			bulb.mesh = sphere
			bulb.material_override = _bulb_material
			bulb.position = point + Vector3.DOWN * 0.05
			add_child(bulb)
		previous = point


# An oval pond: bank, water, a solid edge, reeds round it, lily pads and rocks.
func _build_pond(pond: Dictionary) -> void:
	var at: Array = pond.get("at", [0.0, 0.0])
	var size: Array = pond.get("size", [6.0, 4.0])
	var center := Vector3(float(at[0]), 0.0, float(at[1]))
	var radii := Vector2(float(size[0]), float(size[1])) * 0.5
	var holder := Node3D.new()
	holder.name = "DeckPond"
	add_child(holder)
	var bank := _disc(holder, radii + Vector2.ONE * 0.4, 0.03, BANK_COLOR)
	bank.position = center + Vector3(0.0, -0.035, 0.0)
	var water := _disc(holder, radii, 0.04, WATER_COLOR)
	var water_material := water.material_override as StandardMaterial3D
	water_material.roughness = 0.05
	water_material.metallic = 0.3
	water.position = center + Vector3(0.0, -0.028, 0.0)
	var body := StaticBody3D.new()
	body.name = "DeckPondEdge"
	holder.add_child(body)
	var points := PackedVector3Array()
	for i in 24:
		var angle := TAU * i / 24.0
		var edge := Vector3(cos(angle) * (radii.x - 0.15), 0.0, sin(angle) * (radii.y - 0.15))
		points.append(center + edge)
		points.append(center + edge + Vector3.UP * 2.0)
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	shape.shape = hull
	body.add_child(shape)
	for i in 46:  # Reeds round the bank, thinner on the deck's side so the water shows.
		var angle := _rng.randf() * TAU
		if sin(angle) > 0.55:
			continue
		var reach := 1.0 + _rng.randf_range(-0.04, 0.06)
		var reed := _cylinder(holder, 0.015, _rng.randf_range(0.5, 0.9), Color(0.36, 0.55, 0.25))
		reed.position = center + Vector3(cos(angle) * radii.x * reach, reed.mesh.height * 0.5 - 0.03, sin(angle) * radii.y * reach)
		reed.rotation = Vector3(_rng.randf_range(-0.12, 0.12), 0.0, _rng.randf_range(-0.12, 0.12))
	for i in 12:
		var angle := _rng.randf() * TAU
		var reach := _rng.randf_range(0.2, 0.8)
		var pad := _cylinder(holder, _rng.randf_range(0.14, 0.24), 0.012, Color(0.3, 0.58, 0.28))
		pad.position = center + Vector3(cos(angle) * radii.x * reach, 0.0, sin(angle) * radii.y * reach)
		if i % 3 == 0:  # A few in flower.
			var bloom := _cylinder(holder, 0.05, 0.05, Color(0.98, 0.78, 0.86))
			bloom.position = pad.position + Vector3(0.03, 0.03, 0.02)
	for i in 5:  # Rocks on the far bank.
		var angle := PI * 1.15 + i * 0.32 + _rng.randf_range(-0.08, 0.08)
		var rock := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		var r := _rng.randf_range(0.18, 0.34)
		sphere.radius = r
		sphere.height = r * 1.2
		rock.mesh = sphere
		rock.material_override = _material(Color(0.55, 0.53, 0.5).lerp(Color(0.45, 0.47, 0.42), _rng.randf()))
		rock.position = center + Vector3(cos(angle) * (radii.x + 0.25), r * 0.3, sin(angle) * (radii.y + 0.25))
		holder.add_child(rock)


# A flat oval: a cylinder squashed to `radii` (visual only).
func _disc(parent: Node3D, radii: Vector2, height: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 1.0
	mesh.bottom_radius = 1.0
	mesh.height = height
	mesh.radial_segments = 40
	var disc := MeshInstance3D.new()
	disc.mesh = mesh
	disc.material_override = _material(color)
	disc.scale = Vector3(radii.x, 1.0, radii.y)
	parent.add_child(disc)
	return disc


func _cylinder(parent: Node3D, radius: float, height: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material(color)
	parent.add_child(node)
	return node


func _box(parent: Node3D, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material(color)
	parent.add_child(node)
	return node


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material


# The yard trees that would stand on the deck, in the pond, on the stepping
# stones from its steps or over the kitchen garden's beds (moved behind the
# kitchen to make room) are taken out: `outside` is the room's yard scenery.
static func clear_trees(outside: Node, from_record: Dictionary) -> void:
	if outside == null:
		return
	var keep_off: Array[Rect2] = []
	for rect in [rect_of(from_record), pond_rect_of(from_record)]:
		if not rect.is_empty():
			keep_off.append(Rect2(rect[0], rect[1], rect[2] - rect[0], rect[3] - rect[1]).grow(1.6))
	var half: Array = KitchenGarden.settings().get("bed_size", [1.0, 1.0])
	for bed in KitchenGarden.settings().get("beds", []):
		keep_off.append(Rect2(float(bed[0]) - float(half[0]) * 0.5, float(bed[1]) - float(half[1]) * 0.5, float(half[0]), float(half[1])).grow(1.8))
	for child in outside.get_children():
		var tree := child as Node3D
		if tree == null or not String(tree.name).begins_with("Tree"):
			continue
		var at := Vector2(tree.position.x, tree.position.z)
		var on_stones := at.distance_to(Geometry2D.get_closest_point_to_segment(at, Vector2(BackGarden.STONES_FROM_DECK.x, BackGarden.STONES_FROM_DECK.z), Vector2(BackGarden.STONES_TO.x, BackGarden.STONES_TO.z))) < 1.2
		if on_stones or keep_off.any(func(rect: Rect2) -> bool: return rect.has_point(at)):
			outside.remove_child(tree)
			tree.queue_free()

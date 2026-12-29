# Patio: stage 3's terrace out front (data/seating.json "patio"): a wooden
# deck along the front windows, planter boxes round its far edge (open at the
# end by the front door), and string lights on posts that glow from evening
# (the real hour, like the back garden's lantern). Its tables are ordinary
# seating records marked "outdoor". SeatingLayout builds it.
class_name Patio
extends Node3D

const DECK_TEXTURE := "res://assets/textures/room/floor_dining.png"
const DECK_TINT := Color(0.86, 0.8, 0.72)  # A little weathered next to the dining room's boards.
const POST_HEIGHT := 2.7
const WALL_HOOK := 2.75   # Where the lights meet the front wall.
const BULB_GAP := 0.42
const SAG := 0.32
const LIT_HOURS := ["evening", "late_night", "early_morning"]
const PLANTER := Vector2(0.42, 0.5)  # Across, tall.
const OPEN_END := 1.6     # Meters left open at the door end, the way in.
const POST_SPAN := 5.0    # At most this far between light posts.

var record: Dictionary = {}
var _bulb_material := StandardMaterial3D.new()
var _lights: Array[OmniLight3D] = []
var _check_left := 0.0
var _lit := -1


static func make(from_record: Dictionary) -> Patio:
	var patio := Patio.new()
	patio.name = "Patio"
	patio.record = from_record
	return patio


func _ready() -> void:
	var at: Array = record.get("at", [-1.5, 6.8])
	var size: Array = record.get("size", [10.0, 3.2])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	var half := Vector2(float(size[0]), float(size[1])) * 0.5
	_build_deck(middle, half)
	_build_planters(middle, half)
	_build_lights(middle, half)
	MeshMerge.gather(self)  # (The bulbs glow: they stay apart.)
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


func _build_deck(middle: Vector3, half: Vector2) -> void:
	var deck := WoodGround.new()
	deck.name = "Deck"
	if ResourceLoader.exists(DECK_TEXTURE):
		deck.texture = load(DECK_TEXTURE)
	deck.size = half * 2.0
	deck.tile = 1.6
	deck.tint = DECK_TINT
	deck.position = middle + Vector3(0.0, 0.015, 0.0)
	add_child(deck)
	var edge := MeshInstance3D.new()  # A step board round it, so it sits on the lawn.
	var box := BoxMesh.new()
	box.size = Vector3(half.x * 2.0 + 0.12, 0.08, half.y * 2.0 + 0.12)
	edge.mesh = box
	edge.material_override = _material(Color(0.42, 0.28, 0.18))
	edge.position = middle + Vector3(0.0, -0.035, 0.0)
	add_child(edge)


# Along the far edge and the far end, with a gap at the door end to walk in.
func _build_planters(middle: Vector3, half: Vector2) -> void:
	var far_z := middle.z + half.y - PLANTER.x * 0.5
	var left := middle.x - half.x + PLANTER.x * 0.5
	var right := middle.x + half.x - OPEN_END
	_planter(Vector3((left + right) * 0.5, 0.0, far_z), Vector3(right - left, PLANTER.y, PLANTER.x))
	var near_z := middle.z - half.y + 0.9  # The end away from the door, short of the windows' flower boxes.
	_planter(Vector3(left, 0.0, (near_z + far_z) * 0.5), Vector3(PLANTER.x, PLANTER.y, far_z - near_z))


func _planter(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Planter"
	body.position = at
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(shape)
	var trough := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	trough.mesh = mesh
	trough.material_override = _material(Color(0.55, 0.36, 0.22))
	trough.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(trough)
	var soil := MeshInstance3D.new()
	var soil_mesh := BoxMesh.new()
	soil_mesh.size = Vector3(size.x - 0.08, 0.04, size.z - 0.08)
	soil.mesh = soil_mesh
	soil.material_override = _material(Color(0.3, 0.2, 0.13))
	soil.position = Vector3(0.0, size.y + 0.005, 0.0)
	body.add_child(soil)
	var length := maxf(size.x, size.z)
	var along := Vector3.RIGHT if size.x >= size.z else Vector3.BACK
	var count := int(length / 0.38)
	var greens := [Color(0.42, 0.62, 0.28), Color(0.36, 0.55, 0.25), Color(0.5, 0.68, 0.32)]
	var flowers := [Color(0.95, 0.55, 0.35), Color(0.98, 0.85, 0.4), Color(0.9, 0.45, 0.55), Color(0.98, 0.96, 0.9)]
	for i in count:  # A row of little bushes, some flowering.
		var t := (i + 0.5) / count - 0.5
		var bush := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		var r := 0.17 + 0.05 * sin(i * 2.3)
		sphere.radius = r
		sphere.height = r * 1.6
		bush.mesh = sphere
		bush.material_override = _material(greens[i % greens.size()])
		bush.position = along * t * length + Vector3(0.0, size.y + r * 0.55, 0.0)
		body.add_child(bush)
		if i % 2 == 0:
			var bloom := MeshInstance3D.new()
			var dot := SphereMesh.new()
			dot.radius = 0.06
			dot.height = 0.1
			bloom.mesh = dot
			bloom.material_override = _material(flowers[(i / 2) % flowers.size()])
			bloom.position = bush.position + Vector3(0.05, r * 0.6, 0.04)
			body.add_child(bloom)


# Two posts on the far edge, each strung back to the wall, and one string between them.
func _build_lights(middle: Vector3, half: Vector2) -> void:
	_bulb_material.albedo_color = Color(1.0, 0.86, 0.55)
	_bulb_material.emission_enabled = true
	_bulb_material.emission = Color(1.0, 0.78, 0.42)
	var far_z := middle.z + half.y - 0.12
	var wall_z := middle.z - half.y + 0.05
	var first := middle.x - half.x + 0.12
	var last := middle.x + half.x - OPEN_END - 0.1
	var spans := maxi(ceili((last - first) / POST_SPAN), 1)  # A post every few meters, so the strings don't sag to the floor.
	var tops: Array[Vector3] = []
	for i in spans + 1:
		var post := Vector3(lerpf(first, last, float(i) / spans), 0.0, far_z)
		_post(post)
		tops.append(post + Vector3.UP * POST_HEIGHT)
	for i in spans:
		_string(tops[i], tops[i + 1])
	for top in tops:
		_string(top, Vector3(top.x, WALL_HOOK, wall_z))
	for i in spans:  # One more down the middle of each span.
		var x := (tops[i].x + tops[i + 1].x) * 0.5
		_string(Vector3(x, WALL_HOOK, wall_z), Vector3(x, POST_HEIGHT - SAG * 0.5, far_z))
	var glows := spans + 1
	for i in glows:  # A warm glow over the tables at night.
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.8, 0.5)
		light.light_energy = 1.3
		light.omni_range = 4.2
		light.position = Vector3(lerpf(middle.x - half.x * 0.8, middle.x + half.x * 0.8, float(i) / maxi(glows - 1, 1)), 2.3, middle.z + 0.2)
		add_child(light)
		_lights.append(light)


func _post(at: Vector3) -> void:
	var post := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.12, POST_HEIGHT, 0.12)
	post.mesh = mesh
	post.material_override = _material(Color(0.4, 0.27, 0.17))
	post.position = at + Vector3(0.0, POST_HEIGHT * 0.5, 0.0)
	add_child(post)


# A sagging wire from `a` to `b` with bulbs along it.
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
		wire.transform = Transform3D(_basis_along(point - previous), (previous + point) * 0.5)  # (The patio sits at the origin.)
		if i < count:
			var bulb := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 0.045
			sphere.height = 0.11
			bulb.mesh = sphere
			bulb.material_override = _bulb_material
			bulb.position = point + Vector3.DOWN * 0.06
			add_child(bulb)
		previous = point


static func _basis_along(direction: Vector3) -> Basis:
	var up := direction.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(side, up, side.cross(up))


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material

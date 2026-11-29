# OutdoorAreas: the places past the back garden (data/areas.json), each down
# a dirt trail through a gap in the back fence with a signpost at its start:
# the pond (four little docks to fish from: FishingSpot, the pond fish; reeds,
# lily pads, a lantern lit from evening to early morning) and the woods (oaks
# and pines with things to forage under them, a fallen log, a clearing with a
# mushroom ring, a lantern). Forage spots come from data/forage.json (area
# "pond" or "woods"). Their walkable ground and fence are RestaurantGrounds'
# (walk_rects). The trees round each are a WoodForest, kept off the paths, the
# banks, the docks and the forage spots, and off the camera's side of them, so
# no tree stands between a chef and their camera. Built in code by BackGarden.
class_name OutdoorAreas
extends Node3D

const PATH := "res://data/areas.json"
const DOCK_REACH := 0.55            # From the water's edge to where a fisher stands.
const DOCK_CAMERA_ROOM := 5.6       # Kept clear behind a fisher, where their close-up camera goes.
const WATER_COLOR := Color(0.25, 0.5, 0.68, 0.88)
const BANK_COLOR := Color(0.42, 0.36, 0.24)
const TRAIL_TINT := Color(0.74, 0.68, 0.62, 1.0)
const DIRT := "res://design/woodland/textures/dirt_path.png"

static var _data := {}

var _lanterns: Array = []  # [OmniLight3D, glass material]
var _lantern_check := 0.0
var _rng := RandomNumberGenerator.new()  # Seeded: the same reeds and mushrooms every time.


static func data() -> Dictionary:
	if _data.is_empty():
		var file := FileAccess.open(PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			_data = parsed if parsed is Dictionary else {}
	return _data


static func settings() -> Dictionary:
	return data().get("settings", {})


static func areas() -> Array:
	return data().get("areas", [])


static func area(id: String) -> Dictionary:
	for entry: Dictionary in areas():
		if entry.get("id", "") == id:
			return entry
	return {}


# Every area's walkable rects (x, z), trails included.
static func walk_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for entry: Dictionary in areas():
		rects.append_array(_rects(entry))
	return rects


# Which area a point's in ("" for none: the grounds, say).
static func area_at(point: Vector3) -> String:
	for entry: Dictionary in areas():
		for rect in _rects(entry):
			if rect.has_point(Vector2(point.x, point.z)):
				return entry.get("id", "")
	return ""


# The trail into the area `to` is in, as floor points (x, z) from the
# trailhead; [] when it isn't in one.
static func trail_to(to: Vector3) -> Array:
	var id := area_at(to)
	return [] if id.is_empty() else _points(area(id).get("trail", []))


static func _rects(entry: Dictionary) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for r: Array in entry.get("walk", []):
		rects.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
	return rects


static func _points(list: Array) -> Array:
	var points := []
	for p: Array in list:
		points.append(Vector2(float(p[0]), float(p[1])))
	return points


static func _v3(p: Variant) -> Vector3:
	return Vector3(float(p[0]), 0.0, float(p[1]))


func _ready() -> void:
	_rng.seed = 11
	for entry: Dictionary in areas():
		_build_area(entry)


func _process(delta: float) -> void:
	_lantern_check -= delta
	if _lantern_check > 0.0:
		return
	_lantern_check = 10.0
	var lit: bool = Fishing.hour_block() in settings().get("lantern_hours", [])
	for lantern: Array in _lanterns:
		(lantern[0] as OmniLight3D).visible = lit
		(lantern[1] as StandardMaterial3D).emission_energy_multiplier = 2.5 if lit else 0.0


func _build_area(entry: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = String(entry.get("id", "area")).to_pascal_case()
	add_child(holder)
	var trail := _points(entry.get("trail", []))
	_build_trail(holder, trail)
	if entry.has("sign_at"):
		_build_sign(holder, _v3(entry["sign_at"]), String(entry.get("sign", "")))
	var keep_out := []  # What the trees keep off: [kind, ...] (see _blocked).
	keep_out.append(["path", trail])
	if entry.has("pond"):
		keep_out.append_array(_build_pond(holder, entry["pond"]))
	if entry.has("clearing"):
		keep_out.append(_build_clearing(holder, entry["clearing"]))
	if entry.has("lantern"):
		_build_lantern(holder, _v3(entry["lantern"]))
		keep_out.append(["spot", Vector2(float(entry["lantern"][0]), float(entry["lantern"][1])), 1.2])
	if entry.has("log"):
		_build_log(holder, entry["log"])
	for plant: Array in entry.get("plants", []):
		WoodPiece.make(String(plant[0]), holder, _v3(plant[1]), float(plant[2]))
		keep_out.append(["spot", Vector2(float(plant[1][0]), float(plant[1][1])), 2.4])
	keep_out.append_array(_build_forage_spots(holder, String(entry.get("id", ""))))
	_build_woods(holder, entry, keep_out)


# The dirt path, a strip per stretch, with a round patch at each bend.
func _build_trail(holder: Node3D, trail: Array) -> void:
	var width := float(settings().get("trail_width", 1.3))
	var texture: Texture2D = load(DIRT)
	for i in range(trail.size() - 1):
		var a: Vector2 = trail[i]
		var b: Vector2 = trail[i + 1]
		var strip := WoodGround.new()
		strip.texture = texture
		strip.size = Vector2(width, a.distance_to(b) + width * 0.5)
		strip.tile = 2.5
		strip.tint = TRAIL_TINT
		var middle := (a + b) / 2.0
		strip.position = Vector3(middle.x, -0.025 + i * 0.001, middle.y)  # (A hair apart where they overlap.)
		strip.rotation.y = atan2(b.x - a.x, b.y - a.y)
		holder.add_child(strip)


# A little signpost with the area's name, facing the garden.
func _build_sign(holder: Node3D, at: Vector3, words: String) -> void:
	var post := _box(holder, Vector3(0.1, 1.15, 0.1), WoodPiece.DARK_WOOD)
	post.position = at + Vector3(0.0, 0.575, 0.0)
	var board := _box(holder, Vector3(0.95, 0.34, 0.06), WoodPiece.LIGHT_WOOD)
	board.position = at + Vector3(0.0, 1.0, 0.06)
	var label := Label3D.new()
	label.text = words
	label.font_size = 64
	label.pixel_size = 0.0035
	label.modulate = WoodPiece.DARK_WOOD
	label.outline_size = 0
	label.position = at + Vector3(0.0, 1.0, 0.095)
	holder.add_child(label)


# The pond: water, bank, reeds, lily pads and a dock (FishingSpot) at each of dock_angles.
func _build_pond(holder: Node3D, pond: Dictionary) -> Array:
	var center := _v3(pond.get("center", [0.0, 0.0]))
	var radius := float(pond.get("radius", 3.0))
	var bank := _cylinder(holder, radius + 0.35, 0.03, BANK_COLOR)
	bank.position = center + Vector3(0.0, -0.035, 0.0)
	var water := _cylinder(holder, radius, 0.04, WATER_COLOR)
	var water_material: StandardMaterial3D = water.mesh.material
	water_material.roughness = 0.05
	water_material.metallic = 0.3
	water.position = center + Vector3(0.0, -0.03, 0.0)
	var body := StaticBody3D.new()
	body.name = "PondEdge"
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius - 0.15
	cylinder.height = 2.0
	shape.shape = cylinder
	shape.position = center + Vector3(0.0, 1.0, 0.0)
	body.add_child(shape)
	holder.add_child(body)
	var keep_out := [["circle", Vector2(center.x, center.z), radius + 2.4]]
	var angles: Array = pond.get("dock_angles", [0.0])
	for angle in angles:
		var outward := Vector3(sin(deg_to_rad(float(angle))), 0.0, cos(deg_to_rad(float(angle))))
		var at := center + outward * (radius + DOCK_REACH)
		_build_dock(holder, at, outward)
		keep_out.append(["dock", Vector2(at.x, at.z), Vector2(outward.x, outward.z)])
	# Reeds round the bank between the docks, lily pads on the water.
	for i in 40:
		var angle := _rng.randf() * TAU
		if _near_dock(rad_to_deg(angle), angles, 16.0):
			continue
		var reed := _cylinder(holder, 0.015, _rng.randf_range(0.5, 0.9), Color(0.36, 0.55, 0.25))
		var reach := radius + _rng.randf_range(-0.15, 0.25)
		reed.position = center + Vector3(sin(angle) * reach, reed.mesh.height / 2.0 - 0.03, cos(angle) * reach)
		reed.rotation = Vector3(_rng.randf_range(-0.12, 0.12), 0.0, _rng.randf_range(-0.12, 0.12))
	for i in 10:
		var angle := _rng.randf() * TAU
		var reach := _rng.randf_range(0.6, radius - 0.4)
		var pad := _cylinder(holder, _rng.randf_range(0.14, 0.22), 0.012, Color(0.3, 0.58, 0.28))
		pad.position = center + Vector3(sin(angle) * reach, 0.0, cos(angle) * reach)
	return keep_out


static func _near_dock(degrees: float, angles: Array, within: float) -> bool:
	for angle in angles:
		if absf(wrapf(degrees - float(angle), -180.0, 180.0)) < within:
			return true
	return false


# A little dock reaching over the water, and the spot to fish from on it.
func _build_dock(holder: Node3D, at: Vector3, outward: Vector3) -> void:
	var facing := Basis.looking_at(-outward)
	var dock := _box(holder, Vector3(0.9, 0.06, 1.3), Color(0.55, 0.38, 0.24))
	dock.basis = facing
	dock.position = at - outward * 0.45 + Vector3(0.0, 0.01, 0.0)
	var spot := FishingSpot.new()
	spot.name = "FishingSpot"
	spot.basis = facing
	spot.position = at
	holder.add_child(spot)


# A round of bare earth in the woods with a ring of little mushrooms.
func _build_clearing(holder: Node3D, clearing: Dictionary) -> Array:
	var center := _v3(clearing.get("center", [0.0, 0.0]))
	var radius := float(clearing.get("radius", 3.0))
	var ground := _cylinder(holder, radius, 0.01, Color(0.55, 0.47, 0.36))
	ground.position = center + Vector3(0.0, -0.03, 0.0)
	var ring := float(clearing.get("mushroom_ring", 0.0))
	if ring > 0.0:
		var count := 11
		for i in count:
			var angle := TAU * i / count + _rng.randf_range(-0.12, 0.12)
			var at := center + Vector3(sin(angle), 0.0, cos(angle)) * (ring + _rng.randf_range(-0.12, 0.12))
			_mushroom(holder, at, _rng.randf_range(1.5, 2.4))
	return ["circle", Vector2(center.x, center.z), radius + 1.2]


func _mushroom(holder: Node3D, at: Vector3, size: float) -> void:
	var stem := _cylinder(holder, 0.035 * size, 0.12 * size, WoodPiece.CREAM)
	stem.position = at + Vector3(0.0, 0.06 * size, 0.0)
	var cap := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.08 * size
	mesh.height = 0.08 * size
	mesh.is_hemisphere = true
	mesh.material = _material(WoodPiece.RUST)
	cap.mesh = mesh
	cap.position = at + Vector3(0.0, 0.12 * size, 0.0)
	holder.add_child(cap)


func _build_lantern(holder: Node3D, at: Vector3) -> void:
	var post := _cylinder(holder, 0.05, 1.7, Color(0.2, 0.18, 0.16))
	post.position = at + Vector3(0.0, 0.85, 0.0)
	var glass_material := _material(Color(1.0, 0.85, 0.55))
	glass_material.emission_enabled = true
	glass_material.emission = Color(1.0, 0.75, 0.4)
	var glass := _box(holder, Vector3(0.22, 0.28, 0.22), Color.WHITE)
	(glass.mesh as BoxMesh).material = glass_material
	glass.position = at + Vector3(0.0, 1.82, 0.0)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.8, 0.55)
	light.light_energy = 1.8
	light.omni_range = 8.0
	light.position = at + Vector3(0.0, 1.9, 0.0)
	holder.add_child(light)
	_lanterns.append([light, glass_material])


# A fallen log by the path.
func _build_log(holder: Node3D, record: Dictionary) -> void:
	var trunk := _cylinder(holder, 0.24, float(record.get("length", 2.0)), WoodPiece.WOOD)
	trunk.position = _v3(record.get("at", [0.0, 0.0])) + Vector3(0.0, 0.2, 0.0)
	trunk.rotation = Vector3(0.0, deg_to_rad(float(record.get("turn", 0.0))), PI / 2.0)


# This area's forage spots (data/forage.json, area = its id).
func _build_forage_spots(holder: Node3D, id: String) -> Array:
	var keep_out := []
	var spots := Forage.spots()
	for i in spots.size():
		if spots[i].get("area", "garden") != id:
			continue
		var at: Array = spots[i].get("at", [0.0, 0.0])
		var spot := ForageSpot.new()
		spot.name = "ForageSpot%d" % i
		spot.spot_index = i
		spot.position = Vector3(float(at[0]), 0.0, float(at[1]))
		holder.add_child(spot)
		keep_out.append(["spot", Vector2(float(at[0]), float(at[1])), 1.0])
	return keep_out


# The trees over the area's ground, batched (WoodForest), clear of everything in keep_out.
func _build_woods(holder: Node3D, entry: Dictionary, keep_out: Array) -> void:
	var rects := _rects(entry)
	if rects.is_empty():
		return
	var bounds: Rect2 = rects.back()  # The area itself (the trail into it comes first).
	var woods := WoodForest.new()
	woods.name = "Woods"
	woods.keep_out = func(spot: Vector2, margin: float) -> bool: return _blocked(spot, margin, keep_out)
	woods.spacing = float(settings().get("tree_spacing", 3.3))
	woods.seed_value = hash(entry.get("id", "")) % 1000
	woods.clearing = Rect2(bounds.get_center(), Vector2.ZERO)
	woods.area = bounds.grow(-0.6)
	holder.add_child(woods)


# Whether a tree (or bush, `margin` around it) would be in the way at `spot`.
static func _blocked(spot: Vector2, margin: float, keep_out: Array) -> bool:
	var off_path := float(settings().get("keep_off_path", 2.0))
	var camera_side := float(settings().get("keep_off_camera_side", 4.6))
	for what: Array in keep_out:
		match what[0]:
			"circle":
				if spot.distance_to(what[1]) < float(what[2]) + margin * 0.5:
					return true
			"spot":  # Something to walk up to: clear round it, and on the camera's side (+x).
				if _camera_blocked(spot, what[1], float(what[2]) + margin * 0.5, camera_side):
					return true
			"dock":  # Clear behind the fisher, where their close-up camera is.
				var away: Vector2 = spot - what[1]
				if away.length() < 2.0 + margin * 0.5 or (away.dot(what[2]) > 0.0 and away.length() < DOCK_CAMERA_ROOM):
					return true
			"path":
				var points: Array = what[1]
				for i in range(points.size() - 1):
					var nearest := Geometry2D.get_closest_point_to_segment(spot, points[i], points[i + 1])
					if _camera_blocked(spot, nearest, off_path + margin * 0.5, camera_side):
						return true
	return false


static func _camera_blocked(spot: Vector2, near: Vector2, clear: float, camera_side: float) -> bool:
	var away := spot - near
	return away.length() < clear or (away.x > 0.0 and away.length() < camera_side and absf(away.y) < camera_side * 0.6)


func _cylinder(holder: Node3D, radius: float, height: float, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.material = _material(color)
	node.mesh = mesh
	holder.add_child(node)
	return node


func _box(holder: Node3D, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	node.mesh = mesh
	holder.add_child(node)
	return node


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material

# DishBinModel: a grey tub, open at the top, with dishes stacked inside. Its
# origin is the middle of its bottom. Used wherever a dish bin shows: in a
# player's hands, waiting by the sink, and in the clearing and washing close-ups.
class_name DishBinModel
extends Node3D

const DISH_SIZE := 0.24          # How wide a dish is in the bin.
const DISH_STEP := 0.014         # How much higher each stacked dish sits.
const GRIME_SPLOTCHES := 2       # Splotches of leftover food on each dirty dish (the washing close-up scrubs these).

@export var size := Vector3(0.4, 0.13, 0.3)
@export var color := Color(0.55, 0.6, 0.66)

var contents := Node3D.new()     # The dishes, bottom first.


func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	var wall := 0.012
	_slab(Vector3(size.x, wall, size.z), Vector3(0.0, wall * 0.5, 0.0), material)
	for side in [-1.0, 1.0]:
		_slab(Vector3(wall, size.y, size.z), Vector3(side * (size.x - wall) * 0.5, size.y * 0.5, 0.0), material)
		_slab(Vector3(size.x, size.y, wall), Vector3(0.0, size.y * 0.5, side * (size.z - wall) * 0.5), material)
	contents.position.y = wall
	add_child(contents)


# Shows these dish models stacked inside (replacing what was there).
func set_dishes(models: Array) -> void:
	for child in contents.get_children():
		child.queue_free()
	for i in models.size():
		var dish := ModelFit.place(models[i], contents, Vector3.ZERO, Vector3(DISH_SIZE, 0.0, DISH_SIZE))
		if dish != null:
			dish.set_meta("grime", i)  # A WashAction scrubs the same mess off the clean dish.
			add_grime(dish, DISH_SIZE, i, GRIME_SPLOTCHES)
			_settle(dish, contents.get_child_count() - 1)


# Leftover food smeared on a dirty dish, so it reads as dirty from above
# (the dirty models alone only have faint crumbs). Splotches of sauce and
# gravy, each a big one with smaller drops round it; the same dish number
# always gets the same mess. Returns the splotches (a WashAction scrubs them).
static func add_grime(dish: Node3D, width: float, number: int, count := 3, radius := 0.0) -> Array[Node3D]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(number) + 17
	var splotches: Array[Node3D] = []
	var big := radius if radius > 0.0 else width * 0.13
	var surface := _surface_of(dish)
	for i in count:
		var splotch := Node3D.new()
		splotch.name = "Grime%d" % i
		var offset := Vector2.from_angle(TAU * i / count + rng.randf_range(-0.5, 0.5)) * width * rng.randf_range(0.12, 0.28)
		var y := _height_at(surface, offset.length() / width) * width
		splotch.position = Vector3(offset.x, y, offset.y)
		var color: Color = GRIME_COLORS[rng.randi() % GRIME_COLORS.size()]
		_blob(splotch, Vector3.ZERO, big * rng.randf_range(0.85, 1.15), color)
		for d in 3:
			var drop := Vector2.from_angle(rng.randf() * TAU) * big * rng.randf_range(1.1, 1.6)
			var drop_y := _height_at(surface, (offset + drop).length() / width) * width - y  # On the dish where it lands (up a bowl's side).
			_blob(splotch, Vector3(drop.x, drop_y, drop.y), big * rng.randf_range(0.25, 0.45), color)
		dish.add_child(splotch)
		splotches.append(splotch)
	return splotches


const SURFACE_SAMPLES := 11      # Heights measured from the middle out to the rim...
const SURFACE_STEP := 0.05       # ...this share of the dish's width apart.
static var _surfaces := {}       # Model path -> those heights, as shares of its width.


# How high a dish's top surface is (where food sits: a plate's face, a bowl's
# inside) from its middle out, measured once per model from its own mesh, as
# shares of its width. Without a model, a plate-ish guess.
static func _surface_of(dish: Node3D) -> PackedFloat32Array:
	var fit := dish as ModelFit
	if fit == null or fit.model == null:
		return PackedFloat32Array([0.09])
	var path := fit.model.resource_path
	if _surfaces.has(path):
		return _surfaces[path]
	var model := fit.model.instantiate() as Node3D
	var faces := PackedVector3Array()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var to_model := mesh.transform
		var up := mesh.get_parent() as Node3D
		while up != null and up != model:
			to_model = up.transform * to_model
			up = up.get_parent() as Node3D
		for point in mesh.mesh.get_faces():
			faces.append(to_model * point)
	model.free()
	var heights := PackedFloat32Array([0.09])
	if not faces.is_empty():
		var box := AABB(faces[0], Vector3.ZERO)
		for point in faces:
			box = box.expand(point)
		var width := maxf(box.size.x, box.size.z)
		var middle := box.get_center()
		heights.clear()
		for i in SURFACE_SAMPLES:
			var total := 0.0
			for turn in 4:  # Round the dish, evened out.
				var along := Vector2.from_angle(TAU * turn / 4.0) * width * SURFACE_STEP * i
				var top := box.position.y
				for f in range(0, faces.size(), 3):
					var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(middle.x + along.x, box.end.y + 1.0, middle.z + along.y), Vector3.DOWN, faces[f], faces[f + 1], faces[f + 2])
					if hit != null:
						top = maxf(top, (hit as Vector3).y)
				total += top - box.position.y
			heights.append(total / 4.0 / width + 0.008)  # A hair above it, so it shows.
	_surfaces[path] = heights
	return heights


# The surface's height (a share of the width) this share of the width out from the middle.
static func _height_at(surface: PackedFloat32Array, out: float) -> float:
	if surface.size() == 1:
		return surface[0]
	var at := clampf(out / SURFACE_STEP, 0.0, surface.size() - 1.0)
	var below := floori(at)
	return lerpf(surface[below], surface[mini(below + 1, surface.size() - 1)], at - below)


const GRIME_COLORS := [Color(0.45, 0.28, 0.14), Color(0.62, 0.22, 0.12), Color(0.7, 0.5, 0.18)]  # Gravy, tomato, syrup.
static var _grime_paint := {}


static func _blob(parent: Node3D, at: Vector3, radius: float, color: Color) -> void:
	if not _grime_paint.has(color):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = color
		paint.roughness = 0.35
		paint.set_meta(ToonStyle.FOOD, "cooked")
		_grime_paint[color] = paint
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 0.45
	mesh.radial_segments = 12
	mesh.rings = 4
	mesh.material = _grime_paint[color]
	var blob := MeshInstance3D.new()
	blob.mesh = mesh
	blob.position = at
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(blob)


# Where the next dish goes, in this bin's parent's coordinates.
func next_spot() -> Vector3:
	return transform * (contents.position + _offset(contents.get_child_count()))


# Takes a dish node (already in the scene) and keeps it, on top of the stack.
func add(dish: Node3D) -> void:
	var index := contents.get_child_count()
	dish.reparent(contents)
	_settle(dish, index)


# The top dish, or null.
func top() -> Node3D:
	return contents.get_child(-1) as Node3D if contents.get_child_count() > 0 else null


func _settle(dish: Node3D, index: int) -> void:
	dish.position = _offset(index)
	dish.rotation = Vector3(0.0, index * 0.9, 0.0)


func _offset(index: int) -> Vector3:
	return Vector3(sin(index * 2.3) * 0.02, index * DISH_STEP, cos(index * 2.3) * 0.015)


func _slab(slab_size: Vector3, at: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = slab_size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	add_child(instance)

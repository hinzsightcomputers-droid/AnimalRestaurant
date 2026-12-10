# OvenDoor: an oven door that opens, for baking in a close-up (BakeAction). The
# oven's model is one solid piece, so its own door is cut away (a box-shaped
# hole, meshy_hole.gdshader) and this one is put in its place: a cream door
# hinged at the bottom, with a see-through window and the gold handle, and
# behind it the oven's inside (dark enamel walls, a rack, a heating element
# along the top that glows as it heats). remove() puts the model back as it was.
# Measured from the oven model (tools/oven_front_shot: OPEN=0, 0.5 or 1 shows
# this door): positions are in the ModelFit's own space (its footprint's middle
# at x 0 and z 0, the floor at y 0, the front toward +z).
class_name OvenDoor
extends Node3D

const HOLE_SHADER := preload("res://assets/shaders/meshy_hole.gdshader")
const HOLE_MIN := Vector3(-0.39, 0.148, -0.26)   # What's cut from the model: the door, its handle, and the oven behind it.
const HOLE_MAX := Vector3(0.39, 0.612, 0.45)
const DOOR := Rect2(-0.385, 0.15, 0.77, 0.46)    # The door's face (x, y).
const DOOR_FRONT := 0.318                         # The door's front (z), at the hinge.
const DOOR_THICK := 0.03
const WINDOW := Rect2(-0.278, 0.232, 0.556, 0.263)
const HANDLE_Y := 0.56
const HANDLE_X := 0.245                           # Its two posts, either side.
const HANDLE_OUT := 0.057                         # How far the bar stands off the door.
const INNER := Rect2(-0.345, 0.178, 0.69, 0.405)  # The oven's inside (x, y), a frame's width in from the door.
const FACE := 0.29                                # The oven's front face (z): where the inside begins.
const BACK := -0.24                               # The inside's back wall (z).
const RACK_Y := 0.262                             # What bakes sits on the rack, here.
const OPEN_DEGREES := 88.0

const CREAM := Color(0.95, 0.86, 0.63)  # Matched to the model's own cream, lit the same.
const FRAME := Color(0.91, 0.81, 0.58)
const ENAMEL := Color(0.16, 0.14, 0.15)
const GOLD := Color(0.95, 0.66, 0.14)
const GLASS := Color(0.16, 0.19, 0.22, 0.55)
const GLASS_SHADER := preload("res://assets/shaders/oven_glass.gdshader")
const HEAT := Color(1.0, 0.45, 0.12)

# 0 shut, 1 wide open (lying flat, out toward you).
var open_amount := 0.0:
	set(value):
		open_amount = clampf(value, 0.0, 1.0)
		if _hinge != null:
			_hinge.rotation.x = deg_to_rad(OPEN_DEGREES) * open_amount
# How hot the oven is (0 to 1): the element glows, the inside and the window warm up.
var hot := 0.0:
	set(value):
		hot = clampf(value, 0.0, 1.0)
		_heat()

var _fit: ModelFit
var _hinge: Node3D
var _cut := {}  # MeshInstance3D -> its surface override materials before the cut.
var _enamel: StandardMaterial3D
var _glass: ShaderMaterial
var _element: StandardMaterial3D


# A door that opens on the oven model `fit`, shut, cutting the model's own door away.
static func make(fit: ModelFit) -> OvenDoor:
	var door := OvenDoor.new()
	door.name = "OvenDoor"
	door._fit = fit
	fit.add_child(door)
	door._build()
	door._cut_model()
	return door


# Where a tray sits on the rack, inside, and just out in front of the open door
# (global positions).
func rack_point() -> Vector3:
	return _fit.to_global(Vector3(0.0, RACK_Y, (FACE + BACK) * 0.5 + 0.02))


func outside_point() -> Vector3:
	return _fit.to_global(Vector3(0.0, RACK_Y + 0.02, DOOR_FRONT + 0.3))


# The middle of the door's window, out front (global): where to look at it from.
func window_point() -> Vector3:
	return _fit.to_global(Vector3(0.0, WINDOW.get_center().y, DOOR_FRONT))


# Open (or shut, to 0) over `seconds`, with the door's clunk at the end.
func swing(to: float, seconds: float) -> Tween:
	var opening := to > open_amount
	var tween := create_tween()
	tween.tween_property(self, "open_amount", to, seconds).set_trans(Tween.TRANS_SINE if opening else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if opening else Tween.EASE_IN)
	return tween


# The model as it was, and the door gone.
func remove() -> void:
	for mesh: MeshInstance3D in _cut:
		if is_instance_valid(mesh):
			var was: Array = _cut[mesh]
			for surface in was.size():
				mesh.set_surface_override_material(surface, was[surface])
	_cut.clear()
	queue_free()


func _exit_tree() -> void:
	if not _cut.is_empty():  # Freed with the oven still cut: put it back.
		for mesh: MeshInstance3D in _cut:
			if is_instance_valid(mesh):
				var was: Array = _cut[mesh]
				for surface in was.size():
					mesh.set_surface_override_material(surface, was[surface])
		_cut.clear()


# Every surface of the model draws through the hole shader, with its own look.
func _cut_model() -> void:
	for mesh: MeshInstance3D in _fit.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or self.is_ancestor_of(mesh):
			continue
		var was := []
		for surface in mesh.mesh.get_surface_count():
			was.append(mesh.get_surface_override_material(surface))
			var own := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			var hole := ShaderMaterial.new()
			hole.shader = HOLE_SHADER
			if own != null:
				hole.set_shader_parameter("base_color", own.albedo_color)
				hole.set_shader_parameter("base_texture", own.albedo_texture)
				hole.set_shader_parameter("roughness", own.roughness)
				hole.set_shader_parameter("metallic", own.metallic)
			hole.set_shader_parameter("max_blur", ToonStyle.MESHY_MAX_BLUR)
			hole.set_shader_parameter("to_fit", _fit.global_transform.affine_inverse() * mesh.global_transform)
			hole.set_shader_parameter("hole_min", HOLE_MIN)
			hole.set_shader_parameter("hole_max", HOLE_MAX)
			mesh.set_surface_override_material(surface, hole)
		_cut[mesh] = was


func _build() -> void:
	_enamel = _material(ENAMEL, 0.55)
	_enamel.emission_enabled = true
	_enamel.emission = HEAT
	_enamel.emission_energy_multiplier = 0.0
	_glass = ShaderMaterial.new()
	_glass.shader = GLASS_SHADER
	_glass.set_shader_parameter("tint", GLASS)
	_glass.set_shader_parameter("heat_color", HEAT)
	_glass.set_shader_parameter("aspect", WINDOW.size.x / WINDOW.size.y)
	_element = _material(Color(0.3, 0.12, 0.08), 0.6)
	_element.emission_enabled = true
	_element.emission = HEAT
	_element.emission_energy_multiplier = 0.0
	var cream := _material(CREAM, 0.75)
	var frame := _material(FRAME, 0.8)
	var gold := _material(GOLD, 0.35)
	gold.metallic = 0.3

	# The oven's inside: a frame round the opening, then the walls going back.
	var outer := Rect2(HOLE_MIN.x, HOLE_MIN.y, HOLE_MAX.x - HOLE_MIN.x, HOLE_MAX.y - HOLE_MIN.y)  # All of the hole, so no gap shows round the door.
	var depth := FACE - BACK
	var mid_z := (FACE + BACK) * 0.5
	var lip := 0.012
	_box(self, Vector3(outer.get_center().x, (outer.position.y + INNER.position.y) * 0.5, FACE - lip * 0.5), Vector3(outer.size.x, INNER.position.y - outer.position.y, lip), frame)
	_box(self, Vector3(outer.get_center().x, (INNER.end.y + outer.end.y) * 0.5, FACE - lip * 0.5), Vector3(outer.size.x, outer.end.y - INNER.end.y, lip), frame)
	_box(self, Vector3((outer.position.x + INNER.position.x) * 0.5, INNER.get_center().y, FACE - lip * 0.5), Vector3(INNER.position.x - outer.position.x, INNER.size.y, lip), frame)
	_box(self, Vector3((INNER.end.x + outer.end.x) * 0.5, INNER.get_center().y, FACE - lip * 0.5), Vector3(outer.end.x - INNER.end.x, INNER.size.y, lip), frame)
	var wall := 0.01
	_box(self, Vector3(INNER.get_center().x, INNER.get_center().y, BACK - wall * 0.5), Vector3(INNER.size.x, INNER.size.y, wall), _enamel)
	_box(self, Vector3(INNER.get_center().x, INNER.position.y - wall * 0.5, mid_z), Vector3(INNER.size.x + wall * 2.0, wall, depth), _enamel)
	_box(self, Vector3(INNER.get_center().x, INNER.end.y + wall * 0.5, mid_z), Vector3(INNER.size.x + wall * 2.0, wall, depth), _enamel)
	_box(self, Vector3(INNER.position.x - wall * 0.5, INNER.get_center().y, mid_z), Vector3(wall, INNER.size.y, depth), _enamel)
	_box(self, Vector3(INNER.end.x + wall * 0.5, INNER.get_center().y, mid_z), Vector3(wall, INNER.size.y, depth), _enamel)
	# The rack: bars front to back, and one across at each end.
	var steel := _material(Color(0.62, 0.62, 0.64), 0.3)
	steel.metallic = 0.6
	for i in 7:
		var x := lerpf(INNER.position.x + 0.03, INNER.end.x - 0.03, i / 6.0)
		_rod(self, Vector3(x, RACK_Y - 0.006, mid_z), depth - 0.03, 0.004, Vector3.RIGHT * 90.0, steel)
	for z in [BACK + 0.03, FACE - 0.03]:
		_rod(self, Vector3(INNER.get_center().x, RACK_Y - 0.006, z), INNER.size.x, 0.005, Vector3.BACK * 90.0, steel)
	# The heating element: a bar along the top that bends back on itself.
	for z in [mid_z - 0.08, mid_z + 0.08]:
		_rod(self, Vector3(INNER.get_center().x, INNER.end.y - 0.025, z), INNER.size.x - 0.08, 0.008, Vector3.BACK * 90.0, _element)

	# The door, on its hinge along the bottom of the front.
	_hinge = Node3D.new()
	_hinge.name = "Hinge"
	_hinge.position = Vector3(0.0, DOOR.position.y, DOOR_FRONT)
	add_child(_hinge)
	var up := func(y: float) -> float: return y - DOOR.position.y  # From the hinge.
	var slab_z := -DOOR_THICK * 0.5
	var glass_bottom: float = up.call(WINDOW.position.y)
	var glass_top: float = up.call(WINDOW.end.y)
	var door_top: float = DOOR.size.y
	# The door's face round the window (it's see-through there).
	_box(_hinge, Vector3(0.0, glass_bottom * 0.5, slab_z), Vector3(DOOR.size.x, glass_bottom, DOOR_THICK), cream)
	_box(_hinge, Vector3(0.0, (glass_top + door_top) * 0.5, slab_z), Vector3(DOOR.size.x, door_top - glass_top, DOOR_THICK), cream)
	var side := (DOOR.size.x - WINDOW.size.x) * 0.5
	for sign in [-1.0, 1.0]:
		_box(_hinge, Vector3(sign * (WINDOW.size.x + side) * 0.5, (glass_bottom + glass_top) * 0.5, slab_z), Vector3(side, glass_top - glass_bottom, DOOR_THICK), cream)
	# A soft raised rim round the door's edge, and a lighter frame round the glass.
	var rim := 0.018
	for y in [rim * 0.5, door_top - rim * 0.5]:
		_box(_hinge, Vector3(0.0, y, 0.003), Vector3(DOOR.size.x - 0.01, rim, 0.006), frame)
	for sign in [-1.0, 1.0]:
		_box(_hinge, Vector3(sign * (DOOR.size.x * 0.5 - rim * 0.5 - 0.005), door_top * 0.5, 0.003), Vector3(rim, door_top - 0.01, 0.006), frame)
	var trim := 0.012
	for y in [glass_bottom - trim * 0.5, glass_top + trim * 0.5]:
		_box(_hinge, Vector3(0.0, y, 0.002), Vector3(WINDOW.size.x + trim * 2.0, trim, 0.004), frame)
	for sign in [-1.0, 1.0]:
		_box(_hinge, Vector3(sign * (WINDOW.size.x * 0.5 + trim * 0.5), (glass_bottom + glass_top) * 0.5, 0.002), Vector3(trim, glass_top - glass_bottom, 0.004), frame)
	var pane := QuadMesh.new()  # Facing out, its UV across the window (for the shine).
	pane.size = Vector2(WINDOW.size.x, glass_top - glass_bottom)
	pane.material = _glass
	var glass := MeshInstance3D.new()
	glass.mesh = pane
	glass.position = Vector3(0.0, (glass_bottom + glass_top) * 0.5, -DOOR_THICK * 0.4)
	_hinge.add_child(glass)
	# Its inside face, seen when it's open: dark enamel, like the oven's inside.
	_box(_hinge, Vector3(0.0, glass_bottom * 0.5, -DOOR_THICK - 0.001), Vector3(INNER.size.x, glass_bottom - 0.02, 0.002), _enamel)
	_box(_hinge, Vector3(0.0, (glass_top + door_top) * 0.5, -DOOR_THICK - 0.001), Vector3(INNER.size.x, door_top - glass_top - 0.03, 0.002), _enamel)
	# The handle: a gold bar on two round posts.
	var handle_y: float = up.call(HANDLE_Y)
	_rod(_hinge, Vector3(0.0, handle_y, HANDLE_OUT), HANDLE_X * 2.0 + 0.09, 0.017, Vector3.BACK * 90.0, gold)
	for sign in [-1.0, 1.0]:
		_rod(_hinge, Vector3(sign * HANDLE_X, handle_y, HANDLE_OUT * 0.5), HANDLE_OUT, 0.013, Vector3.RIGHT * 90.0, gold)
		var knob := _ball(_hinge, Vector3(sign * HANDLE_X, handle_y, HANDLE_OUT - 0.004), 0.033, gold)
		knob.scale = Vector3(1.0, 1.0, 0.75)
	_heat()


func _heat() -> void:
	if _enamel == null:
		return
	_enamel.emission_energy_multiplier = 0.25 * hot
	_glass.set_shader_parameter("hot", hot)
	_element.emission_energy_multiplier = 3.0 * hot * hot


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


static func _box(parent: Node3D, at: Vector3, box_size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node


# A rod `length` long; it stands up (y) unless turned by `degrees`.
static func _rod(parent: Node3D, at: Vector3, length: float, radius: float, degrees: Vector3, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 12
	mesh.rings = 1
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.rotation_degrees = degrees
	parent.add_child(node)
	return node


static func _ball(parent: Node3D, at: Vector3, radius: float, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node

# CrackAction: crack acorns open with a nutcracker, one at a time. Hold the
# button and the nutcracker squeezes, harder the longer it's held: the acorn
# creaks and shakes more and more, until its shell splits ("Crack!", a dark
# line down it). Let go then and it comes apart cleanly, the nut hopping into
# the mortar. Hold on past that and it's crushed into bits (the bits still go
# in, but it scores less). Let go too soon and nothing happens: squeeze again.
# Every acorn's shell gives at a slightly different squeeze (crack_at), and
# the moment to let go lasts crack_width of it, so it's never the same count
# twice: listen and watch for the split. The mortar it fills is left in the
# session's context "mortar" (with its nuts in "kernels") for GrindAction.
class_name CrackAction
extends CookAction

const SHELL := Color(0.6, 0.38, 0.18)
const CAP := Color(0.38, 0.26, 0.14)
const KERNEL := Color(0.93, 0.84, 0.64)
const STEEL := Color(0.72, 0.73, 0.76)
const GRIP := Color(0.78, 0.16, 0.12)
const STONE := Color(0.62, 0.6, 0.57)
const STONE_INSIDE := Color(0.38, 0.36, 0.34)

@export var on_surface := "Counter"
@export var acorns := 5
@export var squeeze_speed := 0.6          # Of a full squeeze a second, while held.
@export var crack_at := Vector2(0.35, 0.68)  # Where a shell gives, picked for each acorn between these.
@export var crack_width := Vector2(0.17, 0.22)  # How long (of the squeeze) it stays split before it's crushed...
@export var split_speed := 0.4           # ...going this much slower once it's split (the shell giving): about 0.7-0.9 s to let go.
@export var crushed_score := 0.35
@export var acorn_size := 0.022           # The nut's radius across.
@export var cracker_at := Vector2(-0.14, 0.04)  # From the surface's middle (x, z).
@export var mortar_at := Vector2(0.17, 0.04)
@export var mortar_radius := 0.055

var _acorns: Array[Node3D] = []           # Waiting in a row at the back, then the one in the jaws first.
var _gives: Array[Vector2] = []           # Each acorn's [from, to] of the squeeze that splits it.
var _scores: Array[float] = []
var _kernels: Array[Node3D] = []
var _cracker: Node3D
var _arm: Node3D                          # The top arm, swinging down on its hinge.
var _mortar: Node3D
var _squeeze := 0.0
var _split := false                       # The one in the jaws has split.
var _busy := false                        # Between acorns.
var _creak_in := 0.0
var _ring: MeshInstance3D                 # "Let go now!": a bright ring round the split acorn, shrinking to nothing as it nears crushed.
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	view_distance = 0.46
	view_pitch = 34.0


func view_point() -> Vector3:
	var middle := _at((cracker_at + mortar_at) * 0.5)
	return Vector3(middle.x, _top() + 0.03, middle.z - 0.03)


func aims() -> bool:
	return false


func uses_cursor() -> bool:
	return false


func _begin() -> void:
	_rng.randomize()
	_cracker = _make_cracker()
	_cracker.position = _at(cracker_at)
	session.add_child(_cracker)
	_mortar = make_mortar(mortar_radius)
	_mortar.position = _at(mortar_at)
	session.add_child(_mortar)
	for i in acorns:
		var acorn := make_acorn(acorn_size)
		acorn.position = _waiting_spot(i)
		session.add_child(acorn)
		_acorns.append(acorn)
		var from := _rng.randf_range(crack_at.x, crack_at.y)
		_gives.append(Vector2(from, from + _rng.randf_range(crack_width.x, crack_width.y)))
	_ring = _make_ring()
	session.add_child(_ring)
	_next_in()


func end() -> void:
	if is_instance_valid(_cracker):
		_cracker.queue_free()
	if is_instance_valid(_ring):
		_ring.queue_free()


func update(delta: float, input: CookInput) -> void:
	session.set_status("Let go now!" if _split and not _busy else "Acorns cracked: %d of %d" % [_scores.size(), acorns])
	if _busy or _acorns.is_empty():
		_ring.visible = false
		_squeeze = maxf(_squeeze - delta * 3.0, 0.0)
		_pose_arm(delta)
		return
	var acorn := _acorns[0]
	var gives := _gives[0]
	if input.held:
		_squeeze += squeeze_speed * (split_speed if _split else 1.0) * delta
		_creak_in -= delta
		if _creak_in <= 0.0 and not _split:  # Creaking faster, and higher, the harder it's squeezed.
			_creak_in = lerpf(0.32, 0.12, minf(_squeeze / gives.x, 1.0))
			session.play_sound("creak", acorn.position, lerpf(-14.0, -6.0, minf(_squeeze / gives.x, 1.0)), lerpf(0.8, 1.35, minf(_squeeze / gives.x, 1.0)))
		if not _split and _squeeze >= gives.x:
			_split = true
			_show_split(acorn)
		elif _split and _squeeze >= gives.y:
			_crush(acorn)
	elif input.just_released:
		if _split:
			_crack_open(acorn)
		elif _squeeze > 0.05:
			session.pop_text("Not yet... squeeze harder", acorn.position, -1)
			_squeeze = 0.0
	if not input.held and not _busy:
		_squeeze = maxf(_squeeze - delta * 2.5, 0.0)
	# Strain shows: it shakes and squashes more the harder it's squeezed. Once
	# it's split it goes still (the shell has given), and the ring says let go.
	if not _busy:
		var strain := clampf(_squeeze / gives.x, 0.0, 1.0)
		var shake := (0.0015 + strain * 0.003) * strain if input.held and not _split else 0.0
		acorn.position = _in_jaws() + Vector3(_rng.randf_range(-shake, shake), 0.0, _rng.randf_range(-shake, shake))
		acorn.scale = Vector3(1.0 + strain * 0.08, 1.0 - strain * 0.12, 1.0 + strain * 0.08)
	_show_ring(not _busy and _split, gives)
	_pose_arm(delta)


# The ring round a split acorn: full size the moment it splits, shrinking to
# nothing as the squeeze nears crushing it, and pulsing so it can't be missed.
func _show_ring(on: bool, gives: Vector2) -> void:
	_ring.visible = on and not _acorns.is_empty()
	if not _ring.visible:
		return
	var left := clampf((gives.y - _squeeze) / maxf(gives.y - gives.x, 0.001), 0.0, 1.0)
	var pulse := 1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.025)
	_ring.position = _acorns[0].position + Vector3(0.0, acorn_size * 0.2, 0.0)
	_ring.scale = Vector3.ONE * maxf(lerpf(0.55, 1.0, left) * pulse, 0.01)
	var paint := _ring.material_override as StandardMaterial3D
	paint.albedo_color = Color(1.0, 0.25, 0.15).lerp(Color(0.45, 1.0, 0.35), left)  # Green, turning red as time runs out.


func _make_ring() -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = acorn_size * 2.0
	torus.outer_radius = acorn_size * 2.5
	ring.mesh = torus
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.no_depth_test = true  # Seen through the nutcracker's jaws.
	paint.render_priority = 2
	ring.material_override = paint
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	return ring


# For a reel: hold till it's split, then let go in the middle of the moment.
func scripted_hold(_delta: float, _input: CookInput) -> bool:
	if _busy or _acorns.is_empty():
		return false
	return _squeeze < (_gives[0].x + _gives[0].y) * 0.5


func _show_split(acorn: Node3D) -> void:
	session.play_sound("crack", acorn.position, -2.0)
	session.pop_text("Crack! Let go!", acorn.position + Vector3(0.0, 0.04, 0.0), 1)
	var line := acorn.get_node_or_null("Split") as Node3D
	if line != null:
		line.visible = true
	session.wobble(acorn, 0.35)


func _crack_open(acorn: Node3D) -> void:
	_scores.append(1.0)
	session.pop_text("Clean!", acorn.position, 1)
	session.play_sound("crack", acorn.position, -6.0, 1.3)
	_busy = true
	# The shell's halves fall away to either side and the nut hops into the mortar.
	for side in [-1.0, 1.0]:
		var half := _shell_half(side)
		half.position = acorn.position
		session.add_child(half)
		var off := half.create_tween()
		var land := acorn.position + Vector3(side * 0.05, -acorn_size * 0.6, 0.02)
		off.tween_property(half, "position", (acorn.position + land) * 0.5 + Vector3(0.0, 0.03, 0.0), 0.12).set_ease(Tween.EASE_OUT)
		off.tween_property(half, "position", land, 0.14).set_ease(Tween.EASE_IN)
		off.parallel().tween_property(half, "rotation:z", side * 1.6, 0.26)
		off.tween_interval(0.6)
		off.tween_property(half, "scale", Vector3.ONE * 0.01, 0.25)
		off.tween_callback(half.queue_free)
	_acorns.pop_front()
	_gives.pop_front()
	acorn.queue_free()
	_to_mortar([_kernel(acorn_size * 0.8)])


func _crush(acorn: Node3D) -> void:
	_scores.append(crushed_score)
	session.pop_text("Crushed!", acorn.position, -1)
	session.play_sound("crunch", acorn.position, -2.0)
	session.burst(acorn.position, SHELL, 12, 0.3)
	session.burst(acorn.position, KERNEL, 6, 0.2)
	_busy = true
	_acorns.pop_front()
	_gives.pop_front()
	acorn.queue_free()
	_to_mortar([_kernel(acorn_size * 0.4), _kernel(acorn_size * 0.35), _kernel(acorn_size * 0.3)])


# The nut (or its bits) hop over into the mortar; then the next acorn.
func _to_mortar(bits: Array) -> void:
	var into := _mortar_floor()
	var hop: Tween = null
	for i in bits.size():
		var bit: Node3D = bits[i]
		bit.position = _in_jaws()
		session.add_child(bit)
		var spot := into + Vector3(_rng.randf_range(-0.02, 0.02), 0.0, _rng.randf_range(-0.015, 0.015)) + Vector3(0.0, _kernels.size() * 0.002, 0.0)
		hop = bit.create_tween()
		hop.tween_interval(0.1 + i * 0.05)
		hop.tween_property(bit, "position", (bit.position + spot) * 0.5 + Vector3(0.0, 0.07, 0.0), 0.18).set_ease(Tween.EASE_OUT)
		hop.tween_property(bit, "position", spot, 0.16).set_ease(Tween.EASE_IN)
		hop.tween_callback(session.play_sound.bind("clack", spot, -12.0, 1.6))
		_kernels.append(bit)
	await hop.finished
	await session.get_tree().create_timer(0.15).timeout
	_squeeze = 0.0
	_split = false
	if _acorns.is_empty():
		session.context["mortar"] = _mortar
		session.context["kernels"] = _kernels
		session.context["mortar_radius"] = mortar_radius
		var cracked := _scores.filter(func(s): return s >= 1.0).size()
		session.pop_text("All cracked!" if cracked == acorns else "%d of %d clean" % [cracked, acorns], _mortar.position, CookSession.mood_of(average(_scores)))
		finish(average(_scores))
		return
	_next_in()


# The next acorn rolls along from the row into the jaws.
func _next_in() -> void:
	_busy = true
	var acorn := _acorns[0]
	var roll := acorn.create_tween()
	roll.tween_property(acorn, "position", _in_jaws(), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for i in range(1, _acorns.size()):
		_acorns[i].create_tween().tween_property(_acorns[i], "position", _waiting_spot(i - 1), 0.3).set_trans(Tween.TRANS_QUAD)
	await roll.finished
	session.play_sound("plop", acorn.position, -12.0, 1.7)
	_busy = false


func _pose_arm(delta: float) -> void:
	var goal := lerpf(0.42, 0.06, clampf(_squeeze * 5.0, 0.0, 1.0)) - clampf(_squeeze, 0.0, 1.0) * 0.07  # Comes down to the acorn, then bites in.
	if _busy and _acorns.is_empty():
		goal = 0.42
	_arm.rotation.z = lerp_angle(_arm.rotation.z, goal, 1.0 - exp(-20.0 * delta))


func _at(offset: Vector2) -> Vector3:
	var surface := session.surface(on_surface)
	return Vector3(surface.position.x + offset.x, _top(), surface.position.z + offset.y)


func _top() -> float:
	return session.surface(on_surface).position.y if session.surface(on_surface) != null else session.work_height


func _in_jaws() -> Vector3:
	return _cracker.position + Vector3(-0.025, acorn_size * 1.25 + 0.008, 0.0)


func _waiting_spot(i: int) -> Vector3:
	return _at(cracker_at + Vector2(-0.12 + i * 0.055, -0.15)) + Vector3(0.0, acorn_size * 1.25, 0.0)


func _mortar_floor() -> Vector3:
	return _mortar.position + Vector3(0.0, mortar_radius * 0.75, 0.0)


# A nutcracker lying on the counter side on, handles to the right: a bottom
# arm, and a top one hinged at the left end that comes down onto the acorn
# (seen from the front, between them).
func _make_cracker() -> Node3D:
	var cracker := Node3D.new()
	var steel := _paint(STEEL, 0.35)
	var grip := _paint(GRIP)
	_box(cracker, Vector3(0.17, 0.008, 0.024), Vector3(0.03, 0.004, 0.0), steel)  # Bottom arm.
	_box(cracker, Vector3(0.06, 0.013, 0.03), Vector3(0.09, 0.0065, 0.0), grip)
	var hinge := _box(cracker, Vector3(0.014, 0.075, 0.03), Vector3(-0.058, 0.0375, 0.0), steel)
	hinge.name = "Hinge"
	_arm = Node3D.new()
	_arm.position = Vector3(-0.058, 0.07, 0.0)
	cracker.add_child(_arm)
	_box(_arm, Vector3(0.18, 0.008, 0.024), Vector3(0.09, 0.0, 0.0), steel)
	_box(_arm, Vector3(0.06, 0.013, 0.03), Vector3(0.15, 0.002, 0.0), grip)
	_arm.rotation.z = 0.42
	return cracker


# An acorn standing on its point, cap up, and the split that shows when it cracks.
static func make_acorn(radius: float) -> Node3D:
	var acorn := Node3D.new()
	var nut := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.5
	shape.material = _paint(SHELL, 0.45)
	nut.mesh = shape
	acorn.add_child(nut)
	var cap := MeshInstance3D.new()
	var dome := SphereMesh.new()
	dome.radius = radius * 1.12
	dome.height = radius * 1.1
	dome.is_hemisphere = true
	dome.material = _paint(CAP)
	cap.mesh = dome
	cap.position.y = radius * 0.62
	acorn.add_child(cap)
	var stem := MeshInstance3D.new()
	var stick := CylinderMesh.new()
	stick.top_radius = radius * 0.12
	stick.bottom_radius = radius * 0.16
	stick.height = radius * 0.5
	stick.material = _paint(CAP.darkened(0.2))
	stem.mesh = stick
	stem.position.y = radius * 1.3
	acorn.add_child(stem)
	var split := MeshInstance3D.new()
	var line := BoxMesh.new()
	line.size = Vector3(radius * 0.12, radius * 1.5, radius * 0.12)
	line.material = _paint(Color(0.16, 0.08, 0.03))
	split.mesh = line
	split.name = "Split"
	split.position = Vector3(0.0, -radius * 0.15, radius * 0.97)
	split.rotation.z = 0.12
	split.visible = false
	acorn.add_child(split)
	return acorn


# A stone mortar: the bowl, and its darker hollow on top.
static func make_mortar(radius: float) -> Node3D:
	var mortar := Node3D.new()
	var bowl := MeshInstance3D.new()
	var outside := CylinderMesh.new()
	outside.top_radius = radius
	outside.bottom_radius = radius * 0.8
	outside.height = radius * 0.9
	outside.material = _paint(STONE)
	bowl.mesh = outside
	bowl.position.y = radius * 0.45
	mortar.add_child(bowl)
	var hollow := MeshInstance3D.new()
	var inside := CylinderMesh.new()
	inside.top_radius = radius * 0.8
	inside.bottom_radius = radius * 0.8
	inside.height = 0.003
	inside.material = _paint(STONE_INSIDE)
	hollow.mesh = inside
	hollow.position.y = radius * 0.9
	mortar.add_child(hollow)
	return mortar


func _kernel(radius: float) -> Node3D:
	var kernel := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.2
	shape.material = _paint(KERNEL)
	kernel.mesh = shape
	kernel.rotation = Vector3(_rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU), 0.0)
	return kernel


func _shell_half(side: float) -> Node3D:
	var half := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = acorn_size
	shape.height = acorn_size * 1.2
	shape.is_hemisphere = true
	shape.material = _paint(SHELL, 0.45)
	half.mesh = shape
	half.rotation.z = side * PI * 0.5
	return half


func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node


static func _paint(color: Color, shine := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = shine * 0.5
	material.roughness = 1.0 - shine
	return material

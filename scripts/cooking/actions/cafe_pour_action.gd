# CafePourAction: a café drink's pour (the 24-Hour Café, data/cafe.json). A
# cup stands on the saucer: a DrinkModel in the drink's look (the session's
# context "look"), made by the first step that needs it and kept in the
# context's "cup". Hold the button to pour and let go at the dashed line. The
# espresso shot runs from the machine's spout above; milk, cold brew and the
# like from a jug that tips. What's in the cup turns toward the color poured
# in, by how much of it there is. The closer to the line, the better; well
# past it, it spills over the rim.
class_name CafePourAction
extends CookAction

@export var on_surface := "Saucer"
@export var liquid := Color(0.24, 0.14, 0.08)
@export var liquid_name := "Espresso"
@export_enum("spout", "jug") var from := "spout"
@export var line := 0.3            # Fill to here (a share of the cup: 0.8 is full).
@export var pour_speed := 0.2      # Of the cup, a second.
@export var spill_past := 0.15     # This far over the line and it runs over.
@export_group("Feel")
@export var perfect_gap := 0.015
@export var worst_gap := 0.1

var _cup: DrinkModel
var _start := 0.0                  # How full it was before this pour.
var _level := 0.0
var _poured := false
var _ring: MeshInstance3D
var _stream: MeshInstance3D
var _jug: Node3D
var _sound: AudioStreamPlayer3D
var _color_before := Color.WHITE


func _init() -> void:
	view_distance = 0.5
	view_pitch = 30.0


func view_point() -> Vector3:
	return session.surface(on_surface).position + Vector3(0.0, DrinkModel.HEIGHT * 0.55, 0.0)


func aims() -> bool:
	return false


# The cup on the saucer, made once for the whole drink.
static func cup_of(cook_session: CookSession, surface_name := "Saucer") -> DrinkModel:
	var cup: DrinkModel = cook_session.context.get("cup")
	if cup != null and is_instance_valid(cup):
		return cup
	var look: Dictionary = cook_session.context.get("look", { "color": "#4a2c1a", "vessel": "mug" })
	cup = DrinkModel.make(look, 0.0, false)
	cook_session.add_child(cup)
	cup.position = cook_session.surface(surface_name).position
	cook_session.context["cup"] = cup
	cook_session.context["poured"] = Color(0, 0, 0, 0)  # What's in it so far (alpha: how much).
	return cup


func _begin() -> void:
	_cup = cup_of(session, on_surface)
	_start = _cup._fill
	_level = _start
	_color_before = session.context.get("poured", Color(0, 0, 0, 0))
	var top := _cup.position + Vector3(0.0, DrinkModel.HEIGHT * DrinkModel.FULL * line, 0.0)
	_ring = session.make_ring(DrinkModel.RADIUS * 0.92, Color(1.0, 1.0, 1.0, 0.85))
	_ring.position = top
	_stream = MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.004 if from == "spout" else 0.006
	tube.bottom_radius = tube.top_radius
	tube.height = 1.0
	var paint := StandardMaterial3D.new()
	paint.albedo_color = liquid
	paint.roughness = 0.3
	tube.material = paint
	_stream.mesh = tube
	_stream.visible = false
	session.add_child(_stream)
	if from == "spout":
		_jug = _make_spout()
		_jug.position = _cup.position + Vector3(0.0, DrinkModel.HEIGHT + 0.07, 0.0)
	else:
		_jug = make_jug(liquid)
		_jug.position = _cup.position + Vector3(DrinkModel.RADIUS + 0.045, DrinkModel.HEIGHT + 0.02, 0.0)
	session.add_child(_jug)
	_sound = session.loop_sound("pour", -14.0)
	_sound.position = _cup.position


func end() -> void:
	for node in [_ring, _stream, _jug, _sound]:
		if is_instance_valid(node):
			node.queue_free()


func update(delta: float, input: CookInput) -> void:
	if done:
		return
	var pouring := input.held and not input.settling
	if from == "jug":
		_jug.rotation.z = lerpf(_jug.rotation.z, 1.15 if pouring else 0.0, 1.0 - exp(-12.0 * delta))
	if pouring:
		_poured = true
		_level += pour_speed * delta
		_cup.set_fill(_level)
		_tint()
		if not _sound.playing:
			_sound.play()
	elif _sound.playing:
		_sound.stop()
	_show_stream(pouring)
	session.set_status("%s: %d%% of the line" % [liquid_name, roundi((_level - _start) / maxf(line - _start, 0.01) * 100.0)])
	if _level >= line + spill_past:
		_done_pouring(true)
	elif _poured and input.just_released:
		_done_pouring(false)


# The cup's color: what was in it, and this, by how much of each.
func _tint() -> void:
	var before_amount := _start
	var this_amount := _level - _start
	var mixed := liquid
	if before_amount > 0.0 and _color_before.a > 0.0:
		mixed = Color(_color_before.r, _color_before.g, _color_before.b).lerp(liquid, this_amount / (before_amount + this_amount))
	session.context["poured"] = Color(mixed.r, mixed.g, mixed.b, 1.0)
	_cup._paint.set_shader_parameter("drink", mixed)


func _show_stream(on: bool) -> void:
	_stream.visible = on
	if not on:
		return
	var from_y := _jug.position.y - (0.035 if from == "spout" else -0.02)
	var to_y := _cup.position.y + _cup.level()
	var x := _cup.position.x + (0.0 if from == "spout" else DrinkModel.RADIUS * 0.3)
	(_stream.mesh as CylinderMesh).height = maxf(from_y - to_y, 0.005)
	_stream.position = Vector3(x, (from_y + to_y) * 0.5, _cup.position.z)


func _done_pouring(spilled: bool) -> void:
	_sound.stop()
	_stream.visible = false
	_ring.visible = false
	var gap := absf(_level - line)
	var score := 0.2 if spilled else 1.0 - clampf((gap - perfect_gap) / (worst_gap - perfect_gap), 0.0, 1.0)
	if spilled:
		_level = 1.0
		_cup.set_fill(_level)
	var top := _cup.position + Vector3(0.0, DrinkModel.HEIGHT + 0.03, 0.0)
	if spilled:
		session.pop_text("It ran over!", top, -1)
	else:
		session.pop_text("Right to the line!" if score >= 0.8 else ("A touch much" if _level > line else "A touch short"), top, CookSession.mood_of(score))
	finish(score)


# For a reel: hold until the line, then let go.
func scripted_hold(_delta: float, _input: CookInput) -> bool:
	return not done and _level < line - 0.004


# The espresso machine's group head: a steel block with two little spouts.
func _make_spout() -> Node3D:
	var head := Node3D.new()
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.7, 0.72, 0.75)
	steel.metallic = 0.7
	steel.roughness = 0.3
	var block := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.11, 0.05, 0.11)
	box.material = steel
	block.mesh = box
	block.position.y = 0.02
	head.add_child(block)
	var handle := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(0.16, 0.018, 0.022)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.12, 0.1, 0.09)
	bar.material = black
	handle.mesh = bar
	handle.position = Vector3(0.12, 0.0, 0.0)
	head.add_child(handle)
	for side in [-1.0, 1.0]:
		var spout := MeshInstance3D.new()
		var tube := CylinderMesh.new()
		tube.top_radius = 0.006
		tube.bottom_radius = 0.004
		tube.height = 0.03
		tube.material = steel
		spout.mesh = tube
		spout.position = Vector3(side * 0.012, -0.02, 0.0)
		head.add_child(spout)
	return head


# A little steel milk jug, spout toward the cup (-x), that tips to pour.
static func make_jug(liquid_color: Color) -> Node3D:
	var jug := Node3D.new()
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.78, 0.8, 0.83)
	steel.metallic = 0.6
	steel.roughness = 0.25
	var body := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.03
	tube.bottom_radius = 0.036
	tube.height = 0.08
	tube.material = steel
	body.mesh = tube
	body.position = Vector3(0.0, 0.04, 0.0)
	jug.add_child(body)
	var inside := MeshInstance3D.new()
	var top := CylinderMesh.new()
	top.top_radius = 0.028
	top.bottom_radius = 0.028
	top.height = 0.004
	var paint := StandardMaterial3D.new()
	paint.albedo_color = liquid_color
	top.material = paint
	inside.mesh = top
	inside.position = Vector3(0.0, 0.07, 0.0)
	jug.add_child(inside)
	var spout := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.03, 0.012, 0.02)
	box.material = steel
	spout.mesh = box
	spout.position = Vector3(-0.038, 0.076, 0.0)
	jug.add_child(spout)
	return jug

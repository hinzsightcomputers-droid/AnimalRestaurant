# CakeBatterAction: the birthday cake's first step. A round tin sits on the
# tray; hold the button to pour the batter in and let go at the dashed line.
# The closer to the line, the better; well past it, it spills over the rim.
# The batter becomes the cake (the session's context "cookies", one piece) for
# the steps after: BakeAction bakes and raises it, IceAction ices it.
class_name CakeBatterAction
extends CookAction

@export var on_surface := "Tray"
@export var cake_radius := 0.15
@export var tin_height := 0.07
@export var line_share := 0.6          # The line, as a share of the tin's height.
@export var pour_speed := 0.022        # Meters of batter a second.
@export var spill_share := 1.3         # Past this many times the line, it spills.
@export var batter := Color(0.97, 0.88, 0.62)
@export_group("Feel")
@export var perfect_gap := 0.002
@export var worst_gap := 0.016

var _tin: Node3D
var _cake: MeshInstance3D
var _line: MeshInstance3D
var _jug: Node3D
var _level := 0.0
var _poured := false
var _sound: AudioStreamPlayer3D


func _init() -> void:
	view_distance = 0.55
	view_pitch = 40.0


func view_point() -> Vector3:
	return session.surface(on_surface).position + Vector3(0.0, tin_height * 0.5, 0.0)


func aims() -> bool:
	return false


func _target() -> float:
	return tin_height * line_share


func _begin() -> void:
	var tray := session.surface(on_surface)
	_tin = Node3D.new()
	tray.add_child(_tin)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.62, 0.64, 0.68)
	metal.metallic = 0.6
	metal.roughness = 0.35
	var base := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = cake_radius + 0.006
	disc.bottom_radius = cake_radius + 0.006
	disc.height = 0.003
	disc.material = metal
	base.mesh = disc
	base.position.y = 0.0015
	_tin.add_child(base)
	for i in 36:  # The rim, a ring of thin strips.
		var angle := TAU * i / 36.0
		var strip := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(TAU * (cake_radius + 0.006) / 36.0 + 0.002, tin_height, 0.003)
		box.material = metal
		strip.mesh = box
		strip.position = Vector3(cos(angle), 0.0, sin(angle)) * (cake_radius + 0.006) + Vector3(0.0, tin_height * 0.5, 0.0)
		strip.rotation.y = -angle + PI * 0.5
		_tin.add_child(strip)
	_cake = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = cake_radius
	mesh.bottom_radius = cake_radius
	mesh.height = 0.001
	var paint := StandardMaterial3D.new()
	paint.albedo_color = batter
	paint.roughness = 0.8
	mesh.material = paint
	_cake.mesh = mesh
	_cake.visible = false
	_cake.set_meta("food", true)  # Kept in the plate's look (CookSession.snapshot).
	tray.add_child(_cake)
	_line = session.make_ring(cake_radius - 0.002, Color(1.0, 1.0, 1.0, 0.85))
	_line.position = tray.position + Vector3(0.0, _target(), 0.0)
	_jug = _make_jug()
	session.add_child(_jug)
	_jug.position = tray.position + Vector3(cake_radius * 0.6, tin_height + 0.08, 0.0)
	_jug.rotation.z = 0.0
	_sound = session.loop_sound("pour", -14.0)
	_sound.position = _jug.position


func end() -> void:
	for node in [_line, _jug, _sound]:
		if is_instance_valid(node):
			node.queue_free()


func update(delta: float, input: CookInput) -> void:
	if done:
		return
	var pouring := input.held and not input.settling
	_jug.rotation.z = lerpf(_jug.rotation.z, 1.1 if pouring else 0.0, 1.0 - exp(-12.0 * delta))
	if pouring:
		_poured = true
		_level += pour_speed * delta
		if not _sound.playing:
			_sound.play()
	elif _sound.playing:
		_sound.stop()
	_show_level()
	session.set_status("Batter: %d%% of the line" % roundi(_level / _target() * 100.0))
	if _level >= _target() * spill_share:
		_done_pouring(true)
	elif _poured and input.just_released:
		_done_pouring(false)


func _show_level() -> void:
	_cake.visible = _level > 0.0
	var mesh := _cake.mesh as CylinderMesh
	mesh.height = maxf(_level, 0.001)
	_cake.position = Vector3(0.0, mesh.height * 0.5 + 0.003, 0.0)
	_cake.set_meta("top", mesh.height * 0.5)


func _done_pouring(spilled: bool) -> void:
	_sound.stop()
	_jug.visible = false
	_line.visible = false
	var gap := absf(_level - _target())
	var score := 0.15 if spilled else 1.0 - clampf((gap - perfect_gap) / (worst_gap - perfect_gap), 0.0, 1.0)
	var top := session.surface(on_surface).position + Vector3(0.0, _level + 0.02, 0.0)
	if spilled:
		session.pop_text("It spilled over!", top, -1)
	else:
		session.pop_text("Right to the line!" if score >= 0.8 else ("A bit much" if _level > _target() else "A bit shallow"), top, CookSession.mood_of(score))
	session.context["cookies"] = [_cake]
	session.context["cake"] = _cake
	session.context["tin"] = _tin
	finish(score)


# For a reel: hold until the line, then let go.
func scripted_hold(_delta: float, _input: CookInput) -> bool:
	return not done and _level < _target()


# A cream jug, spout to the left, that tips to pour.
func _make_jug() -> Node3D:
	var jug := Node3D.new()
	var body := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.032
	tube.bottom_radius = 0.038
	tube.height = 0.08
	var cream := StandardMaterial3D.new()
	cream.albedo_color = Color(0.96, 0.93, 0.85)
	tube.material = cream
	body.mesh = tube
	body.position = Vector3(0.0, 0.04, 0.0)
	jug.add_child(body)
	var spout := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.03, 0.012, 0.02)
	box.material = cream
	spout.mesh = box
	spout.position = Vector3(-0.04, 0.075, 0.0)
	jug.add_child(spout)
	return jug

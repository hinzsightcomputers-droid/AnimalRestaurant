# CafeSteamAction: steam the milk for a café drink (the 24-Hour Café), or whip
# a topping: a steel jug on the counter with the machine's steam wand in it.
# Hold the button and it heats (steam puffs, the foam rises in the jug, the
# needle climbs a gauge beside it); let go with the needle in the green band.
# Short of it the milk's flat and cool; past it, it's scalded (it spits and the
# gauge goes red). The nearer the band's middle, the better. Foam made here is
# the session's context "foam" (0..1) for the steps after.
class_name CafeSteamAction
extends CookAction

@export var on_surface := "Counter"
@export var what := "Milk"
@export var milk := Color(0.97, 0.95, 0.9)
@export var heat_seconds := 2.6     # Held this long, the needle reaches the top.
@export var band_from := 0.62
@export var band_to := 0.8
@export var cool_word := "Still cool"
@export var right_word := "Silky!"
@export var hot_word := "Scalded!"

var _jug: Node3D
var _foam: MeshInstance3D
var _wand: MeshInstance3D
var _gauge: Node3D
var _needle: MeshInstance3D
var _steam: CPUParticles3D
var _sound: AudioStreamPlayer3D
var _heat := 0.0
var _started := false
var _red: StandardMaterial3D


func _init() -> void:
	view_distance = 0.55
	view_pitch = 22.0


func view_point() -> Vector3:
	return session.surface(on_surface).position + Vector3(0.04, 0.07, 0.0)


func aims() -> bool:
	return false


func _begin() -> void:
	var at := session.surface(on_surface).position
	_jug = Node3D.new()
	session.add_child(_jug)
	_jug.position = at
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.8, 0.82, 0.85)
	steel.metallic = 0.65
	steel.roughness = 0.25
	var body := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.038
	tube.bottom_radius = 0.045
	tube.height = 0.1
	tube.material = steel
	body.mesh = tube
	body.position.y = 0.05
	_jug.add_child(body)
	_foam = MeshInstance3D.new()
	var top := CylinderMesh.new()
	top.top_radius = 0.034
	top.bottom_radius = 0.036
	top.height = 0.01
	var paint := StandardMaterial3D.new()
	paint.albedo_color = milk
	paint.roughness = 0.9
	top.material = paint
	_foam.mesh = top
	_foam.position.y = 0.07
	_jug.add_child(_foam)
	_wand = MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.005
	rod.bottom_radius = 0.005
	rod.height = 0.2
	rod.material = steel
	_wand.mesh = rod
	_wand.position = Vector3(-0.01, 0.13, 0.0)
	_wand.rotation.z = 0.3
	_jug.add_child(_wand)
	_steam = CPUParticles3D.new()
	_steam.emitting = false
	_steam.amount = 24
	_steam.lifetime = 0.9
	_steam.direction = Vector3.UP
	_steam.spread = 25.0
	_steam.initial_velocity_min = 0.08
	_steam.initial_velocity_max = 0.16
	_steam.gravity = Vector3(0.0, 0.05, 0.0)
	_steam.scale_amount_min = 0.5
	_steam.scale_amount_max = 1.0
	var puff := SphereMesh.new()
	puff.radius = 0.012
	puff.height = 0.024
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(1.0, 1.0, 1.0, 0.45)
	white.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = white
	_steam.mesh = puff
	_steam.position.y = 0.1
	_jug.add_child(_steam)
	_build_gauge(at + Vector3(0.11, 0.0, 0.0))
	_sound = session.loop_sound("sizzle", -18.0)
	_sound.position = at


func _build_gauge(at: Vector3) -> void:
	_gauge = Node3D.new()
	session.add_child(_gauge)
	_gauge.position = at
	var height := 0.14
	_bar(Vector3(0.0, height * 0.5, 0.0), Vector3(0.024, height, 0.006), Color(0.2, 0.17, 0.15))
	var band := _bar(Vector3(0.0, height * (band_from + band_to) * 0.5, 0.004), Vector3(0.024, height * (band_to - band_from), 0.003), Color(0.35, 0.8, 0.4))
	band.set_meta("band", true)
	_red = StandardMaterial3D.new()
	_red.albedo_color = Color(0.9, 0.25, 0.2)
	_red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_needle = _bar(Vector3(0.0, 0.0, 0.008), Vector3(0.036, 0.005, 0.003), Color(1.0, 0.95, 0.8))
	_gauge.set_meta("height", height)


func _bar(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var bar := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = paint
	bar.mesh = box
	bar.position = at
	_gauge.add_child(bar)
	return bar


func end() -> void:
	for node in [_jug, _gauge, _sound]:
		if is_instance_valid(node):
			node.queue_free()


func update(delta: float, input: CookInput) -> void:
	if done:
		return
	var steaming := input.held and not input.settling
	if steaming:
		_started = true
		_heat += delta / heat_seconds
		if not _sound.playing:
			_sound.play()
	elif _sound.playing:
		_sound.stop()
	_steam.emitting = steaming
	_wand.position.x = -0.01 + sin(Time.get_ticks_msec() * 0.03) * 0.0015 * (1.0 if steaming else 0.0)
	var foam := clampf(_heat / band_to, 0.0, 1.2)
	_foam.position.y = 0.07 + 0.022 * foam
	_needle.position.y = float(_gauge.get_meta("height")) * clampf(_heat, 0.0, 1.0)
	if _heat > band_to:
		_needle.material_override = _red
	session.set_status("%s: %s" % [what, cool_word if _heat < band_from else (right_word.trim_suffix("!") if _heat <= band_to else hot_word.trim_suffix("!"))])
	if _heat >= 1.0:
		_done(true)
	elif _started and input.just_released:
		_done(false)


func _done(too_long: bool) -> void:
	_sound.stop()
	_steam.emitting = false
	var middle := (band_from + band_to) * 0.5
	var half := (band_to - band_from) * 0.5
	var off := absf(_heat - middle)
	var score := 1.0 if off <= half * 0.4 else clampf(1.0 - (off - half * 0.4) / (half * 2.6), 0.15, 1.0)
	if too_long:
		score = 0.15
	session.context["foam"] = clampf(_heat / band_to, 0.0, 1.0)
	var word := right_word if _heat >= band_from and _heat <= band_to else (cool_word if _heat < band_from else hot_word)
	session.pop_text(word, _jug.position + Vector3(0.0, 0.18, 0.0), CookSession.mood_of(score))
	finish(score)


# For a reel: hold to the band's middle, then let go.
func scripted_hold(_delta: float, _input: CookInput) -> bool:
	return not done and _heat < (band_from + band_to) * 0.5

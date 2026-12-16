# CandleAction: the birthday cake's last step. Move the candle over the cake
# (the session's context "cake") and press the button to push it in; the
# nearer the middle, the better. Then a lit match comes over: press again to
# light the wick. It burns on while the cake's carried out.
class_name CandleAction
extends CookAction

@export var candle_color := Color(0.55, 0.75, 0.98)
@export var stripe_color := Color(1.0, 1.0, 1.0)
@export var candle_height := 0.05

var _cake: MeshInstance3D
var _middle := Vector2.ZERO
var _radius := 0.15
var _candle: Node3D
var _match: Node3D
var _phase := 0                       # 0 placing, 1 lighting, 2 lit.
var _place_score := 1.0
var _time := 0.0


func _init() -> void:
	view_distance = 0.45
	view_pitch = 48.0


func view_point() -> Vector3:
	return Vector3(_middle.x, _top() + 0.02, _middle.y)


func uses_cursor() -> bool:
	return false  # The candle shows the spot.


func cursor_height() -> float:
	return _top()


func cursor_area() -> Rect2:
	return Rect2(_middle - Vector2.ONE * _radius, Vector2.ONE * _radius * 2.0)


func _top() -> float:
	if _cake == null:
		return session.work_height
	return session.to_local(_cake.global_position).y + CookSession.top_of(_cake) * _cake.scale.y + 0.006


func _begin() -> void:
	_cake = session.context.get("cake") as MeshInstance3D
	if _cake == null:
		finish(1.0)
		return
	var at := session.to_local(_cake.global_position)
	_middle = Vector2(at.x, at.z)
	_radius = (_cake.mesh as CylinderMesh).top_radius * _cake.scale.x
	_candle = _make_candle()
	session.add_child(_candle)
	_candle.position = Vector3(_middle.x + _radius * 0.6, _top() + 0.04, _middle.y + _radius * 0.4)


func end() -> void:
	if is_instance_valid(_match):
		_match.queue_free()


func update(delta: float, input: CookInput) -> void:
	if done or _cake == null:
		return
	_time += delta
	var spot := Vector2(input.cursor.x, input.cursor.z)
	match _phase:
		0:
			session.set_status("Put the candle in the middle")
			_candle.position = _candle.position.lerp(Vector3(spot.x, _top() + 0.03, spot.y), 1.0 - exp(-20.0 * delta))
			if input.just_pressed and not input.settling:
				var landed := Vector2(_candle.position.x, _candle.position.z)
				var off := landed.distance_to(_middle) / _radius
				_place_score = 1.0 - clampf((off - 0.08) / 0.7, 0.0, 1.0)
				_candle.position = Vector3(landed.x, _top() - 0.008, landed.y)
				session.play_sound("plop", _candle.position, -8.0, 1.3)
				session.pop_text("Right in the middle!" if _place_score >= 0.85 else "A little off-centre", _candle.position + Vector3(0.0, 0.07, 0.0), CookSession.mood_of(_place_score))
				_candle.reparent(_cake.get_parent())
				_match = _make_match()
				session.add_child(_match)
				_phase = 1
		1:
			session.set_status("Press to light the candle")
			var wick := session.to_local(_candle.global_position) + Vector3(0.012, candle_height + 0.012, 0.0)
			_match.position = _match.position.lerp(wick, 1.0 - exp(-6.0 * delta))
			if input.just_pressed and _match.position.distance_to(wick) < 0.03:
				_light()


func _light() -> void:
	_phase = 2
	_match.queue_free()
	var flame := MeshInstance3D.new()
	var drop := SphereMesh.new()
	drop.radius = 0.006
	drop.height = 0.018
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.albedo_color = Color(1.0, 0.78, 0.3)
	fire.emission_enabled = true
	fire.emission = Color(1.0, 0.6, 0.2)
	fire.emission_energy_multiplier = 0.4
	drop.material = fire
	flame.mesh = drop
	flame.position = Vector3(0.0, candle_height + 0.012, 0.0)
	_candle.add_child(flame)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.7, 0.35)
	glow.light_energy = 0.2
	glow.omni_range = 0.25
	glow.position = flame.position
	_candle.add_child(glow)
	var flicker := flame.create_tween().set_loops()
	flicker.tween_property(flame, "scale", Vector3(0.85, 1.15, 0.85), 0.12)
	flicker.tween_property(flame, "scale", Vector3(1.1, 0.9, 1.1), 0.1)
	var at := session.to_local(flame.global_position)
	session.burst(at, Color(1.0, 0.8, 0.4), 16, 0.3)
	session.play_sound("ding", at, -4.0, 1.0)
	session.pop_text("Happy birthday!", at + Vector3(0.0, 0.05, 0.0), 1)
	await session.get_tree().create_timer(0.8).timeout
	finish(_place_score)


# For a reel: the candle to the middle, then light it.
func scripted_hold(delta: float, input: CookInput) -> bool:
	if done or _cake == null:
		return false
	if _phase == 0:
		return input.move_to(Vector3(_middle.x, _top(), _middle.y), delta, 0.5) and not input.held
	return _phase == 1 and _time > 0.0 and fmod(_time, 1.0) > 0.7


# A striped candle with a wick.
func _make_candle() -> Node3D:
	var candle := Node3D.new()
	var body := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.006
	tube.bottom_radius = 0.006
	tube.height = candle_height
	var wax := StandardMaterial3D.new()
	wax.albedo_color = candle_color
	tube.material = wax
	body.mesh = tube
	body.position.y = candle_height * 0.5
	candle.add_child(body)
	for i in 3:  # Stripes.
		var stripe := MeshInstance3D.new()
		var band := CylinderMesh.new()
		band.top_radius = 0.0063
		band.bottom_radius = 0.0063
		band.height = 0.004
		var white := StandardMaterial3D.new()
		white.albedo_color = stripe_color
		band.material = white
		stripe.mesh = band
		stripe.position.y = candle_height * (0.25 + 0.25 * i)
		candle.add_child(stripe)
	var wick := MeshInstance3D.new()
	var thread := CylinderMesh.new()
	thread.top_radius = 0.001
	thread.bottom_radius = 0.001
	thread.height = 0.008
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.1, 0.1, 0.1)
	thread.material = black
	wick.mesh = thread
	wick.position.y = candle_height + 0.004
	candle.add_child(wick)
	return candle


# A match, already lit.
func _make_match() -> Node3D:
	var lit := Node3D.new()
	var stick := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.05, 0.003, 0.003)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.9, 0.78, 0.55)
	box.material = wood
	stick.mesh = box
	stick.position.x = 0.025
	lit.add_child(stick)
	var flame := MeshInstance3D.new()
	var drop := SphereMesh.new()
	drop.radius = 0.005
	drop.height = 0.014
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.albedo_color = Color(1.0, 0.7, 0.25)
	drop.material = fire
	flame.mesh = drop
	lit.add_child(flame)
	lit.position = Vector3(_middle.x + _radius, _top() + 0.08, _middle.y)
	return lit

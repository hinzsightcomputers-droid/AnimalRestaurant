# GrindAction: grind the cracked nuts in the mortar (the session's context
# "mortar" and "kernels", from CrackAction) into meal with a pestle, round
# and round, either way. With a stick (or the keys) the pestle goes where the
# stick points, so rolling it round grinds; with the mouse, hold the button and
# circle it round the mortar. The nuts shrink away and a heap of meal comes
# up. Too slow and it stays lumpy (it barely grinds); too fast and the meal
# flies out over the rim. Grind enough turns to finish; scores the share of the
# grinding done at a good pace, full marks from full_marks of it. The meal then
# goes onto the pastry board for the dough (RollAction makes the lump).
class_name GrindAction
extends CookAction

const MEAL := Color(0.78, 0.62, 0.42)
const PESTLE := Color(0.7, 0.68, 0.64)

@export var turns := 6.0
@export var slow_speed := 0.45            # Turns a second: slower than this is lumpy...
@export var fast_speed := 2.4             # ...and faster than this throws meal out.
@export var slow_grinds := 0.3            # How much a turn counts while lumpy.
@export var warm_up_turns := 0.75         # The first turns always count as a good pace (getting going).
@export_range(0.0, 1.0) var full_marks := 0.8
@export var least_score := 0.3
@export var onto := "Counter"             # Where the meal goes once it's ground.

const SCRIPTED_TURNS := 1.3

var _mortar: Node3D
var _kernels: Array = []
var _sizes := {}                          # Kernel -> its scale at the start.
var _meal: MeshInstance3D
var _pestle: Node3D
var _progress := 0.0
var _angle := 0.0
var _has_angle := false
var _speed := 0.0
var _stir_time := 0.0
var _good_time := 0.0
var _spill_in := 0.0
var _lumpy_said := 0.0
var _sound: AudioStreamPlayer3D
var _scripted_angle := 0.0
var _finishing := false
var _last_middle := Vector3.ZERO          # Where the mortar was (it's gone once it's tipped out).


func _init() -> void:
	view_distance = 0.42
	view_pitch = 62.0


func view_point() -> Vector3:
	return _middle() if _mortar != null or _last_middle != Vector3.ZERO else super.view_point()


func uses_cursor() -> bool:
	return false


func cursor_area() -> Rect2:
	var middle := _middle()
	var reach := _radius() * 1.6
	return Rect2(middle.x - reach, middle.z - reach, reach * 2.0, reach * 2.0)


func _begin() -> void:
	_mortar = session.context.get("mortar")
	_kernels = session.context.get("kernels", [])
	if _mortar == null:  # Not cracked first: a mortar of nuts on the board.
		_mortar = CrackAction.make_mortar(0.055)
		var surface := session.surface(onto)
		_mortar.position = surface.position + Vector3(0.17, 0.0, 0.04)
		session.add_child(_mortar)
	for kernel: Node3D in _kernels:
		_sizes[kernel] = kernel.scale
	_meal = MeshInstance3D.new()
	var heap := SphereMesh.new()
	heap.radius = _radius() * 0.72
	heap.height = _radius() * 0.5
	heap.is_hemisphere = true
	heap.material = CrackAction._paint(MEAL)
	_meal.mesh = heap
	_meal.position = _middle()
	_meal.scale = Vector3.ONE * 0.01
	session.add_child(_meal)
	_pestle = Node3D.new()
	var stick := MeshInstance3D.new()
	var body := CylinderMesh.new()
	body.top_radius = 0.011
	body.bottom_radius = 0.016
	body.height = 0.12
	body.material = CrackAction._paint(PESTLE)
	stick.mesh = body
	stick.position.y = 0.06
	_pestle.add_child(stick)
	var end_ball := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.017
	ball.height = 0.034
	ball.material = body.material
	end_ball.mesh = ball
	_pestle.add_child(end_ball)
	_pestle.position = _middle() + Vector3(0.0, 0.01, 0.0)
	session.add_child(_pestle)
	_sound = session.loop_sound("grind", -40.0)
	_sound.position = _middle()
	_sound.play()


func end() -> void:
	if is_instance_valid(_pestle):
		_pestle.queue_free()
	if is_instance_valid(_sound):
		_sound.queue_free()


func update(delta: float, input: CookInput) -> void:
	if _finishing:
		return
	var middle := _middle()
	var direction := Vector2.ZERO
	if input.using_mouse:
		if input.held:
			direction = Vector2(input.cursor.x - middle.x, input.cursor.z - middle.z) / (_radius() * 0.5)
	elif input.stick.length() > 0.4:
		direction = input.stick
	var grinding := direction.length() > 0.25
	var turned := 0.0
	if grinding:
		var angle := direction.angle()
		if _has_angle:
			turned = absf(wrapf(angle - _angle, -PI, PI))
		_angle = angle
		_has_angle = true
	else:
		_has_angle = false
	_speed = lerpf(_speed, turned / TAU / maxf(delta, 0.001), 1.0 - exp(-6.0 * delta))
	var warm := _progress < warm_up_turns
	_lumpy_said = maxf(_lumpy_said - delta, 0.0)
	if grinding and turned > 0.0:
		_stir_time += delta
		if warm or (_speed >= slow_speed and _speed <= fast_speed):
			_good_time += delta
		_progress += turned / TAU * (slow_grinds if _speed < slow_speed and not warm else 1.0)
		if _speed < slow_speed and not warm:
			if _lumpy_said <= 0.0:
				_lumpy_said = 2.5
				session.pop_text("Still lumpy, faster!", middle, -1)
		elif _speed > fast_speed and not warm:
			_spill_in -= delta
			if _spill_in <= 0.0:  # Meal flying out over the rim.
				_spill_in = 0.15
				session.burst(middle + Vector3(0.0, 0.03, 0.0), MEAL, 5, 0.4)
				if _lumpy_said <= 0.0:
					_lumpy_said = 2.5
					session.pop_text("Whoa, it's flying out!", middle, -1)
	# The sound follows how hard it's going.
	_sound.volume_db = lerpf(_sound.volume_db, -8.0 if grinding and _speed > 0.15 else -40.0, 1.0 - exp(-10.0 * delta))
	_sound.pitch_scale = clampf(0.8 + _speed * 0.25, 0.8, 1.6)
	# The pestle goes round, leaning out from the middle, its end in the bowl.
	var rest := Vector2.from_angle(_angle) * (0.55 if grinding else 0.25)
	var goal := middle + Vector3(rest.x, 0.0, rest.y) * _radius() * 0.6 + Vector3(0.0, 0.008, 0.0)
	_pestle.position = _pestle.position.lerp(goal, 1.0 - exp(-22.0 * delta))
	_pestle.rotation = Vector3(-rest.y * 0.45 - 0.25, 0.0, rest.x * 0.45)
	# The nuts shrink into the meal.
	var share := clampf(_progress / turns, 0.0, 1.0)
	for kernel: Node3D in _kernels:
		if is_instance_valid(kernel):
			kernel.scale = (_sizes[kernel] as Vector3) * maxf(1.0 - share * 1.15, 0.01)
			kernel.visible = share < 0.85
	_meal.scale = Vector3.ONE * maxf(0.01, sqrt(share))
	session.set_status("Ground: %d%%" % roundi(share * 100.0))
	if _progress >= turns:
		_done_grinding()


func scripted_hold(delta: float, input: CookInput) -> bool:
	_scripted_angle -= TAU * SCRIPTED_TURNS * delta
	input.stick = Vector2.from_angle(_scripted_angle)
	return false


# The meal's ground: it's tipped out onto the board, where the dough's made.
func _done_grinding() -> void:
	_finishing = true
	var share := _good_time / maxf(_stir_time, 0.001)
	var score := clampf(lerpf(least_score, 1.0, share / full_marks), least_score, 1.0)
	session.pop_text("Fine and even!" if score >= 0.9 else ("A bit uneven" if score >= 0.6 else "Lumpy..."), _middle(), CookSession.mood_of(score))
	_pestle.visible = false
	_sound.stop()
	for kernel: Node3D in _kernels:
		if is_instance_valid(kernel):
			kernel.queue_free()
	var board := session.surface(onto)
	var heap_at := board.position + Vector3(0.0, 0.01, 0.0)
	var tip := _mortar.create_tween()
	tip.tween_property(_mortar, "position", heap_at + Vector3(0.07, 0.07, 0.0), 0.3).set_trans(Tween.TRANS_QUAD)
	tip.parallel().tween_property(_mortar, "rotation:z", 1.9, 0.3)
	tip.parallel().tween_property(_meal, "position", heap_at, 0.35).set_delay(0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tip.tween_callback(session.play_sound.bind("whoosh", heap_at, -8.0))
	tip.tween_property(_mortar, "position", _mortar.position + Vector3(0.0, 0.0, -0.6), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tip.tween_callback(_mortar.queue_free)
	await tip.finished
	session.context["meal"] = _meal  # Worked into the dough as it's rolled (it shrinks away when the dough comes).
	var into := _meal.create_tween()
	into.tween_interval(0.5)
	into.tween_property(_meal, "scale", Vector3.ONE * 0.01, 0.4)
	into.tween_callback(_meal.queue_free)
	finish(score)


func _middle() -> Vector3:
	if is_instance_valid(_mortar):
		_last_middle = _mortar.position + Vector3(0.0, _radius() * 0.92, 0.0)
	return _last_middle


func _radius() -> float:
	return float(session.context.get("mortar_radius", 0.055))

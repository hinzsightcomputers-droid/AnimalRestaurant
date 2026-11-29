# DipAction: dip each acorn cookie's cap in melted chocolate (the session's
# context "cookies", from AcornCutAction, baked). One at a time, a cookie
# comes up off the tray and stands over the bowl, cap down, with a dashed line
# across it where the cap ends. Hold the button to lower it in (it goes faster
# the longer it's held); let go to lift it out. Let go as the line meets the
# chocolate: too shallow and it's a bald acorn, too deep and it's a chocolate
# blob. Each cookie gets one dip, then it's set back down on the tray to set.
# Scores how near each dip came to the line.
class_name DipAction
extends CookAction

const CHOCOLATE := Color(0.33, 0.18, 0.1)
const BOWL := Color(0.93, 0.9, 0.84)

@export var bowl_on := "Counter"
@export var bowl_radius := 0.075
@export var start_speed := 0.02           # Meters a second as it starts going down...
@export var speed_up := 0.07              # ...gaining this much a second, a second.
@export var perfect_within := 0.12        # Of the cap's depth, off the line, still full marks...
@export var worst_at := 0.7               # ...down to least_score this far off.
@export var least_score := 0.25
@export var above := 0.035                # How far the cookie's tip starts above the chocolate.

var _cookies: Array = []
var _index := 0
var _scores: Array[float] = []
var _bowl: Node3D
var _surface_y := 0.0                     # The chocolate's top.
var _cookie: MeshInstance3D               # The one being dipped.
var _home: Transform3D                    # Where it sat on the tray.
var _line: Node3D                         # The dashed line across it.
var _depth := 0.0                         # How far its tip is under the chocolate (below zero: above it).
var _speed := 0.0
var _phase := 0                           # 0 coming over, 1 ready, 2 going down, 3 coming out.
var _length := 0.1
var _width := 0.08


func _init() -> void:
	view_distance = 0.42
	view_pitch = 30.0


func view_point() -> Vector3:
	return _bowl_middle() + Vector3(0.0, 0.05, 0.0)


func aims() -> bool:
	return false


func uses_cursor() -> bool:
	return false


func _begin() -> void:
	_cookies = session.context.get("cookies", []).filter(func(c): return is_instance_valid(c))
	_build_bowl()
	if _cookies.is_empty():
		finish(1.0)
		return
	_bring_next()


func end() -> void:
	if is_instance_valid(_line):
		_line.queue_free()
	if is_instance_valid(_bowl):
		var away := _bowl.create_tween()
		away.tween_property(_bowl, "scale", Vector3.ONE * 0.01, 0.3)
		away.tween_callback(_bowl.queue_free)


func update(delta: float, input: CookInput) -> void:
	session.set_status("Caps dipped: %d of %d" % [_scores.size(), _cookies.size()])
	if _phase == 1 and input.held:
		_phase = 2
		_speed = start_speed
	if _phase == 2:
		if input.held:
			_speed += speed_up * delta
			_depth += _speed * delta
			if _depth > _length * 0.95:  # All the way in: out it comes.
				_lift_out()
		else:
			_lift_out()
	if _phase == 1 or _phase == 2:
		_cookie.position = _over_bowl(_depth) + (Vector3(sin(Time.get_ticks_msec() * 0.004) * 0.002, 0.0, 0.0) if _phase == 1 else Vector3.ZERO)


# For a reel: down to the line, then let go.
func scripted_hold(_delta: float, _input: CookInput) -> bool:
	if _phase == 1:
		return true
	if _phase == 2:
		return _depth + _speed * 0.03 < AcornCutAction.cap_depth(_length)
	return false


func _bring_next() -> void:
	_phase = 0
	_cookie = _cookies[_index]
	_home = _cookie.transform
	var acorn: Vector2 = _cookie.get_meta("acorn", Vector2(0.08, 0.1))
	_width = acorn.x
	_length = acorn.y
	_depth = -above
	# Stood up, cap down, its face to the cook: its -z (the cap) points down, its top (+y) toward the cook.
	var standing := Transform3D(Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0)).scaled_local(_home.basis.get_scale()), _over_bowl(_depth))
	var move := _cookie.create_tween()
	move.tween_property(_cookie, "transform", Transform3D(_home.basis, (_home.origin + standing.origin) * 0.5 + Vector3(0.0, 0.08, 0.0)), 0.22).set_ease(Tween.EASE_OUT)
	move.tween_property(_cookie, "transform", standing, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await move.finished
	_line = _dashed_line()
	_look_of(_cookie).add_child(_line)
	_phase = 1


# Where the cookie's middle goes for its tip to be `depth` under the chocolate.
func _over_bowl(depth: float) -> Vector3:
	var middle := _bowl_middle()
	return Vector3(middle.x, _surface_y - depth + _length * 0.5, middle.z + 0.01)


func _lift_out() -> void:
	_phase = 3
	var line := AcornCutAction.cap_depth(_length)
	var depth := clampf(_depth, 0.0, _length)
	var off := absf(depth - line) / line
	var score := 1.0 if off <= perfect_within else clampf(lerpf(1.0, least_score, (off - perfect_within) / (worst_at - perfect_within)), least_score, 1.0)
	_scores.append(score)
	if depth > 0.002:
		_coat(depth)
	var words := "Perfect cap!" if score >= 0.95 else (("A bit bald" if score >= 0.6 else "Bald acorn!") if depth < line else ("A bit deep" if score >= 0.6 else "Chocolate blob!"))
	session.pop_text(words, _bowl_middle() + Vector3(0.0, 0.1, 0.0), CookSession.mood_of(score))
	session.play_sound("plop", _bowl_middle(), -10.0, 0.8)
	if score >= 0.95:
		session.sparkle(_cookie.position, 5)
	if is_instance_valid(_line):
		_line.queue_free()
	var cookie := _cookie
	var drip := cookie.create_tween()
	drip.tween_property(cookie, "position", _over_bowl(-above * 1.5), 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	drip.tween_interval(0.25)  # Dripping off.
	drip.tween_property(cookie, "transform", Transform3D(_home.basis, (cookie.transform.origin + _home.origin) * 0.5 + Vector3(0.0, 0.08, 0.0)), 0.25)
	drip.tween_property(cookie, "transform", _home, 0.2).set_ease(Tween.EASE_IN)
	drip.tween_callback(session.play_sound.bind("plop", _home.origin, -12.0, 1.6))
	await drip.finished
	_index += 1
	if _index >= _cookies.size():
		var total := average(_scores)
		var tray := session.surface("Tray")
		if tray != null:  # Back over to admire the tray.
			session.frame(tray.position, 0.6, 58.0, 0.6)
		session.pop_text("All dipped!", _home.origin, CookSession.mood_of(total))
		await session.get_tree().create_timer(0.6).timeout
		finish(total)
		return
	_bring_next()


# Chocolate over the cookie from its cap's top down to `depth`, a little
# proud of it on both faces.
func _coat(depth: float) -> void:
	var outline := AcornCutAction.acorn_outline(_width, _length)
	var top := -_length * 0.5
	var dipped := PackedVector2Array([Vector2(-_width, top - 0.01), Vector2(_width, top - 0.01), Vector2(_width, top + depth), Vector2(-_width, top + depth)])
	var pieces := Geometry2D.intersect_polygons(outline, dipped)
	var look := _look_of(_cookie)
	var thickness := ((_cookie.mesh as CylinderMesh).height)
	for piece: PackedVector2Array in pieces:
		var coat := MeshInstance3D.new()
		coat.mesh = AcornCutAction.solid(piece, thickness * 1.3)
		coat.position.y = -thickness * 0.15
		var paint := StandardMaterial3D.new()
		paint.albedo_color = CHOCOLATE
		paint.roughness = 0.25
		paint.metallic_specular = 0.8
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED
		coat.material_override = paint
		coat.set_meta("own_material", true)
		look.add_child(coat)


# The dashed line across the cookie where its cap ends, on its face.
func _dashed_line() -> Node3D:
	var line := Node3D.new()
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.no_depth_test = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.render_priority = 3
	var thickness := (_cookie.mesh as CylinderMesh).height
	var z := -_length * 0.5 + AcornCutAction.cap_depth(_length)
	var dashes := 6
	var across := _width * 1.3
	for i in dashes:
		var dash := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(across / dashes * 0.55, 0.0015, 0.003)
		mesh.material = paint
		dash.mesh = mesh
		dash.position = Vector3(-across * 0.5 + across * (i + 0.5) / dashes, thickness * 1.2, z)
		line.add_child(dash)
	return line


# The node that shows a cookie (its look, turned with it).
func _look_of(cookie: MeshInstance3D) -> Node3D:
	for child in cookie.get_children():
		if child.has_meta("look"):
			return child
	return cookie


func _build_bowl() -> void:
	_bowl = Node3D.new()
	var surface := session.surface(bowl_on)
	_bowl.position = surface.position + Vector3(0.0, 0.01, 0.02)
	session.add_child(_bowl)
	var outside := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.top_radius = bowl_radius
	shape.bottom_radius = bowl_radius * 0.7
	shape.height = bowl_radius * 0.8
	var china := StandardMaterial3D.new()
	china.albedo_color = BOWL
	china.roughness = 0.4
	shape.material = china
	outside.mesh = shape
	outside.position.y = shape.height * 0.5
	_bowl.add_child(outside)
	var melted := MeshInstance3D.new()
	var top := CylinderMesh.new()
	top.top_radius = bowl_radius * 0.9
	top.bottom_radius = bowl_radius * 0.9
	top.height = 0.004
	var paint := StandardMaterial3D.new()
	paint.albedo_color = CHOCOLATE
	paint.roughness = 0.2
	paint.metallic_specular = 0.9
	top.material = paint
	melted.mesh = top
	melted.position.y = shape.height + 0.001  # Full to just under the rim (over the top face of the bowl).
	_bowl.add_child(melted)
	_surface_y = _bowl.position.y + shape.height + 0.003
	_bowl.scale = Vector3.ONE * 0.01
	_bowl.create_tween().tween_property(_bowl, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _bowl_middle() -> Vector3:
	if _bowl == null:
		return super.view_point()
	return Vector3(_bowl.position.x, _surface_y, _bowl.position.z)

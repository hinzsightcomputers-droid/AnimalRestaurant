# DipAction: dip each acorn cookie's cap in melted chocolate (the session's
# context "cookies", from AcornCutAction, baked). One at a time, a cookie
# comes up off the tray and stands over the bowl, cap down, with a dashed line
# across it where the cap ends. Hold the button to lower it in (it goes faster
# the longer it's held); let go to lift it out. Let go as the line meets the
# chocolate: too shallow and it's a bald acorn, too deep and it's a chocolate
# blob. Each cookie gets one dip, then it's set back down on the tray to set.
# Scores how near each dip came to the line.
# Made to feel like the real thing: the cookie hangs on a spring and sways,
# the chocolate is thick (it drags on the cookie and rings spread slowly out
# from it), a strand stretches off the tip as it comes out and snaps, drops
# fall back in, the coat runs down in little drips, and it loses its shine as
# it sets on the tray.
class_name DipAction
extends CookAction

const CHOCOLATE := Color(0.24, 0.12, 0.06)
const BOWL := Color(0.93, 0.9, 0.84)
const SHADER := preload("res://assets/shaders/melted_chocolate.gdshader")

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
var _pool: MeshInstance3D                 # The chocolate's top (rippling).
var _pool_paint: ShaderMaterial
var _ripples: Array[Vector4] = []
var _surface_y := 0.0                     # The chocolate's top.
var _cookie: MeshInstance3D               # The one being dipped.
var _home: Transform3D                    # Where it sat on the tray.
var _standing: Basis                      # Its turn stood up over the bowl.
var _line: Node3D                         # The dashed line across it.
var _depth := 0.0                         # How far its tip is under the chocolate (below zero: above it).
var _speed := 0.0
var _phase := 0                           # 0 coming over, 1 ready, 2 going down, 3 coming out.
var _length := 0.1
var _width := 0.08
# Its sway as it hangs.
var _tilt := Vector2.ZERO                 # Leaning about x and z.
var _tilt_speed := Vector2.ZERO
var _swaying := false                     # Whether the sway turns it (not while a tween carries it home).
var _strand: MeshInstance3D               # Chocolate pulled off the tip as it comes out.
var _drops: Array = []                    # [node, speed] falling back into the bowl.
var _drips_left := 0
var _drip_in := 0.0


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
	for node in [_line, _strand]:
		if is_instance_valid(node):
			node.queue_free()
	for drop in _drops:
		if is_instance_valid(drop[0]):
			drop[0].queue_free()
	_drops.clear()
	if is_instance_valid(_bowl):
		var away := _bowl.create_tween()
		away.tween_property(_bowl, "scale", Vector3.ONE * 0.01, 0.3)
		away.tween_callback(_bowl.queue_free)


func update(delta: float, input: CookInput) -> void:
	session.set_status("Caps dipped: %d of %d" % [_scores.size(), _cookies.size()])
	var was_in := _depth > 0.0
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
	if (_phase == 1 or _phase == 2) and is_instance_valid(_cookie):
		if not was_in and _depth > 0.0:  # In it goes.
			_ripple(_tip_spot(), 1.0)
			_kick(Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 0.6)
			session.play_sound("plop", _bowl_middle(), -14.0, 0.6)
		_hang(_over_bowl(_depth), delta)
	elif _phase == 3 and _swaying and is_instance_valid(_cookie):
		_sway(delta)
		_cookie.basis = _leaning()
	_update_strand(delta)
	_update_drops(delta)
	if _pool_paint != null:
		_pool_paint.set_shader_parameter("now", _now())
		_pool_paint.set_shader_parameter("swirl", _now() * 0.05)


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
	_standing = Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0)).scaled_local(_home.basis.get_scale())
	var standing := Transform3D(_standing, _over_bowl(_depth))
	var move := _cookie.create_tween()
	move.tween_property(_cookie, "transform", Transform3D(_home.basis, (_home.origin + standing.origin) * 0.5 + Vector3(0.0, 0.08, 0.0)), 0.22).set_ease(Tween.EASE_OUT)
	move.tween_property(_cookie, "transform", standing, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await move.finished
	# It arrives swinging a little, and settles.
	_tilt = Vector2.ZERO
	_tilt_speed = Vector2(0.0, 0.0)
	_kick(Vector2(1.6, 0.4))
	_line = _dashed_line()
	_look_of(_cookie).add_child(_line)
	_phase = 1


# Where the cookie's middle goes for its tip to be `depth` under the chocolate.
func _over_bowl(depth: float) -> Vector3:
	var middle := _bowl_middle()
	return Vector3(middle.x, _surface_y - depth + _length * 0.5, middle.z + 0.01)


# Right where it should be (it's scored by that: no lag to fool the eye), but
# swaying on its hang, which the thick chocolate soon stills.
func _hang(goal: Vector3, delta: float) -> void:
	_sway(delta)
	_cookie.position = goal
	_cookie.basis = _leaning()


func _sway(delta: float) -> void:
	var step := minf(delta, 0.033)
	var damping := 9.0 if _depth > 0.0 else 3.2  # Held still by the chocolate.
	_tilt_speed += (-_tilt * 160.0 - _tilt_speed * damping) * step
	_tilt += _tilt_speed * step


func _kick(push: Vector2) -> void:
	_tilt_speed += push


# Its standing turn, leaning with the sway (about its tip when in, its middle when not).
func _leaning() -> Basis:
	return Basis(Vector3.RIGHT, _tilt.x * 0.12) * Basis(Vector3.BACK, _tilt.y * 0.12) * _standing


# The cookie's tip, where it is now.
func _tip_spot() -> Vector3:
	return _cookie.transform * Vector3(0.0, 0.0, -_length * 0.5)


func _lift_out() -> void:
	_phase = 3
	_swaying = true
	var line := AcornCutAction.cap_depth(_length)
	var depth := clampf(_depth, 0.0, _length)
	var off := absf(depth - line) / line
	var score := 1.0 if off <= perfect_within else clampf(lerpf(1.0, least_score, (off - perfect_within) / (worst_at - perfect_within)), least_score, 1.0)
	_scores.append(score)
	var coat: Array[MeshInstance3D] = []
	if depth > 0.002:
		coat = _coat(depth)
	var words := "Perfect cap!" if score >= 0.95 else (("A bit bald" if score >= 0.6 else "Bald acorn!") if depth < line else ("A bit deep" if score >= 0.6 else "Chocolate blob!"))
	session.pop_text(words, _bowl_middle() + Vector3(0.0, 0.1, 0.0), CookSession.mood_of(score))
	if score >= 0.95:
		session.sparkle(_cookie.position, 5)
	if is_instance_valid(_line):
		_line.queue_free()
	var cookie := _cookie
	if depth > 0.002:
		_ripple(_tip_spot(), 0.8)
		_make_strand()
		_drips_left = 2 + int(depth / line)  # More for a deeper dip.
		_drip_in = 0.35
		session.play_sound("plop", _bowl_middle(), -12.0, 0.7)
	# Out slowly (the chocolate holds on), a moment to drip, a little shake, then home.
	var drip := cookie.create_tween()
	drip.tween_property(cookie, "position", _over_bowl(-above * 1.5), 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	drip.tween_interval(0.45)
	drip.tween_callback(_kick.bind(Vector2(0.0, 2.2)))  # A shake to see the last of it off.
	drip.tween_interval(0.35)
	drip.tween_callback(func(): _swaying = false)
	drip.tween_property(cookie, "transform", Transform3D(_home.basis, (cookie.transform.origin + _home.origin) * 0.5 + Vector3(0.0, 0.08, 0.0)), 0.25)
	drip.tween_property(cookie, "transform", _home, 0.2).set_ease(Tween.EASE_IN)
	drip.tween_callback(session.play_sound.bind("plop", _home.origin, -12.0, 1.6))
	await drip.finished
	if not coat.is_empty() and is_instance_valid(coat[0]):  # Setting: the shine goes off it.
		var paint: StandardMaterial3D = coat[0].get_meta("paint")
		coat[0].create_tween().tween_property(paint, "roughness", 0.5, 4.0).set_delay(0.3)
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


# A thread of chocolate from the cookie's tip down to the pool, thinning as
# it stretches, till it snaps and falls back in.
func _make_strand() -> void:
	if is_instance_valid(_strand):
		_strand.queue_free()
	_strand = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.5
	mesh.bottom_radius = 1.0
	mesh.height = 1.0
	mesh.radial_segments = 8
	mesh.rings = 1
	mesh.material = _chocolate_paint(0.1)
	_strand.mesh = mesh
	session.add_child(_strand)


func _update_strand(_delta: float) -> void:
	if not is_instance_valid(_strand):
		return
	if not is_instance_valid(_cookie):
		_strand.queue_free()
		return
	var top := _tip_spot()
	var bottom := Vector3(top.x, _surface_y, top.z)
	var length := top.y - bottom.y
	if length > 0.032:  # Snap: what's left falls back in.
		_drop_from(top - Vector3(0.0, 0.004, 0.0), 0.0035)
		_drop_from(bottom + Vector3(0.0, length * 0.4, 0.0), 0.003)
		_strand.queue_free()
		_strand = null
		return
	var thick := lerpf(0.0045, 0.0012, clampf(length / 0.032, 0.0, 1.0))
	_strand.position = (top + bottom) * 0.5
	_strand.scale = Vector3(thick, maxf(length, 0.001), thick)


func _update_drops(delta: float) -> void:
	if _phase == 3 and is_instance_valid(_cookie) and _strand == null and _drips_left > 0:
		_drip_in -= delta
		if _drip_in <= 0.0:
			_drips_left -= 1
			_drip_in = randf_range(0.18, 0.3)
			_drop_from(_tip_spot(), randf_range(0.0022, 0.003))
	for drop in _drops.duplicate():
		var node: Node3D = drop[0]
		if not is_instance_valid(node):
			_drops.erase(drop)
			continue
		drop[1] -= 9.8 * delta
		node.position.y += drop[1] * delta
		node.scale.y = clampf(1.0 - drop[1] * 0.6, 1.0, 2.2)  # Stretched as it falls.
		if node.position.y <= _surface_y:
			_ripple(node.position, 0.45)
			session.play_sound("plop", node.position, -24.0, randf_range(1.6, 2.0))
			node.queue_free()
			_drops.erase(drop)


func _drop_from(at: Vector3, radius: float) -> void:
	var drop := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.material = _chocolate_paint(0.1)
	drop.mesh = mesh
	drop.position = at
	session.add_child(drop)
	_drops.append([drop, 0.0])


# Rings spreading from here (session space) over the chocolate.
func _ripple(at: Vector3, strength: float) -> void:
	if _pool_paint == null:
		return
	var local := _pool.to_local(session.to_global(at))
	_ripples.push_front(Vector4(local.x, local.z, _now(), strength))
	_ripples.resize(mini(_ripples.size(), 4))
	var all := PackedVector4Array(_ripples)
	while all.size() < 4:
		all.append(Vector4.ZERO)
	_pool_paint.set_shader_parameter("ripples", all)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _chocolate_paint(roughness: float) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = CHOCOLATE
	paint.roughness = roughness
	paint.metallic_specular = 0.85
	return paint


# Chocolate over the cookie from its cap's top down to `depth`, a little
# proud of it on both faces, with drips running down from its edge.
func _coat(depth: float) -> Array[MeshInstance3D]:
	var made: Array[MeshInstance3D] = []
	var outline := AcornCutAction.acorn_outline(_width, _length)
	var top := -_length * 0.5
	var edge := top + depth
	# The coat's lower edge isn't ruler-straight: a gentle wave along it.
	var dipped := PackedVector2Array([Vector2(_width, top - 0.01), Vector2(-_width, top - 0.01)])
	var phase := randf() * TAU
	for i in 25:
		var x := lerpf(-_width, _width, i / 24.0)
		dipped.append(Vector2(x, edge + sin(x * 160.0 + phase) * 0.0008))
	var look := _look_of(_cookie)
	var thickness := ((_cookie.mesh as CylinderMesh).height)
	var paint := _chocolate_paint(0.1)
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(outline, dipped):
		made.append(_coat_piece(look, piece, thickness, paint))
	# Drips: rounded runs from the edge that creep down the cookie and set.
	var half := _half_width_at(outline, edge) * 0.75
	if half > 0.004:
		for i in randi_range(2, 3):
			var x := randf_range(-half, half)
			var wide := randf_range(0.0045, 0.007)
			var long := randf_range(0.006, 0.014)
			var run := PackedVector2Array()
			for j in 13:  # Its sides down and its round end (from the edge at 0).
				var t := PI * j / 12.0
				run.append(Vector2(x + cos(t) * wide * 0.5, long - wide * 0.5 + sin(t) * wide * 0.5))
			run.append(Vector2(x - wide * 0.5, -0.002))
			run.append(Vector2(x + wide * 0.5, -0.002))
			var clipped := PackedVector2Array()
			for point in run:
				clipped.append(point + Vector2(0.0, edge))
			for piece: PackedVector2Array in Geometry2D.intersect_polygons(outline, clipped):
				var local := PackedVector2Array()
				for point in piece:
					local.append(point - Vector2(0.0, edge))
				var drip := _coat_piece(look, local, thickness, paint, 0.12)
				drip.position.z = edge
				drip.scale.z = 0.25
				drip.create_tween().tween_property(drip, "scale:z", 1.0, randf_range(1.0, 1.8)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
				made.append(drip)
	return made


# (proud: how far out past each face; drips a hair less, so where they
# overlap the coat their faces don't fight it.)
func _coat_piece(look: Node3D, outline: PackedVector2Array, thickness: float, paint: StandardMaterial3D, proud := 0.15) -> MeshInstance3D:
	var coat := MeshInstance3D.new()
	coat.mesh = AcornCutAction.solid(outline, thickness * (1.0 + proud * 2.0))
	coat.position.y = -thickness * proud
	coat.material_override = paint
	coat.set_meta("own_material", true)
	coat.set_meta("paint", paint)
	look.add_child(coat)
	return coat


# Half the outline's width across at this z.
static func _half_width_at(outline: PackedVector2Array, z: float) -> float:
	var widest := 0.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if (a.y - z) * (b.y - z) <= 0.0 and a.y != b.y:
			var x := lerpf(a.x, b.x, (z - a.y) / (b.y - a.y))
			widest = maxf(widest, absf(x))
	return widest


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
	var china := StandardMaterial3D.new()
	china.albedo_color = BOWL
	china.roughness = 0.3
	var outside := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.top_radius = bowl_radius
	shape.bottom_radius = bowl_radius * 0.7
	shape.height = bowl_radius * 0.8
	shape.radial_segments = 40
	shape.material = china
	outside.mesh = shape
	outside.position.y = shape.height * 0.5
	_bowl.add_child(outside)
	var rim := MeshInstance3D.new()  # A rolled lip, standing just proud of the chocolate.
	var lip := TorusMesh.new()
	lip.inner_radius = bowl_radius * 0.9
	lip.outer_radius = bowl_radius * 1.02
	lip.rings = 40
	lip.ring_segments = 10
	lip.material = china
	rim.mesh = lip
	rim.scale = Vector3(1.0, 0.7, 1.0)
	rim.position.y = shape.height + 0.002
	_bowl.add_child(rim)
	_pool = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * bowl_radius * 1.9
	plane.subdivide_width = 64
	plane.subdivide_depth = 64
	_pool_paint = ShaderMaterial.new()
	_pool_paint.shader = SHADER
	_pool_paint.set_shader_parameter("color", CHOCOLATE)
	_pool_paint.set_shader_parameter("radius", bowl_radius * 0.93)
	var none := PackedVector4Array([Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO])
	_pool_paint.set_shader_parameter("ripples", none)
	plane.material = _pool_paint
	_pool.mesh = plane
	_pool.position.y = shape.height + 0.002  # Over the top face of the bowl.
	_bowl.add_child(_pool)
	_surface_y = _bowl.position.y + shape.height + 0.003
	_bowl.scale = Vector3.ONE * 0.01
	_bowl.create_tween().tween_property(_bowl, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _bowl_middle() -> Vector3:
	if _bowl == null:
		return super.view_point()
	return Vector3(_bowl.position.x, _surface_y, _bowl.position.z)

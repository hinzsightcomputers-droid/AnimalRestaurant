# AcornCutAction: cut acorn-shaped cookies out of the rolled sheet, fitting
# in as many as you can. Like CutAction (tap the button to cut where the
# cutter is; it can't cut into one already cut), but the cutter's an acorn
# and it turns: hold the button and it spins, let go and it settles at the
# nearest eighth of a turn. Acorns fit closest head to tail, so turning them
# about is how to get more out of the sheet (and a neat, square sheet from the
# rolling helps too).
# It needs `cookies`; every one past that, up to max_cookies, is a bonus
# cookie: a little extra tip from whoever eats them (the session's context
# "bonus_pieces", carried on the CookedDish). Once there are enough it finishes
# when there's no room left for another (at any turn), when max_cookies are cut,
# or after finish_after seconds without a cut or a turn. Not enough and no
# room: the scraps are rolled out again, as with CutAction.
class_name AcornCutAction
extends CutAction

@export var max_cookies := 9
@export var acorn_width := 0.085          # Across the cap.
@export var acorn_length := 0.105          # From the cap's top to the nut's point.
@export var finish_after := 3.0           # Seconds with enough cut and nothing done before it's finished.
@export var hold_to_turn := 0.2           # Held longer than this, it turns instead of cutting.
@export var turn_speed := 3.0             # Radians a second while it turns.

const SNAP := PI / 4.0
const ROOM_STEP := 0.012                  # How finely it looks for room for one more.

var _angle := 0.0                         # The cutter's turn (about y).
var _pressing := false
var _hold := 0.0
var _waited := 0.0


func _init() -> void:
	super()
	shape = "rect"  # The see-through cutter (its shape comes from _outline).


func _begin() -> void:
	shape_size = Vector2(acorn_width, acorn_length)
	super()
	_cutter.mesh = solid(acorn_outline(acorn_width, acorn_length), 0.003)  # (Not CutAction's fan from the middle: the brim would poke out.)


func update(delta: float, input: CookInput) -> void:
	_cutter.visible = not _moving
	var here := Vector2(input.cursor.x, input.cursor.z)
	_paint.albedo_color = Color(CLEAR if not _blocked(here) else BLOCKED, _paint.albedo_color.a)
	_cutter.position = _cutter.position.lerp(Vector3(input.cursor.x, _top() + 0.01, input.cursor.z), 1.0 - exp(-25.0 * delta))
	_cutter.rotation.y = lerp_angle(_cutter.rotation.y, _angle, 1.0 - exp(-22.0 * delta))
	if _moving:
		return
	var extra := _cut.size() - cookies
	if extra > 0:
		session.set_status("%s: %d (+%d bonus!)" % [piece_name, _cut.size(), extra])
	elif extra == 0:
		session.set_status("%s: %d of %d. Room for a bonus one?" % [piece_name, _cut.size(), cookies])
	else:
		session.set_status("%s: %d of %d" % [piece_name, _cut.size(), cookies])
	if input.just_pressed:
		_pressing = true
		_hold = 0.0
	if _pressing and input.held:
		_hold += delta
		if _hold > hold_to_turn:
			_angle = wrapf(_angle + turn_speed * delta, -PI, PI)
			_waited = 0.0
	elif _pressing:
		_pressing = false
		if _hold <= hold_to_turn:
			_press(Vector3(input.cursor.x, 0.0, input.cursor.z))
		else:
			_angle = wrapf(snappedf(_angle, SNAP), -PI, PI)
			session.play_sound("tick", _cutter.position, -10.0)
	if _cut.size() >= cookies and not _moving:
		_waited += delta
		if _waited >= finish_after:
			_wrap_up()


# The acorn, turned the cutter's way.
func _outline() -> PackedVector2Array:
	var turned := PackedVector2Array()
	for point in acorn_outline(acorn_width, acorn_length):
		turned.append(point.rotated(-_angle))
	return turned


# Keeps the whole (turned) cutter on the sheet.
func cursor_area() -> Rect2:
	var size: Vector2 = _sheet.get("size", Vector2.ZERO)
	var center: Vector3 = _sheet.get("center", Vector3.ZERO)
	var reach := Vector2.ZERO
	for point in _outline():
		reach = reach.max(point.abs())
	var inside := (size - reach * 2.0).max(Vector2.ONE * 0.001)
	return Rect2(center.x - inside.x * 0.5, center.z - inside.y * 0.5, inside.x, inside.y)


func _press(at: Vector3) -> void:
	if _blocked(Vector2(at.x, at.z)):
		_misses += 1
		session.pop_text("Already cut there!", at, -1)
		session.play_sound("clack", at, -6.0)
		session.wobble(_cutter, 0.2)
		return
	_mark(at)
	_cut.append(_make_cookie(at))
	_waited = 0.0
	session.play_sound("plop", at, -6.0, 1.5)
	session.wobble(_cutter, 0.3)
	var bonus := _cut.size() > cookies
	session.pop_text("Bonus cookie!" if bonus else "Clean!", at, 1)
	if bonus:
		session.sparkle(at + Vector3(0.0, 0.02, 0.0), 5)
	if _cut.size() >= max_cookies:
		_wrap_up()
	elif not _room_left():
		if _cut.size() >= cookies:
			_wrap_up()
		else:
			_roll_again()


# Whether one more fits anywhere on the sheet, turned any eighth of a turn.
func _room_left() -> bool:
	var was := _angle
	var found := false
	for step in 8:
		_angle = step * SNAP
		var area := cursor_area()
		var outline := _outline()
		var across := maxi(ceili(area.size.x / ROOM_STEP), 1)
		var down := maxi(ceili(area.size.y / ROOM_STEP), 1)
		for x in across + 1:
			for z in down + 1:
				if not is_cut(_sheet, outline, area.position + area.size * Vector2(float(x) / across, float(z) / down)):
					found = true
					break
			if found:
				break
		if found:
			break
	_angle = was
	return found


func _wrap_up() -> void:
	if _moving:
		return
	_moving = true
	var extra := maxi(_cut.size() - cookies, 0)
	session.context["bonus_pieces"] = extra
	var center: Vector3 = _sheet.get("center", Vector3.ZERO)
	if extra > 0:
		session.pop_text("+%d bonus cookie%s!" % [extra, "" if extra == 1 else "s"], center + Vector3(0.0, 0.03, 0.0), 1)
		session.play_sound("ding", center, -8.0)
	session.frame(session.surface(onto).position, view_distance, view_pitch, 0.6)
	# They all turn upright as they go over (cap away from the cook).
	for cookie in _cut:
		for child in cookie.get_children():
			if child.has_meta("look"):
				child.create_tween().tween_property(child, "rotation:y", child.rotation.y - wrapf(child.rotation.y, -PI, PI), 0.3)
	await _to_tray()
	session.context["cookies"] = _cut
	finish(maxf(1.0 - _misses * MISS_COST - _rerolls * REROLL_COST, 0.4))


func _make_cookie(at: Vector3) -> MeshInstance3D:
	var cookie := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = maxf(acorn_width, acorn_length) * 0.5
	mesh.bottom_radius = mesh.top_radius
	mesh.height = cookie_thickness
	mesh.radial_segments = 12
	mesh.rings = 1
	mesh.material = _material.duplicate()  # Each its own, to brown in the oven.
	cookie.mesh = mesh
	cookie.position = Vector3(at.x, _top() + cookie_thickness * 0.5, at.z)
	session.add_child(cookie)
	cookie.create_tween().tween_property(cookie, "position:y", cookie.position.y + LIFT, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var look := MeshInstance3D.new()
	look.mesh = solid(acorn_outline(acorn_width, acorn_length), cookie_thickness)
	look.position.y = -cookie_thickness * 0.5
	look.rotation.y = _angle
	session.dress(cookie, look, Vector2(acorn_width, acorn_length) * 0.5)
	cookie.set_meta("acorn", Vector2(acorn_width, acorn_length))
	return cookie


# For a reel: the cookies it needs, upright, then it waits to finish.
func scripted_hold(delta: float, input: CookInput) -> bool:
	if _moving or _cut.size() >= cookies:
		return false
	return input.move_to(_scripted_spot(_cut.size()), delta, 1.0) and not input.held


# An acorn's outline (x, z) round its middle, the cap toward -z: a domed cap
# with a little brim, and the nut tapering to a soft point.
static func acorn_outline(width: float, length: float) -> PackedVector2Array:
	var top := -length * 0.5
	var dome := length * 0.14
	var brim := top + length * 0.34
	var nut := width * 0.42
	var points := PackedVector2Array()
	for i in 9:  # The cap's dome, left to right over the top.
		var a := PI * (1.0 - i / 8.0)
		points.append(Vector2(cos(a) * width * 0.5, top + dome - sin(a) * dome))
	points.append(Vector2(width * 0.5, brim))
	points.append(Vector2(nut, brim))
	for i in range(1, 11):  # Down the nut's right side to its point...
		var s := i / 10.0
		points.append(Vector2(nut * pow(maxf(1.0 - pow(s, 2.4), 0.0), 0.55), brim + s * (length * 0.5 - brim)))
	for i in range(9, 0, -1):  # ...and back up its left.
		var s := i / 10.0
		points.append(Vector2(-nut * pow(maxf(1.0 - pow(s, 2.4), 0.0), 0.55), brim + s * (length * 0.5 - brim)))
	points.append(Vector2(-nut, brim))
	points.append(Vector2(-width * 0.5, brim))
	return points


# Where the cap ends, from the top (for dipping it).
static func cap_depth(length: float) -> float:
	return length * 0.34


# A flat shape (x, z) this high, up from y 0, properly filled in for any
# outline (CookSession.prism fans out from the middle, which only suits shapes
# that are round it).
static func solid(outline: PackedVector2Array, height: float) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := Geometry2D.triangulate_polygon(outline)
	for i in range(0, corners.size(), 3):
		var tri: Array[Vector2] = [outline[corners[i]], outline[corners[i + 1]], outline[corners[i + 2]]]
		if (tri[1] - tri[0]).cross(tri[2] - tri[0]) > 0.0:  # Wound to face up.
			tri = [tri[0], tri[2], tri[1]]
		tool.set_normal(Vector3.UP)
		for point in tri:
			tool.add_vertex(Vector3(point.x, height, point.y))
		tool.set_normal(Vector3.DOWN)
		for point in [tri[0], tri[2], tri[1]]:
			tool.add_vertex(Vector3(point.x, 0.0, point.y))
	var outward := 1.0 if Geometry2D.is_polygon_clockwise(outline) else -1.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var side := (b - a).orthogonal().normalized() * outward
		tool.set_normal(Vector3(side.x, 0.0, side.y))
		for corner in [Vector3(a.x, 0.0, a.y), Vector3(b.x, height, b.y), Vector3(b.x, 0.0, b.y), Vector3(a.x, 0.0, a.y), Vector3(a.x, height, a.y), Vector3(b.x, height, b.y)]:
			tool.add_vertex(corner)
	return tool.commit()

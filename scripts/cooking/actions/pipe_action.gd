# PipeAction: pipe a name across the iced cake (the session's context "cake"),
# letter by letter, stroke by stroke, with the controls of the chalkboard and
# Walter's lightning: hold the button on the ring at a stroke's start and
# follow the dots; stray too far and it slips, so hold it again where it
# stopped. Each dot passed scores how close the icing bag was; the name scores
# their average. The name is the order's (Order.caller "pipe_name"), or
# fallback_name; only its letters are piped, in capitals (LETTERS below).
class_name PipeAction
extends CookAction

# A plain stroke alphabet: each letter is strokes of points (x, y), y down,
# in a box 1 high and up to 1 wide.
const LETTERS := {
	"A": [[[0, 1], [0.5, 0], [1, 1]], [[0.22, 0.6], [0.78, 0.6]]],
	"B": [[[0, 1], [0, 0], [0.65, 0], [0.85, 0.12], [0.85, 0.36], [0.65, 0.48], [0, 0.48]], [[0.65, 0.48], [0.95, 0.6], [0.95, 0.86], [0.7, 1], [0, 1]]],
	"C": [[[0.95, 0.15], [0.75, 0], [0.3, 0], [0.05, 0.25], [0.05, 0.75], [0.3, 1], [0.75, 1], [0.95, 0.85]]],
	"D": [[[0, 0], [0, 1], [0.55, 1], [0.9, 0.75], [0.95, 0.5], [0.9, 0.25], [0.55, 0], [0, 0]]],
	"E": [[[0.9, 0], [0, 0], [0, 1], [0.9, 1]], [[0, 0.5], [0.7, 0.5]]],
	"F": [[[0.9, 0], [0, 0], [0, 1]], [[0, 0.5], [0.7, 0.5]]],
	"G": [[[0.95, 0.15], [0.75, 0], [0.3, 0], [0.05, 0.25], [0.05, 0.75], [0.3, 1], [0.75, 1], [0.95, 0.8], [0.95, 0.55], [0.55, 0.55]]],
	"H": [[[0, 0], [0, 1]], [[1, 0], [1, 1]], [[0, 0.5], [1, 0.5]]],
	"I": [[[0.5, 0], [0.5, 1]]],
	"J": [[[0.8, 0], [0.8, 0.75], [0.6, 1], [0.3, 1], [0.1, 0.8]]],
	"K": [[[0, 0], [0, 1]], [[0.9, 0], [0, 0.55]], [[0.3, 0.4], [0.95, 1]]],
	"L": [[[0, 0], [0, 1], [0.85, 1]]],
	"M": [[[0, 1], [0, 0], [0.5, 0.6], [1, 0], [1, 1]]],
	"N": [[[0, 1], [0, 0], [1, 1], [1, 0]]],
	"O": [[[0.5, 0], [0.1, 0.2], [0, 0.5], [0.1, 0.8], [0.5, 1], [0.9, 0.8], [1, 0.5], [0.9, 0.2], [0.5, 0]]],
	"P": [[[0, 1], [0, 0], [0.7, 0], [0.95, 0.15], [0.95, 0.4], [0.7, 0.55], [0, 0.55]]],
	"Q": [[[0.5, 0], [0.1, 0.2], [0, 0.5], [0.1, 0.8], [0.5, 1], [0.9, 0.8], [1, 0.5], [0.9, 0.2], [0.5, 0]], [[0.6, 0.7], [1, 1.05]]],
	"R": [[[0, 1], [0, 0], [0.7, 0], [0.95, 0.15], [0.95, 0.4], [0.7, 0.55], [0, 0.55]], [[0.45, 0.55], [0.95, 1]]],
	"S": [[[0.9, 0.12], [0.65, 0], [0.3, 0], [0.05, 0.15], [0.05, 0.38], [0.3, 0.5], [0.7, 0.5], [0.95, 0.65], [0.95, 0.88], [0.7, 1], [0.3, 1], [0.05, 0.88]]],
	"T": [[[0, 0], [1, 0]], [[0.5, 0], [0.5, 1]]],
	"U": [[[0, 0], [0, 0.75], [0.25, 1], [0.75, 1], [1, 0.75], [1, 0]]],
	"V": [[[0, 0], [0.5, 1], [1, 0]]],
	"W": [[[0, 0], [0.25, 1], [0.5, 0.4], [0.75, 1], [1, 0]]],
	"X": [[[0, 0], [1, 1]], [[1, 0], [0, 1]]],
	"Y": [[[0, 0], [0.5, 0.5], [1, 0]], [[0.5, 0.5], [0.5, 1]]],
	"Z": [[[0, 0], [1, 0], [0, 1], [1, 1]]],
}

@export var fallback_name := "Happy Birthday"
@export var color := Color(0.95, 0.45, 0.62)
@export var line_width := 0.0045
@export var width_share := 0.8          # How much of the cake's width the name takes.
@export var letter_aspect := 0.7       # A letter's width, as a share of its height.
@export_group("Feel")
@export var perfect_offset := 0.003
@export var worst_offset := 0.012
@export var slip_offset := 0.022
@export var grab_reach := 0.02

var _cake: MeshInstance3D
var _middle := Vector2.ZERO
var _radius := 0.15
var _strokes: Array = []               # Each an evened-out Array[Vector2] in session (x, z).
var _stroke := 0
var _t := 0.0
var _drawn := 0
var _tracing := false
var _scores: Array[float] = []
var _dots: Array[MeshInstance3D] = []
var _ring: MeshInstance3D
var _bag: Node3D
var _icing: Node3D
var _paint := StandardMaterial3D.new()
var _name := ""


func _init() -> void:
	view_distance = 0.42
	view_pitch = 70.0


func view_point() -> Vector3:
	return Vector3(_middle.x, _top(), _middle.y)


func uses_cursor() -> bool:
	return false  # The icing bag shows the spot.


func cursor_height() -> float:
	return _top()


func cursor_area() -> Rect2:
	return Rect2(_middle - Vector2.ONE * _radius, Vector2.ONE * _radius * 2.0)


func _top() -> float:
	if _cake == null:
		return session.work_height
	return session.to_local(_cake.global_position).y + CookSession.top_of(_cake) * _cake.scale.y + 0.01  # Over the icing (its dabs stand 0.006 proud).


# The name to pipe, in capitals, letters and spaces only.
static func pipeable(text: String) -> String:
	var out := ""
	for c in text.to_upper():
		if LETTERS.has(c) or c == " ":
			out += c
	return out.strip_edges()


func _begin() -> void:
	_cake = session.context.get("cake") as MeshInstance3D
	if _cake == null:
		finish(1.0)
		return
	var at := session.to_local(_cake.global_position)
	_middle = Vector2(at.x, at.z)
	_radius = (_cake.mesh as CylinderMesh).top_radius * _cake.scale.x
	var wanted := ""
	if session.ingredients != null and session.ingredients.order != null:
		wanted = String(session.ingredients.order.caller.get("pipe_name", ""))
	_name = pipeable(wanted if not wanted.is_empty() else fallback_name)
	if _name.is_empty():
		_name = pipeable(fallback_name)
	_lay_out()
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_paint.albedo_color = color
	_icing = Node3D.new()
	_cake.get_parent().add_child(_icing)
	_icing.global_transform = session.global_transform
	_ring = session.make_ring(0.008, Color(1.0, 1.0, 1.0, 0.9))
	_bag = _make_bag()
	session.add_child(_bag)
	_bag.position = Vector3(_middle.x + _radius, _top() + 0.05, _middle.y)
	_start_stroke(0)


# Letters across the middle of the cake, on one line (two for a long name).
func _lay_out() -> void:
	var words := _name.split(" ", false)
	var lines: Array[String] = []
	if _name.length() > 9 and words.size() > 1:  # "HAPPY BIRTHDAY": two lines.
		lines = [words[0], " ".join(words.slice(1))]
	else:
		lines = [_name]
	var longest := 0
	for line in lines:
		longest = maxi(longest, line.length())
	var gap := 0.3                      # Between letters, as a share of a letter's width.
	var span := _radius * 2.0 * width_share
	var letter_w := span / (longest + gap * (longest - 1))
	var letter_h := minf(letter_w / letter_aspect, _radius * (0.55 if lines.size() == 1 else 0.42))
	letter_w = letter_h * letter_aspect
	for row in lines.size():
		var line: String = lines[row]
		var width := letter_w * line.length() + letter_w * gap * (line.length() - 1)
		var y0 := _middle.y - letter_h * lines.size() * 0.6 + row * letter_h * 1.2
		for i in line.length():
			var c := line[i]
			if not LETTERS.has(c):
				continue
			var x0 := _middle.x - width * 0.5 + i * letter_w * (1.0 + gap)
			for stroke: Array in LETTERS[c]:
				var points: Array[Vector2] = []
				for p: Array in stroke:
					points.append(Vector2(x0 + float(p[0]) * letter_w, y0 + float(p[1]) * letter_h))
				_strokes.append(_even(points, maxi(6, roundi(_length(points) / 0.003))))


func end() -> void:
	_clear_dots()
	for node in [_ring, _bag]:
		if is_instance_valid(node):
			node.queue_free()


func _clear_dots() -> void:
	for dot in _dots:
		if is_instance_valid(dot):
			dot.queue_free()
	_dots.clear()


func _start_stroke(index: int) -> void:
	_stroke = index
	_t = 0.0
	_drawn = 0
	_tracing = false
	_clear_dots()
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0018
	dot_mesh.height = 0.0036
	var dot_paint := StandardMaterial3D.new()
	dot_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_paint.albedo_color = Color(0.3, 0.3, 0.35, 0.7)
	dot_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dot_mesh.material = dot_paint
	var path: Array = _strokes[index]
	var count := clampi(path.size() / 3, 3, 14)
	for i in count:
		var p := _point(float(i) / (count - 1))
		var dot := MeshInstance3D.new()
		dot.mesh = dot_mesh
		dot.position = Vector3(p.x, _top() + 0.001, p.y)
		session.add_child(dot)
		_dots.append(dot)


func update(delta: float, input: CookInput) -> void:
	if done or _cake == null:
		return
	var spot := Vector2(input.cursor.x, input.cursor.z)
	_bag.position = _bag.position.lerp(Vector3(spot.x, _top() + (0.02 if _tracing else 0.045), spot.y), 1.0 - exp(-24.0 * delta))
	_ring.position = Vector3(_point(_t).x, _top() + 0.001, _point(_t).y)
	_ring.visible = not _tracing
	session.set_status("Piping \"%s\": line %d of %d" % [_name.capitalize(), _stroke + 1, _strokes.size()])
	if not _tracing:
		if input.just_pressed and spot.distance_to(_point(_t)) <= grab_reach:
			_tracing = true
		return
	if not input.held:
		_tracing = false
		return
	var along := _nearest_t(spot)
	var off := spot.distance_to(_point(along))
	if off > slip_offset:
		_tracing = false
		session.pop_text("Slipped!", _ring.position, -1)
		return
	if along > _t and along - _t < 0.35:
		_t = along
		_scores.append(1.0 - clampf((off - perfect_offset) / (worst_offset - perfect_offset), 0.0, 1.0))
		for i in _dots.size():
			if float(i) / maxf(1.0, _dots.size() - 1) <= _t + 0.001:
				_dots[i].visible = false
		_draw_to(_t)
		if _t >= 0.97:
			_draw_to(1.0)
			if _stroke + 1 < _strokes.size():
				_start_stroke(_stroke + 1)
			else:
				_finish_name()


func _draw_to(t: float) -> void:
	var path: Array = _strokes[_stroke]
	var upto := clampi(ceili(t * (path.size() - 1)), 0, path.size() - 1)
	if upto <= _drawn:
		return
	var part: Array[Vector2] = []
	part.assign(path.slice(_drawn, upto + 1))
	ChalkAction.chalk_line(_icing, part, _top() - 0.003, line_width, _paint)
	_drawn = upto


func _finish_name() -> void:
	_tracing = false
	_ring.visible = false
	_bag.visible = false
	_clear_dots()
	var score := average(_scores) if not _scores.is_empty() else 1.0
	var at := Vector3(_middle.x, _top() + 0.05, _middle.y)
	session.burst(at, color, 14, 0.25)
	session.play_sound("ding", at, -8.0, 1.2)
	session.pop_text("Beautiful!" if score >= 0.8 else "A little wobbly", at, CookSession.mood_of(score))
	finish(score)


# For a reel: onto the ring, then along each stroke.
func scripted_hold(delta: float, input: CookInput) -> bool:
	if done or _strokes.is_empty():
		return false
	var at := Vector3(_point(_t).x, _top(), _point(_t).y)
	if not _tracing:
		return input.move_to(at, delta, 1.0) and not input.held
	var ahead := _point(minf(_t + 0.12, 1.0))
	input.move_to(Vector3(ahead.x, _top(), ahead.y), delta, 0.15)
	return true


func _point(t: float) -> Vector2:
	var path: Array = _strokes[_stroke]
	var at := clampf(t, 0.0, 1.0) * (path.size() - 1)
	var i := mini(floori(at), path.size() - 2)
	return (path[i] as Vector2).lerp(path[i + 1], at - i)


func _nearest_t(spot: Vector2) -> float:
	var path: Array = _strokes[_stroke]
	var best := _t
	var best_gap := INF
	for i in path.size():
		var t := float(i) / (path.size() - 1)
		if t < _t - 0.05 or t > _t + 0.35:
			continue
		var gap := spot.distance_squared_to(path[i])
		if gap < best_gap:
			best_gap = gap
			best = t
	return best


static func _length(points: Array[Vector2]) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
	return total


func _even(points: Array[Vector2], count: int) -> Array[Vector2]:
	var lengths: Array[float] = [0.0]
	for i in range(1, points.size()):
		lengths.append(lengths[-1] + points[i].distance_to(points[i - 1]))
	var out: Array[Vector2] = []
	var j := 0
	for k in count + 1:
		var want := lengths[-1] * k / count
		while j < points.size() - 2 and lengths[j + 1] < want:
			j += 1
		var span := lengths[j + 1] - lengths[j]
		out.append(points[j].lerp(points[j + 1], 0.0 if span <= 0.0 else (want - lengths[j]) / span))
	return out


# A cone of piping bag, tip down.
func _make_bag() -> Node3D:
	var bag := Node3D.new()
	var cone := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.016
	mesh.bottom_radius = 0.002
	mesh.height = 0.05
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.98, 0.96, 0.98)
	mesh.material = cloth
	cone.mesh = mesh
	cone.position.y = 0.025
	bag.add_child(cone)
	var filling := MeshInstance3D.new()
	var tip := CylinderMesh.new()
	tip.top_radius = 0.004
	tip.bottom_radius = 0.0015
	tip.height = 0.008
	var pink := StandardMaterial3D.new()
	pink.albedo_color = color
	tip.material = pink
	filling.mesh = tip
	filling.position.y = 0.0
	bag.add_child(filling)
	return bag

# ScrapeAction: get chopped food off a board into a pot. Hold the button on
# the board and carry it over (let go near the pot and it rests on the rim,
# tipped in), then hold the button and push the knife along the board to sweep
# the pieces over the edge. Push gently: a piece shoved in too fast splashes.
# The pieces are what's on the board already (its contents, e.g. grated cheese)
# or what was chopped for it. What lands in the pot goes into its contents and
# onto its stack, for the steps after (stirring, melting it in).
class_name ScrapeAction
extends CookAction

enum Phase { CARRY, PLACING, SCRAPE, DONE }

const SCRIPTED_PUSH := 0.3      # Meters a second a reel's chef pushes the knife: under splash_speed.
const SPLASH_RUN_SECONDS := 1.0  # Splashes this close together are one message.
const SCRIPTED_ARRIVED := 0.02  # How near the rim the board gets before it's let go.

@export var from_surface := "Board"
@export var into := "Pot"
@export var pieces := 0                     # Bits of food; 0 = from the ingredients (their chops + 1: the pieces they were cut into).
@export var noodles := 0                    # This many tangles of noodles with them.
@export var piece_radius := 0.017
@export var piece_thickness := 0.009
@export var piece_color := Color(0.95, 0.55, 0.15)  # When there are no ingredients to take it from.
@export var plain := false                  # Always piece_color (what was chopped just before: a banana, green onion), not the ingredients'.
@export_group("Feel")
@export var rim_height := 0.15              # The top of the pot's rim, above the session...
@export var rim_radius := 0.15              # ...and how far out it is from the pot's middle.
@export var board_thickness := 0.03         # From the board's top down to its underside.
@export var carry_height := 0.05            # How far above the rim the board's underside is carried.
@export var overhang := 0.03                # How far past the rim, toward the middle, its near end reaches.
@export var tilt_degrees := 14.0            # How far it tips toward the pot on the rim.
@export var near_pot := 0.1                 # How far from the pot you can let go and it still goes on the rim.
@export var grab_margin := 0.02
@export var splash_speed := 1.0             # Knife speed (meters a second) that splashes what it pushes in...
@export_range(0.0, 1.0) var warn_share := 0.7  # ...and this share of it warns "Easy...".
@export_range(0.0, 1.0) var splash_score := 0.65  # What a piece that splashed scores.

var _phase := Phase.CARRY
var _board: CookSurface
var _home := Vector3.ZERO
var _carrying := false
var _side := 1.0                            # The board rests on this side of the pot (+1 = right).
var _on_board: Array[Node3D] = []
var _knife: Node3D
var _knife_u := 0.0                         # The knife along the board: bigger is nearer the pot.
var _falling := 0
var _scores: Array[float] = []
var _count := 1                             # Pieces there were to start with.
var _splashed := 0                          # Pieces that splashed...
var _splash_run := 0                        # ...in the push that's going (one message for the lot)...
var _splash_at := -10.0                     # ...and when the last one was, in seconds.
var _time := 0.0
var _speed := 0.0                           # The knife's, smoothed, for the warning.
var _scripted_u := 0.0                      # Where a reel's chef wants the knife.


func _begin() -> void:
	_board = session.surface(from_surface)
	_home = _board.position
	if not _board.contents.is_empty():
		_on_board.assign(_board.contents.filter(func(piece): return is_instance_valid(piece)))
		_board.contents.clear()
		_count = maxi(_on_board.size(), 1)
		return
	var count := pieces
	if count <= 0:
		count = session.ingredients.chops_needed() + 1 if session.ingredients != null else 9
	var color := session.ingredients.color() if session.ingredients != null and not plain else piece_color
	for node in session.context.get("chopped", []):  # What was chopped on the board: these pieces take over from it.
		if is_instance_valid(node):
			node.queue_free()
	session.context.erase("chopped")
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.4
	material.set_meta(ToonStyle.FOOD, "veg")
	for i in count:
		var piece := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = piece_radius * randf_range(0.75, 1.0)
		mesh.bottom_radius = mesh.top_radius
		mesh.height = piece_thickness
		mesh.radial_segments = 12
		mesh.rings = 1
		mesh.material = material
		piece.mesh = mesh
		piece.position = Vector3(randf_range(-0.4, 0.4) * _board.size.x, piece_thickness * 0.5, randf_range(-0.35, 0.35) * _board.size.y)
		piece.rotation.y = randf() * TAU
		_board.add_child(piece)
		_on_board.append(piece)
	if session.ingredients != null:
		var extra := session.ingredients.chopped_with()
		for kind: String in extra:
			_add_extra(kind, int(extra[kind]))
	_add_noodles()
	_count = maxi(_on_board.size(), 1)


# Tangles of noodles, heaped on the board.
func _add_noodles() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(1.0, 0.86, 0.55)
	paint.roughness = 0.25
	paint.set_meta(ToonStyle.FOOD, "pasta")
	for i in noodles:
		var tangle := Node3D.new()
		for strand in 3:
			var path := []
			var start := randf() * TAU
			var turns := randf_range(1.0, 1.7) * (1.0 if randf() < 0.5 else -1.0)
			var reach := randf_range(0.018, 0.034)
			for k in 11:
				var turn := start + turns * TAU * k / 10.0
				var out := reach * (1.0 + 0.3 * sin(k * 1.9 + start))
				path.append(Vector3(cos(turn) * out * 1.25, 0.003 + strand * 0.003 + 0.0015 * sin(k * 1.3 + start), sin(turn) * out))
			var noodle := MeshInstance3D.new()
			noodle.mesh = CookSession.rope_mesh(path, Vector2(0.0026, 0.003))
			noodle.material_override = paint
			tangle.add_child(noodle)
		tangle.position = Vector3(randf_range(-0.36, 0.36) * _board.size.x, randf_range(0.002, 0.012), randf_range(-0.3, 0.3) * _board.size.y)
		tangle.rotation.y = randf() * TAU
		_board.add_child(tangle)
		_on_board.append(tangle)


# The other vegetables chopped with it (Veg): rings of onion, bits of celery...
func _add_extra(kind: String, count: int) -> void:
	for i in count:
		var bit := MeshInstance3D.new()
		bit.mesh = Veg.chopped_mesh(kind, piece_radius)
		bit.position = Vector3(randf_range(-0.4, 0.4) * _board.size.x, piece_thickness * 0.5, randf_range(-0.35, 0.35) * _board.size.y)
		bit.rotation = Vector3(randf_range(-0.15, 0.15), randf() * TAU, randf_range(-0.15, 0.15))
		_board.add_child(bit)
		_on_board.append(bit)


func end() -> void:
	if _knife != null:
		_knife.queue_free()


func update(delta: float, input: CookInput) -> void:
	_time += delta
	match _phase:
		Phase.CARRY:
			_carry(delta, input)
		Phase.SCRAPE:
			_scrape(delta, input)
	if _phase == Phase.SCRAPE and _on_board.is_empty() and _falling == 0:
		_phase = Phase.DONE
		_knife.queue_free()
		_knife = null
		# Up off the rim and level first, then back down beside the pot.
		var tween := _board.create_tween()
		tween.tween_property(_board, "position:y", _carry_y(), 0.2).set_trans(Tween.TRANS_QUAD)
		tween.parallel().tween_property(_board, "rotation", Vector3.ZERO, 0.2)
		tween.tween_property(_board, "position", Vector3(_home.x, _carry_y(), _home.z), 0.25).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(_board, "position", _home, 0.15).set_trans(Tween.TRANS_QUAD)
		var score := average(_scores)
		tween.tween_callback(func(): finish(score))  # Done once the board's back down, not while it's still swinging off the pot.
	session.set_status(_status() if _phase == Phase.SCRAPE else "")


# Between the pot and the board.
func view_point() -> Vector3:
	var pot := session.surface(into).position
	return pot.lerp(Vector3(_home.x, pot.y, _home.z), 0.45)


# Takes the board to the pot, then sweeps the knife along it, gently, until it's clear.
func scripted_hold(delta: float, input: CookInput) -> bool:
	match _phase:
		Phase.CARRY:
			if not _carrying:
				return input.move_to(_board.position, delta) and not input.held
			var pot := session.surface(into)
			var side := 1.0 if _home.x >= pot.position.x else -1.0
			var goal := pot.position + Vector3(side * (pot.radius() + _board.size.x * 0.5), 0.0, 0.0)
			input.move_to(goal, delta)
			return Vector2(_board.position.x - goal.x, _board.position.z - goal.z).length() > SCRIPTED_ARRIVED
		Phase.SCRAPE:
			var half := _board.size.x * 0.5
			if _scripted_u > half + 0.02:
				_scripted_u = -half  # Back for what's left.
				input.cursor.x = _board.position.x + half * _side * cos(_board.rotation.z)
				return false
			_scripted_u += SCRIPTED_PUSH * delta
			input.cursor.x = _board.position.x - _scripted_u * _side * cos(_board.rotation.z)
			return true
	return false


func _carry(delta: float, input: CookInput) -> void:
	if not _carrying:
		if input.just_pressed and _board.contains(input.cursor, grab_margin):
			_carrying = true
			session.play_sound("tick", _board.position)
			session.wobble(_board, 0.06)
		return
	var goal := Vector3(input.cursor.x, _carry_y(), input.cursor.z)
	_board.position = _board.position.lerp(goal, 1.0 - exp(-16.0 * delta))
	if input.held:
		return
	_carrying = false
	var pot := session.surface(into)
	var gap := Vector2(_board.position.x - pot.position.x, _board.position.z - pot.position.z).length()
	if gap <= pot.radius() + _board.size.x * 0.5 + near_pot:
		_rest_on_rim(pot)
	else:
		var tween := _board.create_tween()
		tween.tween_property(_board, "position", Vector3(_home.x, _carry_y(), _home.z), 0.25).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(_board, "position", _home, 0.15).set_trans(Tween.TRANS_QUAD)
		session.pop_text("Over the pot!", _home, 0)


# Its top while carried: underside clear of the pot's rim.
func _carry_y() -> float:
	return rim_height + carry_height + board_thickness


# Resting on the rim, tipped toward the pot: its underside touches the top of
# the rim, and its near end reaches over the soup.
func _rest_on_rim(pot: CookSurface) -> void:
	_phase = Phase.PLACING
	_side = 1.0 if _board.position.x >= pot.position.x else -1.0
	var tilt := deg_to_rad(tilt_degrees)
	var middle_out := rim_radius - overhang + _board.size.x * 0.5 * cos(tilt)  # Pot middle to board middle.
	var top := rim_height + board_thickness / cos(tilt) + (middle_out - rim_radius) * tan(tilt) + 0.004
	var at := Vector3(pot.position.x + _side * middle_out, top, pot.position.z)
	var tween := _board.create_tween().set_parallel(true)
	tween.tween_property(_board, "position", at, 0.25).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(_board, "rotation:z", deg_to_rad(tilt_degrees) * _side, 0.25)
	tween.chain().tween_callback(func():
		session.play_sound("plop", at, -4.0, 0.7)
		_knife = _make_knife()
		_knife_u = -_board.size.x * 0.5
		_scripted_u = _knife_u
		_phase = Phase.SCRAPE)


func _scrape(delta: float, input: CookInput) -> void:
	var half := _board.size.x * 0.5
	# Along the board as seen from above, so the knife is where you point whatever the board's height.
	var along := (input.cursor.x - _board.position.x) / cos(_board.rotation.z)
	var target := clampf(-along * _side, -half, half + 0.02)
	var before := _knife_u
	_knife_u = lerpf(_knife_u, target, 1.0 - exp(-25.0 * delta))
	var speed := absf(_knife_u - before) / maxf(delta, 0.0001)
	_speed = lerpf(_speed, speed if input.held else 0.0, 1.0 - exp(-8.0 * delta))
	_knife.position = Vector3(-_knife_u * _side, 0.0 if input.held else 0.03, 0.0)
	if not input.held or _knife_u <= before:
		return
	# Pieces the knife was behind get pushed ahead of it; past the edge they fall in.
	for piece: Node3D in _on_board.duplicate():
		var u := -piece.position.x * _side
		var back := u - piece_radius
		if back >= before - 0.003 and back < _knife_u:
			u = _knife_u + piece_radius
			piece.position.x = -u * _side
			if u > half:
				_drop(piece, speed)


func _drop(piece: Node3D, speed: float) -> void:
	_on_board.erase(piece)
	_falling += 1
	piece.reparent(session)
	var pot := session.surface(into)
	var spot := Vector2.from_angle(randf() * TAU) * randf_range(0.0, pot.radius() * 0.6)
	var at := pot.position + Vector3(spot.x, piece_thickness * 0.5, spot.y)
	if pot.depth > 0.0:  # On top of what's in it already.
		at.y = maxf(pot.liquid_top(), pot.position.y + pot.depth * 0.5 + 0.02 + randf() * 0.01)
	var splash := speed > splash_speed
	var tween := piece.create_tween()
	tween.tween_property(piece, "position", at, 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(piece, "rotation", piece.rotation + Vector3(randf_range(-3.0, 3.0), randf_range(-2.0, 2.0), randf_range(-3.0, 3.0)), 0.26)  # Tumbling.
	tween.tween_callback(func():
		_falling -= 1
		pot.contents.append(piece)
		pot.splash(at, 0.012 if splash else 0.006)
		if pot.in_it() != null:  # Under, and bobs back up.
			piece.position.y -= 0.012
			pot.in_it().float_thing(piece, piece_thickness * 0.25)
		session.stack_push(into, piece, pot.position, 0.0)
		_scores.append(splash_score if splash else 1.0)
		session.play_sound("plop", at, -2.0 if splash else -6.0, 0.8 if splash else 1.2)
		session.burst(at, pot.liquid_color(), 26 if splash else 4, 0.7 if splash else 0.15)
		if splash:
			_show_splash(at))


# One message for everything a push splashed in, with what it cost the dish,
# and a ring of soup jumping out over the rim so it's plain what happened.
func _show_splash(at: Vector3) -> void:
	_splashed += 1
	_splash_run = _splash_run + 1 if _time - _splash_at < SPLASH_RUN_SECONDS else 1
	_splash_at = _time
	session.pop_text("Too fast, it splashed! -%d%%" % maxi(roundi(_cost(_splash_run)), 1), at, -1)
	var pot := session.surface(into)
	for i in 6:
		var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 6.0 + randf() * 0.5)
		session.burst(pot.position + out * pot.radius() * 0.8 + Vector3(0.0, 0.03, 0.0), pot.liquid_color(), 5, 0.5)


# What so many splashed pieces take off the finished dish, in percent.
func _cost(splashed: int) -> float:
	var weights := 0.0
	for step in session.steps:
		weights += step.weight
	return (1.0 - splash_score) * splashed / _count * weight / maxf(weights, 0.001) * 100.0


func _status() -> String:
	var words := "Pieces left: %d" % _on_board.size()
	if _speed > splash_speed:
		words += "  -  Too fast!"
	elif _speed > splash_speed * warn_share:
		words += "  -  Easy..."
	if _splashed > 0:
		words += "  -  Splashed: -%d%%" % maxi(roundi(_cost(_splashed)), 1)
	return words


# A knife lying across the board, edge down, for pushing with.
func _make_knife() -> Node3D:
	var knife := KitchenProps.knife(_board.size.y * 0.85, 0.035)
	_board.add_child(knife)
	return knife

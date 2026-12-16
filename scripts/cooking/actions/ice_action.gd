# IceAction: ice the baked cake (the session's context "cake", from
# CakeBatterAction) with a palette knife. Hold the button and sweep it over
# the top: wherever it goes gets a swirl of icing. Done once it's covered
# (target_coverage), or when time_limit runs out; it scores how much got iced.
class_name IceAction
extends CookAction

@export var icing := Color(1.0, 0.97, 0.93)
@export var cells := 12                # Across the top: how finely the icing's tracked.
@export var target_coverage := 0.9
@export var time_limit := 14.0
@export var knife_reach := 0.03

var _cake: MeshInstance3D
var _icing: Node3D
var _iced := {}
var _total := 0
var _time := 0.0
var _knife: Node3D
var _radius := 0.15
var _middle := Vector2.ZERO


func _init() -> void:
	view_distance = 0.5
	view_pitch = 62.0


func view_point() -> Vector3:
	return Vector3(_middle.x, _top(), _middle.y)


func uses_cursor() -> bool:
	return false  # The knife shows the spot.


func cursor_height() -> float:
	return _top()


func cursor_area() -> Rect2:
	return Rect2(_middle - Vector2.ONE * (_radius + 0.03), Vector2.ONE * (_radius + 0.03) * 2.0)


func _top() -> float:
	if _cake == null:
		return session.work_height
	return session.to_local(_cake.global_position).y + CookSession.top_of(_cake) * _cake.scale.y


func _begin() -> void:
	_cake = session.context.get("cake") as MeshInstance3D
	if _cake == null:
		finish(1.0)
		return
	var tin := session.context.get("tin") as Node3D
	if tin != null and is_instance_valid(tin):  # Out of its tin, onto the tray.
		tin.queue_free()
	_radius = (_cake.mesh as CylinderMesh).top_radius * _cake.scale.x
	var at := session.to_local(_cake.global_position)
	_middle = Vector2(at.x, at.z)
	_icing = Node3D.new()
	_cake.get_parent().add_child(_icing)
	for x in cells:
		for z in cells:
			if _cell_middle(x, z).distance_to(_middle) <= _radius:
				_total += 1
	_knife = _make_knife()
	session.add_child(_knife)
	_knife.position = Vector3(_middle.x + _radius, _top() + 0.03, _middle.y)


func end() -> void:
	if is_instance_valid(_knife):
		_knife.queue_free()


func _cell_middle(x: int, z: int) -> Vector2:
	var size := _radius * 2.0 / cells
	return _middle - Vector2.ONE * _radius + Vector2(x + 0.5, z + 0.5) * size


func update(delta: float, input: CookInput) -> void:
	if done or _cake == null:
		return
	_time += delta
	var spot := Vector2(input.cursor.x, input.cursor.z)
	var down := input.held and not input.settling
	_knife.position = _knife.position.lerp(Vector3(spot.x, _top() + (0.006 if down else 0.03), spot.y), 1.0 - exp(-24.0 * delta))
	if down:
		var size := _radius * 2.0 / cells
		for x in cells:
			for z in cells:
				var key := Vector2i(x, z)
				var cell := _cell_middle(x, z)
				if _iced.has(key) or cell.distance_to(_middle) > _radius or cell.distance_to(spot) > knife_reach + size * 0.5:
					continue
				_iced[key] = true
				_dab(cell, size)
				if randf() < 0.3:
					session.play_sound("drizzle", Vector3(cell.x, _top(), cell.y), -22.0, 1.5)
	var covered := float(_iced.size()) / maxf(1.0, _total)
	session.set_status("Iced: %d%%  (%ds)" % [roundi(covered * 100.0), ceili(maxf(0.0, time_limit - _time))])
	if covered >= target_coverage or _time >= time_limit:
		var score := clampf(covered / target_coverage, 0.0, 1.0)
		session.pop_text("Smooth!" if score >= 0.9 else "A bit patchy", Vector3(_middle.x, _top() + 0.04, _middle.y), CookSession.mood_of(score))
		_knife.visible = false
		finish(score)


# A swirl of icing on one cell of the top, lapping over its neighbours.
func _dab(cell: Vector2, size: float) -> void:
	var dab := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = minf(size * randf_range(0.68, 0.78), _radius - cell.distance_to(_middle) + size * 0.15)  # Overlapping, but not over the edge.
	disc.bottom_radius = disc.top_radius
	disc.height = 0.006
	var paint := StandardMaterial3D.new()
	paint.albedo_color = icing.darkened(randf_range(0.0, 0.05))
	paint.roughness = 0.5
	disc.material = paint
	dab.mesh = disc
	_icing.add_child(dab)
	dab.global_position = session.to_global(Vector3(cell.x, _top() + 0.003, cell.y))
	dab.scale = Vector3.ONE * 0.4
	dab.create_tween().tween_property(dab, "scale", Vector3.ONE, 0.12)


# For a reel: sweep back and forth across the top.
func scripted_hold(delta: float, input: CookInput) -> bool:
	if done or _cake == null:
		return false
	var row := fmod(_time * 0.8, 1.0)
	var side := 1.0 if int(_time * 0.8) % 2 == 0 else -1.0
	var at := _middle + Vector2(side * (row * 2.0 - 1.0) * _radius * 0.85, (fmod(_time * 0.13, 1.0) * 2.0 - 1.0) * _radius * 0.85)
	input.move_to(Vector3(at.x, _top(), at.y), delta, 0.3)
	return true


# A palette knife: a long flat blade on a wooden handle.
func _make_knife() -> Node3D:
	var knife := Node3D.new()
	var blade := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.09, 0.002, 0.022)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.8, 0.82, 0.86)
	steel.metallic = 0.7
	box.material = steel
	blade.mesh = box
	knife.add_child(blade)
	var handle := MeshInstance3D.new()
	var grip := BoxMesh.new()
	grip.size = Vector3(0.07, 0.014, 0.016)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.55, 0.36, 0.2)
	grip.material = wood
	handle.mesh = grip
	handle.position = Vector3(0.08, 0.01, 0.0)
	knife.add_child(handle)
	return knife

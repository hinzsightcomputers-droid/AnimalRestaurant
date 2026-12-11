# PhotoWall: stage 3's regulars' photo wall (data/stages.json "photo_wall": {
# at, size, turn }): a cork board on the wall with a pinned photo of every
# regular who's a best friend (relationship stage 4), each with their name on
# the white border. A photo is drawn once, of the regular's own model in a
# little world of its own (a SubViewport) against a warm backdrop, when they
# first show up on it; new best friends appear the next time the room's built
# (each morning). It finds its own place on the room's walls (DecorWalls): the
# widest solid stretch on the first of record "walls" (the dining room's back
# wall, then its side) with room, where nothing's in front of
# it or hung on it yet, as big as fits (fewer photos on a smaller board).
# After that DecorWalls sees the board as something on the wall, so wall decor
# hangs round it. SeatingLayout adds it.
class_name PhotoWall
extends Node3D

const PHOTO_PIXELS := 192
const PHOTO := Vector2(0.4, 0.48)     # The print with its border, across and up.
const PICTURE := 0.34                 # The picture on it, square.
const BOARD_DEPTH := 0.04
const CORK := Color(0.72, 0.53, 0.33)
const FRAME := Color(0.42, 0.27, 0.16)
const BACKDROPS := [Color("f6d7a7"), Color("cfe3c4"), Color("f3c6c0"), Color("c9dbef"), Color("efe0b8")]

var record: Dictionary = {}           # Its stages.json entry.
var shown: Array[String] = []         # Regular ids pinned up, in order.


static func make(from_record: Dictionary) -> PhotoWall:
	var wall := PhotoWall.new()
	wall.name = "PhotoWall"
	wall.record = from_record
	return wall


# The regulars who belong on it: best friends, in the order they're listed.
static func best_friends() -> Array[String]:
	var out: Array[String] = []
	for regular_id in GameState.regulars:
		var record: Dictionary = GameState.regulars[regular_id]
		if RegularMemory.stage_of(record) >= 4 and GameData.characters.has(regular_id):
			out.append(String(regular_id))
	return out


func _ready() -> void:
	_build.call_deferred()  # Once the room's all there, to see where it fits.


const TITLE_ROOM := 0.32   # Above the board for its painted title.
const SIZES := [3.0, 2.4, 1.8, 1.3]  # Board widths to try, biggest first.
const HEIGHTS := [1.85, 1.95, 2.05, 1.75]  # Where its middle can be.


# The best place for it: { wall, along, y, width }, or {} if there's none.
func _find_place() -> Dictionary:
	visible = false  # Not in its own way.
	var finder := DecorWalls.new(self)
	finder._collect()
	var height := float(record.get("height", 1.15))
	var wanted: Array = record.get("walls", ["dining_back", "dining_left"])
	var walls := DecorWalls.walls().filter(func(w): return w["name"] in wanted)
	walls.sort_custom(func(a, b): return wanted.find(a["name"]) < wanted.find(b["name"]))
	for wall: Dictionary in walls:
		for width: float in SIZES:
			if wall.has("surface"):
				continue
			var best: float = NAN
			var middle := (float(wall["lo"]) + float(wall["hi"])) * 0.5
			var along := float(wall["lo"]) + width * 0.5
			while along <= float(wall["hi"]) - width * 0.5:
				for y in HEIGHTS:
					if _clear(finder, wall, Rect2(along - width * 0.5, y - height * 0.5, width, height + TITLE_ROOM)):
						if is_nan(best) or absf(along - middle) < absf(best - middle):
							best = along
						break
				along += 0.1
			if not is_nan(best):
				for y in HEIGHTS:
					if _clear(finder, wall, Rect2(best - width * 0.5, y - height * 0.5, width, height + TITLE_ROOM)):
						visible = true
						return { "wall": wall, "along": best, "y": y, "width": width, "height": height }
	visible = true
	return {}


# Solid wall all over rect (along, up), and nothing in front of it or on it.
func _clear(finder: DecorWalls, wall: Dictionary, rect: Rect2) -> bool:
	if rect.end.y > DecorWalls.TOP or rect.position.y < DecorWalls.BOTTOM:
		return false
	var surfaces: Array = finder._surfaces.get(wall["name"], [])
	for i in 7:
		for j in 4:
			var spot := rect.position + rect.size * Vector2(0.02 + 0.96 * i / 6.0, 0.02 + 0.96 * j / 3.0)
			if not surfaces.any(func(s: Rect2): return s.grow(0.005).has_point(spot)):
				return false
	var room := rect.grow(DecorWalls.GAP)
	for blocker in finder._blockers.get(wall["name"], []) + finder._floor_decor_in_the_way(wall):
		if (blocker as Rect2).intersects(room):
			return false
	for i in GameState.decor_placed.size():
		var placed: Dictionary = GameState.decor_placed[i]
		if DecorWalls.is_on_wall(placed) and String(placed["wall"]) == wall["name"]:
			var at := DecorWalls.placed_position(placed)
			if finder._rect(String(placed["id"]), at.x if wall["axis"] == "x" else at.z, at.y).intersects(room):
				return false
	return true


func _build() -> void:
	var place := _find_place()
	if place.is_empty():
		push_warning("PhotoWall: nowhere on the walls for it")
		return
	var wall: Dictionary = place["wall"]
	var out := Vector3(0, 0, 1) if wall["axis"] == "x" else Vector3(1, 0, 0)
	global_position = DecorWalls.point(wall, float(place["along"]), float(place["y"])) + out * (BOARD_DEPTH * 0.5 + 0.01)
	rotation.y = deg_to_rad(float(wall["turn"]))
	var board := Vector2(float(place["width"]), float(place["height"]))
	_build_board(board)
	var friends := best_friends()
	var columns := maxi(int(board.x / (PHOTO.x + 0.16)), 1)
	var rows := maxi(int(board.y / (PHOTO.y + 0.08)), 1)
	for i in mini(friends.size(), columns * rows):
		var column := i % columns
		var row := i / columns
		var x := (column - (columns - 1) * 0.5) * (board.x / columns)
		var y := ((rows - 1) * 0.5 - row) * (board.y / rows)
		var tilt := deg_to_rad(sin(i * 2.7) * 5.0)  # Pinned up by hand, a little crooked.
		_pin(friends[i], i, Vector3(x, y, BOARD_DEPTH * 0.5 + 0.006), tilt)
		shown.append(friends[i])
	if friends.is_empty():  # Nobody yet: a little card saying what it's for.
		var hint := Label3D.new()
		hint.text = String(record.get("empty_text", "Best friends go here"))
		hint.font_size = 40
		hint.pixel_size = 0.004
		hint.modulate = Color(0.35, 0.22, 0.12)
		hint.outline_size = 0
		hint.position = Vector3(0.0, 0.0, BOARD_DEPTH * 0.5 + 0.01)
		UiStyle.title(hint)
		add_child(hint)


func _build_board(size: Vector2) -> void:
	var cork := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, size.y, BOARD_DEPTH)
	cork.mesh = mesh
	cork.material_override = _material(CORK)
	add_child(cork)
	var border := 0.06
	for side in [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]:
		var strip := MeshInstance3D.new()
		var strip_mesh := BoxMesh.new()
		strip_mesh.size = Vector3(size.x + border * 2.0, border, BOARD_DEPTH + 0.02) if side.x == 0 else Vector3(border, size.y, BOARD_DEPTH + 0.02)
		strip.mesh = strip_mesh
		strip.material_override = _material(FRAME)
		strip.position = Vector3(side.x * (size.x + border) * 0.5, side.y * (size.y + border) * 0.5, 0.0)
		add_child(strip)
	var title := Label3D.new()  # A painted sign over it.
	title.text = String(record.get("title", "Our regulars"))
	title.font_size = 56
	title.pixel_size = 0.004
	title.modulate = Color(0.98, 0.9, 0.7)
	title.outline_modulate = Color(0.35, 0.18, 0.1)
	title.outline_size = 12
	title.position = Vector3(0.0, size.y * 0.5 + 0.17, 0.02)
	UiStyle.title(title)
	add_child(title)


# One print: white border, their picture, their name, a red pin.
func _pin(regular_id: String, index: int, at: Vector3, tilt: float) -> void:
	var card := Node3D.new()
	card.name = "Photo_" + regular_id
	card.position = at
	card.rotation.z = tilt
	add_child(card)
	var paper := MeshInstance3D.new()
	var paper_mesh := BoxMesh.new()
	paper_mesh.size = Vector3(PHOTO.x, PHOTO.y, 0.006)
	paper.mesh = paper_mesh
	paper.material_override = _material(Color(0.98, 0.97, 0.94))
	card.add_child(paper)
	var picture := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(PICTURE, PICTURE)
	picture.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = _photo_of(regular_id, BACKDROPS[index % BACKDROPS.size()])
	picture.material_override = material
	picture.position = Vector3(0.0, (PHOTO.y - PICTURE) * 0.5 - 0.03, 0.004)
	card.add_child(picture)
	var label := Label3D.new()
	label.text = String(GameState.regulars.get(regular_id, {}).get("name", regular_id.capitalize()))
	label.font_size = 30
	label.pixel_size = 0.0032
	label.modulate = Color(0.25, 0.18, 0.12)
	label.outline_size = 0
	label.position = Vector3(0.0, -PHOTO.y * 0.5 + 0.045, 0.005)
	card.add_child(label)
	var pin := MeshInstance3D.new()
	var head := SphereMesh.new()
	head.radius = 0.018
	head.height = 0.036
	pin.mesh = head
	pin.material_override = _material(Color(0.85, 0.2, 0.18))
	pin.position = Vector3(0.0, PHOTO.y * 0.5 - 0.03, 0.015)
	card.add_child(pin)


# Their picture: their model, head and shoulders, drawn once.
func _photo_of(regular_id: String, backdrop: Color) -> Texture2D:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(PHOTO_PIXELS, PHOTO_PIXELS)
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	get_tree().create_timer(1.5).timeout.connect(func():  # Long enough to settle into their idle pose, then it's a photo.
		if is_instance_valid(viewport):
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = backdrop
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1, 1, 1)
	environment.ambient_light_energy = 0.7
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 1.1
	viewport.add_child(sun)
	var figure := RegularFigure.make(regular_id)
	viewport.add_child(figure)
	var height := float(GameData.characters.get(regular_id, {}).get("model", {}).get("height", 1.1))
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.position = Vector3(0.0, height * 0.78, height * 1.55)
	viewport.add_child(camera)
	camera.look_at(Vector3(0.0, height * 0.72, 0.0))
	camera.current = true
	return viewport.get_texture()


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

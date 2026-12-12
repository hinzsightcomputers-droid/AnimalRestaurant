# PartyPhotos: the board of party photos on the party room's wall
# (data/party_room.json "photos"). Every party that's had its cake
# (GameState.party_photos) gets a print: the guests lined up in a little world
# of their own (a SubViewport), the host in the middle at the front, drawn
# once, with the host's name and the date on the white border. The newest
# 'max' are pinned up, newest first. PartyRoom builds it and calls refresh()
# when a party's photo is taken.
class_name PartyPhotos
extends Node3D

const PIXELS := Vector2i(256, 192)
const PRINT := Vector2(0.5, 0.52)     # With its border, across and up.
const PICTURE := Vector2(0.42, 0.315)
const BOARD_DEPTH := 0.04
const CORK := Color(0.72, 0.53, 0.33)
const FRAME := Color(0.42, 0.27, 0.16)
const BACKDROPS := [Color("f3c6c0"), Color("f6d7a7"), Color("c9dbef"), Color("cfe3c4"), Color("e8d0ef")]
const FLAGS := [Color("E8574A"), Color("F4C04E"), Color("6DB36B"), Color("5AA6D6"), Color("E58BB4")]
const IN_PHOTO := 5                   # People in one picture: the host and four more.
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var settings: Dictionary = {}
var size := Vector2(3.4, 1.2)
var _prints: Node3D


static func make(from_settings: Dictionary) -> PartyPhotos:
	var board := PartyPhotos.new()
	board.name = "PartyPhotos"
	board.settings = from_settings
	var wanted: Array = from_settings.get("size", [3.4, 1.2])
	board.size = Vector2(float(wanted[0]), float(wanted[1]))
	return board


func _ready() -> void:
	_build_board()
	refresh()


# Pins up the newest photos again (after a party's had its cake).
func refresh() -> void:
	if _prints != null:
		_prints.queue_free()
	_prints = Node3D.new()
	_prints.name = "Prints"
	add_child(_prints)
	var photos: Array = GameState.party_photos.duplicate()
	photos.reverse()
	var columns := maxi(int(size.x / (PRINT.x + 0.08)), 1)
	var rows := maxi(int(size.y / (PRINT.y + 0.04)), 1)
	var count := mini(mini(photos.size(), columns * rows), int(settings.get("max", 10)))
	for i in count:
		var column := i % columns
		var row := i / columns
		var x := (column - (columns - 1) * 0.5) * (size.x / columns)
		var y := ((rows - 1) * 0.5 - row) * (size.y / rows)
		_pin(photos[i], photos.size() - 1 - i, Vector3(x, y, BOARD_DEPTH * 0.5 + 0.006), deg_to_rad(sin(i * 2.3 + 1.0) * 5.0))
	if photos.is_empty():
		var hint := Label3D.new()
		hint.text = String(settings.get("empty_text", "Party photos go here"))
		hint.font_size = 40
		hint.pixel_size = 0.004
		hint.modulate = Color(0.35, 0.22, 0.12)
		hint.outline_size = 0
		hint.position = Vector3(0.0, 0.0, BOARD_DEPTH * 0.5 + 0.01)
		UiStyle.title(hint)
		_prints.add_child(hint)


func shown_count() -> int:
	return _prints.get_children().filter(func(n): return n.name.begins_with("Photo")).size() if _prints != null else 0


func _build_board() -> void:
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
	var title := Label3D.new()
	title.text = String(settings.get("title", "Party photos"))
	title.font_size = 56
	title.pixel_size = 0.004
	title.modulate = Color(0.98, 0.9, 0.7)
	title.outline_modulate = Color(0.35, 0.18, 0.1)
	title.outline_size = 12
	title.position = Vector3(0.0, size.y * 0.5 + 0.17, 0.02)
	UiStyle.title(title)
	add_child(title)


# One print: white border, the picture, "{host}'s party", the date, a pin.
func _pin(photo: Dictionary, index: int, at: Vector3, tilt: float) -> void:
	var card := Node3D.new()
	card.name = "Photo%d" % index
	card.position = at
	card.rotation.z = tilt
	_prints.add_child(card)
	var paper := MeshInstance3D.new()
	var paper_mesh := BoxMesh.new()
	paper_mesh.size = Vector3(PRINT.x, PRINT.y, 0.006)
	paper.mesh = paper_mesh
	paper.material_override = _material(Color(0.98, 0.97, 0.94))
	card.add_child(paper)
	var picture := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = PICTURE
	picture.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = _photo_of(photo, BACKDROPS[index % BACKDROPS.size()])
	picture.material_override = material
	picture.position = Vector3(0.0, (PRINT.y - PICTURE.y) * 0.5 - 0.03, 0.004)
	card.add_child(picture)
	var label := Label3D.new()
	var host := String(photo.get("host", ""))
	var host_name := String(GameState.regulars.get(host, {}).get("name", host.capitalize()))
	label.text = String(settings.get("caption", "{host}'s party\n{date}")).format({ "host": host_name, "date": pretty_date(String(photo.get("date", ""))) })
	label.font_size = 22
	label.pixel_size = 0.003
	label.line_spacing = -4.0
	label.modulate = Color(0.25, 0.18, 0.12)
	label.outline_size = 0
	label.position = Vector3(0.0, -PRINT.y * 0.5 + 0.075, 0.005)
	card.add_child(label)
	var pin := MeshInstance3D.new()
	var head := SphereMesh.new()
	head.radius = 0.018
	head.height = 0.036
	pin.mesh = head
	pin.material_override = _material(Color(0.85, 0.2, 0.18))
	pin.position = Vector3(0.0, PRINT.y * 0.5 - 0.025, 0.015)
	card.add_child(pin)


# "2026-12-11" -> "Dec 11".
static func pretty_date(date: String) -> String:
	var parts := date.split("-")
	if parts.size() != 3 or not parts[1].is_valid_int():
		return date
	var month := clampi(int(parts[1]) - 1, 0, 11)
	return "%s %d" % [MONTHS[month], int(parts[2])]


# The group shot: everyone in a row, the host in front in the middle, bunting
# behind, drawn once.
func _photo_of(photo: Dictionary, backdrop: Color) -> Texture2D:
	var viewport := SubViewport.new()
	viewport.size = PIXELS
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_prints.add_child(viewport)
	get_tree().create_timer(1.5).timeout.connect(func():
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
	sun.rotation_degrees = Vector3(-35, 20, 0)
	sun.light_energy = 1.1
	viewport.add_child(sun)
	# Everyone: the host first, then the rest in the order they came.
	var host := String(photo.get("host", ""))
	var people: Array = [host] if not host.is_empty() else []
	for someone in photo.get("guests", []):
		if String(someone) != host:
			people.append(String(someone))
	people = people.slice(0, IN_PHOTO)
	var tallest := 1.0
	var spots := [Vector2(0.0, 0.25), Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(-0.98, -0.25), Vector2(0.98, -0.25)]
	for i in people.size():
		var figure := figure_for(people[i])
		viewport.add_child(figure)
		var spot: Vector2 = spots[i]
		figure.position = Vector3(spot.x, 0.0, spot.y)
		figure.rotation.y = -spot.x * 0.15  # A little turned in to the middle.
		tallest = maxf(tallest, _height_of(people[i]))
	# Bunting strung behind them.
	for i in 11:
		var flag := MeshInstance3D.new()
		var flag_mesh := PrismMesh.new()
		flag_mesh.size = Vector3(0.22, 0.26, 0.02)
		flag.mesh = flag_mesh
		flag.material_override = _material(FLAGS[i % FLAGS.size()])
		var x := (i - 5) * 0.28
		flag.position = Vector3(x, tallest + 0.35 - cos(x * 0.6) * 0.08, -0.8)
		flag.rotation.z = PI
		viewport.add_child(flag)
	var camera := Camera3D.new()
	camera.fov = 38.0
	camera.position = Vector3(0.0, tallest * 0.8, 2.2 + tallest * 0.7)
	viewport.add_child(camera)
	camera.look_at(Vector3(0.0, tallest * 0.55, 0.0))
	camera.current = true
	return viewport.get_texture()


# A regular's or a townsperson's model (their species' if they've none of
# their own), or a little stand-in.
static func figure_for(person_id: String) -> RegularFigure:
	if GameData.characters.has(person_id):
		return RegularFigure.make(person_id)
	var person := GameData.get_townsfolk(person_id)
	var own: Dictionary = person.get("model", {})
	if own.is_empty():
		var kind := GameData.get_species(String(person.get("species", ""))) if not String(person.get("species", "")).is_empty() else {}
		var models: Array = kind.get("models", [])
		if not models.is_empty():
			var height: Array = kind.get("height", [1.0, 1.1])
			own = { "path": models[0], "height": (float(height[0]) + float(height[1])) * 0.5 }
	var figure := RegularFigure.make_from(own, person_id)
	if figure.get_child_count() == 0:  # In their own colour, like their stand-in body at the table.
		var kind := GameData.get_species(String(person.get("species", "")))
		var colour := Color.html(String(person.get("color", kind.get("color", "#D8B48A"))))
		CottageDressing._ball(figure, Vector3(0, 0.45, 0), 0.32, colour, 1.3)
		CottageDressing._ball(figure, Vector3(0, 0.95, 0), 0.24, colour)
	return figure


static func _height_of(person_id: String) -> float:
	if GameData.characters.has(person_id):
		return float(GameData.characters[person_id].get("model", {}).get("height", 1.1))
	return float(GameData.get_townsfolk(person_id).get("model", {}).get("height", 1.1))


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

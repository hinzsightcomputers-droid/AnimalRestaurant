# Makeover: stage 5's signature look (data/makeovers.json). Once stage 5 is
# open and no look is picked yet (after its reveal's curtains), the picker
# (MakeoverPicker) comes up: moving between the cards tries each look on the
# room, choosing keeps it (GameState.makeover). A look tints the room's walls
# and dining floor (the shared RoomPanel materials) and hangs its signature
# pieces over the dining room: lanterns, plants or glass floats in two rows, a
# string of pennants by the booths, and a name board in the middle. Built by
# SeatingLayout, from the stage with "makeover".
class_name Makeover
extends Node3D

const PATH := "res://data/makeovers.json"
const CEILING := 3.0
const CORD := Color("3A2E26")
const ROPE := Color("C8AE82")

static var _data: Dictionary = {}

var _pieces: Node3D
var _picker_open := false
var _check_left := 2.0
var shown := ""  # The look on the room now ("" as built).


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	return Stages.has("makeover")


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get(key, "")).format(values)


static func look(key: String) -> Dictionary:
	return data().get("looks", {}).get(key, {})


static func keys() -> Array:
	return data().get("looks", {}).keys()


static func make() -> Makeover:
	var makeover := Makeover.new()
	makeover.name = "Makeover"
	return makeover


func _ready() -> void:
	top_level = true
	process_mode = Node.PROCESS_MODE_ALWAYS  # (So the picker's previews show while the game waits.)
	show_look(GameState.makeover)


func _exit_tree() -> void:
	_tint({})  # The shared materials go back as built (a stage change, or leaving to the menu).


# No look yet: the picker comes up once a chef's in and nothing else is showing.
func _process(delta: float) -> void:
	if not GameState.makeover.is_empty() or _picker_open or get_tree().paused:
		return
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = 1.0
	if Player.find(get_tree(), 0) == null:
		return
	var chef := Player.find(get_tree(), 0)
	if chef.movement_locked or chef.in_conversation():  # (Not over a talk or a ticket being written.)
		return
	if get_tree().root.find_children("*", "CanvasLayer", true, false).any(func(n): return n is StageReveal):
		return
	open_picker()


func open_picker() -> void:
	if _picker_open:
		return
	_picker_open = true
	var picker := MakeoverPicker.open(self)
	picker.closed.connect(func(): _picker_open = false)


# The room in look `key` ("" as built): its colours and its pieces.
func show_look(key: String) -> void:
	shown = key
	var record := look(key)
	_tint(record)
	if _pieces != null and is_instance_valid(_pieces):
		_pieces.free()
	_pieces = null
	if record.is_empty() or not is_inside_tree():
		return
	_pieces = Node3D.new()
	_pieces.name = "MakeoverPieces"
	add_child(_pieces)
	var high := float(data().get("hang_height", 2.55))
	for piece in record.get("pieces", []):
		var from: Array = piece.get("from", [0, 0])
		var to: Array = piece.get("to", [0, 0])
		var a := Vector3(float(from[0]), high, float(from[1]))
		var b := Vector3(float(to[0]), high, float(to[1]))
		var count := maxi(1, int(piece.get("count", 4)))
		var colors: Array = piece.get("colors", ["#FFFFFF"])
		if piece.get("kind", "") == "pennants":
			_pennants(a + Vector3.UP * 0.25, b + Vector3.UP * 0.25, count, colors)
			continue
		for i in count:
			var at := a.lerp(b, float(i) / maxf(1.0, count - 1))
			match String(piece.get("kind", "")):
				"lanterns":
					_lantern(at)
				"plants":
					_plant(at, i)
				"floats":
					_float(at, Color(String(colors[i % colors.size()])))
	var board: Array = data().get("board", [-1.1, 0.45])
	_board(Vector3(float(board[0]), high, float(board[1])), String(record.get("board", record.get("name", ""))))
	MeshMerge.gather(_pieces)


# The shared wall and floor materials in `record`'s colours (empty: as built).
static func _tint(record: Dictionary) -> void:
	var wall := RoomPanel.material_for(RoomPanel.Kind.WALL)
	var floor := RoomPanel.material_for(RoomPanel.Kind.FLOOR)
	wall.set_shader_parameter("wall_paint", _paint(record.get("walls", null)))
	wall.set_shader_parameter("wood_paint", _paint(record.get("wood", null)))
	floor.set_shader_parameter("tint", _vector(record.get("floor", null)))


# A paint from ["#colour", how much 0-1] (null: back to the shader's own, unpainted).
static func _paint(values) -> Variant:
	if not values is Array or values.size() < 2:
		return null
	var color := Color(String(values[0])).srgb_to_linear()  # (The shader takes it as linear light.)
	return Vector4(color.r, color.g, color.b, float(values[1]))


static func _vector(values) -> Variant:
	return Vector3(float(values[0]), float(values[1]), float(values[2])) if values is Array and values.size() >= 3 else null


# --- The pieces ----------------------------------------------------------------

func _cord(at: Vector3, bottom: float) -> void:
	CottageDressing._cyl(_pieces, Vector3(at.x, (CEILING + bottom) * 0.5, at.z), 0.008, 0.008, CEILING - bottom, CORD)


func _lantern(at: Vector3) -> void:
	_cord(at, at.y + 0.2)
	var holder := CottageDressing._holder(_pieces, "Lantern", at)
	CottageDressing._box(holder, Vector3(0, 0.2, 0), Vector3(0.22, 0.03, 0.22), CORD)  # Its cap and base.
	CottageDressing._box(holder, Vector3(0, -0.14, 0), Vector3(0.2, 0.03, 0.2), CORD)
	for corner in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		CottageDressing._box(holder, Vector3(corner.x * 0.085, 0.03, corner.y * 0.085), Vector3(0.025, 0.32, 0.025), CORD)
	var glow := CottageDressing._box(holder, Vector3(0, 0.03, 0), Vector3(0.15, 0.27, 0.15), Color("FFC66B"))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("FFC66B")
	material.emission_enabled = true
	material.emission = Color("FFB347")
	material.emission_energy_multiplier = 1.6
	glow.material_override = material


func _plant(at: Vector3, i: int) -> void:
	_cord(at, at.y + 0.12)
	var holder := CottageDressing._holder(_pieces, "HangingPlant", at)
	CottageDressing._cyl(holder, Vector3(0, 0, 0), 0.16, 0.11, 0.2, Color("C46A45"))  # The pot.
	var leaf := Color("6FA14E") if i % 2 == 0 else Color("8DBA5E")
	CottageDressing._ball(holder, Vector3(0, 0.12, 0), 0.2, leaf, 0.7)
	for j in 4:  # Trailing vines.
		var angle := j * TAU / 4.0 + i
		var drop := 0.35 + 0.15 * ((i + j) % 3)
		var spot := Vector3(cos(angle) * 0.15, -drop * 0.5, sin(angle) * 0.15)
		CottageDressing._cyl(holder, spot, 0.012, 0.012, drop, leaf.darkened(0.15))
		CottageDressing._ball(holder, spot + Vector3(0, -drop * 0.5, 0), 0.045, leaf)
		if (i + j) % 3 == 0:
			CottageDressing._ball(holder, spot + Vector3(0, -drop * 0.2, 0), 0.035, Color("F2A7C0"))  # A flower.


func _float(at: Vector3, color: Color) -> void:
	_cord(at, at.y + 0.16)
	var holder := CottageDressing._holder(_pieces, "GlassFloat", at)
	var ball := CottageDressing._ball(holder, Vector3.ZERO, 0.16, color)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color, 0.8)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.15
	material.metallic_specular = 0.9
	ball.material_override = material
	CottageDressing._cyl(holder, Vector3.ZERO, 0.165, 0.165, 0.03, ROPE)  # The rope net's band...
	var up := CottageDressing._cyl(holder, Vector3.ZERO, 0.165, 0.165, 0.03, ROPE)  # ...and its loop over the top.
	up.rotation.x = PI / 2.0


func _pennants(a: Vector3, b: Vector3, count: int, colors: Array) -> void:
	var line := CottageDressing._holder(_pieces, "Pennants", (a + b) * 0.5)
	var length := a.distance_to(b)
	line.look_at(b, Vector3.UP)
	CottageDressing._box(line, Vector3.ZERO, Vector3(0.012, 0.012, length), CORD)
	for i in count:
		var flag := MeshInstance3D.new()
		var mesh := PrismMesh.new()
		mesh.size = Vector3(0.22, 0.26, 0.01)
		flag.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(String(colors[i % colors.size()]))
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		flag.material_override = material
		flag.position = Vector3(0, -0.14, -length * 0.5 + (i + 0.5) * length / count)
		flag.rotation = Vector3(0, PI / 2.0, PI)  # Point down, flat along the string.
		line.add_child(flag)


func _board(at: Vector3, words: String) -> void:
	var holder := CottageDressing._holder(_pieces, "NameBoard", at)
	holder.rotation.y = PI / 2.0  # Facing the camera (from the right).
	for side in [-1.0, 1.0]:
		CottageDressing._cyl(holder, Vector3(side * 0.7, (CEILING - at.y) * 0.5 + 0.2, 0), 0.008, 0.008, CEILING - at.y - 0.4, CORD)
	CottageDressing._box(holder, Vector3.ZERO, Vector3(1.8, 0.44, 0.06), CottageDressing.DARK_WOOD)
	CottageDressing._box(holder, Vector3.ZERO, Vector3(1.66, 0.32, 0.07), Color("F3E6C8"))
	for face in [1.0, -1.0]:
		var label := Label3D.new()
		label.text = words
		label.font = UiStyle.title_font()
		label.font_size = 64
		label.pixel_size = 0.004
		label.modulate = Color("5A3A26")
		label.outline_size = 0
		label.position = Vector3(0, 0, 0.04 * face)
		label.rotation.y = 0.0 if face > 0 else PI
		holder.add_child(label)

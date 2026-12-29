# MusicCorner: stage 4's music nights (data/music_nights.json). A stool, a
# round rug and a mic stand in a corner of the dining room, there from the
# stage on. Once a week during dinner a regular sits there with an instrument
# and plays: their song takes over from the hour's music, notes float up, and
# while they play customers have longer to be served quickly and tip more
# (GameState.upgrade_bonus adds MusicCorner.bonus). Built by SeatingLayout.
class_name MusicCorner
extends Node3D

const PATH := "res://data/music_nights.json"
const CHECK_SECONDS := 1.0
const NOTE_COLORS := [Color("F4C04E"), Color("E8574A"), Color("5AA6D6"), Color("E58BB4"), Color("6DB36B")]
const WOOD := Color(0.55, 0.34, 0.2)
const WOOD_DARK := Color(0.38, 0.23, 0.14)
const RUG := Color(0.42, 0.18, 0.35)
const RUG_EDGE := Color(0.95, 0.78, 0.35)
const METAL := Color(0.18, 0.18, 0.2)

static var playing := false   # Someone's playing right now (for bonus()).
static var _data: Dictionary = {}

var musician: Dictionary = {}   # Tonight's { regular, song, instrument }, or {} if it isn't a music night.
var _figure: RegularFigure
var _check_left := 0.0
var _note_left := 0.0
var _forced := false            # The debug panel started it.


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	for stage in range(1, GameState.stage + 1):
		if bool(Stages.info(stage).get("music_nights", false)):
			return true
	return false


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


# What music night adds to an upgrade bonus (patient_seconds, tip_percent) while someone plays.
static func bonus(key: String) -> float:
	if not playing:
		return 0.0
	return float(data().get(key, 0.0)) if key in ["patient_seconds", "tip_percent"] else 0.0


static func is_music_night() -> bool:
	return is_open() and GameClock.restaurant_weekday() == int(data().get("weekday", 5))


# This week's musician: the musicians you've met take turns week by week,
# skipping anyone already coming in to eat today if someone else can play.
static func tonights_musician() -> Dictionary:
	var met: Array = data().get("musicians", []).filter(func(m):
		var record: Dictionary = GameState.regulars.get(String(m.get("regular", "")), {})
		return not record.is_empty() and record.get("introduced", false))
	if met.is_empty():
		return {}
	var coming := PartyBookings._regulars_planned_today()
	var free := met.filter(func(m): return not String(m["regular"]) in coming)
	var pool := free if not free.is_empty() else met
	var week := int(GameClock.now_unix() / (7 * 86400))
	return pool[week % pool.size()]


static func make() -> MusicCorner:
	var corner := MusicCorner.new()
	corner.name = "MusicCorner"
	return corner


func _ready() -> void:
	var at: Array = data().get("corner", [-5.3, -2.35])
	position = Vector3(float(at[0]), 0.0, float(at[1]))
	rotation.y = deg_to_rad(float(data().get("turn", 0.0)))
	_build()
	playing = false
	if is_music_night():
		musician = tonights_musician()
		if not musician.is_empty():
			get_tree().create_timer(9.0, false).timeout.connect(func(): GameEvents.announce(text("morning", { "name": _name() })))


func _exit_tree() -> void:
	if playing:
		playing = false


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_SECONDS
		var should := not musician.is_empty() and (_forced or (is_music_night() and DayCycle.is_open() and DayCycle.meal == _meal_index()))
		if should and not playing:
			_start()
		elif not should and playing:
			_stop()
		elif playing:
			Music.play(String(musician.get("song", "")))  # Again from the top if the song ended.
	if playing:
		_note_left -= delta
		if _note_left <= 0.0:
			_note_left = float(data().get("note_seconds", 1.6))
			_float_note()


# Play now, whatever night it is (the debug panel).
func play_now() -> void:
	musician = tonights_musician()
	if musician.is_empty():
		GameEvents.announce("Nobody to play yet: meet a regular who plays first.")
		return
	_forced = true
	_check_left = 0.0


func stop_now() -> void:
	_forced = false
	musician = {}  # Not again tonight.
	if playing:
		_stop()


func _start() -> void:
	playing = true
	_figure = RegularFigure.make(String(musician["regular"]))
	add_child(_figure)
	_figure.position = Vector3(0.0, 0.0, -0.05)
	var tall := float(GameData.characters.get(String(musician["regular"]), {}).get("model", {}).get("height", 1.2))
	_figure.add_child(_instrument_for(String(musician.get("instrument", "guitar")), tall))
	_build_mic(tall)
	Music.play(String(musician.get("song", "")), 2.0)
	GameEvents.announce(text("starts", { "name": _name() }))
	var intro := RegularMemory.voice(String(musician["regular"]), "music_intro")
	if not intro.is_empty():  # A word from the musician before the first song.
		get_tree().create_timer(3.0, false).timeout.connect(func(): GameEvents.announce(text("intro", { "name": _name(), "line": intro })))


func _stop() -> void:
	playing = false
	if is_instance_valid(_figure):
		_figure.queue_free()
	_figure = null
	if not _forced:
		GameEvents.announce(text("ends", { "name": _name() }))
	Music.play_hour_themes()


func _float_note() -> void:
	var note := ["♪", "♫", "♩", "♬"].pick_random() as String
	var color: Color = NOTE_COLORS.pick_random()
	var from := global_position + Vector3(randf_range(-0.35, 0.35), 1.5, randf_range(-0.2, 0.3))
	var label := FloatText.pop(get_parent(), from, note, color, 64)
	if label != null:
		label.position.x += randf_range(-0.2, 0.2)


func _name() -> String:
	return PartyBookings.guest_name({ "regular": musician.get("regular", "") })


static func _meal_index() -> int:
	var phases: Array = GameData.day_settings.get("phases", [])
	var wanted := String(data().get("meal", "")).to_lower()
	for i in phases.size():
		if String(phases[i].get("name", "")).to_lower() == wanted:
			return i
	return maxi(phases.size() - 1, 0)


# --- Building -------------------------------------------------------------------

func _build() -> void:
	var rug := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.85
	disc.bottom_radius = 0.85
	disc.height = 0.012
	rug.mesh = disc
	rug.material_override = _material(RUG_EDGE)
	rug.position.y = 0.006
	add_child(rug)
	var inner := MeshInstance3D.new()
	var inner_disc := CylinderMesh.new()
	inner_disc.top_radius = 0.72
	inner_disc.bottom_radius = 0.72
	inner_disc.height = 0.014
	inner.mesh = inner_disc
	inner.material_override = _material(RUG)
	inner.position.y = 0.008
	add_child(inner)
	# The stool at the back of the rug (for between songs).
	_cylinder(Vector3(0.0, 0.47, -0.5), 0.19, 0.06, WOOD)
	for i in 3:
		var angle := TAU * i / 3.0
		var leg := _box(Vector3(cos(angle) * 0.12, 0.22, -0.5 + sin(angle) * 0.12), Vector3(0.035, 0.45, 0.035), WOOD_DARK)
		leg.rotation = Vector3(sin(angle) * 0.12, 0.0, -cos(angle) * 0.12)
	MeshMerge.gather(self)  # (Before the mic, which a musician's own replaces.)
	_build_mic(1.25)
	# Something to keep chefs off the stool (decor keeps clear by data/seating.json).
	var body := StaticBody3D.new()
	add_child(body)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.4
	cylinder.height = 1.0
	shape.shape = cylinder
	shape.position = Vector3(0.0, 0.5, 0.0)
	body.add_child(shape)


# The mic stand in front, at the height of a mouth on someone `tall` metres high.
func _build_mic(tall: float) -> void:
	var old := get_node_or_null("Mic")
	if old != null:
		old.free()
	var stand := Node3D.new()
	stand.name = "Mic"
	add_child(stand)
	var top := tall * 0.78
	var parts := [[Vector3(0.0, 0.01, 0.42), Vector3(0.24, 0.02, 0.24)], [Vector3(0.0, top * 0.5, 0.42), Vector3(0.03, top, 0.03)]]
	for part in parts:
		var piece := _box(part[0], part[1], METAL)
		piece.reparent(stand)
	var mic := MeshInstance3D.new()
	var head := SphereMesh.new()
	head.radius = 0.045
	head.height = 0.11
	mic.mesh = head
	mic.material_override = _material(Color(0.55, 0.55, 0.58))
	mic.position = Vector3(0.0, top + 0.02, 0.33)
	stand.add_child(mic)
	var arm := _box(Vector3(0.0, top, 0.38), Vector3(0.025, 0.025, 0.1), METAL)
	arm.reparent(stand)


# A guitar (or a small ukulele) held in front, `tall` the player's height.
func _instrument_for(kind: String, tall: float) -> Node3D:
	var held := _instrument(kind)
	held.position = Vector3(0.0, tall * 0.5, 0.18)
	return held


# A guitar (or a small ukulele) held across the lap.
func _instrument(kind: String) -> Node3D:
	var small := kind == "ukulele"
	var size := 0.6 if small else 1.0
	var holder := Node3D.new()
	holder.name = "Instrument"
	holder.position = Vector3(0.05, 0.62, 0.22)
	holder.rotation = Vector3(0.0, 0.0, deg_to_rad(28.0))
	var body_color := Color(0.85, 0.55, 0.25) if not small else Color(0.92, 0.7, 0.4)
	for part in [[Vector3(-0.1, 0.0, 0.0), 0.15], [Vector3(0.06, 0.0, 0.0), 0.12]]:
		var mesh := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = float(part[1]) * size
		disc.bottom_radius = float(part[1]) * size
		disc.height = 0.07 * size
		mesh.mesh = disc
		mesh.material_override = _material(body_color)
		mesh.rotation.x = PI * 0.5
		mesh.position = (part[0] as Vector3) * size
		holder.add_child(mesh)
	var hole := MeshInstance3D.new()
	var hole_mesh := CylinderMesh.new()
	hole_mesh.top_radius = 0.045 * size
	hole_mesh.bottom_radius = 0.045 * size
	hole_mesh.height = 0.075 * size
	hole.mesh = hole_mesh
	hole.material_override = _material(Color(0.2, 0.12, 0.08))
	hole.rotation.x = PI * 0.5
	hole.position = Vector3(-0.02, 0.0, 0.004) * size
	holder.add_child(hole)
	var neck := MeshInstance3D.new()
	var neck_box := BoxMesh.new()
	neck_box.size = Vector3(0.42, 0.045, 0.03) * size
	neck.mesh = neck_box
	neck.material_override = _material(WOOD_DARK)
	neck.position = Vector3(0.36, 0.0, 0.0) * size
	holder.add_child(neck)
	return holder


func _box(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _material(color)
	mesh.position = at
	add_child(mesh)
	return mesh


func _cylinder(at: Vector3, radius: float, height: float, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = height
	mesh.mesh = shape
	mesh.material_override = _material(color)
	mesh.position = at
	add_child(mesh)
	return mesh


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material

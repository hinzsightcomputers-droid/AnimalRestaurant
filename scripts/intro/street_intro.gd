# StreetIntro: the start screen. The restaurant seen from across the street,
# lights off and the sign saying closed, while animals stroll past. The sky
# follows the real local time (morning, day, evening, or night after 7pm). Press
# start and the chef walks up, unlocks the door, goes in, closes it, flips the
# sign to open and the lights come on; then a circle wipe opens on the
# restaurant. Pressing again skips ahead. F4 previews the other times of day.
# Nobody walks through anybody, and nobody stops: the chef has the strip by the
# building, and the animals walk the two lanes beyond it, each lane all at one
# speed, so nobody catches anybody. The opening always takes the same time.
# After closing on the same day it's After Hours (see DayCycle): the prompt
# says so, and the chef unlocks the door and goes in but leaves the sign on
# closed.
# It comes after the LogoSplash, through a circle wipe. The main theme (started
# on the splash) slowly fades out once the lights come on, reaching silence as
# the circle wipe closes to black.
extends Node3D

const MAIN_SCENE := "res://scenes/main.tscn"
const CAMERA_START := Vector3(0, 2.6, 11.5)
const CAMERA_LOOK_START := Vector3(0, 2.0, 0)
const CAMERA_CLOSE := Vector3(1.0, 2.2, 8.4)
const CAMERA_LOOK_CLOSE := Vector3(1.0, 1.6, 0)
const CHEF_SPEED := 2.0
const LIGHTS_HOLD_SECONDS := 1.4  # Looking at the lit-up restaurant before the circle wipe.
const WIPE_CLOSE_SECONDS := 0.9   # The circle wipe closing to black (see IrisTransition).
# Where the chef walks: up the sidewalk to the door, in, aside so the door can
# close, then to the sign in the right-hand window.
const DOOR_OUTSIDE := Vector3(0, 0, 0.85)
const DOOR_INSIDE := Vector3(0, 0, -1.1)
const BESIDE_DOOR := Vector3(1.2, 0, -1.1)
const AT_SIGN := Vector3(3.2, 0, -0.75)
# Between the planters and the street lamps at the curb.
const WALKER_LANES := [{ "z": 1.5, "direction": 1.0, "speed": 1.2 }, { "z": 2.05, "direction": -1.0, "speed": 1.1 }]
const WALKER_DIR := "res://design/characters/Extras/"  # Every model in here strolls past.
const WALKER_HEIGHT := [0.9, 1.15]
const WALKER_STRIDE := 1.2  # Meters a second their walk animation is made for.
const WALKER_EDGE := 13.0  # Walkers appear and disappear this far left/right.

# How each time of day looks. sun_angles: [pitch, yaw] in degrees. walker_gap:
# seconds between passers-by [min, max]. window_chance: how many of the
# neighbors' windows are lit.
const LOOKS := {
	"morning": {
		"sky_top": Color(0.45, 0.66, 0.92), "sky_horizon": Color(0.98, 0.84, 0.7), "ground": Color(0.6, 0.55, 0.5),
		"sun_color": Color(1, 0.9, 0.75), "sun_energy": 1.1, "sun_angles": [-25, -40],
		"ambient": Color(1, 0.93, 0.85), "ambient_energy": 0.55,
		"street_lights": 0.0, "window_chance": 0.0, "walker_gap": [1.5, 3.5], "moon": false, "glow": 0.8,
	},
	"day": {
		"sky_top": Color(0.3, 0.55, 0.9), "sky_horizon": Color(0.75, 0.86, 0.95), "ground": Color(0.55, 0.55, 0.52),
		"sun_color": Color(1, 0.97, 0.9), "sun_energy": 1.3, "sun_angles": [-55, -20],
		"ambient": Color(1, 0.97, 0.92), "ambient_energy": 0.6,
		"street_lights": 0.0, "window_chance": 0.0, "walker_gap": [1.2, 3.0], "moon": false, "glow": 0.8,
	},
	"evening": {
		"sky_top": Color(0.32, 0.35, 0.6), "sky_horizon": Color(1.0, 0.6, 0.38), "ground": Color(0.4, 0.32, 0.3),
		"sun_color": Color(1, 0.62, 0.38), "sun_energy": 0.9, "sun_angles": [-10, 40],
		"ambient": Color(1, 0.8, 0.7), "ambient_energy": 0.4,
		"street_lights": 0.9, "window_chance": 0.5, "walker_gap": [2.0, 4.5], "moon": false, "glow": 0.6,
	},
	"night": {
		"sky_top": Color(0.02, 0.03, 0.09), "sky_horizon": Color(0.08, 0.1, 0.22), "ground": Color(0.03, 0.03, 0.05),
		"sun_color": Color(0.6, 0.7, 1.0), "sun_energy": 0.25, "sun_angles": [-40, 30],
		"ambient": Color(0.45, 0.5, 0.8), "ambient_energy": 0.22,
		"street_lights": 1.8, "window_chance": 0.6, "walker_gap": [4.0, 8.0], "moon": true, "glow": 0.9,
	},
}
const LOOK_ORDER := ["morning", "day", "evening", "night"]

@onready var environment: Environment = $WorldEnvironment.environment
@onready var sun: DirectionalLight3D = $Sun
@onready var camera: Camera3D = $Camera
@onready var moon: MeshInstance3D = $Moon
@onready var chef: Node3D = $Chef
@onready var chef_model: Node3D = $Chef/Model
@onready var key: MeshInstance3D = $Chef/Model/Key
@onready var door_hinge: Node3D = $Restaurant/DoorHinge
@onready var sign_pivot: Node3D = $Inside/SignPivot
@onready var walkers: Node3D = $Walkers
@onready var title_ui: CanvasLayer = $TitleUI
@onready var prompt_label: Label = $TitleUI/Prompt
@onready var clock_label: Label = $TitleUI/Clock
@onready var name_label: Label3D = $Restaurant/NameLabel

const NAME_PIXEL_SIZE := 0.0045
const NAME_FITS_LETTERS := 17  # Longer names shrink to fit the board.
const SIGN_WIDTH := 3.6           # The carved sign over the door.

var _look_name := ""
var _look: Dictionary = {}
var _camera_look := CAMERA_LOOK_START  # Where the camera points; tweened with its position.
var _started := false
var _leaving := false
var _time := 0.0
var _next_walker := 0.0
var _walker_models: Array[PackedScene] = []
var _setup: RestaurantSetup = null  # Open while the restaurant is being named.
var _picker: SlotPicker = null      # Open while choosing another restaurant (save slot).
var _sign: Node3D                   # The carved sign (CottageDressing.sign_board).


func _ready() -> void:
	camera.position = CAMERA_START
	_build_cottage()
	($Chef/Model/Body as ChefModel).apply_appearance(Accounts.appearance_of(0))  # Player 1's chef, once they have one.
	_apply_look(look_for_hour(GameClock.now_local()["hour"]))
	_load_walker_models()
	if not GameState.restaurant_name.is_empty():
		_paint_sign(GameState.restaurant_name, Color(GameState.restaurant_color))
	if _after_hours():
		prompt_label.text = "Closed for today. Press E, Enter, or (A) to head in after hours"
	elif GameState.date == GameClock.today():
		prompt_label.text = "Press E, Enter, or (A) to carry on with %s" % DayCycle.phase_name().to_lower()
	prompt_label.text += "\nTab or (Y): your restaurants"
	# A few people already out walking, so the street isn't empty at first.
	for i in 3:
		_spawn_walker((i - 1) * 8.0 + randf_range(-2.0, 2.0))


# Today's already been and closed: going in for After Hours, not to open up.
func _after_hours() -> bool:
	return GameState.date == GameClock.today() and DayCycle.is_after_hours()


# Morning 6-10, day 10-17, evening 17-19, night from 7pm.
static func look_for_hour(hour: int) -> String:
	if hour >= 19 or hour < 6:
		return "night"
	if hour >= 17:
		return "evening"
	if hour >= 10:
		return "day"
	return "morning"


func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if OS.is_debug_build() and key_event != null and key_event.pressed and not key_event.echo and key_event.keycode == KEY_F4:
		_apply_look(LOOK_ORDER[(LOOK_ORDER.find(_look_name) + 1) % LOOK_ORDER.size()])
		return
	if _picker != null:
		return  # The restaurant picker has the keys.
	if not _started and _setup == null and _is_picker_press(event):
		get_viewport().set_input_as_handled()
		_picker = SlotPicker.open(self)
		_picker.closed.connect(func(): _picker = null)
		return
	if _setup != null or not _is_start_press(event):
		return
	if IrisTransition.is_busy():  # The wipe's still opening on this screen: too soon to start.
		get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	_take_over_player_one(InputSetup.device_of_interact_press(event))
	if not _started and GameState.restaurant_name.is_empty():
		_name_restaurant()  # First time: name it before opening up.
	elif not _started:
		_started = true
		_play_opening()
	else:
		_leave()  # Skip the rest.


# Starting on a gamepad makes it Player 1's, so whoever pressed start with
# one plays with it (the keyboard stays WASD).
func _take_over_player_one(device: String) -> void:
	if not device.begins_with("pad_") or InputSetup.is_device_used(device) or InputSetup.active_players() != [0]:
		return
	InputSetup.assign_device(0, device)


# The naming panel, with the sign on the building changing as they type.
func _name_restaurant() -> void:
	title_ui.visible = false
	_setup = RestaurantSetup.new()
	_setup.changed.connect(_paint_sign)
	add_child(_setup)
	await _setup.done
	_setup = null
	_started = true
	_play_opening()


func _paint_sign(restaurant_name: String, color: Color) -> void:
	name_label.text = restaurant_name
	CottageDressing.paint_sign(_sign, restaurant_name, color, SIGN_WIDTH)
	CottageDressing.sign_stars(_sign, GameState.stars, SIGN_WIDTH)


# The storefront as the woodland cottage (like the concept art, and the
# restaurant's outside in the game): the old flat front's walls in cream
# plaster between dark timbers over a stone footing, a shingle roof with a
# smoking chimney, the carved sign with the restaurant's name, striped
# awnings, flower boxes, lanterns by the door, flower barrels, an A-frame
# chalkboard, ivy, and a cherry tree in blossom. The door, glass and lights
# are the scene's own, so the opening still works as before.
func _build_cottage() -> void:
	var front := $Restaurant as Node3D
	for old in ["Cornice", "NameBoard", "AwningLeft", "AwningLeftEdge", "AwningRight", "AwningRightEdge", "AwningDoor", "AwningDoorEdge",
			"PlanterLeft", "PlanterRight", "BushLeft1", "BushLeft2", "BushLeft3", "BushRight1", "BushRight2", "BushRight3"]:
		front.get_node(old).visible = false
	name_label.visible = false  # The carved sign carries the name now.
	var plaster := StandardMaterial3D.new()
	plaster.albedo_color = Color("F2DFC0")
	plaster.roughness = 0.95
	for wall in ["PierLeft", "PierMiddleLeft", "PierMiddleRight", "PierRight", "BelowWindowLeft", "BelowWindowRight", "AboveWindowLeft", "AboveWindowRight", "AboveDoor"]:
		(front.get_node(wall) as MeshInstance3D).material_override = plaster
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("9A8F80")
	stone.roughness = 1.0
	for trim in ["BaseTrimLeft", "BaseTrimRight"]:
		(front.get_node(trim) as MeshInstance3D).material_override = stone
	var cottage := Node3D.new()
	cottage.name = "Cottage"
	front.add_child(cottage)
	var timbers := Node3D.new()
	cottage.add_child(timbers)
	var timber := Color("5A3D2B")
	for x in [-6.0, -4.6, -1.8, -0.72, 0.72, 1.8, 4.6, 6.0]:  # Posts: the corners, either side of each window and the door.
		CottageDressing._box(timbers, Vector3(x, 2.25, 0.17), Vector3(0.18, 3.9, 0.06), timber)
	for y in [0.42, 0.9, 2.7]:  # Sill, window-bottom and window-top beams, either side of the door.
		for side in [-1.0, 1.0]:
			CottageDressing._box(timbers, Vector3(side * 3.36, y, 0.17), Vector3(5.28, 0.15, 0.06), timber)
	CottageDressing._box(timbers, Vector3(0.0, 4.02, 0.17), Vector3(12.2, 0.2, 0.07), timber)  # The top beam.
	for side in [-1.0, 1.0]:  # A brace in each end bay.
		var brace := CottageDressing._box(timbers, Vector3(side * 5.3, 3.36, 0.17), Vector3(0.14, 1.62, 0.05), timber)
		brace.rotation.z = side * 0.72
		for x in [-3.2, 3.2]:  # And a pair over each window.
			var cross := CottageDressing._box(timbers, Vector3(x + side * 0.7, 3.36, 0.17), Vector3(0.12, 1.5, 0.05), timber)
			cross.rotation.z = -side * 0.95
	MeshMerge.merge(timbers)
	CottageDressing.roof(cottage, Vector3(0.0, 4.15, -2.8), Vector2(12.4, 6.0), 2.3)
	CottageDressing.chimney(cottage, Vector3(3.6, 5.0, -3.4), 1.5)
	_sign = CottageDressing.sign_board(cottage, Vector3(0.0, 3.42, 0.34), name_label.text, SIGN_WIDTH)
	CottageDressing.sign_stars(_sign, GameState.stars, SIGN_WIDTH)
	_sign.rotation.x = -0.08
	for x in [-3.2, 3.2]:
		CottageDressing.awning(cottage, Vector3(x, 2.95, 0.2), 3.0, 0.85, 0.5)
		CottageDressing.flower_box(cottage, Vector3(x, 0.78, 0.2), 2.8)
	CottageDressing.awning(cottage, Vector3(0.0, 2.72, 0.2), 1.7, 0.6, 0.32)
	for x in [-1.05, 1.05]:
		CottageDressing.lantern(cottage, Vector3(x, 2.15, 0.2))
	for x in [-5.3, 5.35]:
		CottageDressing.flower_barrel(cottage, Vector3(x, 0.0, 0.75))
	CottageDressing.chalkboard(cottage, Vector3(1.75, 0.0, 1.25), -0.35)
	for spot in [[-5.95, 3.4, 3], [5.95, 3.0, 5], [-0.85, 2.4, 9]]:
		CottageDressing.ivy(cottage, Vector3(spot[0], 0.0, 0.2), spot[1], spot[2])
	_cherry_tree(cottage, Vector3(-7.4, 0.0, 1.4))


# A little cherry tree in blossom: a crooked trunk under clouds of pink.
func _cherry_tree(parent: Node3D, at: Vector3) -> void:
	var tree := Node3D.new()
	tree.name = "CherryTree"
	tree.position = at
	parent.add_child(tree)
	var bark := Color("6B4632")
	var trunk := CottageDressing._cyl(tree, Vector3(0.0, 1.1, 0.0), 0.14, 0.22, 2.2, bark)
	trunk.rotation.z = 0.08
	for branch in [[Vector3(0.45, 2.3, 0.0), -0.8], [Vector3(-0.4, 2.2, 0.1), 0.9]]:
		var arm := CottageDressing._cyl(tree, branch[0], 0.06, 0.1, 1.0, bark)
		arm.rotation.z = branch[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pinks := [Color("F4B6C8"), Color("F7C9D6"), Color("EE9FB7"), Color("FBDDE5")]
	for i in 16:
		var angle := i * TAU / 16.0
		var spot := Vector3(cos(angle) * rng.randf_range(0.4, 1.3), 2.9 + rng.randf_range(-0.4, 0.6), sin(angle) * rng.randf_range(0.3, 0.9))
		CottageDressing._ball(tree, spot, rng.randf_range(0.45, 0.7), pinks[i % pinks.size()], 0.8)
	for i in 10:  # Fallen petals round its foot.
		CottageDressing._box(tree, Vector3(rng.randf_range(-1.4, 1.4), 0.02, rng.randf_range(-0.8, 1.2)), Vector3(0.09, 0.01, 0.06), pinks[i % pinks.size()])
	MeshMerge.merge(tree)


# Tab, or (Y) on a gamepad: the other restaurants (save slots).
func _is_picker_press(event: InputEvent) -> bool:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_TAB:
		return true
	var pad := event as InputEventJoypadButton
	return pad != null and pad.pressed and pad.button_index == JOY_BUTTON_Y


func _is_start_press(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_accept") or not InputSetup.device_of_interact_press(event).is_empty():
		return true
	for player_index in InputSetup.MAX_PLAYERS:
		if event.is_action_pressed(InputSetup.action_name(player_index, "interact")):
			return true
	var mouse := event as InputEventMouseButton
	return mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT


func _process(delta: float) -> void:
	_time += delta
	camera.look_at(_camera_look)
	prompt_label.modulate.a = 0.6 + 0.4 * sin(_time * 3.0)
	clock_label.text = _clock_text()
	_update_walkers(delta)


# --- The opening ------------------------------------------------------------

func _play_opening() -> void:
	title_ui.visible = false
	var push := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	push.tween_property(camera, "position", CAMERA_CLOSE, 9.0)
	push.tween_property(self, "_camera_look", CAMERA_LOOK_CLOSE, 9.0)

	await _walk_to(DOOR_OUTSIDE)
	await _turn_to(PI)  # Face the door.
	await _unlock()
	await _swing_door(true)
	await _walk_to(DOOR_INSIDE)
	await _walk_to(BESIDE_DOOR)
	await _turn_to(0.0)
	await _swing_door(false)
	if not _after_hours():  # After hours the sign stays on closed.
		await _walk_to(AT_SIGN)
		await _turn_to(0.0)  # Face the window (and us).
		await _flip_sign()
	await _lights_on()
	Music.fade_out(LIGHTS_HOLD_SECONDS + WIPE_CLOSE_SECONDS)
	await get_tree().create_timer(LIGHTS_HOLD_SECONDS).timeout
	_leave()


func _leave() -> void:
	if _leaving or IrisTransition.is_busy():
		return
	_leaving = true
	Music.fade_out(WIPE_CLOSE_SECONDS)  # Sooner if the opening was skipped.
	IrisTransition.change_scene(get_tree(), MAIN_SCENE, WIPE_CLOSE_SECONDS)


func _walk_to(point: Vector3) -> void:
	var direction := point - chef.position
	if direction.length() < 0.01:
		return
	await _turn_to(atan2(direction.x, direction.z))
	var tween := create_tween()
	tween.tween_property(chef, "position", point, direction.length() / CHEF_SPEED)
	await tween.finished


# Turn to face an angle (0 = toward the street), the short way round.
func _turn_to(angle: float) -> void:
	var target := chef.rotation.y + wrapf(angle - chef.rotation.y, -PI, PI)
	var tween := create_tween()
	tween.tween_property(chef, "rotation:y", target, 0.2)
	await tween.finished


func _unlock() -> void:
	key.visible = true
	var tween := create_tween()
	tween.tween_interval(0.3)
	tween.tween_property(key, "rotation:z", PI / 2.0, 0.25)
	await tween.finished
	_pop_text("*click*", Vector3(0.5, 1.5, 0.4), Color(1, 0.95, 0.7))
	await get_tree().create_timer(0.35).timeout
	key.visible = false
	key.rotation.z = 0.0


# The door swings inward on its hinge.
func _swing_door(open: bool) -> void:
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(door_hinge, "rotation:y", deg_to_rad(95.0) if open else 0.0, 0.6 if open else 0.45)
	await tween.finished
	if not open:
		_pop_text("*thunk*", Vector3(0, 2.0, 0.5), Color(1, 0.95, 0.85))


func _flip_sign() -> void:
	var tween := create_tween()
	tween.tween_property(chef_model, "position:y", 0.18, 0.12)  # A little hop to reach it.
	tween.tween_property(sign_pivot, "rotation:y", PI, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(chef_model, "position:y", 0.0, 0.2)
	await tween.finished


# The pendant lamps come on one after another and the windows glow.
func _lights_on() -> void:
	var lights := $Inside/Lights.get_children()
	var tween := create_tween().set_parallel()
	for i in lights.size():
		tween.tween_property(lights[i], "light_energy", 1.8, 0.25).set_delay(i * 0.18)
	var pendant: StandardMaterial3D = $Inside/PendantMiddle.material_override
	tween.tween_property(pendant, "emission_energy_multiplier", 3.0, 0.3)
	var glass: StandardMaterial3D = $Restaurant/GlassLeft.material_override
	tween.tween_property(glass, "emission_energy_multiplier", _look["glow"], 0.6).set_delay(0.2)
	tween.tween_property(glass, "albedo_color:a", 0.22, 0.6).set_delay(0.2)
	await tween.finished


# A word that floats up and fades, like "*click*".
func _pop_text(text: String, at: Vector3, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 40
	label.pixel_size = 0.005
	label.modulate = color
	label.outline_size = 10
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = at
	add_child(label)
	var tween := create_tween().set_parallel()
	tween.tween_property(label, "position:y", at.y + 0.5, 0.9)
	tween.tween_property(label, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tween.chain().tween_callback(label.queue_free)


# --- Time of day -------------------------------------------------------------

func _apply_look(look_name: String) -> void:
	_look_name = look_name
	_look = LOOKS[look_name]
	var sky: ProceduralSkyMaterial = environment.sky.sky_material
	sky.sky_top_color = _look["sky_top"]
	sky.sky_horizon_color = _look["sky_horizon"]
	sky.ground_horizon_color = _look["sky_horizon"]
	sky.ground_bottom_color = _look["ground"]
	environment.ambient_light_color = _look["ambient"]
	environment.ambient_light_energy = _look["ambient_energy"]
	sun.light_color = _look["sun_color"]
	sun.light_energy = _look["sun_energy"]
	sun.rotation_degrees = Vector3(_look["sun_angles"][0], _look["sun_angles"][1], 0)
	# At night the "sun" is moonlight: no sun disc in the sky, the moon instead.
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY if _look["moon"] else DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	moon.visible = _look["moon"]

	for light in $Street/StreetLights.get_children():
		light.light_energy = _look["street_lights"]
	var bulb: StandardMaterial3D = $Street/LampBulbLeft.material_override
	bulb.emission_energy_multiplier = 3.0 if _look["street_lights"] > 0.0 else 0.0
	for window in $Neighbors/Windows.get_children():
		var material: StandardMaterial3D = window.material_override.duplicate()
		material.emission_energy_multiplier = randf_range(0.8, 1.6) if randf() < _look["window_chance"] else 0.0
		window.material_override = material
	if _started:  # The lights are already on: match the glow to the new time.
		var glass: StandardMaterial3D = $Restaurant/GlassLeft.material_override
		glass.emission_energy_multiplier = _look["glow"]


func _clock_text() -> String:
	var now := GameClock.now_local()
	var shown := "%s  %s" % [GameClock.describe_date(GameClock.calendar_date()), GameClock.describe_time(now)]
	if _look_name != look_for_hour(now["hour"]):
		shown += "  (previewing %s, F4)" % _look_name
	return shown


# --- Passers-by --------------------------------------------------------------

func _load_walker_models() -> void:
	for file in DirAccess.get_files_at(WALKER_DIR):
		var clean := file.trim_suffix(".import").trim_suffix(".remap")  # Exported games list the .import.
		if clean.get_extension() == "glb" and ResourceLoader.exists(WALKER_DIR + clean):
			var scene: PackedScene = load(WALKER_DIR + clean)
			if not _walker_models.has(scene):
				_walker_models.append(scene)


# One of the extras strolling along one of the lanes, starting at `x`, or at
# the edge they walk in from, its walk animation in step with its speed.
func _spawn_walker(x := INF) -> void:
	if _walker_models.is_empty():
		return
	var lane: Dictionary = WALKER_LANES.pick_random()
	if is_inf(x):
		x = -WALKER_EDGE * lane["direction"]
	var speed: float = lane["speed"]
	var walker := Node3D.new()
	walkers.add_child(walker)
	var model: Node3D = _walker_models.pick_random().instantiate()
	walker.add_child(model)
	model.scale = Vector3.ONE * randf_range(WALKER_HEIGHT[0], WALKER_HEIGHT[1]) / ModelFit._bounds(model, Transform3D.IDENTITY).size.y
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		var animations: AnimationPlayer = players[0]
		if animations.has_animation("walk"):
			animations.get_animation("walk").loop_mode = Animation.LOOP_LINEAR
			animations.play("walk")
			animations.speed_scale = speed / WALKER_STRIDE
			animations.seek(randf() * animations.current_animation_length)  # Not all in step.
	walker.position = Vector3(x, 0, lane["z"])
	walker.rotation.y = PI / 2.0 * lane["direction"]  # Nose along the way they're walking.
	walker.set_meta("velocity", lane["direction"] * speed)


func _update_walkers(delta: float) -> void:
	_next_walker -= delta
	if _next_walker <= 0.0:
		_spawn_walker()
		_next_walker = randf_range(_look["walker_gap"][0], _look["walker_gap"][1])
	for walker in walkers.get_children():
		var velocity: float = walker.get_meta("velocity")
		walker.position.x += velocity * delta
		if absf(walker.position.x) > WALKER_EDGE + 0.5:
			walker.queue_free()

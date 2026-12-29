# Cafe: the 24-Hour Café, a small cozy coffee shop across the street that's
# open all night (data/cafe.json; stage 5's "cafe", the user's vision
# 2026-12-16). Everything's built in code, like the regulars' houses: the
# little wooden café on its lot past the crossing (warm windows, the glowing
# sign, "Open Always" in the window), and its room inside, built far away at
# inside_at (go in at the door: the view fades, like a house visit).
#
# Inside: a counter along the back with the espresso machine and a glass
# pastry case, a little oven in the corner, a chalkboard of specials, the big
# glowing sign, an arched window with the moon, pendant lamps, armchairs and
# little round tables with candles, stools at the counter.
#
# While a chef's inside, the town's night owls drift in (regulars and
# townsfolk, never two of the same at once): one at a time to the counter,
# where a chef takes their order (a café drink, and sometimes a pastry or
# cookie). They go and sit, and nobody minds waiting. Drinks are made at the
# espresso machine in a close-up (CafePourAction, CafeSteamAction, latte art
# with SqueezeAction); pastries are baked a batch at a time at the oven (the
# cookie close-up) and go in the case, and an order with one takes one out.
# Hand them over and they pay (a tip for a perfect one), a regular's
# friendship grows, and they settle in: reading, on a laptop, studying, or
# just chilling, for a few minutes, then wave and go home. Some come only to
# see you and order nothing: they sit at the counter for a chat. Chat with
# anyone seated (data lines, placeholders for the user to write).
#
# The case's stock and whether the town's been told it's open are saved
# (GameState.cafe). Debug: open it now, a customer now, fill the case, go there.
class_name Cafe
extends Node3D

const FADE_NAME := "CafeFade"
const WOOD := Color(0.5, 0.32, 0.2)
const DARK_WOOD := Color(0.3, 0.18, 0.11)
const WARM := Color(1.0, 0.78, 0.45)
const COUNTER_Z := -2.75          # The counter's middle, along the back wall (room coordinates).
const COUNTER_TOP := 1.0
const MACHINE_X := -0.2
const CASE_X := 1.7
const ORDER_SPOT := Vector2(0.6, -1.65)
const OVEN_SPOT := Vector2(3.75, -2.9)

static var _data := {}

var view_manager: ViewManager
var _at := Vector3.ZERO
var _size := Vector2(8.0, 6.0)
var _room: Node3D
var _room_size := Vector2(9.0, 7.0)
var _window_lit: StandardMaterial3D
var _window_dark: StandardMaterial3D
var _windows: Array[MeshInstance3D] = []
var _sign: Label3D
var _porch_light: OmniLight3D
var _door := Interactable.new()
var _exit := Interactable.new()
var _machine := Interactable.new()
var _oven := Interactable.new()
var _case := Interactable.new()
var _case_label: Label3D
var _case_shelf: Node3D
var _guests: Array[Dictionary] = []  # { id, name, regular, figure, talk, bubble, prop, state, needs, seat, activity, path, stay, chatted, visit_only }
var _arrive_in := 0.0
var _busy := {}                       # "machine" / "oven" -> the chef at it.
var _moving := false
var _lit := false
var _check := 0.0
var _zoom := CameraZoomSettings.new()
var _closeup_zoom := CameraZoomSettings.new()
var autoplay := false                 # Close-ups play themselves (tests).
var reel_quiet := false               # A reel says who comes in (reel_guest): nobody else drifts in.


# --- Data -----------------------------------------------------------------------------

static func data() -> Dictionary:
	if _data.is_empty():
		var file := FileAccess.open("res://data/cafe.json", FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			_data = parsed if parsed is Dictionary else {}
	return _data


static func settings() -> Dictionary:
	return data().get("settings", {})


static func text(key: String, extra := {}) -> String:
	return String(data().get("text", {}).get(key, key)).format(extra)


# Open for the night: stage 5 (its "cafe") is built (and, if data says so,
# the apprentice's party is done), or the debug panel opened it.
static func is_open() -> bool:
	if bool(GameState.cafe.get("forced", false)):
		return true
	if not Stages.has("cafe"):
		return false
	return String(data().get("opens", "stage")) != "party" or Apprentice.party_done()


# Where the chefs can walk to get there: the crossing and the lot (x, z). The
# grounds' fence and the woods keep to these (RestaurantGrounds, WoodForest).
static func walk_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for r: Array in settings().get("walk", []):
		rects.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
	return rects


static func make() -> Cafe:
	var cafe := Cafe.new()
	cafe.name = "Cafe"
	return cafe


static func find(tree: SceneTree) -> Cafe:
	var found := tree.root.find_children("Cafe", "Cafe", true, false)
	return found[0] if not found.is_empty() else null


static func drink(id: String) -> Dictionary:
	for entry: Dictionary in data().get("drinks", []):
		if entry.get("id", "") == id:
			return entry
	return {}


static func pastry(id: String) -> Dictionary:
	for entry: Dictionary in data().get("pastries", []):
		if entry.get("id", "") == id:
			return entry
	return {}


static func in_case(id: String) -> int:
	return int(GameState.cafe.get("case", {}).get(id, 0))


static func case_total() -> int:
	var total := 0
	for id in GameState.cafe.get("case", {}):
		total += int(GameState.cafe["case"][id])
	return total


static func _add_to_case(id: String, count: int) -> void:
	var case: Dictionary = GameState.cafe.get("case", {})
	case[id] = clampi(int(case.get(id, 0)) + count, 0, 99)
	GameState.cafe["case"] = case


# --- Setting up -----------------------------------------------------------------------

func _ready() -> void:
	var managers := get_tree().root.find_children("*", "ViewManager", true, false)
	view_manager = managers.front() if not managers.is_empty() else null
	var s := settings()
	var spot: Array = s.get("at", [29.0, 22.5])
	_at = Vector3(float(spot[0]), 0.0, float(spot[1]))
	var size: Array = s.get("size", [8.0, 6.0])
	_size = Vector2(float(size[0]), float(size[1]))
	var room: Array = s.get("room", [9.0, 7.0])
	_room_size = Vector2(float(room[0]), float(room[1]))
	_zoom.distance = 3.0
	_zoom.pitch_degrees = 22.0
	_zoom.duration = 0.5
	_zoom.yaw_degrees = CameraRig.VIEW_YAW
	_closeup_zoom.distance = 0.85
	_closeup_zoom.pitch_degrees = 60.0
	_closeup_zoom.duration = 0.5
	_closeup_zoom.yaw_degrees = 90.0  # From in front of the counter (the room's turned a quarter: see _build_room).
	_build_outside()
	_build_room()
	_arrive_in = float(s.get("first_arrival_seconds", 6))
	_refresh()


func _process(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = 0.5
		_refresh()
	if not is_open() or not DayCycle.doors_open():
		if not _guests.is_empty():
			for guest in _guests.duplicate():
				_remove(guest)
		return
	if _anyone_inside() and not reel_quiet:
		_arrive_in -= delta
		if _arrive_in <= 0.0:
			var gap: Array = settings().get("arrive_seconds", [25, 45])
			_arrive_in = randf_range(float(gap[0]), float(gap[1]))
			spawn_guest()
	for guest in _guests.duplicate():
		_update_guest(guest, delta)


# Lit and open, or dark with the door shut; and once, the news it's open.
func _refresh() -> void:
	var open := is_open()
	if open != _lit:
		_lit = open
		for window in _windows:
			window.material_override = _window_lit if open else _window_dark
		_sign.modulate = Color(1.0, 0.86, 0.55) if open else Color(0.45, 0.38, 0.3)
		_porch_light.visible = open
	if open and DayCycle.doors_open() and not bool(GameState.cafe.get("told_open", false)):
		GameState.cafe["told_open"] = true
		GameEvents.announce(text("opened"))
	_case_label.text = _case_words()


func _case_words() -> String:
	var parts: Array[String] = []
	for entry: Dictionary in data().get("pastries", []):
		parts.append("%s: %d" % [entry.get("name", ""), in_case(String(entry.get("id", "")))])
	return "\n".join(parts)


# --- Outside --------------------------------------------------------------------------

func _build_outside() -> void:
	var outside := Node3D.new()
	outside.name = "Outside"
	add_child(outside)
	outside.position = _at
	var half := _size / 2.0
	var height := 3.0
	var body := StaticBody3D.new()
	outside.add_child(body)
	_collider(body, Vector3(0.0, height / 2.0, 0.0), Vector3(_size.x, height, _size.y))
	_box(outside, Vector3(0.0, height / 2.0, 0.0), Vector3(_size.x, height, _size.y), WOOD)
	_box(outside, Vector3(0.0, 0.25, 0.0), Vector3(_size.x + 0.1, 0.5, _size.y + 0.1), Color(0.55, 0.52, 0.48))  # Stone footing.
	for side in [-1.0, 1.0]:  # The roof: two slopes along x, deep red.
		var slope := _box(outside, Vector3(0.0, height + 0.75, side * half.y * 0.5), Vector3(_size.x + 0.6, 0.16, half.y * 1.25), Color(0.5, 0.2, 0.16))
		slope.rotation.x = side * deg_to_rad(28.0)
	_box(outside, Vector3(0.0, height + 0.6, 0.0), Vector3(_size.x, 1.2, _size.y * 0.55), WOOD.darkened(0.1))  # The gable's fill.
	_box(outside, Vector3(1.8, height + 1.6, 1.0), Vector3(0.5, 1.2, 0.5), Color(0.55, 0.5, 0.46))  # Chimney.

	_window_lit = StandardMaterial3D.new()
	_window_lit.albedo_color = WARM
	_window_lit.emission_enabled = true
	_window_lit.emission = WARM
	_window_lit.emission_energy_multiplier = 1.6
	_window_dark = StandardMaterial3D.new()
	_window_dark.albedo_color = Color(0.12, 0.13, 0.17)
	var front := -half.y - 0.03
	for x in [-2.3, 2.3]:  # Big windows either side of the door, with a striped awning.
		_window(outside, Vector3(x, 1.45, front), Vector2(2.2, 1.5), true)
		var awning := _box(outside, Vector3(x, 2.45, front - 0.35), Vector3(2.5, 0.08, 0.8), Color(0.33, 0.5, 0.38))
		awning.rotation.x = deg_to_rad(-18.0)
	for z in [-1.4, 1.4]:  # And on the side the camera's on (+x).
		_window(outside, Vector3(half.x + 0.03, 1.45, z), Vector2(1.8, 1.3), false)
	_box(outside, Vector3(0.0, 1.05, front - 0.02), Vector3(1.2, 2.1, 0.06), DARK_WOOD)  # The door...
	_window(outside, Vector3(0.0, 1.45, front - 0.06), Vector2(0.6, 0.7), true)  # ...its little window.
	var board := _box(outside, Vector3(0.0, 2.65, front - 0.08), Vector3(3.8, 0.75, 0.1), DARK_WOOD)
	board.name = "SignBoard"
	_sign = _label(outside, text("sign"), Vector3(0.0, 2.65, front - 0.15), 0.011, true)
	_sign.outline_size = 10
	var open_sign := _label(outside, text("open_sign"), Vector3(half.x + 0.08, 1.2, 1.4), 0.006, false)
	open_sign.rotation.y = PI * 0.5
	open_sign.modulate = Color(1.0, 0.95, 0.85)
	_porch_light = OmniLight3D.new()
	_porch_light.light_color = WARM
	_porch_light.light_energy = 1.4
	_porch_light.omni_range = 6.0
	_porch_light.position = Vector3(0.0, 2.3, front - 0.8)
	outside.add_child(_porch_light)
	# A path from the street to the door.
	var path_length := _at.z - half.y - 10.6
	_box(self, Vector3(_at.x, 0.012, 10.6 + path_length / 2.0), Vector3(1.6, 0.02, path_length), Color(0.62, 0.52, 0.4))
	for x in [-3.5, 3.5]:  # Lanterns on posts either side of the door.
		_box(outside, Vector3(x, 0.8, front - 0.8), Vector3(0.1, 1.6, 0.1), DARK_WOOD)
		var lamp := _box(outside, Vector3(x, 1.7, front - 0.8), Vector3(0.22, 0.28, 0.22), WARM)
		lamp.material_override = _window_lit

	_door.position = Vector3(_at.x, 0.0, _at.z - half.y - 0.7)
	_door.radius = 1.3
	_door.priority = 2
	_door.prompt_for_player = func(_index: int) -> String: return text("door_in") if DayCycle.doors_open() else ""
	_door.interacted.connect(_on_door)
	add_child(_door)


func _window(parent: Node3D, at: Vector3, size: Vector2, facing_street: bool) -> void:
	var frame := _box(parent, at, Vector3(size.x + 0.16, size.y + 0.16, 0.05) if facing_street else Vector3(0.05, size.y + 0.16, size.x + 0.16), DARK_WOOD)
	frame.name = "WindowFrame"
	var glass := _box(parent, at + (Vector3(0.0, 0.0, -0.02) if facing_street else Vector3(0.02, 0.0, 0.0)), Vector3(size.x, size.y, 0.03) if facing_street else Vector3(0.03, size.y, size.x), WARM)
	_windows.append(glass)
	var bar := _box(parent, at + (Vector3(0.0, 0.0, -0.04) if facing_street else Vector3(0.04, 0.0, 0.0)), Vector3(0.05, size.y, 0.02) if facing_street else Vector3(0.02, size.y, 0.05), DARK_WOOD)
	bar.name = "WindowBar"


# --- Inside ---------------------------------------------------------------------------

func _build_room() -> void:
	_room = Node3D.new()
	_room.name = "CafeRoom"
	_room.top_level = true
	add_child(_room)
	var inside: Array = settings().get("inside_at", [360.0, 0.0])
	_room.global_position = Vector3(float(inside[0]), 0.0, float(inside[1]))
	_room.rotation.y = PI * 0.5  # Built with the counter at -z; turned so it's the far wall from the camera (it looks from +x), the door at the camera's side.
	var half := _room_size / 2.0
	var height := 2.9
	var low := 0.5
	var walls := Color(0.86, 0.7, 0.52)
	var body := StaticBody3D.new()
	_room.add_child(body)
	_collider(body, Vector3(0.0, -0.1, 0.0), Vector3(_room_size.x + 4.0, 0.2, _room_size.y + 4.0))
	_collider(body, Vector3(0.0, 1.5, -half.y - 0.1), Vector3(_room_size.x, 3.0, 0.2))
	_collider(body, Vector3(0.0, 1.5, half.y + 0.1), Vector3(_room_size.x, 3.0, 0.2))
	for side in [-1.0, 1.0]:
		_collider(body, Vector3(side * (half.x + 0.1), 1.5, 0.0), Vector3(0.2, 3.0, _room_size.y))
	_collider(body, Vector3(0.3, 0.5, COUNTER_Z), Vector3(5.0, 1.0, 0.8))
	_collider(body, Vector3(OVEN_SPOT.x, 0.5, OVEN_SPOT.y), Vector3(0.9, 1.0, 0.8))

	_box(_room, Vector3(0.0, -0.08, 0.0), Vector3(40.0, 0.1, 40.0), Color(0.08, 0.09, 0.14))  # Night all round.
	_box(_room, Vector3(0.0, -0.05, 0.0), Vector3(_room_size.x, 0.1, _room_size.y), Color(0.52, 0.34, 0.2))
	for i in int(_room_size.x / 0.45):  # Floorboards.
		_box(_room, Vector3(-half.x + 0.45 * i, 0.002, 0.0), Vector3(0.015, 0.004, _room_size.y), Color(0.4, 0.25, 0.15))
	_box(_room, Vector3(0.0, height / 2.0, -half.y - 0.075), Vector3(_room_size.x + 0.3, height, 0.15), walls)
	_box(_room, Vector3(0.0, 0.5, -half.y + 0.01), Vector3(_room_size.x, 1.0, 0.04), WOOD)  # Wainscot.
	_box(_room, Vector3(-half.x - 0.075, height / 2.0, 0.0), Vector3(0.15, height, _room_size.y), walls.darkened(0.08))
	_box(_room, Vector3(-half.x + 0.01, 0.5, 0.0), Vector3(0.04, 1.0, _room_size.y), WOOD)
	_box(_room, Vector3(half.x + 0.075, low / 2.0, 0.0), Vector3(0.15, low, _room_size.y), WOOD)  # The camera's side: low.
	for side in [-1.0, 1.0]:
		var piece := (_room_size.x - 1.3) / 2.0
		_box(_room, Vector3(side * (0.65 + piece / 2.0), low / 2.0, half.y + 0.075), Vector3(piece + 0.15, low, 0.15), WOOD)
	for x in [-half.x + 0.1, half.x - 0.1]:  # Beams.
		_box(_room, Vector3(x, height / 2.0, -half.y + 0.1), Vector3(0.2, height, 0.2), DARK_WOOD)
	_box(_room, Vector3(0.0, height - 0.1, -half.y + 0.1), Vector3(_room_size.x, 0.2, 0.2), DARK_WOOD)

	var fill := OmniLight3D.new()  # The room's glow, low and warm.
	fill.light_color = Color(1.0, 0.8, 0.55)
	fill.light_energy = 1.1
	fill.omni_range = 9.0
	fill.position = Vector3(0.0, 2.4, 0.5)
	_room.add_child(fill)

	_build_counter()
	_build_back_wall(half, height)
	_build_window_wall(half)
	_build_seats()
	for spot in [Vector3(-1.5, 0.0, 1.0), Vector3(1.6, 0.0, 1.0), Vector3(0.3, 0.0, -2.0)]:
		_pendant(spot, height)
	WoodPiece.place("home_rug_round", _room, Vector3(-3.0, 0.0, 0.2), Vector3(2.4, 0.0, 0.0))
	WoodPiece.place("home_plant_pot", _room, Vector3(-4.0, 0.0, -3.0), Vector3(0.6, 0.0, 0.0))
	WoodPiece.place("home_plant_pot", _room, Vector3(4.0, 0.0, 3.0), Vector3(0.6, 0.0, 0.0))
	WoodPiece.place("home_floor_lamp", _room, Vector3(-4.0, 0.0, -2.3), Vector3(0.5, 0.0, 0.0))
	for x in [-4.0, -1.15, 2.75, 4.05]:  # Plants trailing off the top of the back wall (clear of the sign and the board).
		var vine := _box(_room, Vector3(x, height - 0.4, -half.y + 0.2), Vector3(0.42, 0.55, 0.15), Color(0.3, 0.5, 0.25))
		vine.name = "Vine"

	_exit.position = Vector3(0.0, 0.0, half.y - 0.2)
	_exit.radius = 0.8
	_exit.prompt_for_player = func(_index: int) -> String: return text("door_out")
	_exit.interacted.connect(_on_exit)
	_room.add_child(_exit)


func _build_counter() -> void:
	_box(_room, Vector3(0.3, COUNTER_TOP / 2.0, COUNTER_Z), Vector3(5.0, COUNTER_TOP, 0.8), WOOD)
	_box(_room, Vector3(0.3, COUNTER_TOP + 0.03, COUNTER_Z), Vector3(5.1, 0.06, 0.9), Color(0.68, 0.5, 0.34))
	# The espresso machine: copper, with a steel top and cups warming on it.
	var machine := Node3D.new()
	machine.name = "EspressoMachine"
	_room.add_child(machine)
	machine.position = Vector3(MACHINE_X, COUNTER_TOP + 0.06, COUNTER_Z - 0.12)
	_box(machine, Vector3(0.0, 0.25, 0.0), Vector3(0.75, 0.5, 0.45), Color(0.72, 0.4, 0.22), true)
	_box(machine, Vector3(0.0, 0.52, 0.0), Vector3(0.78, 0.05, 0.48), Color(0.8, 0.82, 0.85), true)
	for x in [-0.2, 0.2]:
		_box(machine, Vector3(x, 0.2, 0.26), Vector3(0.12, 0.06, 0.12), Color(0.8, 0.82, 0.85), true)
		_cylinder(machine, Vector3(x, 0.6, 0.0), 0.04, 0.035, 0.07, Color(0.97, 0.95, 0.9))
	_machine.position = Vector3(MACHINE_X, 0.0, COUNTER_Z + 0.85)
	_machine.radius = 0.85
	_machine.priority = 1
	_machine.prompt_for_player = _machine_prompt
	_machine.interacted.connect(_on_machine)
	_room.add_child(_machine)
	# The pastry case: glass, two shelves, what's baked on show.
	var case := Node3D.new()
	case.name = "PastryCase"
	_room.add_child(case)
	case.position = Vector3(CASE_X, COUNTER_TOP + 0.06, COUNTER_Z)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.85, 0.95, 1.0, 0.25)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	var shell := _box(case, Vector3(0.0, 0.25, 0.0), Vector3(1.1, 0.5, 0.55), Color.WHITE)
	shell.material_override = glass
	_box(case, Vector3(0.0, 0.02, 0.0), Vector3(1.1, 0.04, 0.55), DARK_WOOD)
	_box(case, Vector3(0.0, 0.26, 0.0), Vector3(1.04, 0.015, 0.5), Color(0.9, 0.9, 0.92))
	var bulb := OmniLight3D.new()
	bulb.light_color = WARM
	bulb.light_energy = 0.5
	bulb.omni_range = 1.0
	bulb.position = Vector3(0.0, 0.45, 0.0)
	case.add_child(bulb)
	_case_shelf = Node3D.new()
	case.add_child(_case_shelf)
	_case_label = _label(case, "", Vector3(0.0, 0.13, 0.29), 0.0018, false)
	_case_label.modulate = Color(1.0, 0.95, 0.85)
	_case.position = Vector3(CASE_X, 0.0, COUNTER_Z + 0.85)
	_case.radius = 0.85
	_case.priority = 1
	_case.prompt_for_player = _case_prompt
	_case.interacted.connect(_on_case)
	_room.add_child(_case)
	_show_case()
	# The little oven in the corner.
	var oven := ModelFit.place("res://design/restaurant/oven.glb", _room, Vector3(OVEN_SPOT.x, 0.0, OVEN_SPOT.y), Vector3(0.85, 0.0, 0.0))
	if oven == null:
		_box(_room, Vector3(OVEN_SPOT.x, 0.45, OVEN_SPOT.y), Vector3(0.85, 0.9, 0.75), Color(0.25, 0.25, 0.27))
	_oven.position = Vector3(OVEN_SPOT.x - 0.2, 0.0, OVEN_SPOT.y + 0.85)
	_oven.radius = 0.8
	_oven.priority = 1
	_oven.prompt_for_player = _oven_prompt
	_oven.interacted.connect(_on_oven)
	_room.add_child(_oven)


# The case's shelves: a little round or triangle of each kind baked.
func _show_case() -> void:
	if _case_shelf == null:
		return
	for child in _case_shelf.get_children():
		child.queue_free()
	var pastries: Array = data().get("pastries", [])
	for row in pastries.size():
		var entry: Dictionary = pastries[row]
		var count := mini(in_case(String(entry.get("id", ""))), 8)
		var color := Color(String(entry.get("color", "#e3b877")))
		for i in count:
			var y := 0.06 if row == 0 else 0.3
			_cylinder(_case_shelf, Vector3(-0.42 + i * 0.12, y, 0.0), 0.045, 0.048, 0.03, color)


func _build_back_wall(half: Vector2, height: float) -> void:
	var wall_z := -half.y + 0.02
	# The big sign, glowing.
	_box(_room, Vector3(0.9, 2.35, wall_z + 0.03), Vector3(2.8, 0.7, 0.06), DARK_WOOD)
	var big := _label(_room, text("sign"), Vector3(0.9, 2.35, wall_z + 0.08), 0.0075, false)
	big.modulate = Color(1.0, 0.86, 0.55)
	big.outline_size = 8
	var glow := OmniLight3D.new()
	glow.light_color = WARM
	glow.light_energy = 0.6
	glow.omni_range = 2.5
	glow.position = Vector3(0.9, 2.35, wall_z + 0.5)
	_room.add_child(glow)
	# The chalkboard of specials.
	_box(_room, Vector3(-2.6, 1.85, wall_z + 0.03), Vector3(1.6, 1.1, 0.05), DARK_WOOD)
	_box(_room, Vector3(-2.6, 1.85, wall_z + 0.06), Vector3(1.45, 0.95, 0.02), Color(0.13, 0.15, 0.13))
	var lines: Array[String] = [text("specials_title")]
	for entry: Dictionary in data().get("drinks", []):
		lines.append("* " + String(entry.get("name", "")))
	var chalk := _label(_room, "\n".join(lines), Vector3(-2.6, 1.85, wall_z + 0.08), 0.0028, false)
	chalk.font_size = 40
	chalk.modulate = Color(0.96, 0.94, 0.88)
	chalk.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	chalk.width = 500.0
	chalk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Shelves of mugs and jars.
	for y in [1.45, 1.95]:
		_box(_room, Vector3(3.1, y, wall_z + 0.15), Vector3(1.6, 0.05, 0.3), WOOD)
		for i in 5:
			var cream := Color(0.95, 0.93, 0.88) if i % 2 == 0 else Color(0.75, 0.55, 0.4)
			_cylinder(_room, Vector3(2.5 + i * 0.3, y + 0.08, wall_z + 0.15), 0.06, 0.055, 0.12, cream)


# The arched window with the moon in it, and "Open Always" by it.
func _build_window_wall(half: Vector2) -> void:
	var x := -half.x + 0.03
	_box(_room, Vector3(x + 0.01, 1.55, -0.2), Vector3(0.06, 1.8, 2.6), DARK_WOOD)
	_box(_room, Vector3(x + 0.04, 1.55, -0.2), Vector3(0.02, 1.62, 2.42), Color(0.1, 0.13, 0.3))
	var arch := _cylinder(_room, Vector3(x + 0.03, 2.45, -0.2), 1.21, 1.21, 0.03, Color(0.1, 0.13, 0.3))
	arch.rotation.z = PI * 0.5
	arch.scale = Vector3(1.0, 1.0, 0.5)
	var moon := _cylinder(_room, Vector3(x + 0.07, 2.2, -0.7), 0.24, 0.24, 0.01, Color(1.0, 0.92, 0.62))
	moon.rotation.z = PI * 0.5
	var bite := _cylinder(_room, Vector3(x + 0.08, 2.26, -0.6), 0.21, 0.21, 0.01, Color(0.1, 0.13, 0.3))
	bite.rotation.z = PI * 0.5
	(moon.mesh.material as StandardMaterial3D).emission_enabled = true
	(moon.mesh.material as StandardMaterial3D).emission = Color(1.0, 0.9, 0.6)
	var stars := RandomNumberGenerator.new()
	stars.seed = 24
	for i in 14:
		var star := _box(_room, Vector3(x + 0.06, stars.randf_range(0.9, 2.3), stars.randf_range(-1.3, 0.9)), Vector3(0.01, 0.035, 0.035), Color(1.0, 0.97, 0.85))
		(star.mesh.material as StandardMaterial3D).emission_enabled = true
		(star.mesh.material as StandardMaterial3D).emission = Color(1.0, 0.95, 0.8)
	for z in [-1.0, 0.6]:
		_box(_room, Vector3(x + 0.06, 1.55, z), Vector3(0.03, 1.62, 0.05), DARK_WOOD)
	_box(_room, Vector3(x + 0.06, 1.3, -0.2), Vector3(0.03, 0.05, 2.42), DARK_WOOD)
	_box(_room, Vector3(x + 0.04, 1.6, 2.0), Vector3(0.04, 0.5, 0.8), DARK_WOOD)
	var sign := _label(_room, text("open_sign"), Vector3(x + 0.08, 1.6, 2.0), 0.0045, false)
	sign.rotation.y = PI * 0.5
	sign.modulate = Color(1.0, 0.95, 0.85)


func _build_seats() -> void:
	for seat: Dictionary in data().get("seats", []):
		var at := _point(seat.get("at", [0.0, 0.0]))
		var kind := String(seat.get("kind", "table"))
		var face := _seat_facing(seat)
		match kind:
			"armchair":
				var chair := WoodPiece.place("home_armchair_velvet", _room, at, Vector3(0.95, 0.0, 0.0))
				if chair != null:
					chair.rotation.y = face
			"counter":
				_cylinder(_room, at + Vector3(0.0, 0.33, 0.0), 0.03, 0.04, 0.66, DARK_WOOD)
				_cylinder(_room, at + Vector3(0.0, 0.68, 0.0), 0.2, 0.18, 0.07, Color(0.55, 0.25, 0.2))
			_:
				var chair := WoodPiece.place("home_wood_chair", _room, at, Vector3(0.5, 0.0, 0.0))
				if chair != null:
					chair.rotation.y = face
		if seat.has("table"):
			var table := _point(seat["table"])
			_cylinder(_room, table + Vector3(0.0, 0.32, 0.0), 0.05, 0.12, 0.64, DARK_WOOD)
			_cylinder(_room, table + Vector3(0.0, 0.66, 0.0), 0.36, 0.36, 0.04, WOOD)
			_cylinder(_room, table + Vector3(0.12, 0.73, 0.0), 0.025, 0.025, 0.09, Color(0.98, 0.95, 0.85))
			var flame := OmniLight3D.new()
			flame.light_color = Color(1.0, 0.7, 0.35)
			flame.light_energy = 0.35
			flame.omni_range = 1.2
			flame.position = table + Vector3(0.12, 0.85, 0.0)
			_room.add_child(flame)


func _seat_facing(seat: Dictionary) -> float:
	var at := _point(seat.get("at", [0.0, 0.0]))
	var toward := Vector3(at.x, 0.0, at.z - 1.0)  # A stool faces the counter.
	if seat.has("table"):
		toward = _point(seat["table"])
		if String(seat.get("kind", "")) == "armchair":  # An armchair faces into the room, its table beside it.
			toward = Vector3(0.0, 0.0, at.z)
	var way := toward - at
	return atan2(way.x, way.z)


func _pendant(at: Vector3, height: float) -> void:  # Just the glow: a shade hanging in the top-down view only gets in the way.
	var light := OmniLight3D.new()
	light.light_color = WARM
	light.light_energy = 0.9
	light.omni_range = 3.6
	light.position = Vector3(at.x, height - 1.0, at.z)
	_room.add_child(light)


# --- Going in and out -----------------------------------------------------------------

func _on_door(player_index: int) -> void:
	if _moving or not DayCycle.doors_open():
		return
	if not is_open():
		FloatText.pop(self, _door.global_position + Vector3(0.0, 2.0, 0.0), text("soon"), Color(1.0, 0.95, 0.85), 34)
		return
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return
	_moving = true
	player.movement_locked = true
	await _fade([player_index], true)
	_place(player, _room.to_global(Vector3(0.0, 0.0, _room_size.y / 2.0 - 1.2)), PI + _room.rotation.y)
	await _snap_cameras([player_index])
	await _fade([player_index], false)
	player.movement_locked = false
	_moving = false


func _on_exit(player_index: int) -> void:
	if _moving:
		return
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return
	_moving = true
	player.movement_locked = true
	await _fade([player_index], true)
	_place(player, _door.global_position + Vector3(0.0, 0.0, -0.6), PI)
	await _snap_cameras([player_index])
	await _fade([player_index], false)
	player.movement_locked = false
	_moving = false


func is_inside(player: Player) -> bool:
	var local := _room.to_local(player.global_position)
	return absf(local.x) < _room_size.x / 2.0 + 1.0 and absf(local.z) < _room_size.y / 2.0 + 1.0


# The way out, for a chef who's in here (the Guide's arrow), else null.
func way_out(from: Vector3) -> Interactable:
	return _exit if from.distance_to(_room.global_position) < 15.0 else null


func _anyone_inside() -> bool:
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		if is_inside(node as Player):
			return true
	return false


# Straight in, for a test or the debug panel.
func debug_go_inside(player_index := 0) -> void:
	var player := Player.find(get_tree(), player_index)
	if player != null:
		_place(player, _room.to_global(Vector3(0.0, 0.0, _room_size.y / 2.0 - 1.2)), PI + _room.rotation.y)
		await _snap_cameras([player_index])


func _fade(indices: Array, to_black: bool) -> void:
	var seconds := 0.35
	for index in indices:
		var view := view_manager.view_for(index) if view_manager != null else null
		if view == null:
			continue
		var cover: ColorRect = view.get_node_or_null(FADE_NAME)
		if cover == null:
			cover = ColorRect.new()
			cover.name = FADE_NAME
			cover.color = Color(0.0, 0.0, 0.0, 0.0)
			cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cover.set_anchors_preset(Control.PRESET_FULL_RECT)
			view.add_child(cover)
		cover.create_tween().tween_property(cover, "color:a", 1.0 if to_black else 0.0, seconds)
	await get_tree().create_timer(seconds + 0.05).timeout
	if not to_black:
		for index in indices:
			var view := view_manager.view_for(index) if view_manager != null else null
			var cover: Node = view.get_node_or_null(FADE_NAME) if view != null else null
			if cover != null:
				cover.queue_free()


func _snap_cameras(indices: Array) -> void:
	for _pass in 3:
		for index in indices:
			var rig := view_manager.rig_for(index) if view_manager != null else null
			if rig != null:
				rig.snap()
		await get_tree().process_frame


func _place(player: Player, at: Vector3, facing: float) -> void:
	player.global_position = at + Vector3(0.0, 0.05, 0.0)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.visual.rotation.y = facing


# --- Guests ---------------------------------------------------------------------------

# Someone comes in, if there's a seat for them and someone new to come.
func spawn_guest(person := "") -> Dictionary:
	var s := settings()
	if _guests.size() >= int(s.get("most_inside", 6)):
		return {}
	var activities: Array = data().get("activities", [])
	var visit_only := randf() < float(s.get("visit_only_chance", 0.15))
	var pool := activities.filter(func(a): return bool(a.get("visit_only", false)) == visit_only)
	if pool.is_empty():
		return {}
	var activity: Dictionary = pool.pick_random()
	var seat := _free_seat(String(activity.get("seat", "any")))
	if seat < 0:
		return {}
	if person.is_empty():
		person = _pick_person(visit_only or randf() < float(s.get("regular_chance", 0.5)))
	if person.is_empty():
		return {}
	var regular := GameData.characters.has(person)
	var guest := {
		"id": person,
		"name": _name_of(person),
		"regular": regular,
		"activity": activity,
		"seat": seat,
		"visit_only": visit_only,
		"needs": [],
		"stay": randf_range(float(s.get("stay_seconds", [90, 200])[0]), float(s.get("stay_seconds", [90, 200])[1])),
		"chatted": false,
		"qualities": [],
		"earned": 0,
		"drink_name": "",
		"state": "in",
		"path": [],
	}
	if not visit_only:
		var drinks: Array = data().get("drinks", [])
		var wanted: Dictionary = drinks.pick_random()
		guest["needs"].append({ "kind": "drink", "id": wanted.get("id", ""), "claimed": false })
		guest["drink_name"] = String(wanted.get("name", ""))
		var pastries: Array = data().get("pastries", [])
		if not pastries.is_empty() and randf() < float(s.get("pastry_chance", 0.55)):
			guest["needs"].append({ "kind": "pastry", "id": pastries.pick_random().get("id", ""), "claimed": false })
	var figure := PartyPhotos.figure_for(person)
	_room.add_child(figure)
	figure.position = Vector3(0.0, 0.0, _room_size.y / 2.0 - 0.4)
	figure.rotation.y = PI
	guest["figure"] = figure
	var bubble := Label3D.new()
	bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble.pixel_size = 0.0035
	bubble.font_size = 40
	bubble.outline_size = 10
	bubble.modulate = Color(1.0, 0.97, 0.9)
	bubble.outline_modulate = Color(0.2, 0.12, 0.08)
	bubble.position = Vector3(0.0, 1.75, 0.0)
	bubble.visible = false
	bubble.no_depth_test = true
	figure.add_child(bubble)
	guest["bubble"] = bubble
	var talk := Interactable.new()
	talk.radius = 1.3
	talk.priority = 3
	talk.prompt_for_player = _guest_prompt.bind(guest)
	talk.interacted.connect(_on_guest.bind(guest))
	figure.add_child(talk)
	guest["talk"] = talk
	_guests.append(guest)
	if visit_only:
		_walk_to_seat(guest)
	else:
		_walk_to_counter(guest)
	return guest


func _pick_person(regular: bool) -> String:
	var here := _guests.map(func(g): return g["id"])
	var choices: Array[String] = []
	if regular:
		for id in GameState.regulars:
			var record: Dictionary = GameState.regulars[id]
			if GameData.characters.has(id) and int(record.get("times_visited", 0)) > 0 and not Redemption.is_gone(record) and not id in here and not _elsewhere(id):
				choices.append(id)
	if choices.is_empty():
		for person: Dictionary in GameData.townsfolk:
			var id := String(person.get("id", ""))
			if not id.is_empty() and not id in here:
				choices.append(id)
	return choices.pick_random() if not choices.is_empty() else ""


# Whether a regular's somewhere else tonight: up on the roof, out on an outing
# (Zakk at the pond) or in the cooking class.
func _elsewhere(regular_id: String) -> bool:
	if not Outings.out_now(regular_id).is_empty():
		return true
	if Rooftop.current != null and is_instance_valid(Rooftop.current) and (Rooftop.current.party or regular_id in Rooftop.current.friends):
		return true  # (The surprise party: they're all up there.)
	return CookingClass.is_class_day() and not CookingClass.done_today() and regular_id in CookingClass.pick_students()


func _name_of(person: String) -> String:
	if GameData.characters.has(person):
		return String(GameData.characters[person].get("name", person))
	return String(GameData.get_townsfolk(person).get("name", person.capitalize()))


func _free_seat(kind: String) -> int:
	var seats: Array = data().get("seats", [])
	var taken := _guests.map(func(g): return int(g["seat"]))
	var fallback := -1
	var order := range(seats.size())
	order.shuffle()
	for i in order:
		if i in taken:
			continue
		var seat_kind := String(seats[i].get("kind", ""))
		if kind == "any" or seat_kind == kind:
			return i
		if fallback < 0 and seat_kind != "counter":
			fallback = i
	return fallback


func _seat_point(guest: Dictionary) -> Vector3:
	return _point(data().get("seats", [])[int(guest["seat"])].get("at", [0.0, 0.0]))


# In line for the counter: first at the order spot, then down the middle.
func _walk_to_counter(guest: Dictionary) -> void:
	var line := _guests.filter(func(g): return g["state"] in ["in", "wait_order"] and g != guest).size()
	var spot := Vector3(ORDER_SPOT.x, 0.0, ORDER_SPOT.y) if line == 0 else Vector3(0.0, 0.0, -0.8 + 0.9 * line)
	var start: Vector3 = guest["figure"].position
	guest["path"] = [Vector3(0.0, 0.0, maxf(spot.z, start.z - 0.5)), spot] if line == 0 else [spot]
	guest["state"] = "in"
	guest["queue"] = line


func _walk_to_seat(guest: Dictionary) -> void:
	var seat := _seat_point(guest)
	var from: Vector3 = guest["figure"].position
	guest["path"] = [Vector3(0.0, 0.0, from.z), Vector3(0.0, 0.0, seat.z), seat]
	guest["state"] = "to_seat"
	guest["figure"].pose = "walk"


func _update_guest(guest: Dictionary, delta: float) -> void:
	var figure: RegularFigure = guest["figure"]
	if not is_instance_valid(figure):
		_guests.erase(guest)
		return
	# Taking an order beats the machine, the case and the oven; a chat doesn't
	# (someone on a stool by the machine kept it from being used at all).
	guest["talk"].priority = 3 if String(guest["state"]) == "wait_order" else 0
	var path: Array = guest["path"]
	if not path.is_empty():
		var target: Vector3 = path[0]
		var way := target - figure.position
		way.y = 0.0
		var step := float(settings().get("walk_speed", 1.1)) * delta
		if way.length() <= step:
			figure.position = target
			path.pop_front()
			if path.is_empty():
				_arrived(guest)
		else:
			figure.position += way.normalized() * step
			figure.rotation.y = lerp_angle(figure.rotation.y, atan2(way.x, way.z), 1.0 - exp(-10.0 * delta))
			figure.pose = "walk"
		return
	match String(guest["state"]):
		"in":  # In line: step up once the counter's free.
			if int(guest.get("queue", 0)) > 0 and _guests.filter(func(g): return g != guest and g["state"] in ["in", "wait_order"] and int(g.get("queue", 0)) < int(guest["queue"])).is_empty():
				guest["queue"] = 0
				guest["path"] = [Vector3(ORDER_SPOT.x, 0.0, ORDER_SPOT.y)]
		"staying":
			guest["stay"] = float(guest["stay"]) - delta
			if float(guest["stay"]) <= 0.0 and not figure.talking:
				_leave(guest)


func _arrived(guest: Dictionary) -> void:
	var figure: RegularFigure = guest["figure"]
	match String(guest["state"]):
		"in":
			figure.pose = ""
			if int(guest.get("queue", 0)) == 0:
				figure.rotation.y = PI  # Facing the counter.
				guest["state"] = "wait_order"
				_say(guest, text("ready"), 0.0)
		"to_seat":
			var seat: Dictionary = data().get("seats", [])[int(guest["seat"])]
			figure.rotation.y = _seat_facing(seat)
			figure.pose = "sit" if String(seat.get("kind", "")) != "counter" else ""
			if guest["visit_only"]:
				_settle(guest)
			else:
				guest["state"] = "waiting"
				_show_order(guest)
		"leaving":
			_remove(guest)


func _order_words(guest: Dictionary) -> String:
	var drink_name := ""
	var pastry_name := ""
	for need: Dictionary in guest["needs"]:
		if need["kind"] == "drink":
			drink_name = String(drink(String(need["id"])).get("name", ""))
		else:
			pastry_name = String(pastry(String(need["id"])).get("name", ""))
	return text("order", { "drink": drink_name, "and_pastry": "" if pastry_name.is_empty() else text("and_pastry", { "pastry": pastry_name }) })


# What they're still waiting for, over their head.
func _show_order(guest: Dictionary) -> void:
	var names: Array[String] = []
	for need: Dictionary in guest["needs"]:
		names.append(String((drink(String(need["id"])) if need["kind"] == "drink" else pastry(String(need["id"]))).get("name", "")))
	var bubble: Label3D = guest["bubble"]
	bubble.text = " + ".join(names)
	bubble.visible = not names.is_empty()


func _say(guest: Dictionary, words: String, seconds := 3.0) -> void:
	var bubble: Label3D = guest["bubble"]
	bubble.text = words
	bubble.visible = not words.is_empty()
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
		if is_instance_valid(bubble) and bubble.text == words:
			if String(guest["state"]) == "waiting":
				_show_order(guest)
			else:
				bubble.visible = false


func _settle(guest: Dictionary) -> void:
	guest["state"] = "staying"
	var prop := _make_prop(String(guest["activity"].get("prop", "")))
	if prop != null:
		guest["figure"].add_child(prop)
		guest["prop"] = prop


func _leave(guest: Dictionary) -> void:
	guest["state"] = "leaving"
	var prop: Node3D = guest.get("prop")
	if prop != null and is_instance_valid(prop):
		prop.queue_free()
	guest["bubble"].visible = false
	var from: Vector3 = guest["figure"].position
	guest["path"] = [Vector3(0.0, 0.0, from.z), Vector3(0.0, 0.0, _room_size.y / 2.0 - 0.3)]
	guest["figure"].pose = "walk"


func _remove(guest: Dictionary) -> void:
	_guests.erase(guest)
	for need: Dictionary in guest["needs"]:
		need["claimed"] = false
	if is_instance_valid(guest["figure"]):
		guest["figure"].queue_free()


# A book, a laptop (and headphones), a notebook and pencil: in their lap.
func _make_prop(kind: String) -> Node3D:
	if kind.is_empty():
		return null
	var prop := Node3D.new()
	prop.position = Vector3(0.0, 0.62, 0.32)
	match kind:
		"book":
			var cover := _box(prop, Vector3(0.0, 0.0, 0.0), Vector3(0.24, 0.03, 0.17), Color(0.3, 0.42, 0.55))
			cover.rotation.x = deg_to_rad(-35.0)
			_box(prop, Vector3(0.0, 0.012, 0.0), Vector3(0.22, 0.025, 0.16), Color(0.97, 0.94, 0.86)).rotation.x = deg_to_rad(-35.0)
		"laptop":
			_box(prop, Vector3(0.0, 0.0, 0.0), Vector3(0.3, 0.02, 0.2), Color(0.72, 0.74, 0.78))
			var lid := _box(prop, Vector3(0.0, 0.1, -0.1), Vector3(0.3, 0.2, 0.015), Color(0.72, 0.74, 0.78))
			lid.rotation.x = deg_to_rad(-12.0)
			var screen := _box(prop, Vector3(0.0, 0.1, -0.09), Vector3(0.27, 0.17, 0.005), Color(0.6, 0.75, 0.95))
			screen.rotation.x = deg_to_rad(-12.0)
			(screen.mesh.material as StandardMaterial3D).emission_enabled = true
			(screen.mesh.material as StandardMaterial3D).emission = Color(0.5, 0.65, 0.9)
		"notebook":
			_box(prop, Vector3(0.0, 0.0, 0.0), Vector3(0.22, 0.015, 0.28), Color(0.97, 0.96, 0.9))
			var pencil := _cylinder(prop, Vector3(0.06, 0.02, 0.0), 0.006, 0.006, 0.16, Color(0.95, 0.75, 0.2))
			pencil.rotation.x = PI * 0.5
	return prop


# --- Talking to them ------------------------------------------------------------------

func _guest_prompt(player_index: int, guest: Dictionary) -> String:
	if not guest in _guests or not is_instance_valid(guest["figure"]):
		return ""
	var player := Player.find(get_tree(), player_index)
	match String(guest["state"]):
		"wait_order":
			return text("take_order", { "name": guest["name"] })
		"waiting":
			var need := _need_for(guest, player.held_item if player != null else null)
			if not need.is_empty():
				return text("serve", { "name": guest["name"], "item": _item_name(need) })
			return text("chat", { "name": guest["name"] })
		"staying":
			return text("chat", { "name": guest["name"] })
	return ""


func _item_name(need: Dictionary) -> String:
	return String((drink(String(need["id"])) if need["kind"] == "drink" else pastry(String(need["id"]))).get("name", ""))


# Which of their needs this held thing is (a café drink, a pastry), or {}.
func _need_for(guest: Dictionary, held: RefCounted) -> Dictionary:
	var id := ""
	var kind := ""
	if held is Drink:
		id = (held as Drink).id()
		kind = "drink"
	elif held is CookedDish:
		id = String((held as CookedDish).order.dish.get("id", ""))
		kind = "pastry"
	if id.is_empty():
		return {}
	var found := {}
	for need: Dictionary in guest["needs"]:
		if need["kind"] == kind and need["id"] == id:
			if need["claimed"]:
				return need
			if found.is_empty():
				found = need
	return found


func _on_guest(player_index: int, guest: Dictionary) -> void:
	if not guest in _guests:
		return
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return
	match String(guest["state"]):
		"wait_order":
			take_order(guest)
		"waiting":
			var need := _need_for(guest, player.held_item)
			if not need.is_empty():
				serve(guest, player)
			else:
				_chat(player_index, guest)
		"staying":
			_chat(player_index, guest)


func take_order(guest: Dictionary) -> void:
	_say(guest, _order_words(guest), 2.5)
	guest["state"] = "ordered"
	await get_tree().create_timer(1.2).timeout
	if guest in _guests:
		_walk_to_seat(guest)
		for other in _guests:  # The line steps up.
			if other["state"] == "in" and int(other.get("queue", 0)) > 0:
				other["queue"] = int(other["queue"]) - 1
				if int(other["queue"]) == 0:
					other["path"] = [Vector3(ORDER_SPOT.x, 0.0, ORDER_SPOT.y)]
				else:
					other["path"] = [Vector3(0.0, 0.0, -0.8 + 0.9 * int(other["queue"]))]


# Hand over what the chef's holding; all of it there, they pay and settle in.
func serve(guest: Dictionary, player: Player) -> void:
	var need := _need_for(guest, player.held_item)
	if need.is_empty():
		return
	if not need["claimed"]:  # Made for someone else: theirs is still to make.
		for other in _guests:
			for other_need: Dictionary in other["needs"]:
				if other_need != need and other_need["claimed"] and other_need["kind"] == need["kind"] and other_need["id"] == need["id"]:
					other_need["claimed"] = false
					break
	var quality: float = player.held_item.quality
	guest["needs"].erase(need)
	guest["qualities"].append(quality)
	guest["earned"] = int(guest["earned"]) + int((drink(String(need["id"])) if need["kind"] == "drink" else pastry(String(need["id"]))).get("price", 0))
	player.set_held_item(null)
	_play_sound()
	if not guest["needs"].is_empty():
		_show_order(guest)
		return
	var money := int(guest["earned"])
	var perfect := (guest["qualities"] as Array).all(func(q): return q >= 0.9)
	if perfect:
		money += int(settings().get("tip_for_perfect", 3))
	GameState.add_money(money)
	GameState.cafe["served"] = int(GameState.cafe.get("served", 0)) + 1
	FloatText.pop(_room, guest["figure"].global_position + Vector3(0.0, 2.1, 0.0), text("paid", { "money": money }), Color(0.55, 0.9, 0.5), 40)
	if guest["regular"] and GameState.regulars.has(guest["id"]):
		RegularMemory.change_relationship(GameState.regulars[guest["id"]], int(settings().get("friendship_per_visit", 1)))
	var thanks: Array = data().get("lines", {}).get("thanks", [])
	_settle(guest)
	if not thanks.is_empty():
		_say(guest, String(thanks.pick_random()).replace("PLACEHOLDER ", "").format({ "name": Accounts.name_of(player.player_index) }), 3.0)


func _chat(player_index: int, guest: Dictionary) -> void:
	var player := Player.find(get_tree(), player_index)
	var figure: RegularFigure = guest["figure"]
	if player == null or figure.talking:
		return
	figure.talking = true
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	player.request_camera_focus((player.global_position + figure.global_position) * 0.5 + Vector3.UP, _zoom)
	var activity := String(guest["activity"].get("id", "chilling"))
	var own: Dictionary = data().get("people", {}).get(guest["id"], {})
	var pool: Array = own.get(activity, data().get("lines", {}).get(activity, []))
	var drink_name := String(guest["drink_name"])
	var line := String(pool.pick_random()) if not pool.is_empty() else "..."
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, player_index, self), player_index, String(guest["id"]) if guest["regular"] else "")
	await box.tell(String(guest["name"]), line.format({ "name": Accounts.name_of(player_index), "drink": drink_name if not drink_name.is_empty() else "coffee" }), &"happy")
	box.close()
	if not guest["chatted"]:
		guest["chatted"] = true
		if guest["regular"] and guest["visit_only"] and GameState.regulars.has(guest["id"]):
			RegularMemory.change_relationship(GameState.regulars[guest["id"]], int(settings().get("friendship_per_visit", 1)))
	if is_instance_valid(figure):
		figure.talking = false
	player.movement_locked = false
	player.release_camera_focus()


# --- Making things --------------------------------------------------------------------

# The first drink someone's waiting on that nobody's making yet.
func _next_need(kind: String, ready_only := false) -> Dictionary:
	for guest in _guests:
		if not guest["state"] in ["ordered", "to_seat", "waiting"]:
			continue
		for need: Dictionary in guest["needs"]:
			if need["kind"] == kind and not need["claimed"] and (not ready_only or in_case(String(need["id"])) > 0):
				return need
	return {}


func _machine_prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item != null or _busy.has("machine"):
		return ""
	var need := _next_need("drink")
	return text("brew", { "drink": _item_name(need) }) if not need.is_empty() else ""


func _on_machine(player_index: int) -> void:
	if _machine_prompt(player_index).is_empty():
		return
	var need := _next_need("drink")
	need["claimed"] = true
	var entry := drink(String(need["id"]))
	var player := Player.find(get_tree(), player_index)
	_busy["machine"] = player
	var look: Dictionary = entry.get("look", {}).duplicate()
	var plain := look.duplicate()
	plain.erase("foam")  # The topping's made in the close-up.
	var quality := await _closeup(player, String(entry.get("recipe", "")), Vector3(MACHINE_X, COUNTER_TOP + 0.06, COUNTER_Z + 0.25), _machine, { "look": plain })
	_busy.erase("machine")
	if quality < 0.0:
		need["claimed"] = false
		return
	look["id"] = entry.get("id", "")
	look["name"] = entry.get("name", "")
	player.set_held_item(Drink.new(look, quality))


func _case_prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item != null:
		return ""
	var need := _next_need("pastry", true)
	if not need.is_empty():
		return text("take_pastry", { "pastry": _item_name(need) })
	var wanted := _next_need("pastry")
	return text("no_pastry", { "pastry": _item_name(wanted) }) if not wanted.is_empty() else text("case", { "count": case_total() })


func _on_case(player_index: int) -> void:
	var player := Player.find(get_tree(), player_index)
	var need := _next_need("pastry", true)
	if player == null or player.held_item != null or need.is_empty():
		return
	need["claimed"] = true
	_add_to_case(String(need["id"]), -1)
	_show_case()
	_case_label.text = _case_words()
	var entry := pastry(String(need["id"]))
	player.set_held_item(CookedDish.new(Order.new(null, { "id": entry.get("id", ""), "name": entry.get("name", "") }, {}), float(GameState.cafe.get("case_quality", {}).get(need["id"], 0.85))))


# Which pastry to bake next: one someone's waiting on that's run out, else the one there's least of.
func _to_bake() -> Dictionary:
	var wanted := _next_need("pastry")
	if not wanted.is_empty() and in_case(String(wanted["id"])) == 0:
		return pastry(String(wanted["id"]))
	var best := {}
	for entry: Dictionary in data().get("pastries", []):
		if best.is_empty() or in_case(String(entry.get("id", ""))) < in_case(String(best.get("id", ""))):
			best = entry
	return best


func _oven_prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item != null or _busy.has("oven"):
		return ""
	if case_total() >= int(settings().get("case_holds", 12)):
		return text("bake_full")
	var entry := _to_bake()
	return text("bake", { "pastry": entry.get("name", "") }) if not entry.is_empty() else ""


func _on_oven(player_index: int) -> void:
	var prompt := _oven_prompt(player_index)
	if prompt.is_empty() or prompt == text("bake_full"):
		return
	var entry := _to_bake()
	var player := Player.find(get_tree(), player_index)
	_busy["oven"] = player
	var quality := await _closeup(player, String(entry.get("recipe", "")), Vector3(OVEN_SPOT.x - 0.9, COUNTER_TOP + 0.06, COUNTER_Z + 0.1), _oven, {})
	_busy.erase("oven")
	if quality < 0.0:
		return
	var id := String(entry.get("id", ""))
	var room := int(settings().get("case_holds", 12)) - case_total()
	_add_to_case(id, mini(int(entry.get("batch", 6)), maxi(room, 0)))
	var qualities: Dictionary = GameState.cafe.get("case_quality", {})
	qualities[id] = quality
	GameState.cafe["case_quality"] = qualities
	_show_case()
	_case_label.text = _case_words()


# A close-up on the counter: the recipe's steps, then back to the room.
# Returns the quality (0..1), or -1 if it couldn't start.
func _closeup(player: Player, recipe_path: String, at: Vector3, spot: Interactable, context: Dictionary) -> float:
	if recipe_path.is_empty() or not ResourceLoader.exists(recipe_path):
		return -1.0
	var recipe: CookRecipe = load(recipe_path)
	var session: CookSession = recipe.scene.instantiate()
	session.position = at
	_room.add_child(session)
	session.context = context
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	player.interactor.lock_to(spot)
	player.request_camera_focus(session.global_position + Vector3(0.0, 0.05, 0.05), _closeup_zoom)
	session.home_view = [session.global_position + Vector3(0.0, 0.05, 0.05), _closeup_zoom]
	player.hide_from_own_view(true)
	session.start(recipe, player, view_manager, null)
	if autoplay:  # Tests: it plays itself.
		session.input.scripted = true
	var quality: float = await session.finished
	GameEvents.announce("%s came out %s (%d%%)" % [recipe.display_name, CookingMinigame.quality_label(quality).to_lower(), roundi(quality * 100)])
	await get_tree().create_timer(1.6).timeout
	session.queue_free()
	player.movement_locked = false
	player.interactor.unlock()
	player.release_camera_focus()
	player.hide_from_own_view(false)
	return quality


# --- Debug ----------------------------------------------------------------------------

func debug_open() -> void:
	GameState.cafe["forced"] = true
	_refresh()


func debug_fill_case() -> void:
	for entry: Dictionary in data().get("pastries", []):
		_add_to_case(String(entry.get("id", "")), 4)
	_show_case()
	_case_label.text = _case_words()


func guests() -> Array[Dictionary]:
	return _guests


# A reel's guest: `person` in for `drink_id` (a random one if empty) and then
# `activity_id` (reading, laptop, studying, chilling), no pastry. `settled`:
# already in their seat with it, staying all night.
func reel_guest(person: String, activity_id: String, drink_id := "", settled := false) -> Dictionary:
	var guest := spawn_guest(person)
	if guest.is_empty():
		return {}
	for activity: Dictionary in data().get("activities", []):
		if activity.get("id", "") == activity_id:
			guest["activity"] = activity
	guest["seat"] = -1
	guest["seat"] = _free_seat(String(guest["activity"].get("seat", "any")))
	guest["visit_only"] = false
	var drinks: Array = data().get("drinks", [])
	var wanted: Dictionary = drinks.pick_random()
	for entry: Dictionary in drinks:
		if entry.get("id", "") == drink_id:
			wanted = entry
	guest["needs"] = [{ "kind": "drink", "id": wanted.get("id", ""), "claimed": false }]
	guest["drink_name"] = String(wanted.get("name", ""))
	if settled:
		guest["needs"].clear()
		guest["path"] = []
		guest["stay"] = 100000.0
		var seat: Dictionary = data().get("seats", [])[int(guest["seat"])]
		var figure: RegularFigure = guest["figure"]
		figure.position = _seat_point(guest)
		figure.rotation.y = _seat_facing(seat)
		figure.pose = "sit" if String(seat.get("kind", "")) != "counter" else ""
		_settle(guest)
	else:
		_walk_to_counter(guest)
	return guest


# Where a reel camera stands for the room: `local` in the room's own frame.
func room_point(local: Vector3) -> Vector3:
	return _room.to_global(local)


func _play_sound() -> void:
	var sound := AudioStreamPlayer3D.new()
	sound.stream = CookSounds.get_sound("ding")
	sound.volume_db = -12.0
	_room.add_child(sound)
	sound.play()
	sound.finished.connect(sound.queue_free)


# --- Shapes ---------------------------------------------------------------------------

func _point(xz: Array) -> Vector3:
	return Vector3(float(xz[0]), 0.0, float(xz[1]))


func _collider(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)


func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color, shiny := false) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	box.material = _material(color, shiny)
	mesh.mesh = box
	mesh.position = at
	parent.add_child(mesh)
	return mesh


func _cylinder(parent: Node3D, at: Vector3, top: float, bottom: float, height: float, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = top
	tube.bottom_radius = bottom
	tube.height = height
	tube.material = _material(color)
	mesh.mesh = tube
	mesh.position = at
	parent.add_child(mesh)
	return mesh


func _label(parent: Node3D, words: String, at: Vector3, size: float, facing_street: bool) -> Label3D:
	var label := Label3D.new()
	label.text = words
	label.pixel_size = size
	label.font_size = 64
	label.outline_size = 6
	label.outline_modulate = Color(0.18, 0.1, 0.05)
	label.position = at
	if facing_street:
		label.rotation.y = PI
	parent.add_child(label)
	return label


func _material(color: Color, shiny := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.35 if shiny else 0.85
	material.metallic = 0.4 if shiny else 0.0
	return material

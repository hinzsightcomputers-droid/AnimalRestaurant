# Rooftop: stage 5's roof terrace (data/rooftop.json). An outdoor flight of
# stairs climbs the dining room's back wall from the back deck; using it fades
# a chef (and whatever they carry, and whoever they're leading) up to the
# terrace, built far off like the party room: deck boards, a low parapet with
# the town's lights past it, string lights, tables for two, a fire pit with
# benches and a telescope.
#
# Dining: on Friday and Saturday nights (dining.weekdays) its tables take
# customers for dinner (they join CustomerManager.SEAT_GROUP only then): a chef
# leads them up the stairs and seats them as anywhere; they leave down the
# stairs (CustomerManager._route_out asks route_down). The busser and regulars
# who seat themselves stay downstairs. More can be in at once (arrival_bonus).
#
# Hangout: every night after hours, a few friends sit round the fire pit; a
# chat with each, once a night, is a little friendship. Built by SeatingLayout.
class_name Rooftop
extends Node3D

const PATH := "res://data/rooftop.json"
const FADE_NAME := "RooftopFade"
const FADE_SECONDS := 0.35
const PARAPET := 0.95
const CHECK_SECONDS := 1.0
const BULB_GAP := 0.45
const WALL_OUTSIDE := -5.3   # The back wall's outside face (StageLayout.DINING_BACK, its thickness).

const BOARDS := Color(0.62, 0.45, 0.3)
const BOARDS_DARK := Color(0.42, 0.3, 0.2)
const STONE := Color(0.72, 0.66, 0.58)
const IRON := Color(0.24, 0.21, 0.2)
const CUSHION := Color(0.85, 0.36, 0.3)
const BULB := Color(1.0, 0.86, 0.55)

static var _data: Dictionary = {}
static var current: Rooftop          # The one in the scene, for the static questions below.
static var _chatted := {}            # Date -> regular ids talked to up here tonight.

var customer_manager: CustomerManager
var view_manager: ViewManager
var seats: Array[Seat] = []
var friends: Array[String] = []

var _origin := Vector3.ZERO
var _roof: Node3D
var _moving := {}
var _figures: Array[RegularFigure] = []
var _figure_spots: Array[Interactable] = []
var party := false                    # The apprentice's surprise party is up here: no hangout tonight.
var _forced_hangout := false
var _forced_dining := false
var _dining := false
var _check_left := 0.0
var _zoom := CameraZoomSettings.new()


var stairs_up: Interactable    # At the bottom, out back...
var stairs_down: Interactable  # ...and at the top (the Guide points at them).


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


static func is_open() -> bool:
	return Stages.has("rooftop")


static func make() -> Rooftop:
	var roof := Rooftop.new()
	roof.name = "Rooftop"
	return roof


# The meal the roof serves (its index in the day's phases).
static func meal_index() -> int:
	var phases: Array = GameData.day_settings.get("phases", [])
	var wanted := String(data().get("dining", {}).get("meal", "Dinner")).to_lower()
	for i in phases.size():
		if String(phases[i].get("name", "")).to_lower() == wanted:
			return i
	return maxi(phases.size() - 1, 0)


# Today is one of the roof's dining days.
static func dining_day() -> bool:
	return is_open() and GameClock.restaurant_weekday() in data().get("dining", {}).get("weekdays", [5, 6]).map(func(d): return int(d))


# The roof's tables are taking customers right now.
static func dining_now() -> bool:
	return current != null and is_instance_valid(current) and current._dining


# More customers can be in at once while the roof's serving.
static func arrival_bonus() -> int:
	return int(data().get("dining", {}).get("arrival_bonus", 0)) if dining_now() else 0


# Whether `point` is up on the roof.
static func is_up(point: Vector3) -> bool:
	return current != null and is_instance_valid(current) and Vector2(point.x - current._origin.x, point.z - current._origin.z).length() < 15.0


# A customer leaving from up here: to the top of the stairs (where they go
# out of sight; the way down is theirs). Empty when `from` isn't on the roof.
static func route_down(from: Vector3) -> Array[Vector3]:
	var way: Array[Vector3] = []
	if is_up(from):
		way.append(current._top_of_stairs())
	return way


func _ready() -> void:
	current = self
	var at: Array = data().get("roof", {}).get("at", [160.0, 0.0])
	_origin = Vector3(float(at[0]), 0.0, float(at[1]))
	if customer_manager == null and get_parent() != null:
		customer_manager = get_parent().find_child("CustomerManager", true, false) as CustomerManager
	if customer_manager != null:
		view_manager = customer_manager.view_manager
		customer_manager.meal_started.connect(_on_meal_started)
	_build_stairs()
	_build_roof()
	_zoom.distance = 4.0
	if dining_day() and DayCycle.is_open() and DayCycle.meal == meal_index():
		_open_tables()
	elif dining_day() and DayCycle.is_open():
		get_tree().create_timer(9.0, false).timeout.connect(func(): GameEvents.announce(text("dining_on", { "meal": _meal_name() })))


func _exit_tree() -> void:
	if current == self:
		current = null


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	var should := (_forced_hangout or DayCycle.doors_open()) and not party
	if should and _figures.is_empty():
		_hangout_arrive()
	elif not should and not _figures.is_empty():
		_hangout_leave()


func _meal_name() -> String:
	return String(data().get("dining", {}).get("meal", "Dinner"))


# --- Dining -------------------------------------------------------------------

func _on_meal_started(meal: int) -> void:
	if (dining_day() or _forced_dining) and meal == meal_index():
		_open_tables()
		GameEvents.announce(text("dining_on", { "meal": _meal_name() }))


# The tables take customers: in the seat group, wired to the manager.
func _open_tables() -> void:
	_dining = true
	for seat in seats:
		if not seat.is_in_group(CustomerManager.SEAT_GROUP):
			seat.add_to_group(CustomerManager.SEAT_GROUP)
	if customer_manager != null:
		customer_manager._wire_tables()


# The debug panel: open for dining now, whatever the day or meal.
func dine_now() -> void:
	_forced_dining = true
	_open_tables()
	GameEvents.announce(text("dining_on", { "meal": _meal_name() }))


# The debug panel: the friends come up now.
func hangout_now() -> void:
	_forced_hangout = true
	_hangout_leave()
	_hangout_arrive()


# --- Hangout ------------------------------------------------------------------

# Tonight's friends: close enough, and not out on an outing or in a class.
func _pick_friends() -> Array[String]:
	var settings: Dictionary = data().get("hangout", {})
	var in_class: Array = CookingClass.pick_students() if CookingClass.is_class_day() else []
	var ids: Array = GameState.regulars.keys().filter(func(id):
		var record: Dictionary = GameState.regulars[id]
		return record.get("introduced", false) and not Redemption.is_gone(record) \
			and RegularMemory.stage_of(record) >= int(settings.get("from_stage", 2)) and not CookingClass._on_outing(String(id)) \
			and not String(id) in in_class)
	ids.sort()
	var day := int(GameClock.now_unix() / 86400)
	var picked: Array[String] = []
	var wanted := mini(int(settings.get("friends", 3)), ids.size())
	for i in wanted:
		picked.append(String(ids[(day * 2 + i) % ids.size()]))
	return picked


func _hangout_arrive() -> void:
	friends = _pick_friends()
	var places: Array = data().get("hangout", {}).get("seats", [])
	for i in friends.size():
		var figure := RegularFigure.make(friends[i])
		_roof.add_child(figure)
		var spot: Array = places[i % places.size()] if not places.is_empty() else [2.6, -2.2, 0]
		figure.position = Vector3(float(spot[0]), 0.0, float(spot[1]))
		figure.rotation.y = deg_to_rad(float(spot[2]) if spot.size() > 2 else 0.0)
		_figures.append(figure)
		var talk := Interactable.new()
		talk.name = "Talk_" + friends[i]
		talk.radius = 1.1
		talk.prompt_height = 1.9
		talk.prompt_for_player = _talk_prompt.bind(friends[i])
		talk.interacted.connect(_talk.bind(friends[i]))
		_roof.add_child(talk)
		talk.position = figure.position
		_figure_spots.append(talk)


func _hangout_leave() -> void:
	for node in _figures + _figure_spots:
		if is_instance_valid(node):
			node.queue_free()
	_figures.clear()
	_figure_spots.clear()
	friends.clear()


static func _talked_tonight() -> Array:
	var date := GameState.date
	if not _chatted.has(date):
		_chatted = { date: [] }
	return _chatted[date]


func _talk_prompt(player_index: int, regular_id: String) -> String:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.movement_locked or player.in_conversation() or player.held_item != null:
		return ""
	return text("talk", { "name": PartyBookings.guest_name({ "regular": regular_id }) })


func _talk(player_index: int, regular_id: String) -> void:
	if _talk_prompt(player_index, regular_id).is_empty():
		return
	var player := Player.find(get_tree(), player_index)
	var record: Dictionary = GameState.regulars.get(regular_id, {})
	var figure: RegularFigure = null
	for each in _figures:
		if is_instance_valid(each) and each.name == "Figure_" + regular_id:
			figure = each
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	if figure != null:
		player.request_camera_focus((player.global_position + figure.global_position) * 0.5 + Vector3.UP, _zoom)
		figure.talking = true
	var line := _line(record, player_index)
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, player_index, self), player_index, regular_id)
	await box.tell(PartyBookings.guest_name({ "regular": regular_id }), String(line["text"]), line.get("emotion", &""))
	box.close()
	if not regular_id in _talked_tonight() and not record.is_empty():
		_talked_tonight().append(regular_id)
		var points := int(data().get("hangout", {}).get("friendship", 1))
		RegularMemory.change_relationship(record, points)
		if figure != null:
			FloatText.pop(self, figure.global_position + Vector3(0.0, 2.0, 0.0), "+%d" % points, CookingClass.FRIENDSHIP_COLOR)
	if figure != null and is_instance_valid(figure):
		figure.talking = false
	if is_instance_valid(player):
		player.movement_locked = false
		player.release_camera_focus()
		player.ignore_interact_until_released()


func _line(record: Dictionary, player_index: int) -> Dictionary:
	if not record.is_empty():
		var context := RegularMemory.dialogue_context(record, Accounts.id_of(player_index))
		var line := RegularMemory.say_feeling(record, "rooftop_chat", context)
		if not String(line.get("text", "")).is_empty():
			return line
	var options: Array = data().get("placeholder", {}).get("rooftop_chat", ["..."])
	return { "text": String(options.pick_random()), "emotion": &"happy" }


func _telescope_prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	return text("telescope") if player != null and not player.movement_locked and not player.in_conversation() else ""


func _look(player_index: int) -> void:
	if _telescope_prompt(player_index).is_empty():
		return
	var sights: Array = data().get("telescope", {}).get("sights", [])
	if sights.is_empty():
		return
	var at: Array = data().get("roof", {}).get("telescope", [-4.3, 2.9])
	FloatText.pop(self, _origin + Vector3(float(at[0]), 2.0, float(at[1])), "✦", Color(1.0, 0.95, 0.7), 64)
	GameEvents.announce(String(sights.pick_random()))


# --- Up and down ----------------------------------------------------------------

func _up_prompt(player_index: int) -> String:
	if _moving.has(player_index):
		return ""
	var leading := customer_manager.leading(player_index) if customer_manager != null else null
	if leading != null:
		return text("go_up_leading", { "name": leading.display_name }) if _dining else ""
	return text("go_up")


func _down_prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player != null and player.movement_locked:
		return ""  # Not over the surprise party, or a talk by the stairs.
	return "" if _moving.has(player_index) else text("go_down")


func _go(player_index: int, up: bool) -> void:
	var player := Player.find(get_tree(), player_index)
	if player == null or _moving.has(player_index) or player.movement_locked:
		return
	var leading := customer_manager.leading(player_index) if customer_manager != null else null
	if up and leading != null and not _dining:
		var days: Array = data().get("dining", {}).get("weekdays", [5, 6]).map(func(d): return ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"][int(d) % 7])
		GameEvents.announce(text("not_dining", { "days": " and ".join(PackedStringArray(days)), "meal": _meal_name().to_lower() }))
		return
	_moving[player_index] = true
	player.movement_locked = true
	await _fade(player_index, true)
	if up:
		_place(player, _top_of_stairs() + Vector3(-0.8, 0.0, 0.0), -PI * 0.5)
	else:
		_place(player, _stairs_bottom() + Vector3(0.5, 0.0, -0.4), PI * 0.5)
	if leading != null and is_instance_valid(leading):  # They come too, a step behind.
		leading.global_position = player.global_position + (Vector3(0.7, 0.0, 0.0) if up else Vector3(0.6, 0.0, 0.0))
		leading.reset_physics_interpolation()
		leading.follow(player)
	if view_manager != null:
		for _pass in 3:
			var rig := view_manager.rig_for(player_index)
			if rig != null:
				rig.snap()
			await get_tree().process_frame
	await _fade(player_index, false)
	player.movement_locked = false
	_moving.erase(player_index)
	if up and _figures.is_empty() and not _dining:
		GameEvents.announce(text("empty"))


func _place(player: Player, at: Vector3, facing: float) -> void:
	player.global_position = at + Vector3(0.0, 0.05, 0.0)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.visual.rotation.y = facing


func _fade(player_index: int, to_black: bool) -> void:
	var view := view_manager.view_for(player_index) if view_manager != null else null
	if view != null:
		var cover: ColorRect = view.get_node_or_null(FADE_NAME)
		if cover == null:
			cover = ColorRect.new()
			cover.name = FADE_NAME
			cover.color = Color(0.0, 0.0, 0.0, 0.0)
			cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cover.set_anchors_preset(Control.PRESET_FULL_RECT)
			view.add_child(cover)
		cover.create_tween().tween_property(cover, "color:a", 1.0 if to_black else 0.0, FADE_SECONDS)
	await get_tree().create_timer(FADE_SECONDS + 0.05, false).timeout
	if not to_black and view != null and view.get_node_or_null(FADE_NAME) != null:
		view.get_node(FADE_NAME).queue_free()


func _stairs_bottom() -> Vector3:
	var at: Array = data().get("stairs", {}).get("bottom", [-4.3, -5.8])
	return Vector3(float(at[0]), 0.0, float(at[1]))


func _top_of_stairs() -> Vector3:
	var at: Array = data().get("roof", {}).get("stairs", [4.0, 2.6])
	return _origin + Vector3(float(at[0]), 0.0, float(at[1]))


# --- Building -------------------------------------------------------------------

# Up the outside of the back wall toward the far end: open steps on stringers,
# a landing at the top against the eaves, a rail on the deck side, a sign.
func _build_stairs() -> void:
	var record: Dictionary = data().get("stairs", {})
	var steps := int(record.get("steps", 12))
	var rise := float(record.get("rise", 0.24))
	var run := float(record.get("run", 0.3))
	var width := float(record.get("width", 1.0))
	var landing := float(record.get("landing", 1.0))
	var start := _stairs_bottom().x
	var z := WALL_OUTSIDE - width * 0.5
	var stairs := Node3D.new()
	stairs.name = "RooftopStairs"
	add_child(stairs)
	var body := StaticBody3D.new()
	stairs.add_child(body)
	var length := steps * run + landing
	_collide(body, Vector3(start - length * 0.5 - 0.3, 0.6, z), Vector3(length - 0.6, 1.2, width))
	var high := steps * rise
	for i in steps:
		var top := (i + 1) * rise
		var x := start - (i + 0.5) * run
		_box(stairs, Vector3(x, top - 0.03, z), Vector3(run + 0.02, 0.05, width), BOARDS)
	var landing_x := start - steps * run - landing * 0.5
	_box(stairs, Vector3(landing_x, high - 0.03, z), Vector3(landing, 0.06, width), BOARDS)
	for post_x in [landing_x - landing * 0.5 + 0.05, landing_x + landing * 0.5 - 0.05]:  # The landing's legs.
		_box(stairs, Vector3(post_x, high * 0.5, z - width * 0.5 + 0.06), Vector3(0.08, high, 0.08), BOARDS_DARK)
	# Stringers under the steps, along both sides.
	for side_z in [z - width * 0.5 + 0.04, z + width * 0.5 - 0.04]:
		var from := Vector3(start, 0.0, side_z)
		var to := Vector3(start - steps * run, high, side_z)
		var stringer := _box(stairs, (from + to) * 0.5 - Vector3(0.0, 0.08, 0.0), Vector3(from.distance_to(to), 0.16, 0.05), BOARDS_DARK)
		stringer.rotation.z = -atan2(to.y - from.y, from.x - to.x)
	# The rail on the open side.
	var rail_z := z - width * 0.5 + 0.03
	var rail_from := Vector3(start, 0.95, rail_z)
	var rail_to := Vector3(start - steps * run, high + 0.95, rail_z)
	var rail := _box(stairs, (rail_from + rail_to) * 0.5, Vector3(rail_from.distance_to(rail_to), 0.05, 0.06), IRON)
	rail.rotation.z = -atan2(rail_to.y - rail_from.y, rail_from.x - rail_to.x)
	for i in range(0, steps + 1, 3):
		var x := start - i * run
		_box(stairs, Vector3(x, i * rise + 0.47, rail_z), Vector3(0.04, 0.95, 0.04), IRON)
	_box(stairs, Vector3(landing_x, high + 0.95, rail_z), Vector3(landing, 0.05, 0.06), IRON)
	var label := Label3D.new()
	label.text = text("door_sign")
	label.font_size = 40
	label.outline_size = 10
	label.modulate = Color(1.0, 0.95, 0.85)
	label.outline_modulate = BOARDS_DARK
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.position = Vector3(start - 0.2, 2.0, z - width * 0.5)
	stairs.add_child(label)
	MeshMerge.gather(stairs)
	var spot := Interactable.new()
	spot.name = "Interactable"
	spot.radius = 1.2
	spot.prompt_height = 1.4
	spot.prompt_for_player = _up_prompt
	spot.interacted.connect(func(index: int): _go(index, true))
	stairs.add_child(spot)
	spot.position = _stairs_bottom() + Vector3(0.4, 0.0, -0.5)
	stairs_up = spot


func _build_roof() -> void:
	var record: Dictionary = data().get("roof", {})
	var size: Array = record.get("size", [10.0, 7.5])
	var half := Vector2(float(size[0]), float(size[1])) * 0.5
	_roof = Node3D.new()
	_roof.name = "Roof"
	_roof.position = _origin
	add_child(_roof)
	var ground := WoodGround.new()
	if ResourceLoader.exists(BackDeck.DECK_TEXTURE):
		ground.texture = load(BackDeck.DECK_TEXTURE)
	ground.size = half * 2.0
	ground.tile = 1.4
	ground.position = Vector3(0.0, 0.01, 0.0)
	_roof.add_child(ground)
	var body := StaticBody3D.new()
	_roof.add_child(body)
	_collide(body, Vector3(0.0, -0.1, 0.0), Vector3(half.x * 2.0 + 0.4, 0.2, half.y * 2.0 + 0.4))
	# A low stone parapet all round, with a rail on top, and taller invisible walls.
	for side in [[Vector3(-half.x - 0.1, 0, 0), Vector3(0.2, 0, half.y * 2.0 + 0.4)], [Vector3(half.x + 0.1, 0, 0), Vector3(0.2, 0, half.y * 2.0 + 0.4)],
			[Vector3(0, 0, -half.y - 0.1), Vector3(half.x * 2.0 + 0.4, 0, 0.2)], [Vector3(0, 0, half.y + 0.1), Vector3(half.x * 2.0 + 0.4, 0, 0.2)]]:
		var at: Vector3 = side[0]
		var extent: Vector3 = side[1]
		_box(_roof, at + Vector3(0, PARAPET * 0.5, 0), Vector3(extent.x, PARAPET, extent.z), STONE)
		_box(_roof, at + Vector3(0, PARAPET + 0.03, 0), Vector3(extent.x + 0.06, 0.06, extent.z + 0.06), STONE.darkened(0.15))
		_collide(body, at + Vector3(0, 1.0, 0), Vector3(extent.x, 2.0, extent.z))
	# The town below: dark ground, treetops, and windows lit here and there.
	_box(_roof, Vector3(0.0, -6.0, 0.0), Vector3(120.0, 0.1, 120.0), Color(0.16, 0.2, 0.14))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 70:
		var angle := rng.randf() * TAU
		var away := rng.randf_range(half.x + 3.0, 40.0)
		var spot := Vector3(cos(angle) * away, -5.0 + rng.randf_range(-0.6, 1.4), sin(angle) * away)
		if rng.randf() < 0.75:
			var tree := MeshInstance3D.new()
			var ball := SphereMesh.new()
			ball.radius = rng.randf_range(1.2, 2.4)
			ball.height = ball.radius * 1.6
			tree.mesh = ball
			tree.material_override = _material(Color(0.2, 0.32, 0.2).lerp(Color(0.3, 0.42, 0.25), rng.randf()))
			tree.position = spot
			_roof.add_child(tree)
		else:
			var window := _box(_roof, spot + Vector3(0, 1.2, 0), Vector3(0.5, 0.4, 0.5), Color(1.0, 0.82, 0.5))
			(window.material_override as StandardMaterial3D).emission_enabled = true
			(window.material_override as StandardMaterial3D).emission = Color(1.0, 0.75, 0.4)
	_build_lights(half)
	_build_tables()
	_build_fire_pit(record)
	_build_telescope(record)
	_build_planters(half)
	_build_stairs_down(record)


# String lights zigzagging across on four posts.
func _build_lights(half: Vector2) -> void:
	var bulb := _material(BULB)
	bulb.emission_enabled = true
	bulb.emission = BULB
	bulb.emission_energy_multiplier = 1.5
	var corners := [Vector3(-half.x + 0.2, 0, -half.y + 0.2), Vector3(half.x - 0.2, 0, -half.y + 0.2), Vector3(half.x - 0.2, 0, half.y - 0.2), Vector3(-half.x + 0.2, 0, half.y - 0.2)]
	for corner in corners:
		_box(_roof, corner + Vector3(0, 1.4, 0), Vector3(0.08, 2.8, 0.08), IRON)
	for pair in [[0, 2], [1, 3], [0, 1], [3, 2]]:
		var from: Vector3 = corners[pair[0]] + Vector3(0, 2.75, 0)
		var to: Vector3 = corners[pair[1]] + Vector3(0, 2.75, 0)
		var count := int(from.distance_to(to) / BULB_GAP)
		for i in count + 1:
			var t := float(i) / count
			var at := from.lerp(to, t) - Vector3(0, sin(PI * t) * 0.4, 0)
			var mesh := MeshInstance3D.new()
			var ball := SphereMesh.new()
			ball.radius = 0.04
			ball.height = 0.1
			mesh.mesh = ball
			mesh.material_override = bulb
			mesh.position = at
			_roof.add_child(mesh)
	for at in [Vector3(-2.0, 2.4, -1.0), Vector3(2.0, 2.4, 1.0)]:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.82, 0.58)
		light.light_energy = 1.2
		light.omni_range = 6.5
		light.position = at
		_roof.add_child(light)


# Tables for two, as in the dining room (outdoor: no pendant lamps), kept out
# of the seat group till the roof's serving.
func _build_tables() -> void:
	var holder := Node3D.new()
	holder.name = "Tables"
	_roof.add_child(holder)
	var main := get_tree().current_scene if get_tree() != null else null
	for record in data().get("tables", []):
		var table_record: Dictionary = (record as Dictionary).duplicate()
		table_record["outdoor"] = true
		SeatingLayout._add_table(main, holder, table_record, false)
	for child in holder.get_children():
		var seat := child as Seat
		if seat != null:
			seat.stays_put = true
			seat.remove_from_group(CustomerManager.SEAT_GROUP)
			seats.append(seat)


func _build_fire_pit(record: Dictionary) -> void:
	var at: Array = record.get("fire_pit", [2.6, -2.2])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	var body := StaticBody3D.new()
	_roof.add_child(body)
	_collide(body, middle + Vector3(0, 0.25, 0), Vector3(0.8, 0.5, 0.8))
	for i in 10:
		var angle := TAU * i / 10.0
		var stone := _box(_roof, middle + Vector3(cos(angle) * 0.36, 0.13, sin(angle) * 0.36), Vector3(0.2, 0.26, 0.16), STONE.darkened(0.1 * (i % 2)))
		stone.rotation.y = -angle
	var fire := _box(_roof, middle + Vector3(0, 0.3, 0), Vector3(0.28, 0.3, 0.28), Color(1.0, 0.55, 0.2))
	(fire.material_override as StandardMaterial3D).emission_enabled = true
	(fire.material_override as StandardMaterial3D).emission = Color(1.0, 0.5, 0.15)
	fire.rotation.y = PI / 4.0
	var flicker := fire.create_tween().set_loops()
	flicker.tween_property(fire, "scale", Vector3(0.85, 1.2, 0.85), 0.25)
	flicker.tween_property(fire, "scale", Vector3(1.05, 0.85, 1.05), 0.2)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.6, 0.3)
	glow.light_energy = 1.4
	glow.omni_range = 3.5
	glow.position = middle + Vector3(0, 0.7, 0)
	_roof.add_child(glow)
	for spot in data().get("hangout", {}).get("seats", []):  # A cushioned bench behind each friend's place.
		var place := Vector3(float(spot[0]), 0.0, float(spot[1]))
		var away := (place - middle).normalized() * 0.4
		var bench := _box(_roof, place + away + Vector3(0, 0.22, 0), Vector3(0.9, 0.44, 0.4), BOARDS_DARK)
		bench.rotation.y = atan2(away.x, away.z) + PI * 0.5
		var cushion := _box(_roof, place + away + Vector3(0, 0.46, 0), Vector3(0.85, 0.06, 0.36), CUSHION)
		cushion.rotation.y = bench.rotation.y


func _build_telescope(record: Dictionary) -> void:
	var at: Array = record.get("telescope", [-4.3, 2.9])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	for i in 3:  # The tripod.
		var angle := TAU * i / 3.0
		var leg := _box(_roof, middle + Vector3(cos(angle) * 0.15, 0.55, sin(angle) * 0.15), Vector3(0.03, 1.1, 0.03), BOARDS_DARK)
		leg.rotation = Vector3(sin(angle) * 0.25, 0, -cos(angle) * 0.25)
	var tube := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.05
	cylinder.bottom_radius = 0.07
	cylinder.height = 0.7
	tube.mesh = cylinder
	tube.material_override = _material(Color(0.72, 0.55, 0.3))
	tube.position = middle + Vector3(0, 1.2, 0)
	tube.rotation = Vector3(0.9, 0.6, 0)
	_roof.add_child(tube)
	var spot := Interactable.new()
	spot.name = "Telescope"
	spot.radius = 1.1
	spot.prompt_height = 1.6
	spot.prompt_for_player = _telescope_prompt
	spot.interacted.connect(_look)
	_roof.add_child(spot)
	spot.position = middle + Vector3(0.6, 0, -0.3)


func _build_planters(half: Vector2) -> void:
	for at in [Vector3(-half.x + 0.45, 0, -half.y + 0.45), Vector3(-half.x + 0.45, 0, half.y - 1.4), Vector3(half.x - 0.45, 0, -half.y + 0.45)]:
		_box(_roof, at + Vector3(0, 0.25, 0), Vector3(0.6, 0.5, 0.6), BOARDS_DARK)
		var bush := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.38
		ball.height = 0.7
		bush.mesh = ball
		bush.material_override = _material(Color(0.32, 0.55, 0.3))
		bush.position = at + Vector3(0, 0.75, 0)
		_roof.add_child(bush)


# The top of the stairs: a hatch in the deck with a rail round it.
func _build_stairs_down(record: Dictionary) -> void:
	var at: Array = record.get("stairs", [4.0, 2.6])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	var body := StaticBody3D.new()
	_roof.add_child(body)
	_collide(body, middle + Vector3(0.0, 0.5, 0.0), Vector3(1.0, 1.0, 1.2))
	_box(_roof, middle + Vector3(0.0, 0.015, 0.0), Vector3(0.95, 0.02, 1.15), Color(0.16, 0.1, 0.08))
	for i in 3:
		_box(_roof, middle + Vector3(-0.3 + i * 0.3, 0.02, 0.0), Vector3(0.26, 0.012, 1.05), BOARDS)
	for z in [-0.6, 0.6]:
		_box(_roof, middle + Vector3(0.0, 0.45, z), Vector3(1.0, 0.05, 0.05), IRON)
	_box(_roof, middle + Vector3(0.48, 0.45, 0.0), Vector3(0.05, 0.05, 1.2), IRON)
	var spot := Interactable.new()
	spot.name = "Interactable"
	spot.radius = 1.2
	spot.prompt_height = 1.2
	spot.prompt_for_player = _down_prompt
	spot.interacted.connect(func(index: int): _go(index, false))
	_roof.add_child(spot)
	spot.position = middle + Vector3(-0.9, 0.0, 0.0)
	stairs_down = spot


# --- Pieces ---------------------------------------------------------------------

func _collide(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)


func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _material(color)
	mesh.position = at
	parent.add_child(mesh)
	return mesh


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material

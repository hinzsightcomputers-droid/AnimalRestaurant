# PartyRoom: stage 4's upstairs party room (data/party_room.json). Stairs run
# up the dining room's back wall to an arched door; using them fades a chef
# (and whatever they're carrying) up to the room, built far off like the
# regulars' houses: a long table for eight under bunting and lights, a cake
# table, and the stairs back down.
#
# It plays the day's party (PartyBookings): partway into its meal the guests
# walk in the front door and up the stairs, sit at the long table, and their
# set-menu tickets go straight on the wheel. They're served like anyone (the
# plates carried up the stairs). Once they've all eaten, a chef brings out the
# cake: everyone cheers, a photo's taken (GameState.party_photos), and the
# party pays for the lot with a bonus. Built by SeatingLayout at that stage.
class_name PartyRoom
extends Node3D

const FADE_NAME := "PartyFade"
const FADE_SECONDS := 0.35
const TABLE_LENGTH := 3.6
const TABLE_WIDTH := 1.0
const TABLE_HEIGHT := 0.76
const SIDE_CHAIRS := [-1.2, 0.0, 1.2]  # Along the table, each long side.
const CHAIR_OUT := 0.82                  # From the table's middle line.
const END_OUT := 2.3                     # The chairs at either end.
const ARRIVE_GAP := 1.1                  # Seconds between guests walking in.
const FLOOR_TEXTURE := "res://assets/textures/room/floor_dining.png"

const WOOD := Color(0.6, 0.38, 0.23)
const WOOD_DARK := Color(0.42, 0.26, 0.16)
const PLASTER := Color(0.96, 0.9, 0.8)
const WAINSCOT := Color(0.55, 0.33, 0.22)
const CLOTH := Color(0.98, 0.96, 0.9)
const RUNNER := Color(0.8, 0.22, 0.2)
const DOOR_DARK := Color(0.16, 0.1, 0.08)
const BUNTING := [Color("E8574A"), Color("F4C04E"), Color("6DB36B"), Color("5AA6D6"), Color("E58BB4")]
const BALLOONS := [Color("E8574A"), Color("F4C04E"), Color("5AA6D6"), Color("E58BB4")]

var customer_manager: CustomerManager
var view_manager: ViewManager

var seats: Array[Seat] = []
var party: Dictionary = {}
var guests: Array[Customer] = []

var _settings: Dictionary = {}
var _origin := Vector3.ZERO
var _room: Node3D
var _cake: Node3D
var _cake_spot: Interactable
var stairs_up: Interactable    # At the bottom, in the dining room...
var stairs_down: Interactable  # ...and at the top (the Guide points at them).
var photos: PartyPhotos  # The board of party photos on the right-hand wall.
var _moving := {}          # Player index -> true while fading between floors.
var _walking: Array = []   # [customer, seat] still walking in to the stairs.
var _arrive_in := -1.0
var _cake_called := false
var _cake_out := false


static func make() -> PartyRoom:
	var room := PartyRoom.new()
	room.name = "PartyRoom"
	return room


func _ready() -> void:
	_settings = PartyBookings.data()
	var at: Array = _settings.get("room", {}).get("at", [120.0, 0.0])
	_origin = Vector3(float(at[0]), 0.0, float(at[1]))
	_build_stairs()
	_build_room()
	if customer_manager == null and get_parent() != null:
		customer_manager = get_parent().find_child("CustomerManager", true, false) as CustomerManager
	if customer_manager != null:
		view_manager = customer_manager.view_manager
		customer_manager.meal_started.connect(_on_meal_started)
	party = PartyBookings.today()
	if String(party.get("state", "")) == "here":  # Picked up again mid-party: they come in again.
		party["state"] = "booked"
	if not party.is_empty() and String(party.get("state", "")) == "booked":
		get_tree().create_timer(7.0, false).timeout.connect(func(): GameEvents.announce(PartyBookings.message(party)))
		if DayCycle.is_open() and DayCycle.meal == int(party.get("meal", -1)):
			_arrive_in = 3.0


func _process(delta: float) -> void:
	if _arrive_in >= 0.0:
		_arrive_in -= delta
		if _arrive_in < 0.0:
			_arrive()
	for pair in _walking.duplicate():
		var customer: Customer = pair[0]
		if not is_instance_valid(customer):
			_walking.erase(pair)
		elif not customer.is_walking():
			_walking.erase(pair)
			_sit_upstairs(customer, pair[1])
			if _walking.is_empty():
				GameEvents.announce(PartyBookings.text("seated", { "host": PartyBookings.host_name(party) }))
	if not _cake_called and _all_eaten():
		_cake_called = true
		GameEvents.announce(PartyBookings.text("cake_ready"))


# --- The party ------------------------------------------------------------------

func _on_meal_started(meal: int) -> void:
	if not party.is_empty() and String(party.get("state", "")) == "booked" and meal == int(party.get("meal", -1)):
		_arrive_in = float(_settings.get("arrive_after_seconds", 20))


# Book one for this meal now and have them walk in soon (the debug panel).
func party_now() -> void:
	party = PartyBookings.book_now()
	if not party.has("host"):
		GameEvents.announce("Nobody's close enough to you yet to book the party room.")
		party = {}
		return
	GameEvents.announce(PartyBookings.message(party))
	_arrive_in = 3.0


func _arrive() -> void:
	if customer_manager == null or party.is_empty():
		return
	party["state"] = "here"
	_cake_called = false
	_cake_out = false
	GameEvents.announce(PartyBookings.text("arrived", { "host": PartyBookings.host_name(party) }))
	var dishes: Array = party.get("dishes", [])
	var list: Array = party.get("guests", [])
	var bottom := _stairs_bottom()
	for i in mini(list.size(), seats.size()):
		var dish := GameData.get_dish(String(dishes[i % maxi(dishes.size(), 1)])) if not dishes.is_empty() else GameData.random_dish()
		var customer := customer_manager.party_guest(list[i], dish)
		if customer == null:
			continue
		customer.visible = false
		guests.append(customer)
		get_tree().create_timer(i * ARRIVE_GAP, false).timeout.connect(func():
			if not is_instance_valid(customer):
				return
			customer.visible = true
			var path := customer_manager.routes().through(customer.global_position, [customer_manager.door_point.global_position, bottom])
			customer.walk_to(path, Customer.State.ARRIVING)
			_walking.append([customer, seats[i]]))


# Up the stairs: in their chair at the long table with their ticket on the wheel.
func _sit_upstairs(customer: Customer, seat: Seat) -> void:
	customer.seat = seat
	customer.global_position = seat.seat_point.global_position
	customer.rotation.y = seat.global_rotation.y
	customer.reset_physics_interpolation()
	customer.place_order()
	var board := customer_manager.order_board
	var order := board.add_order(customer)
	board.clip(order)


func _all_eaten() -> bool:
	if guests.is_empty() or not _walking.is_empty() or String(party.get("state", "")) != "here":
		return false
	for customer in guests:
		if not is_instance_valid(customer) or customer.state != Customer.State.EATING or customer.meal_left() > 0.0:
			return false
	return true


# Where a chef brings out the cake, once everyone's eaten (the Guide), else null.
func cake_job() -> Interactable:
	return _cake_spot if _cake_called and not _cake_out else null


func _cake_prompt(_player_index: int) -> String:
	return PartyBookings.text("cake_prompt") if _cake_called and not _cake_out else ""


# The cake comes out: cheers, the photo, and they pay for the lot.
func _on_cake(player_index: int) -> void:
	if _cake_prompt(player_index).is_empty():
		return
	_cake_out = true
	var player := Player.find(get_tree(), player_index)
	if player != null:
		player.movement_locked = true
	_cake.visible = true
	_cake.scale = Vector3.ONE * 0.01
	_cake.create_tween().set_trans(Tween.TRANS_BACK).tween_property(_cake, "scale", Vector3.ONE, 0.5)
	await get_tree().create_timer(0.7, false).timeout
	for customer in guests:
		if is_instance_valid(customer):
			customer.emote(&"joyful")
	FloatText.pop(self, _origin + Vector3(0.0, 2.2, 0.0), PartyBookings.text("cheer"), Color(1.0, 0.85, 0.3), 64)
	var toast := RegularMemory.voice(String(party.get("host", "")), "party_toast")
	if not toast.is_empty():  # The host says a few words over the cake.
		GameEvents.announce(PartyBookings.text("toast", { "host": PartyBookings.host_name(party), "line": toast }))
	await get_tree().create_timer(1.4, false).timeout
	FloatText.pop(self, _origin + Vector3(0.0, 2.6, 0.0), PartyBookings.text("photo"), Color(1.0, 0.98, 0.92), 52)
	await get_tree().create_timer(0.6, false).timeout
	_flash()
	_pay(player_index)
	await get_tree().create_timer(2.0, false).timeout
	await _send_home()
	if player != null and is_instance_valid(player):
		player.movement_locked = false


func _pay(player_index: int) -> void:
	var dishes: Array = []
	var quality := 0.0
	for customer in guests:
		if is_instance_valid(customer):
			dishes.append(customer.dish)
			quality += customer.served_quality
	quality /= maxf(dishes.size(), 1.0)
	var amount := PartyBookings.bill(dishes, quality)
	GameState.add_money(amount)
	FloatText.pop(self, _origin + Vector3(0.0, 1.8, 0.6), "+$%d" % amount, Color(0.55, 0.95, 0.45), 56)
	GameEvents.announce(PartyBookings.text("paid", { "host": PartyBookings.host_name(party), "amount": amount }))
	var chef := Accounts.id_of(player_index)
	var who: Array = []
	for customer in guests:
		if not is_instance_valid(customer):
			continue
		if customer.is_regular():
			var record: Dictionary = GameState.regulars[customer.regular_id]
			RegularMemory.record_visit(record, customer.served_quality, "", GameClock.now_string(), customer.served_by_account)
			RegularMemory.change_relationship(record, int(_settings.get("friendship", 4)))
			RegularMemory.end_visit(record)
			who.append(customer.regular_id)
		elif customer.is_townsfolk():
			Townsfolk.record_visit(customer.townsfolk_id, chef)
			who.append(customer.townsfolk_id)
	GameState.party_photos.append({ "date": GameState.date, "host": party.get("host", ""), "guests": who })
	if photos != null:
		photos.refresh()
	party["state"] = "done"


# Everyone says goodnight and heads off (down the stairs, out of sight). They
# take their plates down with them, back on the rack: there's no clearing the
# long table, so without this a party used up the kitchen's plates for good.
func _send_home() -> void:
	var sink := get_tree().get_first_node_in_group(Sink.GROUP) as Sink
	for customer in guests:
		if sink != null and is_instance_valid(customer) and customer.served_dish != null:
			sink.add_clean_plate()
	await get_tree().create_timer(0.3, false).timeout
	for customer in guests:
		if is_instance_valid(customer):
			var tween := customer.create_tween()
			tween.tween_property(customer, "scale", Vector3.ONE * 0.01, 0.35)
			tween.tween_callback(customer.queue_free)
	guests.clear()
	await get_tree().create_timer(0.5, false).timeout
	_cake.visible = false


# A camera flash over the views of everyone upstairs.
func _flash() -> void:
	if view_manager == null:
		return
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		var player := node as Player
		if not is_upstairs(player.global_position):
			continue
		var view := view_manager.view_for(player.player_index)
		if view == null:
			continue
		var flash := ColorRect.new()
		flash.color = Color(1.0, 1.0, 1.0, 0.9)
		flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flash.set_anchors_preset(Control.PRESET_FULL_RECT)
		view.add_child(flash)
		var tween := flash.create_tween()
		tween.tween_property(flash, "color:a", 0.0, 0.6)
		tween.tween_callback(flash.queue_free)


func is_upstairs(point: Vector3) -> bool:
	return Vector2(point.x - _origin.x, point.z - _origin.z).length() < 15.0


# --- Up and down ----------------------------------------------------------------

func _stairs_prompt(player_index: int) -> String:
	if customer_manager != null and customer_manager.leading(player_index) != null:
		return ""  # Someone they're seating stays down here: the party room's for party guests.
	return "" if _moving.has(player_index) else PartyBookings.text("go_up")


func _down_prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player != null and player.movement_locked:
		return ""  # Not over the cake.
	return "" if _moving.has(player_index) else PartyBookings.text("go_down")


func _go(player_index: int, up: bool) -> void:
	var player := Player.find(get_tree(), player_index)
	if player == null or _moving.has(player_index) or player.movement_locked:
		return
	_moving[player_index] = true
	player.movement_locked = true
	await _fade(player_index, true)
	if up:
		_place(player, _top_of_stairs(), -PI * 0.5)
	else:
		_place(player, _stairs_bottom() + Vector3(0.45, 0.0, 0.0), PI * 0.5)
	if view_manager != null:
		for _pass in 3:
			var rig := view_manager.rig_for(player_index)
			if rig != null:
				rig.snap()
			await get_tree().process_frame
	await _fade(player_index, false)
	player.movement_locked = false
	_moving.erase(player_index)
	if up and party.is_empty():
		GameEvents.announce(PartyBookings.text("empty"))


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
	var at: Array = _settings.get("stairs", {}).get("bottom", [-0.95, -3.7])
	return Vector3(float(at[0]), 0.0, float(at[1]))


func _top_of_stairs() -> Vector3:
	var at: Array = _settings.get("room", {}).get("stairs", [3.2, 2.1])
	return _origin + Vector3(float(at[0]) - 1.1, 0.0, float(at[1]))


# --- Building -------------------------------------------------------------------

# Up the back wall toward the far wall: steps, a landing, a rail on the room
# side, and an arched door into the wall with balloons and a label.
func _build_stairs() -> void:
	var record: Dictionary = _settings.get("stairs", {})
	var steps := int(record.get("steps", 7))
	var rise := float(record.get("rise", 0.19))
	var run := float(record.get("run", 0.3))
	var width := float(record.get("width", 1.0))
	var landing := float(record.get("landing", 1.1))
	var start := float(record.get("start_x", -0.6))
	var wall := -5.15
	var z := wall + width * 0.5
	var stairs := Node3D.new()
	stairs.name = "PartyStairs"
	var furniture := get_parent().get_node_or_null("Furniture") if get_parent() != null else null
	(furniture if furniture != null else self).add_child.call_deferred(stairs)
	var body := StaticBody3D.new()
	stairs.add_child(body)
	var length := steps * run + landing
	_collide(body, Vector3(start - length * 0.5, 0.6, z), Vector3(length, 1.2, width))
	for i in steps:
		var top := (i + 1) * rise
		var x := start - (i + 0.5) * run
		_box(stairs, Vector3(x, top * 0.5, z), Vector3(run, top, width), WOOD)
		_box(stairs, Vector3(x + run * 0.06, top + 0.012, z), Vector3(run * 1.08, 0.025, width + 0.04), WOOD_DARK)
	var high := steps * rise
	var landing_x := start - steps * run - landing * 0.5
	_box(stairs, Vector3(landing_x, high * 0.5, z), Vector3(landing, high, width), WOOD)
	_box(stairs, Vector3(landing_x, high + 0.012, z), Vector3(landing + 0.04, 0.025, width + 0.04), WOOD_DARK)
	# The rail on the room side, following the steps up.
	var rail_z := wall + width - 0.05
	var posts := steps + 2
	for i in posts:
		var x := start - minf(i * run, steps * run + landing - 0.05)
		var floor_y := minf((floori((start - x) / run) + 1) * rise, high) if i > 0 else 0.0
		_box(stairs, Vector3(x, floor_y + 0.45, rail_z), Vector3(0.05, 0.9, 0.05), WOOD_DARK)
	var from := Vector3(start, 0.95, rail_z)
	var to := Vector3(start - steps * run, high + 0.9, rail_z)
	var rail := _box(stairs, (from + to) * 0.5, Vector3(from.distance_to(to), 0.06, 0.07), WOOD_DARK)
	rail.rotation.z = atan2(to.y - from.y, from.x - to.x) * -1.0
	_box(stairs, Vector3(landing_x, high + 0.9, rail_z), Vector3(landing, 0.06, 0.07), WOOD_DARK)
	# The arched door into the wall above the landing.
	var door_height := minf(2.9 - high, 1.75)
	_box(stairs, Vector3(landing_x, high + door_height * 0.5, wall + 0.03), Vector3(0.82, door_height, 0.04), DOOR_DARK)
	_box(stairs, Vector3(landing_x, high + door_height + 0.04, wall + 0.05), Vector3(0.98, 0.09, 0.06), WOOD)
	_box(stairs, Vector3(landing_x - 0.45, high + door_height * 0.5, wall + 0.05), Vector3(0.08, door_height, 0.06), WOOD)
	_box(stairs, Vector3(landing_x + 0.45, high + door_height * 0.5, wall + 0.05), Vector3(0.08, door_height, 0.06), WOOD)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.8, 0.5)
	glow.light_energy = 0.6
	glow.omni_range = 1.6
	glow.position = Vector3(landing_x, high + 1.0, wall + 0.5)
	stairs.add_child(glow)
	var label := Label3D.new()
	label.text = PartyBookings.text("door_sign")
	label.font_size = 40
	label.outline_size = 10
	label.modulate = Color(1.0, 0.95, 0.85)
	label.outline_modulate = WOOD_DARK
	label.position = Vector3(landing_x, minf(high + door_height + 0.28, 3.0), wall + 0.08)
	stairs.add_child(label)
	for i in 3:
		_balloon(stairs, Vector3(start - 0.05 + (i - 1) * 0.12, 1.25 + i * 0.12, rail_z + 0.05 * i), BALLOONS[i])
	MeshMerge.gather(stairs)
	var spot := Interactable.new()
	spot.name = "Interactable"
	spot.radius = 1.1
	spot.prompt_height = 1.4
	spot.prompt_for_player = _stairs_prompt
	spot.interacted.connect(func(index: int): _go(index, true))
	stairs.add_child(spot)
	spot.position = _stairs_bottom()
	stairs_up = spot


func _build_room() -> void:
	var record: Dictionary = _settings.get("room", {})
	var size: Array = record.get("size", [9.0, 6.4])
	var half := Vector2(float(size[0]), float(size[1])) * 0.5
	var tall := float(record.get("wall_height", 2.8))
	var low := float(record.get("front_wall_height", 0.45))
	_room = Node3D.new()
	_room.name = "Upstairs"
	_room.position = _origin
	add_child(_room)
	var ground := WoodGround.new()
	if ResourceLoader.exists(FLOOR_TEXTURE):
		ground.texture = load(FLOOR_TEXTURE)
	ground.size = half * 2.0
	ground.tile = 1.4
	ground.position = Vector3(0.0, 0.01, 0.0)
	_room.add_child(ground)
	_box(_room, Vector3(0.0, -0.05, 0.0), Vector3(half.x * 2.0 + 0.4, 0.1, half.y * 2.0 + 0.4), WOOD_DARK)
	var body := StaticBody3D.new()
	_room.add_child(body)
	_collide(body, Vector3(0.0, -0.1, 0.0), Vector3(half.x * 2.0 + 0.4, 0.2, half.y * 2.0 + 0.4))  # The floor to stand on.
	# Like the dining room seen from the right: the far wall (-x) and the one on
	# the screen's right (-z) full height, low ones on the camera's side (+x) and
	# the screen's left (+z), so the camera sees in.
	_wall(body, Vector3(-half.x - 0.1, 0.0, 0.0), Vector3(0.2, tall, half.y * 2.0 + 0.4))
	_wall(body, Vector3(0.0, 0.0, -half.y - 0.1), Vector3(half.x * 2.0 + 0.4, tall, 0.2))
	_wall(body, Vector3(0.0, 0.0, half.y + 0.1), Vector3(half.x * 2.0 + 0.4, low, 0.2))
	_wall(body, Vector3(half.x + 0.1, 0.0, 0.0), Vector3(0.2, low, half.y * 2.0 + 0.4))
	_collide(body, Vector3(half.x + 0.1, 1.0, 0.0), Vector3(0.2, 2.0, half.y * 2.0 + 0.4))
	_collide(body, Vector3(0.0, 1.0, half.y + 0.1), Vector3(half.x * 2.0 + 0.4, 2.0, 0.2))
	# Past the low walls: the dark of the stairwell and the floor below, not the sky.
	_box(_room, Vector3(0.0, -0.4, 0.0), Vector3(60.0, 0.1, 60.0), Color(0.24, 0.15, 0.1))
	# Two windows on the far wall, with night or day behind them.
	for z in [-half.y * 0.5, half.y * 0.5]:
		_box(_room, Vector3(-half.x + 0.01, 1.55, z), Vector3(0.04, 1.0, 1.1), Color(0.55, 0.75, 0.9))
		_box(_room, Vector3(-half.x + 0.03, 1.55, z), Vector3(0.04, 1.12, 0.08), WOOD_DARK)
		_box(_room, Vector3(-half.x + 0.03, 1.55, z), Vector3(0.04, 0.08, 1.22), WOOD_DARK)
	_build_table()
	_build_decor(half, tall)
	var board: Dictionary = _settings.get("photos", {})
	photos = PartyPhotos.make(board)
	var spot: Array = board.get("at", [1.0, 1.2])
	photos.position = Vector3(float(spot[0]), float(spot[1]), -half.y + 0.03)
	_room.add_child(photos)
	_build_stairs_down(record)
	_build_cake_table(record)
	for at in [Vector3(-1.5, 2.5, 0.0), Vector3(1.5, 2.5, 0.0)]:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.86, 0.62)
		light.light_energy = 1.1
		light.omni_range = 5.5
		light.position = at
		_room.add_child(light)


func _build_table() -> void:
	var body := StaticBody3D.new()
	_room.add_child(body)
	_collide(body, Vector3(0.0, 0.4, 0.0), Vector3(TABLE_LENGTH, 0.8, TABLE_WIDTH))
	_box(_room, Vector3(0.0, TABLE_HEIGHT - 0.03, 0.0), Vector3(TABLE_LENGTH, 0.06, TABLE_WIDTH), WOOD)
	_box(_room, Vector3(0.0, TABLE_HEIGHT + 0.005, 0.0), Vector3(TABLE_LENGTH + 0.1, 0.02, TABLE_WIDTH + 0.12), CLOTH)
	_box(_room, Vector3(0.0, TABLE_HEIGHT + 0.02, 0.0), Vector3(TABLE_LENGTH - 0.3, 0.012, 0.36), RUNNER)
	for x in [-TABLE_LENGTH * 0.5 + 0.12, TABLE_LENGTH * 0.5 - 0.12]:
		for z in [-TABLE_WIDTH * 0.5 + 0.1, TABLE_WIDTH * 0.5 - 0.1]:
			_box(_room, Vector3(x, (TABLE_HEIGHT - 0.06) * 0.5, z), Vector3(0.08, TABLE_HEIGHT - 0.06, 0.08), WOOD_DARK)
	for x in [-1.2, 0.0, 1.2]:  # Little candles down the runner.
		_box(_room, Vector3(x, TABLE_HEIGHT + 0.09, 0.0), Vector3(0.05, 0.14, 0.05), Color(1.0, 0.97, 0.88))
		var flame := _box(_room, Vector3(x, TABLE_HEIGHT + 0.19, 0.0), Vector3(0.03, 0.05, 0.03), Color(1.0, 0.75, 0.3))
		(flame.material_override as StandardMaterial3D).emission_enabled = true
		(flame.material_override as StandardMaterial3D).emission = Color(1.0, 0.7, 0.3)
	# Eight chairs: three down each side, one at each end. The far end is the host's.
	var spots: Array = [[-END_OUT, 0.0, Vector3.RIGHT]]
	for x in SIDE_CHAIRS:
		spots.append([x, -CHAIR_OUT, Vector3.BACK])
		spots.append([x, CHAIR_OUT, Vector3.FORWARD])
	spots.append([END_OUT, 0.0, Vector3.LEFT])
	for spot in spots:
		var seat := (load(SeatingLayout.CHAIR_SCENE) as PackedScene).instantiate() as Seat
		seat.name = "PartySeat%d" % seats.size()
		var facing: Vector3 = spot[2]
		seat.transform = Transform3D(Basis.looking_at(facing, Vector3.UP, true), Vector3(float(spot[0]), 0.0, float(spot[1])))
		seat.meal_reach = 0.5 if absf(float(spot[1])) > 0.1 else 0.62
		_room.add_child(seat)
		seat.remove_from_group(CustomerManager.SEAT_GROUP)  # Not for walk-ins: party guests only.
		seat.stays_put = true
		seats.append(seat)


func _build_decor(half: Vector2, tall: float) -> void:
	# Bunting across the two tall walls.
	var flags := 0
	for side in [[Vector3(-half.x + 0.06, tall - 0.35, -half.y), Vector3(-half.x + 0.06, tall - 0.35, half.y)],
			[Vector3(-half.x, tall - 0.35, -half.y + 0.06), Vector3(half.x - 0.4, tall - 0.35, -half.y + 0.06)]]:
		var from: Vector3 = side[0]
		var to: Vector3 = side[1]
		var count := int(from.distance_to(to) / 0.45)
		for i in count:
			var at := from.lerp(to, (i + 0.5) / count)
			at.y -= sin(PI * (i + 0.5) / count) * 0.25
			var flag := _box(_room, at, Vector3(0.22, 0.26, 0.22), BUNTING[flags % BUNTING.size()])
			flag.scale = Vector3(1.0, 1.0, 0.08) if absf(to.x - from.x) > absf(to.z - from.z) else Vector3(0.08, 1.0, 1.0)
			flag.rotation.y = 0.0
			flags += 1
	# Balloons in the far corners and by the stairs.
	for corner in [Vector3(-half.x + 0.4, 0.0, -half.y + 0.4), Vector3(-half.x + 0.4, 0.0, half.y - 0.4)]:
		for i in 3:
			_balloon(_room, corner + Vector3((i - 1) * 0.15, 1.5 + i * 0.13, (i % 2) * 0.12), BALLOONS[(i + flags) % BALLOONS.size()])
	# A sideboard under the windows' middle with a vase.
	_box(_room, Vector3(-half.x + 0.3, 0.45, 0.0), Vector3(0.45, 0.9, 1.4), WOOD)
	_box(_room, Vector3(-half.x + 0.3, 1.05, 0.0), Vector3(0.14, 0.3, 0.14), Color(0.45, 0.62, 0.75))
	for i in 3:
		_balloon(_room, Vector3(-half.x + 0.3, 1.25, (i - 1) * 0.1), BUNTING[i], 0.07)


func _build_stairs_down(record: Dictionary) -> void:
	var at: Array = record.get("stairs", [3.2, 2.1])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	var body := StaticBody3D.new()
	_room.add_child(body)
	_collide(body, middle + Vector3(0.0, 0.5, 0.0), Vector3(1.0, 1.0, 1.2))
	_box(_room, middle + Vector3(0.0, 0.015, 0.0), Vector3(0.95, 0.02, 1.15), DOOR_DARK)
	for i in 3:  # The top steps going down.
		_box(_room, middle + Vector3(-0.3 + i * 0.3, 0.02, 0.0), Vector3(0.26, 0.012, 1.05), WOOD)
	for z in [-0.6, 0.6]:  # A rail round the hole.
		_box(_room, middle + Vector3(0.0, 0.45, z), Vector3(1.0, 0.05, 0.05), WOOD_DARK)
		for x in [-0.48, 0.0, 0.48]:
			_box(_room, middle + Vector3(x, 0.22, z), Vector3(0.05, 0.45, 0.05), WOOD_DARK)
	_box(_room, middle + Vector3(0.48, 0.45, 0.0), Vector3(0.05, 0.05, 1.2), WOOD_DARK)
	var spot := Interactable.new()
	spot.name = "Interactable"
	spot.radius = 1.2
	spot.prompt_height = 1.2
	spot.prompt_for_player = _down_prompt
	spot.interacted.connect(func(index: int): _go(index, false))
	_room.add_child(spot)
	spot.position = middle + Vector3(-0.9, 0.0, 0.0)
	stairs_down = spot


func _build_cake_table(record: Dictionary) -> void:
	var at: Array = record.get("cake_table", [-3.3, -2.3])
	var middle := Vector3(float(at[0]), 0.0, float(at[1]))
	var body := StaticBody3D.new()
	_room.add_child(body)
	_collide(body, middle + Vector3(0.0, 0.4, 0.0), Vector3(0.9, 0.8, 0.7))
	_box(_room, middle + Vector3(0.0, 0.74, 0.0), Vector3(0.9, 0.05, 0.7), CLOTH)
	_box(_room, middle + Vector3(0.0, 0.36, 0.0), Vector3(0.75, 0.72, 0.55), WOOD)
	_box(_room, middle + Vector3(0.0, 0.8, 0.0), Vector3(0.36, 0.06, 0.36), Color(0.92, 0.9, 0.86))  # The empty cake stand.
	var spot := Interactable.new()
	spot.name = "CakeSpot"
	spot.radius = 1.3
	spot.prompt_height = 1.3
	spot.prompt_for_player = _cake_prompt
	spot.interacted.connect(_on_cake)
	_room.add_child(spot)
	spot.position = middle + Vector3(0.6, 0.0, 0.6)
	_cake_spot = spot
	# The cake, out on the long table once it's brought.
	_cake = Node3D.new()
	_cake.name = "Cake"
	_cake.position = Vector3(0.0, TABLE_HEIGHT + 0.02, 0.0)
	_cake.visible = false
	_room.add_child(_cake)
	var tiers := [[0.26, 0.16, Color(0.98, 0.93, 0.86)], [0.19, 0.14, Color(0.97, 0.8, 0.84)], [0.12, 0.12, Color(0.98, 0.93, 0.86)]]
	var y := 0.0
	for tier in tiers:
		var mesh := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = tier[0]
		cylinder.bottom_radius = tier[0]
		cylinder.height = tier[1]
		mesh.mesh = cylinder
		mesh.material_override = _material(tier[2])
		mesh.position = Vector3(0.0, y + float(tier[1]) * 0.5, 0.0)
		_cake.add_child(mesh)
		y += float(tier[1])
	for i in 5:
		var angle := TAU * i / 5.0
		_box(_cake, Vector3(cos(angle) * 0.07, y + 0.05, sin(angle) * 0.07), Vector3(0.015, 0.1, 0.015), BUNTING[i])
		var flame := _box(_cake, Vector3(cos(angle) * 0.07, y + 0.12, sin(angle) * 0.07), Vector3(0.02, 0.035, 0.02), Color(1.0, 0.75, 0.3))
		(flame.material_override as StandardMaterial3D).emission_enabled = true
		(flame.material_override as StandardMaterial3D).emission = Color(1.0, 0.7, 0.3)


# --- Pieces ---------------------------------------------------------------------

func _wall(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	_collide(body, at + Vector3(0.0, size.y * 0.5, 0.0), size)
	var low := minf(size.y, 0.9)
	_box(_room, at + Vector3(0.0, low * 0.5, 0.0), Vector3(size.x, low, size.z), WAINSCOT)
	if size.y > low:
		var high := size.y - low
		_box(_room, at + Vector3(0.0, low + high * 0.5, 0.0), Vector3(size.x, high, size.z), PLASTER)
		_box(_room, at + Vector3(0.0, low, 0.0), Vector3(size.x + 0.03, 0.06, size.z + 0.03), WOOD_DARK)


func _collide(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at - body.position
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


func _balloon(parent: Node3D, at: Vector3, color: Color, radius := 0.13) -> void:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.3
	mesh.mesh = sphere
	var material := _material(color)
	material.roughness = 0.35
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	_box(parent, at - Vector3(0.0, radius + 0.35, 0.0), Vector3(0.008, 0.7, 0.008), Color(0.95, 0.95, 0.95))


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material

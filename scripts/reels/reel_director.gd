# ReelDirector: plays a scenario's beats (see ReelScenario) in a running
# restaurant, through the game's own customers, chef and dialogue box, so what's
# recorded is the real thing: real walking, typing and voice blips. Nobody
# presses anything: it moves the box's highlight, picks and walks the chef
# itself. If a beat never finishes it gives up and says which, so a recording
# can't run forever.
class_name ReelDirector
extends Node

signal beat_started(index: int, beat: Dictionary)
signal finished(ok: bool)

const CHEF_START := Vector3(5.0, 0.0, -4.3)  # At the pass, in from the kitchen.
const BACK_LANE_Z := -3.0        # Where the chef walks along the back of the room.
const BESIDE_CUSTOMER := Vector3(0.0, 0.0, 0.9)  # Where the chef stands to talk or serve.
const ARRIVE_FROM := Vector3(2.0, 0.0, 0.0)  # Where the chef is when a serve cuts to them, from...
const ARRIVE_VIA := Vector3(0.9, 0.0, 0.5)   # ...this close to where they'll stand: in from the side of the shot.
const CHEF_ARRIVED := 0.15       # How close to a point counts as there.
const STAND_BY_HER := 1.0       # The apprentice beat: how far beside her the chef stands to talk...
const WALK_IN_FROM := 2.2        # ...and walks in from.
const LEG_SECONDS := 6.0         # A chef still walking one leg after this is stuck.
const BEAT_SECONDS := 30.0       # The longest any beat should take.
const READ_SECONDS := 1.0        # How long to look at the replies before moving (choices "read").
const PICK_SECONDS := 0.6        # How long the highlight stays on a reply before picking it (choices "hold").
const STEP_SECONDS := 0.2        # Per reply as the highlight moves.
const REPLY_HOLD_SECONDS := 1.5  # How long a finished line stays up (line and reaction "hold").
const WIDE_SECONDS := 2.0        # How long the opening shot of the room lasts ("wide_seconds").
const BOX_BOTTOM_GAP := 170      # Keeps the dialogue box above the app's own buttons and caption.
const VISIT_WALK_FROM := Vector3(-6.5, 0.0, 1.0)  # Where the chef comes along the sidewalk from, from the door...
const VISIT_STAND := Vector3(-0.55, 0.0, 0.6)     # ...and where they stand, to the side so they don't hide the regular.
const VISIT_SECONDS := 90.0      # The longest a whole house visit should take.
const COOK_SECONDS := 90.0       # The longest a recipe should take.

const CHEF_NAMES := ["Chef", "Pip", "Juniper", "Bramble"]  # Extra chefs ("chefs" beat).
const JOB_FOV := 64.0            # Across each quarter of the split while the chefs work.

var scenario: Dictionary
var main: Node
var customer: Customer  # The regular.
var _regular_id := ""    # Who "the regular" is now (a "regular" beat switches).
var _job_runs := {}      # Player index -> how many jobs they've been given (a newer one stops an older one).
var _pathers := {}       # Player index -> a ReelService that knows the way round the floor for them.
var _prompts := false    # The "[E] ..." prompts show (the "prompts" beat).

var _customers: CustomerManager
var _chef: Player
var _camera: ReelCamera
var _talking := false
var _asking := {}  # The line whose replies are up (a follow-up, after one that leads to it).
var _failed := false


func play() -> void:
	_regular_id = scenario["regular"]["id"]
	_customers = main.get_node("CustomerManager")
	while Player.find(get_tree(), 0) == null:
		await get_tree().process_frame
	_chef = Player.find(get_tree(), 0)
	var views: ViewManager = main.get_node("Views")
	while views.view_for(0) == null:
		await get_tree().process_frame
	_camera = ReelCamera.new()
	_camera.view = views.view_for(0)
	_camera.chef = _chef
	add_child(_camera)
	_set_the_scene()
	var beats: Array = scenario["beats"]
	for i in beats.size():
		beat_started.emit(i, beats[i])
		await _run(beats[i], i)
		if _failed:
			finished.emit(false)
			return
	finished.emit(true)


func _set_the_scene() -> void:
	GameState.debug_hour_block = scenario.get("hour", "")
	var lighting: String = scenario.get("lighting", scenario["meal"])
	if lighting != scenario["meal"]:
		main.get_node("DayManager")._light(GameState.phase_info(ReelScenario.meal_index(lighting)).get("lighting", {}), 0.0)
	for extra in scenario.get("extras", []):
		_customers.reel_extra(GameData.get_species(extra["species"]), GameData.get_dish(extra["dish"]), extra["table"])
	_chef.global_position = CHEF_START
	_chef.reset_physics_interpolation()
	# Only the story on screen: no HUD, clock or hints, and no "[E] Chat" over things.
	main.get_node("HUD").visible = false
	if scenario.get("messages", false):  # Just the game's messages, on their chalk board at the bottom.
		_show_messages()
	for guide in main.find_children("*", "Guide", true, false):  # No new-chef arrows or walk-through lines.
		guide.process_mode = Node.PROCESS_MODE_DISABLED
		guide.visible = false
	_quiet_chef(_chef)
	if not scenario.get("toon", true):
		_style(false)
	ConversationBox.bottom_gap = BOX_BOTTOM_GAP
	ConversationBox.show_hint = false


func _run(beat: Dictionary, index: int) -> void:
	match beat["do"]:
		"walk_in":
			customer = _customers.reel_walk_in(_regular_id, beat["table"])
			_camera.subject = customer
			get_tree().create_timer(float(scenario.get("wide_seconds", WIDE_SECONDS))).timeout.connect(_camera.glide_to.bind(ReelCamera.Shot.FOLLOW))
			await _until(func(): return customer.state == Customer.State.WAITING_DRINK_ORDER, "%s to sit down" % customer.display_name)
			customer.serve_drink({}, 1.0)  # Straight to ordering.
		"line":
			await _line(beat, index)
		"choices":
			await _choices(beat)
		"reaction":
			await _finish_talking(float(beat.get("hold", REPLY_HOLD_SECONDS)))
		"serve":
			await _serve(beat)
		"drive":
			await _drive(beat)
		"beach":
			_trip().reel_arrive(_chef)
			_camera.cut_to(ReelCamera.Shot.STROLL)
		"walk":
			_camera.glide_to(ReelCamera.Shot.STROLL)
			await _walk_chef(_on_beach(beat["to"]))
		"fish":
			await _fish(beat)
		"visit":
			await _visit(beat)
		"cook":
			await _cook(beat)
		"service", "tidy":
			await _play_it(beat)
		"cafe":
			await _cafe(beat)
		"apprentice":
			await _apprentice(beat)
		"deliver":
			await _deliver(beat)
		"regular":
			_regular_id = beat["id"]
			customer = null
		"camera":
			_camera_beat(beat)
		"style":
			_style(beat["toon"])
		"light":
			_light(beat)
		"date":
			_date(beat)
		"busy":
			_fill_seats(beat)
		"chefs":
			await _add_chefs(int(beat["count"]), float(beat.get("fov", JOB_FOV)))
		"job":
			await _start_job(beat)
		"next_day":
			_next_day()
		"prompts":
			_prompts = beat.get("on", true)
			for node in get_tree().get_nodes_in_group(Player.GROUP):
				_quiet_chef(node)
		"wait":
			await _seconds(float(beat["seconds"]))
	if beat["do"] in ["regular", "camera", "style", "light", "date", "busy", "chefs", "job", "next_day", "prompts"] and beat.has("hold"):
		await _seconds(float(beat["hold"]))


# The game's messages ("A table needs clea— ...oh.") on a chalk board low on
# the screen, like the HUD's, each for a few seconds; the rest of the HUD stays off.
var _only_messages: Array = []  # While not empty, the message board shows only these.


func _show_messages() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.anchor_left = 0.06
	label.anchor_right = 0.94
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_top = -float(BOX_BOTTOM_GAP) + 20.0
	label.offset_bottom = -float(BOX_BOTTOM_GAP) + 90.0
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	UiStyle.chalk_label(label)
	label.add_theme_font_size_override("font_size", 58)
	label.visible = false
	layer.add_child(label)
	var shown := [0]
	GameEvents.message.connect(func(text: String):
		if text.contains(" paid $"):  # The till's own line: not the story.
			return
		if not _only_messages.is_empty() and not text in _only_messages:  # (A beat that wants only its own.)
			return
		label.text = text
		label.visible = true
		shown[0] += 1
		var mine: int = shown[0]
		get_tree().create_timer(3.2).timeout.connect(func():
			if shown[0] == mine:
				label.visible = false))


# No "[E] Chat" over things or name over what they hold, unless prompts are on.
func _quiet_chef(chef: Player) -> void:
	chef.get_node("InteractPrompt").layers = 1 if _prompts else 0
	chef.get_node("HeldItemDisplay/Label").layers = 1 if _prompts else 0


# --- Set shots, looks and the clock -------------------------------------------------

# A set shot (`at` looking at `look`, offsets from `on` if given), easing to
# `to_at`/`to_look` over `seconds`; or `game`: the game's own camera on the chef.
func _camera_beat(beat: Dictionary) -> void:
	var fov := float(beat.get("fov", ReelCamera.FOV))
	if beat.get("shot", "") == "table":  # The conversation shot of the regular, from `distance` and `height`.
		_camera.close_up = false
		_camera.table_distance = float(beat.get("distance", ReelCamera.TABLE_DISTANCE))
		_camera.table_height = float(beat.get("height", ReelCamera.TABLE_HEIGHT))
		_camera.glide_to(ReelCamera.Shot.TABLE)
		_camera.view.rig.camera.fov = fov
		return
	if beat.get("game", false):
		_camera.close_up_fov = fov
		_camera.close_up = true
		_camera.view.rig.snap()
		return
	if beat.has("outside"):  # Outside: the cottage's full front and side walls; inside: the room's low front, side walls left out.
		var camera := _camera.view.rig.camera
		camera.set_cull_mask_value(RestaurantGrounds.TALL_FRONT_LAYER, beat["outside"])
		camera.set_cull_mask_value(RestaurantGrounds.LOW_FRONT_LAYER, not beat["outside"])
		camera.set_cull_mask_value(RestaurantGrounds.SIDE_WALL_LAYER, beat["outside"])
	var on: Node3D = _node_for(String(beat.get("on", "")))
	if on is Player and beat.get("local", false):  # A chef turns their model, not themselves.
		on = (on as Player).visual
	var at := _vec(beat["at"])
	var look := _vec(beat["look"])
	_camera.set_shot(at, look, fov, on, _vec(beat.get("to_at", beat["at"])), _vec(beat.get("to_look", beat["look"])), float(beat.get("seconds", 0.0)), beat.get("local", false))


func _node_for(what: String) -> Node3D:
	if what == "subject":
		return customer
	if what == "chef":
		return _chef
	if what.begins_with("chef:"):
		return Player.find(get_tree(), int(what.trim_prefix("chef:")))
	if what.begins_with("class:"):
		var found := main.find_children("*", what.trim_prefix("class:"), true, false)
		return found.front() as Node3D if not found.is_empty() else null
	if what.begins_with("node:"):
		return main.find_child(what.trim_prefix("node:"), true, false) as Node3D
	return null


func _vec(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


# The art style on or off, as F7 does (see ToonStyle).
func _style(on: bool) -> void:
	for style in main.find_children("*", "ToonStyle", true, false):
		style.enabled = on


# The light of an hour of the day (as After Hours lights it) or of a meal.
func _light(beat: Dictionary) -> void:
	var day: DayManager = main.get_node("DayManager")
	var fade := float(beat.get("fade", 0.0))
	if beat.has("hour"):
		GameState.debug_hour_block = beat["hour"]
		day._light(GameData.day_settings.get("after_hours", {}).get("lighting", {}).get(beat["hour"], {}), fade)
	else:
		day._light(GameState.phase_info(ReelScenario.meal_index(beat["meal"])).get("lighting", {}), fade)


# The clock goes forward to `date`; with `banner`, that day's banner shows as it
# does when the game starts on it (see EventBanner).
func _date(beat: Dictionary) -> void:
	GameClock.pretend_date(beat["date"])
	GameState.date = GameClock.today()
	if beat.get("banner", false):
		var lines: Array = EventCalendar.events_on(GameClock.calendar_date()).map(func(e): return e["banner"])
		if lines.is_empty():
			_fail("nothing on %s to make a banner for" % beat["date"])
			return
		EventBanner.show_text(main, "\n".join(PackedStringArray(lines)))
		for banner in main.find_children("*", "EventBanner", true, false):  # Big enough to read on a phone, like the dialogue.
			banner.scale = Vector2.ONE * ReelCamera.UI_SCALE
			banner.offset.x = ReelPlayer.VIDEO_SIZE.x * 0.5 * (1.0 - ReelCamera.UI_SCALE)


# The next day: everyone's gone home and the clock's a day on.
func _next_day() -> void:
	for record: Dictionary in GameState.regulars.values():  # Whoever's been in was in today, as of tomorrow.
		if record.get("introduced", false):
			record["last_seen"] = GameClock.now_string()
			record["restaurant_name_heard"] = GameState.restaurant_name
	_customers.send_everyone_home()
	_customers._greeting.clear()
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		node.movement_locked = false
		node.interactor.unlock()
	customer = null
	_chef.scripted_move = Vector2.ZERO  # A new day: the chef starts from the beginning again.
	_chef.global_position = CHEF_START
	_chef.reset_physics_interpolation()
	GameClock.pretend_date(Redemption.add_days(GameClock.today(), 1))
	GameState.date = GameClock.today()
	GameState.day_number += 1
	_camera.close_up = false
	_camera.cut_to(ReelCamera.Shot.WIDE)


# Fills free chairs with townsfolk partway through their meal: `count` of them
# (all by default), at `tables` (any) but not `leave`. `arrivals` more walk in
# the door, one every `arrival_gap` seconds, and wait at the host stand.
func _fill_seats(beat: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(scenario.get("title", "")) + 7
	var tables: Array = beat.get("tables", [])
	var leave: Array = beat.get("leave", [])
	var seats := _customers._free_seats().filter(func(s): return s.table != null and (tables.is_empty() or s.table.spot in tables) and not s.table.spot in leave)
	for i in range(seats.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap = seats[i]
		seats[i] = seats[j]
		seats[j] = swap
	var dishes := GameData.dishes.filter(func(d): return d.get("id", "") in GameState.unlocks or d.get("starter", false))
	if dishes.is_empty():
		dishes = GameData.dishes
	for seat in seats.slice(0, int(beat.get("count", seats.size()))):
		_customers.reel_extra_at(GameData.species[rng.randi() % GameData.species.size()], dishes[rng.randi() % dishes.size()], seat)
	var arrivals := int(beat.get("arrivals", 0))
	for i in arrivals:
		get_tree().create_timer(float(beat.get("arrival_gap", 2.5)) * i).timeout.connect(_customers.reel_arrive_walk_in)


# --- More chefs and what they do ------------------------------------------------------

# Chefs 2 to `count` join (each with a look of their own), and the screen splits.
# Every chef's camera is the game's own, framed for a tall quarter.
func _add_chefs(count: int, fov: float) -> void:
	var manager: PlayerManager = main.find_children("*", "PlayerManager", true, false).front()
	var views: ViewManager = main.get_node("Views")
	var presets := Wardrobe.presets()
	for index in range(1, count):
		if Player.find(get_tree(), index) != null:
			continue
		var account := Accounts.create(CHEF_NAMES[index])
		if not presets.is_empty():
			account["appearance"] = presets[(index * 2) % presets.size()]["look"].duplicate(true)
		Accounts.assign(index, account["id"])
		GameState.mark_guided(account["id"])
		GameState.evening_learned[account["id"]] = Guide.EVENING_STEPS.duplicate()
		GameState.birthdays[account["id"]] = ""
		InputSetup.assign_device(index, "pad_%d" % index)
		manager._spawn(index)
	await _until(func(): return range(count).all(func(i): return views.view_for(i) != null and Player.find(get_tree(), i) != null), "the chefs to join")
	for index in count:
		_quiet_chef(Player.find(get_tree(), index))
		if index > 0 and not _game_screen():
			var camera: Camera3D = views.view_for(index).rig.camera
			camera.keep_aspect = Camera3D.KEEP_WIDTH
			camera.fov = fov
	if _game_screen():
		_camera.release()  # Every camera is the game's own, as players have it.
		return
	_camera.close_up_fov = fov
	_camera.close_up = true


# A real game screen ("screen": "game"): the cameras are left to the game.
func _game_screen() -> bool:
	return scenario.get("screen", "") == "game"


# A chef gets on with something while the reel goes on (it isn't waited for):
#   cook: a close-up of `recipe` at `station` (the `which`th of them), played well.
#   walk: along `to` ([x, z] points, round the furniture), holding `carry` (a dish)
#     if given, there and back again while `loop`.
#   ring: to the host stand and ring the bell (the real ring if the bell wants it).
#   stop: stop what they're doing.
func _start_job(beat: Dictionary) -> void:
	var index := int(beat.get("chef", 0))
	var chef := Player.find(get_tree(), index)
	var run := int(_job_runs.get(index, 0)) + 1
	_job_runs[index] = run
	chef.scripted_move = Vector2.ZERO
	match beat["job"]:
		"cook":
			_cook_job(index, beat, run)
		"walk":
			if beat.has("carry"):
				var order := Order.new(null, GameData.get_dish(beat["carry"]))
				chef.set_held_item(CookedDish.new(order, 1.0))
			_walk_job(index, beat["to"], beat.get("loop", false), run)
		"ring":
			_ring_job(index, run)
		"serve":
			if beat.get("wait", false):  # The reel waits for this one (a single chef's scene).
				await _serve_job(index, beat)
			else:
				_serve_job(index, beat)


# A split-screen chef's part of a visit with `regular` (ReelService.serve_seated),
# on their own camera, closer in at the close-ups.
func _serve_job(index: int, beat: Dictionary) -> void:
	var service := ReelService.new()
	service.main = main
	service.chef = Player.find(get_tree(), index)
	service.customers = _customers
	service.camera = _camera
	service.game_camera = _game_screen()
	if service.game_camera:
		pass  # The game frames it, close-ups and all.
	elif get_tree().get_nodes_in_group(Player.GROUP).size() > 1:  # Split screen: its own quarter, closer in at close-ups.
		service.view_camera = (main.get_node("Views") as ViewManager).view_for(index).rig.camera
	else:
		_camera.close_up_fov = float(beat.get("fov", 50.0))
		_camera.close_up = true  # The game's own camera, following the chef.
	service._fov_goal = float(beat.get("fov", JOB_FOV))
	service.beat = beat
	service.regular_id = String(beat["regular"])
	service.mark.connect(func(part): print("MARK chef%d %s %d" % [index, part, Engine.get_process_frames()]); ReelMarkers.mark(String(part) if index == 0 else "chef%d_%s" % [index, part]))
	add_child(service)
	await service.serve_seated()
	if not service.failed.is_empty():
		print("JOB chef%d stopped: %s" % [index, service.failed])
	service.queue_free()


# The close-up, again and again while `repeat` (until another job).
func _cook_job(index: int, beat: Dictionary, run: int) -> void:
	var chef := Player.find(get_tree(), index)
	var station := _station(String(beat.get("station", "stove")), int(beat.get("which", 0)), String(beat.get("table", "kitchen")))
	var dishes := GameData.dishes.filter(func(dish): return dish.get("recipe", "") == beat["recipe"])
	chef.global_position = station.global_position + station.global_transform.basis.z * 0.9
	chef.reset_physics_interpolation()
	if beat.has("close_fov") and not _game_screen():  # A split-screen quarter: closer in, to see the close-up.
		(main.get_node("Views") as ViewManager).view_for(index).rig.camera.fov = float(beat["close_fov"])
	while _job_runs[index] == run:
		if station is Sink and beat.has("dishes"):
			var bin := DishBin.new()
			for i in int(beat["dishes"]):
				bin.dishes.append(DiningTable.PLATE_MODEL)
			chef.set_held_item(bin)
		station.reel_cook(chef, load(ReelScenario.RECIPES + beat["recipe"] + ".tres"), dishes.front() if not dishes.is_empty() else {})
		await _until(func(): return station.session == null, "%s to be cooked" % beat["recipe"], COOK_SECONDS)
		if not beat.get("repeat", false) or _failed:
			return
		await _seconds(0.8)


func _station(kind: String, which: int, table: String) -> Station:
	var stations := main.find_children("*", "CookingStation", true, false).filter(func(s): return s.station_id == kind)
	if kind == "board":
		stations = main.find_children("*", "ChoppingBoard", true, false)
	elif kind == "table":
		stations = main.find_children("*", "DiningTable", true, false).filter(func(t): return t.spot == table)
	elif kind == "sink":
		stations = main.find_children("*", "Sink", true, false)
	return stations[mini(which, stations.size() - 1)]


func _pather(index: int) -> ReelService:
	if not _pathers.has(index):
		var service := ReelService.new()
		service.main = main
		service.chef = Player.find(get_tree(), index)
		service.customers = _customers
		service.camera = _camera
		service.beat = {}
		add_child(service)
		service.set_process(false)
		service._build_grid()
		_pathers[index] = service
	return _pathers[index]


func _walk_job(index: int, points: Array, loop: bool, run: int) -> void:
	var service := _pather(index)
	var way: Array = points.duplicate()
	while true:
		for point in way:
			if _job_runs[index] != run:
				return
			await service._walk_to(Vector3(float(point[0]), 0.0, float(point[1])))
		if not loop:
			return
		way.reverse()


func _ring_job(index: int, run: int) -> void:
	var service := _pather(index)
	var counter := _customers.order_counter
	await service._walk_to(counter.global_position + Vector3(0.0, 0.0, -1.0))
	if _job_runs[index] != run:
		return
	service._face(counter.global_position)
	await _seconds(0.4)
	var day: DayManager = main.get_node("DayManager")
	if day.bell_ready() and day.ring_bell():
		_customers.bell.ring()
	else:
		_customers.bell.ring()


# The chef comes over and they say the line. A line with replies stops with
# them on screen, for the choices beat; any other is said to the end.
func _line(beat: Dictionary, index: int) -> void:
	_camera.glide_to(ReelCamera.Shot.TABLE)
	await _walk_chef(_way_to_customer())
	var line := _line_for(beat, index)
	_asking = line
	_talking = true
	_talk(line)
	if line.has("choices"):
		await _until(func(): return _box() != null and _box().is_choosing(), "the replies to show")
	else:
		await _finish_talking(float(beat.get("hold", REPLY_HOLD_SECONDS)))


func _talk(line: Dictionary) -> void:
	await _customers.reel_talk(_chef, customer, line)
	_talking = false


# The line from their file, with each reply's feeling swapped if its reaction beat
# says so, down through any follow-ups.
func _line_for(beat: Dictionary, index: int) -> Dictionary:
	var line := ReelScenario.find_line(_regular_id, beat["line"]).duplicate(true)
	var beats: Array = scenario["beats"]
	var asking := line
	var next := index + 1
	while asking.has("choices"):
		var choice := ReelScenario.choice_of(asking, beats[next]["pick"])
		if beats[next + 1].has("emotion"):
			choice["emotion"] = beats[next + 1]["emotion"]
		asking = choice.get("then", {})
		next += 2
	return line


func _choices(beat: Dictionary) -> void:
	await _seconds(float(beat.get("read", READ_SECONDS)))
	for stop in beat.get("highlight", []):
		await _move_highlight(stop["tone"])
		await _seconds(float(stop.get("hold", PICK_SECONDS)))
	await _move_highlight(beat["pick"])
	await _seconds(float(beat.get("hold", PICK_SECONDS)))
	_box().pick()
	_asking = ReelScenario.choice_of(_asking, beat["pick"]).get("then", {})


# One reply at a time, the short way round (the list wraps, like the real thing).
func _move_highlight(reply: String) -> void:
	var box := _box()
	var choices := Conversation.choices_of(_asking)
	var target := choices.find(ReelScenario.choice_of(_asking, reply))
	var count := choices.size()
	var down := posmod(target - box.highlighted(), count)
	var step := 1 if down <= count - down else -1
	while box.highlighted() != target:
		box.highlight(posmod(box.highlighted() + step, count))
		if box.highlighted() != target:
			await _seconds(STEP_SECONDS)


# Let each line type out and stay up for `hold` seconds, until the talk is over or
# a follow-up question has its replies up.
func _finish_talking(hold: float) -> void:
	while _talking:
		await _until(func(): return not _talking or (_box() != null and (_box().is_waiting() or _box().is_choosing())), "the line to finish")
		if _failed or not _talking or _box().is_choosing():
			return
		await _seconds(hold)
		_box().move_on()
		await get_tree().process_frame


# A cut to the chef arriving with the plate: no trip to the kitchen and back.
func _serve(beat: Dictionary) -> void:
	var order := _customers.reel_order(customer, GameData.get_dish(beat["dish"]))
	_camera.cut_to(ReelCamera.Shot.SERVE)
	var stand := _stand_beside()
	var way: Array[Vector3] = [stand + ARRIVE_VIA, stand]
	_chef.global_position = way[0] + ARRIVE_FROM
	_chef.reset_physics_interpolation()
	_chef.set_held_item(CookedDish.new(order, float(beat.get("quality", 1.0))))
	await _walk_chef(way)
	_customers.reel_serve(_chef, customer, _chef.held_item)


# A moment by Cheddar's car, the drive with him chatting, then the beach as it fades away.
func _drive(beat: Dictionary) -> void:
	var trip := _trip()
	trip.reel_stage(_chef)
	_camera.cut_to(ReelCamera.Shot.CAR)
	await _seconds(float(scenario.get("wide_seconds", WIDE_SECONDS)))
	await trip.reel_drive(float(beat.get("seconds", 0.0)), beat.get("lines", []))
	_camera.cut_to(ReelCamera.Shot.BEACH)


# Out along the pier to the end, then the whole of fishing, played by the steps
# themselves, with the fish they want on the line. Ends once it's been held up.
func _fish(beat: Dictionary) -> void:
	var beach := _trip().beach
	var spot: FishingSpot = beach.find_children("*", "FishingSpot", true, false).front()
	var way: Array[Vector3] = [beach.to_global(Vector3(0.0, 0.0, Beach.SAND_MIN.y + 1.0)), spot.to_global(Vector3(0.0, 0.0, 0.3))]
	_camera.glide_to(ReelCamera.Shot.STROLL)
	await _walk_chef(way)
	var caught := int(GameState.fish_log.get(beat["fish"], {}).get("caught", 0))
	GameState.forced_fish = beat["fish"]
	_camera.spot = spot
	_camera.glide_to(ReelCamera.Shot.FISHING)
	spot.catch_held.connect(_camera.cut_to.bind(ReelCamera.Shot.CATCH), CONNECT_ONE_SHOT)
	spot.reel_start(_chef)
	await _until(func(): return spot.session == null, "the chef to finish fishing")
	if int(GameState.fish_log.get(beat["fish"], {}).get("caught", 0)) == caught:
		_fail("the %s got away" % beat["fish"])


# Up the path to the regular's door and through the game's own visit: the knock, the
# hello, inside if they're close enough, each of `chat`, then goodbye and back out.
func _visit(beat: Dictionary) -> void:
	var town: Town = main.find_children("*", "Town", true, false).front()
	var house := town.house_of(_regular_id)
	if not house.is_unlocked():
		GameState.unlocks.append(String(house.data["unlock"]))
	var chats: Array = beat.get("chat", [])
	house.reel_lines = {
		"house_greeting": [beat.get("hello", ""), beat.get("inside", "")].filter(func(id): return not id.is_empty()),
		"house_chat": chats.duplicate(),
		"house_farewell": [beat["bye"]] if beat.has("bye") else [],
	}
	_camera.house = house
	_camera.cut_to(ReelCamera.Shot.HOUSE)
	_chef.global_position = house.reel_door() + VISIT_WALK_FROM
	_chef.reset_physics_interpolation()
	var way: Array[Vector3] = [house.reel_door() + VISIT_STAND]
	await _walk_chef(way)
	_camera.glide_to(ReelCamera.Shot.PORCH)
	_chef.visual.rotation.y = PI  # Facing the door.
	house.reel_knock(_chef)
	await _through_visit(house, chats.size())


# Does what a player's presses would until it's over: Chat `chats` times, then Say
# goodbye. The camera cuts while the visit's fade is black.
func _through_visit(house: House, chats: int) -> void:
	var inside := false
	var started := Time.get_ticks_msec()
	while house.is_visiting():
		if house.is_inside() != inside:
			inside = house.is_inside()
			_camera.cut_to(ReelCamera.Shot.ROOM if inside else ReelCamera.Shot.PORCH)
		var box := house.reel_box
		if is_instance_valid(box) and box.is_choosing():
			await _seconds(READ_SECONDS)
			if chats == 0:
				box.highlight(box.last_option())
			await _seconds(PICK_SECONDS)
			box.pick()
			chats -= 1
		elif is_instance_valid(box) and box.is_waiting():
			await _seconds(REPLY_HOLD_SECONDS)
			box.move_on()
		await get_tree().process_frame
		if Time.get_ticks_msec() - started > VISIT_SECONDS * 1000.0:
			_fail("the visit never ended")
			return


# A close-up at the stove (or `station`) from start to finished plate, every step
# playing itself.
func _cook(beat: Dictionary) -> void:
	var wanted: String = beat.get("station", "stove")
	var station := _station(wanted, int(beat.get("which", 0)), String(beat.get("table", "kitchen")))  # Clearing or wiping: the table at beat "table".
	if wanted == "sink" and beat.has("dishes"):  # A fuller bin than the two plates it washes otherwise.
		var bin := DishBin.new()
		for i in int(beat["dishes"]):
			bin.dishes.append(DiningTable.PLATE_MODEL)
		_chef.set_held_item(bin)
	Engine.time_scale = float(beat.get("speed", 1.0))
	_camera.close_up_fov = float(beat.get("fov", ReelCamera.CLOSE_UP_FOV))
	_camera.close_up = true
	var dishes := GameData.dishes.filter(func(dish): return dish.get("recipe", "") == beat["recipe"])
	station.reel_cook(_chef, load(ReelScenario.RECIPES + beat["recipe"] + ".tres"), dishes.front() if not dishes.is_empty() else {})
	_camera.view.rig.snap()
	await _until(func(): return station.session == null, "%s to be cooked" % beat["recipe"], COOK_SECONDS)
	_camera.close_up = false
	Engine.time_scale = 1.0


# The 24-Hour Café at night (Cafe): `settled` night owls already in their seats
# ([{ "id", "activity" }]); the café from the street for `outside_seconds`; then
# in, where `guest` ({ "id", "activity", "drink" }) comes to the counter, the
# chef takes the order, makes the drink at the machine (pull the shot, steam,
# pour, latte art), brings it, and they settle in; then the room for
# `room_seconds`. Wants "phase": "after_hours".
func _cafe(beat: Dictionary) -> void:
	var cafe := Cafe.find(get_tree())
	if cafe == null:
		_fail("no café")
		return
	cafe.debug_open()
	cafe.reel_quiet = true
	cafe.autoplay = true
	for who: Dictionary in beat.get("settled", []):
		cafe.reel_guest(String(who["id"]), String(who.get("activity", "reading")), "", true)
	# From the street: the glowing windows and sign.
	var door := cafe._door.global_position
	var out := _flat(door - cafe._at).normalized()
	var side := out.cross(Vector3.UP)
	ReelMarkers.mark("cafe_outside")
	_camera.set_shot(door + out * 14.0 + side * 3.0 + Vector3.UP * 3.0, door + Vector3.UP * 2.2 - out * 2.0, 60.0, null,
		door + out * 11.0 + side * 1.8 + Vector3.UP * 2.6, door + Vector3.UP * 2.1 - out * 2.0, float(beat.get("outside_seconds", 3.5)))
	await _seconds(float(beat.get("outside_seconds", 3.5)))
	# Inside, by the door; the game's camera follows the chef.
	await cafe.debug_go_inside(0)
	ReelMarkers.mark("cafe_inside")
	_camera.close_up_fov = float(beat.get("fov", 50.0))
	_camera.close_up = true
	_camera.view.rig.snap()
	var wanted: Dictionary = beat.get("guest", {})
	var guest := cafe.reel_guest(String(wanted.get("id", "")), String(wanted.get("activity", "reading")), String(wanted.get("drink", "")))
	if guest.is_empty():
		_fail("no café guest")
		return
	var figure: Node3D = guest["figure"]
	await _until(func(): return guest["state"] == "wait_order", "%s to reach the counter" % guest["name"], 30.0)
	await _walk_chef([figure.global_position + _flat(cafe.room_point(Vector3(0.0, 0.0, 3.0)) - figure.global_position).normalized() * 0.9])
	_face(figure.global_position)
	await _seconds(0.5)
	ReelMarkers.mark("cafe_order")
	cafe._on_guest(0, guest)
	await _seconds(2.0)
	# Round to the machine (behind the counter's open end), then the close-up.
	var machine := cafe._machine.global_position
	await _walk_chef([cafe.room_point(Vector3(Cafe.MACHINE_X, 0.0, Cafe.COUNTER_Z + 1.1))])
	_face(machine)
	await _until(func(): return not cafe._machine_prompt(0).is_empty(), "the drink to make", 10.0)
	ReelMarkers.mark("cafe_drink")
	_camera.close_up_fov = float(beat.get("close_fov", 40.0))
	_camera.view.rig.camera.fov = _camera.close_up_fov
	cafe._on_machine(0)
	await _until(func(): return _chef.held_item is Drink and not _chef.movement_locked, "the drink", 120.0)
	_camera.close_up_fov = float(beat.get("fov", 50.0))
	_camera.view.rig.camera.fov = _camera.close_up_fov
	await _until(func(): return guest["state"] == "waiting", "%s to sit down" % guest["name"], 30.0)
	await _walk_chef([figure.global_position + _flat(cafe.room_point(Vector3(0.0, 0.0, 0.5)) - figure.global_position).normalized() * 0.9])
	_face(figure.global_position)
	await _seconds(0.3)
	ReelMarkers.mark("cafe_serve")
	cafe._on_guest(0, guest)
	await _seconds(float(beat.get("watch", 3.0)))
	# The room: everyone settled in for the night.
	ReelMarkers.mark("cafe_room")
	_camera.close_up = false
	var room_at := cafe.room_point(Vector3(2.9, 2.4, -2.2))
	var room_look := cafe.room_point(Vector3(-2.2, 0.6, 1.2))
	_camera.set_shot(room_at, room_look, 55.0, null, cafe.room_point(Vector3(2.4, 2.1, -1.6)), room_look, float(beat.get("room_seconds", 4.0)))
	await _seconds(float(beat.get("room_seconds", 4.0)))


# Stage 5's apprentice (Apprentice) and her mishaps, one after another
# ("mishaps": [{ "id", "pick", "highlight" }]): each is announced, the chef walks
# over and talks to her, looks the reactions over (kind, playful, straight,
# scold: through `highlight`), picks `pick`, and reads her reply. A mishap with
# "stop": true leaves her reactions up for `hold` seconds and ends there (a
# question for whoever's watching). Markers mishap_<id>, react_<id>.
func _apprentice(beat: Dictionary) -> void:
	await _until(func(): return Apprentice.current != null and Apprentice.current.figure() != null, "the apprentice to be placed", 5.0)
	var her := Apprentice.current
	if her == null or her.figure() == null:
		_fail("no apprentice (stage 5 with \"apprentice\")")
		return
	her.reel_quiet = true
	her._mishap_left = INF
	_only_messages = Apprentice.data().get("mishaps", []).map(func(m): return String(m.get("announce", "")))
	var service := ReelService.new()
	service.main = main
	service.chef = _chef
	service.customers = _customers
	service.camera = _camera
	service.beat = beat
	add_child(service)
	_camera.close_up_fov = float(beat.get("fov", 50.0))
	_camera.close_up = true
	var spot := her.figure().global_position
	# Beside her as the talk's camera sees it (her zoom's yaw), so neither stands
	# in front of the other: whichever side has floor to stand on.
	var yaw := deg_to_rad(her._zoom.yaw_degrees)
	var looking := -Vector3(sin(yaw), 0.0, cos(yaw))
	var side := looking.cross(Vector3.UP).normalized() * float(beat.get("side", 1.0))
	if side.dot(_flat(-spot)) < 0.0:  # On the side toward the middle of the room (not the kitchen's outer wall).
		side = -side
	_chef.global_position = spot + side * WALK_IN_FROM
	_chef.reset_physics_interpolation()
	_face(spot)
	_camera.view.rig.snap()
	await _seconds(float(beat.get("first_wait", 1.0)))
	for m: Dictionary in beat.get("mishaps", []):
		var id := String(m.get("id", ""))
		ReelMarkers.mark("mishap_" + id)
		her.start_mishap(id)
		await _seconds(float(m.get("wait", 1.6)))
		await _walk_chef([spot + side * STAND_BY_HER], 0.4)
		_face(spot)
		await _seconds(0.3)
		her._talk(0)
		if beat.get("two_shot", true):  # Over the chef's shoulder, on her face (she turns to the chef).
			await _seconds(0.05)
			var back := _flat(_chef.global_position - spot).normalized()
			var across := back.cross(Vector3.UP)
			_camera.close_up = false
			for wheel in main.find_children("*", "TicketWheel", true, false):  # (Between the camera and her.)
				wheel.visible = false
			_camera.set_shot(_chef.global_position + back * 2.0 - across * 1.4 + Vector3.UP * 2.3, (spot + _chef.global_position) * 0.5 - back * 0.25 + Vector3.UP * 0.7, float(beat.get("talk_fov", 40.0)))
		await _until(func(): return service._box() != null and service._box().is_choosing(), "her reactions", 20.0)
		var box := service._box()
		if m.get("stop", false):
			await _seconds(float(m.get("hold", 4.0)))
			break
		await _seconds(float(m.get("read", 1.6)))
		for tone in m.get("highlight", []):
			await service._highlight(box, Apprentice.REACTIONS.find(tone))
			await _seconds(0.7)
		await service._highlight(box, Apprentice.REACTIONS.find(String(m.get("pick", "kind"))))
		await _seconds(0.6)
		ReelMarkers.mark("react_" + id)
		await service._press()
		await _until(func(): return service._box() != null and service._box().is_waiting(), "her reply", 15.0)
		await _seconds(clampf(0.7 + String(service._box()._plain).length() * 0.03, 1.4, 3.6))
		await service._press()
		await _until(func(): return service._box() == null and not _chef.movement_locked, "the talk to end", 10.0)
		if beat.get("two_shot", true):
			_camera.close_up = true
			_camera.view.rig.snap()
			for wheel in main.find_children("*", "TicketWheel", true, false):
				wheel.visible = true
		await _seconds(0.4)
		await _walk_chef([spot + side * (WALK_IN_FROM - 0.4)], 0.4)
		await _seconds(float(m.get("after", 0.5)))
	service.queue_free()
	_only_messages = []


# A co-op delivery (DeliveryCar, DeliveryDrive with a navigator): both chefs
# hop in the loaded cart, then the drive, the navigator's view with the note on
# the top half and the driver's on the bottom. `route` is the note's turns
# ([{ "way", "style", "landmark", "side" }], ids from data/navigator.json);
# `presses` what the driver does at each crossroads in turn: "left", "right",
# "straight" or "ok" (what the note means; the rest are "ok"). The doorstep
# fills the screen, then `door_seconds` of it and that's the end. Markers
# deliver_cart, deliver_drive, deliver_crossroads (each), deliver_wrong, deliver_door.
func _deliver(beat: Dictionary) -> void:
	await _until(func(): return not main.find_children("*", "DeliveryCar", true, false).is_empty(), "the delivery cart", 5.0)
	if _failed:
		return
	var car: DeliveryCar = main.find_children("*", "DeliveryCar", true, false).front()
	var friend := Accounts.create(String(beat.get("friend", CHEF_NAMES[3])))
	var presets := Wardrobe.presets()
	if not presets.is_empty():
		friend["appearance"] = presets[int(beat.get("friend_look", 1)) % presets.size()]["look"].duplicate(true)
	Accounts.assign(1, friend["id"])
	var record: Dictionary = GameState.regulars[_regular_id]
	var caller := { "kind": "regular", "id": _regular_id, "name": record["name"], "species": "", "regular_id": _regular_id }
	var dish := GameData.get_dish(beat["dish"]) if beat.has("dish") else GameData.random_dish()
	var bag := TakeoutBag.of_dish(CookedDish.new(Order.new(null, dish, caller), 1.0))
	car.loaded.append(bag)
	car._refresh_bags()
	# The two of them walk up, one to each side.
	var passenger := ChefModel.new()
	passenger.height = _chef.visual.height if "height" in _chef.visual else 1.5
	main.add_child(passenger)
	passenger.apply_appearance(Accounts.appearance_of(1))
	var at := car.global_transform
	_chef.global_position = _flat(at * Vector3(-3.0, 0.0, 0.7))
	_chef.reset_physics_interpolation()
	var from := _flat(at * Vector3(3.0, 0.0, 0.7))
	var to := _flat(at * Vector3(1.35, 0.0, 0.7))
	passenger.global_position = from
	passenger.rotation.y = atan2(to.x - from.x, to.z - from.z)
	_camera.close_up = false
	var cart_seconds := float(beat.get("cart_seconds", 3.0))
	_camera.set_shot(at * Vector3(-1.6, 2.2, 7.6), at * Vector3(0.0, 0.9, 0.0), 54.0, null, at * Vector3(-0.8, 2.0, 6.6), at * Vector3(0.0, 1.0, 0.0), cart_seconds)
	ReelMarkers.mark("deliver_cart")
	create_tween().tween_property(passenger, "global_position", to, cart_seconds * 0.6)
	_face(car.global_position)
	await create_tween().tween_property(_chef, "global_position", _flat(at * Vector3(-1.35, 0.0, 0.7)), cart_seconds * 0.6).finished
	_face(car.global_position)
	await _seconds(cart_seconds * 0.4)
	# The drive.
	var drive := DeliveryDrive.new()
	drive.player_index = 0
	drive.navigator = 1
	drive.bags = [bag]
	drive.route = beat["route"]
	drive.town_seed = int(beat.get("town_seed", 7))
	add_child(drive)
	var half := Vector2(ReelPlayer.VIDEO_SIZE.x, ReelPlayer.VIDEO_SIZE.y / 2.0)
	drive._viewport.size = Vector2i(half)
	var game_fov := drive._camera.fov
	drive._camera.fov = float(beat.get("drive_fov", 74.0))  # A narrower picture than the game's: wider, so the corners show.
	_half_screen(drive._nav_display, 0.0, half)
	_half_screen(drive._display, half.y, half)
	drive._list.visible = false
	drive._prompt.add_theme_font_size_override("font_size", 28)  # Up out of the captions' way (they go just below).
	drive._prompt.position.y -= 32.0
	drive._hint.visible = false
	for label: Label in [drive._prompt, drive._nav_prompt]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = half.x / ReelCamera.UI_SCALE - 40.0
	await drive.shown
	passenger.queue_free()
	car.loaded.clear()
	ReelMarkers.mark("deliver_drive")
	var presses: Array = beat.get("presses", [])
	var ways := { "left": -1, "straight": 0, "right": 1 }
	var crossroads := 0
	var left := float(beat.get("drive_seconds", 60.0))  # (Never forever, should the route go wrong.)
	while not drive._stopping:
		if not drive._listening:
			await get_tree().process_frame
			left -= get_process_delta_time()
			if left <= 0.0:
				_fail("the drive never reached the house")
				return
			continue
		ReelMarkers.mark("deliver_crossroads")
		var want := drive._nav_want
		var press := String(presses[crossroads]) if crossroads < presses.size() else "ok"
		var going: int = ways.get(press, want)
		crossroads += 1
		var here := drive._next_middle  # (Straight on, the next crossroads starts listening in the same frame.)
		while drive._listening and drive._next_middle == here and left > 0.0:
			if drive._to_go < float(beat.get("press_at", 15.0)):
				drive._pressed = going
			await get_tree().process_frame
			left -= get_process_delta_time()
		if going != want:
			ReelMarkers.mark("deliver_wrong")
	# Pulled up: once it's dark, the doorstep gets the whole screen.
	await _until(func(): return drive._fade.color.a >= 0.99, "the house", 20.0)
	drive._nav_display.visible = false
	drive._prompt.visible = false
	drive._viewport.size = ReelPlayer.VIDEO_SIZE
	drive._camera.fov = game_fov
	_half_screen(drive._display, 0.0, Vector2(ReelPlayer.VIDEO_SIZE))
	ReelMarkers.mark("deliver_door")
	await _seconds(float(beat.get("door_seconds", 7.0)))


# One of the drive's displays, `size` pixels of the video from `top` down, its words big enough for a phone.
func _half_screen(display: Control, top: float, size: Vector2) -> void:
	display.set_anchors_preset(Control.PRESET_TOP_LEFT)
	display.scale = Vector2.ONE * ReelCamera.UI_SCALE
	display.size = size / ReelCamera.UI_SCALE
	display.position = Vector2(0.0, top)


func _face(point: Vector3) -> void:
	var to := _flat(point - _chef.global_position)
	if to.length() > 0.01:
		_chef.visual.rotation.y = atan2(to.x, to.z)


# The chef plays it like a person would (see ReelService): a whole visit from the
# door to the bill, or tidying a table. Prints a MARK line with the frame number
# as each part starts, for cutting the video up.
func _play_it(beat: Dictionary) -> void:
	var service := ReelService.new()
	service.main = main
	service.chef = _chef
	service.customers = _customers
	service.camera = _camera
	service.beat = beat
	service.regular_id = _regular_id
	service.mark.connect(func(part): print("MARK %s %d" % [part, Engine.get_process_frames()]); ReelMarkers.mark(String(part)))
	add_child(service)
	if beat["do"] == "service":
		await service.serve_regular()
		customer = service.customer
	else:
		await service.tidy()
	service.queue_free()
	if not service.failed.is_empty():
		_fail(service.failed)


func _trip() -> CarTrip:
	return main.find_children("*", "CarTrip", true, false).front()


# Beach coordinates ([x, z] each) as points in the world.
func _on_beach(points: Array) -> Array[Vector3]:
	var way: Array[Vector3] = []
	for point in points:
		way.append(_trip().beach.to_global(Vector3(float(point[0]), 0.0, float(point[1]))))
	return way


# From the pass: along the back, down the aisle beside their chair, and up to them.
func _way_to_customer() -> Array[Vector3]:
	var stand := _stand_beside()
	var aisle: float = customer.seat.approach_point.global_position.x
	var points: Array[Vector3] = [Vector3(aisle, 0.0, BACK_LANE_Z), Vector3(aisle, 0.0, stand.z), Vector3(stand.x, 0.0, stand.z)]
	return points


# Where the chef stands to talk or serve: beside the customer (BESIDE_CUSTOMER), or,
# if a table or chair is there (a turned table, like stage 1's corner one), the
# floor spot by their chair that they stepped in from.
func _stand_beside() -> Vector3:
	var stand := customer.global_position + BESIDE_CUSTOMER
	stand.y = 0.0
	var probe := PhysicsShapeQueryParameters3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.3
	probe.shape = shape
	probe.transform = Transform3D(Basis(), stand + Vector3(0.0, 0.6, 0.0))
	probe.collide_with_areas = false
	var blocked := false
	for hit in _chef.get_world_3d().direct_space_state.intersect_shape(probe, 8):
		var body: Object = hit.get("collider")
		if body is StaticBody3D:
			blocked = true
			break
	if blocked and customer.seat != null:
		stand = customer.seat.approach_point.global_position
		stand.y = 0.0
	return stand


# The chef walks `points` as if a player were steering, then faces the customer.
# `near_enough`: stopped short by a counter within this of the point is fine, not stuck.
func _walk_chef(points: Array[Vector3], near_enough := 0.0) -> void:
	for point in points:
		var left := LEG_SECONDS
		while _flat(point - _chef.global_position).length() > CHEF_ARRIVED:
			var to := _flat(point - _chef.global_position).normalized()
			_chef.scripted_move = Vector2(to.x, to.z)
			await get_tree().physics_frame
			left -= get_physics_process_delta_time()
			if left <= 0.0 or (near_enough > 0.0 and _flat(point - _chef.global_position).length() <= near_enough and _chef.get_real_velocity().length() < 0.05):
				if _flat(point - _chef.global_position).length() > near_enough:
					_fail("the chef got stuck on the way to %s, at %s" % [point, _chef.global_position])
				break
		if _failed:
			break
	_chef.scripted_move = Vector2.ZERO
	if customer != null:
		var to_them := _flat(customer.global_position - _chef.global_position)
		_chef.visual.rotation.y = atan2(to_them.x, to_them.z)


func _flat(offset: Vector3) -> Vector3:
	return Vector3(offset.x, 0.0, offset.z)


func _box() -> ConversationBox:
	return _customers.reel_box


func _seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(done: Callable, waiting_for: String, seconds := BEAT_SECONDS) -> void:
	var left := seconds
	while not done.call():
		await get_tree().process_frame
		left -= get_process_delta_time()
		if left <= 0.0:
			_fail("gave up waiting for %s" % waiting_for)
			return


func _fail(reason: String) -> void:
	_failed = true
	push_error("Reel stopped: " + reason)

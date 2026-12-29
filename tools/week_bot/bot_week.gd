extends Node

# The week bot (see README.md). One restaurant day per run, played by
# following the Guide's arrow like a new player: opening, every meal, closing,
# the summary and shop, then a while of after hours. Run through run_day.sh or
# run_week.sh, which carry the TEST save from day to day (never the real one).
# Logs and screenshots go to the folder in the WEEK_BOT_OUT environment
# variable (else user://week_bot/). Args: --day=N (the clock is set N-1 days
# ahead, like changing the console's date), --speed=2 (game speed),
# --seconds=1500 (most game seconds for the day), --after=120 (game seconds of
# after hours), --photos (store photos, see store_photos()).
# Light on memory: at most MAX_SHOTS screenshots, at key moments only.

var OUT := ""
const MAX_SHOTS := 12
var driver := false
var t := 0.0
var shots := 0
var log_lines := PackedStringArray()
var presses := 0
var last_hint := ""
var last_box := ""
var stuck := 0.0
var last_progress := 0.0
var day := 1
var seconds := 1500.0
var after := 120.0
var main: Node
var chef: Player
var guide: Guide
var cm: CustomerManager
var day_tag := ""
var step_title := ""
var step_began := 0.0
var stuck_shot := false
var last_branch := ""  # Which part of play_step ran last (for a STUCK note).
var slow_noted := false
var players := 1          # --players=N: co-op, every chef played at once.
var chefs_state := {}     # See _state().
var looping: Array[int] = []
var evening_only := false  # --evening: straight to after hours (stages 4 and 5 in a few minutes).
var playing := false      # The chefs past the first keep playing while true.
# --photos: candidate store screenshots (PhotoMode: frozen, no UI) from fixed
# angles whenever the restaurant's busy, plus each close-up the first time it's
# played (with its UI: that's the game). Saved as photo_*.png, not counted in MAX_SHOTS.
var photos := false
var photo_next := 0.0
var photo_sets := 0
var closeups_shot := {}
const PHOTO_SETS := 5          # Busy moments per day...
const PHOTO_GAP := 140.0       # ...this many game seconds apart...
const PHOTO_BUSY := 3          # ...with at least this many customers in.
const PHOTO_ANGLES := [
	# [name, camera, look at, field of view]
	["dining", Vector3(5.5, 4.3, 3.6), Vector3(-2.5, 0.3, -2.5), 55.0],
	["dining_back", Vector3(-5.5, 2.6, 4.0), Vector3(2.0, 0.8, -4.5), 55.0],
	["kitchen", Vector3(6.8, 2.9, -5.6), Vector3(2.2, 0.4, -9.6), 52.0],
	["fireplace", Vector3(-3.6, 1.7, -0.8), Vector3(-6.0, 0.9, -4.6), 55.0],
	["overhead", Vector3(8.5, 8.0, 1.0), Vector3(-1.0, 0.0, -3.0), 50.0],
	["low_tables", Vector3(1.8, 1.25, 2.6), Vector3(-3.5, 0.8, -2.0), 50.0],
]


# The same message over and over: the arrow's asking for something that can't be
# done (a stall the STUCK watch misses, as each message counts as progress).
var _said_last := ""
var _said_times := 0
func _on_message(text: String) -> void:
	_said_times = _said_times + 1 if text == _said_last else 1
	_said_last = text
	if _said_times <= 10:
		note("MSG " + text)
	elif _said_times % 100 == 11:
		note("STUCK? the same message %d times: %s  Step: '%s'" % [_said_times, text, last_hint])


func note(text: String) -> void:
	var line := "[%6.1f] %s" % [t, text]
	print(line)
	log_lines.append(line)
	last_progress = t
	if log_lines.size() % 50 == 0:  # Saved as it goes, so a run cut short still leaves its log.
		var f := FileAccess.open(OUT + day_tag + "_log.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(log_lines))


func find_all(root: Node, test: Callable, out: Array) -> Array:
	if test.call(root):
		out.append(root)
	for child in root.get_children():
		find_all(child, test, out)
	return out


func shot(name: String) -> void:
	if shots >= MAX_SHOTS:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "%s_%02d_%s.png" % [day_tag, shots, name.validate_filename().left(30)])
	shots += 1


func tick(s: float) -> void:
	await get_tree().create_timer(s, true, false, false).timeout  # Game time (scaled).


func _process(delta: float) -> void:
	if driver:
		t += delta  # Game seconds (scaled), however many chefs are waiting on what.


# Each chef's own bookkeeping (in co-op every chef plays at once).
func _state(p: int) -> Dictionary:
	if not chefs_state.has(p):
		chefs_state[p] = { "hint": "", "box": "", "stuck": 0.0, "step": "", "began": 0.0, "slow": false }
	return chefs_state[p]


# Player p's interact (or another action), pressed and let go. Player 0 uses
# the real E key; the others their own actions (they're on gamepads).
func press(p: int, action := "interact") -> void:
	if p == 0 and action == "interact":
		await key(KEY_E)
		return
	presses += 1
	for down in [true, false]:
		await hold(p, down, action)
		await get_tree().physics_frame
		await get_tree().physics_frame


func hold(p: int, down: bool, action := "interact") -> void:
	if p == 0 and action == "interact":
		await hold_key(KEY_E, down)
		return
	var event := InputEventAction.new()
	event.action = InputSetup.action_name(p, action)
	event.pressed = down
	Input.parse_input_event(event)
	await get_tree().process_frame


# Co-op: chefs 2 to `players` join like the debug panel's "Add player", each on a
# gamepad slot with a test account, and each starts following their own arrow.
func _join_chefs() -> void:
	var manager: PlayerManager = find_all(main, func(n): return n is PlayerManager, []).front()
	for index in range(1, players):
		if Player.find(get_tree(), index) == null:
			var account := Accounts.find_by_name("Co-op chef %d" % (index + 1))
			if account.is_empty():
				account = Accounts.create("Co-op chef %d" % (index + 1))
			Accounts.assign(index, account["id"])
			GameState.birthdays[account["id"]] = GameState.birthdays.get(account["id"], "")
			InputSetup.assign_device(index, "pad_%d" % index)
			manager._spawn(index)
			note("CO-OP chef %d joined (%s)" % [index + 1, account["id"]])
		if not index in looping:
			looping.append(index)
			_chef_loop(index)


func _chef_loop(p: int) -> void:
	while playing:
		await tick(0.3)
		if is_instance_valid(main) and get_tree().current_scene == main and Player.find(get_tree(), p) != null:
			await play_step(p)
	looping.erase(p)


func key(code: Key) -> void:
	presses += 1
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame
		await get_tree().physics_frame
		await get_tree().physics_frame


func hold_key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	await get_tree().process_frame


func _ready() -> void:
	PlayerManager.joining_open = false  # Only the chefs the bot adds (a real gamepad's stray press once joined a Player 2 and stalled a run).
	if not driver:
		var d: Node = get_script().new()
		d.driver = true
		d.name = "Driver"
		get_tree().root.add_child.call_deferred(d)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var speed := 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--day="):
			day = int(a.get_slice("=", 1))
		if a.begins_with("--speed="):
			speed = float(a.get_slice("=", 1))
		if a.begins_with("--seconds="):
			seconds = float(a.get_slice("=", 1))
		if a.begins_with("--players="):
			players = clampi(int(a.get_slice("=", 1)), 1, InputSetup.MAX_PLAYERS)
		if a == "--evening":
			evening_only = true
		if a == "--photos":
			photos = true
		if a.begins_with("--after="):
			after = float(a.get_slice("=", 1))
	OUT = OS.get_environment("WEEK_BOT_OUT").replace("\\", "/")
	if OUT.is_empty():
		OUT = ProjectSettings.globalize_path("user://week_bot/")
	if not OUT.ends_with("/"):
		OUT += "/"
	day_tag = "d%d" % day
	DirAccess.make_dir_recursive_absolute(OUT)
	for f in DirAccess.get_files_at(OUT):
		if f.begins_with(day_tag + "_") and not f.ends_with("_raw.txt"):  # (The raw output is being written right now.)
			DirAccess.remove_absolute(OUT + f)
	GameClock.set_offset_days(day - 1)
	Engine.time_scale = speed
	note("DAY RUN %d  speed x%.1f  date %s (%s)" % [day, speed, GameClock.today(), GameClock.weekday_id()])
	GameEvents.message.connect(_on_message)
	get_tree().change_scene_to_file.call_deferred("res://scenes/intro/logo_splash.tscn")
	while t < 80.0 and not _in_restaurant():
		await tick(0.5)
		await intro_step()
	note("in the restaurant: game day %d  money $%d  stars %d  phase %s" % [GameState.day_number, GameState.money, GameState.stars, DayCycle.phase_name()])
	_grab_nodes()
	DeliveryDrive.test_autopilot = true  # The van's drives steer themselves (the talks at the doors are pressed through).
	Settings.guide_always = true  # The "Guide arrow" setting: the arrow stays on after the tutorial.
	if players > 1:
		playing = true
		_join_chefs()
		await tick(1.5)
		_check_views()
	await shot("morning")
	note("RATING " + Rating.page_text().replace("\n", " / "))
	if evening_only:
		cm.send_everyone_home()
		cm.accepting_customers = false
		DayCycle.force(DayCycle.Phase.AFTER_HOURS)
		await tick(2.5)
		for i in 10:  # (The makeover's picker, on a first stage 5 day.)
			await play_step()
			await tick(0.3)
		await after_hours()
	# The day: follow the arrow until the summary screen.
	while not evening_only and t < seconds and not _summary_open():
		await tick(0.3)
		if not is_instance_valid(main) or get_tree().current_scene != main:  # A new scene (opening up the new day).
			await tick(1.0)
			if _in_restaurant():
				_grab_nodes()
				note("scene reloaded: phase %s" % DayCycle.phase_name())
				if players > 1:
					_join_chefs()
			continue
		await play_step()
		await _maybe_photos()
		if t - last_progress > 90.0:
			note("STUCK? 90s with nothing happening. Step: '%s'  phase %s  %s" % [last_hint, DayCycle.phase_name(), ArrivalPacing.debug_line(cm.status()) if DayCycle.is_open() else ""])
			note("   " + _stuck_detail())
			if not stuck_shot:
				stuck_shot = true
				await shot("stuck")
	if evening_only:
		pass
	elif _summary_open():
		await do_summary()
		await after_hours()
	else:
		note("OUT OF TIME before closing (phase %s)" % DayCycle.phase_name())
		await shot("out_of_time")
	playing = false
	SaveGame.save_game()
	note("END OF RUN: game day %d  money $%d  stars %d  menu %d  community %d  decor %d  presses %d" % [GameState.day_number, GameState.money, GameState.stars, Rating.menu_size(), Rating.community(), Decor.score(), presses])
	var f := FileAccess.open(OUT + day_tag + "_log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	Engine.time_scale = 1.0
	get_tree().quit()


# Co-op: one view per chef, side by side or in a grid, none of them empty or overlapping.
# What's holding the first chef, for a STUCK note.
func _stuck_detail() -> String:
	var me := Player.find(get_tree(), 0)
	if me == null:
		return "no chef"
	var step: Dictionary = guide.steps.get(0, {})
	var target: Interactable = step.get("target")
	var focused := me.interactor.focused
	var parts := PackedStringArray([
		"at (%.1f, %.1f)" % [me.global_position.x, me.global_position.z],
		"locked %s" % me.movement_locked,
		"holding %s" % (me.held_item.display_name() if me.held_item != null and me.held_item.has_method("display_name") else str(me.held_item)),
		"phone %s" % me.on_phone,
		"talking %s" % me.in_conversation(),
		"boxes %d" % get_tree().get_nodes_in_group(ConversationBox.GROUP).size(),
		"sessions %d" % find_all(main, func(n): return n is CookSession, []).size(),
		"focused %s" % (focused.get_parent().name if focused != null else "none"),
		"target %s" % (target.get_parent().name if target != null and is_instance_valid(target) else "none"),
		"blocked %s" % me._interact_blocked,
		"last %s" % last_branch,
	])
	if target != null and is_instance_valid(target) and target.get_parent() is DiningTable:
		var table := target.get_parent() as DiningTable
		parts.append("table session %s helper %s working %s dishes %d spills %d prompt '%s' enabled %s" % [
			table.session != null, table.helper != null, table.helper_working, table.dishes.size(), table.spills.size(), table._prompt_for(0), target.enabled])
	return "  ".join(parts)


func _check_views() -> void:
	var views: ViewManager = find_all(main, func(n): return n is ViewManager, []).front()
	var rects := []
	for index in InputSetup.active_players():
		var view = views.view_for(index)
		if view != null and not view.visible:
			continue  # Merged into another chef's view (the hybrid camera).
		if view == null:
			note("CO-OP PROBLEM: chef %d has no view" % (index + 1))
			continue
		rects.append(Rect2(view.global_position, view.size))
	note("CO-OP views: %s (window %s)" % [str(rects), get_viewport().get_visible_rect().size])
	for i in rects.size():
		if rects[i].size.x < 50 or rects[i].size.y < 50:
			note("CO-OP PROBLEM: view %d is tiny %s" % [i + 1, rects[i]])
		for j in range(i + 1, rects.size()):
			if rects[i].intersection(rects[j]).get_area() > 4.0:
				note("CO-OP PROBLEM: views %d and %d overlap" % [i + 1, j + 1])


func _grab_nodes() -> void:
	main = get_tree().current_scene
	guide = find_all(main, func(n): return n is Guide, []).front()
	cm = find_all(main, func(n): return n is CustomerManager, []).front()


func _in_restaurant() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.name == "Main" and not get_tree().paused and Player.find(get_tree(), 0) != null


func intro_step() -> void:
	var root := get_tree().root
	var edits := find_all(root, func(n): return n is LineEdit and n.is_visible_in_tree() and n.editable, [])
	if not edits.is_empty() and edits[0].text.is_empty():
		edits[0].text = "Sunny Spoon" if String(get_tree().current_scene.name) == "StreetIntro" else "Robin"
		edits[0].text_changed.emit(edits[0].text)
		edits[0].text_submitted.emit(edits[0].text)
		return
	for b in find_all(root, func(n): return n is Button and n.is_visible_in_tree() and not n.disabled and ("played" in n.text or n.text in ["Paint the sign", "Open the restaurant", "Done", "OK", "I'd rather not say"]), []):
		note("intro: pressed '%s'" % b.text.replace("\n", " "))
		b.pressed.emit()
		return
	if not get_tree().get_nodes_in_group(ConversationBox.GROUP).is_empty():
		var text := box_text()
		if text != last_box:
			last_box = text
			note("BOX " + text)
		await key(KEY_E)
		return
	var scene := get_tree().current_scene
	if scene != null and scene.name in ["LogoSplash", "StreetIntro"]:
		await key(KEY_ENTER)


func box_text(p := -1) -> String:
	var parts := PackedStringArray()
	for box in get_tree().get_nodes_in_group(ConversationBox.GROUP).filter(func(b): return p < 0 or b.player_index == p):
		for n in find_all(box, func(n): return (n is Label or n is RichTextLabel) and n.is_visible_in_tree(), []):
			var text: String = n.get_parsed_text() if n is RichTextLabel else n.text
			if not text.strip_edges().is_empty() and not text.begins_with("Hold [") and not text.begins_with("[E]"):
				parts.append(text.strip_edges().replace("\n", " / "))
	return " | ".join(parts)


func _summary_screen() -> Node:
	for n in find_all(get_tree().root, func(n): return n.get_script() != null and String(n.get_script().resource_path).ends_with("summary_screen.gd"), []):
		return n
	return null


func _summary_open() -> bool:
	var s := _summary_screen()
	return s != null and s.visible


# One move for chef p: answer their dialogue box, pour, let a close-up play,
# clip tickets, or go where their arrow points and press.
func play_step(p := 0) -> void:
	var me := Player.find(get_tree(), p)
	if me == null:
		return
	if p == 0:
		chef = me
	var s := _state(p)
	var who := "" if p == 0 else "P%d " % (p + 1)
	var boxes := get_tree().get_nodes_in_group(ConversationBox.GROUP).filter(func(b): return b.player_index == p and not b.is_queued_for_deletion())
	if not boxes.is_empty():
		var text := box_text(p)
		if text != s["box"]:
			s["box"] = text
			note(who + "BOX " + text)
			await tick(1.0)  # Reading time.
		last_branch = "box"
		await press(p)
		return
	s["box"] = ""
	for station in find_all(main, func(n): return n is DrinkStation and n._pourer == me, []):
		last_branch = "pour " + station.name
		await pour_step(station, p)
		return
	var session := find_all(main, func(n): return n is CookSession and n.player == me, [])
	if not session.is_empty():
		last_branch = "cook"
		cook_step(session[0], p)
		return
	if not String(s["step"]).is_empty():
		note("%s   cook step '%s' took %.1fs" % [who, s["step"], t - s["began"]])
		s["step"] = ""
	for wheel in find_all(main, func(n): return n is TicketWheel and n._clipper == me, []):
		last_branch = "wheel"
		await wheel_step(wheel, p)
		return
	if get_tree().paused:
		if p != 0:
			return  # Menus are the first chef's to deal with.
		var buttons := find_all(get_tree().root, func(n): return n is Button and n.is_visible_in_tree() and not n.disabled, [])
		note("PAUSED with buttons " + str(buttons.map(func(b): return b.text.replace("\n", " ").left(40))))
		await shot("paused")
		for word in ["Continue", "Close", "Done", "OK", "Keep going", "I'd rather not say"]:  # The last: the birthday question.
			for b in buttons:
				if b.text.begins_with(word):
					b.pressed.emit()
					return
		await key(KEY_ESCAPE)
		return
	var picker := find_all(get_tree().root, func(n): return n is MakeoverPicker, []) if p == 0 and GameState.makeover.is_empty() and me.movement_locked else []
	if not picker.is_empty():  # Stage 5's makeover: any look will do.
		await shot("makeover")
		note("MAKEOVER picked " + String(Makeover.keys()[0]))
		picker[0]._choose(Makeover.keys()[0])
		await tick(1.0)
		return
	var step: Dictionary = guide.steps.get(p, {})
	var hint := String(step.get("hint", ""))
	var k := String(step.get("key", ""))
	if hint != s["hint"]:
		note("%sSTEP %s   (%s)   [%s]" % [who, hint, k, ArrivalPacing.debug_line(cm.status()) if DayCycle.is_open() else DayCycle.phase_name()])
		s["hint"] = hint
		if p == 0:
			last_hint = hint
		if k in ["ring_bell", "open_up"] and p == 0:
			await shot(k)
	if me.on_phone:  # An app order up on the phone: accept it.
		last_branch = "phone"
		await tick(1.0)
		await press(p)
		return
	if p != 0 and k == "evening_shop":
		return  # The shop and summary are the first chef's (they shop in do_summary); others would reopen it.
	if step.has("button") and not me.movement_locked:  # E.g. the phone button for an app order.
		await press(p, step["button"])
		await tick(0.5)
		return
	var target: Interactable = step.get("target")
	if k == "lead" and _up_to_the_roof(me):
		target = Rooftop.current.stairs_up
	if target == null or not is_instance_valid(target) or me.movement_locked:
		last_branch = "no target" if target == null or not is_instance_valid(target) else "locked"
		return
	if _busy_for(target, me):
		# Every stove (or the oven) is in use, so the guide points at one to wait
		# by (Guide._free). It shows nobody else a prompt until it's free, which
		# isn't being stuck: just stand by.
		if s.get("waiting", "") != target.get_parent().name:
			s["waiting"] = target.get_parent().name
			s["waited_from"] = t
			s["wait_flagged"] = false
			note("%swaits for %s (in use)" % [who, s["waiting"]])
		elif t - s["waited_from"] > 120.0 and not s["wait_flagged"]:  # No dish takes this long: it may never come free.
			s["wait_flagged"] = true
			note("STUCK? %swaiting over 120s for %s" % [who, s["waiting"]])
		last_branch = "waiting for " + s["waiting"]
		s["stuck"] = 0.0
		return
	if not String(s.get("waiting", "")).is_empty():
		note("%s   waited %.1fs for %s" % [who, t - s["waited_from"], s["waiting"]])
		s["waiting"] = ""
	last_branch = "go to " + target.get_parent().name
	var to := target.global_position
	var from := me.global_position
	var away := Vector3(from.x - to.x, 0.0, from.z - to.z)
	if away.length() < 0.05:
		away = Vector3(0, 0, 1)
	if away.length() > 0.95 or me.interactor.focused != target:
		me.global_position = Vector3(to.x, from.y, to.z) + away.normalized() * 0.8
		me.reset_physics_interpolation()
		await get_tree().physics_frame
		await get_tree().physics_frame
	if me.interactor.focused != target:
		# Something else nearer took the focus (a chair beside a table): walk
		# round it, like a player would, until the target is the one in focus.
		for dist in [0.8, 0.6, 1.0]:
			for i in 8:
				var dir := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
				me.global_position = Vector3(to.x, from.y, to.z) + dir * dist
				me.reset_physics_interpolation()
				await get_tree().physics_frame
				await get_tree().physics_frame
				if me.interactor.focused == target:
					break
			if me.interactor.focused == target:
				break
	if me.interactor.focused == target:
		last_branch += ": pressed"
		await press(p)
		s["stuck"] = 0.0
	else:
		s["stuck"] += 0.3
		if s["stuck"] > 3.0 and not k.ends_with("_wait"):
			note("%scan't reach %s (focused %s)" % [who, target.get_parent().name, me.interactor.focused.get_parent().name if me.interactor.focused else "nothing"])
			s["stuck"] = -6.0
			me.global_position = Vector3(to.x, from.y, to.z) - away.normalized() * 0.8


# Friday and Saturday dinners at stage 5: every other guest is led up to the
# roof while a table's free there (the arrow only knows the nearest table).
var _led := {}  # Customer id -> whether they go up.
func _up_to_the_roof(me: Player) -> bool:
	var guest := cm.leading(me.player_index)
	if guest == null or not Rooftop.dining_now() or Rooftop.is_up(me.global_position):
		return false
	if not cm._tables().any(func(table): return Rooftop.is_up(table.global_position) and table.can_seat(me.player_index)):
		return false
	var id := guest.get_instance_id()
	if not _led.has(id):
		_led[id] = _led.size() % 2 == 0
		if _led[id]:
			note("ROOF %s goes up" % guest.display_name)
	return _led[id]


# A stove or oven someone else is cooking at (a close-up or the stir game).
static func _busy_for(target: Interactable, me: Player) -> bool:
	var station := target.get_parent() as CookingStation
	if station == null:
		return false
	return station.session != null or (station.minigame != null and station._cook != me)


# At a drink machine: along to the right tap, hold interact until the fill line,
# let go, then the marshmallows if it has them.
func pour_step(station: DrinkStation, p := 0) -> void:
	match station.next_move():
		"left", "right":
			var way := "move_" + station.next_move()
			await hold(p, true, way)
			await get_tree().create_timer(0.08, true, false, false).timeout
			await hold(p, false, way)
			await get_tree().create_timer(0.1, true, false, false).timeout
		"top":
			await hold(p, true)
			presses += 1
			await get_tree().create_timer(0.1, true, false, false).timeout
			await hold(p, false)
		"pour":
			presses += 1
			await hold(p, true)
			var held := 0.0
			while station._pour != DrinkStation.Pour.NONE and station._fill < DrinkStation.LINE - 0.02 and held < 8.0:
				await get_tree().process_frame
				held += get_process_delta_time()
			await hold(p, false)
			note("%s   poured %s to %.2f in %.1fs" % ["" if p == 0 else "P%d" % (p + 1), station._pour_drink.get("name", "?"), station._fill, held])
		_:
			await hold(p, false)
			await tick(0.2)


# A cooking close-up plays itself (scripted input); just note each step's time.
func cook_step(session: CookSession, p := 0) -> void:
	var s := _state(p)
	var who := "" if p == 0 else "P%d " % (p + 1)
	if not session.input.scripted:
		session.input.scripted = true
		note("%sCLOSE-UP %s" % [who, session.recipe.display_name if session.recipe else "?"])
	var title := String(session.current.title) if session.current != null else "(between steps)"
	if title != s["step"]:
		if not String(s["step"]).is_empty():
			note("%s   cook step '%s' took %.1fs" % [who, s["step"], t - s["began"]])
		s["step"] = title
		s["began"] = t
		s["slow"] = false
	elif t - s["began"] > 20.0 and not s["slow"]:  # A step that won't finish: what it's doing, to see why.
		s["slow"] = true
		note("%s   SLOW STEP '%s' (%s): held %s  cursor %s  status '%s'" % [who, title, session.current.get_script().resource_path.get_file() if session.current else "-", session.input.held, session.input.cursor, session._status + ("  | " + session.current.debug_state() if session.current != null and session.current.has_method("debug_state") else "")])
	elif t - s["began"] > 45.0 and session.current != null and not session.current.done:  # Still stuck: skip it, so one glitch doesn't eat the day.
		note("%s   FROZEN STEP '%s' skipped after 45s (scored 0.5)%s" % [who, title, "  | " + session.current.debug_state() if session.current.has_method("debug_state") else ""])
		session.current.finish(0.5)


# Clipping tickets: press interact as an empty clip comes to the front.
func wheel_step(wheel: TicketWheel, p := 0) -> void:
	var me := Player.find(get_tree(), p)
	var waited := 0.0
	while wheel._clipper == me and waited < 15.0:
		var front := wheel._front_clip()
		if not wheel._tickets.has(front) and absf(wheel._front_offset(front)) < wheel.front_window * 0.6:
			await press(p)
		await get_tree().process_frame
		waited += get_process_delta_time()


# The summary: what it says, the star progress, then shopping like a new player
# (the Ticket Rail, then the cheapest new dishes and drinks, then a bit of decor,
# then upgrades), placing decor where the decorating rules allow, and out for
# the evening.
func do_summary() -> void:
	var screen := _summary_screen()
	await tick(1.0)
	note("SUMMARY " + String(screen.title_label.text) + " / " + String(screen.body_label.text).replace("\n", " / "))
	if is_instance_valid(screen._letter):  # A star today: the Guild's letter (StageFlow) is on top.
		note("LETTER " + " / ".join(StageFlow.letter_paragraphs()).replace("\n", " "))
		await shot("star_letter")
		screen._letter.queue_free()
		screen._letter = null
	await shot("summary")
	note("RATING " + Rating.page_text().replace("\n", " / "))
	GameEvents.done("shop")  # As if the Shop page were opened (it teaches the evening walk-through, for everyone).
	note("SHOP money $%d" % GameState.money)
	var bought := PackedStringArray()
	if GameData.in_stock("ticket_rail") and GameState.buy_upgrade("ticket_rail"):
		bought.append("upgrade Ticket Rail ($40)")
	var stage := Stages.next()  # The renovation first: the big thing to save toward.
	if Stages.why_not(stage).is_empty() and GameState.buy_stage():
		bought.append("renovation %s ($%d)" % [stage.get("name", "?"), int(stage.get("fee", 0))])
	# Open to buy but not yet affordable: save for it like a player would, buying nothing else.
	var saving: bool = not stage.is_empty() and bool(stage.get("built", false)) and GameState.stars >= int(stage.get("stars", 99)) \
		and GameState.stage_building <= GameState.stage and GameState.money < int(stage.get("fee", 0))
	if saving:
		note("SAVING for the %s renovation: $%d of $%d" % [stage.get("name", "?"), GameState.money, int(stage.get("fee", 0))])
	var spent := not saving
	while spent:
		spent = false
		var menu := []
		for d in GameData.shop_dishes():
			if not GameData.is_unlocked(d["id"]) and GameData.in_stock(d["id"]):
				menu.append([int(d.get("unlock_cost", 999)), "dish", d])
		for d in GameData.drinks:
			if d.get("unlock", "") == "upgrade" and not GameData.is_unlocked(d["id"]) and GameData.in_stock(d["id"]):
				menu.append([int(d.get("unlock_cost", 999)), "drink", d])
		var decor := []
		for item in Decor.stock():
			var have := int(GameState.decor_stored.get(item["id"], 0)) + GameState.decor_placed.filter(func(p): return p["id"] == item["id"]).size()
			if have == 0 and int(item.get("price", 0)) > 0:
				decor.append([int(item["price"]), "decor", item])
		var upgrades := []
		for u in GameData.upgrades:
			if not GameState.has_upgrade(u["id"]) and GameData.in_stock(u["id"]):
				upgrades.append([int(u["price"]), "upgrade", u])
		for group in [menu, decor, upgrades]:
			group.sort_custom(func(a, b): return a[0] < b[0])
			if not group.is_empty() and group[0][0] <= GameState.money:
				var pick: Array = group[0]
				var ok := false
				match pick[1]:
					"dish":
						ok = GameState.buy_dish(pick[2]["id"])
					"drink":
						ok = GameState.buy_drink(pick[2]["id"])
					"decor":
						ok = GameState.buy_decor(pick[2]["id"])
					"upgrade":
						ok = GameState.buy_upgrade(pick[2]["id"])
				if ok:
					bought.append("%s %s ($%d)" % [pick[1], pick[2].get("name", pick[2]["id"]), pick[0]])
					spent = true
					break
	note("BOUGHT " + (", ".join(bought) if not bought.is_empty() else "nothing") + "  -> $%d left" % GameState.money)
	_place_decor()
	note("after shopping: menu %d  decor %d  community %d" % [Rating.menu_size(), Decor.score(), Rating.community()])
	screen.next_button.pressed.emit()
	await tick(1.5)


func _place_decor() -> void:
	var cell := float(Decor.settings()["grid"]["cell"])
	var gap := float(Decor.settings().get("station_gap", 0.6))
	var stations := find_all(main, func(n): return n is Station, []).map(func(s): return Vector2(s.global_position.x, s.global_position.z))
	for id in GameState.decor_stored.keys():
		while int(GameState.decor_stored.get(id, 0)) > 0:
			var item := Decor.get_item(id)
			var placed := false
			if item.get("kind", "floor") == "wall":
				var room := get_tree().get_first_node_in_group(DecorRoom.GROUP) as DecorRoom
				var y: float = DecorWalls.HEIGHTS[DecorWalls.START_HEIGHT]
				for wall in (DecorWalls.walls() if room != null else []):
					var along: float = wall["lo"]
					while along <= float(wall["hi"]) and not placed:
						if room.walls.fits(id, wall, along, y):
							var at := DecorWalls.point(wall, along, y)
							GameState.decor_place(id, at.x, at.z, int(wall["turn"]), -1, String(wall["name"]), y)
							room.refresh()
							placed = true
						along += 0.25
					if placed:
						break
			else:
				var cells := Decor.grid_cells()
				for cz in cells.y:
					for cx in cells.x:
						if placed:
							break
						var at := Decor.snap(item, Decor.grid_origin() + Vector2(cx + 0.5, cz + 0.5) * cell, 0)
						if Decor.fits(item, at, 0) and stations.all(func(s): return s.distance_to(at) > gap + 0.5):
							GameState.decor_place(id, at.x, at.y, 0, -1)
							placed = true
			if not placed:
				note("decor: no room for %s" % id)
				break
			note("decor: placed %s" % id)


# After hours: what there is to do (every prompt on offer), then the arrow for
# a while (night calls and deliveries come through the phone).
func after_hours() -> void:
	await tick(2.0)
	_grab_nodes()
	note("AFTER HOURS phase %s" % DayCycle.phase_name())
	await shot("after_hours")
	if photos:
		await store_photos("evening")
	var offers := {}
	for n in find_all(main, func(n): return n is Interactable, []):
		var p := String(n.prompt_for(0))
		if not p.is_empty():
			offers["%s (%s)" % [p, n.get_parent().name]] = true
	note("ON OFFER: " + ", ".join(offers.keys()))
	await evening_tour()
	var began := t
	last_hint = ""
	while t - began < after:
		await tick(0.3)
		await play_step()
	note("after hours done (%s)" % DayCycle.phase_name())
	await shot("night")
	if photos:
		await store_photos("night")


# Stages 4 and 5 after hours: whatever's on tonight, like a player who goes and
# has a look at all of it. The class and the TV show, cooking for them by the
# arrow; the party room; the roof (everyone up there, the telescope); the café
# (taking orders, making them, a chat). Each says how it went ("TOUR ...").
func evening_tour() -> void:
	var lesson := main.find_child("CookingClass", true, false) as CookingClass
	if lesson != null and lesson.interactable.enabled:
		await _cook_for("class", lesson.interactable, func(): return CookingClass.done_today())
	var show := main.find_child("TvShow", true, false) as TvShow
	if show != null and show.interactable.enabled:
		await _cook_for("tv", show.interactable, func(): return TvShow.done_today())
	var pip := main.find_child("Apprentice", true, false) as Apprentice
	if pip != null:
		await _visit_all("apprentice", pip)
	var room := main.find_child("PartyRoom", true, false) as PartyRoom
	if room != null:
		await _use(room.stairs_up)
		await tick(1.5)
		note("TOUR party room: upstairs %s" % room.is_upstairs(chef.global_position))
		await shot("party_room")
		await _use(room.stairs_down)
		await tick(1.5)
	var roof := main.find_child("Rooftop", true, false) as Rooftop
	if roof != null:
		await _use(roof.stairs_up)
		await tick(1.5)
		note("TOUR roof: up there %s, friends %s" % [Rooftop.is_up(chef.global_position), ", ".join(roof.friends)])
		await shot("roof")
		await _visit_all("roof", roof)
		await _use(roof.stairs_down)
		await tick(1.5)
	var cafe := Cafe.find(get_tree())
	if cafe != null and Cafe.is_open():
		await _cafe_shift(cafe, 90.0 if evening_only else 180.0)
	note("TOUR done, chef at %s" % chef.global_position)


# Start it, then by the arrow till it's done (or four minutes).
func _cook_for(what: String, spot: Interactable, done: Callable) -> void:
	note("TOUR %s: '%s'" % [what, spot.prompt_for(0)])
	await shot(what)
	var money := GameState.money
	var pressed := await _use(spot)
	var began := t
	while t - began < 240.0 and not done.call():
		await tick(0.3)
		await play_step()
	await _settle()
	note("TOUR %s: %s in %.0fs, $%d (started %s)" % [what, "done" if done.call() else "NOT DONE", t - began, GameState.money - money, pressed])


# Everything under `place` with something to say to the chef, once each.
func _visit_all(what: String, place: Node) -> void:
	for spot: Interactable in find_all(place, func(n): return n is Interactable and n.enabled, []):
		if not is_instance_valid(spot) or String(spot.name) == "Interactable" and what == "roof" and spot in [place.stairs_up, place.stairs_down]:
			continue
		var prompt := spot.prompt_for(0)
		if prompt.is_empty() or spot.global_position.distance_to(chef.global_position) > 60.0:
			continue
		note("TOUR %s: '%s'%s" % [what, prompt, "" if await _use(spot) else "  CAN'T USE IT"])
		await tick(0.5)
		await _settle()


# An evening at the café: `long` seconds of whatever's wanted most.
func _cafe_shift(cafe: Cafe, long: float) -> void:
	await _use(cafe._door)
	await tick(2.0)
	note("TOUR café: inside %s" % cafe.is_inside(chef))
	var served := int(GameState.cafe.get("served", 0))
	var money := GameState.money
	var came := {}
	var chats := 0
	var began := t
	var shot_taken := false
	while t - began < long:
		await tick(0.3)
		if chef.movement_locked or chef.in_conversation():
			await play_step()
			continue
		for guest in cafe.guests():
			came[String(guest["name"])] = true
		if not shot_taken and cafe.guests().size() >= 3:
			shot_taken = true
			await shot("cafe")
		var next: Interactable = null
		var idle: Interactable = null
		for guest in cafe.guests():
			if chef.held_item != null and guest["state"] == "waiting" and not cafe._need_for(guest, chef.held_item).is_empty():
				next = guest["talk"]
			elif chef.held_item == null and guest["state"] == "wait_order":
				next = guest["talk"]
			elif chef.held_item == null and guest["state"] == "staying" and not guest["chatted"]:
				idle = guest["talk"]
		if next == null and chef.held_item == null:
			var pastry := cafe._next_need("pastry")
			if not cafe._next_need("drink").is_empty():
				next = cafe._machine
			elif not cafe._next_need("pastry", true).is_empty():
				next = cafe._case
			elif not pastry.is_empty():
				next = cafe._oven
			else:
				next = idle
				chats += 1 if idle != null else 0
		if next != null and not await _use(next):
			note("TOUR café: CAN'T USE '%s'" % next.prompt_for(0))
	await _settle()
	note("TOUR café: %d served, $%d, %d chats, came: %s, holding %s" % [int(GameState.cafe.get("served", 0)) - served, GameState.money - money, chats, ", ".join(PackedStringArray(came.keys())), chef.held_item])
	await _use(cafe._exit)
	await tick(2.0)
	note("TOUR café: back out %s" % not cafe.is_inside(chef))


# Through any talk or close-up that's open.
func _settle() -> void:
	var began := t
	while t - began < 90.0 and (chef.movement_locked or chef.in_conversation()):
		await play_step()
		await tick(0.3)


# Stand by a thing and press the button at it. False if its prompt never came up.
func _use(spot: Interactable) -> bool:
	if spot == null or not is_instance_valid(spot):
		return false
	await _settle()
	for dist in [0.7, 0.4, 1.0]:
		for i in 8:
			var dir := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
			if not is_instance_valid(spot):
				return false
			chef.global_position = Vector3(spot.global_position.x, chef.global_position.y, spot.global_position.z) + dir * dist
			chef.reset_physics_interpolation()
			await get_tree().physics_frame
			await get_tree().physics_frame
			if is_instance_valid(spot) and chef.interactor.focused == spot:
				await press(0)
				await tick(0.3)
				return true
	return false


# --photos: a busy moment, or a close-up not shot yet today.
func _maybe_photos() -> void:
	if not photos or not is_instance_valid(main) or not is_instance_valid(cm):
		return
	var session := find_all(main, func(n): return n is CookSession and n.player == chef, [])
	if not session.is_empty() and session[0].recipe != null:
		var recipe_name: String = session[0].recipe.resource_path.get_file().get_basename()
		if not closeups_shot.has(recipe_name) and t - float(closeups_shot.get("_last", -99.0)) > 1.0:
			closeups_shot[recipe_name] = true
			closeups_shot["_last"] = t
			await tick(4.0)  # Into the step, not the zoom.
			await photo("closeup_%s_game" % recipe_name)
			PhotoMode.set_active(true, true, false)  # Just the close-up's own screen.
			await get_tree().process_frame
			await photo("closeup_" + recipe_name)
			PhotoMode.set_active(false)
	if DayCycle.is_open() and photo_sets < PHOTO_SETS and t >= photo_next and cm.customers_left() >= PHOTO_BUSY:
		photo_sets += 1
		photo_next = t + PHOTO_GAP
		await store_photos("busy%d" % photo_sets)


# The game as it looks (HUD and all), then frozen with no UI from each of
# PHOTO_ANGLES and from the chef's own camera.
func store_photos(tag: String) -> void:
	await photo(tag + "_game")
	PhotoMode.set_active(true, false, false)
	await get_tree().process_frame
	var camera: Camera3D = PhotoMode._camera
	if camera == null:
		PhotoMode.set_active(false)
		return
	var fov := camera.fov
	await photo(tag + "_clean")  # The game camera, no UI.
	for angle in PHOTO_ANGLES:
		camera.fov = angle[3]
		PhotoMode.frame(angle[1], angle[2])
		await get_tree().process_frame
		await photo("%s_%s" % [tag, angle[0]])
	camera.fov = fov
	PhotoMode.set_active(false)
	note("PHOTOS %s (%d customers in, phase %s)" % [tag, cm.customers_left() if is_instance_valid(cm) else 0, DayCycle.phase_name()])


func photo(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "%s_photo_%s.png" % [day_tag, name.validate_filename()])

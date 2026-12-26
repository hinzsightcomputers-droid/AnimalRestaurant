extends Node

# The busser (Staff, Busser) in the real game: hires them, sees them walk in,
# makes two tables messy, and checks they clear, wipe and wash it all (plates
# back on the rack, bins back by the sink) without a chef lifting a finger;
# that a chef washing up comes first; that they keep off a table a chef is at;
# then that they head home and are paid at the end of the day.
# Run with APPDATA pointing at a copy of a save with an account (the week
# bot's state works), SHOTS=<folder> for pictures (not headless):
#   godot --resolution 1280x720 res://tools/staff_check.tscn

const SPEED := 3.0  # Game speed while waiting on them.

var main: Node
var failures := 0
var _shots := OS.get_environment("SHOTS")


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	get_tree().paused = false
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	if not DayCycle.is_open():
		day.skip_to(DayCycle.Phase.MEAL, 0)
		await get_tree().create_timer(3.0).timeout
		await _pick_accounts()
		main = get_tree().root.find_children("Main", "", true, false).front() if main == null or not is_instance_valid(main) else main
	print("STAFF  phase: %s" % DayCycle.phase_name())
	var customers: CustomerManager = get_tree().root.find_children("*", "CustomerManager", true, false).front()
	customers.accepting_customers = false
	customers.send_everyone_home()
	var player := Player.find(get_tree(), 0)
	var sink := get_tree().get_first_node_in_group(Sink.GROUP) as Sink
	var tables := _tables()
	for table in tables:  # A clean start.
		table.dishes.clear()
		table.spills.clear()
		table.cleanliness_changed.emit(table)
	player.global_position = sink.global_position + Vector3(4.0, 0.0, 3.0)  # Out of the way.
	player.reset_physics_interpolation()
	# Not hired to start with (the save may have them from an earlier run):
	# otherwise they're already in, never "come in", and aren't paid. Nor anyone else.
	for id in GameData.staff:
		GameState.upgrades.erase(id)
	GameState.upgrades_changed.emit()
	for helper in get_tree().get_nodes_in_group(Staff.GROUP):
		helper.free()
	Staff.today.clear()

	# Hire them: in they come.
	GameState.upgrades.erase("busser")
	GameState.upgrades.append("busser")
	GameState.upgrades_changed.emit()
	await get_tree().create_timer(0.5).timeout
	var busser := get_tree().get_first_node_in_group(Staff.GROUP) as Busser
	_check("hired: the busser comes in", busser != null)
	if busser == null:
		_finish()
		return
	_check("hired staff counted for pacing", ArrivalPacing.staff_count() == 1)
	Engine.time_scale = SPEED
	# Settled at their resting spot (not the moment they're in the door, before
	# they've looked round and set off for the sink).
	await _until(func(): return busser.job in [Busser.Job.NONE, Busser.Job.TO_REST] and busser._path.is_empty() \
		and _flat(busser.global_position - busser._rest_spot(sink)) < 0.7, 30.0)
	_check("walked in through the door", busser.global_position.distance_to(customers.door_point.global_position) > 1.0)
	await _shot_of(busser, "staff_waiting.png")
	_check("waiting near the sink (%.2f m from its front)" % _flat(busser.global_position - busser._at_sink(sink)), _flat(busser.global_position - busser._at_sink(sink)) < 2.0)

	# Two messy tables: four dirty plates.
	var plates_before := sink.plates
	var bins_before := sink.bins_here
	var messy := tables.slice(0, 2)
	var dirtied := 0
	for table in messy:
		for seat in get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP):
			if seat is Seat and seat.table == table:
				table.make_dirty(seat.meal_position(), {})
				dirtied += 1
	_check("tables messy", messy.all(func(t): return not t.is_clean()))
	await _until(func(): return busser.bin != null, 30.0)
	_check("took a bin from the sink", busser.bin != null and sink.bins_here == bins_before - 1)
	await _until(func(): return busser.job == Busser.Job.CLEAR, 30.0)
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.5).timeout
	await _shot_of(busser, "staff_clearing.png")
	_check("a table they're at waits for them (no chef prompt)", busser._table != null and busser._table._prompt_for(0) == "")
	Engine.time_scale = SPEED
	await _until(func(): return messy.all(func(t): return t.is_clean()), 90.0)
	_check("both tables cleared and wiped", messy.all(func(t): return t.is_clean()))
	await _until(func(): return busser.job == Busser.Job.WASH, 40.0)
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.4).timeout
	_check("the tap runs and the sink starts filling", sink._staff_stream != null and sink._staff_stream.visible and sink._tap_sound.playing)
	await _until(func(): return sink.helper_ready(), 10.0)
	_check("the sink fills up before the dishes go in", sink.helper_ready() and sink._staff_water.visible and not sink._staff_stream.visible)
	await get_tree().create_timer(0.6).timeout
	_check("scrubbing sounds while washing", busser._scrub.playing)
	await _shot_of(busser, "staff_washing.png")
	_check("washing at the front of the sink (%.2f m off)" % _flat(busser.global_position - busser._at_sink(sink)), _flat(busser.global_position - busser._at_sink(sink)) < 0.6)
	Engine.time_scale = SPEED
	await _until(func(): return busser.bin == null, 60.0)
	_check("washed up: %d plates back on the rack" % dirtied, sink.plates == plates_before + dirtied)
	_check("bin back by the sink", sink.bins_here == bins_before)
	Engine.time_scale = 1.0
	_check("the plug's pulled: the water drains", sink._fill < 1.0 and sink._drain_sound.playing)
	await get_tree().create_timer(2.0).timeout
	_check("drained away", not sink._staff_water.visible)
	Engine.time_scale = SPEED
	var record: Dictionary = Staff.today.get("busser", {})
	_check("today's count: 2 cleared, 2 wiped, %d washed (%s)" % [dirtied, record], int(record.get("cleared", 0)) == 2 and int(record.get("wiped", 0)) == 2 and int(record.get("washed", 0)) == dirtied)

	# A chef washing comes first: the busser waits while their close-up's on.
	var table: DiningTable = messy[0]
	for seat in get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP):
		if seat is Seat and seat.table == table:
			table.make_dirty(seat.meal_position(), {})
	await _until(func(): return busser.job == Busser.Job.WASH and busser._path.is_empty(), 60.0)
	var chef_bin := DishBin.new()
	chef_bin.dishes.append(DiningTable.PLATE_MODEL)
	player.global_position = sink.global_position + sink.global_basis.z * 0.8
	player.set_held_item(chef_bin)
	sink._open_closeup(player, chef_bin)
	var held := busser.bin.dishes.size() if busser.bin != null else -1
	await get_tree().create_timer(6.0).timeout
	_check("busser waits while a chef washes", busser.bin != null and busser.bin.dishes.size() == held)
	sink.session.finished.emit(1.0)
	await get_tree().create_timer(1.0).timeout
	player.global_position = sink.global_position + Vector3(4.0, 0.0, 3.0)
	await _until(func(): return busser.bin == null, 40.0)
	_check("then finishes their own", busser.bin == null)

	# A table a chef has open is left alone.
	await _until(func(): return busser.job == Busser.Job.NONE or busser.job == Busser.Job.TO_REST, 20.0)
	for seat in get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP):
		if seat is Seat and seat.table == table:
			table.make_dirty(seat.meal_position(), {})
	table.spills.clear()
	table.dishes.clear()
	table.spills.append(table.global_position + Vector3(0.1, 0.82, 0.0))
	table._open_closeup(player, table.wipe_recipe, null)
	await get_tree().create_timer(8.0).timeout
	_check("keeps off a table a chef is wiping", busser._table != table)
	table.session.finished.emit(1.0)
	await get_tree().create_timer(1.0).timeout

	# Home time, and paid: the day ends the way the game ends it (to After Hours).
	var money := GameState.money
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	var gone: WeakRef = weakref(busser)
	busser = null
	await _until(func(): return gone.get_ref() == null, 60.0)
	_check("walked home and left at the end of the day", gone.get_ref() == null)
	var summary: Dictionary = DayCycle.summary
	var wage := int(GameData.staff["busser"].get("wage", 0))
	_check("paid $%d out of the day's money (had $%d, now $%d)" % [wage, money, GameState.money], GameState.money == money - wage and summary.has("staff"))
	_check("today's count starts again", Staff.today.is_empty())
	var screen = get_tree().root.find_children("SummaryScreen", "", true, false).front()
	var lines: PackedStringArray = screen._staff_lines(summary)
	print("STAFF  summary line: %s" % "\n".join(lines))
	_check("summary line", lines.size() == 1 and "washed" in lines[0] and lines[0].begins_with(Staff.name_of("busser", true)))

	# She's Juno: while she works here she isn't a customer, and the town knows.
	_check("the busser is Juno", Array(Staff.hired_townsfolk()) == ["juno"])
	var juno: Dictionary = GameState.townsfolk.get_or_add("juno", {})
	juno["in_town"] = true
	juno["visits"] = maxi(1, int(juno.get("visits", 0)))
	var picked := []
	for i in 40:
		picked.append(String(Townsfolk.pick_again([]).get("id", "")))
	_check("Juno doesn't walk in as a customer while she works here", not "juno" in picked)
	var day_was := GameState.day_number
	GameState.day_number = maxi(day_was, GameData.arrival_day("busser"))
	_check("no 'You're HIRING now?' from her while she's hired", not TownsfolkTalk._staff_ok({ "hiring": true, "not_staff": "juno" }))  # (Others may still be hiring: Hazel, Kyle.)
	_check("no 'Juno's looking for a job' while she's hired", not TownsfolkTalk._staff_ok({ "not_staff": "juno" }))
	GameState.upgrades.erase("busser")
	_check("let go: 'You're HIRING now?' again", TownsfolkTalk._staff_ok({ "hiring": true }) and TownsfolkTalk._staff_ok({ "not_staff": "juno" }))
	GameState.day_number = day_was
	_finish()


func _finish() -> void:
	Engine.time_scale = 1.0
	print("STAFF %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _tables() -> Array[DiningTable]:
	var found: Array[DiningTable] = []
	for seat in get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP):
		if seat is Seat and seat.table != null and not seat.table in found and seat.table.is_visible_in_tree():
			found.append(seat.table)
	return found


func _until(test: Callable, seconds: float) -> void:
	var left := seconds
	while left > 0.0 and not test.call():
		await get_tree().create_timer(0.25).timeout
		left -= 0.25 * Engine.time_scale


func _check(what: String, ok: bool) -> void:
	print("STAFF  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _shot_of(who: Node3D, file: String) -> void:
	if _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	var rig: Node = get_tree().root.find_children("*", "CameraRig", true, false).front()
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = rig.find_children("*", "Camera3D", true, false).front()
	var point := who.global_position + Vector3(0.0, 0.6, 0.0)
	for view in [["", Vector3(-3.2, 2.4, 0.6)], ["far_", Vector3(-5.5, 3.5, 2.5)]]:
		camera.global_position = point + view[1]
		camera.look_at(point)
		camera.current = true
		await get_tree().create_timer(0.2).timeout
		await RenderingServer.frame_post_draw
		get_tree().root.get_texture().get_image().save_png(_shots + "/" + view[0] + file)
	rig.process_mode = Node.PROCESS_MODE_INHERIT


func _pick_accounts() -> void:
	for round in 30:
		var buttons := _find(get_tree().root, func(n): return n is Button and n.is_visible_in_tree() and ("played)" in n.text or n.text == "Done" or "rather not say" in n.text))
		if buttons.is_empty():
			var focus := get_viewport().gui_get_focus_owner()
			if focus is Button and focus.is_visible_in_tree():
				buttons = [focus]
			else:
				return
		buttons[0].pressed.emit()
		await get_tree().create_timer(0.5).timeout


func _key(code: Key, hold: float) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().create_timer(hold).timeout
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)


func _find(root: Node, test: Callable) -> Array:
	var found := []
	for child in root.get_children():
		if test.call(child):
			found.append(child)
		found.append_array(_find(child, test))
	return found


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

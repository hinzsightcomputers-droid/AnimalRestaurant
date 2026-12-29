extends Node

# Frame rate with the toon style, 1 to 4 players in split screen, at the window
# size Godot is started with. Run it (not headless) with APPDATA pointing at a
# copy of a save that has an account, e.g.:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1920x1080 res://tools/perf_check.tscn
# Extra players join on made-up gamepads and make new chefs in that copy.
# STAGE=5 measures with that stage built (whatever the save has). GUESTS=12 seats
# that many downstairs, all eating: about the busiest a rush gets (99: every
# seat, far more than ever come in at once).
# COST=1 only says which parts of the game cost the most draw calls with four
# chefs in: each is hidden in turn, and the big ones' own parts after them.
# Vsync off so it shows the headroom, not the monitor's cap.

var main: Node


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if OS.has_environment("STAGE"):
		GameState.stage = int(OS.get_environment("STAGE"))
		GameState.stage_building = GameState.stage
		GameState.stars = maxi(GameState.stars, GameState.stage)
		GameState.makeover = "lodge"  # (Unpicked, stage 5's picker opens and holds the chef.)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	await get_tree().create_timer(2.0).timeout
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)  # Again: Settings puts the player's own back once the window's up.
	Engine.max_fps = 0
	print("window ", DisplayServer.window_get_size(), " gpu ", RenderingServer.get_video_adapter_name(), " (type %d)  effects %s  ssao %s" % [RenderingServer.get_video_adapter_type(), "full" if Settings.effects == Settings.FULL else "light", _find(main, func(n): return n is WorldEnvironment)[0].environment.ssao_enabled])
	if OS.has_environment("GUESTS"):
		_fill_seats(int(OS.get_environment("GUESTS")))
	var pm: PlayerManager = _find(main, func(n): return n is PlayerManager)[0]
	var cost := OS.get_environment("COST") == "1"
	for count in [4] if cost else [1, 2, 3, 4]:
		while InputSetup.active_players().size() < count:
			var index := pm._first_free_index()
			InputSetup.assign_device(index, "pad_%d" % (index + 4))
			pm._spawn(index)
			await get_tree().create_timer(0.5).timeout
			await _pick_accounts()
		await get_tree().create_timer(3.0).timeout
		# Spread the chefs round the room, as in play.
		var spots := [Vector3(-3.0, 0, 1.0), Vector3(3.0, 0, -8.0), Vector3(-4.0, 0, -3.0), Vector3(4.5, 0, 3.5)]
		for p in get_tree().get_nodes_in_group(Player.GROUP):
			p.global_position = spots[p.player_index % spots.size()]
		await get_tree().create_timer(2.0).timeout
		await RenderingServer.frame_post_draw
		get_tree().root.get_texture().get_image().save_png(OS.get_environment("SHOTS") + "/p%d.png" % count)
		print("views: ", _find(main, func(n): return n is SubViewport and n.size.x > 0).map(func(v): return v.size))
		if cost:
			get_tree().paused = true  # Nothing moves in or out of view meanwhile.
			await _cost(main, 0)
			break
		await _measure("%d player%s" % [count, "" if count == 1 else "s"], 12.0)
	get_tree().quit()


func _calls() -> float:
	for i in 3:
		await RenderingServer.frame_post_draw
	return Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)


func _cost(at: Node, depth: int) -> void:
	var rows := []
	for node in at.get_children():
		if not (node is Node3D and node.visible) and not (not node is Node3D and not node is CanvasLayer and not node is Control and node.get_child_count() > 0):
			continue
		var before: float = await _calls()
		var shown: Array = [node] if node is Node3D else node.get_children().filter(func(c): return c is Node3D and c.visible)
		for each in shown:
			each.visible = false
		var saved: float = before - await _calls()
		for each in shown:
			if is_instance_valid(each):
				each.visible = true
		if saved >= 25:
			rows.append([saved, node])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for row in rows.slice(0, 14):
		print("COST %s%4d  %s" % ["    ".repeat(depth), row[0], row[1].name])
		if row[0] >= 90 and depth < 4:
			await _cost(row[1], depth + 1)


func _fill_seats(most: int) -> void:
	var customers: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	var filled := 0
	for seat: Seat in customers._free_seats():
		if filled < most and not Rooftop.is_up(seat.global_position):
			customers.reel_extra_at(GameData.random_species(), GameData.random_dish(), seat)
			filled += 1
	print("seats filled: ", filled)


func _measure(label: String, seconds: float) -> void:
	var times := []
	var draws := []
	var prims := []
	var cpu := []   # The game's own scripts and physics, ms a frame.
	var gpu := []   # The players' views on the GPU, ms a frame (all of them together).
	var clock_first: Node = preload("res://tools/frame_clock.gd").new()
	clock_first.process_priority = -1000000
	clock_first.process_physics_priority = -1000000
	var clock_last: Node = preload("res://tools/frame_clock.gd").new()
	clock_last.process_priority = 1000000
	clock_last.process_physics_priority = 1000000
	clock_last.first = clock_first
	add_child(clock_first)
	add_child(clock_last)
	var views := _find(main, func(n): return n is SubViewport and n.size.x > 0)
	for v in views:
		RenderingServer.viewport_set_measure_render_time(v.get_viewport_rid(), true)
	var start := Time.get_ticks_usec()
	var last := start
	while Time.get_ticks_usec() - start < seconds * 1000000.0:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var render_cpu := RenderingServer.get_frame_setup_time_cpu()
		for v in views:
			render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(v.get_viewport_rid())
		cpu.append([clock_last.spent, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, render_cpu, clock_last.physics_spent])
		var g := 0.0
		for v in views:
			g += RenderingServer.viewport_get_measured_render_time_gpu(v.get_viewport_rid())
		gpu.append(g)
	times.sort()
	var avg := 0.0
	for t in times:
		avg += t
	avg /= times.size()
	var worst := times.slice(int(times.size() * 0.99))
	var low := 0.0
	for t in worst:
		low += t
	low /= maxf(worst.size(), 1)
	clock_first.queue_free()
	clock_last.queue_free()
	var parts := [0.0, 0.0, 0.0, 0.0]
	for c in cpu:
		for i in 4:
			parts[i] += c[i] / maxf(cpu.size(), 1)
	print("PERF %-10s CPU: scripts' _process %.2f ms  physics (Godot's figure) %.2f ms, of it scripts' _physics_process %.2f ms  drawing %.2f ms" % [label, parts[0], parts[1], parts[3], parts[2]])
	print("PERF %-10s avg %.1f fps (%.2f ms)  1%% low %.1f fps  worst %.1f ms  views on GPU %.1f ms  draw calls %d  triangles %dk  customers %d" % [
		label, 1000.0 / avg, avg, 1000.0 / low, times.back(), _avg(gpu), _avg(draws), _avg(prims) / 1000,
		get_tree().get_nodes_in_group("customers").size() if get_tree().has_group("customers") else _find(main, func(n): return n is Customer).size()])


func _pick_accounts() -> void:
	for round in 30:
		var buttons := _find(get_tree().root, func(n): return n is Button and n.is_visible_in_tree() and ("played)" in n.text or "Start as a new chef" in n.text or n.text == "Done" or "rather not say" in n.text))
		if buttons.is_empty():
			var focus := get_viewport().gui_get_focus_owner()
			if focus is Button and focus.is_visible_in_tree():
				buttons = [focus]
			else:
				return
		if "Start as a new chef" in buttons[0].text:
			for edit in _find(get_tree().root, func(n): return n is LineEdit and n.is_visible_in_tree()):
				edit.text = "Cook%d" % (randi() % 1000)
				edit.text_changed.emit(edit.text)
		print("account buttons: ", buttons.map(func(b): return b.text))
		buttons[0].pressed.emit()
		await get_tree().create_timer(0.5).timeout


func _avg(a: Array) -> float:
	var s := 0.0
	for x in a:
		s += x
	return s / maxf(a.size(), 1)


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


func _find(n: Node, f: Callable, out := []) -> Array:
	if f.call(n):
		out.append(n)
	for c in n.get_children():
		_find(c, f, out)
	return out

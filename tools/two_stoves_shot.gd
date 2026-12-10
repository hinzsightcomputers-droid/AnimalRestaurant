extends Node

# Two chefs plating side by side: opens the same close-up on the two stoves
# next to each other (CookingStation and CookingStation2) and takes a picture
# from straight above, to see that each one's plate and worktop stay on its
# own stove. Prints how far apart the two plates are and OVERLAP or CLEAR.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   godot --resolution 1600x900 res://tools/two_stoves_shot.tscn -- <out.png> [recipe]

var main: Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://two_stoves.png"
	var recipe: CookRecipe = load("res://data/recipes/%s.tres" % (args[1] if args.size() > 1 else "big_breakfast"))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var player := Player.find(get_tree(), 0)
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	var a := main.get_node("Furniture/CookingStation") as CookingStation
	var b := main.get_node("Furniture/CookingStation2") as CookingStation
	for station in [a, b]:
		station.reel_cook(player, recipe, {})
	await get_tree().create_timer(1.0).timeout
	var plate_a := a.session.surface("Plate")
	var plate_b := b.session.surface("Plate")
	for plate in [plate_a, plate_b]:  # It slides in when plating starts: show it now.
		if plate != null:
			plate.visible = true
	var gap := INF
	if plate_a != null and plate_b != null:
		gap = absf(plate_b.global_position.x - plate_a.global_position.x) - (plate_a.size.x + plate_b.size.x) * 0.5
		print("plates at x %.2f and %.2f, gap %.2f m" % [plate_a.global_position.x, plate_b.global_position.x, gap])
	var a_right := a.global_position.x + a.session.bounds.end.x + 0.05
	var b_left := b.global_position.x + b.session.bounds.position.x - 0.05
	print("worktops: first ends at %.2f, second starts at %.2f" % [a_right, b_left])
	print("CLEAR" if gap > 0.0 and a_right <= b_left + 0.02 else "OVERLAP")
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.2
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(cam)
	cam.global_position = Vector3((a.global_position.x + b.global_position.x) * 0.5, 3.0, a.global_position.z + 0.3)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	cam.make_current()
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()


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


func _find(n: Node, f: Callable, out := []) -> Array:
	if f.call(n):
		out.append(n)
	for c in n.get_children():
		_find(c, f, out)
	return out

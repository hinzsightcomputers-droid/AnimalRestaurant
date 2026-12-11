extends Node

# A to-scale picture of the restaurant from straight above (orthographic), for
# planning the layout: the HUD hidden, anything over head height hidden (roof,
# ceiling, lamps), a grid line every meter. Run (not headless) with APPDATA
# pointing at a copy of a save with an account:
#   godot --resolution 1600x1200 res://tools/room_plan_shot.tscn -- <out.png> [center_x center_z width_m]
# STAGE=<n> shows the restaurant at that stage (not saved).

func _ready() -> void:
	if not OS.get_environment("STAGE").is_empty():
		GameState.stage = int(OS.get_environment("STAGE"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://room_plan.png"
	var center := Vector3(float(args[1]) if args.size() > 1 else -1.0, 0.0, float(args[2]) if args.size() > 2 else 0.5)
	var width := float(args[3]) if args.size() > 3 else 18.0
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	for mesh in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var g := mesh as GeometryInstance3D
		if g.is_visible_in_tree() and g.get_aabb().size.length() > 0.0:
			var box: AABB = g.global_transform * g.get_aabb()
			if box.position.y > 2.3:
				g.visible = false
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = width
	camera.far = 60.0
	add_child(camera)
	camera.global_position = center + Vector3.UP * 30.0
	camera.rotation_degrees = Vector3(-90.0, 0.0, 0.0)  # North (-z) at the top, +x to the right.
	camera.current = true
	for i in 3:
		await get_tree().create_timer(0.3).timeout
		camera.current = true
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out, " center ", center, " width ", width)
	get_tree().quit()

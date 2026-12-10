extends Node3D

# A straight-on, to-scale picture of the oven's front (orthographic, 1000 px per
# meter, 1000 x 1000: x -0.05..0.95 and y -0.05..0.95 in the oven scene's own
# space), for measuring where its door, window and handle are. Run not headless:
#   godot --resolution 1000x1000 res://tools/oven_front_shot.tscn -- <out.png>
# SIDE=1 looks from the right (z -0.5..0.5 across, front on the right). OPEN=1 opens the door (BakeAction's OvenDoor) first, half way with OPEN=0.5.

func _ready() -> void:
	var oven: Node3D = load("res://scenes/furniture/oven.tscn").instantiate()
	add_child(oven)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.6, 0.3)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 20, 0)
	add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.0
	camera.position = Vector3(0.45, 0.45, 3.0)
	if OS.get_environment("SIDE") == "1":  # From the right instead: z -0.5..0.5 across.
		camera.position = Vector3(3.0, 0.45, 0.0)
		camera.rotation_degrees.y = 90.0
	add_child(camera)
	camera.current = true
	var opened := OS.get_environment("OPEN")
	if not opened.is_empty():
		var door = load("res://scripts/cooking/oven_door.gd").make(oven.get_node("Visual/OvenModel") as ModelFit)
		door.open_amount = float(opened)
		door.hot = 0.5
	for i in 10:
		await get_tree().process_frame
	var args := OS.get_cmdline_user_args()
	var out := args[0] if not args.is_empty() else "user://oven_front.png"
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()

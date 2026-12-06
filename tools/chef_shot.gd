extends Node3D

# The player chef from the front, side and back (and walking), as a picture:
# SHOTS=<folder> [LOOK=<preset id>] [NAME=<file>], not headless:
#   godot --resolution 1600x700 res://tools/chef_shot.tscn
# Used to check the base body and wardrobe pieces made by tools/blender/fit_chef.py.


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 25, 0)
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("e8dcc8")
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.7
	add_child(env)
	var look := CharacterAppearance.default_look()
	var preset := OS.get_environment("LOOK")
	if not preset.is_empty():
		for p in Wardrobe.presets():
			if p.get("id", "") == preset:
				look = CharacterAppearance.from_dict(p["look"])
	if OS.get_environment("BARE") == "1":  # Just the body.
		for slot in ["hair_id", "top", "bottom", "dress", "shoes"]:
			look.set(slot, "")
	# EXTRA=<id>,<id>: accessories (an apron, hat, glasses) on top, unlocked for the shot.
	for id in OS.get_environment("EXTRA").split(",", false):
		if not id in GameState.unlocks:
			GameState.unlocks.append(id)
		look.accessories.append(id)
	var turns := [0.0, 90.0, 180.0, -35.0, 0.0]
	var looks: Array = []
	for i in turns.size():
		looks.append(look)
	# LOOKS=<preset>,<preset>,...: those, side by side, each a little turned.
	var several := OS.get_environment("LOOKS").split(",", false)
	if not several.is_empty():
		looks.clear()
		turns.clear()
		for id in several:
			for p in Wardrobe.presets():
				if p.get("id", "") == id:
					looks.append(CharacterAppearance.from_dict(p["look"]))
					turns.append(-20.0)
	# EACH=<id>,<id>: one chef per accessory (the default look plus that one).
	var each := OS.get_environment("EACH").split(",", false)
	if not each.is_empty():
		looks.clear()
		turns.clear()
		for id in each:
			if not id in GameState.unlocks:
				GameState.unlocks.append(id)
			var one := CharacterAppearance.from_dict(look.to_dict())
			one.accessories.append(id)
			looks.append(one)
			turns.append(-25.0)
	var chefs: Array[ChefModel] = []
	var gap := 8.0 / maxf(turns.size(), 1)
	for i in turns.size():
		var chef := ChefModel.new()
		chef.look = looks[i]
		chef.position = Vector3(-4.0 + gap * (i + 0.5), 0.0, 0.0)
		chef.rotation_degrees.y = turns[i]
		add_child(chef)
		chefs.append(chef)
	if OS.get_environment("NO_BODY") == "1":  # Just the clothes (to look for holes).
		await get_tree().process_frame
		for chef in chefs:
			for region in chef.builder.regions:
				for mesh in chef.builder.regions[region]:
					mesh.visible = false
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0.8, 4.4)
	camera.fov = 40
	add_child(camera)
	camera.current = true
	# The last one walks on the spot (moved each frame, put back).
	var walker := chefs[-1]
	var home := walker.position
	var t := 0.0
	while t < 1.6:
		var delta := get_process_delta_time()
		t += delta
		walker.carrying = t > 1.0
		walker.position.z += 1.2 * delta  # Moving, so it walks...
		await get_tree().process_frame
		walker.position = home  # ...on the spot.
		walker.set("_last", home)
	await RenderingServer.frame_post_draw
	var name := OS.get_environment("NAME")
	get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOTS") + "/" + (name if not name.is_empty() else "chef") + ".png")
	get_tree().quit()

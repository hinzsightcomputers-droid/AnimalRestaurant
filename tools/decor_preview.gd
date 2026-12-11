# Pictures a few decor items side by side, for checking new ones: ITEMS (comma
# separated ids) in a row on a floor, saved to SHOTS/decor_preview.png.
extends Node3D


func _ready() -> void:
	var ids := OS.get_environment("ITEMS").split(",", false)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.93, 0.89, 0.8)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.6
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)
	var wall := MeshInstance3D.new()
	var wall_mesh := BoxMesh.new()
	wall_mesh.size = Vector3(ids.size() * 1.8 + 1.0, 3.0, 0.1)
	wall.mesh = wall_mesh
	wall.position = Vector3(0, 1.5, -0.35)
	add_child(wall)
	for i in ids.size():
		var item := Decor.get_item(ids[i])
		var built := Decor.build(item)
		add_child(built)
		var x := (i - (ids.size() - 1) * 0.5) * 1.8
		built.position = Vector3(x, 1.8 if item.get("kind", "") == "wall" else 0.0, -0.3 if item.get("kind", "") == "wall" else 0.0)
		var label := Label3D.new()
		label.text = String(item.get("name", ids[i]))
		label.position = Vector3(x, 0.15, 0.6)
		label.font_size = 48
		label.pixel_size = 0.004
		add_child(label)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 2.0, ids.size() * 1.2 + 1.5)
	add_child(camera)
	camera.look_at(Vector3(0, 0.9, 0))
	camera.current = true
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOTS") + "/decor_preview.png")
	get_tree().quit()

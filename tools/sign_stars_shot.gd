extends Node3D

# The carved name sign with its star plank (CottageDressing.sign_stars) at 3
# stars and at 5 (gold trim), side by side, as a picture: SHOTS=<folder>, not headless:
#   godot --resolution 1280x720 res://tools/sign_stars_shot.tscn


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 20, 0)
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("9cc6a0")
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	for i in 2:
		var board := CottageDressing.sign_board(self, Vector3(-1.6 + i * 3.2, 0.0, 0.0), "Dinner Time", 2.6, Color(0.9, 0.5, 0.3))
		CottageDressing.sign_stars(board, 3 if i == 0 else 5)
	var camera := Camera3D.new()
	camera.position = Vector3(0, -0.2, 4.6)
	add_child(camera)
	camera.current = true
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOTS") + "/sign_stars.png")
	get_tree().quit()

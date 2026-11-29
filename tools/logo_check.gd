extends Node

# The new logos in place: the start screen's title, and the loading picture in
# the corner of the black screen between scenes (LoadingIcon). Run (not
# headless) with SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/logo_check.tscn


func _ready() -> void:
	var start: Node = load("res://scenes/intro/street_intro.tscn").instantiate()
	add_child(start)
	await get_tree().create_timer(4.0).timeout
	await _shot("logo_start_screen.png")
	start.queue_free()
	var black := ColorRect.new()
	black.color = IrisTransition.COLOR
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(black)
	var icon := LoadingIcon.new()
	layer.add_child(icon)
	await get_tree().create_timer(0.8).timeout
	await _shot("logo_loading.png")
	print("LOGO done, window icon: %s" % ProjectSettings.get_setting("application/config/icon"))
	get_tree().quit()


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(OS.get_environment("SHOTS") + "/" + file)

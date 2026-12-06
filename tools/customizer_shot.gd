extends Node

# The ChefCustomizer's pages as pictures (a new chef, so the Start page with
# the presets comes first), then Randomize a few times (every mix of the
# wardrobe should dress without errors). SHOTS=<folder>, not headless:
#   godot --resolution 1600x900 res://tools/customizer_shot.tscn


func _ready() -> void:
	var customizer := ChefCustomizer.open(self, "customizer_shot_new_chef")
	await get_tree().create_timer(1.0).timeout
	var pages: Array = [ChefCustomizer.START_PAGE] + ChefCustomizer.PAGES
	for page in pages:
		customizer.show_page(page)
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		_save("customizer_" + String(page).to_lower().replace(" ", "_"))
	for i in 6:
		customizer.randomize_look()
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		_save("customizer_random_%d" % i)
	print("CUSTOMIZER ok")
	get_tree().quit()


func _save(name: String) -> void:
	get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOTS").path_join(name + ".png"))

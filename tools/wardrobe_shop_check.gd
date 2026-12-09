extends Node

# Bought clothes (Wardrobe "price"): pieces for sale show in the customizer with
# their price, can be tried on (the chef wears them in the preview and a bar
# says what they cost, with Buy), Done without buying puts back what they had
# on, Buy spends the restaurant's money once for every chef, and something
# they already wore before it had a price stays theirs. Pictures with SHOTS:
#   godot --resolution 1600x900 res://tools/wardrobe_shop_check.tscn

var problems := 0


func _ready() -> void:
	GameState.money = 80
	GameState.unlocks = GameState.unlocks.filter(func(u): return not String(u).begins_with("wardrobe_"))
	var straw := Wardrobe.get_item("hat_straw")
	var goggles := Wardrobe.get_item("hat_goggles")
	_check(Wardrobe.price_of(straw) > 0 and not Wardrobe.is_owned(straw), "the straw hat is for sale ($%d)" % Wardrobe.price_of(straw))
	_check(not Wardrobe.of_slot("hat").has(straw) and Wardrobe.of_slot("hat", true).has(straw), "only listed as for sale")
	_check(Wardrobe.is_owned(Wardrobe.get_item("hat_chef_hat")), "the chef hat is free")

	var customizer := ChefCustomizer.open(self, "wardrobe_shop_check_chef")
	await get_tree().create_timer(1.0).timeout
	customizer.show_page("Accessories")
	await get_tree().create_timer(0.3).timeout
	var labels := []
	for button in customizer.find_children("*", "Button", true, false):
		labels.append((button as Button).text)
	_check(labels.any(func(t): return String(t).contains("Straw Hat") and String(t).contains("$")), "its button shows the price")
	var before := customizer.look.worn("hat")
	customizer.look.wear("hat_goggles")
	customizer._changed()
	await get_tree().create_timer(0.5).timeout
	_check(customizer.trying_on() == ["hat_goggles"], "trying on the goggles")
	_check(customizer._sale_bar.visible and customizer._buy_button.disabled, "the bar shows, Buy off (goggles $%d, $%d to spend): %s" % [Wardrobe.price_of(goggles), GameState.money, customizer._sale_label.text])
	await _shot("wardrobe_shop_try.png")
	customizer.look.wear("hat_straw")
	customizer._changed()
	await get_tree().create_timer(0.3).timeout
	_check(not customizer._buy_button.disabled, "the straw hat's affordable: %s" % customizer._sale_label.text)
	await _shot("wardrobe_shop_straw.png")
	customizer.buy_trying_on()
	_check(Wardrobe.is_owned(straw) and GameState.money == 80 - Wardrobe.price_of(straw), "bought: $%d left" % GameState.money)
	_check(not customizer._sale_bar.visible, "the bar goes")
	customizer.look.wear("hat_goggles")
	customizer._changed()
	var account := "wardrobe_shop_check_chef"
	customizer.close(true)
	await get_tree().create_timer(0.3).timeout
	var saved := Accounts.appearance_of_account(account)
	_check(saved.worn("hat") == before, "Done with the goggles not bought: back to %s (wearing %s)" % [before if before != "" else "no hat", saved.worn("hat")])
	_check(Wardrobe.is_owned(straw), "the straw hat stays bought, for everyone")

	var look := CharacterAppearance.new()  # Worn before it had a price.
	look.wear("hat_goggles")
	Wardrobe.keep_worn([look])
	_check(Wardrobe.is_owned(goggles), "goggles someone already wore count as theirs")
	print("SHOP ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("SHOTS")
	if not folder.is_empty():
		get_viewport().get_texture().get_image().save_png(folder.path_join(name))


func _check(passed: bool, what: String) -> void:
	print("SHOP %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1

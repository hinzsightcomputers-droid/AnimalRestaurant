extends Node

# Star unlocks: shop items in data/upgrades.json "stars" stay out of stock
# until the rating reaches them, the Rating page and the award box name what
# the next/new star brings, and every star's menu target can still be reached
# with what's open before it. Headless, APPDATA pointing at a throwaway folder:
#   godot --headless res://tools/star_unlocks_check.tscn

func _ready() -> void:
	var ok := true
	GameState.day_number = 30  # Everything has arrived.
	GameState.stars = 1
	ok = _check("tip jar waits for star 2", GameData.arrived("tip_jar") and not GameData.in_stock("tip_jar")) and ok
	ok = _check("ungated items are in at 1 star", GameData.in_stock("sharp_knife") and GameData.in_stock("croissant")) and ok
	GameState.money = 99999
	GameState.upgrades.erase("tip_jar")  # The save may have them from an earlier run.
	GameState.unlocks.erase("omurice")
	ok = _check("can't buy a gated upgrade", not GameState.buy_upgrade("tip_jar")) and ok
	ok = _check("can't buy a gated dish", not GameState.buy_dish("omurice")) and ok
	ok = _check("the shop teases star 2: %s" % ", ".join(StarUnlocks.waiting_in_shop()), "Tip Jar" in StarUnlocks.waiting_in_shop()) and ok
	ok = _check_shop_entries() and ok
	var page := Rating.page_text()
	ok = _check("the Rating page says what star 2 brings", "Star 2 brings:" in page and "Tip Jar" in page) and ok
	print("  ", page.replace("\n", "\n  "))
	GameState.stars = 2
	ok = _check("star 2 opens them", GameData.in_stock("tip_jar") and GameState.buy_upgrade("tip_jar") and GameState.buy_dish("omurice")) and ok
	ok = _check("star 3 items still wait", not GameData.in_stock("fourth_stove")) and ok
	var award := StarUnlocks.award_lines(2)
	ok = _check("award box names what opened: %s" % (award[0][1] if not award.is_empty() else "-"), not award.is_empty() and "Tip Jar" in String(award[0][1]) and "2 stars" in String(award[0][1])) and ok
	for star in range(2, 6):
		print("  star %d: %s" % [star, StarUnlocks.line(star)])
		ok = _check("star %d brings something" % star, not StarUnlocks.brings(star).is_empty()) and ok
	ok = _check("star 3 lists the renovation", StarUnlocks.line(3).contains("Neighborhood Restaurant")) and ok
	# Every star's menu target is reachable with the items open below it.
	for entry in Rating.settings().get("stars", []):
		var star := int(entry["star"])
		var open := (GameData.dishes + GameData.drinks).filter(func(item):
			return item.get("unlock", "start") != "upgrade" or GameData.stars_needed(item["id"]) < star).size()
		ok = _check("star %d menu %d reachable (%d open before it)" % [star, int(entry["menu"]), open], open >= int(entry["menu"])) and ok
	print("STARUNLOCK ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


# The shop page lists the next star's items as greyed entries with their price
# and description (not just a heading), and none of them can be pressed.
func _check_shop_entries() -> bool:
	var screen: Node = load("res://scenes/ui/summary_screen.tscn").instantiate()
	var manager := DayManager.new()  # Never added to the tree: only its signals are used.
	screen.day_manager = manager
	add_child(screen)
	screen._build_upgrade_list()
	var entries: Array = screen.upgrade_list.get_children().filter(func(child): return child is Button and child.has_meta(&"needs_star"))
	var tip_jar: Array = entries.filter(func(button): return button.text.begins_with("Tip Jar"))
	print("  ", tip_jar[0].text.replace("\n", "\n  ") if not tip_jar.is_empty() else "(no Tip Jar entry)")
	var ok := _check("the shop has %d greyed next-star entries" % entries.size(), entries.size() == StarUnlocks.waiting_items().size() and entries.all(func(button): return button.disabled))
	ok = _check("the Tip Jar entry says it needs 2 stars, with price and description",
		not tip_jar.is_empty() and "Needs 2 stars" in tip_jar[0].text and ("$%d" % int(GameData.get_upgrade("tip_jar")["price"])) in tip_jar[0].text
		and String(GameData.get_upgrade("tip_jar")["description"]) in tip_jar[0].text) and ok
	screen.free()
	manager.free()
	return ok


func _check(what: String, passed: bool) -> bool:
	print("STARUNLOCK %s %s" % ["ok  " if passed else "FAIL", what])
	return passed

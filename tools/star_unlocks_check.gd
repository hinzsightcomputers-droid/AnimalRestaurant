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


func _check(what: String, passed: bool) -> bool:
	print("STARUNLOCK %s %s" % ["ok  " if passed else "FAIL", what])
	return passed

# Drink fallback check: a townsfolk whose favorite drink isn't on the menu says
# each of their "no such drink" lines (and "other") at most once a day, then
# the shared drink_order line asks for the drink; the next day they can say them
# again. Never saves. Headless, against a throwaway user folder:
#   godot --headless res://tools/drink_fallback_check.tscn
extends Node

var failed := 0


func _ready() -> void:
	await get_tree().process_frame
	var checked := 0
	for person in GameData.townsfolk:
		var id: String = person["id"]
		var drink_talk: Dictionary = person.get("talk", {}).get("drink", {})
		if not drink_talk.has("fallback"):
			continue
		if GameData.drink_menu().any(func(d): return d["id"] == person.get("favorite_drink", "")):
			print("DRINKFB %-10s skipped: favorite %s is on the menu" % [id, person.get("favorite_drink", "")])
			continue
		var steady := GameData.drink_menu().any(func(d): return d["id"] == drink_talk.get("fallback_drink", ""))
		_check(id, steady)
		var single: Variant = drink_talk["fallback"]
		drink_talk["fallback"] = [single, "TODO test variant"]  # In memory only: a list of two.
		_check(id, steady)
		drink_talk["fallback"] = single
		checked += 1
	if checked == 0:
		_fail("no townsfolk with a fallback line could be checked")
	print("DRINKFB %s (%d townsfolk)" % ["PASS" if failed == 0 else "FAIL %d" % failed, checked])
	get_tree().quit(1 if failed else 0)


# Five visits in one day, then one the next day. `steady`: their fallback drink
# is on the menu, so every visit should order it.
func _check(id: String, steady: bool) -> void:
	GameState.day_number += 10  # A day nobody's said anything on yet.
	var said := {}
	var drinks := {}
	for visit in 5:
		var order := TownsfolkTalk.drink_order(id, "")
		drinks[order["drink"].get("id", "")] = true
		var text: String = order["text"]
		if text != "":
			said[text] = said.get(text, 0) + 1
	for text in said:
		if said[text] > 1:
			_fail("%s said \"%s\" %d times in a day" % [id, text.left(30), said[text]])
	if said.is_empty():
		_fail("%s never said their own drink line" % id)
	if steady and drinks.size() != 1:
		_fail("%s ordered different drinks: %s" % [id, drinks.keys()])
	GameState.day_number += 1
	if TownsfolkTalk.drink_order(id, "")["text"] == "":
		_fail("%s didn't say their line again the next day" % id)
	print("DRINKFB %-10s said %s, drinks %s" % [id, said.values(), drinks.keys()])


func _fail(why: String) -> void:
	failed += 1
	print("DRINKFB FAIL ", why)

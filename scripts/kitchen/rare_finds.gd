# RareFinds: word gets round about something rare in the pantry (a Golden Koi,
# a Golden Chanterelle: data/service.json "rare_finds"). When a meal starts
# with one in the pantry that a dish on the menu can use, it's announced, and a
# while later someone from town walks in for it (CustomerManager): they order
# that dish, the order takes that very find (Pantry.take_for), and they tip
# extra (tip_percent). Each find draws someone at most once a day. Who comes
# is the find's "drawn_by" (townsfolk ids, in data/fish.json or forage.json)
# when one of them is free, else whoever from town is. Pure logic.
class_name RareFinds
extends RefCounted

static var _day := ""
static var _came: Array[String] = []   # Finds that drew someone today.


static func settings() -> Dictionary:
	return GameData.service.get("rare_finds", {})


# The find someone could come in for now, with the dish they'd order:
# { item, dish }, or {} (nothing rare, no dish for it on, or they've come today).
static func pick() -> Dictionary:
	_new_day()
	var rarities: Array = settings().get("rarities", ["rare"])
	var best := {}
	for item_id: String in GameState.pantry:
		if int(GameState.pantry[item_id]) <= 0 or item_id in _came:
			continue
		var info := _info(item_id)
		if not String(info.get("rarity", "common")) in rarities:
			continue
		var dish := dish_for(item_id)
		if not dish.is_empty():
			best = { "item": item_id, "dish": dish }
			break
	return best


# A dish on this meal's menu made with that kind of thing, or {}.
static func dish_for(item_id: String) -> Dictionary:
	var kind := Pantry.kind_of(item_id)
	for dish: Dictionary in GameData.meal_menu():
		if Pantry.needs_of(dish).has(kind):
			return dish
	return {}


# Who comes for it: one of its drawn_by who's free today, else anyone from town.
static func fan_for(item_id: String, progress: float) -> Dictionary:
	var drawn: Array = _info(item_id).get("drawn_by", [])
	for townsfolk_id in drawn:
		var person := GameData.get_townsfolk(String(townsfolk_id))
		var record: Dictionary = GameState.townsfolk.get(String(townsfolk_id), {})
		if not person.is_empty() and int(record.get("last_visit", 0)) != GameState.day_number:
			return person
	return Townsfolk.pick_walk_in(progress)


static func mark_came(item_id: String) -> void:
	_new_day()
	if not item_id in _came:
		_came.append(item_id)


# The line announcing it: "Word's got round about the Golden Koi in the pantry!"
static func announcement(item_id: String) -> String:
	return String(settings().get("announce", "Word's got round about the {item} in the pantry!")).format({ "item": Pantry.item_name(item_id) })


static func tip_percent() -> float:
	return float(settings().get("tip_percent", 30))


static func _new_day() -> void:
	if _day != GameClock.today():
		_day = GameClock.today()
		_came.clear()


static func _info(item_id: String) -> Dictionary:
	var fish := GameData.get_fish(item_id)
	return fish if not fish.is_empty() else GameData.get_forage(item_id)

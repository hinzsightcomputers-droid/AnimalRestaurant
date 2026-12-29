# PartyBookings: from the stage with "party_room" (data/stages.json), a regular
# books the upstairs party room now and then (data/party_room.json). The day's
# party is picked once, the morning it's on, and kept in GameState.party (saved)
# so it's the same party all day: { date, day, host, guests: [{ regular | townsfolk }],
# dishes: [dish ids], meal, state: "booked" | "here" | "done" }. PartyRoom plays
# it. Pure logic and data.
class_name PartyBookings
extends RefCounted

const PATH := "res://data/party_room.json"
const MOST_GUESTS := 8  # Chairs at the long table.

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


static func is_open() -> bool:
	for stage in range(1, GameState.stage + 1):
		if bool(Stages.info(stage).get("party_room", false)):
			return true
	return false


# Today's party, picking one this morning if it's time: {} if there's none today.
static func today() -> Dictionary:
	if not is_open():
		return {}
	var party: Dictionary = GameState.party
	if String(party.get("date", "")) == GameState.date:
		return party if party.has("host") else {}
	var last_day := int(party.get("day", -999))
	if GameState.day_number - last_day < int(data().get("every_days", 3)):
		return {}
	GameState.party = _pick()
	return GameState.party if GameState.party.has("host") else {}


# Book one for the meal on now, whatever day it is (the debug panel).
static func book_now() -> Dictionary:
	GameState.party = _pick(DayCycle.meal if DayCycle.is_open() else -1)
	return GameState.party


static func _pick(meal := -1) -> Dictionary:
	var out := { "date": GameState.date, "day": GameState.day_number }
	var coming := _regulars_planned_today()
	var settings := data()
	var regulars: Array = GameState.regulars.values().filter(func(r):
		return r.get("introduced", false) and RegularMemory.visits_in_person(r) and not String(r["id"]) in coming)
	var hosts := regulars.filter(func(r): return RegularMemory.stage_of(r) >= int(settings.get("host_stage", 2)))
	if hosts.is_empty():
		return out  # Nobody close enough to book the room yet.
	hosts.shuffle()
	var host: Dictionary = hosts[0]
	var range_of: Array = settings.get("guests", [6, 8])
	var count := mini(randi_range(int(range_of[0]), int(range_of[1])), MOST_GUESTS)
	var guests: Array = [{ "regular": host["id"] }]
	var friends := regulars.filter(func(r): return r["id"] != host["id"])
	friends.shuffle()
	for friend in friends.slice(0, int(settings.get("regular_guests", 2))):
		if guests.size() < count:
			guests.append({ "regular": friend["id"] })
	var working := Staff.hired_townsfolk()
	var town := GameData.townsfolk.filter(func(p): return Townsfolk.is_in_town(p["id"]) and not p["id"] in working)
	town.shuffle()
	for person in town:
		if guests.size() >= count:
			break
		guests.append({ "townsfolk": person["id"] })
	out["host"] = host["id"]
	out["guests"] = guests
	out["dishes"] = _set_menu(host)
	out["meal"] = meal if meal >= 0 else _meal_index()
	out["state"] = "booked"
	return out


# The host's favourite (if it's on the menu) and a few more from the menu.
static func _set_menu(host: Dictionary) -> Array:
	var menu: Array = GameData.menu().map(func(d): return String(d["id"]))
	if menu.is_empty():
		menu = [String(GameData.random_dish().get("id", ""))]
	var out: Array = []
	if String(host.get("favorite_dish", "")) in menu:
		out.append(String(host["favorite_dish"]))
	menu.shuffle()
	for id in menu:
		if out.size() >= int(data().get("set_menu", 2)):
			break
		if not id in out and id != String(host.get("disliked_dish", "")):
			out.append(id)
	return out


static func _meal_index() -> int:
	var phases: Array = GameData.day_settings.get("phases", [])
	var wanted := String(data().get("meal", "")).to_lower()
	for i in phases.size():
		if String(phases[i].get("name", "")).to_lower() == wanted:
			return i
	return maxi(phases.size() - 1, 0)


# Whether someone from town is a guest at today's party: they come for that,
# not as a walk-in too (they'd be upstairs and downstairs at once).
static func is_guest_today(townsfolk_id: String) -> bool:
	var party := GameState.party
	return String(party.get("date", "")) == GameState.date and party.get("guests", []).any(func(g): return g.get("townsfolk", "") == townsfolk_id)


static func _regulars_planned_today() -> Array:
	var out: Array = []
	for meal in GameState.todays_plan():
		for entry in meal:
			if entry.has("regular"):
				out.append(String(entry["regular"]))
	return out


# What a guest is called: a regular's name (or "a regular" before you've met), a townsperson's.
static func guest_name(guest: Dictionary) -> String:
	if guest.has("regular"):
		var record: Dictionary = GameState.regulars.get(guest["regular"], {})
		return String(record.get("name", "A regular")) if record.get("introduced", false) else "A regular"
	for person in GameData.townsfolk:
		if person["id"] == guest.get("townsfolk", ""):
			return String(person.get("name", "Someone"))
	return "Someone"


static func host_name(party: Dictionary) -> String:
	return guest_name({ "regular": party.get("host", "") })


static func dish_names(party: Dictionary) -> String:
	var names: Array[String] = []
	for id in party.get("dishes", []):
		names.append(String(GameData.get_dish(id).get("name", id)))
	return " and ".join(names) if names.size() <= 2 else ", ".join(names.slice(0, -1)) + " and " + names[-1]


# The morning's MyFone message.
static func message(party: Dictionary) -> String:
	var own := RegularMemory.voice(String(party.get("host", "")), "party_booking", { "count": party.get("guests", []).size(), "meal": TableBookings.meal_name(int(party.get("meal", 0))), "dishes": dish_names(party) })
	if not own.is_empty():  # The host in their own words, then the set menu.
		return text("booked_voiced", { "host": host_name(party), "line": own, "count": party.get("guests", []).size(), "dishes": dish_names(party) })
	return text("booked", { "host": host_name(party), "count": party.get("guests", []).size(),
		"meal": TableBookings.meal_name(int(party.get("meal", 0))), "dishes": dish_names(party) })


# What the party pays: every plate, a party bonus, and a tip for good food.
static func bill(dishes: Array, average_quality: float) -> int:
	var total := 0.0
	for dish in dishes:
		total += Satisfaction.price_of(dish)
	var percent := float(data().get("bonus_percent", 25)) + float(data().get("tip_percent", 20)) * clampf(average_quality, 0.0, 1.0)
	return roundi(total * (1.0 + percent / 100.0))

# Radio: a decor item with "radio": true (data/radio.json). Once one is out in
# the restaurant, a chef can walk up to it and switch station: the usual song
# for the hour, the main theme, a regular's own song once their big moment has
# played, or off. The station is saved (GameState.radio_station) and plays
# through Music, which asks apply() whenever it would start the hour's song.
# While it's on, lines with "unlocked": "radio" can play (Evaroo's). DecorRoom
# gives each placed radio an Interactable wired to switch(). Pure logic and data.
class_name Radio
extends RefCounted

const PATH := "res://data/radio.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


# A radio is out in the restaurant (bought and placed).
static func placed() -> bool:
	return GameState.decor_placed.any(func(p): return bool(Decor.get_item(String(p.get("id", ""))).get("radio", false)))


# The stations that can be picked now, in order.
static func stations() -> Array:
	return data().get("stations", []).filter(func(s): return _on_air(s))


static func _on_air(station: Dictionary) -> bool:
	var regular := String(station.get("regular", ""))
	return regular.is_empty() or bool(GameState.regulars.get(regular, {}).get("big_moment_done", false))


static func station() -> Dictionary:
	var id := GameState.radio_station if not GameState.radio_station.is_empty() else "hours"
	for entry in stations():
		if entry["id"] == id:
			return entry
	return stations()[0] if not stations().is_empty() else {}


# The radio's out and playing something.
static func is_on() -> bool:
	return placed() and String(station().get("id", "hours")) != "off"


# The radio decides the music (it's out and not on the hour's song).
static func overrides() -> bool:
	return placed() and String(station().get("id", "hours")) != "hours"


# Play what it's on (Music calls this in place of the hour's song).
static func apply() -> void:
	var entry := station()
	if not placed() or entry.get("id", "hours") == "hours":
		Music.play_hour_themes(true)
	elif entry["id"] == "off":
		Music.stop_for_radio()
	else:
		Music.play(String(entry["path"]), 1.0)


# The next station, played and announced. Returns its id.
static func switch() -> String:
	var list := stations()
	if list.is_empty():
		return ""
	var at := list.find(station())
	var next: Dictionary = list[(at + 1) % list.size()]
	GameState.radio_station = next["id"]
	apply()
	var key := "switched_off" if next["id"] == "off" else "switched"
	GameEvents.announce(String(data().get(key, "{station}")).format({ "station": next["name"] }))
	return next["id"]


static func prompt() -> String:
	return String(data().get("prompt", "Radio: {station}")).format({ "station": station().get("name", "") })

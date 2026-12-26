# SeatingWishes (data/seating_wishes.json): now and then someone from town asks
# at the host stand for a kind of seat that's free right now (a booth, the
# bar, the round table, a table outside: DiningTable.seat_kind). Seated there
# they're happier and tip a bit more; anywhere else, nothing bad happens.
# CustomerManager asks (pick), says the line, points the table prompt at a
# match and settles it when they sit. Pure logic and data.
class_name SeatingWishes
extends RefCounted

const PATH := "res://data/seating_wishes.json"

static var _data: Dictionary = {}
static var force := false  # The debug panel: the next walk-in asks.


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


# What they'd like, from the kinds free right now (["booth", "table", ...]), or "".
# Only kinds with lines; plain tables are what everyone gets anyway.
static func pick(free_kinds: Array) -> String:
	var kinds: Dictionary = data().get("kinds", {})
	var options := free_kinds.filter(func(k): return kinds.has(k))
	if options.is_empty() or (not force and randf() >= float(data().get("chance", 0.25))):
		return ""
	force = false
	return String(options.pick_random())


static func words(kind: String) -> String:
	return String(data().get("kinds", {}).get(kind, {}).get("words", kind))


static func ask_line(kind: String) -> String:
	return _random(kind, "ask")


static func pleased_line(kind: String) -> String:
	return _random(kind, "pleased")


static func _random(kind: String, what: String) -> String:
	var lines: Array = data().get("kinds", {}).get(kind, {}).get(what, [])
	return String(lines.pick_random()) if not lines.is_empty() else ""


static func seat_prompt(name: String, kind: String) -> String:
	return String(data().get("seat_prompt", "Seat {name} here ({words}, as asked)")).format({ "name": name, "words": words(kind) })


static func announce_text(name: String, kind: String) -> String:
	return String(data().get("wish_announce", "{name} would like {words}.")).format({ "name": name, "words": words(kind) })


static func visit_mood() -> float:
	return float(data().get("visit_mood", 0.12))


static func tip_percent() -> float:
	return float(data().get("tip_percent", 5))

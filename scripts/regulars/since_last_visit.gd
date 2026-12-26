# SinceLastVisit: regulars notice what's changed since they were last in
# (data/since_last_visit.json). Each regular's record keeps "seen_place": the
# restaurant's stars, unlocked dishes and placed decor as of their last visit
# (taken when they're greeted). On the next visit, at min_stage or more, notice
# gives one change (a new star, else a new dish, else new decor) and the line
# for it; CustomerManager says it at the host stand. Pure logic and data.
class_name SinceLastVisit
extends RefCounted

const PATH := "res://data/since_last_visit.json"
const KINDS: Array[String] = ["new_star", "new_dish", "new_decor"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


# The restaurant as it is now: { stars, dishes: [ids], decor: [ids] }.
static func snapshot() -> Dictionary:
	var dishes: Array = GameData.dishes.filter(func(d): return GameData.is_unlocked(d["id"])).map(func(d): return d["id"])
	var decor: Array = []
	for placed in GameState.decor_placed:
		var id := String(placed.get("id", ""))
		if not id.is_empty() and not id in decor:
			decor.append(id)
	return { "stars": GameState.stars, "dishes": dishes, "decor": decor }


# What's changed since `record` was last in, as { kind, words } (words fill the
# line's tokens), or {} for nothing (or a first visit, when there's nothing to
# compare with). Biggest news first.
static func change(record: Dictionary) -> Dictionary:
	var before: Dictionary = record.get("seen_place", {})
	if before.is_empty():
		return {}
	var now := snapshot()
	if int(now["stars"]) > int(before.get("stars", now["stars"])):
		return { "kind": "new_star", "words": { "stars": str(now["stars"]) } }
	var new_dishes: Array = now["dishes"].filter(func(id): return not id in before.get("dishes", []))
	if not new_dishes.is_empty():
		return { "kind": "new_dish", "words": { "new_dish": GameData.get_dish(new_dishes.pick_random()).get("name", "") } }
	var new_decor: Array = now["decor"].filter(func(id): return not id in before.get("decor", []))
	if not new_decor.is_empty():
		var item := Decor.get_item(new_decor.pick_random())
		return { "kind": "new_decor", "words": { "decor": String(item.get("name", "")).to_lower() } }
	return {}


# The line `record` says about what's changed ("" for nothing), and they
# remember the place as it is now. Only at min_stage or more (below it they
# remember it all the same, saying nothing). `quiet`: just remember it (they
# have something else to say about the place, like a new stage).
static func notice(record: Dictionary, quiet := false) -> String:
	var found := change(record)
	record["seen_place"] = snapshot()
	if quiet or found.is_empty() or RegularMemory.stage_of(record) < int(data().get("min_stage", 2)):
		return ""
	var lines := _lines_for(String(record.get("id", "")), String(found["kind"]))
	if lines.is_empty():
		return ""
	var said: Array = record.get_or_add("notices_said", [])
	var fresh := lines.filter(func(l): return not l in said)
	var line: String = (fresh if not fresh.is_empty() else lines).pick_random()
	said.erase(line)
	said.append(line)
	var text := line
	for key in found["words"]:
		text = text.replace("[%s]" % key, str(found["words"][key]))
	return text


static func _lines_for(regular_id: String, kind: String) -> Array:
	var all: Dictionary = data().get("lines", {})
	var own: Array = all.get(regular_id, {}).get(kind, [])
	return own if not own.is_empty() else all.get("_any", {}).get(kind, [])

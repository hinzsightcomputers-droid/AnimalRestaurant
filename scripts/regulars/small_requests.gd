# SmallRequests: once their big moment has played, a regular sometimes orders
# by asking for something ("Could you make me something with cinnamon?") and
# the chef picks the dish (data/small_requests.json). A dish fits a request
# when its ingredients have the word or its tags the tag. CustomerManager asks
# at the table and, when a fitting dish arrives, says the "served" line and
# gives the payoff (relationship now, a bigger tip at the bill). Pure logic and data.
class_name SmallRequests
extends RefCounted

const PATH := "res://data/small_requests.json"

static var _data: Dictionary = {}
static var force := false  # Debug panel: the next regular able to asks.


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


# Whether `dish` fits `request`'s match.
static func fits(request: Dictionary, dish: Dictionary) -> bool:
	var match_on: Dictionary = request.get("match", {})
	if match_on.has("tag"):
		return String(match_on["tag"]) in dish.get("tags", [])
	if match_on.has("ingredient"):
		var word := String(match_on["ingredient"]).to_lower()
		return dish.get("ingredients", []).any(func(i): return word in String(i).to_lower())
	return false


# A request `record` makes this visit, or {}: only after their big moment, by
# chance, and only one some dish on `menu` fits. The least recently asked first.
static func pick(record: Dictionary, menu: Array) -> Dictionary:
	if not record.get("big_moment_done", false):
		return {}
	if not force and randf() >= float(data().get("chance", 0.3)):
		return {}
	var asks: Array = data().get("asks", {}).get(String(record.get("id", "")), [])
	var doable := asks.filter(func(r): return menu.any(func(d): return fits(r, d)))
	if doable.is_empty():
		return {}
	force = false
	var asked: Array = record.get("requests_asked", [])
	doable.shuffle()
	doable.sort_custom(func(a, b): return asked.find(a["text"]) < asked.find(b["text"]))  # Never asked (-1) first, then longest ago.
	return doable[0]


# They've asked it: it goes to the back of the line.
static func asked(record: Dictionary, request: Dictionary) -> void:
	var asked_list: Array = record.get_or_add("requests_asked", [])
	asked_list.erase(request["text"])
	asked_list.append(request["text"])


# A fitting dish came: they like you a little more. Returns the change.
static func met(record: Dictionary) -> int:
	var amount := int(data().get("relationship", 2))
	RegularMemory.set_relationship(record, int(record["relationship"]) + amount)
	record["requests_met"] = int(record.get("requests_met", 0)) + 1
	return amount


static func tip_percent() -> float:
	return float(data().get("tip_percent", 15))

# RegularPairs: regulars who are friends coming in together (data/regular_duos.json,
# the GDD's "Pair visits"). DayPlan asks pair_up to turn one regular's entry in
# today's plan into { "regular": a, "with": b }, at most one pair a day, taking b's
# own visit away; CustomerManager has b walk in right behind a, greets both, seats
# them at one table and plays their duo lines. Who's friends is Gossip's (their
# "friends" lists). Pure logic and data.
class_name RegularPairs
extends RefCounted

const PATH := "res://data/regular_duos.json"
const MOMENTS: Array[String] = ["greeting", "eating_chat", "farewell"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


# Seconds between the first walking in and the second.
static func gap_seconds() -> float:
	return float(data().get("gap_seconds", 2.0))


# Whether `a` and `b` could come in together today: friends, both visiting in
# person and not in yet today, and both close enough to the restaurant.
static func can_pair(a_id: String, b_id: String) -> bool:
	if a_id == b_id or not Gossip.are_friends(a_id, b_id):
		return false
	var min_stage := int(data().get("min_stage", 2))
	for id in [a_id, b_id]:
		var record: Dictionary = GameState.regulars.get(id, {})
		if record.is_empty() or not RegularMemory.visits_in_person(record) or RegularMemory.visited_today(record):
			return false
		if RegularMemory.stage_of(record) < min_stage:
			return false
	return true


# Today's plan (one list of entries per meal, see DayPlan): maybe (chance) one
# regular's entry gets a friend "with" them. A friend already planned for today
# leaves their own entry (they come together instead); one who wasn't, comes
# along anyway. Pairs where both were planned are picked first. `force` skips
# the chance (the debug panel). Returns the pair, or [].
static func pair_up(plan: Array, force := false) -> Array:
	if not force and randf() >= float(data().get("chance", 0.35)):
		return []
	var planned := {}  # regular id -> [meal, entry]
	for meal in plan.size():
		for entry in plan[meal]:
			if entry.has("regular") and not entry.has("with"):
				planned[String(entry["regular"])] = [meal, entry]
	var both: Array = []
	var one: Array = []
	for a_id in planned:
		for b_id in GameState.regulars.get(a_id, {}).get("friends", []):
			if not can_pair(a_id, b_id) or not has_duos(a_id, b_id):
				continue
			if planned.has(b_id):
				if not [b_id, a_id] in both:
					both.append([a_id, b_id])
			else:
				one.append([a_id, b_id])
	var choices := both if not both.is_empty() else one
	if choices.is_empty():
		return []
	var pair: Array = choices.pick_random()
	var lead: Array = planned[pair[0]]
	if planned.has(pair[1]):
		var other: Array = planned[pair[1]]
		plan[other[0]].erase(other[1])
		if other[1].has("booking") and not lead[1].has("booking"):
			lead[1]["booking"] = other[1]["booking"]  # Their booked table, for both.
	lead[1]["with"] = pair[1]
	return pair


# Whether there's anything written for this pair (no lines, no pair visits).
static func has_duos(a_id: String, b_id: String) -> bool:
	return data().get("duos", []).any(func(d): return _is_pair(d, a_id, b_id))


# What the pair says together at `moment`, or {} for nothing: the "first" one
# until it's been heard, then the least-heard of the rest.
static func duo(a_id: String, b_id: String, moment: String) -> Dictionary:
	var heard: Array = GameState.regulars.get(a_id, {}).get("duos_heard", [])
	var lines: Array = data().get("duos", []).filter(func(d): return _is_pair(d, a_id, b_id) and String(d.get("moment", "")) == moment)
	if lines.is_empty():
		return {}
	var firsts := lines.filter(func(d): return d.get("first", false) and not key(d) in heard)
	if not firsts.is_empty():
		return firsts[0]
	var rest := lines.filter(func(d): return not d.get("first", false))
	if rest.is_empty():
		return {}
	var fresh := rest.filter(func(d): return not key(d) in heard)
	if not fresh.is_empty():
		return fresh.pick_random()
	rest.sort_custom(func(x, y): return heard.find(key(x)) < heard.find(key(y)))  # Heard longest ago first.
	return rest[0]


# Both remember having said it (newest last, so the oldest come round again).
static func heard(a_id: String, b_id: String, line: Dictionary) -> void:
	for id in [a_id, b_id]:
		var record: Dictionary = GameState.regulars.get(id, {})
		if record.is_empty():
			continue
		var list: Array = record.get_or_add("duos_heard", [])
		list.erase(key(line))
		list.append(key(line))


# Counts a visit together for both (the save's "pair_visits").
static func came_together(a_id: String, b_id: String) -> void:
	for id in [a_id, b_id]:
		var record: Dictionary = GameState.regulars.get(id, {})
		if not record.is_empty():
			record["pair_visits"] = int(record.get("pair_visits", 0)) + 1


static func key(line: Dictionary) -> String:
	return str(JSON.stringify(line.get("beats", [])).hash())


static func _is_pair(line: Dictionary, a_id: String, b_id: String) -> bool:
	var pair: Array = line.get("pair", [])
	return pair.size() == 2 and a_id in pair and b_id in pair

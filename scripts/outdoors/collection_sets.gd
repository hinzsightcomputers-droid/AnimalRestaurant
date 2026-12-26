# CollectionSets: pages of the Fish and Forage Logs (data/collection_sets.json),
# like "Pond Life" (every pond fish) or "Autumn Basket". A set with a "season"
# only shows in that season, or once it's done. Finding the last one of a set
# gives its reward, a keepsake decor item, once (GameState.sets_done). Fishing
# and Forage call check() after each new find. Pure logic and data.
class_name CollectionSets
extends RefCounted

const PATH := "res://data/collection_sets.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func all() -> Array:
	return data().get("sets", [])


static func get_set(set_id: String) -> Dictionary:
	for entry in all():
		if entry["id"] == set_id:
			return entry
	return {}


# The sets to show now: seasonal ones in their season, and any that are done.
static func shown() -> Array:
	var season := GameClock.season()
	return all().filter(func(s): return String(s.get("season", "")).is_empty() or s["season"] == season or is_done(s["id"]))


static func _log_of(entry: Dictionary) -> Dictionary:
	return GameState.fish_log if entry.get("log", "") == "fish" else GameState.forage_log


static func has(entry: Dictionary, item_id: String) -> bool:
	return _log_of(entry).has(item_id)


# [found, total].
static func progress(entry: Dictionary) -> Array:
	var ids: Array = entry.get("ids", [])
	return [ids.filter(func(id): return has(entry, id)).size(), ids.size()]


static func is_done(set_id: String) -> bool:
	return set_id in GameState.sets_done


# Any set the logs now complete: marked done, its keepsake given and announced.
# Returns the ids of the sets just finished.
static func check() -> Array:
	var finished := []
	for entry in all():
		if is_done(entry["id"]):
			continue
		var count := progress(entry)
		if count[1] > 0 and count[0] == count[1]:
			GameState.sets_done.append(entry["id"])
			finished.append(entry["id"])
			GameEvents.announce(String(data().get("done_line", "Collection set complete: %s!")) % entry["name"])
			var reward := String(entry.get("reward", ""))
			if not reward.is_empty() and not Decor.owned(reward):
				Decor.give_gift(reward, entry["name"])
	return finished


# A line about the set for the Collections screen.
static func describe(entry: Dictionary) -> String:
	var count := progress(entry)
	var reward: String = Decor.get_item(String(entry.get("reward", ""))).get("name", "a keepsake")
	var season := String(entry.get("season", ""))
	var when := " Only in %s." % season if not season.is_empty() else ""
	if is_done(entry["id"]):
		return "%s: complete! %s\nYou got the %s.%s" % [entry["name"], entry.get("description", ""), reward, when]
	var missing: Array = entry.get("ids", []).filter(func(id): return not has(entry, id))
	return "%s: %d of %d. %s%s\nFind them all for the %s. Still to find: %d." % [entry["name"], count[0], count[1], entry.get("description", ""), when, reward, missing.size()]

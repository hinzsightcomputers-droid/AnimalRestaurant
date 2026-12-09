# Outings: the rules for regulars out and about after hours (data/outings.json):
# whether an outing happens today (rolled from the date, so it's the same all
# day and after a restart), whether they're out right now (its hours, the doors
# open after hours, the regular friendly enough and not gone), and the day's
# friendship from talking to them or doing something together, kept with the
# day's house visits (Town.today()). Pure logic; Outing shows each one.
class_name Outings
extends RefCounted


static func settings() -> Dictionary:
	return GameData.outings.get("settings", {})


static func all() -> Array:
	return GameData.outings.get("outings", [])


# Whether `outing` happens on this restaurant day (its chance, from the date).
static func happens_today(outing: Dictionary) -> bool:
	if GameState.debug_outings.has(String(outing.get("id", ""))):
		return bool(GameState.debug_outings[outing["id"]])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/%s" % [GameClock.today(), outing.get("id", "")])
	return rng.randf() < float(outing.get("chance", 0.5))


# Whether the regular can be out at all: met, friendly enough, not gone.
static func regular_ready(outing: Dictionary) -> bool:
	var record: Dictionary = GameState.regulars.get(String(outing.get("regular", "")), {})
	if record.is_empty() or Redemption.is_gone(record):
		return false
	return RegularMemory.stage_of(record) >= int(outing.get("from_stage", 2))


# Whether they're out there now.
static func is_out(outing: Dictionary) -> bool:
	if not DayCycle.doors_open():
		return false
	var hours: Array = outing.get("hours", [])
	if not hours.is_empty() and not Fishing.hour_block() in hours:
		return false
	return regular_ready(outing) and happens_today(outing)


# The outing `regular_id` is out on now, or {} (their house goes unanswered while they are).
static func out_now(regular_id: String) -> Dictionary:
	for outing: Dictionary in all():
		if String(outing.get("regular", "")) == regular_id and is_out(outing):
			return outing
	return {}


# The day's friendship for `kind` ("talk" or "together") with this regular, the
# first time today: returns the points added (0 if it's been had today).
static func reward(regular_id: String, kind: String) -> int:
	var day: Dictionary = Town.today().get_or_add("outings", {})
	var had: Array = day.get_or_add(regular_id, [])
	if kind in had:
		return 0
	var record: Dictionary = GameState.regulars.get(regular_id, {})
	if record.is_empty():
		return 0
	had.append(kind)
	var points := int(settings().get(kind + "_points", 1))
	RegularMemory.change_relationship(record, points)
	SaveGame.save_game()
	return points

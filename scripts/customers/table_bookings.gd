# TableBookings: from stage 3 (data/stages.json "table_bookings") a regular or
# two who are coming in today book a table ahead, on the MyFone (data/
# bookings.json). The booking rides on today's plan (DayPlan): the regular's
# entry for their meal gets "booking": the table's spot. During that meal the
# table has a Reserved card and only they can be seated there
# (CustomerManager); seated at it, they're pleased (visit_mood) and tip a
# little more. Pure logic and data.
class_name TableBookings
extends RefCounted

const PATH := "res://data/bookings.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	for stage in range(1, GameState.stage + 1):
		if bool(Stages.info(stage).get("table_bookings", false)):
			return true
	return false


# Adds today's bookings to a fresh plan (one list of entries per meal).
static func book(plan: Array) -> void:
	if not is_open():
		return
	var per_day: Array = data().get("per_day", [0, 2])
	var wanted := randi_range(int(per_day[0]), int(per_day[1]))
	var candidates: Array = []
	for meal in plan.size():
		for entry in plan[meal]:
			if entry.has("regular") and not entry.has("booking"):
				candidates.append([meal, entry])
	candidates.shuffle()
	var taken := {}  # meal -> spots already booked.
	for pick in candidates:
		if wanted <= 0:
			break
		var meal: int = pick[0]
		var entry: Dictionary = pick[1]
		var spot := _spot_for(String(entry["regular"]), taken.get(meal, []))
		if spot.is_empty():
			continue
		entry["booking"] = spot
		taken[meal] = taken.get(meal, []) + [spot]
		wanted -= 1


# Their last table if it's here and free, else any table (not the bar).
static func _spot_for(regular_id: String, taken: Array) -> String:
	var spots: Array = []
	for record in SeatingLayout.for_stage(GameState.stage).get("seating", []):
		var spot := String(record.get("spot", ""))
		if not spot.is_empty() and record.get("kind", "") != "bar" and not spot in taken:
			spots.append(spot)
	if spots.is_empty():
		return ""
	var last := String(GameState.regulars.get(regular_id, {}).get("last_table", ""))
	return last if last in spots else spots.pick_random()


# Today's bookings: [{ regular, name, spot, meal }] in meal order.
static func today() -> Array:
	var out: Array = []
	var plan := GameState.todays_plan()
	for meal in plan.size():
		for entry in plan[meal]:
			if entry.has("booking") and entry.has("regular"):
				var record: Dictionary = GameState.regulars.get(entry["regular"], {})
				out.append({ "regular": entry["regular"], "name": String(record.get("name", "Someone")) if record.get("introduced", true) else "A regular", "spot": entry["booking"], "meal": meal })
	return out


# "the window table", "the corner booth", "the patio table".
static func table_words(spot: String) -> String:
	var words: Dictionary = data().get("spot_words", {})
	return String(words.get(spot, "the %s table" % spot.replace("_", " ")))


static func meal_name(meal: int) -> String:
	return String(GameState.phase_info(meal).get("name", "later")).to_lower()


# The MyFone message for a booking.
static func message(booking: Dictionary) -> String:
	var own := RegularMemory.voice(String(booking.get("regular", "")), "booking", { "table": table_words(booking["spot"]), "meal": meal_name(int(booking["meal"])) })
	if not own.is_empty():  # In their own words (their "booking" lines).
		return String(data().get("voiced_message", "MyFone, {name}: \"{line}\"")).format({ "name": booking["name"], "line": own })
	return String(data().get("message", "MyFone: {name} booked {table} for {meal}.")).format({
		"name": booking["name"], "table": table_words(booking["spot"]), "meal": meal_name(int(booking["meal"])) })


static func visit_mood() -> float:
	return float(data().get("visit_mood", 0.1))


static func tip_percent() -> float:
	return float(data().get("tip_percent", 10))

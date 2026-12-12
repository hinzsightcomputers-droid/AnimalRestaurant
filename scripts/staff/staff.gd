# Staff: the helpers you can hire in the end-of-day shop (data/staff.json, each
# with an upgrade of its own in data/upgrades.json). Brings each hired one in
# through the front door while the restaurant's open (and through closing, to
# help clean up), and sends them home after. Each is a StaffHelper of the kind
# their data/staff.json entry names ("kind"): a Busser clears, wipes and washes
# up; a PrepCook gets ingredients out and chops them. They're paid at the end
# of each day they came in (DayManager asks pay_wages() for the summary), and each one on the
# payroll lets one more customer wait at a time (ArrivalPacing.staff_count()).
class_name Staff
extends Node3D

const GROUP := "staff"            # Each helper in the room (a StaffHelper).
const CHECK_SECONDS := 1.0

@export var guide: Guide                     # For the walking routes.
@export var customer_manager: CustomerManager  # For the front door.

# What each helper did today: id -> { came_in, cleared, wiped, washed, prepped }.
# Reset when the wages are paid (see pay_wages()).
static var today := {}

var _check_left := 0.0
var _helpers := {}  # id -> their StaffHelper while they're about.


func _ready() -> void:
	GameState.upgrades_changed.connect(_check)
	DayCycle.phase_changed.connect(func(_phase): _check())
	DayCycle.daily_reset.connect(func(_date): today.clear())
	_check.call_deferred()


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_SECONDS
		_check()


# Whether they work now: serving meals, and closing (to help clean up).
static func working_hours() -> bool:
	return DayCycle.is_open() or DayCycle.is_closing()


# Every helper hired (bought in the shop), by id.
static func hired() -> Array[String]:
	var ids: Array[String] = []
	for id in GameData.staff:
		var info = GameData.staff[id]
		if info is Dictionary and GameState.has_upgrade(String(info.get("upgrade", id))):
			ids.append(id)
	return ids


static func info(id: String) -> Dictionary:
	var found = GameData.staff.get(id, {})
	return found if found is Dictionary else {}


# Townsfolk ids of the helpers hired (Juno): they don't walk in as customers
# and stay in town while they work here (see Townsfolk).
static func hired_townsfolk() -> Array[String]:
	var ids: Array[String] = []
	for id in hired():
		var who := String(info(id).get("townsfolk", ""))
		if not who.is_empty():
			ids.append(who)
	return ids


# Whether one of the townsfolk can be hired today and isn't yet: the shop has
# them on offer (their upgrade is in stock). Juno's "You're HIRING now?" line
# waits for it. Helpers who aren't anyone in town (the prep cook, for now)
# don't count: nobody in town is after that job.
static func hiring() -> bool:
	for id in GameData.staff:
		if String(info(id).get("townsfolk", "")).is_empty():
			continue  # A note ("_about"), or nobody in town.
		var upgrade := String(info(id).get("upgrade", id))
		if not GameState.has_upgrade(upgrade) and GameData.in_stock(upgrade):
			return true
	return false


# Their look: their townsfolk's own model once they have one, else data/staff.json's.
static func look_of(id: String) -> Dictionary:
	var own: Dictionary = GameData.get_townsfolk(String(info(id).get("townsfolk", ""))).get("model", {})
	return own if not own.is_empty() else info(id).get("model", {})


# A helper's name for announcements, e.g. "the busser" (capitalized: "The busser").
static func name_of(id: String, capitalized := false) -> String:
	var said := String(info(id).get("name", id))
	return said.left(1).to_upper() + said.substr(1) if capitalized else said


# One of their lines (data/staff.json "lines"), with {name} / {Name} filled in, or "".
static func line(id: String, key: String) -> String:
	var text := String(info(id).get("lines", {}).get(key, ""))
	return text.replace("{Name}", name_of(id, true)).replace("{name}", name_of(id))


# Whether any helper is in the room at work (the Guide keeps its walking grid
# up to date for them).
static func on_duty(tree: SceneTree) -> bool:
	return tree != null and not tree.get_nodes_in_group(GROUP).is_empty()


static func note(id: String, what: String, count := 1) -> void:
	var record: Dictionary = today.get_or_add(id, {})
	record[what] = int(record.get(what, 0)) + count


# The end of the day: each helper who came in today is paid their wage (taken
# off the money). Puts { id: { name, wage, cleared, wiped, washed, prepped } } in the
# summary as "staff" for the summary screen, and starts tomorrow's count.
static func pay_wages(summary: Dictionary) -> void:
	var paid := {}
	for id in today:
		var record: Dictionary = today[id]
		if not record.get("came_in", false):
			continue
		var wage := int(info(id).get("wage", 0))
		if wage > 0:
			GameState.add_money(-wage)
		paid[id] = {
			"name": name_of(id, true), "wage": wage,
			"cleared": int(record.get("cleared", 0)), "wiped": int(record.get("wiped", 0)), "washed": int(record.get("washed", 0)), "prepped": int(record.get("prepped", 0)), "cooked": int(record.get("cooked", 0)),
		}
	if not paid.is_empty():
		summary["staff"] = paid
	today.clear()


# Brings in whoever should be working and isn't, and sends home anyone who
# shouldn't be.
func _check() -> void:
	if not is_inside_tree() or customer_manager == null:
		return
	var working := working_hours()
	for id in hired():
		var found = _helpers.get(id)
		var helper: StaffHelper = null
		if is_instance_valid(found) and not found.is_queued_for_deletion():
			helper = found
		else:
			_helpers.erase(id)  # Gone home.
		if working and (helper == null or helper.heading_home):
			if helper == null:
				_bring_in(id)
		elif not working and helper != null and not helper.heading_home:
			helper.go_home()
	for id in _helpers.keys():  # Let go (the debug panel cleared the upgrades).
		if not id in hired() and is_instance_valid(_helpers[id]) and not _helpers[id].heading_home:
			_helpers[id].go_home()


func _bring_in(id: String) -> void:
	var kind := String(info(id).get("kind", "busser"))
	var helper: StaffHelper = PrepCook.new() if kind == "prep" else (HiredCook.new() if kind == "cook" else Busser.new())
	helper.name = "Staff_" + id
	helper.staff_id = id
	helper.settings = info(id)
	helper.guide = guide
	helper.door = customer_manager.door_point.global_position
	helper.outside = customer_manager.spawn_point.global_position
	add_child(helper)
	_helpers[id] = helper
	note(id, "came_in", 0)
	today[id]["came_in"] = true
	helper.walk_in()
	var record: Dictionary = GameState.staff_days.get_or_add(id, { "days": 0, "last": "" })
	var first := int(record.get("days", 0)) == 0
	if record.get("last", "") != GameState.date:
		record["days"] = int(record.get("days", 0)) + 1
		record["last"] = GameState.date
	var said := line(id, "first_day" if first else "arrives")
	if not said.is_empty():
		GameEvents.announce(said)

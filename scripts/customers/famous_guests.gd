# FamousGuests: stage 5's famous guest each season (data/famous_guests.json).
# On the season's visiting day a MyFone tip-off comes in the morning, and at
# the meal they walk in (CustomerManager.spawn_visitor, with their own
# species and a dish they love). Served really well, they leave a big extra
# tip and a signed photo goes up on the Wall of Fame by the front door; either
# way they say their line and sign the guest book. Once a season, whatever
# happens (GameState.famous_visits). Built by SeatingLayout, from the stage
# with "famous_guests".
class_name FamousGuests
extends Node3D

const PATH := "res://data/famous_guests.json"
const CHECK_SECONDS := 0.5
const FRAME_WOOD := Color("C9A15A")
const PHOTO := Color("F6E7CF")
const BOARD := Color("6B3A26")

static var _data: Dictionary = {}

var guest: Dictionary = {}     # Today's guest, or {} if nobody famous is coming today.
var _ref: WeakRef = null       # Their Customer, once in.
var _served := false
var _quality := 0.0
var _forced := false
var _done := false             # Came (and left) today.
var _check_left := 0.0
var _wall: Node3D


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	return Stages.has("famous_guests")


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


# "winter-2026" for December 2026 through February 2027: one guest a season.
static func season_key(date := "") -> String:
	if date.is_empty():
		date = GameClock.today()
	var season := GameClock.season(date)
	var year := int(date.left(4))
	if season == "winter" and int(date.substr(5, 2)) <= 6:
		year -= 1
	return "%s-%d" % [season, year]


static func season_guest() -> Dictionary:
	var record: Dictionary = data().get("guests", {}).get(GameClock.season(), {})
	return record


static func came_this_season() -> bool:
	var key := season_key()
	return GameState.famous_visits.any(func(v): return v.get("season", "") == key)


static func is_visiting_day() -> bool:
	if not is_open() or season_guest().is_empty() or came_this_season():
		return false
	var weekday := int(data().get("weekday", 0))
	return weekday < 0 or int(GameClock.now_local()["weekday"]) == weekday


static func meal_index() -> int:
	var phases: Array = GameData.day_settings.get("phases", [])
	var wanted := String(data().get("meal", "")).to_lower()
	for i in phases.size():
		if String(phases[i].get("name", "")).to_lower() == wanted:
			return i
	return maxi(phases.size() - 1, 0)


static func make() -> FamousGuests:
	var guests := FamousGuests.new()
	guests.name = "FamousGuests"
	return guests


func _ready() -> void:
	_build_wall()
	if is_visiting_day():
		guest = season_guest()
		var meal := String(GameState.phase_info(meal_index()).get("name", "dinner")).to_lower()
		get_tree().create_timer(14.0, false).timeout.connect(func(): GameEvents.announce(text("morning", { "name": guest["name"], "title": guest.get("title", ""), "meal": meal })))


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	if _ref == null and not _done and not guest.is_empty() and (_forced or _time_to_come()):
		_forced = false
		_come_in()
	elif _ref != null:
		_watch()


# They come in now, whatever the day (the debug panel). Again, even if they came this season.
func guest_now() -> void:
	guest = season_guest()
	if guest.is_empty():
		guest = data().get("guests", {}).values().front()
	_ref = null
	_done = false
	_forced = true
	_check_left = 0.0


func _time_to_come() -> bool:
	if not DayCycle.is_open() or DayCycle.meal != meal_index():
		return false
	var manager := _manager()
	return manager != null and manager.meal_clock >= ArrivalPacing.arrivals_close_at(DayCycle.meal) * float(data().get("arrive_after", 0.4))


func _manager() -> CustomerManager:
	var found := get_tree().root.find_children("*", "CustomerManager", true, false)
	return found.front() as CustomerManager if not found.is_empty() else null


func _come_in() -> void:
	var manager := _manager()
	if manager == null:
		return
	var visitor := { "name": guest["name"], "town": guest.get("town", ""), "species": guest.get("species", ""), "loves": guest.get("loves", []), "famous": guest.get("id", "") }
	var customer := manager.spawn_visitor(visitor, manager.spawn_point.global_position)
	if customer == null:
		return
	customer.eat_duration *= 1.3  # They savour it.
	_ref = weakref(customer)
	_served = false
	GameEvents.announce(text("arrives", { "name": guest["name"], "title": guest.get("title", "") }))


func _watch() -> void:
	var customer := _ref.get_ref() as Customer
	if customer != null and (customer.served_quality > 0.0 or customer.state in [Customer.State.EATING, Customer.State.WANTS_BILL]):
		_served = true
		_quality = customer.served_quality
	if customer == null or customer.state in [Customer.State.LEAVING, Customer.State.GONE]:
		_leave(customer)


# On their way out: the verdict, the guest book and (if they loved it) the wall.
func _leave(customer: Customer) -> void:
	_done = true
	_ref = null
	var great := _served and _quality >= float(data().get("great_quality", 0.8))
	var kind := "loved" if great else ("polite" if _served else "missed")
	var line := String(guest.get(kind, ""))
	GameState.famous_visits.append({ "id": guest.get("id", ""), "season": season_key(), "quality": _quality if _served else -1.0, "day": GameState.day_number, "name": guest["name"] })
	GameEvents.announce(text("said", { "name": guest["name"], "line": line }))
	if great:
		var tip := int(data().get("tip", 0))
		GameState.add_money(tip)
		GameEvents.announce(text("loved", { "name": guest["name"], "tip": tip }))
		_fill_wall()
	var dish := String(customer.dish.get("name", "")) if customer != null else ""
	GameState.guest_book.append({ "name": guest["name"], "town": guest.get("town", ""), "species": String(GameData.get_species(String(guest.get("species", ""))).get("name", "")),
		"dish": dish, "kind": "famous", "line": line, "day": GameState.day_number, "date": GameClock.today() })
	guest = {}


# --- The Wall of Fame --------------------------------------------------------

func loved_visits() -> Array:
	return GameState.famous_visits.filter(func(v): return float(v.get("quality", -1.0)) >= float(data().get("great_quality", 0.8)))


func _build_wall() -> void:
	var record: Dictionary = data().get("wall", {})
	var at: Array = record.get("at", [6.4, -0.5])
	var size: Array = record.get("size", [1.5, 1.05])
	var high := float(record.get("height", 1.55))
	var stand := CottageDressing._holder(self, "WallOfFameStand", Vector3(float(at[0]), 0.0, float(at[1])))
	stand.rotation.y = deg_to_rad(float(record.get("turn", 70)))
	for side in [-1.0, 1.0]:  # Two legs on little feet.
		CottageDressing._box(stand, Vector3(side * (float(size[0]) * 0.5 - 0.08), (high - float(size[1]) * 0.5) * 0.5, -0.03), Vector3(0.07, high - float(size[1]) * 0.5, 0.07), CottageDressing.DARK_WOOD)
		CottageDressing._box(stand, Vector3(side * (float(size[0]) * 0.5 - 0.08), 0.02, -0.03), Vector3(0.1, 0.04, 0.4), CottageDressing.DARK_WOOD)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(float(size[0]), 1.0, 0.4)
	shape.shape = box
	shape.position = Vector3(0, 0.5, -0.03)
	body.add_child(shape)
	stand.add_child(body)
	_wall = CottageDressing._holder(stand, "WallOfFame", Vector3(0, high, 0))
	CottageDressing._box(_wall, Vector3.ZERO, Vector3(float(size[0]) + 0.08, float(size[1]) + 0.08, 0.05), FRAME_WOOD)
	CottageDressing._box(_wall, Vector3(0, 0, 0.01), Vector3(float(size[0]), float(size[1]), 0.05), BOARD)
	var title := Label3D.new()
	title.text = text("wall_title")
	title.font_size = 40
	title.pixel_size = 0.0028
	title.modulate = Color("F4C04E")
	title.outline_size = 0
	title.position = Vector3(0, float(size[1]) * 0.5 - 0.1, 0.05)
	_wall.add_child(title)
	_fill_wall()


# A gold frame and a signed photo for every guest who loved it (the newest four).
func _fill_wall() -> void:
	for child in _wall.get_children():
		if String(child.name).begins_with("Frame"):
			child.free()
	var visits := loved_visits()
	visits = visits.slice(maxi(0, visits.size() - 4))
	for i in visits.size():
		var frame := Node3D.new()
		frame.name = "Frame%d" % i
		frame.position = Vector3(-0.54 + (i % 4) * 0.36, -0.08, 0.05)
		_wall.add_child(frame)
		CottageDressing._box(frame, Vector3.ZERO, Vector3(0.3, 0.4, 0.02), FRAME_WOOD)
		var record: Dictionary = data().get("guests", {}).values().filter(func(g): return g.get("id", "") == visits[i].get("id", "")).front() if data().get("guests", {}).values().any(func(g): return g.get("id", "") == visits[i].get("id", "")) else {}
		var species := GameData.get_species(String(record.get("species", "")))
		var tint := Color(String(species.get("color", "#C9874A"))) if species.get("color", "") is String else PHOTO
		CottageDressing._box(frame, Vector3(0, 0.03, 0.012), Vector3(0.24, 0.26, 0.01), PHOTO)
		CottageDressing._ball(frame, Vector3(0, 0.05, 0.02), 0.07, tint)  # Their portrait, roughly.
		var words := Label3D.new()
		var parts := String(visits[i].get("season", "")).split("-")
		words.text = text("frame", { "name": visits[i].get("name", ""), "season": parts[0].capitalize() if parts.size() > 0 else "", "year": parts[1] if parts.size() > 1 else "" })
		words.font_size = 24
		words.pixel_size = 0.0018
		words.modulate = Color("3A2418")
		words.outline_size = 0
		words.position = Vector3(0, -0.13, 0.02)
		frame.add_child(words)

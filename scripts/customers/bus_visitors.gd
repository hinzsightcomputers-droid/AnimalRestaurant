# BusVisitors: stage 5's visitors from out of town (data/visitors.json). A bus
# stop sign stands on the sidewalk out front; on bus days, partway through the
# meal, a bus pulls up, a group from one town gets off and walks in as extra
# customers (CustomerManager.spawn_visitor; they tip more), and the bus drives
# off. On the way out each signs the guest book (GuestBook.sign), and a few days
# later one of them sends a postcard (GuestBook.deliver_postcards, at the start
# of each day). Built by SeatingLayout, from the stage with "bus_visitors".
class_name BusVisitors
extends Node3D

const PATH := "res://data/visitors.json"
const CHECK_SECONDS := 0.5
const WINDOW := Color("BFE3F2")
const WHEEL := Color("2B2B2E")
const POLE := Color("8A8F96")

static var _data: Dictionary = {}

var bus: Node3D = null
var group: Array = []            # Today's visitors: { visitor, ref (WeakRef to their Customer), served, quality, dish, signed }.
var _forced := false
var _check_left := 0.0
var _driving := false


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	return Stages.has("bus_visitors")


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


static func tip_percent() -> float:
	return float(data().get("tip_percent", 0.0))


static func is_bus_day() -> bool:
	return is_open() and GameClock.restaurant_weekday() in data().get("bus_days", []).map(func(d): return int(d))


static func meal_index() -> int:
	var phases: Array = GameData.day_settings.get("phases", [])
	var wanted := String(data().get("meal", "")).to_lower()
	for i in phases.size():
		if String(phases[i].get("name", "")).to_lower() == wanted:
			return i
	return 0


# A new group: { name, town } each, all from one town, no two names alike.
static func new_group() -> Array:
	var size: Array = data().get("group", [3, 4])
	var count := randi_range(int(size[0]), int(size[1]))
	var town := String(data().get("towns", ["Out of Town"]).pick_random())
	# Not a name someone here already has (Pip and Juniper live in town).
	var here := GameData.townsfolk.map(func(p): return String(p.get("name", ""))) + GameData.characters.values().map(func(c): return String(c.get("name", "")))
	here.append(Apprentice.name_of())
	var names: Array = data().get("names", ["Visitor"]).filter(func(n): return not String(n) in here)
	if names.is_empty():
		names = data().get("names", ["Visitor"]).duplicate()
	names.shuffle()
	var out := []
	for i in count:
		out.append({ "name": String(names[i % names.size()]), "town": town })
	return out


static func make() -> BusVisitors:
	var visitors := BusVisitors.new()
	visitors.name = "BusVisitors"
	return visitors


func _ready() -> void:
	_build_stop_sign()
	GuestBook.place_lectern(self)
	get_tree().create_timer(12.0, false).timeout.connect(GuestBook.deliver_postcards)


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	if not _driving and GameState.bus_last_day != GameState.day_number and (_forced or _time_for_bus()):
		_forced = false
		GameState.bus_last_day = GameState.day_number
		_arrive(new_group())
	_watch_group()


# Bring the bus now, whatever day or meal it is (the debug panel).
func bus_now() -> void:
	if _driving:
		return
	GameState.bus_last_day = -1
	_forced = true
	_check_left = 0.0


func _time_for_bus() -> bool:
	if not is_bus_day() or not DayCycle.is_open() or DayCycle.meal != meal_index():
		return false
	var manager := _manager()
	if manager == null:
		return false
	return manager.meal_clock >= ArrivalPacing.arrivals_close_at(DayCycle.meal) * float(data().get("arrive_after", 0.3))


func _manager() -> CustomerManager:
	var found := get_tree().root.find_children("*", "CustomerManager", true, false)
	return found.front() as CustomerManager if not found.is_empty() else null


# The bus pulls in, the group gets off one by one and walks in, and it drives off.
func _arrive(visitors: Array) -> void:
	_driving = true
	var settings: Dictionary = data().get("bus", {})
	var stop := Vector3(float(settings.get("stop_x", 1.0)), 0.0, float(settings.get("road_z", 11.75)))
	if bus == null:
		bus = _build_bus(settings)
		add_child(bus)
	bus.visible = true
	bus.position = stop + Vector3(34.0, 0.0, 0.0)
	var drive := float(settings.get("drive_seconds", 4.0))
	var tween := create_tween()
	tween.tween_property(bus, "position", stop, drive).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tween.finished
	GameEvents.announce(text("arrives", { "town": visitors[0]["town"] if not visitors.is_empty() else "", "count": visitors.size() }))
	var manager := _manager()
	for visitor in visitors:
		if manager == null:
			break
		var customer := manager.spawn_visitor(visitor, stop + Vector3(1.3, 0.0, -1.3))
		group.append({ "visitor": visitor, "ref": weakref(customer) if customer != null else null, "served": false, "quality": 0.0, "dish": "", "signed": false })
		await get_tree().create_timer(0.9, false).timeout
	await get_tree().create_timer(float(settings.get("wait_seconds", 3.0)), false).timeout
	tween = create_tween()
	tween.tween_property(bus, "position", stop + Vector3(-34.0, 0.0, 0.0), drive).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tween.finished
	bus.visible = false
	_driving = false


# Notes how each visitor's meal goes, and has them sign the book as they leave.
func _watch_group() -> void:
	for entry in group:
		if entry["signed"]:
			continue
		var customer: Customer = entry["ref"].get_ref() as Customer if entry["ref"] != null else null
		if customer != null and (customer.served_quality > 0.0 or customer.state in [Customer.State.EATING, Customer.State.WANTS_BILL]):
			entry["served"] = true
			entry["quality"] = customer.served_quality
			entry["dish"] = String(customer.dish.get("name", ""))
		if customer == null or customer.state in [Customer.State.LEAVING, Customer.State.GONE]:
			entry["signed"] = true
			if entry["dish"] == "" and customer != null:
				entry["dish"] = String(customer.dish.get("name", ""))
			var species := String(customer.species.get("name", "")) if customer != null else ""
			GuestBook.sign(entry["visitor"], species, entry["dish"], entry["quality"] if entry["served"] else -1.0)


# --- How it looks ------------------------------------------------------------

func _build_stop_sign() -> void:
	var settings: Dictionary = data().get("bus", {})
	var at: Array = settings.get("sign_at", [-1.6, 10.3])
	var sign := CottageDressing._holder(self, "BusStop", Vector3(float(at[0]), 0.0, float(at[1])))
	CottageDressing._cyl(sign, Vector3(0, 1.1, 0), 0.04, 0.04, 2.2, POLE)
	var plate := CottageDressing._cyl(sign, Vector3(0, 2.15, 0), 0.28, 0.28, 0.04, Color(String(settings.get("body", "#3E7CB1"))))
	plate.rotation.x = PI / 2.0
	var words := Label3D.new()
	words.text = "BUS"
	words.font_size = 48
	words.pixel_size = 0.004
	words.outline_size = 0
	words.position = Vector3(0, 2.15, 0.03)
	sign.add_child(words)
	var back := words.duplicate() as Label3D
	back.position = Vector3(0, 2.15, -0.03)
	back.rotation.y = PI
	sign.add_child(back)
	CottageDressing._box(sign, Vector3(0.55, 0.45, 0), Vector3(1.2, 0.08, 0.4), CottageDressing.DARK_WOOD)  # A bench to wait on.
	for side in [-0.5, 0.5]:
		CottageDressing._box(sign, Vector3(0.55 + side, 0.22, 0), Vector3(0.08, 0.44, 0.36), CottageDressing.DARK_WOOD)


func _build_bus(settings: Dictionary) -> Node3D:
	var body_color := Color(String(settings.get("body", "#3E7CB1")))
	var holder := Node3D.new()
	holder.name = "Bus"
	CottageDressing._box(holder, Vector3(0, 1.15, 0), Vector3(5.2, 1.7, 2.1), body_color)
	CottageDressing._box(holder, Vector3(0, 2.06, 0), Vector3(5.0, 0.14, 1.95), Color(String(settings.get("roof", "#2C5A82"))))
	CottageDressing._box(holder, Vector3(0, 0.78, 0), Vector3(5.24, 0.16, 2.14), Color(String(settings.get("stripe", "#F6E7CF"))))
	for i in 5:  # Windows down both sides.
		for side in [-1.0, 1.0]:
			CottageDressing._box(holder, Vector3(-1.9 + i * 0.85, 1.45, side * 1.06), Vector3(0.62, 0.55, 0.02), WINDOW)
	CottageDressing._box(holder, Vector3(2.61, 1.4, 0), Vector3(0.02, 0.7, 1.7), WINDOW)  # Windscreen.
	CottageDressing._box(holder, Vector3(1.3, 1.0, -1.065), Vector3(0.8, 1.5, 0.02), body_color.darkened(0.3))  # The door, on the sidewalk side.
	for x in [-1.7, 1.7]:
		for side in [-1.0, 1.0]:
			var wheel := CottageDressing._cyl(holder, Vector3(x, 0.38, side * 1.0), 0.38, 0.38, 0.22, WHEEL)
			wheel.rotation.x = PI / 2.0
	for side in [-0.6, 0.6]:  # Headlights.
		CottageDressing._ball(holder, Vector3(2.62, 0.8, side), 0.11, Color("FFF1C4"))
	return holder

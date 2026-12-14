# EventNights: stage 5's weekly themed night (data/event_nights.json). On the
# day, bunting in the night's colours hangs across the dining room and a
# chalkboard sign by the front door names it; during its meal walk-ins mostly
# order the night's dishes (GameData.random_dish asks featured_dish), more
# customers can be in at once (ArrivalPacing.bonus asks arrival_bonus) and
# tips are bigger (GameState.upgrade_bonus asks bonus). Built by
# SeatingLayout, from the stage with "event_nights".
class_name EventNights
extends Node3D

const PATH := "res://data/event_nights.json"
const CHECK_SECONDS := 1.0
const BOARD := Color("2F3A33")
const CHALK := Color("F6F1E4")

static var on := false          # The night's meal is on right now (for the hooks).
static var tonight_record: Dictionary = {}  # The theme it's on for (when on).
static var _data: Dictionary = {}

var night: Dictionary = {}      # Today's theme, or {} if today isn't an event night.
var served := 0                 # The night's dishes served while it's on.
var _counted: Array = []        # Customers already counted (instance ids).
var _forced := false            # The debug panel started it.
var _check_left := 0.0


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	return Stages.has("event_nights")


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


# The theme's dishes that are on the menu now (menu records).
static func dishes_of(record: Dictionary) -> Array:
	var ids: Array = record.get("dishes", [])
	return GameData.menu().filter(func(d): return d["id"] in ids)


# This week's theme: they take turns week by week, skipping any without enough
# of its dishes on the menu yet; {} if none has.
static func this_weeks() -> Dictionary:
	var least := int(data().get("least_dishes", 2))
	var ready: Array = data().get("nights", []).filter(func(n): return dishes_of(n).size() >= least)
	if ready.is_empty():
		return {}
	var week := int(GameClock.now_unix() / (7 * 86400))
	return ready[week % ready.size()]


static func is_event_day() -> bool:
	return is_open() and int(GameClock.now_local()["weekday"]) == int(data().get("weekday", 6))


static func meal_index() -> int:
	var phases: Array = GameData.day_settings.get("phases", [])
	var wanted := String(data().get("meal", "")).to_lower()
	for i in phases.size():
		if String(phases[i].get("name", "")).to_lower() == wanted:
			return i
	return maxi(phases.size() - 1, 0)


# A walk-in's order while the night's on: one of its dishes, featured_chance of
# the time; {} otherwise (they pick as usual).
static func featured_dish() -> Dictionary:
	if not on or randf() >= float(data().get("featured_chance", 0.6)):
		return {}
	var on_menu := GameData.meal_menu().map(func(d): return d["id"])
	var choices := dishes_of(tonight_record).filter(func(d): return d["id"] in on_menu)
	return choices.pick_random() if not choices.is_empty() else {}


# What the night adds to an upgrade bonus (tip_percent) while it's on.
static func bonus(key: String) -> float:
	return float(data().get("tip_percent", 0.0)) if on and key == "tip_percent" else 0.0


# More customers can be in at once while it's on.
static func arrival_bonus() -> int:
	return int(data().get("arrival_bonus", 0)) if on else 0


static func make() -> EventNights:
	var nights := EventNights.new()
	nights.name = "EventNights"
	return nights


func _ready() -> void:
	on = false
	if is_event_day():
		night = this_weeks()
	if not night.is_empty():
		_dress()
		get_tree().create_timer(10.0, false).timeout.connect(func(): GameEvents.announce(text("morning", { "name": night["name"] })))


func _exit_tree() -> void:
	on = false


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	var should := not night.is_empty() and (_forced or (is_event_day() and DayCycle.is_open() and DayCycle.meal == meal_index()))
	if should and not on:
		_start()
	elif not should and on:
		_stop()
	if on:
		_count_served()


# Start the night now, whatever day it is (the debug panel).
func start_now() -> bool:
	night = this_weeks()
	if night.is_empty():
		GameEvents.announce(text("none_yet"))
		return false
	if get_node_or_null("Dressing") == null:
		_dress()
	_forced = true
	_check_left = 0.0
	return true


func stop_now() -> void:
	_forced = false
	night = {}
	if on:
		_stop()


func _start() -> void:
	on = true
	tonight_record = night
	served = 0
	_counted.clear()
	GameEvents.announce(text("starts", { "name": night["name"], "dishes": _dish_words() }))


func _stop() -> void:
	on = false
	GameEvents.announce(text("ends", { "name": tonight_record.get("name", ""), "count": served }))


func _count_served() -> void:
	var ids: Array = tonight_record.get("dishes", [])
	for customer in _customers():
		if customer is Customer and customer.state in [Customer.State.EATING, Customer.State.WANTS_BILL] \
				and String(customer.dish.get("id", "")) in ids and not customer.get_instance_id() in _counted:
			_counted.append(customer.get_instance_id())
			served += 1


func _customers() -> Array:
	var manager := get_tree().root.find_children("*", "CustomerManager", true, false)
	return manager.front().get_children() if not manager.is_empty() else []


func _dish_words() -> String:
	var names := dishes_of(night).map(func(d): return String(d["name"]))
	if names.size() > 3:
		names = names.slice(0, 3)
	return ", ".join(names)


# --- How it looks ------------------------------------------------------------

func _dress() -> void:
	var dressing := Node3D.new()
	dressing.name = "Dressing"
	add_child(dressing)
	var colors: Array = night.get("colors", ["#E8C04A", "#F6E7CF"])
	var left := Stages.grown_left()
	for line in data().get("bunting", []):
		var from := Vector3(float(line[0][0]), float(line[0][1]), float(line[0][2]))
		var to := Vector3(float(line[1][0]), float(line[1][1]), float(line[1][2]))
		if from.x < -6.0:
			from.x = maxf(from.x, StageLayout.DINING_LEFT - left + 0.4)
		_bunting(dressing, from, to, colors).name = "Bunting%d" % dressing.get_child_count()
	_sign(dressing)


func _bunting(parent: Node3D, from: Vector3, to: Vector3, colors: Array) -> Node3D:
	var holder := CottageDressing._holder(parent, "Bunting", from)
	var length := from.distance_to(to)
	var count := maxi(2, int(length / 0.32))
	var sag := minf(0.5, length * 0.04)
	var previous := Vector3.ZERO
	for i in count + 1:
		var t := float(i) / count
		var spot := (to - from) * t + Vector3(0, -sag * 4.0 * t * (1.0 - t), 0)
		if i > 0:
			var string := CottageDressing._cyl(holder, (previous + spot) / 2.0, 0.006, 0.006, previous.distance_to(spot), CottageDressing.CREAM)
			string.quaternion = Quaternion(Vector3.UP, (spot - previous).normalized())
		if i < count:
			var flag := PrismMesh.new()
			flag.size = Vector3(0.16, 0.2, 0.01)
			var mesh := CottageDressing._mesh(holder, flag, spot + Vector3(0, -0.11, 0), Color(String(colors[i % colors.size()])))
			mesh.rotation.z = PI
			mesh.rotation.y = atan2(to.x - from.x, to.z - from.z) + PI / 2.0
		previous = spot
	MeshMerge.merge(holder, false)
	return holder


# An A-frame chalkboard by the front door with the night's name.
func _sign(parent: Node3D) -> void:
	var at: Array = data().get("sign_at", [3.4, 6.2])
	var holder := CottageDressing._holder(parent, "EventSign", Vector3(float(at[0]), 0.0, float(at[1])))
	holder.rotation.y = deg_to_rad(float(data().get("sign_turn", 0.0)))
	for side in [-1.0, 1.0]:
		var board := CottageDressing._box(holder, Vector3(0, 0.62, side * 0.17), Vector3(0.78, 1.0, 0.05), CottageDressing.DARK_WOOD)
		board.rotation.x = side * 0.17
		var slate := CottageDressing._box(holder, Vector3(0, 0.64, side * 0.2), Vector3(0.66, 0.84, 0.02), BOARD)
		slate.rotation.x = side * 0.17
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 1.1, 0.5)
	shape.shape = box
	shape.position = Vector3(0, 0.55, 0)
	body.add_child(shape)
	holder.add_child(body)
	var words := Label3D.new()
	words.name = "Words"
	words.text = "%s\n%s" % [night.get("name", ""), night.get("sign", "")]
	words.font_size = 40
	words.pixel_size = 0.0022
	words.width = 280.0
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.modulate = CHALK
	words.outline_size = 0
	words.position = Vector3(0, 0.68, 0.235)
	words.rotation.x = 0.17
	holder.add_child(words)

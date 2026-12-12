# CookingClass: stage 4's cooking classes (data/cooking_classes.json). Once a
# week after hours a few friendly regulars come in to learn a dish and stand by
# the kitchen. Talk to them to start: the class dish's ticket goes in your
# pocket and it's cooked the usual way (ticket wheel, freezer, stove). Bring
# them the plate to share it: each tastes it, says so, gains friendship and
# pays the class fee, and they go home. Lines are the regulars' own
# (class_start, class_taste, class_goodbye), with placeholders until written.
# The morning of a class day says who's coming. Built by SeatingLayout.
class_name CookingClass
extends Node3D

const PATH := "res://data/cooking_classes.json"
const CHECK_SECONDS := 1.0
const FRIENDSHIP_COLOR := Color(1.0, 0.55, 0.65)

static var _data: Dictionary = {}

var students: Array[String] = []        # Tonight's regulars, the first one leads.
var dish: Dictionary = {}
var order: Order = null                 # The class dish's order, once started.
var interactable := Interactable.new()
var _figures: Array[RegularFigure] = []
var _shown := false
var _busy := false
var _forced := false                    # The debug panel brought them in.
var _check_left := 0.0
var _zoom := CameraZoomSettings.new()


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	for stage in range(1, GameState.stage + 1):
		if bool(Stages.info(stage).get("cooking_classes", false)):
			return true
	return false


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values)


static func make() -> CookingClass:
	var lesson := CookingClass.new()
	lesson.name = "CookingClass"
	return lesson


# The restaurant day (not the real one: after hours can run past midnight).
static func _day() -> Dictionary:
	var date := GameState.date if not GameState.date.is_empty() else GameClock.today()
	return Time.get_datetime_dict_from_datetime_string(date + "T12:00:00", true)


static func _week() -> int:
	return int(Time.get_unix_time_from_datetime_dict(_day()) / (7 * 86400))


static func is_class_day() -> bool:
	return is_open() and int(_day().get("weekday", -1)) == int(data().get("weekday", 3))


static func done_today() -> bool:
	return GameState.cooking_class.get("date", "") == GameState.date and bool(GameState.cooking_class.get("done", false))


# This week's students: friends (from_stage and up) who've told you their name
# and aren't out on an outing tonight, a different few each week.
static func pick_students() -> Array[String]:
	var friends: Array = GameState.regulars.keys().filter(func(id):
		var record: Dictionary = GameState.regulars[id]
		return record.get("introduced", false) and not Redemption.is_gone(record) \
			and RegularMemory.stage_of(record) >= int(data().get("from_stage", 2)) and not _on_outing(String(id)))
	friends.sort()
	var picked: Array[String] = []
	var wanted := mini(int(data().get("students", 3)), friends.size())
	for i in wanted:
		picked.append(String(friends[(_week() * wanted + i) % friends.size()]))
	return picked


static func _on_outing(regular_id: String) -> bool:
	for outing: Dictionary in Outings.all():
		if String(outing.get("regular", "")) == regular_id and Outings.regular_ready(outing) and Outings.happens_today(outing):
			return true
	return false


# This week's dish: one of the unlocked dishes, the same all week; if it can't
# be made tonight, another that can.
static func pick_dish() -> Dictionary:
	var unlocked := GameData.dishes.filter(func(d): return GameData.is_unlocked(d["id"]))
	if unlocked.is_empty():
		return {}
	unlocked.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	var wanted: Dictionary = unlocked[_week() % unlocked.size()]
	if Pantry.can_make(wanted):
		return wanted
	var makeable := unlocked.filter(func(d): return Pantry.can_make(d))
	return makeable[0] if not makeable.is_empty() else wanted


func _ready() -> void:
	top_level = true
	interactable.radius = float(data().get("talk_radius", 1.4))
	interactable.prompt_height = 1.9
	interactable.prompt_for_player = _prompt_for
	interactable.interacted.connect(_on_interacted)
	interactable.enabled = false
	add_child(interactable)
	if is_class_day() and not done_today():
		students = pick_students()
		dish = pick_dish()
		if not students.is_empty() and not dish.is_empty() and DayCycle.is_open():
			get_tree().create_timer(11.0, false).timeout.connect(func(): GameEvents.announce(text("morning", { "names": _names(), "dish": dish.get("name", "") })))


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	var should := _forced or (is_class_day() and DayCycle.doors_open() and not done_today())
	if should and not _shown:
		_arrive()
	elif not should and _shown and not _busy:
		_leave()


# The debug panel: the class comes in now, whatever the day or time.
func class_now() -> void:
	GameState.cooking_class = { "date": GameState.date }
	if _shown:
		_leave()
	_forced = true
	_check_left = 0.0


func _arrive() -> void:
	if students.is_empty():
		students = pick_students()
	if dish.is_empty():
		dish = pick_dish()
	if students.is_empty() or dish.is_empty():
		if _forced:
			GameEvents.announce("Nobody's friendly enough for a cooking class yet (stage %d+ friends)." % int(data().get("from_stage", 2)))
		_forced = false
		return
	_shown = true
	var spots: Array = data().get("stand", [])
	var facing := deg_to_rad(float(data().get("facing", 180.0)))
	for i in students.size():
		var figure := RegularFigure.make(students[i])
		add_child(figure)
		var at: Array = spots[i % spots.size()] if not spots.is_empty() else [3.4, -3.3]
		figure.global_position = Vector3(float(at[0]), 0.0, float(at[1]))
		figure.rotation.y = facing
		_figures.append(figure)
	interactable.global_position = _middle()
	interactable.enabled = true
	GameEvents.announce(text("arrived"))


func _leave() -> void:
	_shown = false
	interactable.enabled = false
	for figure in _figures:
		if is_instance_valid(figure):
			figure.queue_free()
	_figures.clear()
	if order != null:
		var board := _board()
		if board != null and order in board.orders:
			board.remove_order(order)
		order = null


func _middle() -> Vector3:
	var sum := Vector3.ZERO
	for figure in _figures:
		sum += figure.global_position
	return sum / maxf(1.0, _figures.size())


func _prompt_for(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if not _shown or _busy or player == null or player.movement_locked or player.in_conversation():
		return ""
	if order == null:
		return text("prompt_start") if player.held_item == null else ""
	var plate := player.held_item as CookedDish
	if plate != null and plate.order == order:
		return text("prompt_share", { "dish": dish.get("name", "") })
	return ""


func _on_interacted(player_index: int) -> void:
	if _prompt_for(player_index).is_empty():
		return
	var player := Player.find(get_tree(), player_index)
	if order == null:
		_start(player)
	else:
		_share(player)


# The first student asks to begin; the ticket goes in the chef's pocket.
func _start(player: Player) -> void:
	_busy = true
	_hold(player)
	var box := _box(player, students[0])
	var line := _line(students[0], "class_start", player.player_index)
	_figures[0].talking = true
	await box.tell(_name_of(students[0]), line["text"], line["emotion"])
	_figures[0].talking = false
	box.close()
	var board := _board()
	if board != null:
		order = board.add_delivery(dish, { "kind": "class", "name": text("order_name"), "regular_id": "" })
		GameState.cooking_class = { "date": GameState.date, "started": true }
		GameEvents.announce(text("ticket", { "dish": dish.get("name", "") }))
		await TicketPopup.write(_view_manager(), player, order)
	_release(player)
	_busy = false


# Each tastes it and says so; friendship and the fee; the leader says goodbye.
func _share(player: Player) -> void:
	_busy = true
	player.set_held_item(null)
	var board := _board()
	if board != null and order in board.orders:
		board.remove_order(order)
	order = null
	_hold(player)
	var points := int(data().get("friendship", 3))
	var fee := int(data().get("fee", 10))
	for i in students.size():
		var box := _box(player, students[i])
		var line := _line(students[i], "class_taste", player.player_index)
		_figures[i].talking = true
		var record: Dictionary = GameState.regulars.get(students[i], {})
		if not record.is_empty():
			RegularMemory.change_relationship(record, points)
			FloatText.pop(self, _figures[i].global_position + Vector3(0.0, 1.6, 0.0), text("points", { "points": points }), FRIENDSHIP_COLOR)
		await box.tell(_name_of(students[i]), line["text"], line["emotion"])
		_figures[i].talking = false
		box.close()
	var bye := _line(students[0], "class_goodbye", player.player_index)
	var last := _box(player, students[0])
	_figures[0].talking = true
	await last.tell(_name_of(students[0]), bye["text"], bye["emotion"])
	last.close()
	var money := fee * students.size()
	GameState.add_money(money)
	GameState.cooking_class = { "date": GameState.date, "done": true }
	SaveGame.save_game()
	GameEvents.announce(text("done", { "points": points, "money": money }))
	_release(player)
	_forced = false
	_busy = false
	_leave()


# Their own line for `event`, or a placeholder until it's written: { text, emotion }.
func _line(regular_id: String, event: String, player_index: int) -> Dictionary:
	var record: Dictionary = GameState.regulars.get(regular_id, {})
	var extra := { "dish": String(dish.get("name", "")) }
	if not record.is_empty():
		var context := RegularMemory.dialogue_context(record, Accounts.id_of(player_index), extra)
		var line := RegularMemory.say_feeling(record, event, context)
		if not String(line["text"]).is_empty():
			return line
	var options: Array = data().get("placeholder", {}).get(event, ["..."])
	return { "text": String(options.pick_random()).format(extra), "emotion": &"" }


func _name_of(regular_id: String) -> String:
	return PartyBookings.guest_name({ "regular": regular_id })


func _names() -> String:
	var names: Array = students.map(_name_of)
	if names.size() <= 1:
		return "".join(PackedStringArray(names))
	return ", ".join(PackedStringArray(names.slice(0, -1))) + " and " + String(names[-1])


func _box(player: Player, regular_id: String) -> ConversationBox:
	return ConversationBox.open(ConversationBox.parent_for(_view_manager(), player.player_index, self), player.player_index, regular_id)


func _hold(player: Player) -> void:
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	player.interactor.lock_to(interactable)
	player.request_camera_focus((player.global_position + _middle()) * 0.5 + Vector3.UP, _zoom)


func _release(player: Player) -> void:
	if not is_instance_valid(player):
		return
	player.movement_locked = false
	player.interactor.unlock()
	player.release_camera_focus()
	player.ignore_interact_until_released()


func _board() -> OrderBoard:
	var wheel := get_tree().get_first_node_in_group(TicketWheel.GROUP) as TicketWheel
	return wheel.order_board if wheel != null else null


func _view_manager() -> ViewManager:
	var managers := get_tree().root.find_children("*", "ViewManager", true, false)
	return managers[0] if not managers.is_empty() else null

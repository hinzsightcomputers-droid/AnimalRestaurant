# TvShow: stage 5's TV cooking show (data/tv_show.json). Once a week after
# hours a TV crew sets up in the dining room facing the kitchen. Go on air at
# the camera: the episode's dish goes on a ticket in your pocket and a
# countdown starts, with an ON AIR banner and viewers ticking up. Cook it the
# usual way and present the plate to the camera: viewers by how good it is and
# how much time was left; the sponsor pays, and the next day more customers
# come ("they saw you on TV": ArrivalPacing.bonus asks buzz_bonus). Built by
# SeatingLayout, from the stage with "tv_show".
class_name TvShow
extends Node3D

const PATH := "res://data/tv_show.json"
const CHECK_SECONDS := 1.0
const METAL := Color("2B2B2E")
const RED := Color("E0483E")
const LAMP := Color("FFF4D6")

static var _data: Dictionary = {}

var dish: Dictionary = {}
var order: Order = null          # The episode's ticket, once on air.
var time_left := 0.0             # On air: seconds to present the plate.
var viewers := 0.0               # On air: how many are watching so far.
var interactable := Interactable.new()
var _set: Node3D
var _banner: CanvasLayer
var _banner_label: Label
var _shown := false
var _busy := false
var _forced := false
var _check_left := 0.0


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func is_open() -> bool:
	return Stages.has("tv_show")


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("text", {}).get(key, "")).format(values.merged({ "host": data().get("host", "The host") }))


static func is_show_day() -> bool:
	return is_open() and GameClock.restaurant_weekday() == int(data().get("weekday", 4))


static func done_today() -> bool:
	return GameState.tv_show.get("date", "") == GameState.date and bool(GameState.tv_show.get("done", false))


# The day after a good show, more customers can be in at once.
static func buzz_bonus() -> int:
	return int(GameState.tv_show.get("buzz", 0)) if int(GameState.tv_show.get("buzz_day", -99)) == GameState.day_number else 0


# This week's dish: the unlocked ones take turns, one the pantry can make.
static func pick_dish() -> Dictionary:
	var unlocked := GameData.dishes.filter(func(d): return GameData.is_unlocked(d["id"]))
	if unlocked.is_empty():
		return {}
	unlocked.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	var wanted: Dictionary = unlocked[(CookingClass._week() + 3) % unlocked.size()]  # (Not the cooking class's dish the same week.)
	if Pantry.can_make(wanted):
		return wanted
	var makeable := unlocked.filter(func(d): return Pantry.can_make(d))
	return makeable[0] if not makeable.is_empty() else wanted


# Viewers for a plate of `quality` presented with `seconds_left` to spare (-1: too late).
static func viewers_for(quality: float, seconds_left: float) -> int:
	var base := float(data().get("viewers", 800)) * (0.5 + clampf(quality, 0.0, 1.0))
	return int(base + maxf(seconds_left, 0.0) * float(data().get("per_second_left", 6)))


static func make() -> TvShow:
	var show := TvShow.new()
	show.name = "TvShow"
	return show


func _ready() -> void:
	top_level = true
	interactable.radius = 1.3
	interactable.prompt_height = 1.8
	interactable.prompt_for_player = _prompt_for
	interactable.interacted.connect(_on_interacted)
	interactable.enabled = false
	add_child(interactable)
	if buzz_bonus() > 0:
		get_tree().create_timer(10.0, false).timeout.connect(func(): GameEvents.announce(text("buzz")))
	if is_show_day() and not done_today():
		dish = pick_dish()
		if not dish.is_empty() and DayCycle.is_open():
			get_tree().create_timer(16.0, false).timeout.connect(func(): GameEvents.announce(text("morning", { "dish": dish.get("name", "") })))


func _exit_tree() -> void:
	_hide_banner()  # It's on the window itself, so it would stay up over the title screen.


func _process(delta: float) -> void:
	if order != null and not _busy:
		time_left -= delta
		viewers += delta * float(data().get("viewers", 800)) / maxf(float(data().get("seconds", 180)), 1.0)
		_update_banner()
		if time_left <= 0.0:
			_wrap(null, -1.0)
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	var should := _forced or (is_show_day() and DayCycle.doors_open() and not done_today())
	if should and not _shown:
		_arrive()
	elif not should and _shown and not _busy and order == null:
		_leave()


# The debug panel: the crew sets up now, whatever the day or time.
func show_now() -> void:
	GameState.tv_show = { "date": GameState.date }
	if _shown and order == null:
		_leave()
	_forced = true
	_check_left = 0.0


func _arrive() -> void:
	if dish.is_empty():
		dish = pick_dish()
	if dish.is_empty():
		if _forced:
			GameEvents.announce(text("none"))
		_forced = false
		return
	_shown = true
	_build_set()
	interactable.global_position = _set.global_position + _set.global_basis.z * 0.75
	interactable.enabled = true
	GameEvents.announce(text("arrived"))


func _leave() -> void:
	_shown = false
	interactable.enabled = false
	if _set != null:
		_set.queue_free()
		_set = null
	_hide_banner()
	if order != null:
		var board := _board()
		if board != null and order in board.orders:
			board.remove_order(order)
		order = null


func _prompt_for(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if not _shown or _busy or player == null or player.movement_locked or player.in_conversation():
		return ""
	if order == null:
		return text("prompt_start") if player.held_item == null else ""
	var plate := player.held_item as CookedDish
	if plate != null and plate.order == order:
		return text("prompt_present", { "dish": dish.get("name", "") })
	return ""


func _on_interacted(player_index: int) -> void:
	if _prompt_for(player_index).is_empty():
		return
	var player := Player.find(get_tree(), player_index)
	if order == null:
		_go_on_air(player)
	else:
		var plate := player.held_item as CookedDish
		player.set_held_item(null)
		_wrap(player, plate.quality if plate != null else 0.0)


func _go_on_air(player: Player) -> void:
	_busy = true
	var board := _board()
	if board != null:
		order = board.add_delivery(dish, { "kind": "tv", "name": text("order_name"), "regular_id": "" })
		GameState.tv_show = { "date": GameState.date, "started": true }
		time_left = float(data().get("seconds", 180))
		viewers = float(data().get("viewers", 800)) * 0.25
		GameEvents.announce(text("on_air", { "dish": dish.get("name", "") }))
		_show_banner()
		if player != null:
			await TicketPopup.write(_view_manager(), player, order)
	_busy = false


# The plate's presented (quality), or time's up (player null, quality -1).
func _wrap(player: Player, quality: float) -> void:
	var board := _board()
	if order != null and board != null and order in board.orders:
		board.remove_order(order)
	order = null
	var late := quality < 0.0
	var watched := viewers_for(0.0, -1.0) / 2 if late else viewers_for(quality, time_left)
	GameEvents.announce(text("too_late" if late else "wrap", { "dish": dish.get("name", "") }))
	var money := int(float(watched) / 100.0 * float(data().get("pay_per_100", 4)))
	GameState.add_money(money)
	var full := watched >= int(data().get("buzz_viewers", 1200))
	var buzz := int(data().get("buzz", 2)) if full else int(data().get("buzz", 2)) / 2
	GameState.tv_show = { "date": GameState.date, "done": true, "viewers": watched, "buzz_day": GameState.day_number + 1, "buzz": buzz }
	GameEvents.announce(text("result" if full else "result_small", { "viewers": watched, "money": money }))
	if _set != null:
		FloatText.pop(self, _set.global_position + Vector3(0, 2.0, 0), "%d watching!" % watched, Color("F4C04E"))
	SaveGame.save_game()
	_forced = false
	_hide_banner()
	get_tree().create_timer(3.0, false).timeout.connect(func():
		if is_instance_valid(self) and order == null:
			_leave())


# --- The ON AIR banner ---------------------------------------------------------

func _show_banner() -> void:
	_hide_banner()
	_banner = CanvasLayer.new()
	_banner.layer = 40
	get_tree().root.add_child(_banner)
	var holder := CenterContainer.new()
	holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
	holder.position.y = 150
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(holder)
	var panel := PanelContainer.new()
	var style := UiStyle.panel(14.0)
	style.bg_color = Color("2B1E1A")
	style.border_color = RED
	style.set_border_width_all(4)
	panel.add_theme_stylebox_override("panel", style)
	holder.add_child(panel)
	_banner_label = Label.new()
	_banner_label.add_theme_font_size_override("font_size", 26)
	_banner_label.add_theme_color_override("font_color", Color("FFE9D6"))
	panel.add_child(_banner_label)
	_update_banner()


func _update_banner() -> void:
	if _banner_label == null:
		return
	var seconds := maxi(0, ceili(time_left))
	_banner_label.text = "● " + text("banner", { "time": "%d:%02d" % [seconds / 60, seconds % 60], "viewers": _thousands(int(viewers)) })


func _hide_banner() -> void:
	if _banner != null and is_instance_valid(_banner):
		_banner.queue_free()
	_banner = null
	_banner_label = null


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out


# --- The set -------------------------------------------------------------------

func _build_set() -> void:
	var at: Array = data().get("camera", [4.6, -2.9])
	_set = CottageDressing._holder(self, "TvSet", Vector3(float(at[0]), 0.0, float(at[1])))
	_set.rotation.y = deg_to_rad(float(data().get("turn", 0)))
	for angle in [0.0, 2.1, 4.2]:  # The tripod.
		var leg := CottageDressing._cyl(_set, Vector3(sin(angle) * 0.22, 0.55, cos(angle) * 0.22), 0.02, 0.02, 1.15, METAL)
		leg.rotation = Vector3(cos(angle) * 0.2, 0.0, -sin(angle) * 0.2)
	CottageDressing._box(_set, Vector3(0, 1.25, 0), Vector3(0.36, 0.34, 0.62), METAL)  # The camera, lens toward the kitchen (-z).
	var lens := CottageDressing._cyl(_set, Vector3(0, 1.27, -0.4), 0.11, 0.13, 0.22, Color("1A1A1C"))
	lens.rotation.x = PI / 2.0
	CottageDressing._ball(_set, Vector3(0.12, 1.47, 0.2), 0.04, RED)  # Its red recording light.
	for side in [-1.0, 1.0]:  # Studio lights either side, aimed at the kitchen.
		var stand := Node3D.new()
		stand.position = Vector3(side * 1.1, 0.0, 0.25)
		_set.add_child(stand)
		CottageDressing._cyl(stand, Vector3(0, 0.85, 0), 0.025, 0.025, 1.7, METAL)
		var head := CottageDressing._box(stand, Vector3(0, 1.75, -0.05), Vector3(0.42, 0.34, 0.2), METAL)
		head.rotation.x = 0.25
		CottageDressing._box(stand, Vector3(0, 1.74, -0.16), Vector3(0.36, 0.28, 0.02), LAMP).rotation.x = 0.25
		var light := SpotLight3D.new()
		light.light_color = Color(1.0, 0.95, 0.85)
		light.light_energy = 1.4
		light.spot_range = 7.0
		light.spot_angle = 35.0
		light.position = Vector3(0, 1.75, -0.2)
		light.rotation.x = -0.25
		stand.add_child(light)
	CottageDressing._cyl(_set, Vector3(-0.75, 1.12, 0.1), 0.025, 0.025, 2.24, METAL)  # The ON AIR sign's pole.
	var sign := CottageDressing._box(_set, Vector3(-0.75, 2.35, 0.1), Vector3(0.7, 0.24, 0.06), Color("2B1E1A"))
	sign.name = "OnAirSign"
	var words := Label3D.new()
	words.text = "ON AIR"
	words.font_size = 44
	words.pixel_size = 0.0035
	words.modulate = RED
	words.outline_size = 0
	words.position = Vector3(-0.75, 2.35, 0.14)
	_set.add_child(words)
	var back := words.duplicate() as Label3D
	back.position = Vector3(-0.75, 2.35, 0.06)
	back.rotation.y = PI
	_set.add_child(back)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.4, 0.6)
	shape.shape = box
	shape.position = Vector3(0, 0.7, 0)
	body.add_child(shape)
	_set.add_child(body)


func _board() -> OrderBoard:
	var wheel := get_tree().get_first_node_in_group(TicketWheel.GROUP) as TicketWheel
	return wheel.order_board if wheel != null else null


func _view_manager() -> ViewManager:
	var managers := get_tree().root.find_children("*", "ViewManager", true, false)
	return managers[0] if not managers.is_empty() else null

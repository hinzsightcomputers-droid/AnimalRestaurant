# StageReveal: the morning after the crew built a stage (GameState.stage_news),
# or the first time the game's started after. Red curtains cover the screen
# with "Grand reopening!", the new stage's name and what's new (data/
# stage_flow.json "reveal", the stage's new_things in data/stages.json); any
# player's interact (or a few seconds) opens them on the new restaurant with
# confetti. The chefs wait until it's done. DayManager opens it.
class_name StageReveal
extends CanvasLayer

signal finished

const CURTAIN_COLOR := Color("b3262b")
const CURTAIN_FOLD := Color("8a1a20")
const OPEN_SECONDS := 1.6
const AUTO_OPEN := 9.0      # Opens by itself after this long.
const READY_AFTER := 1.2    # Interact does nothing before this (a held button from loading).

var stage := 2
var _left: Control
var _right: Control
var _card: Control
var _confetti: Array[CPUParticles2D] = []
var _shown := 0.0
var _opening := false
var _locked: Array[Player] = []  # Chefs held still while the curtains are shut.


static func open(host: Node, for_stage: int) -> StageReveal:
	var reveal := StageReveal.new()
	reveal.stage = for_stage
	reveal.layer = 70
	reveal.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(reveal)
	return reveal


func _ready() -> void:
	visible = false
	while Player.find(get_tree(), 0) == null:  # Not over the account picker: once a chef's in.
		await get_tree().process_frame
	visible = true
	var words := StageFlow.section("reveal")
	var record := Stages.info(stage)
	_left = _curtain(true)
	_right = _curtain(false)
	var center := CenterContainer.new()  # A dark card over the curtains' seam, the words on it.
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var backing := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.22, 0.04, 0.06, 0.88)
	style.border_color = UiStyle.color("lantern_yellow").darkened(0.15)
	style.set_border_width_all(5)
	style.set_corner_radius_all(22)
	style.set_content_margin_all(36)
	style.shadow_color = Color(0, 0, 0, 0.4)
	style.shadow_size = 20
	backing.add_theme_stylebox_override("panel", style)
	center.add_child(backing)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 10)
	backing.add_child(column)
	_card = center
	column.add_child(_label(String(words.get("title", "Grand reopening!")), 64, UiStyle.color("lantern_yellow"), true))
	column.add_child(_label(String(words.get("subtitle", "Welcome to the [stage_name]")).replace("[stage_name]", String(record.get("name", ""))), 34, UiStyle.color("cream"), true))
	var things := StageFlow.new_things(stage)
	if not things.is_empty():
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 10)
		column.add_child(gap)
		column.add_child(_label(String(words.get("new_heading", "What's new")), 26, UiStyle.color("peach"), true))
		for thing in things:
			column.add_child(_label("✦  " + String(thing), 22, UiStyle.color("cream"), false))
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 18)
	column.add_child(gap2)
	var press := _label(String(words.get("press", "Press interact to open the doors")), 20, UiStyle.color("tan"), false)
	column.add_child(press)
	var blink := create_tween().set_loops()
	blink.tween_property(press, "modulate:a", 0.35, 0.7)
	blink.tween_property(press, "modulate:a", 1.0, 0.7)
	_card.modulate.a = 0.0
	create_tween().tween_property(_card, "modulate:a", 1.0, 0.6).set_delay(0.3)
	_shown = 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	_shown += delta
	if not _opening:
		for i in InputSetup.MAX_PLAYERS:
			var player := Player.find(get_tree(), i)
			if player != null and not player in _locked and not player.movement_locked:
				player.movement_locked = true
				_locked.append(player)
	if not _opening and _shown >= AUTO_OPEN:
		open_curtains()


func _unhandled_input(event: InputEvent) -> void:
	if _opening or not visible:
		return
	get_viewport().set_input_as_handled()
	if _shown < READY_AFTER:
		return
	for player_index in InputSetup.MAX_PLAYERS:
		if event.is_action_pressed(InputSetup.action_name(player_index, "interact")) or event.is_action_pressed("ui_accept"):
			open_curtains()
			return


func open_curtains() -> void:
	if _opening:
		return
	_opening = true
	for player in _locked:
		if is_instance_valid(player):
			player.movement_locked = false
	_locked.clear()
	var width := get_viewport().get_visible_rect().size.x
	var tween := create_tween().set_parallel()
	tween.tween_property(_card, "modulate:a", 0.0, 0.3)
	tween.tween_property(_left, "position:x", -width * 0.56, OPEN_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT).set_delay(0.2)
	tween.tween_property(_right, "position:x", width * 1.06, OPEN_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT).set_delay(0.2)
	get_tree().create_timer(0.6, true, false, true).timeout.connect(_burst)
	await get_tree().create_timer(OPEN_SECONDS + 3.2, true, false, true).timeout
	finished.emit()
	queue_free()


# Confetti from both top corners, out over the room.
func _burst() -> void:
	var size := get_viewport().get_visible_rect().size
	for corner in [Vector2(0.0, -10.0), Vector2(size.x, -10.0)]:
		var confetti := CPUParticles2D.new()
		confetti.position = corner
		confetti.amount = 160
		confetti.lifetime = 3.4
		confetti.one_shot = true
		confetti.explosiveness = 0.85
		confetti.direction = Vector2(1.0 if corner.x == 0.0 else -1.0, 0.6)
		confetti.spread = 35.0
		confetti.initial_velocity_min = 380.0
		confetti.initial_velocity_max = 900.0
		confetti.gravity = Vector2(0, 520)
		confetti.damping_min = 40.0
		confetti.damping_max = 90.0
		confetti.angular_velocity_min = -540.0
		confetti.angular_velocity_max = 540.0
		confetti.scale_amount_min = 6.0
		confetti.scale_amount_max = 11.0
		var colors := Gradient.new()
		colors.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
		colors.colors = PackedColorArray([UiStyle.color("lantern_yellow"), UiStyle.color("gingham_red"), UiStyle.color("leaf_green"), UiStyle.color("peach"), Color("7fc8f8")])
		confetti.color_initial_ramp = colors
		add_child(confetti)
		confetti.emitting = true
		_confetti.append(confetti)


func _curtain(left: bool) -> Control:
	var size := get_viewport().get_visible_rect().size
	var curtain := Control.new()
	curtain.size = Vector2(size.x * 0.52, size.y)
	curtain.position = Vector2(0.0 if left else size.x * 0.48, 0.0)
	add_child(curtain)
	var cloth := ColorRect.new()
	cloth.color = CURTAIN_COLOR
	cloth.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.add_child(cloth)
	var folds := 7
	for i in folds:  # Darker folds down the cloth.
		var fold := ColorRect.new()
		fold.color = CURTAIN_FOLD
		fold.size = Vector2(curtain.size.x / folds * 0.28, size.y)
		fold.position = Vector2(curtain.size.x / folds * (i + 0.6), 0)
		curtain.add_child(fold)
	var trim := ColorRect.new()  # Gold along the meeting edge.
	trim.color = UiStyle.color("lantern_yellow").darkened(0.15)
	trim.size = Vector2(10, size.y)
	trim.position = Vector2(curtain.size.x - 10 if left else 0.0, 0)
	curtain.add_child(trim)
	var valance := ColorRect.new()
	valance.color = CURTAIN_FOLD.darkened(0.2)
	valance.size = Vector2(curtain.size.x, 46)
	curtain.add_child(valance)
	return curtain


func _label(text: String, font_size: int, color: Color, title: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.25, 0.05, 0.05))
	label.add_theme_constant_override("outline_size", 10 if title else 6)
	if title:
		UiStyle.title(label)
	return label

# MakeoverPicker: stage 5's "pick the restaurant's signature look" (Makeover,
# data/makeovers.json). Three cards along the bottom of the screen over the
# room; moving to a card tries that look on the room behind, choosing keeps it
# (GameState.makeover, saved). The chefs are held still while it's up (not a
# pause: a paused game stops drawing the room, and the room is the preview). Cancel only works
# when a look was already picked (the debug panel's re-pick), and puts it back.
class_name MakeoverPicker
extends CanvasLayer

signal closed

const CARD_SIZE := Vector2(300, 128)

var makeover: Makeover
var _locked: Array[Player] = []  # Chefs held still while it's up.
var _cards: Array[Button] = []


static func open(for_makeover: Makeover) -> MakeoverPicker:
	var picker := MakeoverPicker.new()
	picker.makeover = for_makeover
	picker.layer = 60
	picker.process_mode = Node.PROCESS_MODE_ALWAYS
	for_makeover.get_tree().root.add_child(picker)
	return picker


func _ready() -> void:
	var bottom := MarginContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.add_theme_constant_override("margin_bottom", 16)
	add_child(bottom)
	var center := CenterContainer.new()
	bottom.add_child(center)
	var panel := PanelContainer.new()
	var style := UiStyle.panel(12.0)
	style.shadow_color = Color(0, 0, 0, 0.3)
	style.shadow_size = 14
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	var title := Label.new()
	title.text = Makeover.text("title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiStyle.title(title)
	title.add_theme_font_size_override("font_size", 24)
	column.add_child(title)
	var hint := Label.new()
	hint.text = Makeover.text("hint")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", UiStyle.role("text", "body"))
	column.add_child(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	for key in Makeover.keys():
		row.add_child(_card(String(key)))
	var start := Makeover.keys().find(GameState.makeover)
	if not _cards.is_empty():
		_cards[maxi(start, 0)].grab_focus()


func _card(key: String) -> Button:
	var record := Makeover.look(key)
	var card := Button.new()
	card.custom_minimum_size = CARD_SIZE
	card.name = key
	card.focus_entered.connect(func(): makeover.show_look(key))
	card.mouse_entered.connect(func(): card.grab_focus())
	card.pressed.connect(_choose.bind(key))
	var inside := MarginContainer.new()
	inside.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		inside.add_theme_constant_override("margin_" + side, 8)
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(inside)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inside.add_child(column)
	var name_label := Label.new()
	name_label.text = String(record.get("name", key))
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiStyle.title(name_label)
	name_label.add_theme_font_size_override("font_size", 21)
	column.add_child(name_label)
	var chips := HBoxContainer.new()
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_theme_constant_override("separation", 8)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(chips)
	for swatch in record.get("swatches", []):
		var chip := Panel.new()
		chip.custom_minimum_size = Vector2(36, 16)
		var chip_style := StyleBoxFlat.new()
		chip_style.bg_color = Color(String(swatch))
		chip_style.set_corner_radius_all(6)
		chip_style.border_color = Color(0, 0, 0, 0.25)
		chip_style.set_border_width_all(2)
		chip.add_theme_stylebox_override("panel", chip_style)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chips.add_child(chip)
	var words := Label.new()
	words.text = String(record.get("words", ""))
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.custom_minimum_size = Vector2(CARD_SIZE.x - 28, 0)
	words.add_theme_font_size_override("font_size", 14)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(words)
	_cards.append(card)
	return card


func _process(_delta: float) -> void:
	for i in InputSetup.MAX_PLAYERS:  # (Chefs who join meanwhile too.)
		var player := Player.find(get_tree(), i)
		if player != null and not player in _locked and not player.movement_locked:
			player.movement_locked = true
			player.velocity = Vector3.ZERO
			_locked.append(player)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not GameState.makeover.is_empty():
		get_viewport().set_input_as_handled()
		makeover.show_look(GameState.makeover)
		_close()


func _choose(key: String) -> void:
	GameState.makeover = key
	makeover.show_look(key)
	SaveGame.save_game()
	GameEvents.announce(Makeover.text("chosen", { "name": Makeover.look(key).get("name", key) }))
	_close()


func _close() -> void:
	for player in _locked:
		if is_instance_valid(player):
			player.movement_locked = false
			player.ignore_interact_until_released()  # (The press that chose isn't an interact too.)
	_locked.clear()
	closed.emit()
	queue_free()

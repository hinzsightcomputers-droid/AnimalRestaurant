# StarLetter: the letter on the evening a star is won (StageFlow, data/
# stage_flow.json "letter"), over the end-of-day summary: a sealed envelope
# that opens to a cream page with a gold star, the news and, when the next
# stage can be bought now, a button to the Renovation. Runs while the game is
# paused. The summary screen opens it (open) and hears `see_renovation` or `closed`.
class_name StarLetter
extends CanvasLayer

signal closed
signal see_renovation

const PAGE_SIZE := Vector2(620, 0)
const OPEN_SECONDS := 0.45

var _page: PanelContainer
var _see: Button
var _close: Button
var _shown_at := 0.0


static func open(host: Node) -> StarLetter:
	var letter := StarLetter.new()
	letter.layer = 60
	letter.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(letter)
	return letter


func _ready() -> void:
	StageFlow.mark_letter_read()
	var letter := StageFlow.section("letter")
	var shade := ColorRect.new()
	shade.color = Color(0.08, 0.04, 0.02, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_page = PanelContainer.new()
	_page.custom_minimum_size = PAGE_SIZE
	var style := UiStyle.panel(26.0)
	style.bg_color = Color("FFF3DC")  # Letter paper, lighter than the panels.
	style.border_color = UiStyle.color("lantern_yellow").darkened(0.25)
	style.set_border_width_all(6)
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 18
	_page.add_theme_stylebox_override("panel", style)
	center.add_child(_page)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_page.add_child(column)

	var star := Label.new()  # The seal.
	star.text = "★".repeat(clampi(GameState.stars, 1, Rating.MAX_STARS))
	star.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	star.add_theme_font_size_override("font_size", 38)
	star.add_theme_color_override("font_color", UiStyle.color("lantern_yellow").darkened(0.1))
	star.add_theme_color_override("font_outline_color", UiStyle.color("wood"))
	star.add_theme_constant_override("outline_size", 8)
	column.add_child(star)
	var from := Label.new()
	from.text = String(letter.get("from", ""))
	from.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiStyle.title(from)
	from.add_theme_font_size_override("font_size", 26)
	from.add_theme_color_override("font_color", UiStyle.role("text", "title"))
	column.add_child(from)
	column.add_child(HSeparator.new())
	for paragraph in StageFlow.letter_paragraphs():
		var label := Label.new()
		label.text = paragraph
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size = Vector2(PAGE_SIZE.x - 54, 0)
		label.add_theme_font_size_override("font_size", 18)
		label.add_theme_color_override("font_color", UiStyle.role("text", "body"))
		column.add_child(label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 18)
	column.add_child(buttons)
	if StageFlow.can_renovate():
		_see = Button.new()
		_see.text = String(letter.get("see_button", "See the renovation"))
		_see.custom_minimum_size = Vector2(230, 48)
		_see.pressed.connect(func(): _finish(true))
		buttons.add_child(_see)
	_close = Button.new()
	_close.text = String(letter.get("close_button", "Close"))
	_close.custom_minimum_size = Vector2(150, 48)
	_close.pressed.connect(func(): _finish(false))
	buttons.add_child(_close)

	# It unfolds: grows from a thin envelope slit.
	_page.pivot_offset = Vector2.ZERO
	_page.modulate.a = 0.0
	_page.scale = Vector2(1.0, 0.05)
	await get_tree().process_frame
	_page.pivot_offset = _page.size * 0.5
	var tween := create_tween().set_parallel()
	tween.tween_property(_page, "modulate:a", 1.0, OPEN_SECONDS * 0.6)
	tween.tween_property(_page, "scale", Vector2.ONE, OPEN_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_shown_at = Time.get_ticks_msec() / 1000.0
	(_see if _see != null else _close).grab_focus()


func is_ready_for_input() -> bool:
	return Time.get_ticks_msec() / 1000.0 - _shown_at > OPEN_SECONDS + 0.4 and _shown_at > 0.0


# Back (Escape, B) closes it; interact presses the focused button.
func _unhandled_input(event: InputEvent) -> void:
	get_viewport().set_input_as_handled()  # Nothing reaches the summary under it.
	if not is_ready_for_input():
		return
	if event.is_action_pressed("ui_cancel"):
		_finish(false)
		return
	for player_index in InputSetup.MAX_PLAYERS:
		if event.is_action_pressed(InputSetup.action_name(player_index, "interact")):
			var focused := get_viewport().gui_get_focus_owner() as Button
			if focused != null:
				focused.pressed.emit()
			return


func _finish(to_renovation: bool) -> void:
	if not is_ready_for_input():
		return
	_shown_at = 0.0
	SaveGame.save_game()
	if to_renovation:
		see_renovation.emit()
	closed.emit()
	queue_free()

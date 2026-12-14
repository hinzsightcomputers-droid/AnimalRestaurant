# GuestBook: what out-of-town visitors (BusVisitors, data/visitors.json) write
# on their way out, kept in GameState.guest_book, and the open book on a
# lectern by the front door where you read it ("Read the guest book"): a
# cream page, a few entries a page, newest first, with any postcard each sent.
# Opening it pauses the game; Back (Escape, B) or Close shuts it.
class_name GuestBook
extends CanvasLayer

const PER_PAGE := 4
const PAGE_SIZE := Vector2(680, 0)
const LEATHER := Color("7A3B2A")
const PAPER := Color("FFF6E2")

var page := 0
var _column: VBoxContainer
var _entries: VBoxContainer
var _page_label: Label
var _prev: Button
var _next: Button
var _close: Button
var _map_button: Button
var _title: Label
var _map: TownMapView
var _on_map := false  # Showing the map page instead of the entries.
var _shown_at := 0.0
var _was_paused := false


# A visitor signs on the way out: `quality` is how their meal went (-1: never served).
static func sign(visitor: Dictionary, species: String, dish: String, quality: float) -> Dictionary:
	var lines: Dictionary = BusVisitors.data().get("book_lines", {})
	var kind := "sorry" if quality < 0.0 else ("great" if quality >= float(BusVisitors.data().get("great_quality", 0.8)) else "good")
	var pool: Array = lines.get(kind, lines.get("good", ["Thank you!"]))
	var values := { "name": visitor.get("name", ""), "town": visitor.get("town", ""), "dish": dish if dish != "" else "food" }
	var entry := { "name": values["name"], "town": values["town"], "species": species, "dish": dish, "kind": kind,
		"line": String(pool.pick_random()).format(values), "day": GameState.day_number, "date": GameClock.today() }
	GameState.guest_book.append(entry)
	var keeps := int(BusVisitors.data().get("book_keeps", 60))
	while GameState.guest_book.size() > keeps:  # The oldest pages come out; postcards on their way still find theirs.
		GameState.guest_book.pop_front()
		for due in GameState.postcards_due:
			due["entry"] = int(due["entry"]) - 1
	if kind != "sorry" and not GameState.postcards_due.any(func(d): return int(d.get("day", 0)) > GameState.day_number and _same_trip(d, entry)):
		var days: Array = BusVisitors.data().get("postcard_days", [2, 4])  # One postcard a trip, from whoever liked it.
		GameState.postcards_due.append({ "entry": GameState.guest_book.size() - 1, "day": GameState.day_number + randi_range(int(days[0]), int(days[1])) })
	return entry


static func _same_trip(due: Dictionary, entry: Dictionary) -> bool:
	var index := int(due.get("entry", -1))
	if index < 0 or index >= GameState.guest_book.size():
		return false
	var other: Dictionary = GameState.guest_book[index]
	return other.get("town", "") == entry["town"] and int(other.get("day", -1)) == int(entry["day"])


# Postcards whose day has come: a MyFone message each, kept on the entry. Returns how many.
static func deliver_postcards() -> int:
	var sent := 0
	for due in GameState.postcards_due.duplicate():
		if int(due.get("day", 0)) > GameState.day_number:
			continue
		GameState.postcards_due.erase(due)
		var index := int(due.get("entry", -1))
		if index < 0 or index >= GameState.guest_book.size():
			continue
		var entry: Dictionary = GameState.guest_book[index]
		var values := { "name": entry.get("name", ""), "town": entry.get("town", ""), "dish": entry.get("dish", "") if entry.get("dish", "") != "" else "cooking" }
		var line := String(BusVisitors.data().get("postcards", ["Greetings from {town}! {name}"]).pick_random()).format(values)
		entry["postcard"] = line
		GameEvents.announce(BusVisitors.text("postcard", { "name": values["name"], "town": values["town"], "line": line }))
		sent += 1
	return sent


# The lectern with the open book, by the front door (data/visitors.json "lectern").
static func place_lectern(parent: Node3D) -> Node3D:
	var record: Dictionary = BusVisitors.data().get("lectern", {})
	var at: Array = record.get("at", [6.75, 4.2])
	var lectern := CottageDressing._holder(parent, "GuestBookLectern", Vector3(float(at[0]), 0.0, float(at[1])))
	lectern.rotation.y = deg_to_rad(float(record.get("turn", -90)))
	CottageDressing._box(lectern, Vector3(0, 0.03, 0), Vector3(0.44, 0.06, 0.36), CottageDressing.DARK_WOOD)
	CottageDressing._box(lectern, Vector3(0, 0.5, 0), Vector3(0.12, 0.9, 0.12), CottageDressing.DARK_WOOD)
	var top := CottageDressing._box(lectern, Vector3(0, 0.98, 0.02), Vector3(0.52, 0.05, 0.4), CottageDressing.BARREL)
	top.rotation.x = -0.35
	var cover := CottageDressing._box(lectern, Vector3(0, 1.02, 0.03), Vector3(0.48, 0.02, 0.32), LEATHER)
	cover.rotation.x = -0.35
	for side in [-1.0, 1.0]:  # The open pages, a little curled.
		var sheet := CottageDressing._box(lectern, Vector3(side * 0.11, 1.04, 0.03), Vector3(0.2, 0.02, 0.28), PAPER)
		sheet.rotation.x = -0.35
		sheet.rotation.z = side * -0.06
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.45, 1.1, 0.4)
	shape.shape = box
	shape.position = Vector3(0, 0.55, 0)
	body.add_child(shape)
	lectern.add_child(body)
	var spot := Interactable.new()
	spot.name = "Interactable"
	spot.prompt = BusVisitors.text("prompt")
	spot.radius = 1.1
	spot.prompt_height = 1.5
	spot.position = Vector3(0, 0, 0.55)
	spot.interacted.connect(func(_index: int): open(parent))
	lectern.add_child(spot)
	return lectern


static func open(host: Node) -> GuestBook:
	var book := GuestBook.new()
	book.layer = 60
	book.process_mode = Node.PROCESS_MODE_ALWAYS
	host.get_tree().root.add_child(book)
	return book


func pages() -> int:
	return maxi(1, ceili(float(GameState.guest_book.size()) / PER_PAGE))


func _ready() -> void:
	_was_paused = get_tree().paused
	get_tree().paused = true
	var shade := ColorRect.new()
	shade.color = Color(0.08, 0.04, 0.02, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var cover := PanelContainer.new()
	cover.custom_minimum_size = PAGE_SIZE
	var style := UiStyle.panel(26.0)
	style.bg_color = PAPER
	style.border_color = LEATHER
	style.set_border_width_all(10)
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 18
	cover.add_theme_stylebox_override("panel", style)
	center.add_child(cover)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 10)
	cover.add_child(_column)
	var title := Label.new()
	_title = title
	title.text = BusVisitors.text("title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiStyle.title(title)
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", LEATHER)
	_column.add_child(title)
	_column.add_child(HSeparator.new())
	_entries = VBoxContainer.new()
	_entries.add_theme_constant_override("separation", 12)
	_column.add_child(_entries)
	_map = TownMapView.new()
	_map.visible = false
	_column.add_child(_map)
	_page_label = Label.new()
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.add_theme_font_size_override("font_size", 15)
	_page_label.add_theme_color_override("font_color", UiStyle.role("text", "body"))
	_column.add_child(_page_label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 18)
	_column.add_child(buttons)
	_prev = _button(buttons, "<  Newer", func(): _turn(-1))
	_map_button = _button(buttons, BusVisitors.text("map_button"), _toggle_map)
	_close = _button(buttons, "Close", _finish)
	_next = _button(buttons, "Older  >", func(): _turn(1))
	_show()
	_shown_at = Time.get_ticks_msec() / 1000.0
	_close.grab_focus()


func _button(row: HBoxContainer, words: String, then: Callable) -> Button:
	var button := Button.new()
	button.text = words
	button.custom_minimum_size = Vector2(140, 46)
	button.pressed.connect(then)
	row.add_child(button)
	return button


# The map page, or back to the entries.
func _toggle_map() -> void:
	_on_map = not _on_map
	_show()


func _turn(by: int) -> void:
	page = clampi(page + by, 0, pages() - 1)
	_show()


# The page's entries, newest first.
func _show() -> void:
	_map.visible = _on_map
	_entries.visible = not _on_map
	_page_label.visible = not _on_map
	_map_button.text = BusVisitors.text("book_button" if _on_map else "map_button")
	_title.text = BusVisitors.text("map_title" if _on_map else "title")
	if _on_map:
		_map.queue_redraw()
		_prev.disabled = true
		_next.disabled = true
		return
	for child in _entries.get_children():
		child.queue_free()
	var book: Array = GameState.guest_book.duplicate()
	book.reverse()
	if book.is_empty():
		_entries.add_child(_words(BusVisitors.text("empty"), 18, UiStyle.role("text", "body")))
	for entry in book.slice(page * PER_PAGE, (page + 1) * PER_PAGE):
		var block := VBoxContainer.new()
		block.add_theme_constant_override("separation", 2)
		block.add_child(_words("\"%s\"" % entry.get("line", ""), 19, UiStyle.role("text", "body")))
		var who := "- %s%s, from %s" % [entry.get("name", "?"), " the %s" % entry["species"] if String(entry.get("species", "")) != "" else "", entry.get("town", "?")]
		block.add_child(_words(who, 16, LEATHER))
		if String(entry.get("postcard", "")) != "":
			block.add_child(_words("%s \"%s\"" % [BusVisitors.text("postcard_mark"), entry["postcard"]], 15, UiStyle.color("lantern_yellow").darkened(0.45)))
		_entries.add_child(block)
	_page_label.text = BusVisitors.text("page", { "page": page + 1, "pages": pages() })
	_prev.disabled = page <= 0
	_next.disabled = page >= pages() - 1


func _words(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(PAGE_SIZE.x - 60, 0)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _unhandled_input(event: InputEvent) -> void:
	get_viewport().set_input_as_handled()
	if Time.get_ticks_msec() / 1000.0 - _shown_at < 0.3:
		return
	if event.is_action_pressed("ui_cancel"):
		_finish()
		return
	for player_index in InputSetup.MAX_PLAYERS:
		if event.is_action_pressed(InputSetup.action_name(player_index, "interact")):
			var focused := get_viewport().gui_get_focus_owner() as Button
			if focused != null:
				focused.pressed.emit()
			return


func _finish() -> void:
	get_tree().paused = _was_paused
	queue_free()

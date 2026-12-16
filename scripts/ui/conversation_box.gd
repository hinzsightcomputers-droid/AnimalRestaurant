# ConversationBox: the dialogue box for one player talking with a regular. Their
# line types out letter by letter (holding interact speeds it up), then either
# waits for interact to continue or shows the player's replies as a list they
# move through with their own up/down and pick with interact (so in co-op each
# player drives their own box). Sits along the bottom of that player's view.
#
# Voices: each letter that appears emits letter_typed, at the current typing
# speed, so a voice can stay in sync. If the speaker's character file has
# "voice": { "blips": "res://folder", "pitch": 1.0 }, the box babbles along like
# speech: a blip per syllable, from the folder's blip for that vowel (blip_a,
# blip_oh...). Each word has its own note (the same every time it's said), its
# first syllable stressed; a line drifts down as it goes and a question rises at
# the end. Blips overlap a little rather than cutting each other off. Instead,
# "sound": "res://..." plays that one sound every "every" letters. Both go a
# little higher when sped up, and a line's emotion (see tell) lifts or lowers
# the voice, e.g. higher when excited. Narration ("(He waves.)") and lines with
# no speaker type out silently.
#
# Names stand out in color: the chef's own name (and Cheddar's nickname for
# them) in PLAYER_NAME_COLOR, each regular's name in their "name_color" from
# their character file (also used for the speaker's name), and the restaurant's
# name in the color picked for it.
#
# Display and input only: CustomerManager asks the questions and applies the answers.
class_name ConversationBox
extends Control

signal chosen(index: int)
signal continued
signal letter_typed(letter: String, speed_scale: float)  # For voices: one per letter shown.

static var bottom_gap := 64    # How far up the screen the box sits (a reel moves it up).
static var show_hint := true   # The "[E] Continue" line (a reel has no use for it).

const GROUP := "conversation_boxes"  # Every open box (the phone waits while anyone is talking).
const LETTERS_PER_SECOND := 32.0
const FAST_SCALE := 3.5          # How much faster text types while interact is held.
const PAUSES := { ".": 0.22, "!": 0.22, "?": 0.22, ",": 0.1, "—": 0.15 }  # Seconds after these letters.
const REPLY_SECONDS := 8.0       # A finished reply moves on by itself after this, if nobody presses.
const TEXT_COLOR := Color("#502312")
const DIM_COLOR := Color("#502312", 0.55)
const PICKED_COLOR := Color("#C2542A")
const PLAYER_NAME_COLOR := Color("#2f7fd8")
const BLIP_VOICES := 3  # Blips that can ring at once.
const VOWEL_BLIPS := { "a": ["a", "ah"], "e": ["e", "eh"], "i": ["i"], "y": ["i"], "o": ["o", "oh"], "u": ["u"] }
const EMOTION_PITCH := {  # How a feeling changes the voice (from the emotion starter).
	&"happy": 1.08, &"joyful": 1.15, &"excited": 1.22, &"surprised": 1.18,
	&"sad": 0.88, &"angry": 0.82, &"nervous": 1.12, &"confused": 0.98,
	&"tired": 0.84, &"shy": 1.06,
}

enum Mode { IDLE, TYPING, CHOOSING, WAITING }

var player_index := 0
var speaker_id := ""  # Regular id, for their voice.

var _speaker := Label.new()  # Inside the name tag.
var _name_tag := PanelContainer.new()  # The guide's bold orange pill on the box's top edge.
var _panel: PanelContainer
var _arrow: ContinueArrow  # Bobs in the corner while the box waits for a press.
var _line := RichTextLabel.new()
var _options := VBoxContainer.new()
var _hint := Label.new()
var _labels: Array[RichTextLabel] = []
var _highlights := {}  # Name -> color, longest names first (see _find_highlights).
var _plain := ""       # The current line as shown, without BBCode tags.
var _option_texts: Array = []
var _selected := 0
var _mode := Mode.IDLE
var _then_choose := false  # After typing: show the options (ask) or wait to continue (tell).
var _typed := 0.0          # Letters shown so far (fractional while typing).
var _pause_left := 0.0
var _wait_left := 0.0
var _armed := false  # True once interact is let go, so a held press doesn't answer or skip by accident.
var _voice := AudioStreamPlayer.new()
var _blip_players: Array[AudioStreamPlayer] = []
var _next_blip := 0
var _voice_pitch := 1.0
var _voice_every := 2
var _blips := {}  # Vowel sound ("a", "oh"...) -> its blip, from the voice's "blips" folder.
var _mood_pitch := 1.0
var _silent := false  # This line is narration or a message, not someone talking.
var _letters_since_voice := 0


# A box for `for_player`, inside their view (`parent`), for regular `speaker` (for their voice).
static func open(parent: Control, for_player: int, speaker := "") -> ConversationBox:
	var box := ConversationBox.new()
	box.player_index = for_player
	box.speaker_id = speaker
	parent.add_child(box)
	return box


# Where a box goes for this player: their own view, or the whole screen if
# there's no view manager (e.g. in tests). `host` keeps the screen layer.
static func parent_for(view_manager: ViewManager, for_player: int, host: Node) -> Control:
	var view := view_manager.view_for(for_player) if view_manager != null else null
	if view != null:
		return view
	var layer := CanvasLayer.new()
	layer.layer = 5
	host.add_child(layer)
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(screen)
	screen.child_exiting_tree.connect(func(_box): layer.queue_free())
	return screen


func _ready() -> void:
	add_to_group(GROUP)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := PanelContainer.new()
	panel.anchor_left = 0.04
	panel.anchor_right = 0.96
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom = -bottom_gap  # Above the announcement line at the bottom of the screen.
	panel.add_theme_stylebox_override("panel", UiStyle.panel(18))
	add_child(panel)

	_panel = panel
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	_build_name_tag()
	_arrow = ContinueArrow.new()
	_arrow.color = UiStyle.role("dialogue", "arrow")
	_arrow.visible = false
	add_child(_arrow)
	_set_up_rich_text(_line, 22)
	_line.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING  # Words don't jump lines as they type.
	_options.add_theme_constant_override("separation", 2)
	_hint.add_theme_font_size_override("font_size", 15)
	_hint.add_theme_color_override("font_color", DIM_COLOR)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var arrow_room := StyleBoxEmpty.new()
	arrow_room.content_margin_right = 26  # The continue arrow sits just right of the hint.
	_hint.add_theme_stylebox_override("normal", arrow_room)
	_hint.visible = show_hint
	column.add_child(Control.new())  # Room under the name tag, which sits on the box's top edge.
	column.get_child(0).custom_minimum_size.y = 6
	for node in [_line, _options, _hint]:
		column.add_child(node)
	add_child(_voice)
	for i in BLIP_VOICES:
		_blip_players.append(AudioStreamPlayer.new())
		add_child(_blip_players[i])
	_load_voice()
	_find_highlights()


# The speaker's name on a rounded orange pill, in the title font.
func _build_name_tag() -> void:
	var pill := StyleBoxFlat.new()
	pill.bg_color = UiStyle.role("dialogue", "name_tag")
	pill.border_color = UiStyle.role("dialogue", "name_outline")
	pill.set_border_width_all(3)
	pill.set_corner_radius_all(40)
	pill.content_margin_left = 18
	pill.content_margin_right = 18
	pill.content_margin_top = 2
	pill.content_margin_bottom = 4
	_name_tag.add_theme_stylebox_override("panel", pill)
	_name_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_tag.visible = false
	_speaker.add_theme_font_size_override("font_size", 22)
	_speaker.add_theme_color_override("font_color", UiStyle.role("dialogue", "name_text"))
	UiStyle.title(_speaker)
	_name_tag.add_child(_speaker)
	add_child(_name_tag)


# The name tag half over the box's top edge near its left end, and the arrow in
# its bottom right corner (the box grows upward with longer lines, so every frame).
func _place_decorations() -> void:
	if _panel == null:
		return
	var box := _panel.get_rect()
	_name_tag.size = _name_tag.get_combined_minimum_size()
	_name_tag.position = box.position + Vector2(28.0, -_name_tag.size.y * 0.55)
	_arrow.position = box.end - Vector2(31.0, 28.0)


func _set_up_rich_text(label: RichTextLabel, font_size: int) -> void:
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("normal_font_size", font_size)
	label.add_theme_font_size_override("bold_font_size", font_size)
	label.add_theme_color_override("default_color", TEXT_COLOR)


# Which names to color: this chef's name (and nickname, if the speaker gave them
# one) and every regular's name.
func _find_highlights() -> void:
	var colors := {}
	for id in GameData.characters:
		var character: Dictionary = GameData.characters[id]
		colors[character["name"]] = Color(character.get("name_color", "#555555"))
	for caller in GameData.callers:  # Townsfolk on the phone.
		colors[caller["name"]] = Color(caller.get("name_color", "#555555"))
	if not GameState.restaurant_name.is_empty():
		colors[GameState.restaurant_name] = Color(GameState.restaurant_color)
	var chef_id := Accounts.id_of(player_index)
	var chef_name := Accounts.name_of(player_index)
	if not chef_name.is_empty():
		colors[chef_name] = PLAYER_NAME_COLOR
	var nickname: String = GameState.regulars.get(speaker_id, {}).get("nicknames", {}).get(chef_id, "")
	if not nickname.is_empty():
		colors[nickname] = PLAYER_NAME_COLOR
	# Longest first, so "The Stove Whisperer" is matched before any shorter name inside it.
	var names := colors.keys()
	names.sort_custom(func(a, b): return a.length() > b.length())
	_highlights.clear()
	for name in names:
		_highlights[name] = colors[name]


# `text` as BBCode with every highlighted name in its color (and bold).
func _highlighted(text: String) -> String:
	var result := text.replace("[", "[lb]")  # Show any brackets as typed.
	var taken: Array = []  # [start, end] spans already highlighted.
	var spans: Array = []  # [start, end, color]
	for name in _highlights:
		var regex := RegEx.create_from_string("\\b%s\\b" % _escape_regex(name))
		for found in regex.search_all(result):
			var overlaps := taken.any(func(s): return found.get_start() < s[1] and found.get_end() > s[0])
			if not overlaps:
				taken.append([found.get_start(), found.get_end()])
				spans.append([found.get_start(), found.get_end(), _highlights[name]])
	spans.sort_custom(func(a, b): return a[0] > b[0])  # Back to front, so earlier positions stay valid.
	for span in spans:
		var color: Color = span[2]
		var word := result.substr(span[0], span[1] - span[0])
		result = result.substr(0, span[0]) + "[color=#%s][b]%s[/b][/color]" % [color.to_html(false), word] + result.substr(span[1])
	return result


static func _escape_regex(text: String) -> String:
	var escaped := ""
	for c in text:
		escaped += "\\" + c if c in "\\^$.|?*+()[]{}" else c
	return escaped


# Type out `speaker` saying `text`, then wait for the player to pick one of
# `options`. Returns the index picked. `emotion` colors the voice (see tell).
func ask(speaker: String, text: String, options: Array, emotion: StringName = &"") -> int:
	_find_highlights()  # A nickname may have been picked since the last line.
	for label in _labels:
		label.queue_free()
	_labels.clear()
	_option_texts = options.duplicate()
	for option in options:
		var label := RichTextLabel.new()
		_set_up_rich_text(label, 20)
		_options.add_child(label)
		_labels.append(label)
	_selected = 0
	_refresh_options()
	_start_typing(speaker, text, true, emotion)
	return await chosen


# Type out `speaker` saying `text`, then wait for interact (or a while to pass).
# `emotion` (e.g. &"excited") is how they feel saying it, for their voice.
func tell(speaker: String, text: String, emotion: StringName = &"") -> void:
	_find_highlights()
	_start_typing(speaker, text, false, emotion)
	await continued


func close() -> void:
	queue_free()


func is_typing() -> bool:
	return _mode == Mode.TYPING


# For a reel (see ReelDirector), which does what a player's presses would.
func is_choosing() -> bool:
	return _mode == Mode.CHOOSING


func is_waiting() -> bool:
	return _mode == Mode.WAITING


func highlighted() -> int:
	return _selected


func last_option() -> int:
	return _option_texts.size() - 1


func highlight(index: int) -> void:
	_selected = index
	_refresh_options()


func pick() -> void:
	_mode = Mode.IDLE
	chosen.emit(_selected)


func move_on() -> void:
	_mode = Mode.IDLE
	continued.emit()


func _process(delta: float) -> void:
	var interact := InputSetup.action_name(player_index, "interact")
	var holding := Input.is_action_pressed(interact)
	if not _armed and not holding:
		_armed = true
	var pressed := _armed and Input.is_action_just_pressed(interact)
	_place_decorations()
	if _mode != Mode.WAITING:
		_arrow.visible = false

	match _mode:
		Mode.TYPING:
			_type(delta, FAST_SCALE if holding else 1.0)
		Mode.CHOOSING:
			if Input.is_action_just_pressed(InputSetup.action_name(player_index, "move_up")):
				_selected = wrapi(_selected - 1, 0, _labels.size())
				_refresh_options()
			elif Input.is_action_just_pressed(InputSetup.action_name(player_index, "move_down")):
				_selected = wrapi(_selected + 1, 0, _labels.size())
				_refresh_options()
			elif pressed:
				_mode = Mode.IDLE
				_armed = false
				chosen.emit(_selected)
		Mode.WAITING:
			if Settings.auto_advance:  # Off (accessibility): it waits for a press.
				_wait_left -= delta
			if pressed or _wait_left <= 0.0:
				_mode = Mode.IDLE
				_armed = false
				continued.emit()


func _start_typing(speaker: String, text: String, then_choose: bool, emotion: StringName) -> void:
	ReelMarkers.mark("line_started", speaker)
	_mood_pitch = EMOTION_PITCH.get(emotion, 1.0)
	_silent = speaker.is_empty() or text.begins_with("(")  # Narration and messages type out without a voice.
	_speaker.text = speaker
	_name_tag.visible = not speaker.is_empty()  # Narration has no one to name.
	_arrow.visible = false
	_line.text = _highlighted(text if text.begins_with("(") else "\"%s\"" % text)  # "(He waves.)" is narration, not speech.
	_plain = _line.get_parsed_text()  # What's shown, without the color tags, for the letter-by-letter typing.
	_line.visible_characters = 0
	_typed = 0.0
	_pause_left = 0.0
	_letters_since_voice = 0
	_then_choose = then_choose
	_options.visible = false
	_hint.text = "Hold %s to speed up" % _button()
	_mode = Mode.TYPING


# Reveal letters at `speed_scale` times the normal speed, pausing after punctuation.
func _type(delta: float, speed_scale: float) -> void:
	if Settings.text_speed >= Settings.INSTANT_TEXT:  # Accessibility: the whole line at once.
		_line.visible_characters = -1
		_finish_typing()
		return
	var total := _plain.length()
	var time := delta
	while time > 0.0 and _line.visible_characters < total:
		if _pause_left > 0.0:
			var used := minf(_pause_left, time)
			_pause_left -= used
			time -= used
			continue
		_typed += time * LETTERS_PER_SECOND * speed_scale * Settings.text_speed
		time = 0.0
		while _line.visible_characters < mini(int(_typed), total):
			var letter := _plain[_line.visible_characters]
			_line.visible_characters += 1
			_on_letter(_line.visible_characters - 1, speed_scale)
			if PAUSES.has(letter):
				_pause_left = PAUSES[letter] / (speed_scale * Settings.text_speed)
				_typed = _line.visible_characters
				break
	if _line.visible_characters >= total:
		_pause_left -= time  # A line can end on punctuation (narration has no closing quote).
		if _pause_left <= 0.0:
			_finish_typing()


func _finish_typing() -> void:
	ReelMarkers.mark("line_finished", _speaker.text)
	_line.visible_characters = -1
	_armed = false  # Let go of interact before it counts, so speeding up doesn't also skip.
	if _then_choose:
		_options.visible = true
		_hint.text = "%s  Pick    Up/Down  Choose" % _button()
		_mode = Mode.CHOOSING
	else:
		_hint.text = "%s  Continue" % _button()
		_wait_left = REPLY_SECONDS
		_mode = Mode.WAITING
		_arrow.visible = true


func _on_letter(at: int, speed_scale: float) -> void:
	var letter := _plain[at]
	letter_typed.emit(letter, speed_scale)
	var sped := 1.15 if speed_scale > 1.0 else 1.0
	if _silent:
		return
	if not _blips.is_empty():
		if _starts_syllable(at):
			_babble(at, sped)
		return
	if _voice.stream == null or not _is_letter(at):
		return  # No voice, or not a letter (spaces, punctuation, digits).
	_letters_since_voice += 1
	if _letters_since_voice >= _voice_every:
		_letters_since_voice = 0
		_voice.pitch_scale = _voice_pitch * _mood_pitch * randf_range(0.92, 1.08) * sped
		_voice.play()


# One syllable: its vowel's blip, on the next free player, at the note the
# word and the line's shape give it.
func _babble(at: int, sped: float) -> void:
	var start := at
	while start > 0 and _is_letter(start - 1):
		start -= 1
	var end := at
	while end < _plain.length() and _is_letter(end):
		end += 1
	var word := _plain.substr(start, end - start).to_lower()
	var stressed := true  # The word's first syllable.
	for i in range(start, at):
		if _starts_syllable(i):
			stressed = false
	var semitones := float(posmod(word.hash(), 5) - 2) + (1.0 if stressed else 0.0)
	var progress := float(at) / maxf(_plain.length(), 1.0)
	var contour := lerpf(1.04, 0.95, progress)  # Sentences drift down...
	if _plain.strip_edges().trim_suffix("\"").ends_with("?") and progress > 0.7:
		contour *= 1.0 + (progress - 0.7) * 0.6  # ...questions lift at the end.
	var player := _blip_players[_next_blip]
	_next_blip = (_next_blip + 1) % _blip_players.size()
	player.stream = _blip_for(at, end)
	player.pitch_scale = _voice_pitch * _mood_pitch * pow(2.0, semitones / 12.0) * contour * randf_range(0.98, 1.02) * sped
	player.volume_db = (-2.0 if stressed else -5.0) + randf_range(-1.0, 1.0)
	player.play()


func _is_letter(at: int) -> bool:
	return _plain[at].to_lower() != _plain[at].to_upper()


# A vowel (y too, except starting a word like "you"), whose sound the blips make.
func _is_vowel(at: int) -> bool:
	var letter := _plain[at].to_lower()
	if letter == "y":
		return at > 0 and _is_letter(at - 1)
	return VOWEL_BLIPS.has(letter)


# Where a syllable starts: the first vowel of each run (the "ea" in "bread" is
# one), or the first letter of a word with no vowels at all ("hmm", "shh").
func _starts_syllable(at: int) -> bool:
	if not _is_letter(at):
		return false
	if _is_vowel(at):
		return at == 0 or not _is_vowel(at - 1)
	if at > 0 and _is_letter(at - 1):
		return false
	var i := at
	while i < _plain.length() and _is_letter(i):
		if _is_vowel(i):
			return false
		i += 1
	return true


# The blip for the vowel at `at`, or the next one before `end` (a random one
# if there's none, like "hmm").
func _blip_for(at: int, end: int) -> AudioStream:
	for i in range(at, end):
		var found: Array = VOWEL_BLIPS.get(_plain[i].to_lower(), []).filter(func(sound): return _blips.has(sound))
		if not found.is_empty():
			return _blips[found.pick_random()]
	return _blips.values().pick_random()


# The speaker's "voice" from their character file, if they have one.
func _load_voice() -> void:
	var voice: Dictionary = GameData.characters.get(speaker_id, {}).get("voice", {})
	var path: String = voice.get("sound", "")
	if not path.is_empty() and ResourceLoader.exists(path):
		_voice.stream = load(path)
	for blip in EmotionLibrary.load_sounds_from_folder(voice.get("blips", "")):
		_blips[blip.resource_path.get_file().get_basename().trim_prefix("blip_")] = blip
	_voice_pitch = voice.get("pitch", 1.0)
	_voice_every = maxi(1, int(voice.get("every", 2)))


func _refresh_options() -> void:
	for i in _labels.size():
		var picked := i == _selected
		_labels[i].text = ("> " if picked else "   ") + _highlighted(_option_texts[i])
		_labels[i].add_theme_color_override("default_color", PICKED_COLOR if picked else TEXT_COLOR)


func _button() -> String:
	return "[%s]" % InputSetup.interact_hint(player_index)


# A small rounded down-pointing triangle that bobs, to say "press to continue".
class ContinueArrow extends Control:
	var color := Color("#E07228")
	var _time := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_time += delta
		queue_redraw()

	func _draw() -> void:
		var bob := sin(_time * 5.0) * 3.0
		var points := PackedVector2Array([Vector2(-9, -6 + bob), Vector2(9, -6 + bob), Vector2(0, 6 + bob)])
		draw_colored_polygon(points, color)
		draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[0]]), color.darkened(0.35), 2.0, true)

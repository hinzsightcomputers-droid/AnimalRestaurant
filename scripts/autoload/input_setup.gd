# InputSetup (autoload): registers input actions for up to 4 local players and
# decides which device (keyboard half or gamepad) drives which player.
# Action names look like "p0_move_left", "p1_interact", etc.
# Gameplay code never reads keys directly. It asks a PlayerInput node,
# which builds these names from its player_index.
#
# Devices are named "keys_left" (WASD + E), "keys_right" (arrows + Enter) and
# "pad_0", "pad_1"... Player 0 starts on keys_left; other players join by pressing
# interact on a device nobody is using yet (see PlayerManager).
extends Node

const MAX_PLAYERS := 4
const DEADZONE := 0.2
const ACTIONS := ["move_left", "move_right", "move_up", "move_down", "interact", "decor_rotate", "decor_next", "decor_store", "decor_done", "phone", "dash", "orders"]

const KEYBOARD_LAYOUTS := {
	"keys_left": {"move_left": KEY_A, "move_right": KEY_D, "move_up": KEY_W, "move_down": KEY_S, "interact": KEY_E, "decor_rotate": KEY_Q, "decor_next": KEY_R, "decor_store": KEY_F, "decor_done": KEY_X, "phone": KEY_TAB, "dash": KEY_SPACE, "orders": KEY_R},
	"keys_right": {"move_left": KEY_LEFT, "move_right": KEY_RIGHT, "move_up": KEY_UP, "move_down": KEY_DOWN, "interact": KEY_ENTER, "decor_rotate": KEY_COMMA, "decor_next": KEY_PERIOD, "decor_store": KEY_SLASH, "decor_done": KEY_BACKSPACE, "phone": KEY_BRACKETRIGHT, "dash": KEY_APOSTROPHE, "orders": KEY_PERIOD},
}
const KEYBOARD_HINTS := {"keys_left": "E", "keys_right": "Enter"}
const PAD_HINT := "A"
const KEYBOARD_MOVE_HINTS := {"keys_left": "WASD", "keys_right": "the arrow keys"}
const PAD_MOVE_HINT := "the stick"
# %s is what the rotate button does: DECOR_ROTATE_WORD, or DECOR_WALL_WORD with wall decor in hand.
const KEYBOARD_DECOR_HINTS := {"keys_left": "E place or pick up (hold to drag), Q %s, R next item, F store, X done", "keys_right": "Enter place or pick up (hold to drag), comma %s, period next item, slash store, Backspace done"}
const PAD_DECOR_HINT := "A place or pick up (hold to drag), X %s, RB next item, Y store, B done"
const DECOR_ROTATE_WORD := "rotate"
const DECOR_WALL_WORD := "up/down"  # Wall decor doesn't turn: the button moves it up or down the wall (DecorateMode.rotate_item).
const KEYBOARD_UP_HINTS := {"keys_left": "W", "keys_right": "Up"}
const KEYBOARD_PHONE_HINTS := {"keys_left": "Tab", "keys_right": "]"}
const PAD_PHONE_HINT := "LB"
const KEYBOARD_DASH_HINTS := {"keys_left": "Space", "keys_right": "' (apostrophe)"}
const PAD_DASH_HINT := "X"
const KEYBOARD_ORDERS_HINTS := {"keys_left": "R", "keys_right": "."}
const PAD_ORDERS_HINT := "RB"
const KEYBOARD_BACK_HINTS := {"keys_left": "X", "keys_right": "Backspace"}
const PAD_BACK_HINT := "B"

# Gamepad stick direction for each move action: [axis, direction].
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_up": [JOY_AXIS_LEFT_Y, -1.0],
	"move_down": [JOY_AXIS_LEFT_Y, 1.0],
}

# Gamepad buttons (d-pad for movement, A / Cross for interact).
const PAD_BUTTONS := {
	"move_left": JOY_BUTTON_DPAD_LEFT,
	"move_right": JOY_BUTTON_DPAD_RIGHT,
	"move_up": JOY_BUTTON_DPAD_UP,
	"move_down": JOY_BUTTON_DPAD_DOWN,
	"interact": JOY_BUTTON_A,
	"decor_rotate": JOY_BUTTON_X,
	"decor_next": JOY_BUTTON_RIGHT_SHOULDER,
	"decor_store": JOY_BUTTON_Y,
	"decor_done": JOY_BUTTON_B,
	"dash": JOY_BUTTON_X,  # (Rotates a piece while decorating.)
	"orders": JOY_BUTTON_RIGHT_SHOULDER,  # (The next piece while decorating.)
	"phone": JOY_BUTTON_LEFT_SHOULDER,  # The chef's phone (Moober Treats). LB: free while playing (menus use it for tabs).
}
# Second buttons for an action. View / Select / Share opens the phone too: it was
# the only phone button once, but players couldn't find it (playtest 2), and
# some pads call it Share, Create, Select or minus.
const PAD_EXTRA_BUTTONS := {
	"phone": JOY_BUTTON_BACK,
}

const TAB_PREV := "ui_tab_prev"  # LB: the tab before, on screens with tabs (chef looks, collections, the summary's pages).
const TAB_NEXT := "ui_tab_next"  # RB: the tab after.

var _devices: Dictionary = {}  # player_index -> device name. Lasts across days (this is an autoload).
# Two players sharing the keyboard (Settings, set from there). Off: nobody joins on
# the arrow keys, and Player 1 on the keyboard can use WASD + E or the arrows + Enter.
var two_on_keyboard := false


# Builds the full action name for one player, e.g. action_name(1, "interact") -> "p1_interact".
static func action_name(player_index: int, action: String) -> String:
	return "p%d_%s" % [player_index, action]


func _ready() -> void:
	for player_index in MAX_PLAYERS:
		for action in ACTIONS:
			var action_id := action_name(player_index, action)
			if not InputMap.has_action(action_id):
				InputMap.add_action(action_id, DEADZONE)
	assign_device(0, "keys_left")
	_add_pad_button("ui_accept", JOY_BUTTON_A)
	_add_pad_button("ui_cancel", JOY_BUTTON_B)
	_add_pad_button(TAB_PREV, JOY_BUTTON_LEFT_SHOULDER)
	_add_pad_button(TAB_NEXT, JOY_BUTTON_RIGHT_SHOULDER)


# Godot's own accept and back actions have no gamepad buttons, so menus (the
# title, the chef picker, settings) couldn't be used with one: A presses, B backs
# out, and LB / RB go to the tab before or after on screens with tabs.
func _add_pad_button(action: String, button_index: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadButton and event.button_index == button_index:
			return
	var button := InputEventJoypadButton.new()
	button.button_index = button_index
	button.device = -1  # Any gamepad.
	InputMap.action_add_event(action, button)


# Players who have a device, in order, e.g. [0, 1].
func active_players() -> Array[int]:
	var result: Array[int] = []
	for player_index in MAX_PLAYERS:
		if _devices.has(player_index):
			result.append(player_index)
	return result


func is_device_used(device: String) -> bool:
	return device in _devices.values()


# Point all of a player's actions at one device (replacing any old one).
func assign_device(player_index: int, device: String) -> void:
	_devices[player_index] = device
	for action in ACTIONS:
		var action_id := action_name(player_index, action)
		InputMap.action_erase_events(action_id)
		for event in _events_for(device, action):
			InputMap.action_add_event(action_id, event)
	if device == "keys_right":  # The arrows are someone else's now (see _events_for).
		for other in _devices:
			if _devices[other] == "keys_left":
				assign_device(other, "keys_left")


# If `event` is an interact press, the device it came from ("" otherwise).
func device_of_interact_press(event: InputEvent) -> String:
	if event is InputEventKey and event.pressed and not event.echo:
		for device in KEYBOARD_LAYOUTS:
			if event.physical_keycode == KEYBOARD_LAYOUTS[device]["interact"]:
				return device if two_on_keyboard or device != "keys_right" else "keys_left"
	if event is InputEventJoypadButton and event.pressed and event.button_index == PAD_BUTTONS["interact"]:
		return "pad_%d" % event.device
	return ""


# Whether `event` came from player `player_index`'s device: their gamepad, or
# the keyboard and mouse for a keyboard player (both halves when they're the
# only one on it; just their half's keys when two share it).
func event_is_from(player_index: int, event: InputEvent) -> bool:
	var device: String = _devices.get(player_index, "")
	if device.begins_with("pad_"):
		return (event is InputEventJoypadButton or event is InputEventJoypadMotion) and event.device == int(device.trim_prefix("pad_"))
	if not KEYBOARD_LAYOUTS.has(device):
		return false
	if event is InputEventMouse:
		return device == "keys_left" or not is_device_used("keys_left")
	if event is InputEventKey:
		if not is_device_used("keys_left") or not is_device_used("keys_right"):
			return true  # The keyboard is all theirs.
		var other: Dictionary = KEYBOARD_LAYOUTS["keys_right" if device == "keys_left" else "keys_left"]
		return not (event as InputEventKey).physical_keycode in other.values()
	return false


# Text for the interact button in prompts, e.g. "E", "Enter" or "A".
func interact_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_HINTS.get(device, PAD_HINT)


# Text for the phone button in prompts, e.g. "Tab" or "LB".
func phone_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_PHONE_HINTS.get(device, PAD_PHONE_HINT)


# Text for the dash button in prompts, e.g. "Space" or "X".
func dash_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_DASH_HINTS.get(device, PAD_DASH_HINT)


# Text for the button that looks through the orders, e.g. "R" or "RB".
func orders_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_ORDERS_HINTS.get(device, PAD_ORDERS_HINT)


# Text for the back button (decor_done) in prompts, e.g. "X" or "B".
func back_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_BACK_HINTS.get(device, PAD_BACK_HINT)


# Text for moving in prompts, e.g. "WASD" or "the stick".
func move_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_MOVE_HINTS.get(device, PAD_MOVE_HINT)


# The Decorate mode controls for this player's device. `on_wall`: wall decor is
# in hand, so the rotate button is named for what it does to that.
func decor_hint(player_index: int, on_wall := false) -> String:
	var device: String = _devices.get(player_index, "")
	return String(KEYBOARD_DECOR_HINTS.get(device, PAD_DECOR_HINT)) % (DECOR_WALL_WORD if on_wall else DECOR_ROTATE_WORD)


# Text for the move-up key, e.g. "W" (or "the stick" on a gamepad).
func up_hint(player_index: int) -> String:
	var device: String = _devices.get(player_index, "")
	return KEYBOARD_UP_HINTS.get(device, PAD_MOVE_HINT)


# The gamepad a player is on, or -1 for a keyboard.
# "keys_left", "keys_right", "pad_0"... ("" if none).
func device_of(player_index: int) -> String:
	return _devices.get(player_index, "")


func pad_of(player_index: int) -> int:
	var device: String = _devices.get(player_index, "")
	return int(device.trim_prefix("pad_")) if device.begins_with("pad_") else -1


func _events_for(device: String, action: String) -> Array[InputEvent]:
	var events: Array[InputEvent] = []
	if KEYBOARD_LAYOUTS.has(device):
		var key := InputEventKey.new()
		key.device = -1  # -1 = any keyboard
		key.physical_keycode = KEYBOARD_LAYOUTS[device][action]
		events.append(key)
		if device == "keys_left" and not two_on_keyboard and not is_device_used("keys_right"):
			# One keyboard player: the arrows and Enter work too.
			var other := InputEventKey.new()
			other.device = -1
			other.physical_keycode = KEYBOARD_LAYOUTS["keys_right"][action]
			events.append(other)
	elif device.begins_with("pad_"):
		var pad := int(device.trim_prefix("pad_"))
		if PAD_AXES.has(action):
			var motion := InputEventJoypadMotion.new()
			motion.device = pad
			motion.axis = PAD_AXES[action][0]
			motion.axis_value = PAD_AXES[action][1]
			events.append(motion)
		var button := InputEventJoypadButton.new()
		button.device = pad
		button.button_index = PAD_BUTTONS[action]
		events.append(button)
		if PAD_EXTRA_BUTTONS.has(action):
			var extra := InputEventJoypadButton.new()
			extra.device = pad
			extra.button_index = PAD_EXTRA_BUTTONS[action]
			events.append(extra)
	return events


# Settings turned two players on the keyboard on or off: rebind whoever is on
# the left half (they get or lose the arrow keys too).
func set_two_on_keyboard(on: bool) -> void:
	two_on_keyboard = on
	for player_index in _devices:
		if _devices[player_index] == "keys_left":
			assign_device(player_index, "keys_left")

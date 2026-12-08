# PlayerScreen: a full menu (buttons, sliders, focus moving with the stick) that
# belongs to one player in split screen, inside their own view, while everyone
# else keeps playing. Godot keeps one focused button per viewport, so the menu
# lives in a SubViewport of its own, and only that player's device gets through
# to it: their gamepad, or the keyboard and mouse for a keyboard player
# (InputSetup.event_is_from). Put the menu under `viewport`.
# Added to a PlayerView like any other UI there, it's laid out at the size the
# rest of that view's UI is (PlayerView fits it) and drawn in that view only.
class_name PlayerScreen
extends SubViewportContainer

var player_index := -1
var viewport := SubViewport.new()


static func open(view_manager: ViewManager, for_player: int, host: Node) -> PlayerScreen:
	var screen := PlayerScreen.new()
	screen.player_index = for_player
	ConversationBox.parent_for(view_manager, for_player, host).add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return screen


func _init() -> void:
	name = "PlayerScreen"
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	viewport.transparent_bg = true
	viewport.handle_input_locally = true
	viewport.gui_embed_subwindows = true
	viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(viewport)


# Only this player's presses reach the menu.
func _propagate_input_event(event: InputEvent) -> bool:
	return InputSetup.event_is_from(player_index, event)

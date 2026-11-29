# LoadingIcon: the game's logo in the bottom right corner of the black screen
# between scenes, bobbing gently so it reads as loading. IrisTransition shows it.
#
# For now it's the main logo (assets/main_logo.png, the start screen's too):
# a proper loading picture is still to come (on Alex's to-do list). The old one,
# the icon's house with steam rising from its chimney (assets/loading_house.png,
# loading_steam.png), is still there: LoadingIcon before 2026-11-29 shows how it moved.
class_name LoadingIcon
extends Control

const LOGO := preload("res://assets/main_logo.png")
const WIDTH_SHARE := 0.36     # The logo's width, as a share of the screen's height.
const MARGIN_SHARE := 0.05    # Its gap from the corner, the same way.
const BOB_SHARE := 0.012      # How far it bobs, the same way.
const BOB_SECONDS := 1.1      # Up and back down.
const FADE_SECONDS := 0.2

var _picture: TextureRect
var _rest_y := 0.0
var _time := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var screen := get_viewport_rect().size
	var logo_size := Vector2(LOGO.get_size()) * (screen.y * WIDTH_SHARE / LOGO.get_width())
	_picture = TextureRect.new()
	_picture.texture = LOGO
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.size = logo_size
	_picture.position = screen - logo_size - Vector2.ONE * screen.y * MARGIN_SHARE
	_picture.pivot_offset = logo_size / 2.0
	add_child(_picture)
	_rest_y = _picture.position.y
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, FADE_SECONDS)


func _process(delta: float) -> void:
	_time += delta
	var wave := sin(_time * TAU / BOB_SECONDS)
	_picture.position.y = _rest_y - (wave * 0.5 + 0.5) * get_viewport_rect().size.y * BOB_SHARE
	_picture.rotation = wave * 0.012


func fade_out() -> void:
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE_SECONDS)
	await tween.finished

# Settings (autoload): what the players picked on the settings screen
# (SettingsScreen): volumes, how fast the close-up cursor moves, and whether
# two players' views join up when they're close (the hybrid camera), and whether
# two players can share the keyboard (off at first: one player, WASD or arrows). Kept in
# user://settings.json, apart from the save, so it's the same for every save;
# defaults come from data/settings.json.
#
# Sound goes through three buses: Master, then Music (the Music autoload) and
# SFX (everything else: any sound player still on Master when it joins the tree
# is moved to SFX). Escape or Start opens the settings screen from anywhere.
extends Node

const PATH := "user://settings.json"
const DATA_PATH := "res://data/settings.json"
const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"
const OPEN_ACTION := "open_settings"

signal changed

var master_volume := 1.0
var music_volume := 0.8
var sfx_volume := 1.0
var pad_cursor_speed := 1.0   # Times CookSession.pad_cursor_speed.
var key_cursor_speed := 1.0   # Times CookSession.cursor_speed.
var hybrid_camera := true
var guide_always := false  # Show the Guide's arrow every day, not just to new chefs.
var two_on_keyboard := false  # Two players can share the keyboard (WASD and the arrows). Off: one player, either set of keys.
var save_slot := 1  # Which restaurant (SaveGame slot) is played: the last one picked on the title.
var cursor_speed_range := Vector2(0.4, 2.0)
# Graphics.
var fullscreen := false
var vsync := true
var max_fps := 0              # 0: no cap.
var render_scale := 1.0       # How sharp the 3D is drawn (lower runs faster on a slow PC); the UI stays sharp.
# Effects: FULL, or LIGHT for a slow GPU (no ambient occlusion or glow, simpler
# far-off trees): about a third less GPU time on the Intel UHD laptop chip.
# Picked by itself the first time on built-in graphics (a laptop chip, a Steam Deck).
var effects := FULL
const FULL := 1
const LIGHT := 0
const EFFECTS := [FULL, LIGHT]
const LIGHT_LOD_THRESHOLD := 4.0  # Pixels of error allowed before a mesh's simpler LOD is used (Godot's default is 1).
# Accessibility.
var text_size := 1.0          # Times the usual size of the dialogue boxes, popups and HUD.
var text_speed := 1.0         # How fast dialogue types out; INSTANT_TEXT shows each line at once.
var auto_advance := true      # A finished line moves on by itself after a while; off: it waits for a press.
const FPS_CHOICES := [0, 30, 60, 120, 144]
const RENDER_SCALES := [1.0, 0.85, 0.7, 0.5]
const TEXT_SIZES := [1.0, 1.15, 1.3]
const TEXT_SPEEDS := [0.6, 1.0, 1.6, 100.0]
const INSTANT_TEXT := 100.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var data := _read_json(DATA_PATH)
	var range_list: Array = data.get("cursor_speed_range", [0.4, 2.0])
	cursor_speed_range = Vector2(float(range_list[0]), float(range_list[1]))
	_apply_values(data.get("defaults", {}))
	if not ReelSandbox.active():  # A reel always sounds the same: the defaults.
		var saved := _read_json(PATH)
		if not saved.has("effects"):  # Never chosen: light on built-in graphics.
			effects = LIGHT if built_in_graphics() else FULL
		_apply_values(saved)
	for bus in [MUSIC_BUS, SFX_BUS]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	_apply_volumes()
	MenuTheme.apply()
	_apply_graphics.call_deferred()  # Once the window is up.
	get_tree().node_added.connect(_on_node_added)
	if not InputMap.has_action(OPEN_ACTION):
		InputMap.add_action(OPEN_ACTION)
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		InputMap.action_add_event(OPEN_ACTION, key)
		var button := InputEventJoypadButton.new()
		button.button_index = JOY_BUTTON_START
		button.device = -1  # Any gamepad.
		InputMap.action_add_event(OPEN_ACTION, button)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(OPEN_ACTION) and get_tree().get_first_node_in_group(SettingsScreen.GROUP) == null:
		get_viewport().set_input_as_handled()
		SettingsScreen.open(get_tree())


# A laptop's or handheld's built-in graphics (Intel UHD / Iris, AMD's
# "Radeon Graphics", a Steam Deck), not a graphics card. Direct3D 12 calls the
# Intel UHD chip discrete, so the name is checked too.
static func built_in_graphics() -> bool:
	if RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return true
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	if "intel" in gpu and not "arc" in gpu:
		return true
	return gpu.contains("radeon(tm) graphics") or gpu.contains("radeon graphics") or gpu.contains("vega") or gpu.contains("custom gpu") or gpu.contains("van gogh")


# Sounds play on the SFX bus, unless they asked for another (Music's are on Music).
func _on_node_added(node: Node) -> void:
	MenuTheme.watch(node)
	MeshDetail.watch(node)  # Code-built balls and rings at a sensible detail.
	if node is WorldEnvironment or node is SubViewport:
		_apply_effects.call_deferred(node)
	if node is SubViewport and render_scale < 1.0:
		_scale_viewport.call_deferred(node)
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		if node.bus == &"Master":
			node.bus = SFX_BUS


# The window, VSync, the frame cap and how sharp the 3D is drawn.
func _apply_graphics() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("movie"):
		return  # Tests and recordings keep their own.
	var mode := DisplayServer.window_get_mode()
	var is_full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if fullscreen != is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps
	get_tree().root.scaling_3d_scale = render_scale
	for viewport in get_tree().root.find_children("*", "SubViewport", true, false):
		_scale_viewport(viewport)
	_apply_all_effects()


# Effects on every environment and view there is (new ones get them as they come).
func _apply_all_effects() -> void:
	_apply_effects(get_tree().root)
	for node in get_tree().root.find_children("*", "WorldEnvironment", true, false) + get_tree().root.find_children("*", "SubViewport", true, false):
		_apply_effects(node)


func _apply_effects(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is Viewport:
		node.mesh_lod_threshold = LIGHT_LOD_THRESHOLD if effects == LIGHT else 1.0
	elif node is WorldEnvironment and node.environment != null:
		var environment: Environment = node.environment
		if not environment.has_meta(&"designed_ssao"):  # What it was made with, to go back to.
			environment.set_meta(&"designed_ssao", environment.ssao_enabled)
			environment.set_meta(&"designed_glow", environment.glow_enabled)
		environment.ssao_enabled = bool(environment.get_meta(&"designed_ssao")) and effects == FULL
		environment.glow_enabled = bool(environment.get_meta(&"designed_glow")) and effects == FULL


# Each player's view is a SubViewport of its own: drawn at the same sharpness.
func _scale_viewport(viewport: SubViewport) -> void:
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = render_scale


func set_value(key: String, value: Variant) -> void:
	_apply_values({ key: value })
	_apply_volumes()
	_apply_graphics()
	save()
	changed.emit()


func save() -> void:
	if ReelSandbox.active():
		return
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Couldn't save settings to %s" % PATH)
		return
	file.store_string(JSON.stringify({
		"master_volume": master_volume, "music_volume": music_volume, "sfx_volume": sfx_volume,
		"pad_cursor_speed": pad_cursor_speed, "key_cursor_speed": key_cursor_speed,
		"hybrid_camera": hybrid_camera,
		"guide_always": guide_always,
		"two_on_keyboard": two_on_keyboard,
		"save_slot": save_slot,
		"fullscreen": fullscreen, "vsync": vsync, "max_fps": max_fps, "render_scale": render_scale, "effects": effects,
		"text_size": text_size, "text_speed": text_speed, "auto_advance": auto_advance,
	}, "\t"))


func _apply_values(values: Dictionary) -> void:
	master_volume = clampf(float(values.get("master_volume", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(values.get("music_volume", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(values.get("sfx_volume", sfx_volume)), 0.0, 1.0)
	pad_cursor_speed = clampf(float(values.get("pad_cursor_speed", pad_cursor_speed)), cursor_speed_range.x, cursor_speed_range.y)
	key_cursor_speed = clampf(float(values.get("key_cursor_speed", key_cursor_speed)), cursor_speed_range.x, cursor_speed_range.y)
	hybrid_camera = bool(values.get("hybrid_camera", hybrid_camera))
	guide_always = bool(values.get("guide_always", guide_always))
	two_on_keyboard = bool(values.get("two_on_keyboard", two_on_keyboard))
	save_slot = clampi(int(values.get("save_slot", save_slot)), 1, SaveGame.SLOTS)
	fullscreen = bool(values.get("fullscreen", fullscreen))
	vsync = bool(values.get("vsync", vsync))
	max_fps = int(values.get("max_fps", max_fps))
	render_scale = clampf(float(values.get("render_scale", render_scale)), 0.5, 1.0)
	effects = LIGHT if int(values.get("effects", effects)) == LIGHT else FULL
	text_size = clampf(float(values.get("text_size", text_size)), 1.0, 1.3)
	text_speed = clampf(float(values.get("text_speed", text_speed)), 0.6, INSTANT_TEXT)
	auto_advance = bool(values.get("auto_advance", auto_advance))
	InputSetup.set_two_on_keyboard(two_on_keyboard)


func _apply_volumes() -> void:
	for pair in [["Master", master_volume], [MUSIC_BUS, music_volume], [SFX_BUS, sfx_volume]]:
		var bus := AudioServer.get_bus_index(pair[0])
		if bus >= 0:
			AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(pair[1], 0.0001)))
			AudioServer.set_bus_mute(bus, pair[1] <= 0.0)


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

# Sink: where the dishes get washed. Spare dish bins wait on their own counter
# at the far left (take one to clear tables with, see DiningTable); bring one back full and
# wash its dishes in a close-up (see WashAction), which racks them clean on
# the right. The stove takes a clean plate from the rack for every dine-in
# order, so when the rack runs dry, someone has to wash up.
class_name Sink
extends Station

const GROUP := "sink"
const PLATE_MODEL := "res://design/restaurant/plate.glb"
const COUNTER_TOP := 0.9
const PLATE_SIZE := 0.2                   # A racked plate's across...
const PLATE_THICK := 0.0162               # ...and how thick it is...
const PLATE_LEAN := 0.07                  # ...leaning a little (radians), all the same way.
const RESULT_SHOW_TIME := 0.5
const BIN_NEST := 0.035                   # How much higher each stacked bin sits.

@export var view_manager: ViewManager     # For the close-up's mouse aiming (found if not set).
@export var start_plates := 10
@export var bins := 2
@export var rack_slots := 14              # How many plates the rack shows (it holds any number).
@export var bin_spot := Vector3(-0.775, COUNTER_TOP, 0.0)  # Where spare bins stack (clear of the one being washed).
@export var rack_spot := Vector3(0.8, COUNTER_TOP, -0.05)   # The middle of the rack.
@export var rack_width := 0.34            # From the first slot to the last (plates never overlap: they're PLATE_THICK).
@export_group("Close-up")
@export var closeup_scene: PackedScene
@export var recipe: CookRecipe
@export var closeup_look_offset := Vector3(0.0, 0.9, 0.05)
@export var closeup_zoom: CameraZoomSettings   # Its yaw is turned to match the sink.

var plates := 0                           # Clean, on the rack.
var bins_here := 0
var session: CookSession = null
var _washer: Player = null
var _bin: DishBin = null
var _bin_models: Array[DishBinModel] = []
var _rack_plates := Node3D.new()


func _ready() -> void:
	super._ready()
	add_to_group(GROUP)
	interactable.prompt_for_player = _prompt_for
	plates = start_plates
	bins_here = bins
	for i in bins:
		var model := DishBinModel.new()
		model.position = bin_spot + Vector3(0.0, i * BIN_NEST, 0.0)
		visual.add_child(model)
		_bin_models.append(model)
	var rack := KitchenProps.dish_rack(rack_slots, _rack_step(), PLATE_SIZE * 0.5)
	rack.position = rack_spot
	visual.add_child(rack)
	visual.add_child(_rack_plates)
	_refresh()


func _prompt_for(player_index: int) -> String:
	if session != null:
		return ""
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return ""
	var bin := player.held_item as DishBin
	if bin != null:
		return "Put the bin back" if bin.dishes.is_empty() else "Wash dishes"
	if player.held_item == null and bins_here > 0:
		return "Take dish bin"
	return ""


func _on_interacted(player_index: int) -> void:
	if session != null:
		return  # The session reads the washer's button itself.
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return
	var bin := player.held_item as DishBin
	if bin != null:
		if bin.dishes.is_empty():
			player.set_held_item(null)
			bins_here += 1
			_refresh()
			_play_bounce()
		else:
			_open_closeup(player, bin)
	elif player.held_item == null:
		if bins_here <= 0:
			GameEvents.announce("Both dish bins are out. Bring one back!")
			return
		bins_here -= 1
		player.set_held_item(DishBin.new())
		_refresh()
		_play_bounce()
		GameEvents.announce("Clear a messy table into the bin, then bring it back to wash.")
	else:
		return
	used.emit(self, player_index)


# For staff (see Busser): a spare bin off the counter (false if both are out),
# and one put back.
func take_bin() -> bool:
	if bins_here <= 0:
		return false
	bins_here -= 1
	_refresh()
	return true


func return_bin() -> void:
	bins_here += 1
	_refresh()


# A clean plate off the rack for a dish (false if there are none).
func take_plate() -> bool:
	if plates <= 0:
		return false
	plates -= 1
	_refresh()
	return true


func add_clean_plate() -> void:
	plates += 1
	_refresh()


# Where the next clean plate goes on the rack (world space).
func next_rack_spot() -> Vector3:
	return visual.global_transform * _slot(mini(plates, rack_slots - 1))


func _open_closeup(player: Player, bin: DishBin) -> void:
	_washer = player
	_bin = bin
	player.set_held_item(null)
	session = closeup_scene.instantiate()
	session.position = Vector3(0.0, COUNTER_TOP, 0.0)
	add_child(session)
	var model := DishBinModel.new()
	model.name = "Bin"
	# Set down on the spare bins' spot, nested on top of them (beside them it
	# clipped through them).
	session.surface("Bin").position = Vector3(bin_spot.x, bin_spot.y - COUNTER_TOP + bins_here * BIN_NEST, bin_spot.z)
	session.surface("Bin").add_child(model)
	model.set_dishes(bin.dishes)
	session.context["rack_spot"] = next_rack_spot
	session.context["rack_turn"] = rack_turn()
	session.context["on_racked"] = func():
		add_clean_plate()
		GameState.record_chef_action(player.player_index, "washed")
	player.movement_locked = true
	player.interactor.lock_to(interactable)
	var zoom: CameraZoomSettings = closeup_zoom.duplicate()
	zoom.yaw_degrees = rad_to_deg(global_rotation.y)  # From in front of the sink, however it turns.
	player.request_camera_focus(global_transform * closeup_look_offset, zoom)
	session.home_view = [global_transform * closeup_look_offset, zoom]
	player.hide_from_own_view(true)  # The chef would stand in the way.
	session.finished.connect(_on_washed)
	var views := view_manager if view_manager != null else get_tree().root.find_children("*", "ViewManager", true, false).front() as ViewManager
	session.start(recipe, player, views)
	_play_bounce()


func _on_washed(_quality: float) -> void:
	_play_bounce()
	GameEvents.announce("%s washed %d dish%s." % [Accounts.name_of(_washer.player_index), _bin.dishes.size(), "" if _bin.dishes.size() == 1 else "es"])
	_bin.dishes.clear()
	await get_tree().create_timer(RESULT_SHOW_TIME).timeout
	session.queue_free()
	session = null
	bins_here += 1  # The empty bin stays by the sink.
	_refresh()
	_washer.movement_locked = false
	_washer.interactor.unlock()
	_washer.release_camera_focus()
	_washer.hide_from_own_view(false)
	_washer.ignore_interact_until_released()
	_washer = null
	_bin = null


# The spare bins and the plates on the rack.
func _refresh() -> void:
	for i in _bin_models.size():
		_bin_models[i].visible = i < bins_here
	for child in _rack_plates.get_children():
		child.queue_free()
	for i in mini(plates, rack_slots):
		var plate := ModelFit.place(PLATE_MODEL, _rack_plates, Vector3.ZERO, Vector3(PLATE_SIZE, 0.0, PLATE_SIZE))
		if plate != null:
			plate.rotation.z = rack_turn()
			plate.position = _slot(i) - plate.basis.y * PLATE_THICK * 0.5  # (It's placed by its bottom.)


# A rack slot's middle, in the visual's coordinates: slots run left to right.
func _slot(index: int) -> Vector3:
	return rack_spot + Vector3(-rack_width * 0.5 + index * _rack_step(), KitchenProps.RACK_FLOOR + PLATE_SIZE * 0.5, 0.0)


func _rack_step() -> float:
	return rack_width / maxf(rack_slots - 1, 1)


# How a plate on the rack is turned (about z): standing on its edge, leaning a little.
func rack_turn() -> float:
	return PI * 0.5 + PLATE_LEAN


# For a reel (see ReelDirector): wash the bin in their hands, played well by
# itself; with none (or an empty one), a bin of two dirty plates.
func reel_cook(player: Player, _recipe: CookRecipe, _dish: Dictionary) -> void:
	var bin := player.held_item as DishBin
	if bin == null or bin.dishes.is_empty():
		bin = DishBin.new()
		bin.dishes.append_array([DiningTable.PLATE_MODEL, DiningTable.PLATE_MODEL])
	_open_closeup(player, bin)
	session.input.scripted = true
	session.big_hint()


# --- Staff washing up (see Busser) -------------------------------------------
# No close-up for them: the room's own sink shows it. The tap runs, the basin
# fills with soapy water, then the tap goes off while they wash; when they're
# done the water drains away. Each dish splashes in and clacks onto the rack.

const TAP_AT := Vector3(0.0, 1.28, -0.19)   # The spout's end (measured off the sink model).
const WATER_EMPTY := 0.89                   # The basin's floor...
const WATER_FULL := 0.965                   # ...and half full (as in the close-up).
const WATER_AT := Vector2(0.0, -0.012)      # The water's middle (x, z)...
const WATER_SIZE := Vector2(0.68, 0.46)     # ...and how big.
const FILL_SECONDS := 2.2
const DRAIN_SECONDS := 1.6

var _helper_washing := false
var _fill := 0.0                            # 0 empty, 1 full.
var _staff_water: MeshInstance3D
var _staff_stream: MeshInstance3D
var _tap_sound: AudioStreamPlayer3D
var _drain_sound: AudioStreamPlayer3D


# Staff start (or finish) washing up here.
func helper_wash(on: bool) -> void:
	if on and _staff_water == null:
		_build_staff_water()
	_helper_washing = on


# The basin's full: they can start on the dishes.
func helper_ready() -> bool:
	return _fill >= 1.0


# A dish goes into the water (a splash and a ring).
func helper_dunk() -> void:
	_staff_sound("plop", Vector3(randf_range(-0.12, 0.12), WATER_FULL, WATER_AT.y), -4.0, randf_range(0.7, 0.9))


# A clean one goes on the rack.
func helper_rack() -> void:
	_staff_sound("clack", rack_spot + Vector3(0.0, 0.1, 0.0), -4.0, randf_range(1.8, 2.1))


func _process(delta: float) -> void:
	if _staff_water == null:
		return
	var filling := _helper_washing and _fill < 1.0
	var draining := not _helper_washing and _fill > 0.0
	if filling:
		_fill = minf(_fill + delta / FILL_SECONDS, 1.0)
	elif draining:
		_fill = maxf(_fill - delta / DRAIN_SECONDS, 0.0)
	var shown := session == null  # A chef's close-up has its own water.
	var level := lerpf(WATER_EMPTY, WATER_FULL, _fill)
	_staff_water.visible = shown and _fill > 0.02
	_staff_water.position.y = level
	_staff_stream.visible = shown and filling
	var fall := TAP_AT.y - level
	(_staff_stream.mesh as CylinderMesh).height = fall
	_staff_stream.position = Vector3(TAP_AT.x, level + fall * 0.5, TAP_AT.z)
	_loop(_tap_sound, shown and filling, -8.0)
	_loop(_drain_sound, shown and draining, -12.0)


func _loop(sound: AudioStreamPlayer3D, on: bool, volume_db: float) -> void:
	if on and not sound.playing:
		sound.volume_db = volume_db
		sound.play()
	elif not on and sound.playing:
		sound.stop()


func _build_staff_water() -> void:
	_staff_water = MeshInstance3D.new()
	var sheet := PlaneMesh.new()
	sheet.size = WATER_SIZE
	_staff_water.mesh = sheet
	var look := ShaderMaterial.new()
	look.shader = preload("res://assets/shaders/sink_water.gdshader")
	look.set_shader_parameter("size", WATER_SIZE)
	look.set_shader_parameter("stirred", 0.4)
	_staff_water.material_override = look
	_staff_water.position = Vector3(WATER_AT.x, WATER_EMPTY, WATER_AT.y)
	_staff_water.visible = false
	visual.add_child(_staff_water)
	_staff_stream = MeshInstance3D.new()
	var stream := CylinderMesh.new()
	stream.top_radius = 0.006
	stream.bottom_radius = 0.008
	stream.radial_segments = 10
	stream.rings = 1
	var clear := StandardMaterial3D.new()
	clear.albedo_color = Color(0.75, 0.88, 1.0, 0.55)
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.roughness = 0.05
	clear.set_meta(ToonStyle.SKIP, true)
	stream.material = clear
	_staff_stream.mesh = stream
	_staff_stream.visible = false
	visual.add_child(_staff_stream)
	_tap_sound = _looping("pour", 1.0)
	_drain_sound = _looping("pour", 0.55)  # Lower: a gurgle down the drain.


func _looping(sound: String, pitch: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = CookSounds.get_sound(sound)
	player.pitch_scale = pitch
	player.unit_size = 6.0
	player.position = Vector3(0.0, WATER_FULL, 0.0)
	visual.add_child(player)
	return player


func _staff_sound(sound: String, at: Vector3, volume_db: float, pitch: float) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = CookSounds.get_sound(sound)
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.unit_size = 6.0
	player.position = at
	visual.add_child(player)
	player.play()
	player.finished.connect(player.queue_free)

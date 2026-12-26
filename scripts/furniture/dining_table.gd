# DiningTable: a table that gets messy after a customer eats: their dirty dish
# stays behind, with a spill or two beside it. Cleaning it takes two chores,
# which two players can split: someone carrying a dish bin (from the Sink)
# clears the dishes into it (a close-up, see BusAction), then someone with free
# hands wipes the spills (see WipeAction). Its seats aren't given to new
# customers until both are done.
# A player leading a customer to their seat seats them here (see
# CustomerManager), and each table has a spot (corner, window...) a regular can
# ask for.
class_name DiningTable
extends Station

signal cleanliness_changed(table: DiningTable)
signal seat_requested(table: DiningTable, player_index: int)

const TOP_HEIGHT := 0.82
const PLATE_MODEL := "res://design/restaurant/plate_dirty.glb"
const RESULT_SHOW_TIME := 0.45  # Seconds the close-up stays after the chore is done.

@export var view_manager: ViewManager  # For the close-up's mouse aiming (found if not set).
@export var spills_per_dish := 2
@export var spot := ""  # Where it is, for regulars with a usual table: corner, window, middle or kitchen.
@export var seat_kind := "table"  # table, round, booth, bar or outside (SeatingLayout): what a customer can ask for (SeatingWishes).
@export_group("Close-up")
@export var closeup_scene: PackedScene          # Put on the table top (a CookSession).
@export var clear_recipe: CookRecipe
@export var wipe_recipe: CookRecipe
@export var closeup_look_offset := Vector3(0.0, 0.82, 0.12)
@export var closeup_zoom: CameraZoomSettings

var dishes: Array[Dictionary] = []    # Left behind: { at (world), model }.
var spills: Array[Vector3] = []       # Where (world).
var session: CookSession = null       # Not null while someone is clearing or wiping.
var helper: Node = null               # Staff clearing or wiping it right now (see Busser), or heading over to.
var helper_working := false           # ...and at it: chefs leave it to them.
var _worker: Player = null
var _bin: DishBin = null              # The bin being filled, while clearing.
# Set by CustomerManager: (player_index, table) -> "Seat Mabel" if that player
# is leading someone who can sit here, else "".
var seating_prompt: Callable
var _reserved_card: Label3D = null  # "Reserved", while it's booked for this meal (TableBookings).
# A little lantern and a vase of flowers in the middle (CozyProp), put away
# while something else needs the top: a close-up, the chairs up for the night,
# the staff meal. Reason -> true while it's away.
var centerpiece: CozyProp
var _centerpiece_away := {}


func _ready() -> void:
	super._ready()
	interactable.prompt_for_player = _prompt_for
	_update_interactable()
	centerpiece = CozyProp.new()
	centerpiece.name = "Centerpiece"
	centerpiece.kind = "centerpiece"
	centerpiece.position = Vector3(0.0, TOP_HEIGHT - 0.01, 0.0)
	centerpiece.scale = Vector3.ONE * 1.4
	centerpiece.visible = _centerpiece_away.is_empty()  # The chairs may be up already.
	add_child(centerpiece)


func put_centerpiece_away(reason: String, away: bool) -> void:
	if away:
		_centerpiece_away[reason] = true
	else:
		_centerpiece_away.erase(reason)
	if centerpiece != null:
		centerpiece.visible = _centerpiece_away.is_empty()


func is_clean() -> bool:
	return dishes.is_empty() and spills.is_empty()


func is_wiping() -> bool:
	return session != null and _bin == null


# Called when a customer leaves; `at` is where their plate was, `dish` what they ate.
# `spilled` false: they wiped up after themselves (Stitches), so just the plate;
# `wiped_by` is who, so the announcement can catch itself.
func make_dirty(at: Vector3, dish: Dictionary = {}, spilled := true, wiped_by := "") -> void:
	var was_clean := is_clean()
	dishes.append({ "at": at, "model": dish.get("dirty_model", PLATE_MODEL) })
	var toward_middle := Vector3(global_position.x - at.x, 0.0, global_position.z - at.z).normalized()
	for i in (spills_per_dish if spilled else 0):
		var side := toward_middle.rotated(Vector3.UP, randf_range(0.6, 1.4) * (1.0 if i % 2 == 0 else -1.0))
		spills.append(at + side * randf_range(0.22, 0.3))
	_update_interactable()
	cleanliness_changed.emit(self)
	if spilled:
		FloorCare.left(self)
	if not spilled and not wiped_by.is_empty():
		_announce_wiped(wiped_by, was_clean)
	elif was_clean:
		GameEvents.announce("A table needs clearing.")


# A customer wiping their own place (Stitches, as he pays): a little cloth
# rubs round where they ate for a moment, with a glint, then it's put away.
func show_wipe(at: Vector3) -> void:
	var cloth := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.24, 0.03, 0.18)
	cloth.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("F6C945")  # A bright yellow dishcloth, to show up on any cloth.
	material.roughness = 1.0
	cloth.material_override = material
	add_child(cloth)
	var middle := to_local(at) + Vector3(0.0, 0.03, 0.0)
	var toward := (Vector3.ZERO - middle) * Vector3(1, 0, 1)
	var side := toward.normalized().cross(Vector3.UP) * 0.16 if toward.length() > 0.01 else Vector3(0.16, 0, 0)
	middle += toward.normalized() * 0.24 if toward.length() > 0.01 else Vector3.ZERO  # Just in from their plate.
	cloth.position = middle
	var rub := cloth.create_tween()
	for i in 4:
		rub.tween_property(cloth, "position", middle + side * (1.0 if i % 2 == 0 else -1.0) + Vector3(0, 0, 0.02 * i), 0.22).set_trans(Tween.TRANS_SINE)
		rub.parallel().tween_property(cloth, "rotation:y", 0.35 * (1.0 if i % 2 == 0 else -1.0), 0.22)
	rub.tween_property(cloth, "position", middle, 0.2).set_trans(Tween.TRANS_SINE)
	await rub.finished
	FloatText.pop(self, to_global(middle) + Vector3(0, 0.25, 0), "Spotless!", Color(1.0, 0.98, 0.85), 40)
	var away := cloth.create_tween()
	away.tween_property(cloth, "scale", Vector3.ONE * 0.01, 0.25)
	await away.finished
	cloth.queue_free()


# Someone wiped up after themselves (Stitches): the usual call starts, then
# catches itself. Only the plate is left to clear.
func _announce_wiped(who: String, was_clean: bool) -> void:
	GameEvents.announce("A table needs clea—" if was_clean else "That table needs wip—")
	await get_tree().create_timer(1.1).timeout
	GameEvents.announce("...oh. %s really did wipe it. Just the plate to clear." % who)


# Whether the customer `player_index` is leading can sit here now.
func can_seat(player_index: int) -> bool:
	return not _seating_prompt(player_index).is_empty()


func _prompt_for(player_index: int) -> String:
	if session != null or helper_working:
		return ""
	var seating := _seating_prompt(player_index)
	if not seating.is_empty():
		return seating
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return ""
	var bin := player.held_item as DishBin
	if not dishes.is_empty():
		if bin != null:
			return "Clear dishes" if not bin.is_full() else "Dish bin is full"
		return "Needs the dish bin" if player.held_item == null else ""
	if not spills.is_empty() and player.held_item == null:
		return "Wipe table"
	return ""


func _on_interacted(player_index: int) -> void:
	if session != null or helper_working:
		return  # The session reads the worker's button itself (or staff are at it).
	if not _seating_prompt(player_index).is_empty():
		seat_requested.emit(self, player_index)
		_play_bounce()
		return
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return
	var bin := player.held_item as DishBin
	if not dishes.is_empty():
		if bin == null:
			if player.held_item == null:
				GameEvents.announce("Grab a dish bin from the sink to clear the dishes.")
			return
		if bin.is_full():
			GameEvents.announce("That bin is full. Wash those dishes at the sink first!")
			return
		_open_closeup(player, clear_recipe, bin)
	elif not spills.is_empty() and player.held_item == null:
		_open_closeup(player, wipe_recipe, null)
	else:
		return
	used.emit(self, player_index)


func _open_closeup(player: Player, recipe: CookRecipe, bin: DishBin) -> void:
	_worker = player
	_bin = bin
	session = closeup_scene.instantiate()
	session.position = Vector3(0.0, TOP_HEIGHT, 0.0)
	put_centerpiece_away("closeup", true)
	add_child(session)
	session.global_rotation = Vector3(0.0, deg_to_rad(CameraRig.VIEW_YAW), 0.0)  # Lined up with the camera, however the table turns.
	if bin != null:
		player.set_held_item(null)  # It's on the table now.
		var model := DishBinModel.new()
		model.name = "Bin"
		session.surface("Bin").add_child(model)
		model.set_dishes(bin.dishes)
		var taking := []
		for entry in dishes.slice(0, bin.room()):
			taking.append({ "at": _on_top(entry["at"]), "model": entry["model"] })
		session.context["dishes"] = taking
	else:
		session.surface("Bin").visible = false
		var where := []
		for at in spills:
			where.append(_on_top(at))
		session.context["spills"] = where
	cleanliness_changed.emit(self)  # The mess display hides: the close-up shows it now.
	player.movement_locked = true
	player.interactor.lock_to(interactable)
	var zoom: CameraZoomSettings = closeup_zoom.duplicate()
	zoom.yaw_degrees += CameraRig.VIEW_YAW  # From the side the room's seen from.
	player.request_camera_focus(global_position + CameraRig.screen_to_world(closeup_look_offset), zoom)
	player.hide_from_own_view(true)  # The chef would stand in the way.
	session.finished.connect(_on_done)
	var views := view_manager if view_manager != null else get_tree().root.find_children("*", "ViewManager", true, false).front() as ViewManager
	session.start(recipe, player, views)
	_play_bounce()


# A world spot as a place on the close-up's table top.
func _on_top(at: Vector3) -> Vector3:
	var local := session.to_local(at)
	return Vector3(local.x, 0.0, local.z)


func _on_done(_quality: float) -> void:
	_play_bounce()
	var name_of := Accounts.name_of(_worker.player_index)
	if _bin != null:
		var taken := dishes.slice(0, _bin.room())
		for entry in taken:
			_bin.dishes.append(entry["model"])
		dishes = dishes.slice(taken.size())
		GameEvents.announce("%s cleared the table.%s" % [name_of, " Now it needs a wipe!" if dishes.is_empty() else ""])
		GameState.record_chef_action(_worker.player_index, "cleared")
	else:
		spills.clear()
		GameEvents.announce("%s wiped the table." % name_of)
		GameState.record_chef_action(_worker.player_index, "cleaned")
	await get_tree().create_timer(RESULT_SHOW_TIME).timeout
	session.queue_free()
	session = null
	put_centerpiece_away("closeup", false)
	if _bin != null:
		_worker.set_held_item(_bin)  # Back in their hands, fuller.
	_worker.movement_locked = false
	_worker.interactor.unlock()
	_worker.release_camera_focus()
	_worker.hide_from_own_view(false)
	_worker.ignore_interact_until_released()
	_worker = null
	_bin = null
	_update_interactable()
	cleanliness_changed.emit(self)


# Staff (see Busser) clear one dish into their bin (false if there's none or no room),
# and wipe the spills, no close-up: they just do it, a bit at a time.
func helper_clear_one(bin: DishBin) -> bool:
	if dishes.is_empty() or bin.is_full():
		return false
	bin.dishes.append(dishes.pop_front()["model"])
	_play_bounce()
	_update_interactable()
	cleanliness_changed.emit(self)
	return true


func helper_wipe() -> void:
	spills.clear()
	_play_bounce()
	_update_interactable()
	cleanliness_changed.emit(self)


# Shows (text) or takes away ("") the Reserved card on its top.
func set_reserved(text: String) -> void:
	if text.is_empty():
		if _reserved_card != null:
			_reserved_card.queue_free()
			_reserved_card = null
		return
	if _reserved_card == null:
		_reserved_card = Label3D.new()
		_reserved_card.name = "ReservedCard"
		_reserved_card.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_reserved_card.pixel_size = 0.004
		_reserved_card.font_size = 44
		_reserved_card.outline_size = 14
		_reserved_card.modulate = Color(0.98, 0.94, 0.85)
		_reserved_card.outline_modulate = Color(0.55, 0.16, 0.12)
		UiStyle.title(_reserved_card)
		add_child(_reserved_card)
		_reserved_card.position = Vector3(0.0, TOP_HEIGHT + 0.35, 0.0)
	_reserved_card.text = text


func is_reserved() -> bool:
	return _reserved_card != null


func _seating_prompt(player_index: int) -> String:
	return seating_prompt.call(player_index, self) if seating_prompt.is_valid() else ""


# Always usable: the prompt says what there is to do (seat someone, clear, wipe), or nothing.
func _update_interactable() -> void:
	interactable.enabled = true
	interactable.prompt = "Clear dishes" if not dishes.is_empty() else "Wipe table"
	interactable.priority = 0 if is_clean() else 1  # A mess to clean beats its own chairs, close by.


# For a reel (see ReelDirector): clear it (clear_recipe) or wipe it, played well
# by itself. A clean table gets a mess first: a dirty dish at each chair.
func reel_cook(player: Player, recipe: CookRecipe, _dish: Dictionary) -> void:
	if recipe == clear_recipe:
		if dishes.is_empty():
			_reel_mess()
		var bin := player.held_item as DishBin
		_open_closeup(player, clear_recipe, bin if bin != null else DishBin.new())
	else:
		if spills.is_empty():
			_reel_mess()
			dishes.clear()
		_open_closeup(player, wipe_recipe, null)
	session.input.scripted = true
	session.big_hint()


func _reel_mess() -> void:
	var dirty := [{}, GameData.get_dish("vegetable_soup")]
	var i := 0
	for seat in get_tree().root.find_children("*", "Seat", true, false):
		if seat.table == self:
			make_dirty(seat.meal_position(), dirty[i % dirty.size()])
			i += 1

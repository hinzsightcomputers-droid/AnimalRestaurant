# ChoppingBoard: where ingredients that need chopping (like carrots) get chopped
# before going to the stove (or filleted, for a fish: the ingredient can name
# its own close-up recipe). Using it with those ingredients in hand puts them
# on the board and zooms that player in on a close-up (a CookSession running
# the chopping recipe, see ChopAction). When they're chopped the player picks
# them back up, and how well they were chopped counts toward the dish.
# A prep cook (see PrepCook) chops here too: while they're at it the board is
# theirs (helper), and what they chopped waits on it (prepped) for any chef
# with free hands to take to the stove.
class_name ChoppingBoard
extends Station

const RESULT_SHOW_TIME := 1.5  # Seconds the result stays up before the player can move.
const COUNTER_TOP := 0.908

@export var view_manager: ViewManager  # For the close-up's mouse aiming.
@export_group("Close-up")
@export var closeup_scene: PackedScene                 # Put on the board (a CookSession).
@export var recipe: CookRecipe                         # What it runs: the chopping, unless the ingredient names another.
@export var closeup_offset := Vector3(-0.1, 0.948, 0.05)  # Where it goes: the top of the board.
@export var closeup_look_offset := Vector3(-0.1, 0.948, -0.08)
@export var closeup_zoom: CameraZoomSettings

var session: CookSession = null  # Not null while someone is chopping.
var _chopper: Player = null
var _ingredients: Ingredients = null
var helper: Node = null                # A prep cook heading here or chopping here (see PrepCook).
var prepped: Ingredients = null        # Chopped by them, waiting to be taken.
var _prepped_look: Node3D = null

@onready var knife: Array[Node3D] = [$Visual/Blade, $Visual/Handle]  # Picked up while chopping.


func _ready() -> void:
	super._ready()
	interactable.prompt_for_player = _prompt_for
	_dress()


# The chopping corner's knife, and its board's oak (the counter is the room's own).
func _dress() -> void:
	KitchenProps.dress($Visual/Board, KitchenProps.board_wood())
	# The knife resting beside the board: the close-up's chef's knife, lying flat
	# (on the Blade node, so it still hides while someone's chopping).
	var blade: MeshInstance3D = $Visual/Blade
	blade.mesh = null
	($Visual/Handle as MeshInstance3D).mesh = null
	var resting := KitchenProps.knife()
	resting.rotation.z = PI * 0.5  # On its side.
	resting.position = blade.to_local($Visual.to_global(Vector3(0.44, COUNTER_TOP + 0.008, 0.02)))
	blade.add_child(resting)


# "Prepare Soup Vegetables" for someone carrying ingredients that need it, nothing for
# anyone else (the close-up shows its own instructions).
func _prompt_for(player_index: int) -> String:
	if session != null:
		return ""
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return ""
	if prepped != null:
		return "Take %s (%s)" % [prepped.display_name(), prepped.order.for_name()] if player.held_item == null else ""
	if helper != null:
		return ""  # The prep cook's, for now.
	var ingredients := player.held_item as Ingredients
	if ingredients != null and ingredients.needs_chopping():
		return "%s %s" % [ingredients.prep_verb(), ingredients.display_name()]
	return ""


func _on_interacted(player_index: int) -> void:
	if session != null:
		return  # The session reads the chopper's button itself.
	var player := Player.find(get_tree(), player_index)
	if player == null:
		return
	if prepped != null:
		if player.held_item == null:
			player.set_held_item(prepped)
			GameEvents.announce("Got %s for %s." % [prepped.display_name(), prepped.order.dish.get("name", "Dish")])
			set_prepped(null)
			_play_bounce()
			used.emit(self, player_index)
		return
	if helper != null:
		return
	var ingredients := player.held_item as Ingredients
	if ingredients == null or not ingredients.needs_chopping():
		return
	player.set_held_item(null)
	_open_closeup(player, ingredients)
	used.emit(self, player_index)


# Chop with no order (debug panel): nothing to hand back at the end.
func practice(player: Player, with_recipe: CookRecipe = null) -> void:
	if session == null and player != null:
		_open_closeup(player, null, with_recipe)


# The same with a dish's own ingredients, chopped when it returns (debug panel:
# the stove's next).
func practice_chopping(player: Player, ingredients: Ingredients) -> void:
	_open_closeup(player, null, CookRecipe.for_dish({ "recipe": ingredients.chop_recipe() }), ingredients)
	session.finished.connect(func(quality: float):
		ingredients.chopped = true
		ingredients.chop_quality = quality)
	while session != null:
		await get_tree().process_frame


# For a reel (see ReelDirector): `recipe` played well by itself, no order.
func reel_cook(player: Player, with_recipe: CookRecipe, _dish: Dictionary) -> void:
	practice(player, with_recipe)
	session.input.scripted = true
	session.big_hint()


# practiced: looks like these ingredients, but they're not handed back.
func _open_closeup(player: Player, ingredients: Ingredients, with_recipe: CookRecipe = null, practiced: Ingredients = null) -> void:
	if with_recipe == null and ingredients != null:
		with_recipe = CookRecipe.for_dish({ "recipe": ingredients.chop_recipe() })
	if with_recipe == null:
		with_recipe = recipe
	_chopper = player
	_ingredients = ingredients
	session = closeup_scene.instantiate()
	session.position = closeup_offset
	add_child(session)
	for part in knife:
		part.visible = false
	player.movement_locked = true
	player.interactor.lock_to(interactable)
	player.request_camera_focus(global_position + closeup_look_offset, closeup_zoom)
	player.hide_from_own_view(true)
	session.home_view = [global_position + closeup_look_offset, closeup_zoom]
	session.finished.connect(_on_chopped)
	session.start(with_recipe, player, view_manager if view_manager != null else get_tree().root.find_children("*", "ViewManager", true, false).front(), ingredients if ingredients != null else practiced)
	_play_bounce()


func _on_chopped(quality: float) -> void:
	_play_bounce()
	await get_tree().create_timer(RESULT_SHOW_TIME).timeout
	session.queue_free()
	session = null
	for part in knife:
		part.visible = true
	if _ingredients != null:
		_ingredients.chopped = true
		_ingredients.chop_quality = quality
		_chopper.set_held_item(_ingredients)
		var verb := _ingredients.prep_verb().to_lower()  # "prepared", "filleted".
		GameEvents.announce("%s %s the %s (%s)." % [Accounts.name_of(_chopper.player_index), verb + ("d" if verb.ends_with("e") else "ed"),
			_ingredients.order.dish.get("ingredient", {}).get("name", "ingredients").to_lower(),
			CookingMinigame.quality_label(quality).to_lower()])
		GameState.record_chef_action(_chopper.player_index, "chopped")
		FloorCare.chopped(self)
	_chopper.movement_locked = false
	_chopper.interactor.unlock()
	_chopper.release_camera_focus()
	_chopper.hide_from_own_view(false)
	_chopper = null
	_ingredients = null


# --- The prep cook's ------------------------------------------------------------

# Free for a prep cook to take on: nobody chopping, nothing waiting, not theirs already.
func free_for_helper() -> bool:
	return session == null and helper == null and prepped == null and is_inside_tree() and is_visible_in_tree()


# Leave chopped ingredients on the board (null takes them away), shown as their
# chopped look, or a tinted bowl when there's no model.
func set_prepped(ingredients: Ingredients) -> void:
	prepped = ingredients
	if _prepped_look != null:
		_prepped_look.queue_free()
		_prepped_look = null
	if ingredients == null:
		return
	var orders := get_tree().get_first_node_in_group(OrderBoard.GROUP) as OrderBoard
	if orders != null and not orders.changed.is_connected(_check_prepped):
		orders.changed.connect(_check_prepped)
	var at := closeup_offset + Vector3(0.0, 0.0, 0.02)
	_prepped_look = ModelFit.place(ingredients.model_path(), self, at, Vector3(0.32, 0.0, 0.24))
	if _prepped_look == null:
		var bowl := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.13
		mesh.bottom_radius = 0.09
		mesh.height = 0.07
		var tint := StandardMaterial3D.new()
		tint.albedo_color = ingredients.color()
		mesh.material = tint
		bowl.mesh = mesh
		bowl.position = at + Vector3(0.0, 0.035, 0.0)
		add_child(bowl)
		_prepped_look = bowl
	_play_bounce()


# Its order's gone (the customer left, the day ended): the bowl goes too.
func _check_prepped() -> void:
	var orders := get_tree().get_first_node_in_group(OrderBoard.GROUP) as OrderBoard
	if prepped != null and orders != null and not prepped.order in orders.orders:
		set_prepped(null)


# The knife is in use (the prep cook chopping) or back resting.
func show_knife(resting: bool) -> void:
	for part in knife:
		part.visible = resting

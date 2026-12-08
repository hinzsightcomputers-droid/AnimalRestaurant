# Player: moves a capsule around the restaurant and carries one item at a time.
# Movement logic only. Where the input comes from is the PlayerInput child's job.
class_name Player
extends CharacterBody3D

const GROUP := "players"
const OWN_VIEW_LAYER := 11  # Render layers 11-14: each player's own, see hide_from_own_view().
const HAND_OFF_REACH := 1.1    # Chefs this close (and facing) can hand each other what they're holding.
const HAND_OFF_FACING := 0.75  # How squarely the giver has to face us (dot of their facing and the way to us).

signal held_item_changed(item: RefCounted)
signal tickets_changed
signal tray_changed
# Asks this player's camera to zoom in on a point / go back to following.
# Stations and conversations use these so they never touch cameras directly.
signal camera_focus_requested(point: Vector3, settings: CameraZoomSettings)
signal camera_focus_released

@export var player_index := 0
@export var move_speed := 4.0
@export var acceleration := 25.0  # How quickly we reach full speed / stop.
@export_group("Dash")
@export var dash_speed := 9.5     # A short burst, pressing the dash button...
@export var dash_seconds := 0.16
@export var dash_wait := 0.6      # ...no sooner than this after the last.
@export var run_share := 1.4      # Then holding it, this much faster than walking.
@export var shove_walk := 1.6     # Walking into a friend nudges them along this fast...
@export var shove_dash := 5.5     # ...and dashing into them bumps them aside.
@export_group("")
@export var turn_speed := 12.0    # How quickly the body turns to face the move direction.

var movement_locked := false      # True while busy (e.g. cooking).
var scripted_move := Vector2.ZERO # A reel steering the chef instead of a player (see ReelDirector).
var well_fed := false             # Had the staff meal in the last break: a bit quicker (see MealBreak).
var _dash_left := 0.0
var _dash_wait_left := 0.0
var _slip_left := 0.0             # Skidding on a spill (slip): no steering till it's over.
var _slip_safe_left := 0.0        # Just slipped: not again till this runs out.
var _slip_velocity := Vector3.ZERO
var on_phone := false              # Looking at an app order (MooberOrders): interact is for that.
var decorating := false           # In Decorate mode: interact belongs to that, not the room.
var hidden_from_own_view := false  # In a close-up: their own camera leaves them out.
var _own_layer_at := -1000        # When use_own_layer last went over their meshes (msec).
var has_acted := false            # Becomes true the first time this player moves or interacts.
var held_item: RefCounted = null  # What the player is carrying, e.g. a CookedDish.
var tray: Array[RefCounted] = []  # More drinks or plates on a tray behind held_item (see tray_room).
var tickets: Array[Order] = []    # Order tickets in their pocket, for the TicketWheel (hands stay free).
var _interact_blocked := false    # See ignore_interact_until_released().
var decor_carry := DecorCarry.new()  # Hold interact by placed decor to move it.
var hand_off := Interactable.new()   # Another chef facing us with something in hand gives it to us here.

@onready var input: PlayerInput = $PlayerInput
@onready var visual: Node3D = $Visual
@onready var interactor: Interactor = $Interactor


# Finds the player with the given index, or null.
static func find(tree: SceneTree, index: int) -> Player:
	for node in tree.get_nodes_in_group(GROUP):
		if node is Player and node.player_index == index:
			return node
	return null


func _ready() -> void:
	add_to_group(GROUP)
	input.player_index = player_index
	set_collision_mask_value(Customer.BODY_LAYER, true)  # Bump into customers, not through them.
	decor_carry.chef = self
	add_child(decor_carry)
	hand_off.name = "HandOff"
	hand_off.radius = HAND_OFF_REACH
	hand_off.prompt_height = 2.3
	hand_off.priority = 1  # Over the counter they're both standing at: they have to be facing us anyway.
	hand_off.prompt_for_player = _hand_off_prompt
	hand_off.interacted.connect(_handed_by)
	add_child(hand_off)


# `settings` = how close / what angle / how fast (null = the camera's default zoom).
func request_camera_focus(point: Vector3, settings: CameraZoomSettings = null) -> void:
	camera_focus_requested.emit(point, settings)


func release_camera_focus() -> void:
	camera_focus_released.emit()


# During a close-up (the oven, pouring a drink) the chef would stand in the way
# of their own camera: hide them from it while it's zoomed in. Everyone else's
# view still shows them. Their meshes get a render layer of their own
# (OWN_VIEW_LAYER + player_index) instead of the usual one, which their
# CameraRig leaves out while zoomed in (every other camera draws all layers).
func hide_from_own_view(hidden: bool) -> void:
	if hidden:
		for node in visual.find_children("*", "VisualInstance3D", true, false):
			var mesh := node as VisualInstance3D
			mesh.set_layer_mask_value(1, false)
			mesh.set_layer_mask_value(own_view_layer(), true)
	hidden_from_own_view = hidden


# Their meshes onto their own layer only (as hide_from_own_view), so another
# chef's close-up camera can leave them out when they stand in its way. Done
# again now and then: what they wear or carry can change.
func use_own_layer() -> void:
	var now := Time.get_ticks_msec()
	if now - _own_layer_at < 300:
		return
	_own_layer_at = now
	for node in visual.find_children("*", "VisualInstance3D", true, false):
		var mesh := node as VisualInstance3D
		mesh.set_layer_mask_value(1, false)
		mesh.set_layer_mask_value(own_view_layer(), true)


func own_view_layer() -> int:
	return OWN_VIEW_LAYER + player_index


# What's in their hands. Putting it down (null) brings up the next thing on
# their tray, if they have one going.
func set_held_item(item: RefCounted) -> void:
	if item == null and not tray.is_empty():
		item = tray.pop_front()
		tray_changed.emit()
	held_item = item
	held_item_changed.emit(item)


# Drinks or plates carried on a tray: "drinks", "food", or "" for anything else
# (one thing at a time).
static func tray_kind(item: RefCounted) -> String:
	if item is Drink:
		return "drinks"
	if item is CookedDish:
		return "food"
	return ""


# How many a tray of this kind holds: the drink tray's there from the start
# and the food tray comes from the shop (data/service.json "trays", plus the
# upgrades' "drink_tray"/"food_tray" bonuses). 1 means no tray.
static func tray_capacity(kind: String) -> int:
	if kind.is_empty():
		return 1
	var base := int(GameData.service.get("trays", {}).get(kind, 1))
	return maxi(1, base + int(GameState.upgrade_bonus(kind.trim_suffix("s") + "_tray")))


# How many things they're carrying (in hand and on the tray).
func carrying() -> int:
	return (0 if held_item == null else 1) + tray.size()


# Whether the item can be picked up too: hands free, or it goes on the tray
# with the same kind of thing while there's room.
func can_take(item: RefCounted) -> bool:
	if held_item == null:
		return true
	return tray_room(tray_kind(item))


# Whether something of this kind could still go on their tray.
func tray_room(kind: String) -> bool:
	if held_item == null:
		return true
	return not kind.is_empty() and tray_kind(held_item) == kind and carrying() < tray_capacity(kind)


# Pick it up: into free hands, else onto the tray (check can_take first).
func take(item: RefCounted) -> void:
	if held_item == null:
		set_held_item(item)
	else:
		tray.append(item)
		tray_changed.emit()


# Everything they're carrying, the one in hand first.
func carried() -> Array:
	var all := [] if held_item == null else [held_item]
	all.append_array(tray)
	return all


# Bring the first carried thing that passes the test into their hands (the
# one there goes on the tray in its place). Whether there was one.
func bring_to_hand(test: Callable) -> bool:
	if held_item != null and test.call(held_item):
		return true
	for i in tray.size():
		if test.call(tray[i]):
			var item: RefCounted = tray[i]
			tray[i] = held_item
			held_item = item
			tray_changed.emit()
			held_item_changed.emit(item)
			return true
	return false


func add_ticket(order: Order) -> void:
	tickets.append(order)
	tickets_changed.emit()


func take_tickets() -> Array[Order]:
	var taken := tickets.duplicate()
	tickets.clear()
	tickets_changed.emit()
	return taken


func drop_ticket(order: Order) -> void:
	if tickets.has(order):
		tickets.erase(order)
		tickets_changed.emit()


# Someone leaving mid-shift doesn't strand their orders: their tickets go on the wheel.
func _exit_tree() -> void:
	var wheel := get_tree().get_first_node_in_group(TicketWheel.GROUP) as TicketWheel
	if wheel != null:
		for order in tickets:
			wheel.clip_now(order)


func _physics_process(delta: float) -> void:
	# "Up" on the stick is up the screen, whichever side the camera sees the room
	# from (CameraRig.VIEW_YAW). A reel's scripted move is already in the world.
	var input_vector := Vector2.ZERO if movement_locked or _slip_left > 0.0 else input.get_move_vector()
	var direction := CameraRig.screen_to_world(Vector3(input_vector.x, 0.0, input_vector.y))
	if scripted_move != Vector2.ZERO:
		input_vector = scripted_move
		direction = Vector3(input_vector.x, 0.0, input_vector.y)

	var pace := move_speed * decor_carry.speed_share()
	if well_fed:
		pace *= float(MealBreak.settings().get("speed", 1.0))
	if not decorating and scripted_move == Vector2.ZERO and direction.length() > 0.1:
		if input.is_dash_pressed():
			pace *= run_share
		if input.is_dash_just_pressed() and _dash_wait_left <= 0.0:
			_dash(direction)
	_dash_left -= delta
	_dash_wait_left -= delta
	_slip_safe_left -= delta
	if movement_locked:
		_dash_left = 0.0

	var target_velocity := direction * pace
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)
	if _dash_left > 0.0 and direction.length() > 0.1:
		velocity.x = direction.normalized().x * dash_speed
		velocity.z = direction.normalized().z * dash_speed
	if _slip_left > 0.0:
		_slip_left -= delta
		var slide := clampf(_slip_left / float(FloorCare.settings().get("slip_seconds", 0.75)), 0.0, 1.0)
		velocity.x = _slip_velocity.x * slide
		velocity.z = _slip_velocity.z * slide

	if not is_on_floor():
		velocity += get_gravity() * delta

	move_and_slide()
	if direction.length() > 0.1:
		_bump_friends(direction.normalized())

	# Turn the visible body (not the collision shape) to face where we are walking.
	if direction.length() > 0.1 and _slip_left <= 0.0:
		var target_yaw := atan2(direction.x, direction.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_yaw, turn_speed * delta)

	if input_vector != Vector2.ZERO:
		has_acted = true
	if _interact_blocked and not input.is_interact_pressed():
		_interact_blocked = false
	if input.is_interact_just_pressed() and not _interact_blocked and not in_conversation():
		has_acted = true
		decor_carry.press(held_item == null)
		interactor.try_interact(player_index)


func _dash(direction: Vector3) -> void:
	_dash_left = dash_seconds
	_dash_wait_left = dash_wait
	_sound("whoosh", -16.0, 1.3)
	var puff := CPUParticles3D.new()  # Dust kicked up behind.
	puff.one_shot = true
	puff.explosiveness = 0.9
	puff.amount = 8
	puff.lifetime = 0.45
	puff.direction = -direction + Vector3.UP * 0.5
	puff.spread = 35.0
	puff.initial_velocity_min = 0.6
	puff.initial_velocity_max = 1.4
	puff.gravity = Vector3.ZERO
	puff.scale_amount_min = 0.5
	puff.scale_amount_max = 1.2
	var ball := SphereMesh.new()
	ball.radius = 0.07
	ball.height = 0.14
	var dust := StandardMaterial3D.new()
	dust.albedo_color = Color(1.0, 0.95, 0.86, 0.5)
	dust.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ball.material = dust
	puff.mesh = ball
	puff.finished.connect(puff.queue_free)
	get_parent().add_child(puff)
	puff.global_position = global_position + Vector3.UP * 0.1
	puff.emitting = true


# Handing things over (playtest 2): a chef holding something who walks up to
# another and faces them sees "Hand Pancakes to Sam"; interact puts it in our
# hands, or on our tray with the same kind of thing. One at a time: the next on
# the giver's tray comes up to their hands for the next press.
func _hand_off_prompt(giver_index: int) -> String:
	var giver := Player.find(get_tree(), giver_index)
	if giver == null or giver == self or giver.held_item == null or not _can_be_handed(giver):
		return ""
	return "Hand %s to %s" % [item_name(giver.held_item), Accounts.name_of(player_index)]


func _can_be_handed(giver: Player) -> bool:
	if giver.movement_locked or giver.decorating or movement_locked or decorating or on_phone or not can_take(giver.held_item):
		return false
	var to_us := Vector3(global_position.x - giver.global_position.x, 0.0, global_position.z - giver.global_position.z)
	var facing := Vector3(sin(giver.visual.rotation.y), 0.0, cos(giver.visual.rotation.y))
	return to_us.length() < 0.05 or facing.dot(to_us.normalized()) >= HAND_OFF_FACING


func _handed_by(giver_index: int) -> void:
	var giver := Player.find(get_tree(), giver_index)
	if giver == null or giver == self or giver.held_item == null or not _can_be_handed(giver):
		return
	var item := giver.held_item
	giver.set_held_item(null)
	take(item)
	GameState.record_chef_action(giver_index, "handed")
	_sound("plop", -10.0, 1.4)
	var bob := create_tween()  # A little hop as it lands in our hands.
	bob.tween_property(visual, "scale", Vector3(0.94, 1.08, 0.94), 0.08)
	bob.tween_property(visual, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# What to call something carried, e.g. "Pancakes" or "a dish bin".
static func item_name(item: RefCounted) -> String:
	if item is CookedDish:
		return (item as CookedDish).dish_name()
	if item != null and item.has_method("display_name"):
		return String(item.display_name())
	return "it"


# Walking over a spill (FloorMess): whoops! They skid on the way they were going,
# spinning round with their arms out, and can't steer till they've stopped.
# Nothing in their hands is dropped. Someone standing still, busy, or who has
# just slipped doesn't; false if they didn't.
func slip() -> bool:
	var settings := FloorCare.settings()
	var going := Vector3(velocity.x, 0.0, velocity.z)
	if not settings.get("slips", true) or movement_locked or decorating or _slip_left > 0.0 or _slip_safe_left > 0.0 or going.length() < move_speed * 0.4:
		return false
	_slip_left = float(settings.get("slip_seconds", 0.75))
	_slip_safe_left = _slip_left + float(settings.get("slip_safe_seconds", 2.0))
	_slip_velocity = going.normalized() * maxf(going.length(), float(settings.get("slip_speed", 5.0)))
	_dash_left = 0.0
	_sound("whoosh", -10.0, 0.8)
	ChefReactions.react(get_tree(), "slipped", player_index)
	GameState.record_chef_action(player_index, "slipped")
	FloatText.pop(get_parent(), global_position + Vector3.UP * 2.0, String(settings.get("slip_text", "Whoops!")), Color(0.55, 0.8, 1.0), 40)
	var spin := create_tween()  # Round once, leaning back, and a wobble as they find their feet.
	spin.tween_property(visual, "rotation:y", visual.rotation.y + TAU, _slip_left).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var lean := create_tween()
	lean.tween_property(visual, "rotation:x", -0.35, _slip_left * 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	lean.tween_property(visual, "rotation:x", 0.12, _slip_left * 0.4).set_trans(Tween.TRANS_SINE)
	lean.tween_property(visual, "rotation:x", 0.0, _slip_left * 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return true


func is_slipping() -> bool:
	return _slip_left > 0.0


# Walking into another chef nudges them along; dashing into them bumps them
# aside. Someone busy (cooking, talking, mopping) stays put.
func _bump_friends(direction: Vector3) -> void:
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider() as Player
		if other == null or other.movement_locked:
			continue
		var away := other.global_position - global_position
		away.y = 0.0
		if away.normalized().dot(direction) < 0.3:
			continue
		var dashing := _dash_left > 0.0
		other.shove((direction + away.normalized() * 0.5).normalized() * (shove_dash if dashing else shove_walk))
		if dashing:
			_dash_left = 0.0
			_sound("plop", -8.0, 1.2)
			var squash := other.create_tween()
			squash.tween_property(other.visual, "scale", Vector3(1.12, 0.88, 1.12), 0.07)
			squash.tween_property(other.visual, "scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# Pushed along by a friend, up to the speed of the push.
func shove(push: Vector3) -> void:
	var along := push.normalized()
	var more := push.length() - velocity.dot(along)
	if more > 0.0:
		velocity += along * more


func _sound(sound: String, volume_db: float, pitch: float) -> void:
	var sounding := AudioStreamPlayer3D.new()
	sounding.stream = CookSounds.get_sound(sound)
	sounding.volume_db = volume_db
	sounding.pitch_scale = pitch
	sounding.finished.connect(sounding.queue_free)
	add_child(sounding)
	sounding.play()


# A dialogue box of ours is open: interact moves the conversation on, so it
# mustn't also use the counter, chair or table in front of us.
func in_conversation() -> bool:
	return decorating or on_phone or get_tree().get_nodes_in_group(ConversationBox.GROUP).any(func(box): return box.player_index == player_index and not box.is_queued_for_deletion())


# The press that's down right now (e.g. the one that closed a dialogue box)
# shouldn't also use whatever's in front of us: wait until it's let go.
func ignore_interact_until_released() -> void:
	_interact_blocked = true

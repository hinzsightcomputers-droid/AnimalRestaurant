# CameraRig: one player's camera. Camera behavior only; the PlayerView it lives
# in decides where on screen it is shown.
#
# Modes:
#   INTRO  - starts pulled out over the room, then glides in to FOLLOW.
#   FOLLOW - centers on its follow targets (normally just its own player; a shared
#            view gives it several) and pulls back as they spread apart.
#   FOCUS  - zoom-in state: tweens close to a target position using a
#            CameraZoomSettings (distance, angle, duration). Triggered by the
#            player's request_camera_focus() / release_camera_focus(), so stations
#            and conversations never talk to cameras directly.
#
# The rig (this Node3D) sits on the point being looked at; the Camera3D child
# sits at an offset from it. Every change of mode is a tween from where the
# camera is now to where the new mode wants it.
class_name CameraRig
extends Node3D

enum Mode { INTRO, FOLLOW, FOCUS }

# Which side the room is seen from, in degrees round from the front (0: from the
# street, kitchen at the back). 90: from the right-hand side, so the kitchen's on
# the right of the screen and the dining room on the left; the wall on that side
# is hidden from inside views (RestaurantGrounds.SIDE_WALL_LAYER) and the stick
# turns with it (Player). Close-ups keep their own angles.
const VIEW_YAW := 90.0
const FIT_ASPECT := 1.5  # Close-ups in views narrower than this back off to fit (narrow_fit).


# Turns a direction from how the screen sees it (up the screen is -Z) to the world.
static func screen_to_world(direction: Vector3) -> Vector3:
	return direction.rotated(Vector3.UP, deg_to_rad(VIEW_YAW))

@export var follow_offset := Vector3(0.0, 4.4, 3.4)    # Camera offset while following: close on the chef, so you see round you rather than the whole room.
@export var intro_offset := Vector3(0.0, 14.0, 13.0)   # Camera offset at the start of the intro.
@export var intro_look_point := Vector3.ZERO           # What the intro looks at (room center).
@export var intro_delay := 0.75
@export var intro_duration := 2.0
@export var default_zoom: CameraZoomSettings           # Used when a zoom request has no settings.
@export var smoothing := 6.0          # Higher = following catches up faster.
@export var zoom_out_after := 2.0     # Targets can be this far from their center before we pull back.
@export var zoom_per_meter := 0.12    # How much further back per extra meter of spread.
@export var max_zoom := 1.8           # Never further than follow_offset * max_zoom.
@export var regroup_duration := 0.6   # Glide time when the group this camera follows changes.

var mode: Mode = Mode.INTRO
var player: Player = null                 # The player who owns this rig.
var follow_targets: Array[Node3D] = []    # Who FOLLOW keeps in view.
var focus_point := Vector3.ZERO           # What FOCUS looks at.
var _own_left_out := false                # Their own chef is out of this view (see _place_camera).
var zoom: CameraZoomSettings = null       # Settings of the current (or last) zoom-in.
var focus_requested := false              # The player asked for a zoom-in and hasn't released it.
var view_zoom := 1.0                      # Follow distance times this (closer in a small split view).
var focus_zoom := 1.0                     # Zoom-in distance times this (closer close-ups in a small view).

var _offset := Vector3.ZERO               # Current camera offset from the rig.
var _blend := 1.0                         # 0 -> 1 while tweening into the current mode.
var _from_point := Vector3.ZERO           # Where the tween started.
var _from_offset := Vector3.ZERO
var _tween: Tween = null

@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	# We move the rig ourselves every frame, so physics interpolation stays off.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if default_zoom == null:
		default_zoom = CameraZoomSettings.new()
	follow_offset = screen_to_world(follow_offset)
	intro_offset = screen_to_world(intro_offset)
	global_position = intro_look_point
	_offset = intro_offset
	_place_camera()
	_change_mode(Mode.FOLLOW, intro_duration, intro_delay)
	mode = Mode.INTRO  # Shown as INTRO until the glide in finishes.


# Hook the rig up to its owner. Their focus requests drive FOCUS mode.
func set_player(owner_player: Player) -> void:
	player = owner_player
	follow_targets = [owner_player]
	player.camera_focus_requested.connect(focus_on)
	player.camera_focus_released.connect(release_focus)


# A shared view never zooms (it would hide everyone else). A zoom requested
# while sharing waits until the ViewManager gives this rig just its own player.
# A changed group gets an eased glide to its new framing.
func set_follow_targets(targets: Array[Node3D]) -> void:
	var changed := targets != follow_targets
	follow_targets = targets
	if targets.size() <= 1 and focus_requested and mode != Mode.FOCUS:
		_change_mode(Mode.FOCUS, zoom.duration)
	elif targets.size() > 1 and mode == Mode.FOCUS:
		_change_mode(Mode.FOLLOW, zoom.duration)
	elif changed and mode == Mode.FOLLOW and _blend >= 1.0:
		_change_mode(Mode.FOLLOW, regroup_duration)


# Jump to exactly what `other` is showing, then glide to this rig's own view
# over `duration`. Used when a view splits off a shared one, so its first
# frame matches the picture that was already on screen.
func copy_view_from(other: CameraRig, duration: float) -> void:
	global_position = other.global_position
	_offset = other._offset
	_place_camera()
	if focus_requested and follow_targets.size() <= 1:
		_change_mode(Mode.FOCUS, maxf(duration, zoom.duration))
	else:
		_change_mode(Mode.FOLLOW, duration)


# Not gliding anywhere just now.
func settled() -> bool:
	return _blend >= 1.0


# Zoom in on `point` with `settings` (null = default_zoom).
func focus_on(point: Vector3, settings: CameraZoomSettings = null) -> void:
	focus_point = point
	zoom = settings if settings != null else default_zoom
	focus_requested = true
	if follow_targets.size() <= 1:
		_change_mode(Mode.FOCUS, zoom.duration)


# Jump straight to what the current mode wants, with no glide: for when its
# player was just moved somewhere far away (behind a fade).
func snap() -> void:
	if _tween != null:
		_tween.kill()
	_blend = 1.0
	var goal := _goal()
	global_position = goal[0]
	_offset = goal[1]
	_place_camera()


# Back to following, taking as long as the zoom-in did.
func release_focus() -> void:
	focus_requested = false
	if mode == Mode.FOCUS:
		_change_mode(Mode.FOLLOW, zoom.duration)


func _process(delta: float) -> void:
	var goal := _goal()  # [point, offset]
	if _blend < 1.0:
		# Mid-tween: the tween eases _blend, so no extra smoothing. The offset
		# swings round on an arc (slerp) rather than cutting across, so a turn
		# keeps its distance instead of diving in toward what it looks at.
		global_position = _from_point.lerp(goal[0], _blend)
		_offset = _from_offset.slerp(goal[1], _blend)
	elif mode == Mode.FOLLOW:
		var weight := 1.0 - exp(-smoothing * delta)
		global_position = global_position.lerp(goal[0], weight)
		_offset = _offset.lerp(goal[1], weight)
	else:
		global_position = goal[0]
		_offset = goal[1]
	_place_camera()


# Start tweening from the current view to `new_mode`'s view.
func _change_mode(new_mode: Mode, duration: float, delay := 0.0) -> void:
	mode = new_mode
	_from_point = global_position
	_from_offset = _offset
	_blend = 0.0
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	if delay > 0.0:
		_tween.tween_interval(delay)
	_tween.tween_property(self, "_blend", 1.0, maxf(duration, 0.01)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(func(): mode = new_mode)


# Where the current mode wants the camera: [point to look at, camera offset].
func _goal() -> Array:
	if mode == Mode.FOCUS:
		return [focus_point, zoom.offset() * focus_zoom * narrow_fit()]
	return _follow_goal()


# A close-up is framed for a wide screen. In a view narrower than FIT_ASPECT
# (the tall half of a two-player split) the camera keeps the screen's height,
# so the sides and anything at the bottom (a meter, the pan's edge) would be
# cut off: it backs off until as much fits across as a FIT_ASPECT view shows.
func narrow_fit() -> float:
	var size := get_viewport().get_visible_rect().size
	if size.y <= 0.0:
		return 1.0
	# A reel's tall close-up keeps the width already (ReelCamera). Looking nearly
	# level (the oven door), backing off would put a counter in the way.
	if camera.keep_aspect == Camera3D.KEEP_WIDTH and zoom != null and zoom.pitch_degrees < 30.0:
		return 1.0
	return maxf(FIT_ASPECT / (size.x / size.y), 1.0)


# [center of the follow targets, camera offset pulled back to fit them].
func _follow_goal() -> Array:
	var targets := follow_targets.filter(func(t): return is_instance_valid(t))
	if targets.is_empty():
		return [global_position, follow_offset]

	# Interpolated positions keep following smooth on high refresh rate screens.
	var center := Vector3.ZERO
	for target in targets:
		center += target.get_global_transform_interpolated().origin
	center /= targets.size()
	var spread := 0.0
	for target in targets:
		var offset: Vector3 = target.get_global_transform_interpolated().origin - center
		spread = maxf(spread, Vector2(offset.x, offset.z).length())

	var pull_back := clampf(1.0 + maxf(spread - zoom_out_after, 0.0) * zoom_per_meter, 1.0, max_zoom)
	return [center, follow_offset * pull_back * view_zoom]


# In a minigame close-up, another chef standing between this camera and what
# it's looking at (in view and nearer than it) is left out of this view only
# (playtest 2: a friend's head filled half the sink).
func _leave_out_chefs_in_the_way() -> void:
	var in_minigame := mode == Mode.FOCUS and focus_requested and not player.in_conversation()
	var target_distance := camera.global_position.distance_to(focus_point)
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		var other := node as Player
		if other == null or other == player:
			continue
		var in_the_way := false
		if in_minigame:
			for height in [0.2, 0.8, 1.4]:
				var point: Vector3 = other.global_position + Vector3.UP * height
				if camera.is_position_in_frustum(point) and camera.global_position.distance_to(point) < target_distance:
					in_the_way = true
					break
		if in_the_way:
			other.use_own_layer()
		camera.set_cull_mask_value(other.own_view_layer(), not in_the_way)


func _place_camera() -> void:
	camera.global_position = global_position + _offset
	camera.look_at(global_position, Vector3.UP)
	# Following chefs who are all outside: the restaurant's front wall at full height.
	var targets := follow_targets.filter(func(t): return is_instance_valid(t))
	var outside := not targets.is_empty() and targets.all(func(t): return RestaurantGrounds.outdoors(t.global_position))
	camera.set_cull_mask_value(RestaurantGrounds.TALL_FRONT_LAYER, outside)
	camera.set_cull_mask_value(RestaurantGrounds.LOW_FRONT_LAYER, not outside)
	camera.set_cull_mask_value(RestaurantGrounds.SIDE_WALL_LAYER, outside or VIEW_YAW == 0.0)  # The wall the camera looks in over.
	if player != null:
		# Zoomed in on a close-up their own chef would block: leave them out of this view.
		# (Still left out while the camera pulls back, until it's half way: else
		# the back of their head fills the close-up for a moment as it ends.)
		if mode == Mode.FOCUS:
			_own_left_out = player.hidden_from_own_view
		elif _blend >= 0.5:
			_own_left_out = false
		camera.set_cull_mask_value(player.own_view_layer(), not _own_left_out)
		# In a minigame (any zoom-in that isn't a chat): no table badges over customers.
		camera.set_cull_mask_value(CustomerDisplay.TEXT_LAYER, not (mode == Mode.FOCUS and focus_requested and not player.in_conversation()))
		_leave_out_chefs_in_the_way()

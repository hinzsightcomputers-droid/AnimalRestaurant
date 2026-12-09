# ForageSpot: one place in data/forage.json's spots where something might be
# growing today (see Forage). Shows a little model of it, bobbing gently, and
# after hours offers "Pick up <name>" to any chef (it goes in their basket,
# so their hands needn't be free) and is gone until 5 AM. It hops up into
# their hands and they turn and hold it up to the camera for a moment; the
# first one of a kind (new in the Forage Log) gets a proper show: the camera
# comes in on them, it bounces and sparkles. With their hands full it just
# hops into the basket. Checks every so often whether what's here has changed (picked by
# someone, a new day, its hour come or gone, the debug panel).
class_name ForageSpot
extends Node3D

const MODEL_SIZE := 0.4
const GLOW_RADIUS := 0.38  # A soft pale patch under it, so it can be spotted at night.
const CHECK_EVERY := 1.0
const HOLD_UP := Vector3(0.22, 0.72, 0.36)  # Where it's held up: out in front, a little to one side so their face shows.
const HOLD_SIZE := 1.15    # How much bigger it's shown in their hands than on the ground.
const HOP_SECONDS := 0.3
const SHOW_SECONDS := 0.7  # Held up this long...
const NEW_SHOW_SECONDS := 1.7  # ...or this long for a first find, with the camera in close.

signal shown_off  # A chef's holding up what they picked (for checks).

var spot_index := 0
var _interactable := Interactable.new()
var interactable: Interactable:  # (For the Guide.)
	get: return _interactable
var _shown_id := ""
var _model: Node3D = null
var _glow: MeshInstance3D
var _check_left := 0.0
var _time := 0.0


func _ready() -> void:
	_time = randf() * TAU
	_interactable.radius = float(GameData.forage_settings.get("pick_radius", 0.9))
	_interactable.prompt_for_player = _prompt_for
	_interactable.interacted.connect(_on_interacted)
	add_child(_interactable)
	_glow = _make_glow()
	add_child(_glow)
	DayCycle.daily_reset.connect(func(_date): _refresh())
	_refresh()


func _process(delta: float) -> void:
	_time += delta
	if _model != null:
		_model.position.y = 0.03 + absf(sin(_time * 1.6)) * 0.03
		_model.rotation.y += delta * 0.4
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_EVERY
		_refresh()


# Shows what's here now (nothing if it's been picked or isn't out).
func _refresh() -> void:
	var item := Forage.item_at(spot_index)
	var id: String = item.get("id", "")
	if id == _shown_id:
		return
	_shown_id = id
	if _model != null:
		_model.queue_free()
		_model = null
	if not item.is_empty():
		_model = Forage.make_model(item, MODEL_SIZE)
		add_child(_model)
	_glow.visible = _model != null


func _prompt_for(_player_index: int) -> String:
	if _shown_id.is_empty() or not DayCycle.doors_open():
		return ""
	return "Pick up %s" % GameData.get_forage(_shown_id).get("name", "it")


func _on_interacted(player_index: int) -> void:
	if _prompt_for(player_index).is_empty():
		return
	var is_new := not GameState.forage_log.has(_shown_id)
	var item := Forage.pick(spot_index, player_index)
	if item.is_empty():
		_refresh()
		return
	GameEvents.done("forage", player_index)
	var picked := _model
	_model = null
	_shown_id = ""
	_glow.visible = false
	var player := Player.find(get_tree(), player_index)
	if player != null and player.held_item == null and not player.movement_locked:
		_show_off(player, picked, is_new)
		return
	# Hands full: it hops up toward the chef and shrinks away into the basket.
	var to := picked.global_position + Vector3(0.0, 0.9, 0.0)
	if player != null:
		to = player.global_position + Vector3(0.0, 1.1, 0.0)
	var tween := picked.create_tween()
	tween.set_parallel()
	tween.tween_property(picked, "global_position", to, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_property(picked, "scale", Vector3.ONE * 0.05, 0.35).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(picked.queue_free)


# Up into the chef's hands, and they turn and hold it up to the camera.
func _show_off(player: Player, picked: Node3D, is_new: bool) -> void:
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	var facing := deg_to_rad(CameraRig.VIEW_YAW)  # Toward the camera, which looks in from that side.
	var chef := player.visual.get_node_or_null("Chef") as ChefModel
	var held := Node3D.new()
	held.position = HOLD_UP
	player.visual.add_child(held)
	var from := picked.global_transform
	picked.get_parent().remove_child(picked)
	held.add_child(picked)
	picked.global_transform = from
	var turn := player.visual.create_tween()
	turn.tween_property(player.visual, "rotation:y", player.visual.rotation.y + wrapf(facing - player.visual.rotation.y, -PI, PI), HOP_SECONDS).set_trans(Tween.TRANS_SINE)
	var hop := picked.create_tween()
	hop.set_parallel()
	hop.tween_property(picked, "position", Vector3.ZERO, HOP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	hop.tween_property(picked, "scale", Vector3.ONE * HOLD_SIZE, HOP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	hop.tween_property(picked, "rotation", Vector3.ZERO, HOP_SECONDS)
	if chef != null:
		chef.carrying = true  # Arms out in front, holding it.
	if is_new:
		var zoom := CameraZoomSettings.new()
		zoom.distance = 2.4
		zoom.pitch_degrees = 14.0
		zoom.yaw_degrees = CameraRig.VIEW_YAW
		player.request_camera_focus(player.global_position + Vector3(0.0, 0.9, 0.0), zoom)
	await get_tree().create_timer(HOP_SECONDS).timeout
	if is_new and is_instance_valid(held):
		held.add_child(_sparkles())
		var bounce := picked.create_tween()  # A happy little bounce in their hands.
		for i in 2:
			bounce.tween_property(picked, "position:y", 0.12, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			bounce.tween_property(picked, "position:y", 0.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	shown_off.emit()
	await get_tree().create_timer(NEW_SHOW_SECONDS if is_new else SHOW_SECONDS).timeout
	if is_instance_valid(held):
		var away := held.create_tween()  # Into the basket.
		away.tween_property(held, "scale", Vector3.ONE * 0.05, 0.18).set_ease(Tween.EASE_IN)
		away.tween_callback(held.queue_free)
	if not is_instance_valid(player):
		return
	if chef != null:
		chef.carrying = player.held_item != null
	if is_new:
		player.release_camera_focus()
	player.movement_locked = false
	player.ignore_interact_until_released()


# A little burst of pale gold sparkles, for a first find.
func _sparkles() -> GPUParticles3D:
	var burst := GPUParticles3D.new()
	burst.amount = 18
	burst.one_shot = true
	burst.explosiveness = 0.9
	burst.lifetime = 0.9
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 70.0
	process.initial_velocity_min = 0.6
	process.initial_velocity_max = 1.3
	process.gravity = Vector3(0.0, -1.2, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.2
	burst.process_material = process
	var mesh := SphereMesh.new()
	mesh.radius = 0.025
	mesh.height = 0.05
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.92, 0.55)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.85, 0.4)
	mesh.material = material
	burst.draw_pass_1 = mesh
	burst.emitting = true
	burst.finished.connect(burst.queue_free)
	return burst


func _make_glow() -> MeshInstance3D:
	var glow := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = GLOW_RADIUS
	mesh.bottom_radius = GLOW_RADIUS
	mesh.height = 0.01
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.95, 0.7, 0.18)
	mesh.material = material
	glow.mesh = mesh
	glow.position.y = 0.006
	glow.visible = false
	return glow

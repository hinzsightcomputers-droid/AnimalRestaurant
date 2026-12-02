# TrashBin: a pedal bin in the kitchen for throwing out food or drink nobody
# can use: a plate whose customer left, a spilled or wrong drink, the
# ingredients for a dish gone wrong. A thrown-out plate or set of ingredients
# whose order is still wanted goes back to waiting, so the kitchen makes it
# again (its ticket stays on the wheel). A dine-in plate's crockery is scraped
# and goes back on the rack, so the sink doesn't run short. It asks first (a
# box like a chat, "keep it" picked to start). One thing at a time:
# with a tray, the next one comes to hand.
class_name TrashBin
extends Station

const GROUP := "trash_bin"
const HEIGHT := 0.62
const RADIUS := 0.2
const BODY := Color(0.36, 0.5, 0.42)   # Sage, like the cabinets' trim.
const METAL := Color(0.72, 0.73, 0.76)

@export var order_board: OrderBoard

var _lid: Node3D


func _init() -> void:
	display_name = "Trash Bin"
	add_to_group(GROUP)
	var parts := Node3D.new()
	parts.name = "Visual"
	add_child(parts)
	var spot := Interactable.new()
	spot.name = "Interactable"
	spot.radius = 1.0
	spot.prompt_height = 1.1
	add_child(spot)
	var shape := CollisionShape3D.new()
	var can := CylinderShape3D.new()
	can.radius = RADIUS
	can.height = HEIGHT
	shape.shape = can
	shape.position.y = HEIGHT * 0.5
	add_child(shape)


func _ready() -> void:
	super._ready()
	interactable.prompt_for_player = _prompt_for
	_build()


func _prompt_for(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item == null:
		return ""
	var what := what_is(player.held_item)
	return "" if what.is_empty() else "Throw out the %s" % what


# What a held thing is called, if it can go in the bin ("" if it can't: dish
# bins, bags for delivery and the like have their own places).
static func what_is(item: RefCounted) -> String:
	if item is CookedDish:
		return (item as CookedDish).dish_name()
	if item is Drink:
		return (item as Drink).display_name()
	if item is Ingredients:
		return "ingredients"
	return ""


func _on_interacted(player_index: int) -> void:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item == null or player.movement_locked or what_is(player.held_item).is_empty():
		return
	# Asked first, in a box like a chat, so nothing goes in by accident.
	# "Keep it" comes first: pressing on through doesn't throw anything out.
	var item := player.held_item
	player.movement_locked = true
	player.interactor.lock_to(interactable)
	var box := ConversationBox.open(ConversationBox.parent_for(_view_manager(), player_index, self), player_index, "")
	var answer := await box.ask(Accounts.name_of(player_index), "Throw out the %s?" % what_is(item), ["No, keep it", "Yes, throw it out"])
	box.close()
	if not is_instance_valid(player):
		return
	player.ignore_interact_until_released()
	player.movement_locked = false
	player.interactor.unlock()
	if answer == 1 and player.held_item == item:
		throw_out(player_index)


func _view_manager() -> ViewManager:
	var managers := get_tree().root.find_children("*", "ViewManager", true, false)
	return managers.front() if not managers.is_empty() else null


# Throws out what this player's holding (already asked).
func throw_out(player_index: int) -> void:
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item == null:
		return
	var item := player.held_item
	var what := what_is(item)
	if what.is_empty():
		return
	var order: Order = null
	if item is CookedDish:
		order = (item as CookedDish).order
		if order.customer != null:
			var sink := get_tree().get_first_node_in_group(Sink.GROUP) as Sink
			if sink != null:
				sink.add_clean_plate()  # Scraped off, the plate goes back on the rack.
	elif item is Ingredients:
		order = (item as Ingredients).order
	player.set_held_item(null)
	var again := order != null and order_board != null and order in order_board.orders
	if again:
		order_board.set_state(order, Order.State.WAITING)  # Still wanted: it needs making again.
	GameEvents.announce("Threw out the %s.%s" % [what, " Its order needs making again." if again else ""])
	_flap()
	used.emit(self, player_index)


# The lid flips up as it goes in, and drops back with a clang.
func _flap() -> void:
	_play_bounce()
	_play_sound("plop", global_position + Vector3(0.0, HEIGHT, 0.0), -6.0, 0.7)
	var flip := _lid.create_tween()
	flip.tween_property(_lid, "rotation:x", -1.2, 0.08).set_ease(Tween.EASE_OUT)
	flip.tween_interval(0.25)
	flip.tween_property(_lid, "rotation:x", 0.0, 0.12).set_ease(Tween.EASE_IN)
	flip.tween_callback(_play_sound.bind("clack", global_position + Vector3(0.0, HEIGHT, 0.0), -4.0, 0.6))


func _play_sound(sound: String, at: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = CookSounds.get_sound(sound)
	player.volume_db = volume_db
	player.pitch_scale = pitch
	add_child(player)
	player.global_position = at
	player.play()
	player.finished.connect(player.queue_free)


# A round pedal bin: a tapered can with a band near the top, a metal lid
# hinged at the back with a little handle, and a pedal at the front (+z).
func _build() -> void:
	var body := _paint(BODY, 0.55)
	var metal := _paint(METAL, 0.3, 0.6)
	var can := CylinderMesh.new()
	can.top_radius = RADIUS
	can.bottom_radius = RADIUS * 0.86
	can.height = HEIGHT - 0.04
	can.material = body
	_part(can, Vector3(0.0, (HEIGHT - 0.04) * 0.5, 0.0))
	var band := CylinderMesh.new()
	band.top_radius = RADIUS * 1.02
	band.bottom_radius = RADIUS * 1.02
	band.height = 0.03
	band.material = metal
	_part(band, Vector3(0.0, HEIGHT - 0.1, 0.0))
	var foot := CylinderMesh.new()
	foot.top_radius = RADIUS * 0.88
	foot.bottom_radius = RADIUS * 0.9
	foot.height = 0.025
	foot.material = metal
	_part(foot, Vector3(0.0, 0.0125, 0.0))
	var pedal := BoxMesh.new()
	pedal.size = Vector3(0.11, 0.025, 0.07)
	pedal.material = metal
	_part(pedal, Vector3(0.0, 0.03, RADIUS * 0.9 + 0.03))
	# The lid turns on a hinge at the back, so it's built round that point.
	_lid = Node3D.new()
	_lid.position = Vector3(0.0, HEIGHT - 0.04, -RADIUS)
	visual.add_child(_lid)
	var top := CylinderMesh.new()
	top.top_radius = RADIUS * 0.92
	top.bottom_radius = RADIUS * 1.03
	top.height = 0.045
	top.material = metal
	var lid_part := MeshInstance3D.new()
	lid_part.mesh = top
	lid_part.position = Vector3(0.0, 0.0225, RADIUS)
	_lid.add_child(lid_part)
	var knob := SphereMesh.new()
	knob.radius = 0.022
	knob.height = 0.03
	knob.material = metal
	var knob_part := MeshInstance3D.new()
	knob_part.mesh = knob
	knob_part.position = Vector3(0.0, 0.05, RADIUS * 1.6)
	_lid.add_child(knob_part)


func _part(mesh: Mesh, at: Vector3) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	visual.add_child(part)


static func _paint(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = roughness
	paint.metallic = metallic
	return paint

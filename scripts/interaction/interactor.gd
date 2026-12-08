# Interactor: lives on a player and keeps track of the best Interactable in range
# (highest priority, then closest). The player tells it when to interact; it never reads input itself.
class_name Interactor
extends Node3D

signal focus_changed(interactable: Interactable)

var focused: Interactable = null
var locked_to: Interactable = null  # While set (e.g. mid-scrub), always use this one.


# Stick to one interactable until unlock(), so a busy player's presses can't
# drift to something else nearby.
func lock_to(interactable: Interactable) -> void:
	locked_to = interactable


func unlock() -> void:
	locked_to = null


func _physics_process(_delta: float) -> void:
	var player := get_parent() as Player
	if player != null and player.in_conversation():
		# Talking: interact moves the dialogue box on, so no prompt ("Chat") hangs over it.
		if focused != null:
			focused = null
			focus_changed.emit(null)
		return
	if locked_to != null:
		var stuck_on: Interactable = locked_to if locked_to.enabled else null  # A disabled target shows no prompt.
		if focused != stuck_on:
			focused = stuck_on
			focus_changed.emit(focused)
		return

	var best: Interactable = null
	var best_distance := INF

	for node in get_tree().get_nodes_in_group(Interactable.GROUP):
		var interactable := node as Interactable
		if interactable == null or not interactable.enabled:
			continue
		var distance := _flat_distance(global_position, interactable.global_position)
		if distance > interactable.radius:
			continue  # (Checked before the prompt: working that out is the costly part, and most are out of reach.)
		if _wall_between(interactable.global_position):
			continue  # (E.g. outside the kitchen's back wall, next to the sink on the other side.)
		if interactable.prompt_for(_player_index()).is_empty():
			continue  # Nothing this player can do there right now.
		var better_priority := best == null or interactable.priority > best.priority
		var same_priority_but_closer := best != null and interactable.priority == best.priority and distance < best_distance
		if better_priority or same_priority_but_closer:
			best = interactable
			best_distance = distance

	if best != focused:
		focused = best
		focus_changed.emit(focused)


func _player_index() -> int:
	var player := get_parent() as Player
	return player.player_index if player != null else 0


func try_interact(player_index: int) -> void:
	if focused != null:
		focused.interact(player_index)


# A room wall between us and there? Looked for along a line at waist height;
# only walls count (a counter or a customer in the way doesn't).
const WALL_CHECK_HEIGHT := 0.7
const WALL_SHORT_OF := 0.3

func _wall_between(to: Vector3) -> bool:
	var from := Vector3(global_position.x, global_position.y + WALL_CHECK_HEIGHT, global_position.z)
	var end := Vector3(to.x, from.y, to.z)
	if from.distance_to(end) <= WALL_SHORT_OF:
		return false
	end = end.move_toward(from, WALL_SHORT_OF)  # Something on a wall (a door, a shelf) isn't behind its own wall.
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, end)
	var player := get_parent() as CollisionObject3D
	if player != null:
		query.exclude = [player.get_rid()]
	for i in 4:  # Past what isn't a wall, up to a few things.
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return false
		if _is_wall(hit["collider"]):
			return true
		query.exclude = query.exclude + [hit["rid"]]
	return false


static func _is_wall(body: Object) -> bool:
	var node := body as Node
	if node == null:
		return false
	for child in node.get_children():
		if child is RoomPanel and (child as RoomPanel).kind == RoomPanel.Kind.WALL:
			return true
	return false


# Distance on the floor plane, so height differences don't matter.
func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))

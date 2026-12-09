# Outing: one regular out and about after hours (an entry in data/outings.json;
# Outings has the rules, Town builds one for each). Shown only while they're
# out (Outings.is_out, checked every so often), and while a chef's still
# talking or walking with them.
#   fishing: they stand on the bank with a rod, the bobber bobbing out on the
#     water; when a chef catches something nearby they say so (outing_catch).
#   walk: they walk the route slowly back and forth, pausing at each end.
#     "Walk together" walks the chef alongside them to the far end (the chef is
#     steered, like a reel's), with a line now and then (outing_walk) and one at
#     the end (outing_walk_end).
# Any chef can talk to them: Chat, Walk together (a walk), Say goodbye. The first
# talk of the day and the first thing done together add friendship
# (Outings.reward), floated up over them.
class_name Outing
extends Node3D

signal said(event: String)  # They said a line (for checks).

const ROD_GRIP := Vector3(0.16, 0.5, 0.18)   # Where the rod is held, from the figure (its front is +z).
const ROD_LENGTH := 1.4
const ROD_TILT := 35.0                         # Degrees up from level.
const BOBBER_OUT := 2.0                        # How far out in front the bobber floats.

var data: Dictionary = {}
var regular_id := ""
var figure: RegularFigure

var _interactable := Interactable.new()
var interactable: Interactable:  # (For checks.)
	get: return _interactable
var _view_manager: ViewManager
var _zoom := CameraZoomSettings.new()
var _shown := true
var _check_left := 0.0
var _talking := {}                 # player_index -> true while talking to them.
var _time := 0.0
# A walk.
var _route: Array[Vector3] = []
var _length := 0.0
var _along := 0.0                  # How far along the route they are.
var _dir := 1                      # Walking toward the end (1) or the start (-1).
var _pause_left := 0.0
var _walker: Player = null         # The chef walking along with them.
var _walk_line_left := 0.0
var _side := 1.0                   # Which side of them the chef walks (1: their right).
var _held_back := 0.0              # How long the chef's been stuck short of their side (then they swap sides).
var _walk_box: ConversationBox = null
var _ending_walk := false
# Fishing.
var _bobber: Node3D
var _line: Node3D
var _rod_tip: Node3D
var _counts := {}                  # The Fish Log's counts, to see what a chef just caught.


func _ready() -> void:
	top_level = true
	regular_id = String(data.get("regular", ""))
	var managers := get_tree().root.find_children("*", "ViewManager", true, false)
	_view_manager = managers[0] if not managers.is_empty() else null
	_zoom.distance = 3.4
	_zoom.pitch_degrees = 26.0
	_zoom.duration = 0.5
	_zoom.yaw_degrees = CameraRig.VIEW_YAW
	figure = RegularFigure.make(regular_id)
	add_child(figure)
	_interactable.radius = float(Outings.settings().get("talk_radius", 1.6))
	_interactable.priority = 1
	_interactable.prompt_for_player = _prompt
	_interactable.interacted.connect(_on_talk)
	figure.add_child(_interactable)
	match String(data.get("activity", "")):
		"walk":
			_build_route()
		"fishing":
			_build_fishing()
	GameEvents.did.connect(_on_did)
	_counts = _fish_counts()
	_set_shown(false)
	_check()


func record() -> Dictionary:
	return GameState.regulars.get(regular_id, {})


func regular_name() -> String:
	return record().get("name", regular_id.capitalize())


func is_shown() -> bool:
	return _shown


func is_walking_with(player: Player) -> bool:
	return _walker == player


func _process(delta: float) -> void:
	_time += delta
	_check_left -= delta
	if _check_left <= 0.0:
		_check()
	if not _shown:
		return
	if not _route.is_empty():
		_walk(delta)
	if _bobber != null:
		_bobber.position.y = float(data.get("water_y", -0.03)) + 0.02 + sin(_time * 2.2) * 0.012
		_stretch_line()


# Shown while they're out, or anyone's still with them.
func _check() -> void:
	_check_left = float(Outings.settings().get("check_seconds", 1.0))
	var out := Outings.is_out(data) or not _talking.is_empty() or _walker != null
	if out != _shown:
		_set_shown(out)
	if _shown and _talking.is_empty():
		_counts = _fish_counts()


func _set_shown(shown: bool) -> void:
	_shown = shown
	visible = shown
	_interactable.enabled = shown
	if _bobber != null:
		_bobber.visible = shown
		_line.visible = shown


# --- Talking -------------------------------------------------------------------

func _prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if not _shown or player == null or _talking.has(player_index) or player == _walker or _ending_walk:
		return ""
	if player.movement_locked or player.in_conversation() or player.hidden_from_own_view:
		return ""
	return String(Outings.settings().get("text", {}).get("talk", "Talk to {name}")).format({ "name": regular_name() })


func _on_talk(player_index: int) -> void:
	if _prompt(player_index).is_empty():
		return
	_talk(Player.find(get_tree(), player_index))


# One chef talks with them until they say goodbye, or set off on a walk together.
func _talk(player: Player) -> void:
	var index := player.player_index
	_talking[index] = true
	figure.talking = true
	_face(player.global_position)
	_hold(player)
	var menu: Dictionary = Outings.settings().get("menu", {})
	var box := _open_box(index)
	var line := _say("outing_greeting", index)
	_reward("talk")
	var walking := false
	while true:
		var options: Array = [menu.get("chat", "Chat")]
		var can_walk := not _route.is_empty() and _walker == null
		if can_walk:
			options.append(menu.get("walk", "Walk together"))
		options.append(menu.get("goodbye", "Say goodbye"))
		var picked := await box.ask(regular_name(), line["text"], options, line["emotion"])
		if picked == options.size() - 1:
			break
		if picked == 0:
			line = _say("outing_chat", index)
		elif _walker == null:
			walking = true
			break
	if walking:
		var start := _say("outing_walk_start", index)
		await box.tell(regular_name(), start["text"], start["emotion"])
		box.close()
		_talking.erase(index)
		figure.talking = not _talking.is_empty()
		_start_walk(player)
		return
	var farewell := _say("outing_farewell", index)
	await box.tell(regular_name(), farewell["text"], farewell["emotion"])
	box.close()
	_release(player)
	_talking.erase(index)
	figure.talking = not _talking.is_empty()


# Their line for `event` to that chef: { text, emotion, written } (written: false
# when nothing fits yet, and the text is "...").
func _say(event: String, player_index: int, extra: Dictionary = {}) -> Dictionary:
	said.emit(event)
	var regular := record()
	if regular.is_empty():
		return { "text": "...", "emotion": &"", "written": false }
	var facts := { "activity": String(data.get("activity", "")) }
	facts.merge(extra, true)
	var context := RegularMemory.dialogue_context(regular, Accounts.id_of(player_index), facts)
	var line := RegularMemory.say_feeling(regular, event, context)
	line["written"] = not String(line["text"]).is_empty()
	if not line["written"]:
		line["text"] = "..."
	return line


func _reward(kind: String) -> void:
	var points := Outings.reward(regular_id, kind)
	if points > 0:
		var text := String(Outings.settings().get("text", {}).get("points", "+{points} friendship")).format({ "points": points })
		FloatText.pop(self, figure.global_position + Vector3(0.9, 1.3, 0.3), text, Color(1.0, 0.55, 0.65))


func _hold(player: Player) -> void:
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	player.interactor.lock_to(_interactable)
	player.request_camera_focus((player.global_position + figure.global_position) * 0.5 + Vector3.UP, _zoom)


func _release(player: Player) -> void:
	if not is_instance_valid(player):
		return
	player.scripted_move = Vector2.ZERO
	player.movement_locked = false
	player.interactor.unlock()
	player.release_camera_focus()
	player.ignore_interact_until_released()


func _open_box(player_index: int) -> ConversationBox:
	return ConversationBox.open(ConversationBox.parent_for(_view_manager, player_index, self), player_index, regular_id)


func _face(point: Vector3) -> void:
	var to := point - figure.global_position
	if Vector2(to.x, to.z).length() > 0.05:
		figure.rotation.y = atan2(to.x, to.z)


# --- A walk ------------------------------------------------------------------------

func _build_route() -> void:
	for point in data.get("route", []):
		_route.append(Vector3(float(point[0]), 0.0, float(point[1])))
	for i in range(1, _route.size()):
		_length += _route[i - 1].distance_to(_route[i])
	var rng := RandomNumberGenerator.new()  # Somewhere along it, the same all day.
	rng.seed = hash("%s/%s/along" % [GameClock.today(), data.get("id", "")])
	_along = rng.randf() * _length
	figure.position = _point_at(_along)


func _point_at(distance: float) -> Vector3:
	var left := clampf(distance, 0.0, _length)
	for i in range(1, _route.size()):
		var piece := _route[i - 1].distance_to(_route[i])
		if left <= piece or i == _route.size() - 1:
			return _route[i - 1].lerp(_route[i], clampf(left / maxf(piece, 0.001), 0.0, 1.0))
		left -= piece
	return _route[0] if not _route.is_empty() else Vector3.ZERO


func _walk(delta: float) -> void:
	if not _talking.is_empty() or _ending_walk:
		figure.pose = ""
		return
	if _pause_left > 0.0:
		_pause_left -= delta
		figure.pose = ""
		return
	var before := _along
	_along += _dir * float(data.get("speed", 0.7)) * delta
	var arrived := _along <= 0.0 or _along >= _length
	_along = clampf(_along, 0.0, _length)
	figure.pose = "walk"
	var at := _point_at(_along)
	_face(at + (at - _point_at(before)).normalized())
	figure.position = at
	if _walker != null:
		_steer_walker()
		_walk_line_left -= delta
		if _walk_line_left <= 0.0 and _walk_box == null:
			_walk_line_left = float(Outings.settings().get("walk_line_seconds", 9.0))
			_walk_line()
	if arrived:
		_dir = -_dir
		_pause_left = float(data.get("pause", 6.0))
		figure.pose = ""
		if _walker != null:
			_end_walk()


# Off together toward the far end of the route.
func _start_walk(player: Player) -> void:
	_walker = player
	_dir = 1 if _along < _length * 0.5 else -1
	_pause_left = 0.0
	_walk_line_left = float(Outings.settings().get("walk_line_seconds", 9.0))
	player.release_camera_focus()  # The usual camera, following them along.
	player.movement_locked = true
	player.interactor.lock_to(_interactable)


# The chef keeps beside them, on their right, or their left if something's in
# the way there (a wall, a tree: held back a moment, they swap sides).
func _steer_walker() -> void:
	if not is_instance_valid(_walker):
		_walker = null
		return
	var ahead := Vector3(sin(figure.rotation.y), 0.0, cos(figure.rotation.y))
	var side := ahead.cross(Vector3.UP).normalized() * float(Outings.settings().get("walk_side", 0.8)) * _side
	var target := figure.global_position + side
	var to := Vector2(target.x - _walker.global_position.x, target.z - _walker.global_position.z)
	_held_back = _held_back + get_process_delta_time() if to.length() > 1.0 else 0.0
	if _held_back > 0.5:
		_held_back = 0.0
		_side = -_side
	_walker.scripted_move = to.normalized() * clampf(to.length() * 1.2, 0.0, 1.0) if to.length() > 0.08 else Vector2.ZERO
	if to.length() <= 0.08:
		_walker.visual.rotation.y = figure.rotation.y


# Something said along the way (if anything's been written for it).
func _walk_line() -> void:
	var line := _say("outing_walk", _walker.player_index)
	if not line["written"]:
		return
	_walk_box = _open_box(_walker.player_index)
	await _walk_box.tell(regular_name(), line["text"], line["emotion"])
	if _walk_box != null:
		_walk_box.close()
	_walk_box = null


# At the far end: a word, the friendship, and the chef's free again.
func _end_walk() -> void:
	var player := _walker
	_ending_walk = true
	if _walk_box != null:
		_walk_box.close()
		_walk_box = null
	if is_instance_valid(player):
		player.scripted_move = Vector2.ZERO
		_face(player.global_position)
		figure.talking = true
		var box := _open_box(player.player_index)
		_reward("together")
		var line := _say("outing_walk_end", player.player_index)
		await box.tell(regular_name(), line["text"], line["emotion"])
		box.close()
		figure.talking = not _talking.is_empty()
	_release(player)
	_walker = null
	_ending_walk = false


# --- Fishing -------------------------------------------------------------------

func _build_fishing() -> void:
	var at: Array = data.get("at", [0.0, 0.0])
	figure.position = Vector3(float(at[0]), 0.0, float(at[1]))
	figure.rotation_degrees.y = float(data.get("facing", 0.0))
	var rod := Node3D.new()
	rod.name = "Rod"
	rod.position = ROD_GRIP
	rod.rotation_degrees.x = -ROD_TILT  # Up and out over the water (its length runs along +z).
	figure.add_child(rod)
	var pole := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.008
	mesh.bottom_radius = 0.018
	mesh.height = ROD_LENGTH
	mesh.material = _paint(Color("71412C"))
	pole.mesh = mesh
	pole.rotation_degrees.x = 90.0
	pole.position.z = ROD_LENGTH / 2.0
	rod.add_child(pole)
	_rod_tip = Node3D.new()
	_rod_tip.position.z = ROD_LENGTH
	rod.add_child(_rod_tip)
	_bobber = Node3D.new()
	_bobber.name = "Bobber"
	_bobber.top_level = true
	add_child(_bobber)
	var forward := Vector3(sin(figure.rotation.y), 0.0, cos(figure.rotation.y))
	_bobber.position = figure.position + forward * BOBBER_OUT
	for half in [[0.0, Color("C7303A")], [0.03, Color("FFF6E8")]]:
		var ball := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.035
		sphere.height = 0.035 if half[0] == 0.0 else 0.04
		sphere.material = _paint(half[1])
		ball.mesh = sphere
		ball.position.y = half[0]
		_bobber.add_child(ball)
	_line = Node3D.new()
	_line.top_level = true
	add_child(_line)
	var thread := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.006, 0.006, 1.0)
	box.material = _paint(Color(0.95, 0.95, 0.95))
	thread.mesh = box
	thread.position.z = -0.5
	_line.add_child(thread)


func _stretch_line() -> void:
	var from := _rod_tip.global_position
	var to := _bobber.global_position + Vector3(0.0, 0.04, 0.0)
	if from.distance_to(to) < 0.01:
		return
	_line.global_position = from
	_line.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
	_line.scale = Vector3(1.0, 1.0, from.distance_to(to))


# A chef finished fishing: if they caught something near them, they say so.
func _on_did(what: String, player_index: int) -> void:
	if what != "fish" or not _shown or _bobber == null:
		return
	var now := _fish_counts()
	var caught := ""
	for fish_id in now:
		if int(now[fish_id]) > int(_counts.get(fish_id, 0)):
			caught = fish_id
	_counts = now
	var player := Player.find(get_tree(), player_index)
	if caught.is_empty() or player == null or not _talking.is_empty():
		return
	if player.global_position.distance_to(figure.global_position) > float(Outings.settings().get("catch_radius", 12.0)):
		return
	await get_tree().process_frame  # (Once the chef's free of the rod.)
	_talking[player_index] = true
	figure.talking = true
	_face(player.global_position)
	var box := _open_box(player_index)
	_reward("together")
	var line := _say("outing_catch", player_index, { "fish": GameData.get_fish(caught).get("name", "a fish") })
	await box.tell(regular_name(), line["text"], line["emotion"])
	box.close()
	_talking.erase(player_index)
	figure.talking = not _talking.is_empty()
	figure.rotation_degrees.y = float(data.get("facing", 0.0))  # Back to the water.


func _fish_counts() -> Dictionary:
	var counts := {}
	for fish_id in GameState.fish_log:
		counts[fish_id] = int(GameState.fish_log[fish_id].get("caught", 0))
	return counts


static func _paint(color: Color) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.8
	return paint

# StaffHelper: what every hired helper (see Staff) shares: coming in the front
# door and going home, walking the Guide's routes round the furniture (no body
# to bump into, so never in anyone's way), how they look and animate, and a
# few sounds. Each kind of helper (Busser, PrepCook) adds its own work: it
# starts walks with _walk(path, then), is told when one ends (_arrived) and
# looks round for something to do every THINK_SECONDS while idle (_think).
# Numbers, look and name in data/staff.json.
class_name StaffHelper
extends Node3D

const ARRIVED := 0.06          # Closer than this to a point on the route counts as there.
const TURN_SPEED := 9.0
const LEG_SECONDS := 25.0      # Still walking one route after this: they're stuck, so they skip to its end.
const THINK_SECONDS := 0.4     # How often they look round for something to do.
const HOLD_AT := Vector3(0.0, 0.52, 0.3)   # Where things are carried, in front of them.
const INSIDE_DOOR := Vector3(0.0, 0.0, -0.25)   # Just inside the front door, from the door spot (CustomerManager.door_point).
const IDLE := 0                # `job` with nothing on (each kind numbers its own jobs from 1).

var staff_id := ""
var settings: Dictionary = {}
var guide: Guide
var door := Vector3.ZERO       # The front door, and the street outside it.
var outside := Vector3.ZERO
var heading_home := false
var job := IDLE
var leaving := false           # On the way out the door: gone at the end of the walk.

var _path: Array[Vector3] = []
var _leg_time := 0.0
var _think_left := 0.0
var _face: Vector3 = Vector3.INF  # Somewhere to turn to while working, or INF.
var _model: Node3D = null
var _animations: AnimationPlayer = null
var _clips := {}
var _work_time := 0.0
var _work_left := 0.0


func _ready() -> void:
	add_to_group(Staff.GROUP)
	add_to_group(WalkAround.ON_FOOT)
	_build_look()


func _speed(key: String, fallback: float) -> float:
	return maxf(0.05, float(settings.get(key, fallback)))


# --- Coming and going ---------------------------------------------------------

# In off the street, through the front door.
func walk_in() -> void:
	global_position = outside
	reset_physics_interpolation()
	_walk([door, door + INSIDE_DOOR], IDLE, false)


# The day's done: each kind tidies up what it was doing (_finish_up), says its
# goodbye and walks out the front door.
func go_home() -> void:
	heading_home = true
	_finish_up()
	var said := Staff.line(staff_id, "heads_home")
	if not said.is_empty():
		GameEvents.announce(said)
	_leave()


# Put down whatever they're in the middle of, for going home (or being let go).
func _finish_up() -> void:
	pass


func _leave() -> void:
	var path := _route_to(door + INSIDE_DOOR)
	path.append(door)
	path.append(outside)
	leaving = true
	_walk(path, IDLE, false)


# --- Every frame -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_every_frame(delta)
	if not _path.is_empty():
		_follow_path(delta)
		_while_walking()
		_animate("walk", delta)
		return
	if leaving:
		queue_free()
		return
	if _face != Vector3.INF:
		_turn_to(_face - global_position, delta)
	_animate("idle", delta)
	if job == IDLE:
		_think_left -= delta
		if _think_left <= 0.0:
			_think_left = THINK_SECONDS
			if heading_home:
				_leave()
			else:
				_think()
	else:
		_at_work(delta)


# Each frame, walking or not (the busser counts how long tables have been messy).
func _every_frame(_delta: float) -> void:
	pass


# Each frame on the way somewhere (to give up on a job someone else took).
func _while_walking() -> void:
	pass


# Each frame standing still with a job on: the walk's end, then the work.
func _at_work(_delta: float) -> void:
	job = IDLE


# Nothing on: look round for something to do.
func _think() -> void:
	pass


# Counts down the job's _work_left; `done` when it runs out.
func _work(delta: float, done: Callable) -> void:
	_work_time += delta
	_work_left -= delta
	if _work_left <= 0.0:
		done.call()


# --- Getting about -------------------------------------------------------------

func _walk(path: Array[Vector3], then: int, clear_face := true) -> void:
	_path = path
	_leg_time = 0.0
	job = then
	if clear_face:
		_face = Vector3.INF


func _route_to(point: Vector3) -> Array[Vector3]:
	if guide != null:
		return guide.walking_route(global_position, point)
	var straight: Array[Vector3] = [Vector3(point.x, 0.0, point.z)]
	return straight


func _follow_path(delta: float) -> void:
	_leg_time += delta
	if _leg_time > LEG_SECONDS:  # Stuck somehow: there, at once.
		global_position = _path.back()
		reset_physics_interpolation()
		_path.clear()
		return
	var offset := _path[0] - global_position
	offset.y = 0.0
	var step := _speed("walk_speed", 1.7) * delta
	if offset.length() <= maxf(step, ARRIVED):
		global_position = Vector3(_path[0].x, global_position.y, _path[0].z)
		_path.pop_front()
		return
	var move := WalkAround.step(self, Vector3(_path[0].x, global_position.y, _path[0].z), _speed("walk_speed", 1.7), delta)  # Round anyone in the way.
	global_position += move
	_turn_to(move if move.length() > 0.0005 else offset, delta)


func _turn_to(direction: Vector3, delta: float) -> void:
	if Vector2(direction.x, direction.z).length() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-TURN_SPEED * delta))


# Where a chef stands to use a station: its prompt spot, on the floor.
func _in_front_of(station: Station) -> Vector3:
	var at := station.interactable.global_position
	return Vector3(at.x, 0.0, at.z)


# --- How they look ---------------------------------------------------------------

func _build_look() -> void:
	var look := Staff.look_of(staff_id)
	var path := String(look.get("path", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		_model = load(path).instantiate()
		add_child(_model)
		var height := CustomerDisplay.bounds(_model).size.y
		if height > 0.0:
			_model.scale = Vector3.ONE * (float(look.get("height", 1.0)) / height)
		var players := _model.find_children("*", "AnimationPlayer", true, false)
		_animations = players[0] if not players.is_empty() else null
		_clips = look.get("animations", GameData.regular_settings.get("model_animations", {}))
		HeadTurn.attach(_model)  # Looks at a chef nearby.
	else:  # No model: a plain little figure.
		var body := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.22
		capsule.height = 1.0
		body.mesh = capsule
		body.position.y = 0.5
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.85, 0.75, 0.6)
		body.material_override = material
		add_child(body)
		_model = body


# Walk or idle clips; a little sway at work for a model with no clips.
func _animate(what: String, delta: float) -> void:
	if _animations != null:
		var clip := String(_clips.get(what, what))
		if _animations.has_animation(clip) and _animations.assigned_animation != clip:
			_animations.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			_animations.play(clip, 0.25)
	if _model != null and _animations == null:
		_model.rotation.z = sin(_work_time * 8.0) * 0.06 if _working() else move_toward(_model.rotation.z, 0.0, delta)


# Whether they're at work on the spot (for the sway and bobs).
func _working() -> bool:
	return false


# --- How they sound ---------------------------------------------------------------

func _one_shot(sound: String, volume_db: float, pitch: float) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = CookSounds.get_sound(sound)
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.unit_size = 6.0
	player.position = HOLD_AT
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)

# ConstructionCrew: the three dogs in hard hats and safety vests who come by
# after hours on the night a stage was bought (StageFlow.crew_due, data/
# stage_flow.json "crew"). Once a chef is indoors and free, they walk in the
# front door to them, say they'll have it done before breakfast (a dialogue
# box), and walk back out. The building itself still happens in
# GameState.begin_day; this is the visit. DayManager adds it.
class_name ConstructionCrew
extends Node3D

const WALK_SPEED := 1.9
const STAGGER := 0.55      # Seconds between each dog setting off.
const STAND_OFF := 1.5     # How far from the chef they stop.
const SPACING := 0.85      # Between the dogs, side by side.
const CHECK_SECONDS := 0.5

var customer_manager: CustomerManager
var view_manager: ViewManager

var _waited := 0.0         # Seconds a chef has been indoors and free while the crew's due.
var _check_left := 0.0
var _visiting := false
var _dogs: Array[RegularFigure] = []
var _paths: Array = []     # Per dog: the points still to walk.
var _delays: Array[float] = []


func _process(delta: float) -> void:
	_walk(delta)
	if _visiting:
		return
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = CHECK_SECONDS
	if not StageFlow.crew_due() or not DayCycle.is_after_hours() or get_tree().paused:
		_waited = 0.0
		return
	var chef := _free_chef()
	if chef == null:
		_waited = 0.0
		return
	_waited += CHECK_SECONDS
	if _waited >= float(StageFlow.section("crew").get("arrive_after", 3.0)):
		visit(chef)


# A chef indoors with nothing on: not cooking, decorating, on the phone or talking.
func _free_chef() -> Player:
	for i in InputSetup.MAX_PLAYERS:
		var player := Player.find(get_tree(), i)
		if player == null or player.movement_locked or player.decorating or player.on_phone or player.in_conversation():
			continue
		if not RestaurantGrounds.outdoors(player.global_position):
			return player
	return null


# The whole visit: in, the talk, out. Also the debug panel's way to call them now.
func visit(chef: Player) -> void:
	if _visiting or chef == null:
		return
	_visiting = true
	var settings := StageFlow.section("crew")
	var door := customer_manager.door_point.global_position
	var outside := customer_manager.spawn_point.global_position
	var toward_door := Vector3(door.x - chef.global_position.x, 0.0, door.z - chef.global_position.z).normalized()
	if toward_door.length() < 0.1:
		toward_door = Vector3.BACK
	var side := toward_door.cross(Vector3.UP).normalized()
	var meet := chef.global_position + toward_door * STAND_OFF
	var dogs: Array = settings.get("dogs", [])
	for i in dogs.size():
		var dog := _make_dog(dogs[i], String(settings.get("model", "")))
		add_child(dog)
		dog.global_position = outside + side * (i - 1) * 0.4
		_dress(dog, dogs[i])
		_dogs.append(dog)
		var stand := meet + side * (i - (dogs.size() - 1) * 0.5) * SPACING
		_paths.append(customer_manager.routes().through(dog.global_position, [door, stand]))
		_delays.append(i * STAGGER)
	GameEvents.announce("The construction crew's here!")
	while _paths.any(func(p): return not p.is_empty()):
		await get_tree().process_frame

	chef.movement_locked = true
	for dog in _dogs:  # Everyone faces the chef.
		var to_chef := chef.global_position - dog.global_position
		dog.rotation.y = atan2(to_chef.x, to_chef.z)
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, chef.player_index, self), chef.player_index)
	var chef_name := Accounts.name_of(chef.player_index)
	for line in settings.get("lines", []):
		var who := clampi(int(line[0]), 0, _dogs.size() - 1)
		_dogs[who].talking = true
		await box.tell(String(dogs[who].get("name", "Crew")), StageFlow.fill(String(line[1]), chef_name))
		_dogs[who].talking = false
	box.close()
	if is_instance_valid(chef):
		chef.movement_locked = false
	GameState.crew_came = true
	SaveGame.save_game()

	for i in _dogs.size():  # Off they go, to get started.
		_paths[i] = customer_manager.routes().through(_dogs[i].global_position, [door, outside])
		_delays[i] = (_dogs.size() - 1 - i) * STAGGER * 0.6
	while _paths.any(func(p): return not p.is_empty()):
		await get_tree().process_frame
	for dog in _dogs:
		dog.queue_free()
	_dogs.clear()
	_paths.clear()
	_delays.clear()
	_visiting = false


func is_visiting() -> bool:
	return _visiting


func _walk(delta: float) -> void:
	for i in _dogs.size():
		var dog := _dogs[i]
		var path: Array = _paths[i]
		if path.is_empty():
			dog.pose = ""
			continue
		if _delays[i] > 0.0:
			_delays[i] -= delta
			continue
		dog.pose = "walk"
		var target: Vector3 = path[0]
		target.y = dog.global_position.y
		var step := target - dog.global_position
		var move := WALK_SPEED * delta
		if step.length() <= move:
			dog.global_position = target
			path.pop_front()
		else:
			dog.global_position += step.normalized() * move
			dog.rotation.y = lerp_angle(dog.rotation.y, atan2(step.x, step.z), 1.0 - exp(-10.0 * delta))


func _make_dog(record: Dictionary, model: String) -> RegularFigure:
	var dog := RegularFigure.make_from({ "path": model, "height": float(record.get("height", 1.0)) }, String(record.get("name", "crew")))
	if dog.get_child_count() == 0:  # No model: a little stand-in, so they're still there.
		CottageDressing._ball(dog, Vector3(0, 0.45, 0), 0.32, Color("D8B48A"), 1.3)
		CottageDressing._ball(dog, Vector3(0, 0.95, 0), 0.24, Color("D8B48A"))
	return dog


# A hard hat on the head bone (it nods with them) and a safety vest round the chest.
func _dress(dog: RegularFigure, record: Dictionary) -> void:
	var height := float(record.get("height", 1.0))
	var hat := _hard_hat(Color(String(record.get("hat", "#ffd23f"))), height)
	var vest := _vest(Color(String(record.get("vest", "#ff8a1f"))), height)
	var skeletons := dog.find_children("*", "Skeleton3D", true, false)
	var skeleton: Skeleton3D = skeletons[0] if not skeletons.is_empty() else null
	var head := -1
	if skeleton != null:
		for bone_name in HeadTurn.HEAD_BONES:
			head = skeleton.find_bone(bone_name)
			if head >= 0:
				break
	var top := dog.global_position + Vector3.UP * (height * 0.93)
	if head >= 0:
		var bone_at := skeleton.global_transform * skeleton.get_bone_global_pose(head).origin
		top = Vector3(bone_at.x, top.y, bone_at.z)
		var holder := BoneAttachment3D.new()
		holder.bone_name = skeleton.get_bone_name(head)
		skeleton.add_child(holder)
		holder.add_child(hat)
	else:
		dog.add_child(hat)
	hat.global_transform = Transform3D(dog.global_basis.orthonormalized(), top)
	dog.add_child(vest)
	vest.position = Vector3(0, height * 0.5, 0)


func _hard_hat(color: Color, height: float) -> Node3D:
	var hat := Node3D.new()
	hat.name = "HardHat"
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.45
	var dome := MeshInstance3D.new()
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = 0.14 * height
	dome_mesh.height = 0.14 * height
	dome_mesh.is_hemisphere = true
	dome.mesh = dome_mesh
	dome.material_override = material
	hat.add_child(dome)
	var brim := MeshInstance3D.new()
	var brim_mesh := CylinderMesh.new()
	brim_mesh.top_radius = 0.18 * height
	brim_mesh.bottom_radius = 0.18 * height
	brim_mesh.height = 0.018 * height
	brim.mesh = brim_mesh
	brim.material_override = material
	brim.position = Vector3(0, 0.005, 0.03 * height)  # Sticks out more at the front.
	hat.add_child(brim)
	var ridge := MeshInstance3D.new()  # The ridge down the middle.
	var ridge_mesh := BoxMesh.new()
	ridge_mesh.size = Vector3(0.035, 0.03, 0.27) * height
	ridge.mesh = ridge_mesh
	ridge.material_override = material
	ridge.position = Vector3(0, 0.125 * height, 0)
	hat.add_child(ridge)
	return hat


func _vest(color: Color, height: float) -> Node3D:
	var vest := Node3D.new()
	vest.name = "Vest"
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color * 0.25  # Hi-vis.
	var body := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.16 * height
	mesh.bottom_radius = 0.19 * height
	mesh.height = 0.24 * height
	body.mesh = mesh
	body.material_override = material
	vest.add_child(body)
	var stripe_material := StandardMaterial3D.new()
	stripe_material.albedo_color = Color("e8e8e8")
	stripe_material.metallic = 0.6
	stripe_material.roughness = 0.2
	var stripe := MeshInstance3D.new()  # The reflective band.
	var stripe_mesh := CylinderMesh.new()
	stripe_mesh.top_radius = 0.178 * height
	stripe_mesh.bottom_radius = 0.183 * height
	stripe_mesh.height = 0.03 * height
	stripe.mesh = stripe_mesh
	stripe.material_override = stripe_material
	stripe.position = Vector3(0, -0.03 * height, 0)
	vest.add_child(stripe)
	return vest

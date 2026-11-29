extends "res://tools/room_look_check.gd"

# The kitchen's layout with every station bought (STAGE=3 for the bigger
# kitchen): the freezer stands on the far wall facing the camera, nothing
# overlaps, and each station's prompt shows for a chef standing at it.
# Pictures from the play camera and from above. Run (not headless) with
# APPDATA pointing at a copy of a save with an account, and SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/kitchen_layout_check.tscn

const ALL := ["third_stove", "third_board", "second_oven", "fourth_stove", "fourth_board"]
var problems := 0


func _ready() -> void:
	for id in ALL:
		if not id in GameState.upgrades:
			GameState.upgrades.append(id)
	if not OS.get_environment("STAGE").is_empty():
		GameState.stage = int(OS.get_environment("STAGE"))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var player: Player = Player.find(get_tree(), 0)
	var prefix := "stage%d_" % GameState.stage

	# Stations in the kitchen don't overlap (their solid boxes, flat on the floor).
	var stations := _find(main, func(n): return n is StaticBody3D and n.get_parent() != null and n.is_visible_in_tree() and n.global_position.z < -5.3 and n.global_position.z > -11.5 and n.global_position.x > -2.5 and n.global_position.x < 7.2 and n.find_child("*", false) != null and n.get_class() == "StaticBody3D" and n.get_script() != null)
	var boxes := []
	for station in stations:
		for shape in station.find_children("*", "CollisionShape3D", false, false):
			if shape.shape is BoxShape3D:
				var size: Vector3 = (shape.shape as BoxShape3D).size
				var corners := [Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, 0.5)].map(func(c): return shape.global_transform * (c * size))
				var a: Vector3 = corners[0]
				var b: Vector3 = corners[1]
				boxes.append([station.name, Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), Vector2(absf(a.x - b.x), absf(a.z - b.z))).grow(-0.03)])
	for box in boxes:
		print("KITCHEN box %s x %.2f..%.2f z %.2f..%.2f" % [box[0], box[1].position.x - 0.03, box[1].end.x + 0.03, box[1].position.y - 0.03, box[1].end.y + 0.03])
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			if boxes[i][0] != boxes[j][0] and (boxes[i][1] as Rect2).intersects(boxes[j][1]):
				_check(false, "%s and %s overlap" % [boxes[i][0], boxes[j][0]])
	print("KITCHEN %d stations checked for overlaps" % stations.size())

	# The freezer faces the camera (+x), and its prompt shows from in front of it.
	var freezer: Node3D = main.find_children("*", "Freezer", true, false).front()
	var facing := freezer.global_transform.basis.z
	_check(facing.x > 0.9, "the freezer faces the camera (%s)" % facing)
	for station in main.get_node("Furniture").find_children("*", "Node3D", true, false).filter(func(n): return n.is_visible_in_tree() and "interactable" in n and not n is ChoppingBoard and n.global_position.z < -5.3 and n.global_position.z > -11.5 and n.global_position.x > -2.5):
		var interactable: Interactable = station.interactable
		if interactable == null:
			continue
		player.global_position = station.global_position + station.global_transform.basis.z * 0.85
		await get_tree().create_timer(0.35).timeout
		var focused: Interactable = player.interactor.focused
		_check(focused == interactable, "%s: reachable from in front (%s)" % [station.name, focused.get_parent().name if focused != null else "nothing"])

	player.global_position = Vector3(4.0, 0.0, -9.6)
	await get_tree().create_timer(1.5).timeout
	await _shot(prefix + "kitchen_play.png")
	player.global_position = freezer.global_position + facing * 0.85
	await get_tree().create_timer(1.5).timeout
	await _shot(prefix + "kitchen_freezer.png")
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	player.global_position = Vector3(-3.0, 0.0, 2.0)
	camera.global_position = Vector3(2.6, 8.0, -8.3)
	camera.look_at(Vector3(2.5, 0.0, -8.3), Vector3.FORWARD)
	await get_tree().create_timer(0.5).timeout
	await _shot(prefix + "kitchen_top.png")
	print("KITCHEN done, %d problem(s)" % problems)
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	print("KITCHEN %s: %s" % ["ok" if ok else "PROBLEM", what])
	if not ok:
		problems += 1

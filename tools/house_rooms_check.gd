extends "res://tools/room_look_check.gd"

# Inside the regulars' houses (House._build_room, data/houses.json "room"):
# every piece of furniture is a woodland home piece (home_*, WoodPiece; the
# Meshy model in design/interiors/ once it's made, a placeholder until then),
# none of the free pack is left, everything stands inside the room and clear
# of where the regular stands and of the way in, and each of their things
# (items) still has its "Look at" spot. Pictures of each room: the game camera
# from just inside the door, and a wide one from above the low side. Run (not
# headless) with APPDATA pointing at a copy of a save with an account and
# SHOTS=<folder>:
#   godot --resolution 1600x900 res://tools/house_rooms_check.tscn

var problems := 0


func _ready() -> void:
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
	var houses: Array = main.find_children("*", "House", true, false)
	_check(houses.size() == 3, "%d houses" % houses.size())
	for house: House in houses:
		var room: Node3D = house._room
		var name := house.regular_id
		var data: Dictionary = house.data.get("room", {})
		var half: Vector2 = house._room_size / 2.0
		for thing: Dictionary in data.get("furniture", []):
			_check(String(thing.get("model", "")).begins_with("home_"), "%s: %s is a home piece" % [name, thing.get("model", "")])
		var free_pack := room.find_children("*", "", true, false).filter(func(n): return n.scene_file_path.contains("KayKit") or (n is ModelFit and String((n as ModelFit).model.resource_path if (n as ModelFit).model != null else "").contains("KayKit")))
		_check(free_pack.is_empty(), "%s: no free-pack models (%d)" % [name, free_pack.size()])
		var pieces: Array = room.find_children("*", "WoodPiece", true, false)
		var furniture_count: int = data.get("furniture", []).size()
		_check(pieces.size() >= furniture_count, "%s: %d home pieces for %d furniture" % [name, pieces.size(), furniture_count])
		var regular_at := Vector2(data.get("regular_at", [0, 0])[0], data.get("regular_at", [0, 0])[1])
		for piece: WoodPiece in pieces:
			var box := _box_of(piece)
			if box.size == Vector3.ZERO:
				continue
			var low := box.position - room.global_position
			var high := box.end - room.global_position
			var inside := low.x > -half.x - 0.05 and high.x < half.x + 0.05 and low.z > -half.y - 0.05 and high.z < half.y + 0.05
			_check(inside, "%s: %s stands inside the room (x %.2f..%.2f z %.2f..%.2f)" % [name, piece.piece, low.x, high.x, low.z, high.z])
			var flat := high.y < 0.1  # (A rug.)
			if not flat:
				var clear_of_regular := not Rect2(low.x, low.z, high.x - low.x, high.z - low.z).grow(0.15).has_point(regular_at)
				_check(clear_of_regular, "%s: %s is clear of where %s stands" % [name, piece.piece, name])
				var clear_of_door := not Rect2(low.x, low.z, high.x - low.x, high.z - low.z).intersects(Rect2(-0.8, half.y - 1.9, 1.6, 1.9))
				_check(clear_of_door, "%s: %s is clear of the way in" % [name, piece.piece])
		for item: Dictionary in data.get("items", []):
			var found := room.find_child("Item_" + String(item.get("id", "")), true, false)
			_check(found != null, "%s: their %s is there" % [name, item.get("id", "")])
		if name == "stitches":  # The birthday candle he took home: only once he has, then at any stage.
			var candle := room.find_child("Item_birthday_candle", true, false) as Node3D
			var record: Dictionary = GameState.regulars["stitches"]
			var was_relationship: int = record["relationship"]
			record["kept_candle"] = false
			house._refresh()
			_check(candle != null and not candle.visible, "stitches: no candle before he keeps it")
			record["kept_candle"] = true
			record["relationship"] = 30  # Stage 2: below items_stage.
			house._refresh()
			_check(candle != null and candle.visible, "stitches: the candle stays once he's kept it (at stage 2 too)")
			record["relationship"] = was_relationship
		# Pictures.
		player.global_position = room.global_position + Vector3(0.0, 0.05, half.y - 1.2)
		player.visual.rotation.y = PI
		var rig: CameraRig = main.find_children("*", "CameraRig", true, false).front()
		for i in 3:
			rig.snap()
			await get_tree().process_frame
		await get_tree().create_timer(0.8).timeout
		await _shot("room_%s_game.png" % name)
		var wide := Camera3D.new()
		room.add_child(wide)
		wide.fov = 55.0
		wide.global_position = room.global_position + Vector3(6.2, 4.6, 2.6)
		wide.look_at(room.global_position + Vector3(-0.3, 0.6, -0.6))
		wide.make_current()
		await get_tree().create_timer(0.4).timeout
		await _shot("room_%s_wide.png" % name)
		if name == "stitches":  # A close look at the candle on his sewing desk, through the game camera.
			var eye := rig.get_viewport().get_camera_3d()
			rig.process_mode = Node.PROCESS_MODE_DISABLED
			eye.global_position = room.global_position + Vector3(1.9, 1.45, -1.0)
			eye.look_at(room.global_position + Vector3(1.9, 0.8, -2.0))
			await get_tree().create_timer(0.3).timeout
			await _shot("room_stitches_candle.png")
			rig.process_mode = Node.PROCESS_MODE_INHERIT
		wide.queue_free()
		await get_tree().process_frame
	print("ROOMS ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


static func _box_of(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var piece: AABB = (node as VisualInstance3D).global_transform * (node as VisualInstance3D).get_aabb()
		box = piece if first else box.merge(piece)
		first = false
	return box


func _check(passed: bool, what: String) -> void:
	if not passed or OS.get_environment("VERBOSE") == "1":
		print("ROOMS %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1


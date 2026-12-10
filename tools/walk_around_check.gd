extends "res://tools/room_look_check.gd"

# Couriers and staff walk round people (WalkAround, 2026-12-10): a Moober-style
# delivery comes in with a chef standing right in its way on the lane and
# someone else on foot (as a helper or another courier would be) in its way up
# the room. It must keep its distance from both, still get to the pickup spot,
# and a customer must count it as someone to wait for. Run with APPDATA pointing
# at a copy of a save with an account (headless is fine):
#   godot --headless res://tools/walk_around_check.tscn
# Prints WALKAROUND ALL OK, or WALKAROUND FAIL lines.

var fails := 0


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
	var player := Player.find(get_tree(), 0)
	var manager: DeliveryManager = get_tree().root.find_children("*", "DeliveryManager", true, false)[0]
	var caller := { "kind": "townsfolk", "id": "olive", "name": "Olive", "species": "tortoise", "regular_id": "" }
	manager.add_delivery(GameData.random_dish(), caller)
	var courier: Courier = manager._couriers.back()
	var path: Array[Vector3] = courier._path.duplicate()
	var legs := [courier.global_position] + path
	# Someone in the way on each of its last two legs, a little off its line.
	var a: Vector3 = legs[legs.size() - 3].lerp(legs[legs.size() - 2], 0.5)
	var b: Vector3 = legs[legs.size() - 2].lerp(legs[legs.size() - 1], 0.5)
	player.movement_locked = true
	player.global_position = Vector3(a.x + 0.1, player.global_position.y, a.z)
	var helper := Node3D.new()  # Stands in for Juno or another courier.
	helper.add_to_group(WalkAround.ON_FOOT)
	main.add_child(helper)
	helper.global_position = Vector3(b.x, 0.0, b.z + 0.1)
	var closest_player := INF
	var closest_helper := INF
	var clock := 0.0
	while courier.is_walking() and clock < 40.0:
		await get_tree().physics_frame
		clock += get_physics_process_delta_time()
		closest_player = minf(closest_player, _flat(courier.global_position - player.global_position))
		closest_helper = minf(closest_helper, _flat(courier.global_position - helper.global_position))
	_expect(not courier.is_walking(), "gets to the pickup spot (%.1f s)" % clock)
	_expect(_flat(courier.global_position - path.back()) < 0.05, "stands right on its spot")
	_expect(closest_player > 0.35, "keeps off the chef in its way (closest %.2f m)" % closest_player)
	_expect(closest_helper > 0.35, "keeps off the helper in its way (closest %.2f m)" % closest_helper)
	# A customer heading at the courier waits for it, as for a chef.
	var customer: Customer = load("res://scenes/customers/customer.tscn").instantiate()
	main.add_child(customer)
	customer.global_position = courier.global_position + Vector3(0.0, 0.0, 0.6)
	_expect(customer._blocked(courier.global_position - customer.global_position, 0.1), "a customer walking into it waits")
	customer.queue_free()
	print("WALKAROUND ALL OK" if fails == 0 else "WALKAROUND FAIL (%d)" % fails)
	get_tree().quit()


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _expect(ok: bool, what: String) -> void:
	print(("CHECK ok   " if ok else "WALKAROUND FAIL  ") + what)
	if not ok:
		fails += 1

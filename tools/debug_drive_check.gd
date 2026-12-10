extends "res://tools/room_look_check.gd"

# The debug panel's "Try the delivery drive" (F3, Phone): in the daytime, with
# no orders, it puts two pretend orders in the cart and player 1 drives them.
#   godot --resolution 1600x900 res://tools/debug_drive_check.tscn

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
	var panel: Node = _find(main, func(n): return n.get_script() != null and n.get_script().resource_path.ends_with("debug_panel.gd"))[0]
	panel._try_drive()
	await get_tree().create_timer(4.0).timeout
	await _shot("debug_drive.png")
	var car: DeliveryCar = get_tree().root.find_children("*", "DeliveryCar", true, false)[0]
	var drives := get_tree().root.find_children("*", "DeliveryDrive", true, false)
	var ok := car.driver == 0 and not drives.is_empty() and (drives[0] as DeliveryDrive).bags.size() == 2
	print("DEBUGDRIVE ", "OK" if ok else "FAILED (driver %d, drives %d)" % [car.driver, drives.size()])
	get_tree().quit(0 if ok else 1)

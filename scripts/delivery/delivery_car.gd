# DeliveryCar: the restaurant's own little delivery cart, parked out front by
# the lane (data/phone.json "drive": parked_at). During the night shift a chef
# can drive deliveries instead of waiting for Delivery Duck: bring a bagged
# delivery over and put it in the back ("Put ... in the cart": its courier
# goes home), as many as you like, then climb in ("Drive the deliveries") for
# DeliveryDrive. Other chefs carry on at the restaurant meanwhile. Bags in the
# cart (or out on a drive) keep the night going, as a waiting courier does.
# From stage 4 (data/stages.json "delivery_van") it's the restaurant's own van
# instead (data/phone.json "van"): bigger, with a closed back, and the only way
# across-town baskets get delivered (see MooberOrders: too far for the courier).
class_name DeliveryCar
extends Node3D

var manager: DeliveryManager
var loaded: Array[TakeoutBag] = []
var driver := -1  # The chef out driving, or -1.
var waiting_driver := -1  # Co-op: the chef at the wheel waiting for a navigator to hop in, or -1.
var navigator := -1  # The chef out navigating, or -1.

var interactable := Interactable.new()
var _bags_shown: Array[Node3D] = []
var _look: Node3D = null
var _shape := CollisionShape3D.new()
var _is_van := false
var _check_in := 0.0


func settings() -> Dictionary:
	return GameData.phone_settings.get("drive", {})


static func van_settings() -> Dictionary:
	return GameData.phone_settings.get("van", {})


# The restaurant has its van (a built stage with "delivery_van").
static func has_van() -> bool:
	for stage in range(1, GameState.stage + 1):
		if bool(Stages.info(stage).get("delivery_van", false)):
			return true
	return false


# An across-town order: only the van takes it.
static func is_far(order: Order) -> bool:
	return order != null and bool(order.caller.get("far", false))


static func vehicle_word() -> String:
	return "van" if has_van() else "cart"


func _ready() -> void:
	var body := StaticBody3D.new()
	body.add_child(_shape)
	add_child(body)
	interactable.radius = 2.0
	interactable.prompt_height = 2.0
	interactable.prompt_for_player = _prompt_for
	interactable.interacted.connect(_on_interacted)
	add_child(interactable)
	_dress()


# The cart or the van, parked in its spot (it changes when stage 4 is built).
func _dress() -> void:
	_is_van = has_van()
	var parked: Dictionary = van_settings() if _is_van else settings()
	var at: Array = parked.get("parked_at", settings().get("parked_at", [10.6, 8.1]))
	position = Vector3(float(at[0]), 0.0, float(at[1]))
	rotation.y = deg_to_rad(float(parked.get("parked_turn", settings().get("parked_turn", 180.0))))
	if _look != null:
		_look.queue_free()
	_look = build_look(_is_van)
	add_child(_look)
	var box := BoxShape3D.new()
	box.size = Vector3(1.7, 2.4, 3.7) if _is_van else Vector3(1.5, 1.6, 2.6)
	_shape.shape = box
	_shape.position.y = box.size.y / 2.0
	interactable.radius = 2.6 if _is_van else 2.0
	interactable.prompt_height = 2.7 if _is_van else 2.0
	_refresh_bags()


func _process(delta: float) -> void:
	_check_in -= delta
	if _check_in <= 0.0:
		_check_in = 1.0
		_check_waiting()
		if has_van() != _is_van and driver < 0:
			_dress()


# Whether it's holding the night up: bags in it, or out on a drive.
func busy() -> bool:
	return not loaded.is_empty() or driver >= 0


func available() -> bool:
	return DayCycle.is_night() and GameState.phone_unlocked and driver < 0


# What there is for this chef to do at the wheel (the Guide): "drive" once it's
# loaded and nobody's basket is only part in, "navigate" when another chef's
# waiting for someone to hop in, "wait" when they're the one waiting, or "".
func job_for(player_index: int) -> String:
	if not available() or loaded.is_empty() or not _waiting_basket().is_empty():
		return ""
	if waiting_driver < 0 or not needs_navigator():
		return "drive"
	return "wait" if waiting_driver == player_index else "navigate"


func _prompt_for(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if player == null or not available() or player.movement_locked:
		return ""
	var bag := player.held_item as TakeoutBag
	if bag != null and bag.is_delivery():
		if manager.is_goodbye(bag.dish.order):
			return ""  # A regular's last order goes with the courier, who brings their note.
		return "Put %s's %s in the %s" % [bag.dish.order.caller.get("name", "?"), bag.contents_name(), vehicle_word()]
	if player.held_item == null and not loaded.is_empty():
		if needs_navigator():
			if waiting_driver == player_index:
				return DeliveryDrive.nav_text("waiting_prompt")
			if waiting_driver >= 0:
				return DeliveryDrive.nav_text("nav_prompt", { "driver": Accounts.name_of(waiting_driver) })
			return DeliveryDrive.nav_text("drive_prompt")
		return "Drive the deliveries (%d)" % loaded.size() if loaded.size() > 1 else "Drive the delivery"
	return ""


func _on_interacted(player_index: int) -> void:
	if _prompt_for(player_index).is_empty():
		return
	var player := Player.find(get_tree(), player_index)
	var bag := player.held_item as TakeoutBag
	if bag != null:
		player.set_held_item(null)
		loaded.append(bag)
		manager.send_home(bag.dish.order)
		var basket_left := _basket_left(bag.dish.order)
		if basket_left > 0:
			GameEvents.announce("%s's %s is in the van. %d more from their basket to go!" % [bag.dish.order.caller.get("name", "?"), bag.contents_name(), basket_left])
		else:
			GameEvents.announce("%s's %s is in the %s. Load more, or climb in and drive!" % [bag.dish.order.caller.get("name", "?"), bag.contents_name(), vehicle_word()])
		_refresh_bags()
		return
	if _waiting_basket() != "":
		GameEvents.announce("%s's basket isn't all in yet: the van takes it all at once." % _waiting_basket())
		return
	if needs_navigator():
		if waiting_driver < 0:
			waiting_driver = player_index
			GameEvents.announce(DeliveryDrive.nav_text("waiting", { "driver": Accounts.name_of(player_index) }))
		elif waiting_driver == player_index:
			_stop_waiting()
		else:
			var at_wheel := Player.find(get_tree(), waiting_driver)
			waiting_driver = -1
			if at_wheel != null:
				_drive(at_wheel, player)
		return
	_drive(player)


# How many of `order`'s across-town basket are still not in the van.
func _basket_left(order: Order) -> int:
	if not is_far(order) or manager == null:
		return 0
	var basket: String = order.caller.get("basket_id", "")
	var left := 0
	for other: Order in manager.order_board.orders:
		if is_far(other) and other.caller.get("basket_id", "") == basket and not loaded.any(func(b): return b.dish.order == other):
			left += 1
	return left


# Whose across-town basket is part-loaded (the rest still cooking), or "".
func _waiting_basket() -> String:
	for bag in loaded:
		if _basket_left(bag.dish.order) > 0:
			return String(bag.dish.order.caller.get("name", "?"))
	return ""


func _drive(player: Player, nav: Player = null) -> void:
	driver = player.player_index
	navigator = nav.player_index if nav != null else -1
	if nav != null:
		nav.movement_locked = true
	var bags := loaded.duplicate()
	loaded.clear()
	_refresh_bags()
	player.movement_locked = true
	var drive := DeliveryDrive.new()
	drive.view_manager = manager.view_manager if manager != null else null
	drive.player_index = player.player_index
	drive.bags = bags
	drive.manager = manager
	drive.van = _is_van
	drive.navigator = navigator
	add_child(drive)
	await drive.shown
	player.visible = false
	if nav != null:
		nav.visible = false
	await drive.finished
	player.visible = true
	var out := global_transform * Vector3(-1.5 if _is_van else -1.4, 0.0, 0.0)  # Beside it, at the driver's side.
	player.global_position = Vector3(out.x, 0.0, out.z)
	player.ignore_interact_until_released()
	player.movement_locked = false
	driver = -1
	if nav != null and is_instance_valid(nav):
		nav.visible = true
		var beside := global_transform * Vector3(1.5, 0.0, 0.0)  # The passenger's side.
		nav.global_position = Vector3(beside.x, 0.0, beside.z)
		nav.ignore_interact_until_released()
		nav.movement_locked = false
	navigator = -1


# The bags in the back, one little parcel each.
func _refresh_bags() -> void:
	for node in _bags_shown:
		node.queue_free()
	_bags_shown.clear()
	for i in loaded.size():
		var parcel := MeshInstance3D.new()
		var cube := BoxMesh.new()
		cube.size = Vector3(0.3, 0.32, 0.24)
		parcel.mesh = cube
		parcel.material_override = CottageDressing._paint(Color("E8D2A6"))
		parcel.position = Vector3(-0.35, 1.31 + i * 0.33, 0.6) if _is_van and i < 3 else Vector3(-0.3 + (i % 3) * 0.3, 0.98 + (i / 3) * 0.33, -0.75)
		parcel.visible = not _is_van or i < 3  # In the van: up to three stacked on the passenger seat.
		add_child(parcel)
		_bags_shown.append(parcel)


# The van (stage 4): a cream box van with a red band and roof, an open-sided
# cab with a bench, and a big plate-and-cloche sign on each side (placeholder
# shapes, merged into one mesh). Front toward +z. The driver's bench is where
# the cart's is (DeliveryDrive seats the chef the same way).
static func build_van_look(signs := true) -> Node3D:
	var look := Node3D.new()
	look.name = "Look"
	var shapes := Node3D.new()
	look.add_child(shapes)
	var cream := Color("F3E6CC")
	var red := Color("C8423A")
	var wood := Color("8A5A3C")
	var dark := Color("4A3024")
	CottageDressing._box(shapes, Vector3(0, 0.62, -0.1), Vector3(1.6, 0.44, 3.6), cream)  # The body, all along.
	CottageDressing._box(shapes, Vector3(0, 0.42, -0.1), Vector3(1.62, 0.1, 3.62), red)  # Its red skirt.
	CottageDressing._box(shapes, Vector3(0, 1.0, 1.38), Vector3(1.5, 0.34, 0.6), cream)  # The bonnet.
	CottageDressing._box(shapes, Vector3(0, 0.75, 1.72), Vector3(1.4, 0.2, 0.08), Color("B8B0A0"))  # The bumper.
	CottageDressing._box(shapes, Vector3(0, 1.0, 0.55), Vector3(1.3, 0.3, 0.5), wood)  # The bench.
	CottageDressing._box(shapes, Vector3(0, 1.28, 0.32), Vector3(1.3, 0.3, 0.08), wood)  # Its back.
	CottageDressing._box(shapes, Vector3(0, 1.28, 1.05), Vector3(1.5, 0.22, 0.2), dark)  # The dashboard.
	var wheel := CottageDressing._cyl(shapes, Vector3(0.3, 1.32, 0.92), 0.16, 0.16, 0.03, dark)  # Steering wheel, the driver's side.
	wheel.rotation.x = deg_to_rad(60.0)
	for x in [-0.76, 0.76]:  # The cab's pillars, front and back.
		CottageDressing._cyl(shapes, Vector3(x, 1.66, 1.12), 0.035, 0.035, 1.1, red)
		CottageDressing._cyl(shapes, Vector3(x, 1.66, 0.0), 0.035, 0.035, 1.1, red)
	CottageDressing._box(shapes, Vector3(0, 2.24, 0.58), Vector3(1.64, 0.08, 1.36), red)  # The cab's roof.
	CottageDressing._box(shapes, Vector3(0, 2.16, 1.12), Vector3(1.5, 0.1, 0.06), red)  # The windscreen's top.
	CottageDressing._box(shapes, Vector3(0, 1.62, -1.0), Vector3(1.6, 1.56, 1.85), cream)  # The closed back.
	CottageDressing._box(shapes, Vector3(0, 2.42, -1.0), Vector3(1.66, 0.06, 1.9), red)  # Its roof edge.
	CottageDressing._box(shapes, Vector3(0, 1.05, -1.0), Vector3(1.63, 0.16, 1.87), red)  # A red band low down.
	CottageDressing._box(shapes, Vector3(0, 1.6, -1.94), Vector3(0.04, 1.3, 0.04), dark)  # The back doors' seam.
	for side in ([-1.0, 1.0] if signs else []):  # The sign on each side: a plate under a cloche (not from inside: DeliveryDrive).
		var plate := CottageDressing._cyl(shapes, Vector3(side * 0.81, 1.62, -1.0), 0.42, 0.42, 0.03, Color("FFFDF6"))
		plate.rotation.z = PI / 2.0
		var cloche := CottageDressing._ball(shapes, Vector3(side * 0.8, 1.66, -1.0), 0.26, Color("D9A441"))
		cloche.scale = Vector3(0.25, 0.75, 1.0)
		CottageDressing._ball(shapes, Vector3(side * 0.85, 1.88, -1.0), 0.05, Color("D9A441"))
		CottageDressing._box(shapes, Vector3(side * 0.82, 1.42, -1.0), Vector3(0.04, 0.05, 0.62), Color("D9A441"))
	for x in [-0.8, 0.8]:
		for z in [-1.25, 1.15]:
			var tyre := CottageDressing._cyl(shapes, Vector3(x, 0.34, z), 0.34, 0.34, 0.18, dark)
			tyre.rotation.z = PI / 2.0
			var hub := CottageDressing._cyl(shapes, Vector3(x * 1.08, 0.34, z), 0.13, 0.13, 0.04, Color("F2C14E"))
			hub.rotation.z = PI / 2.0
	for x in [-0.5, 0.5]:  # Headlamps.
		CottageDressing._ball(shapes, Vector3(x, 1.0, 1.69), 0.09, Color("FFE8A8")).material_override = CottageDressing._paint(Color("FFE8A8"), true)
	MeshMerge.merge(shapes)
	return look


# A little red delivery cart with a striped canopy and the restaurant's name
# on a board (placeholder shapes, merged into one mesh). Front toward +z.
static func build_look(van := false, signs := true) -> Node3D:
	if van:
		return build_van_look(signs)
	var look := Node3D.new()
	look.name = "Look"
	var shapes := Node3D.new()
	look.add_child(shapes)
	var red := Color("C8423A")
	var wood := Color("8A5A3C")
	var dark := Color("4A3024")
	CottageDressing._box(shapes, Vector3(0, 0.62, 0), Vector3(1.4, 0.36, 2.4), red)  # The body.
	CottageDressing._box(shapes, Vector3(0, 0.82, -0.6), Vector3(1.4, 0.06, 1.2), wood)  # The open back's floor.
	for side in [-1.0, 1.0]:  # Its low sides at the back.
		CottageDressing._box(shapes, Vector3(side * 0.67, 0.98, -0.6), Vector3(0.06, 0.3, 1.2), red)
	CottageDressing._box(shapes, Vector3(0, 0.98, -1.17), Vector3(1.4, 0.3, 0.06), red)
	CottageDressing._box(shapes, Vector3(0, 1.0, 0.55), Vector3(1.2, 0.3, 0.5), wood)  # The seat.
	CottageDressing._box(shapes, Vector3(0, 1.28, 0.35), Vector3(1.2, 0.3, 0.08), wood)  # Its back.
	CottageDressing._box(shapes, Vector3(0, 0.95, 1.05), Vector3(1.3, 0.25, 0.3), red)  # The front.
	var wheel := CottageDressing._cyl(shapes, Vector3(0, 1.2, 0.95), 0.16, 0.16, 0.03, dark)  # Steering wheel.
	wheel.rotation.x = deg_to_rad(60.0)
	for post_x in [-0.62, 0.62]:  # The canopy on four posts.
		for post_z in [-1.1, 0.8]:
			CottageDressing._cyl(shapes, Vector3(post_x, 1.45, post_z), 0.03, 0.03, 1.3, dark)
	for i in 6:  # Red and cream stripes, 25 cm each.
		CottageDressing._box(shapes, Vector3(-0.75 + (i + 0.5) * 0.25, 2.12, -0.15), Vector3(0.25, 0.05, 2.2), Color("D9473F") if i % 2 == 0 else Color("F6E7CF"))
	for x in [-0.72, 0.72]:
		for z in [-0.8, 0.8]:
			var tyre := CottageDressing._cyl(shapes, Vector3(x, 0.32, z), 0.32, 0.32, 0.16, dark)
			tyre.rotation.z = PI / 2.0
			var hub := CottageDressing._cyl(shapes, Vector3(x * 1.08, 0.32, z), 0.12, 0.12, 0.04, Color("F2C14E"))
			hub.rotation.z = PI / 2.0
	for x in [-0.45, 0.45]:  # Headlamps.
		CottageDressing._ball(shapes, Vector3(x, 0.9, 1.22), 0.08, Color("FFE8A8")).material_override = CottageDressing._paint(Color("FFE8A8"), true)
	MeshMerge.merge(shapes)
	return look


# Co-op (data/navigator.json min_players chefs or more): a drive takes a
# driver and a navigator.
static func needs_navigator() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	return tree != null and tree.get_nodes_in_group(Player.GROUP).size() >= int(DeliveryDrive._read_nav().get("min_players", 2))


# The chef waiting at the wheel walked off, or there's nothing left to take.
func _check_waiting() -> void:
	if waiting_driver < 0:
		return
	var at_wheel := Player.find(get_tree(), waiting_driver)
	if at_wheel == null or loaded.is_empty() or not needs_navigator() or at_wheel.global_position.distance_to(global_position) > 4.0:
		_stop_waiting()


func _stop_waiting() -> void:
	if waiting_driver >= 0 and Player.find(get_tree(), waiting_driver) != null:
		GameEvents.announce(DeliveryDrive.nav_text("got_out", { "driver": Accounts.name_of(waiting_driver), "vehicle": vehicle_word() }))
	waiting_driver = -1

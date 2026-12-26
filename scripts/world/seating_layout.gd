# SeatingLayout: builds the dining room's seating for the restaurant's stage
# from data/seating.json (tables, round tables, window booths and the bar with
# its stools, each with its own spot and angle, placed loosely like a real
# restaurant), hangs a pendant lamp over each table, and puts the chefs' start
# spots, the courier pickup and anything a stage moves where that stage says.
# Called by StageLayout.apply when the restaurant loads (the scene reloads
# each morning, so a newly built stage shows up then).
class_name SeatingLayout
extends RefCounted

const PATH := "res://data/seating.json"
const TABLE_SCENE := "res://scenes/furniture/table.tscn"
const CHAIR_SCENE := "res://scenes/furniture/chair.tscn"
const LAMP_SCENE := "res://scenes/style/pendant_lamp.tscn"
const LAMP_HEIGHT := 3.0
const LAMP_DROP := 0.4

const TABLE_SIZE := 1.05        # A two-seat table's top, across (the round four-seater is the model's own 1.4).
const TABLE_CHAIRS := 0.95      # Its chairs either side, from the middle.
const ROUND_CHAIRS := 1.02      # A round table's four chairs, from the middle.
const BOOTH_LENGTH := 1.25      # How far a booth runs out from the window wall...
const BOOTH_TABLE := Vector2(0.78, 1.1)  # ...its table (across, out from the wall)...
const BENCH_FROM_MIDDLE := 0.7  # ...its benches either side...
const BENCH_DEPTH := 0.5
const BOOTH_REACH := 1.6     # How far from a booth's table a chef can clear or wipe it (a table's own is 1.3): from behind a bench too.
const BENCH_BACK := 1.15        # ...with tall upholstered backs.
const BAR_DEPTH := 0.62
const STOOL_OUT := 0.72         # Stools from the counter's middle line, on the room side.

const WOOD := Color(0.62, 0.4, 0.25)
const WOOD_DARK := Color(0.45, 0.28, 0.17)
const TOP_WOOD := Color(0.82, 0.62, 0.4)
const LEATHER := Color(0.72, 0.2, 0.17)
const LEATHER_DARK := Color(0.55, 0.14, 0.12)
const BRASS := Color(0.85, 0.66, 0.3)

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else { "stages": {} }
	return _data


# The layout for `stage`: the highest one listed at or below it.
static func for_stage(stage: int) -> Dictionary:
	var stages: Dictionary = data().get("stages", {})
	var best := 0
	for key in stages.keys():
		var n := int(key)
		if n <= stage and n > best:
			best = n
	return stages.get(str(best), {})


static func build(main: Node) -> void:
	var furniture := main.get_node_or_null("Furniture")
	if furniture == null:
		return
	var layout := for_stage(GameState.stage)
	for record in layout.get("seating", []):
		match String(record.get("kind", "table")):
			"table": _add_table(main, furniture, record, false)
			"round": _add_table(main, furniture, record, true)
			"booth": _add_booth(main, furniture, record)
			"bar": _add_bar(furniture, record)
	if layout.has("patio"):  # Stage 3's terrace out front.
		furniture.add_child(Patio.make(layout["patio"]))
	if layout.has("back_deck"):  # Stage 3's deck out the back, by the pond.
		furniture.add_child(BackDeck.make(layout["back_deck"]))
		BackDeck.clear_trees(main.get_node_or_null("RestaurantRoom/Outside"), layout["back_deck"])
	for built in range(GameState.stage, 0, -1):  # The regulars' photo wall, from the stage that brings it.
		if Stages.info(built).has("photo_wall"):
			furniture.add_child(PhotoWall.make(Stages.info(built)["photo_wall"]))
			break
	if PartyBookings.is_open():  # Stage 4's stairs up to the party room, and the room.
		main.add_child.call_deferred(PartyRoom.make())
	if Rooftop.is_open():  # Stage 5's roof terrace, up the stairs off the back deck.
		main.add_child.call_deferred(Rooftop.make())
	if Apprentice.is_open():  # Stage 5's apprentice, by the pass.
		main.add_child.call_deferred(Apprentice.make())
	if MusicCorner.is_open():  # Stage 4's music corner.
		furniture.add_child(MusicCorner.make())
	if EventNights.is_open():  # Stage 5's event nights.
		furniture.add_child(EventNights.make())
	if BusVisitors.is_open():  # Stage 5's visitors from out of town, and their guest book.
		furniture.add_child(BusVisitors.make())
	if FamousGuests.is_open():  # Stage 5's famous guest each season, and the Wall of Fame.
		furniture.add_child(FamousGuests.make())
	if CookingClass.is_open():  # Stage 4's cooking classes after hours.
		furniture.add_child(CookingClass.make())
	if TvShow.is_open():  # Stage 5's TV cooking show after hours.
		furniture.add_child(TvShow.make())
	if Makeover.is_open():  # Stage 5's signature look (picked once).
		furniture.add_child(Makeover.make())
	var decor_moves: Dictionary = layout.get("move_decor", {})  # The room's own decor (a plant in the way of the patio's side door).
	for node_name in decor_moves.keys():
		var piece := main.get_node_or_null("RestaurantRoom/Decor/" + String(node_name)) as Node3D
		if piece != null:
			piece.position = Vector3(float(decor_moves[node_name][0]), piece.position.y, float(decor_moves[node_name][1]))
	var moves: Dictionary = layout.get("move", {})
	for node_name in moves.keys():
		var node := furniture.get_node_or_null(String(node_name)) as Node3D
		var at: Array = moves[node_name]
		if node != null:
			node.position = Vector3(float(at[0]), node.position.y, float(at[1]))
	var rug := main.get_node_or_null("RestaurantRoom/Rug") as ModelFit
	if rug != null and layout.has("rug"):  # Under the tables, wherever they are.
		var record: Dictionary = layout["rug"]
		rug.position = Vector3(float(record["at"][0]), rug.position.y, float(record["at"][1]))
		rug.rotation.y = deg_to_rad(float(record.get("turn", 0.0)))
		if record.has("size"):
			rug.size = Vector3(float(record["size"][0]), rug.size.y, float(record["size"][1]))
	var spawns: Array = layout.get("spawns", [])
	var players := main.get_node_or_null("PlayerManager")
	if players != null:
		for i in spawns.size():
			var marker := players.get_node_or_null("Spawn%d" % i) as Node3D
			if marker != null:
				marker.position = Vector3(float(spawns[i][0]), 0.0, float(spawns[i][1]))
	var delivery := main.get_node_or_null("DeliveryManager")
	if delivery != null and layout.has("pickup"):
		var pickup := delivery.get_node_or_null("PickupPoint") as Node3D
		if pickup != null:
			pickup.position = Vector3(float(layout["pickup"][0]), 0.0, float(layout["pickup"][1]))
		if layout.has("pickup_line"):
			delivery.set("pickup_line", Vector3(float(layout["pickup_line"][0]), 0.0, float(layout["pickup_line"][1])))


# Floor rectangles [x1, z1, x2, z2] decor must keep off at `stage`: each piece
# of seating with room to walk round it and pull a chair out, and the
# stage's own keep_clear (the line, the walk in front of the kitchen).
static func keep_clear(stage: int) -> Array:
	var layout := for_stage(stage)
	var out: Array = layout.get("keep_clear", []).duplicate(true)
	var garden := false
	for built in range(1, stage + 1):
		garden = garden or bool(Stages.info(built).get("kitchen_garden", false))
	if garden:  # The kitchen garden's beds, and room to stand at them.
		var half: Array = KitchenGarden.settings().get("bed_size", [1.0, 1.0])
		for bed in KitchenGarden.settings().get("beds", []):
			out.append([float(bed[0]) - float(half[0]) * 0.5 - 0.4, float(bed[1]) - float(half[1]) * 0.5 - 0.4, float(bed[0]) + float(half[0]) * 0.5 + 0.4, float(bed[1]) + float(half[1]) * 0.5 + 0.4])
	if layout.has("patio"):  # The whole deck: it's the restaurant's now, not the front yard's.
		var patio: Dictionary = layout["patio"]
		var middle: Array = patio.get("at", [0.0, 0.0])
		var size: Array = patio.get("size", [0.0, 0.0])
		out.append([float(middle[0]) - float(size[0]) * 0.5 - 0.3, float(middle[1]) - float(size[1]) * 0.5, float(middle[0]) + float(size[0]) * 0.5 + 0.3, float(middle[1]) + float(size[1]) * 0.5 + 0.4])
	if layout.has("back_deck"):  # The back deck and its steps, and the pond past it.
		var deck := BackDeck.rect_of(layout["back_deck"])
		out.append([deck[0] - 0.6, deck[1] - 0.6, deck[2] + 0.3, deck[3]])
		var pond := BackDeck.pond_rect_of(layout["back_deck"])
		if not pond.is_empty():
			out.append([pond[0] - 0.5, pond[1] - 0.5, pond[2] + 0.5, pond[3] + 0.5])
	const WALK := 0.55
	for record in layout.get("seating", []):
		var kind := String(record.get("kind", "table"))
		var at: Array = record.get("at", [0.0, 0.0])
		var x := float(at[0])
		var z := float(at[1])
		match kind:
			"table", "round":
				var reach := (ROUND_CHAIRS if kind == "round" else TABLE_CHAIRS) + 0.3 + WALK
				out.append([x - reach, z - reach, x + reach, z + reach])
			"booth":
				var half := BENCH_FROM_MIDDLE + BENCH_DEPTH * 0.5 + 0.1
				out.append([x - half, z - BOOTH_LENGTH * 0.5 - WALK - 0.3, x + half, z + BOOTH_LENGTH * 0.5 + 0.2])
			"bar":
				var a: Array = record.get("from", [0.0, 0.0])
				var b: Array = record.get("to", [0.0, 0.0])
				var behind := 1.6  # The chefs' walk behind the bar, to the drinks.
				out.append([minf(float(a[0]), float(b[0])) - BAR_DEPTH * 0.5 - behind, minf(float(a[1]), float(b[1])) - WALK, maxf(float(a[0]), float(b[0])) + STOOL_OUT + 0.25 + WALK, maxf(float(a[1]), float(b[1])) + WALK])
	return out


# --- Tables --------------------------------------------------------------------

# A two-seat table with a chair either side, or the round four-seater.
static func _add_table(main: Node, furniture: Node, record: Dictionary, round: bool) -> void:
	var table := _new_table(record)
	table.seat_kind = "outside" if record.get("outdoor", false) else ("round" if round else "table")
	table.rotation.y = deg_to_rad(float(record.get("turn", 0.0)))
	furniture.add_child(table)
	var model := table.get_node_or_null("Visual/Model") as ModelFit
	if not round:  # Smaller than the round one: a table for two.
		if model != null:
			model.size = Vector3(TABLE_SIZE, model.size.y, TABLE_SIZE)
		_set_collision(table, Vector3(TABLE_SIZE * 0.85, 0.8, TABLE_SIZE * 0.85), Vector3(0.0, 0.4, 0.0))
	var sides: Array[Vector3] = [Vector3.LEFT, Vector3.RIGHT]
	if round:
		sides.append_array([Vector3.FORWARD, Vector3.BACK])
	for side in sides:
		var chair := _new_seat(table, "%s%s" % [table.name, _side_name(side)])
		var reach := ROUND_CHAIRS if round else TABLE_CHAIRS
		chair.transform = Transform3D(Basis.looking_at(-side, Vector3.UP, true), side * reach)  # Facing the table.
		chair.transform = table.transform * chair.transform
		furniture.add_child(chair)
		chair.meal_reach = reach - (0.32 if round else 0.3)  # Each plate a little in from the edge.
	if not record.get("outdoor", false):  # (Out on the patio the string lights do it.)
		_add_lamp(main, table.position)


static func _new_table(record: Dictionary) -> DiningTable:
	var table := (load(TABLE_SCENE) as PackedScene).instantiate() as DiningTable
	var spot := String(record.get("spot", ""))
	table.name = "Table_%s" % (spot if not spot.is_empty() else "new")
	table.spot = spot
	var at: Array = record.get("at", [0.0, 0.0])
	table.position = Vector3(float(at[0]), 0.0, float(at[1]))
	return table


static func _new_seat(table: DiningTable, seat_name: String) -> Seat:
	var seat := (load(CHAIR_SCENE) as PackedScene).instantiate() as Seat
	seat.name = seat_name
	seat.table = table
	return seat


static func _side_name(side: Vector3) -> String:
	if side == Vector3.LEFT:
		return "Left"
	if side == Vector3.RIGHT:
		return "Right"
	return "Back" if side == Vector3.FORWARD else "Front"


# --- Booths --------------------------------------------------------------------

# A booth against the window wall: a table running out from the wall and a
# bench either side, facing across it. Benches stay where they are at night.
static func _add_booth(main: Node, furniture: Node, record: Dictionary) -> void:
	var table := _new_table(record)
	table.seat_kind = "booth"
	furniture.add_child(table)
	table.interactable.radius = BOOTH_REACH  # Its benches keep chefs back: reach across them.
	_replace_visual(table, _booth_table_mesh())
	_set_collision(table, Vector3(BOOTH_TABLE.x, 0.8, BOOTH_TABLE.y), Vector3(0.0, 0.4, 0.0))
	for side in [-1.0, 1.0]:
		var bench := _new_seat(table, "%s%s" % [table.name, "Left" if side < 0.0 else "Right"])
		bench.stays_put = true
		var facing := Vector3(-side, 0.0, 0.0)  # Towards the table.
		bench.position = table.position + Vector3(side * BENCH_FROM_MIDDLE, 0.0, 0.0)
		bench.basis = Basis.looking_at(facing, Vector3.UP, true)
		furniture.add_child(bench)
		_replace_visual(bench, _bench_mesh())
		_set_collision(bench, Vector3(BOOTH_LENGTH, 1.0, BENCH_DEPTH), Vector3(0.0, 0.5, -0.05))
		bench.meal_reach = BENCH_FROM_MIDDLE - BOOTH_TABLE.x * 0.25
		# Customers slide in from the end of the bench that faces the room.
		bench.approach_point.global_position = bench.global_position + Vector3(0.0, 0.0, -BOOTH_LENGTH * 0.5 - 0.35)
	_add_lamp(main, table.position)


static func _booth_table_mesh() -> Node3D:
	var root := Node3D.new()
	_box(root, Vector3(BOOTH_TABLE.x, 0.06, BOOTH_TABLE.y), Vector3(0.0, DiningTable.TOP_HEIGHT - 0.03, 0.0), TOP_WOOD)
	_box(root, Vector3(BOOTH_TABLE.x - 0.08, 0.04, BOOTH_TABLE.y - 0.08), Vector3(0.0, DiningTable.TOP_HEIGHT - 0.08, 0.0), WOOD_DARK)
	_box(root, Vector3(0.12, DiningTable.TOP_HEIGHT - 0.08, 0.12), Vector3(0.0, (DiningTable.TOP_HEIGHT - 0.08) * 0.5, 0.0), WOOD_DARK)
	_box(root, Vector3(0.5, 0.04, 0.5), Vector3(0.0, 0.02, 0.0), WOOD_DARK)
	return root


# A bench seen from its seat: seat cushion, a tall padded back behind (local -z),
# a wooden frame and base. Runs along local x.
static func _bench_mesh() -> Node3D:
	var root := Node3D.new()
	_box(root, Vector3(BOOTH_LENGTH, 0.36, BENCH_DEPTH), Vector3(0.0, 0.18, -0.05), WOOD)
	_box(root, Vector3(BOOTH_LENGTH - 0.04, 0.1, BENCH_DEPTH - 0.04), Vector3(0.0, 0.41, -0.03), LEATHER)
	_box(root, Vector3(BOOTH_LENGTH, BENCH_BACK, 0.14), Vector3(0.0, BENCH_BACK * 0.5, -0.27), WOOD)
	_box(root, Vector3(BOOTH_LENGTH - 0.08, BENCH_BACK - 0.5, 0.1), Vector3(0.0, 0.46 + (BENCH_BACK - 0.5) * 0.5, -0.2), LEATHER)
	for i in 3:  # Tufted rows on the back.
		_box(root, Vector3(BOOTH_LENGTH - 0.12, 0.012, 0.02), Vector3(0.0, 0.62 + i * 0.16, -0.145), LEATHER_DARK)
	_box(root, Vector3(BOOTH_LENGTH + 0.02, 0.05, 0.2), Vector3(0.0, BENCH_BACK + 0.02, -0.26), WOOD_DARK)
	return root


# --- The bar -------------------------------------------------------------------

# A counter from `from` to `to` with stools along its room side (+x), each
# stool with its own stretch of counter (a table of one), so one dirty spot
# doesn't close the whole bar. Stools stay put at night.
static func _add_bar(furniture: Node, record: Dictionary) -> void:
	var from_at: Array = record.get("from", [0.0, 0.0])
	var to_at: Array = record.get("to", [0.0, 0.0])
	var a := Vector3(float(from_at[0]), 0.0, float(from_at[1]))
	var b := Vector3(float(to_at[0]), 0.0, float(to_at[1]))
	var count := maxi(1, int(record.get("stools", 4)))
	var along := (b - a).normalized()
	var length := a.distance_to(b)
	var piece := length / count
	var room_side := along.cross(Vector3.UP).normalized()
	if room_side.x < 0.0:
		room_side = -room_side
	for i in count:
		var middle := a + along * piece * (i + 0.5)
		var table := (load(TABLE_SCENE) as PackedScene).instantiate() as DiningTable
		table.name = "Bar_%d" % (i + 1)
		table.spot = String(record.get("spot", "bar"))
		table.seat_kind = "bar"
		table.position = middle
		table.basis = Basis.looking_at(room_side, Vector3.UP, true)  # Local +z towards the stools, x along the bar.
		furniture.add_child(table)
		_replace_visual(table, _bar_mesh(piece, i == 0, i == count - 1))
		_set_collision(table, Vector3(piece, 0.82, BAR_DEPTH), Vector3(0.0, 0.41, 0.0))
		var stool := _new_seat(table, "BarStool_%d" % (i + 1))
		stool.stays_put = true
		stool.position = middle + room_side * STOOL_OUT
		stool.basis = Basis.looking_at(-room_side, Vector3.UP, true)
		furniture.add_child(stool)
		_replace_visual(stool, _stool_mesh())
		_set_collision(stool, Vector3(0.42, 1.0, 0.42), Vector3(0.0, 0.5, 0.0))
		stool.meal_reach = STOOL_OUT


# One stool's stretch of counter: local x along the bar, +z the stool side.
static func _bar_mesh(length: float, first: bool, last: bool) -> Node3D:
	var root := Node3D.new()
	var top := DiningTable.TOP_HEIGHT
	_box(root, Vector3(length, top - 0.06, BAR_DEPTH - 0.1), Vector3(0.0, (top - 0.06) * 0.5, -0.02), WOOD)
	_box(root, Vector3(length - 0.06, top - 0.24, 0.02), Vector3(0.0, (top - 0.06) * 0.5, BAR_DEPTH * 0.5 - 0.06), WOOD_DARK)  # A panel down the front.
	_box(root, Vector3(length + (0.03 if last else 0.0) + (0.03 if first else 0.0), 0.06, BAR_DEPTH + 0.06), Vector3((0.015 if first else 0.0) - (0.015 if last else 0.0), top - 0.03, 0.0), TOP_WOOD)
	_box(root, Vector3(length, 0.03, 0.03), Vector3(0.0, 0.18, BAR_DEPTH * 0.5 + 0.06), BRASS)  # The foot rail.
	return root


static func _stool_mesh() -> Node3D:
	var root := Node3D.new()
	var seat := MeshInstance3D.new()
	var cushion := CylinderMesh.new()
	cushion.top_radius = 0.2
	cushion.bottom_radius = 0.2
	cushion.height = 0.08
	cushion.material = _material(LEATHER)
	seat.mesh = cushion
	seat.position = Vector3(0.0, 0.46, 0.0)
	root.add_child(seat)
	var post := MeshInstance3D.new()
	var pole := CylinderMesh.new()
	pole.top_radius = 0.035
	pole.bottom_radius = 0.035
	pole.height = 0.42
	pole.material = _material(BRASS)
	post.mesh = pole
	post.position = Vector3(0.0, 0.21, 0.0)
	root.add_child(post)
	var foot := MeshInstance3D.new()
	var base := CylinderMesh.new()
	base.top_radius = 0.16
	base.bottom_radius = 0.18
	base.height = 0.04
	base.material = _material(WOOD_DARK)
	foot.mesh = base
	foot.position = Vector3(0.0, 0.02, 0.0)
	root.add_child(foot)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.13
	torus.outer_radius = 0.155
	torus.material = _material(BRASS)
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.2, 0.0)
	root.add_child(ring)
	return root


# --- Helpers -------------------------------------------------------------------

static func _add_lamp(main: Node, at: Vector3) -> void:
	var lamps := main.get_node_or_null("Lamps")
	if lamps == null or not ResourceLoader.exists(LAMP_SCENE):
		return
	var lamp := (load(LAMP_SCENE) as PackedScene).instantiate() as Node3D
	lamp.name = "PendantLamp_%d" % lamps.get_child_count()
	lamp.position = Vector3(at.x, LAMP_HEIGHT, at.z)
	if "drop" in lamp:
		lamp.set("drop", LAMP_DROP)
	lamps.add_child(lamp)


# Swaps a seat's or table's model for `mesh` (built here), keeping its Visual
# node (chairs go up on tables through it, and the style pass finds it).
static func _replace_visual(node: Node3D, mesh: Node3D) -> void:
	var visual := node.get_node_or_null("Visual") as Node3D
	if visual == null:
		return
	for child in visual.get_children():
		visual.remove_child(child)
		child.queue_free()
	mesh.name = "Model"
	visual.add_child(mesh)


static func _set_collision(node: Node3D, size: Vector3, at: Vector3) -> void:
	var collision := node.get_node_or_null("Collision") as CollisionShape3D
	if collision == null:
		return
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	collision.position = at


static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	parent.add_child(instance)
	return instance


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.75
	return material

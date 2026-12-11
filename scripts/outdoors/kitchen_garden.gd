# KitchenGarden: stage 3's raised beds behind the restaurant (data/garden.json,
# GameState.garden: one record per bed, { crop, grown, watered_on }). After
# hours a chef plants a crop in an empty bed (a choice in a dialogue box),
# waters it once a day (the soil goes dark), and harvests it once it's ripe,
# into the pantry (Pantry), where the dishes it freshens take one when
# they're ordered (OrderBoard) for a bigger tip. Each bed watered yesterday
# grows a day overnight (grow_overnight, from GameState.begin_day). BackGarden
# adds it once a stage with "kitchen_garden" is built.
class_name KitchenGarden
extends Node3D

const PATH := "res://data/garden.json"
const FRAME_HEIGHT := 0.26
const FRAME_WOOD := Color(0.52, 0.34, 0.2)
const SOIL_DRY := Color(0.48, 0.35, 0.24)
const SOIL_WET := Color(0.27, 0.18, 0.12)
const CHECK_EVERY := 1.0

static var _data: Dictionary = {}

var view_manager: ViewManager
var _beds: Array[Node3D] = []
var _shown: Array[String] = []   # Per bed: what it shows now, to rebuild only on a change.
var _check_left := 0.0
var _busy := false


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func settings() -> Dictionary:
	return data().get("settings", {})


static func crops() -> Array:
	return data().get("crops", [])


static func crop(crop_id: String) -> Dictionary:
	for record in crops():
		if record.get("id", "") == crop_id:
			return record
	return {}


# Whether the stage built has the garden.
static func is_built() -> bool:
	for stage in range(1, GameState.stage + 1):
		if bool(Stages.info(stage).get("kitchen_garden", false)):
			return true
	return false


# Every bed's record, one per bed in the data (empty ones {}).
static func beds() -> Array:
	var count: int = settings().get("beds", []).size()
	while GameState.garden.size() < count:
		GameState.garden.append({})
	return GameState.garden


static func is_ripe(bed: Dictionary) -> bool:
	return not bed.is_empty() and int(bed.get("grown", 0)) >= int(crop(String(bed.get("crop", ""))).get("days", 99))


static func watered_today(bed: Dictionary) -> bool:
	return String(bed.get("watered_on", "")) == GameState.date


# The night's growing (GameState.begin_day, before the date moves on): each bed
# watered on `yesterday` grows a day. Returns how many beds came ripe.
static func grow_overnight(yesterday: String) -> int:
	if not is_built():
		return 0
	var ripened := 0
	for bed in beds():
		if bed.is_empty() or is_ripe(bed) or String(bed.get("watered_on", "")) != yesterday:
			continue
		bed["grown"] = int(bed.get("grown", 0)) + 1
		if is_ripe(bed):
			ripened += 1
	return ripened


# The tip a dish freshened by the garden adds, as a percent.
static func fresh_tip_percent() -> float:
	return float(settings().get("fresh_tip_percent", 15))


# The crop a dish can be freshened with, if any is in the pantry now, else "".
static func fresh_crop_for(dish: Dictionary) -> String:
	for record in crops():
		if dish.get("id", "") in record.get("freshens", []) and int(GameState.pantry.get(record["id"], 0)) > 0:
			return record["id"]
	return ""


# Takes a crop from the pantry to freshen an order's dish; true if one was there.
static func freshen(order: Order) -> bool:
	if not is_built() or order.dish.is_empty():
		return false
	var crop_id := fresh_crop_for(order.dish)
	if crop_id.is_empty():
		return false
	GameState.pantry[crop_id] = int(GameState.pantry[crop_id]) - 1
	if GameState.pantry[crop_id] <= 0:
		GameState.pantry.erase(crop_id)
	order.fresh = true
	return true


func _ready() -> void:
	name = "KitchenGarden"
	var size: Array = settings().get("bed_size", [1.0, 1.0])
	var spots: Array = settings().get("beds", [])
	for i in spots.size():
		var bed := Node3D.new()
		bed.name = "Bed%d" % i
		bed.position = Vector3(float(spots[i][0]), 0.0, float(spots[i][1]))
		add_child(bed)
		_build_frame(bed, Vector2(float(size[0]), float(size[1])))
		var spot := Interactable.new()
		spot.name = "Interactable"
		spot.radius = 0.95
		spot.prompt_height = 0.9
		spot.prompt_for_player = _prompt_for.bind(i)
		spot.interacted.connect(_on_interacted.bind(i))
		bed.add_child(spot)
		_beds.append(bed)
		_shown.append("?")
	_refresh()


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_EVERY
		_refresh()


func bed_node(index: int) -> Node3D:
	return _beds[index]


func _prompt_for(player_index: int, index: int) -> String:
	if _busy or not DayCycle.doors_open():
		return ""
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item != null:
		return ""
	var bed: Dictionary = beds()[index]
	if bed.is_empty():
		return "Plant something"
	if is_ripe(bed):
		return "Harvest %s" % crop(bed["crop"]).get("name", "it")
	if not watered_today(bed):
		return "Water the %s" % String(crop(bed["crop"]).get("name", "bed")).to_lower()
	return ""


func _on_interacted(player_index: int, index: int) -> void:
	var player := Player.find(get_tree(), player_index)
	if player == null or _busy or _prompt_for(player_index, index).is_empty():
		return
	var bed: Dictionary = beds()[index]
	if bed.is_empty():
		await _plant(player, index)
	elif is_ripe(bed):
		harvest(index)
	else:
		water(index)
	_refresh()


# Asks which crop, in a dialogue box, and plants it.
func _plant(player: Player, index: int) -> void:
	_busy = true
	player.movement_locked = true
	var options: Array = []
	for record in crops():
		options.append("%s  (%d days)" % [record.get("name", "?"), int(record.get("days", 1))])
	options.append("Not now")
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, player.player_index, self), player.player_index)
	var picked := await box.ask("", "What should we grow here?", options)
	box.close()
	player.movement_locked = false
	_busy = false
	if picked >= 0 and picked < crops().size():
		plant(index, String(crops()[picked]["id"]))


# Plants `crop_id` in an empty bed (also for checks and the debug panel).
func plant(index: int, crop_id: String) -> void:
	if not beds()[index].is_empty() or crop(crop_id).is_empty():
		return
	beds()[index] = { "crop": crop_id, "grown": 0, "watered_on": "" }
	GameEvents.announce("Planted %s. Water them every day!" % String(crop(crop_id).get("name", "it")).to_lower())
	SaveGame.save_game()
	_refresh()


func water(index: int) -> void:
	var bed: Dictionary = beds()[index]
	if bed.is_empty() or is_ripe(bed) or watered_today(bed):
		return
	bed["watered_on"] = GameState.date
	_splash(_beds[index])
	var left := int(crop(bed["crop"]).get("days", 1)) - int(bed.get("grown", 0))
	GameEvents.announce("Watered. %s" % ("Ready to pick tomorrow!" if left <= 1 else "%d more days to go." % left))
	SaveGame.save_game()
	_refresh()


func harvest(index: int) -> void:
	var bed: Dictionary = beds()[index]
	if not is_ripe(bed):
		return
	var record := crop(bed["crop"])
	var amount := int(record.get("yield", 1))
	Pantry.add(record["id"], amount)
	beds()[index] = {}
	GameEvents.announce("Picked %d %s for the kitchen!" % [amount, String(record.get("name", "")).to_lower()])
	SaveGame.save_game()
	_refresh()


# Rebuilds what a bed shows when its crop, growth or watering changed.
func _refresh() -> void:
	var all := beds()
	for i in _beds.size():
		var bed: Dictionary = all[i]
		var key := "empty" if bed.is_empty() else "%s/%d/%s" % [bed["crop"], int(bed.get("grown", 0)), watered_today(bed)]
		if key == _shown[i]:
			continue
		_shown[i] = key
		_show(_beds[i], bed)


func _show(node: Node3D, bed: Dictionary) -> void:
	var old := node.get_node_or_null("Growing")
	if old != null:
		node.remove_child(old)
		old.queue_free()
	var soil := node.get_node_or_null("Soil") as MeshInstance3D
	if soil != null:
		(soil.material_override as StandardMaterial3D).albedo_color = SOIL_WET if not bed.is_empty() and watered_today(bed) else SOIL_DRY
	if bed.is_empty():
		return
	var record := crop(bed["crop"])
	var growing := Node3D.new()
	growing.name = "Growing"
	node.add_child(growing)
	var days := maxi(int(record.get("days", 1)), 1)
	var grown := float(mini(int(bed.get("grown", 0)), days)) / days
	var ripe := is_ripe(bed)
	var leaf := _material(Color(String(record.get("leaf", "#5aa03e"))))
	var fruit := _material(Color(String(record.get("color", "#e0402d"))))
	for row in 2:
		for column in 3:
			var at := Vector3((column - 1) * 0.3, FRAME_HEIGHT, (row - 0.5) * 0.36)
			var size := lerpf(0.05, 0.15, grown) if not ripe else 0.16
			var plant := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = size
			sphere.height = size * (1.1 if grown < 0.01 else 1.5)
			plant.mesh = sphere
			plant.material_override = leaf
			plant.position = at + Vector3(0.0, size * 0.55, 0.0)
			growing.add_child(plant)
			if ripe:
				for k in 3:  # Ripe: the crop shows among the leaves.
					var bit := MeshInstance3D.new()
					var dot := SphereMesh.new()
					dot.radius = 0.045
					dot.height = 0.08
					bit.mesh = dot
					bit.material_override = fruit
					var angle := k * TAU / 3.0 + row + column
					bit.position = plant.position + Vector3(cos(angle) * size * 0.8, size * 0.15, sin(angle) * size * 0.8)
					growing.add_child(bit)
	if ripe:  # A little sparkle so a ripe bed is easy to spot.
		var sparkle := CPUParticles3D.new()
		sparkle.amount = 6
		sparkle.lifetime = 1.6
		sparkle.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		sparkle.emission_box_extents = Vector3(0.45, 0.1, 0.45)
		sparkle.direction = Vector3.UP
		sparkle.spread = 15.0
		sparkle.initial_velocity_min = 0.15
		sparkle.initial_velocity_max = 0.3
		sparkle.gravity = Vector3.ZERO
		sparkle.scale_amount_min = 0.5
		sparkle.scale_amount_max = 1.0
		var mesh := SphereMesh.new()
		mesh.radius = 0.025
		mesh.height = 0.05
		var shine := StandardMaterial3D.new()
		shine.albedo_color = Color(1.0, 0.95, 0.6)
		shine.emission_enabled = true
		shine.emission = Color(1.0, 0.9, 0.5)
		shine.emission_energy_multiplier = 2.0
		mesh.material = shine
		sparkle.mesh = mesh
		sparkle.position = Vector3(0.0, FRAME_HEIGHT + 0.25, 0.0)
		growing.add_child(sparkle)


func _build_frame(bed: Node3D, size: Vector2) -> void:
	var body := StaticBody3D.new()  # Low enough to see over, solid enough not to walk through.
	bed.add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, FRAME_HEIGHT, size.y)
	shape.shape = box
	shape.position = Vector3(0.0, FRAME_HEIGHT * 0.5, 0.0)
	body.add_child(shape)
	var wood := _material(FRAME_WOOD)
	var board := 0.08
	for side in [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)]:
		var plank := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(size.x, FRAME_HEIGHT, board) if side.x == 0 else Vector3(board, FRAME_HEIGHT, size.y)
		plank.mesh = mesh
		plank.material_override = wood
		plank.position = Vector3(side.x * (size.x - board) * 0.5, FRAME_HEIGHT * 0.5, side.z * (size.y - board) * 0.5)
		bed.add_child(plank)
	var soil := MeshInstance3D.new()
	soil.name = "Soil"
	var soil_mesh := BoxMesh.new()
	soil_mesh.size = Vector3(size.x - board * 2.0, 0.05, size.y - board * 2.0)
	soil.mesh = soil_mesh
	soil.material_override = _material(SOIL_DRY)
	soil.position = Vector3(0.0, FRAME_HEIGHT - 0.03, 0.0)
	bed.add_child(soil)


# Water drops falling on the bed.
func _splash(bed: Node3D) -> void:
	var drops := CPUParticles3D.new()
	drops.one_shot = true
	drops.amount = 40
	drops.lifetime = 0.8
	drops.explosiveness = 0.3
	drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	drops.emission_box_extents = Vector3(0.4, 0.05, 0.4)
	drops.direction = Vector3.DOWN
	drops.initial_velocity_min = 0.5
	drops.initial_velocity_max = 1.2
	drops.gravity = Vector3(0, -6.0, 0)
	var mesh := SphereMesh.new()
	mesh.radius = 0.018
	mesh.height = 0.04
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.55, 0.78, 1.0, 0.85)
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = water
	drops.mesh = mesh
	drops.position = Vector3(0.0, 1.0, 0.0)
	bed.add_child(drops)
	drops.emitting = true
	get_tree().create_timer(1.6).timeout.connect(drops.queue_free)


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

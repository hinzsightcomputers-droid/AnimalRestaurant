# BackGarden: the bit of outdoors behind the restaurant, out the back door:
# stepping stones from the door toward the pond trail, a few trees (birches
# and pines to the west, oaks to the east), the meadow places to forage
# (ForageSpot), and a lantern that comes on from evening to early morning (the
# real hour). Past the back fence, down their trails, are the pond and the
# woods (OutdoorAreas, built here too), where the fishing and the rest of the
# foraging are. Built in code; the lighting overall follows the real hour
# after hours (DayManager).
class_name BackGarden
extends Node3D

const BACK_DOOR_OUTSIDE := Vector3(-3.3, 0.0, -5.9)
const STONES_TO := Vector3(-10.0, 0.0, -18.6)  # Where the stepping stones lead: the pond trail.
const LANTERN_SPOT := Vector3(-5.1, 0.0, -7.7)
# With stage 3's back deck (data/seating.json "back_deck") the stones start at
# its side steps instead (STONES_FROM_DECK, as far along its left end as
# BackDeck puts them), the lantern stands by them, and what grew where the
# deck and its pond are now moves aside (DECK_MOVES: from -> to).
const STONES_FROM_DECK := Vector3(-10.55, 0.0, -7.3)
const LANTERN_BY_DECK := Vector3(-11.1, 0.0, -6.2)
const DECK_MOVES := {
	Vector3(-10.9, 0.0, -10.6): Vector3(-12.1, 0.0, -10.2),
	Vector3(-9.6, 0.0, -13.4): Vector3(-8.7, 0.0, -17.0),
	Vector3(-4.1, 0.0, -13.9): Vector3(-2.0, 0.0, -18.4),
	Vector3(-3.6, 0.0, -15.8): Vector3(-3.0, 0.0, -18.0),
}
const LANTERN_HOURS := ["evening", "late_night", "early_morning"]
const PLANTS := [
	["wood_tree_birch", Vector3(-11.8, 0.0, -13.0), 4.2],
	["wood_tree_fruit", Vector3(-3.6, 0.0, -15.8), 3.8],
	["wood_tree_oak", Vector3(-12.5, 0.0, -17.5), 4.5],
	["wood_bush_round", Vector3(-10.9, 0.0, -10.6), 0.9],
	["wood_bush_berry", Vector3(-4.1, 0.0, -13.9), 0.8],
	["wood_bush_flower", Vector3(-1.2, 0.0, -7.6), 0.7],
	["wood_rock_big", Vector3(-9.6, 0.0, -13.4), 0.5],
	["wood_tree_fruit", Vector3(6.8, 0.0, -17.4), 4.4],   # The oaks, off to the east.
	["wood_tree_pine", Vector3(13.2, 0.0, -13.6), 4.0],
	["wood_bush_berry", Vector3(5.2, 0.0, -12.6), 0.8],
	["wood_fern", Vector3(2.6, 0.0, -16.4), 0.7],
]

var _lantern_light: OmniLight3D
var _lantern_glass: StandardMaterial3D
var _lantern_check := 0.0
var _rng := RandomNumberGenerator.new()  # Seeded: the same stones every time.


# Whether stage 3's back deck is out the back door at this stage.
static func has_deck() -> bool:
	return SeatingLayout.for_stage(GameState.stage).has("back_deck")


func _lantern_spot() -> Vector3:
	return LANTERN_BY_DECK if has_deck() else LANTERN_SPOT


func _ready() -> void:
	_rng.seed = 7
	_build_path()
	_build_lantern()
	_build_forage_spots()
	if KitchenGarden.is_built():  # Stage 3's raised beds.
		var garden := KitchenGarden.new()
		garden.view_manager = get_parent().get_node_or_null("Views") as ViewManager
		add_child(garden)
	for plant in PLANTS:
		var at: Vector3 = DECK_MOVES.get(plant[1], plant[1]) if has_deck() else plant[1]
		if RestaurantGrounds.outdoors(at):  # (A stage's bigger kitchen may stand there now.)
			WoodPiece.make(plant[0], self, at, plant[2])
	var areas := OutdoorAreas.new()
	areas.name = "OutdoorAreas"
	add_child(areas)


func _process(delta: float) -> void:
	_lantern_check -= delta
	if _lantern_check <= 0.0:
		_lantern_check = 10.0
		var lit := Fishing.hour_block() in LANTERN_HOURS
		_lantern_light.visible = lit
		_lantern_glass.emission_energy_multiplier = 2.5 if lit else 0.0


func _build_path() -> void:
	var to := STONES_TO
	var from := STONES_FROM_DECK if has_deck() else BACK_DOOR_OUTSIDE
	var stones := 14
	for i in stones:
		var t := (i + 0.5) / stones
		var stone := _cylinder(_rng.randf_range(0.26, 0.34), 0.04, Color(0.62, 0.6, 0.56))
		stone.position = from.lerp(to, t) + Vector3(_rng.randf_range(-0.12, 0.12), -0.01, _rng.randf_range(-0.08, 0.08))


# Where things to forage might turn up (data/forage.json; see ForageSpot).
func _build_forage_spots() -> void:
	var spots := Forage.spots()
	for i in spots.size():
		if spots[i].get("area", "garden") != "garden":
			continue  # E.g. the beach's (see Beach).
		var at: Array = spots[i].get("at", [0.0, 0.0])
		if not RestaurantGrounds.outdoors(Vector3(float(at[0]), 0.0, float(at[1]))):
			continue  # Inside a stage's bigger kitchen now.
		var spot := ForageSpot.new()
		spot.name = "ForageSpot%d" % i
		spot.spot_index = i
		spot.position = Vector3(float(at[0]), 0.0, float(at[1]))
		add_child(spot)


func _build_lantern() -> void:
	var post := _cylinder(0.05, 1.7, Color(0.2, 0.18, 0.16))
	post.position = _lantern_spot() + Vector3(0.0, 0.85, 0.0)
	var glass := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.22, 0.28, 0.22)
	_lantern_glass = _material(Color(1.0, 0.85, 0.55))
	_lantern_glass.emission_enabled = true
	_lantern_glass.emission = Color(1.0, 0.75, 0.4)
	mesh.material = _lantern_glass
	glass.mesh = mesh
	glass.position = _lantern_spot() + Vector3(0.0, 1.82, 0.0)
	add_child(glass)
	_lantern_light = OmniLight3D.new()
	_lantern_light.light_color = Color(1.0, 0.8, 0.55)
	_lantern_light.light_energy = 1.8
	_lantern_light.omni_range = 7.0
	_lantern_light.position = _lantern_spot() + Vector3(0.0, 1.9, 0.0)
	add_child(_lantern_light)


func _cylinder(radius: float, height: float, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.material = _material(color)
	node.mesh = mesh
	add_child(node)
	return node


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material

# HolidayDecor: the restaurant dressed for the holiday whose season it is
# (EventCalendar.season_today; each holiday's "decor" in
# design/calendar/calendar.json): a Christmas tree with lights and presents and
# wreaths, jack-o'-lanterns, an Easter basket and eggs, New Year bunting.
# Built from simple shapes in the cottage's colors (CottageDressing), as
# PLACEHOLDERS until there are models. Nothing here is solid: it's dressing.
# "front_wall": true puts a piece on the full-height front wall's render layer,
# so it's only seen from outside (inside views show a low wall instead).
# Pieces standing against the dining room's left wall (x < StageLayout.
# AGAINST_LEFT_WALL) move out with it when a stage knocks it through.
# RestaurantGrounds builds it once when the restaurant loads; a new day
# reloads the scene, so it's always the restaurant day's.
class_name HolidayDecor
extends Node3D

const LIGHT_COLORS := [Color("FF5A4E"), Color("FFD27A"), Color("6FD0FF"), Color("8BE07A"), Color("FF9BD0")]
const PINE := Color("3F7A45")
const PINE_DARK := Color("2F6038")
const GOLD := Color("E8C04A")
const PUMPKIN := Color("E8792E")
const STEM := Color("5E7A3A")
const GLOW := Color("FFB347")
const EGG_COLORS := [Color("F7C6D9"), Color("C9E4F5"), Color("F9E79F"), Color("C8E6C0"), Color("E2CCF2")]
const PRESENT_COLORS := [Color("D9473F"), Color("4A8F5A"), Color("E8C04A"), Color("6F8FD0")]

var holiday := {}  # The season it's dressed for (EventCalendar.season_on), {} for none.


# Dresses `parent` for today's season; returns the decor node (or null if none).
static func build(parent: Node3D) -> HolidayDecor:
	var season := EventCalendar.season_today()
	if season.get("decor", []).is_empty():
		return null
	var decor := HolidayDecor.new()
	decor.name = "HolidayDecor"
	decor.holiday = season
	parent.add_child(decor)
	for record in season["decor"]:
		decor.add_piece(record)
	return decor


func add_piece(record: Dictionary) -> Node3D:
	var at := _spot(record.get("at", [0.0, 0.0, 0.0]))
	var size := float(record.get("size", 1.0))
	var piece: Node3D
	match String(record.get("piece", "")):
		"tree":
			piece = _tree(at, size)
		"presents":
			piece = _presents(at)
		"wreath":
			piece = _wreath(at, size)
		"pumpkin":
			piece = _pumpkin(at, size, bool(record.get("lit", false)))
		"egg_basket":
			piece = _egg_basket(at)
			piece.scale = Vector3.ONE * size
		"eggs":
			piece = _eggs(at)
			piece.scale = Vector3.ONE * size
		"heart":
			piece = _heart(at, size, Color(String(record.get("color", "#E0475E"))))
		"balloons":
			piece = _balloons(at, record.get("colors", ["#E0475E", "#E8C04A", "#6FA8DC"]))
			piece.scale = Vector3.ONE * size
		"hay_bale":
			piece = _hay_bale(at)
			piece.scale = Vector3.ONE * size
		"corn_sheaf":
			piece = _corn_sheaf(at)
			piece.scale = Vector3.ONE * size
		"apple_basket":
			piece = _apple_basket(at)
			piece.scale = Vector3.ONE * size
		"bunting":
			piece = _bunting(at, _spot(record.get("to", record.get("at", [0.0, 0.0, 0.0]))), record.get("colors", ["#D9473F", "#E8C04A"]))
		_:
			push_warning("HolidayDecor: no piece called '%s'" % record.get("piece", ""))
			return null
	piece.rotation.y = deg_to_rad(float(record.get("turn", 0.0)))
	if bool(record.get("front_wall", false)):  # On the outside of the full-height front wall: only seen from views outside, like the wall.
		for mesh in piece.find_children("*", "VisualInstance3D", true, false):
			(mesh as VisualInstance3D).layers = 1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1)
	return piece


# [x, y, z] in the room, moved out with the left wall if it stands against it.
func _spot(at: Array) -> Vector3:
	var spot := Vector3(float(at[0]), float(at[1]), float(at[2])) if at.size() >= 3 else Vector3(float(at[0]), 0.0, float(at[1]))
	# The corner pieces (the Christmas tree and its presents, pumpkins, eggs) all
	# go together to the stage's "holiday_corner" when it has one (stage 3's side
	# door needs the front-left corner). Judged from where the calendar puts them,
	# so a piece just right of the left-wall line (the presents) goes too.
	var corner: Array = SeatingLayout.for_stage(GameState.stage).get("holiday_corner", [])
	var old_corner := Vector2(-6.5, 3.2)  # Where the corner pieces stand (design/calendar/calendar.json).
	if corner.size() == 2 and spot.y < 0.5 and Vector2(spot.x, spot.z).distance_to(old_corner) < 1.6:
		return Vector3(float(corner[0]) + spot.x - old_corner.x, spot.y, float(corner[1]) + spot.z - old_corner.y)
	# On the back wall, which stays (like the wreath over the fireplace), only the old corner moves.
	var on_back_wall := spot.z < StageLayout.DINING_BACK + 0.6
	if spot.x < (StageLayout.DINING_LEFT + 0.5 if on_back_wall else StageLayout.AGAINST_LEFT_WALL):
		spot.x -= Stages.grown_left()
	return spot


# A little fir in a pot: three tiers, a gold star, and lights that twinkle.
func _tree(at: Vector3, size: float) -> Node3D:
	var holder := CottageDressing._holder(self, "Tree", at)
	CottageDressing._cyl(holder, Vector3(0, 0.15, 0), 0.24, 0.19, 0.3, CottageDressing.BARREL)
	CottageDressing._cyl(holder, Vector3(0, 0.38, 0), 0.06, 0.06, 0.2, CottageDressing.DARK_WOOD)
	var tiers := [[0.62, 0.55, 0.62], [0.95, 0.45, 0.55], [1.25, 0.33, 0.45]]  # [middle height, radius, tall].
	for i in tiers.size():
		CottageDressing._cyl(holder, Vector3(0, tiers[i][0], 0), 0.02, tiers[i][1], tiers[i][2], PINE if i % 2 == 0 else PINE_DARK)
	var star := CottageDressing._ball(holder, Vector3(0, 1.55, 0), 0.075, GOLD)
	star.material_override = CottageDressing._paint(GOLD, true)
	MeshMerge.merge(holder, false)
	var lights := Node3D.new()
	lights.name = "Lights"
	holder.add_child(lights)
	for i in 22:  # A spiral round the tiers.
		var t := float(i) / 22.0
		var height := 0.45 + t * 0.95
		var radius := lerpf(0.5, 0.12, t)
		var angle := t * TAU * 3.2
		var bulb := CottageDressing._ball(lights, Vector3(cos(angle) * radius, height, sin(angle) * radius), 0.028, LIGHT_COLORS[i % LIGHT_COLORS.size()])
		bulb.material_override = CottageDressing._paint(LIGHT_COLORS[i % LIGHT_COLORS.size()], true)
	var glow := OmniLight3D.new()
	glow.light_color = Color("FFD9A0")
	glow.light_energy = 0.6
	glow.omni_range = 2.2
	glow.position = Vector3(0, 1.0, 0)
	holder.add_child(glow)
	holder.scale = Vector3.ONE * size
	var twinkle := holder.create_tween().set_loops()
	twinkle.tween_property(lights, "visible", false, 0.0).set_delay(1.4)
	twinkle.tween_property(lights, "visible", true, 0.0).set_delay(0.25)
	return holder


# Three wrapped boxes with ribbons.
func _presents(at: Vector3) -> Node3D:
	var holder := CottageDressing._holder(self, "Presents", at)
	var boxes := [[Vector3(0, 0.12, 0), Vector3(0.3, 0.24, 0.26)], [Vector3(0.3, 0.09, 0.12), Vector3(0.22, 0.18, 0.22)], [Vector3(-0.05, 0.31, 0.02), Vector3(0.18, 0.14, 0.16)]]
	for i in boxes.size():
		var spot: Vector3 = boxes[i][0]
		var box: Vector3 = boxes[i][1]
		CottageDressing._box(holder, spot, box, PRESENT_COLORS[i % PRESENT_COLORS.size()])
		var ribbon := CottageDressing.CREAM if i != 2 else CottageDressing.RED
		CottageDressing._box(holder, spot, Vector3(box.x + 0.01, box.y + 0.01, 0.04), ribbon)
		CottageDressing._box(holder, spot, Vector3(0.04, box.y + 0.01, box.z + 0.01), ribbon)
	MeshMerge.merge(holder, false)
	return holder


# A ring of greenery with a red bow, facing +z (turn it to face elsewhere).
func _wreath(at: Vector3, size: float) -> Node3D:
	var holder := CottageDressing._holder(self, "Wreath", at)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.13
	ring.outer_radius = 0.24
	ring.rings = 18
	ring.ring_segments = 8
	var green := CottageDressing._mesh(holder, ring, Vector3.ZERO, PINE)
	green.rotation.x = PI / 2.0
	for i in 8:  # Berries.
		var angle := TAU * i / 8.0 + 0.3
		CottageDressing._ball(holder, Vector3(cos(angle) * 0.185, sin(angle) * 0.185, 0.05), 0.025, CottageDressing.RED)
	CottageDressing._box(holder, Vector3(-0.055, -0.19, 0.06), Vector3(0.1, 0.07, 0.03), CottageDressing.RED)
	CottageDressing._box(holder, Vector3(0.055, -0.19, 0.06), Vector3(0.1, 0.07, 0.03), CottageDressing.RED)
	MeshMerge.merge(holder, false)
	holder.scale = Vector3.ONE * size
	return holder


# A pumpkin `size` meters across; lit, it's a jack-o'-lantern glowing inside.
func _pumpkin(at: Vector3, size: float, lit: bool) -> Node3D:
	var holder := CottageDressing._holder(self, "Pumpkin", at)
	var radius := size / 2.0
	for i in 5:  # Ribs: squashed balls round the middle.
		var angle := TAU * i / 5.0
		CottageDressing._ball(holder, Vector3(cos(angle) * radius * 0.28, radius * 0.8, sin(angle) * radius * 0.28), radius * 0.78, PUMPKIN, 0.85)
	CottageDressing._cyl(holder, Vector3(0, radius * 1.55, 0), radius * 0.08, radius * 0.12, radius * 0.4, STEM)
	if lit:
		var face := CottageDressing._paint(GLOW, true)
		for side in [-1.0, 1.0]:  # Two eyes and a grin, on the side toward the room's camera (+x) and the front (+z).
			CottageDressing._box(holder, Vector3(side * radius * 0.32, radius * 0.95, radius * 0.97), Vector3(radius * 0.22, radius * 0.22, 0.01), GLOW).material_override = face
		CottageDressing._box(holder, Vector3(0, radius * 0.55, radius * 0.97), Vector3(radius * 0.7, radius * 0.14, 0.01), GLOW).material_override = face
	MeshMerge.merge(holder, false)
	if lit:
		var glow := OmniLight3D.new()
		glow.light_color = GLOW
		glow.light_energy = 0.5
		glow.omni_range = maxf(1.0, size * 4.0)
		glow.position = Vector3(0, radius, radius * 1.4)
		holder.add_child(glow)
	return holder


# A woven basket of painted eggs.
func _egg_basket(at: Vector3) -> Node3D:
	var holder := CottageDressing._holder(self, "EggBasket", at)
	CottageDressing._cyl(holder, Vector3(0, 0.06, 0), 0.15, 0.11, 0.12, CottageDressing.BARREL)
	var handle := TorusMesh.new()
	handle.inner_radius = 0.12
	handle.outer_radius = 0.14
	handle.rings = 16
	handle.ring_segments = 6
	CottageDressing._mesh(holder, handle, Vector3(0, 0.12, 0), CottageDressing.WOOD)
	for i in 5:
		var angle := TAU * i / 5.0
		CottageDressing._ball(holder, Vector3(cos(angle) * 0.07, 0.14, sin(angle) * 0.07), 0.045, EGG_COLORS[i], 1.3)
	MeshMerge.merge(holder, false)
	return holder


# A few painted eggs on the floor, half hidden.
func _eggs(at: Vector3) -> Node3D:
	var holder := CottageDressing._holder(self, "Eggs", at)
	var spots := [Vector3(0, 0, 0), Vector3(0.22, 0, 0.1), Vector3(-0.15, 0, 0.18), Vector3(0.08, 0, -0.2)]
	for i in spots.size():
		var egg := CottageDressing._ball(holder, spots[i] + Vector3(0, 0.055, 0), 0.045, EGG_COLORS[(i * 2) % EGG_COLORS.size()], 1.3)
		egg.rotation.z = 0.3 * (1 if i % 2 == 0 else -1)
	MeshMerge.merge(holder, false)
	return holder


# Little flags on a string sagging from `from` to `to`.
func _bunting(from: Vector3, to: Vector3, colors: Array) -> Node3D:
	var holder := CottageDressing._holder(self, "Bunting", from)
	var length := from.distance_to(to)
	var count := maxi(2, int(length / 0.32))
	var sag := minf(0.5, length * 0.06)
	var previous := Vector3.ZERO
	for i in count + 1:
		var t := float(i) / count
		var spot := (to - from) * t + Vector3(0, -sag * 4.0 * t * (1.0 - t), 0)
		if i > 0:
			var string := CottageDressing._cyl(holder, (previous + spot) / 2.0, 0.006, 0.006, previous.distance_to(spot), CottageDressing.CREAM)
			string.quaternion = Quaternion(Vector3.UP, (spot - previous).normalized())  # The tube along the string.
		if i < count:
			var flag := PrismMesh.new()
			flag.size = Vector3(0.16, 0.2, 0.01)
			var mesh := CottageDressing._mesh(holder, flag, spot + Vector3(0, -0.11, 0), Color(String(colors[i % colors.size()])))
			mesh.rotation.z = PI  # Point down.
			mesh.rotation.y = atan2(to.x - from.x, to.z - from.z) + PI / 2.0
		previous = spot
	MeshMerge.merge(holder, false)
	return holder


# A heart `size` meters across, facing +z (turn it to face the room): two
# round tops and a point. Standing up, so it hangs on a wall or sits on a table.
func _heart(at: Vector3, size: float, color: Color) -> Node3D:
	var holder := CottageDressing._holder(self, "Heart", at)
	var r := size * 0.27
	for side in [-1.0, 1.0]:
		var lobe := CottageDressing._ball(holder, Vector3(side * r * 0.85, size * 0.05, 0.0), r, color)
		lobe.scale.z = 0.35
	var point := CottageDressing._box(holder, Vector3(0.0, -size * 0.16, 0.0), Vector3(r * 1.9, r * 1.9, r * 0.7), color)
	point.rotation.z = PI / 4.0
	MeshMerge.merge(holder, false)
	return holder


# Three balloons on strings, tied to a little weight on the floor or a table.
func _balloons(at: Vector3, colors: Array) -> Node3D:
	var holder := CottageDressing._holder(self, "Balloons", at)
	CottageDressing._cyl(holder, Vector3(0, 0.03, 0), 0.04, 0.05, 0.06, CottageDressing.GOLD)
	var tops := [Vector3(-0.14, 1.05, 0.02), Vector3(0.12, 1.15, -0.04), Vector3(0.0, 1.3, 0.08)]
	for i in tops.size():
		var top: Vector3 = tops[i]
		var string := CottageDressing._cyl(holder, (top + Vector3(0, 0.06, 0)) / 2.0, 0.004, 0.004, top.length(), CottageDressing.CREAM)
		string.quaternion = Quaternion(Vector3.UP, top.normalized())
		CottageDressing._ball(holder, top + Vector3(0, 0.12, 0), 0.13, Color(String(colors[i % colors.size()])), 1.2)
	MeshMerge.merge(holder, false)
	return holder


# A bale of straw tied with two bands of twine.
func _hay_bale(at: Vector3) -> Node3D:
	var holder := CottageDressing._holder(self, "HayBale", at)
	CottageDressing._box(holder, Vector3(0, 0.2, 0), Vector3(0.75, 0.4, 0.45), Color("D9B65A"))
	for x in [-0.2, 0.2]:
		CottageDressing._box(holder, Vector3(x, 0.2, 0), Vector3(0.03, 0.41, 0.46), Color("8A6A3A"))
	MeshMerge.merge(holder, false)
	return holder


# A sheaf of corn stalks tied round the middle, a few gold cobs at the top.
func _corn_sheaf(at: Vector3) -> Node3D:
	var holder := CottageDressing._holder(self, "CornSheaf", at)
	for i in 9:
		var angle := TAU * i / 9.0
		var lean := Vector3(cos(angle), 0, sin(angle)) * 0.06
		var stalk := CottageDressing._cyl(holder, Vector3(0, 0.6, 0) + lean, 0.015, 0.02, 1.2, Color("C9A65A"))
		stalk.rotation = Vector3(lean.z * 1.5, 0, -lean.x * 1.5)
		if i % 3 == 0:
			CottageDressing._ball(holder, Vector3(0, 1.15, 0) + lean * 2.5, 0.04, CottageDressing.GOLD, 2.2)
	CottageDressing._cyl(holder, Vector3(0, 0.55, 0), 0.1, 0.1, 0.05, CottageDressing.RED)
	MeshMerge.merge(holder, false)
	return holder


# A basket of red and green apples.
func _apple_basket(at: Vector3) -> Node3D:
	var holder := CottageDressing._holder(self, "AppleBasket", at)
	CottageDressing._cyl(holder, Vector3(0, 0.06, 0), 0.15, 0.11, 0.12, CottageDressing.BARREL)
	for i in 6:
		var angle := TAU * i / 6.0
		CottageDressing._ball(holder, Vector3(cos(angle) * 0.075, 0.14, sin(angle) * 0.075), 0.045, Color("C8382E") if i % 3 else Color("8DBA4A"))
	CottageDressing._ball(holder, Vector3(0, 0.18, 0), 0.045, Color("C8382E"))
	MeshMerge.merge(holder, false)
	return holder

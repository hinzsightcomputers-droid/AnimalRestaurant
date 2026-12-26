# HolidayHat: on a holiday (design/calendar/calendar.json, its "hat"), customers
# come in dressed up: a party hat at New Year, a witch's hat at Halloween, a
# Santa hat at Christmas... hat_chance of them, picked the same way all day for
# the same person (their id and the date). A regular on their birthday always
# wears the birthday_hat. CustomerDisplay puts it on their head and keeps it
# there (riding the head bone, so it turns and sits with them). The hats are
# simple shapes for now: PLACEHOLDER LOOKS.
class_name HolidayHat
extends Node3D

const SIZE_FOR_HEIGHT := 0.14  # A hat's base radius, as a part of how tall they are...
const SIZE_MIN := 0.09         # ...within these (meters).
const SIZE_MAX := 0.2

static var _paints := {}

var kind := ""
var height := 0.0  # How tall it stands (for what floats above their head).


# The hat this customer wears today, or {} for none: { kind, color, accent }.
static func for_customer(customer: Customer) -> Dictionary:
	var today := GameClock.calendar_date()
	var data := EventCalendar.data()
	for event in EventCalendar.events_on(today):
		if event["kind"] == "regular_birthday" and event["id"] == customer.regular_id and not customer.regular_id.is_empty():
			return data.get("regular_birthday", {}).get("hat", {})
	for event in EventCalendar.events_on(today):
		if event["kind"] != "holiday":
			continue
		var holiday := _holiday(event["id"])
		var hat: Dictionary = holiday.get("hat", {})
		if hat.is_empty():
			continue
		var who := _who(customer)
		var roll := absi(hash(who + today)) % 1000 / 1000.0
		return hat if roll < float(holiday.get("hat_chance", data.get("hat_chance", 0.6))) else {}
	return {}


static func _holiday(id: String) -> Dictionary:
	for holiday in EventCalendar.data().get("holidays", []):
		if holiday["id"] == id:
			return holiday
	return {}


static func _who(customer: Customer) -> String:
	if not customer.regular_id.is_empty():
		return customer.regular_id
	if customer.is_townsfolk():
		return customer.townsfolk_id
	return str(customer.get_instance_id())  # A stranger: their own roll.


# A hat for someone `tall` meters tall, its bottom at this node's origin.
static func make(hat: Dictionary, tall: float) -> HolidayHat:
	var node := HolidayHat.new()
	node.name = "HolidayHat"
	node.kind = String(hat.get("kind", "party"))
	var r := clampf(tall * SIZE_FOR_HEIGHT, SIZE_MIN, SIZE_MAX)
	var color := Color(String(hat.get("color", "#e8574a")))
	var accent := Color(String(hat.get("accent", "#ffffff")))
	match node.kind:
		"party":  # A striped cone with a bobble.
			node._cone(r * 0.75, r * 1.7, color)
			node._ring(Vector3(0, r * 0.55, 0), r * 0.56, r * 0.07, accent)
			node._ball(Vector3(0, r * 1.75, 0), r * 0.22, accent)
			node.height = r * 1.95
		"witch":  # A wide brim and a tall, bent cone.
			node._cyl(Vector3(0, r * 0.03, 0), r * 1.45, r * 1.45, r * 0.06, color)
			node._cyl(Vector3(0, r * 0.15, 0), r * 0.78, r * 0.8, r * 0.2, accent)
			var tip := node._cone(r * 0.75, r * 1.9, color)
			tip.rotation_degrees.z = 8.0
			node.height = r * 2.0
		"santa":  # A red cone flopping over, a white band and bobble.
			var cone := node._cone(r * 0.82, r * 1.5, color)
			cone.rotation_degrees.z = -18.0
			node._ring(Vector3(0, r * 0.08, 0), r * 0.8, r * 0.16, accent)
			node._ball(Vector3(r * 0.5, r * 1.35, 0), r * 0.22, accent)
			node.height = r * 1.6
		"bunny_ears":  # Two tall ears on a band.
			for side in [-1.0, 1.0]:
				var ear := node._cyl(Vector3(side * r * 0.45, r * 0.75, 0), r * 0.2, r * 0.2, r * 1.5, color)
				ear.rotation_degrees.z = side * 14.0  # Leaning out.
				ear.scale.z = 0.6
				var inner := node._cyl(Vector3(side * r * 0.45, r * 0.8, r * 0.08), r * 0.11, r * 0.11, r * 1.1, accent)
				inner.rotation_degrees.z = side * 14.0
				inner.scale.z = 0.6
			node.height = r * 1.6
		"heart_band":  # Two hearts bobbing on springs.
			for side in [-1.0, 1.0]:
				node._cyl(Vector3(side * r * 0.4, r * 0.35, 0), r * 0.03, r * 0.03, r * 0.7, accent)
				node._ball(Vector3(side * r * 0.4 - r * 0.09, r * 0.78, 0), r * 0.16, color)
				node._ball(Vector3(side * r * 0.4 + r * 0.09, r * 0.78, 0), r * 0.16, color)
				var point := node._cone(r * 0.2, r * 0.25, color)
				point.position = Vector3(side * r * 0.4, r * 0.72, 0)
				point.rotation_degrees.z = 180.0
			node.height = r * 1.0
		"chef":  # A little chef's hat: a band and a puff.
			node._cyl(Vector3(0, r * 0.25, 0), r * 0.7, r * 0.7, r * 0.5, color)
			node._ball(Vector3(0, r * 0.75, 0), r * 0.85, color).scale = Vector3(1.0, 0.7, 1.0)
			node.height = r * 1.3
		"leaf_crown":  # A ring of leaves with berries.
			node._ring(Vector3(0, r * 0.1, 0), r * 0.75, r * 0.14, color)
			for i in 6:
				var angle := TAU * i / 6.0
				node._ball(Vector3(cos(angle) * r * 0.78, r * 0.2, sin(angle) * r * 0.78), r * 0.12, accent)
			node.height = r * 0.35
		_:  # A crown, for anything else.
			node._cyl(Vector3(0, r * 0.3, 0), r * 0.7, r * 0.7, r * 0.6, color)
			node.height = r * 0.6
	return node


func _cone(radius: float, tall: float, color: Color) -> MeshInstance3D:
	return _cyl(Vector3(0, tall / 2.0, 0), 0.0, radius, tall, color)


func _cyl(spot: Vector3, top: float, bottom: float, tall: float, color: Color) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.top_radius = top
	shape.bottom_radius = bottom
	shape.height = tall
	shape.radial_segments = 14
	shape.rings = 1
	return _mesh(shape, spot, color)


func _ball(spot: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 12
	shape.rings = 6
	return _mesh(shape, spot, color)


func _ring(spot: Vector3, radius: float, thick: float, color: Color) -> MeshInstance3D:
	var shape := TorusMesh.new()
	shape.inner_radius = radius - thick
	shape.outer_radius = radius + thick
	shape.rings = 16
	shape.ring_segments = 6
	return _mesh(shape, spot, color)


func _mesh(shape: PrimitiveMesh, spot: Vector3, color: Color) -> MeshInstance3D:
	var key := color.to_html()
	if not _paints.has(key):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = color
		paint.roughness = 0.8
		_paints[key] = paint
	shape.material = _paints[key]
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.position = spot
	add_child(mesh)
	return mesh

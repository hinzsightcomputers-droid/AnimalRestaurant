# HiredCook: stage 4's hired cook (see Staff), who cooks whole orders at a
# second station: a stove of their own while they're on shift (data/staff.json
# "hired_cook" "station", the second stove; players see it's theirs). When an
# order for that stove has been on the ticket wheel a while with nobody getting
# it, they take it on: its ingredients out of the freezer, chopped at the stove
# if it needs it (slower), cooked there (a clean plate from the rack for a
# dine-in), never quite as well as a chef at their best, and the plate set on
# the pass for a chef to serve. Orders the prep cook will chop are left to
# them. Walking, looks and coming and going are StaffHelper's; numbers, look,
# name and lines in data/staff.json.
class_name HiredCook
extends StaffHelper

enum Job { NONE, TO_FREEZER, TO_STOVE, PLATES, COOK, TO_PASS, TO_REST }

const FIND_SECONDS := 5.0
const REST_FROM_STOVE := Vector3(0.0, 0.0, 1.6)  # Where they wait, from their stove (in its own turn: +z is its front).

var carrying: RefCounted = null    # Ingredients on the way to the stove, or the CookedDish on the way to the pass.

var _order: Order = null
var _stove: CookingStation = null
var _freezers: Array = []
var _passes: Array = []
var _found_left := 0.0
var _sizzle_left := 0.0
var _waiting_for := {}             # Order -> seconds it's been on the wheel with nobody getting it.
var _said_plates := false
var _crate := MeshInstance3D.new()
var _plate := MeshInstance3D.new()


func _init() -> void:
	staff_id = "hired_cook"


func _ready() -> void:
	super._ready()
	var box := BoxMesh.new()
	box.size = Vector3(0.36, 0.18, 0.26)
	_crate.mesh = box
	_crate.position = HOLD_AT
	_crate.visible = false
	add_child(_crate)
	var dish := CylinderMesh.new()
	dish.top_radius = 0.17
	dish.bottom_radius = 0.13
	dish.height = 0.04
	_plate.mesh = dish
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.97, 0.95, 0.9)
	_plate.material_override = white
	_plate.position = HOLD_AT
	_plate.visible = false
	add_child(_plate)
	_find_kitchen()


func _exit_tree() -> void:
	_finish_up()


# --- Going home ----------------------------------------------------------------

# An order they hadn't finished waits for a chef again; their stove's free.
func _finish_up() -> void:
	if _order != null and is_inside_tree():
		var orders := _orders()
		if orders != null and _order in orders.orders and _order.state in [Order.State.GATHERED, Order.State.COOKING]:
			orders.set_state(_order, Order.State.WAITING)
		elif carrying is CookedDish and _free_pass() != null:  # Cooked: it goes on the pass anyway.
			_put_on_pass()
	_drop_job()


# --- Every frame -------------------------------------------------------------

func _every_frame(delta: float) -> void:
	_found_left -= delta
	if _found_left <= 0.0:
		_found_left = FIND_SECONDS
		_find_kitchen()
	var orders := _orders()
	if orders == null:
		return
	var waiting := orders.orders.filter(func(o): return o.state == Order.State.WAITING and o.on_wheel)
	for order in _waiting_for.keys():
		if not order in waiting:
			_waiting_for.erase(order)
	for order in waiting:
		_waiting_for[order] = float(_waiting_for.get(order, 0.0)) + delta


func _while_walking() -> void:
	if job in [Job.TO_FREEZER, Job.TO_STOVE] and _order != null and not _still_wanted():  # (On the way to the pass the plate's theirs whatever.)
		_give_up()
		_path.clear()


func _at_work(delta: float) -> void:
	match job:
		Job.TO_FREEZER:
			_take_out()
		Job.TO_STOVE:
			_at_stove()
		Job.PLATES:
			_work(delta, _at_stove)
		Job.COOK:
			if not _still_wanted():
				_give_up()
				return
			_sizzle_left -= delta
			if _sizzle_left <= 0.0:
				_sizzle_left = randf_range(1.2, 2.0)
				_one_shot("sizzle", -12.0, randf_range(0.9, 1.1))
			_work(delta, _cooked)
		Job.TO_PASS:
			if _free_pass() == null:
				return  # Full: they wait with it till there's room.
			_put_on_pass()
			job = Job.NONE
		_:
			job = Job.NONE


# --- Deciding what to do -------------------------------------------------------

func _think() -> void:
	if _stove == null:
		return
	var order := _next_order()
	var freezer := _nearest(_freezers.filter(func(f): return is_instance_valid(f) and f.is_inside_tree()))
	if order != null and freezer != null and _stove_free():
		_order = order
		_stove.hired_cook = self  # Theirs from now: nobody else starts on it.
		_orders().set_state(order, Order.State.GATHERED)
		_walk(_route_to(_in_front_of(freezer)), Job.TO_FREEZER)
		_face = freezer.global_position
		return
	var rest := _rest_spot()
	if Vector2(rest.x - global_position.x, rest.z - global_position.z).length() > 0.6:
		_walk(_route_to(rest), Job.TO_REST)
		_face = _stove.global_position


# The oldest order on the wheel their stove makes that's waited long enough for
# a chef to have had a go, or null. Not a new chef's lesson order, and not one
# the prep cook is about to chop.
func _next_order() -> Order:
	var orders := _orders()
	if orders == null:
		return null
	var react := _speed("react_seconds", 8.0)
	var prep_on := not get_tree().get_nodes_in_group(Staff.GROUP).filter(func(h): return h is PrepCook and not h.heading_home).is_empty()
	for order in orders.orders:
		if order.state != Order.State.WAITING or not order.on_wheel or float(_waiting_for.get(order, 0.0)) < react or order.caller.get("kind", "") == BirthdayCakes.KIND:
			continue
		if not _stove.makes(order.dish) or (guide != null and guide.is_lesson_order(order)):
			continue
		if prep_on and Ingredients.new(order).needs_chopping():
			continue
		return order
	return null


func _stove_free() -> bool:
	return is_instance_valid(_stove) and (_stove.hired_cook == null or _stove.hired_cook == self) and _stove.minigame == null and _stove.session == null


func _still_wanted() -> bool:
	var orders := _orders()
	return _order != null and orders != null and _order in orders.orders and _order.state in [Order.State.GATHERED, Order.State.COOKING] \
		and is_instance_valid(_stove) and _stove.hired_cook == self


func _take_out() -> void:
	if not _still_wanted():
		_give_up()
		return
	carrying = Ingredients.new(_order)
	_show_held()
	_one_shot("plop", -10.0, 1.1)
	_walk(_route_to(_in_front_of(_stove)), Job.TO_STOVE)
	_face = _stove.global_position


# At the stove: a clean plate for a dine-in (they wait for one), then cooking.
func _at_stove() -> void:
	if not _still_wanted():
		_give_up()
		return
	if _stove._needs_plate(_order) and not _stove._sink().take_plate():
		if not _said_plates:
			_said_plates = true
			GameEvents.announce(Staff.line(staff_id, "no_plates"))
		job = Job.PLATES
		_work_left = 1.0
		return
	_said_plates = false
	var ingredients := carrying as Ingredients
	job = Job.COOK
	_work_time = 0.0
	_sizzle_left = 0.0
	_work_left = _speed("cook_seconds", 14.0)
	if ingredients != null and ingredients.needs_chopping():
		_work_left += _speed("chop_seconds", 9.0) * clampf(ingredients.chops_needed() / 6.0, 0.7, 1.5)
	_orders().set_state(_order, Order.State.COOKING)
	carrying = null
	_show_held()


func _cooked() -> void:
	if not _still_wanted():
		_give_up()
		return
	var quality := clampf(float(settings.get("cook_quality", 0.75)) + randf_range(-0.05, 0.05), 0.0, 0.89)
	_orders().set_state(_order, Order.State.READY)
	carrying = CookedDish.new(_order, quality)
	_one_shot("ding", -14.0, 1.2)
	Staff.note(staff_id, "cooked")
	var said := Staff.line(staff_id, "cooked")
	if not said.is_empty():
		GameEvents.announce(said.format({ "dish": _order.dish.get("name", "it"), "for": _order.for_name() }))
	_stove.hired_cook = null
	_show_held()
	var counter := _nearest(_passes)
	if counter == null:
		_drop_job()
		return
	_walk(_route_to(_in_front_of(counter)), Job.TO_PASS)
	_face = counter.global_position


func _put_on_pass() -> void:
	var counter := _free_pass()
	if counter == null or not carrying is CookedDish:
		return
	counter._set_slot(counter._free_slot(), carrying)
	carrying = null
	_order = null
	_show_held()


func _free_pass() -> PassCounter:
	for counter in _passes:
		if is_instance_valid(counter) and counter._free_slot() != null:
			return counter
	return null


func _give_up() -> void:
	_drop_job()
	job = Job.NONE


func _drop_job() -> void:
	if is_instance_valid(_stove) and _stove.hired_cook == self:
		_stove.hired_cook = null
	if not carrying is CookedDish:
		_order = null
		carrying = null
	_show_held()


# --- What's about ---------------------------------------------------------------

func _orders() -> OrderBoard:
	return get_tree().get_first_node_in_group(OrderBoard.GROUP) as OrderBoard if is_inside_tree() else null


# Their stove (by name, or failing that the second stove there is), the freezers and the pass.
func _find_kitchen() -> void:
	if not is_inside_tree():
		return
	var root := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	var stoves := root.find_children("*", "CookingStation", true, false).filter(func(s): return s.station_id == "stove" and s.is_visible_in_tree())
	var wanted := String(settings.get("station", "CookingStation2"))
	var named := stoves.filter(func(s): return s.name == wanted)
	if not is_instance_valid(_stove):
		_stove = named[0] if not named.is_empty() else (stoves[1] if stoves.size() > 1 else (stoves[0] if not stoves.is_empty() else null))
	_freezers = root.find_children("*", "Freezer", true, false)
	_passes = root.find_children("*", "PassCounter", true, false)


func _nearest(nodes: Array) -> Node3D:
	if nodes.is_empty():
		return null
	nodes.sort_custom(func(a, b): return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	return nodes.front()


func _rest_spot() -> Vector3:
	var at := _stove.global_transform * REST_FROM_STOVE
	return Vector3(at.x, 0.0, at.z)


# --- How they look ---------------------------------------------------------------

func _working() -> bool:
	return job == Job.COOK and _path.is_empty()


func _animate(what: String, delta: float) -> void:
	super._animate(what, delta)
	_crate.position = HOLD_AT
	_plate.position = HOLD_AT


func _show_held() -> void:
	_crate.visible = carrying is Ingredients
	_plate.visible = carrying is CookedDish
	if carrying is Ingredients:
		var tint := StandardMaterial3D.new()
		tint.albedo_color = (carrying as Ingredients).color()
		_crate.material_override = tint

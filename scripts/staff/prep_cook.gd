# PrepCook: a hired helper (see Staff) who takes the chopping off a solo
# player's hands. When an order that needs chopping (soup vegetables, a fish to
# fillet...) has been on the ticket wheel a few seconds with nobody getting its
# ingredients, they take it on: the ingredients come out of the freezer (the
# order shows "Ingredients out", so the freezer hands chefs the next one), they
# chop them at a free board, slower than a chef and never perfectly, and leave
# them there for any chef with free hands to take to the stove ("Take Chopped
# Vegetables (Mabel)"). The board's theirs while they're at it (ChoppingBoard
# .helper) and the Guide points chefs at what they've left. Orders with nothing
# to chop are the chefs'. Cooking stays with the players. Walking, looks and
# coming and going are StaffHelper's; numbers, look and name in data/staff.json.
class_name PrepCook
extends StaffHelper

enum Job { NONE, TO_FREEZER, TO_BOARD, CHOP, TO_REST }

const REST_FROM_FREEZER := Vector3(1.0, 0.0, 1.0)  # Where they wait, from the freezer (in its own turn: +z is its front).
const CRATE_SIZE := Vector3(0.36, 0.18, 0.26)  # What they carry fits this (the plain crate's size).
const FIND_SECONDS := 5.0    # How often they look round the kitchen again for boards and freezers (more get bought).

var carrying: Ingredients = null   # Out of the freezer, on the way to the board or being chopped.

var _order: Order = null           # The one they've taken on.
var _board: ChoppingBoard = null   # Theirs, while heading for it or chopping at it.
var _waiting_for := {}             # Order -> seconds it's been on the wheel with nobody getting it.
var _boards: Array = []
var _freezers: Array = []
var _found_left := 0.0
var _chop_left := 0.0              # Till the next knife sound.
var _crate := MeshInstance3D.new()   # A tinted box, for ingredients with no model of their own.
var _look: ModelFit = null          # The ingredients' own model, as chefs carry them (HeldItemDisplay).
var _look_of: Ingredients = null    # What _look was made for, so it's only rebuilt when that changes.


func _init() -> void:
	staff_id = "prep_cook"


func _ready() -> void:
	super._ready()
	var box := BoxMesh.new()
	box.size = CRATE_SIZE
	_crate.mesh = box
	_crate.position = HOLD_AT
	_crate.visible = false
	add_child(_crate)


func _exit_tree() -> void:
	_finish_up()


# --- Going home ----------------------------------------------------------------

# What they took out and haven't finished goes back: the order waits for a chef
# again, and the board's free.
func _finish_up() -> void:
	if _order != null and carrying != null and is_inside_tree():
		var orders := _orders()
		if orders != null and _order in orders.orders and _order.state == Order.State.GATHERED:
			orders.set_state(_order, Order.State.WAITING)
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
	if _order != null and not _still_wanted():
		_give_up()
		_path.clear()


func _at_work(delta: float) -> void:
	match job:
		Job.TO_FREEZER:
			_take_out()
		Job.TO_BOARD:
			_start_chopping()
		Job.CHOP:
			if not _still_wanted():
				_give_up()
				return
			_chop_left -= delta
			if _chop_left <= 0.0:
				_chop_left = randf_range(0.35, 0.55)
				_one_shot("chop", -6.0, randf_range(0.9, 1.15))
			_work(delta, _chopped)
		_:
			job = Job.NONE


# --- Deciding what to do -------------------------------------------------------

func _think() -> void:
	var order := _next_order()
	var board := _nearest(_boards.filter(func(b): return is_instance_valid(b) and b.free_for_helper()))
	var freezer := _nearest(_freezers.filter(func(f): return is_instance_valid(f) and f.is_inside_tree()))
	if order != null and board != null and freezer != null:
		_order = order
		_board = board
		board.helper = self
		_orders().set_state(order, Order.State.GATHERED)  # Theirs: the freezer hands chefs the next one.
		_walk(_route_to(_in_front_of(freezer)), Job.TO_FREEZER)
		_face = freezer.global_position
		return
	if freezer != null:
		var rest := _rest_spot(freezer)
		if Vector2(rest.x - global_position.x, rest.z - global_position.z).length() > 0.6:
			_walk(_route_to(rest), Job.TO_REST)
			_face = freezer.global_position


# The oldest order on the wheel that needs chopping and has waited long enough
# for a chef to have had a chance at it, or null. Not a new chef's lesson order
# (Guide.is_lesson_order): that one's theirs to learn on.
func _next_order() -> Order:
	var orders := _orders()
	if orders == null:
		return null
	var react := _speed("react_seconds", 4.0)
	for order in orders.orders:
		if order.state == Order.State.WAITING and order.on_wheel and float(_waiting_for.get(order, 0.0)) >= react \
				and Ingredients.new(order).needs_chopping() and (guide == null or not guide.is_lesson_order(order)):
			return order
	return null


# Their order is still there and still theirs (a customer who gave up and left takes it away).
func _still_wanted() -> bool:
	var orders := _orders()
	return _order != null and orders != null and _order in orders.orders and _order.state == Order.State.GATHERED \
		and is_instance_valid(_board) and _board.helper == self


func _take_out() -> void:
	if not _still_wanted():
		_give_up()
		return
	carrying = Ingredients.new(_order)
	_show_crate()
	_one_shot("plop", -10.0, 1.1)
	_walk(_route_to(_in_front_of(_board)), Job.TO_BOARD)
	_face = _board.global_position


func _start_chopping() -> void:
	if not _still_wanted():
		_give_up()
		return
	job = Job.CHOP
	_work_time = 0.0
	_chop_left = 0.0
	_work_left = _speed("chop_seconds", 9.0) * clampf(carrying.chops_needed() / 6.0, 0.7, 1.5)
	_board.show_knife(false)
	_show_crate()  # Put down on the board to chop.


func _chopped() -> void:
	if not _still_wanted():
		_give_up()
		return
	carrying.chopped = true
	carrying.chop_quality = clampf(float(settings.get("chop_quality", 0.7)), 0.0, 1.0)
	_board.show_knife(true)
	_board.set_prepped(carrying)
	_one_shot("ding", -14.0, 1.3)
	Staff.note(staff_id, "prepped")
	var said := Staff.line(staff_id, "prepped")
	if not said.is_empty():
		GameEvents.announce(said.format({ "dish": carrying.order.dish.get("name", "it"), "for": carrying.order.for_name(), "what": carrying.display_name() }))
	_board.helper = null
	_board = null
	_order = null
	carrying = null
	job = Job.NONE
	_show_crate()


# Their order's gone (or a chef took the board): they put it all down and think again.
func _give_up() -> void:
	_drop_job()
	job = Job.NONE


func _drop_job() -> void:
	if is_instance_valid(_board) and _board.helper == self:
		_board.helper = null
		_board.show_knife(true)
	_board = null
	_order = null
	carrying = null
	_show_crate()


# --- What's about ---------------------------------------------------------------

func _orders() -> OrderBoard:
	return get_tree().get_first_node_in_group(OrderBoard.GROUP) as OrderBoard if is_inside_tree() else null


# The kitchen's boards and freezers, bought ones included (one not bought yet is out of the room).
func _find_kitchen() -> void:
	var root := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	_boards = root.find_children("*", "ChoppingBoard", true, false)
	_freezers = root.find_children("*", "Freezer", true, false)


func _nearest(nodes: Array) -> Node3D:
	if nodes.is_empty():
		return null
	nodes.sort_custom(func(a, b): return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	return nodes.front()


# Where they wait with nothing to do: a step out from the freezer.
func _rest_spot(freezer: Node3D) -> Vector3:
	var at := freezer.global_transform * REST_FROM_FREEZER
	return Vector3(at.x, 0.0, at.z)


# --- How they look ---------------------------------------------------------------

func _working() -> bool:
	return job == Job.CHOP and _path.is_empty()


func _animate(what: String, delta: float) -> void:
	super._animate(what, delta)
	_crate.position = HOLD_AT
	if _look != null:
		_look.position = _look_bottom()


# What they're carrying, in their hands: its own model (the one a chef carries,
# from data/ingredients.json), or the box tinted its colour if it has none.
func _show_crate() -> void:
	if carrying != _look_of:
		_swap_look()
	var held := carrying != null and job != Job.CHOP
	_crate.visible = held and _look == null
	if _look != null:
		_look.visible = held


func _swap_look() -> void:
	if _look != null:
		_look.queue_free()
		_look = null
	_look_of = carrying
	if carrying == null:
		return
	_look = ModelFit.place(carrying.model_path(), self, _look_bottom(), Vector3(CRATE_SIZE.x, 0.0, CRATE_SIZE.z))
	if _look == null:
		var tint := StandardMaterial3D.new()
		tint.albedo_color = carrying.color()
		_crate.material_override = tint


# ModelFit stands a model on its spot, so the model's spot is the crate's bottom.
func _look_bottom() -> Vector3:
	return HOLD_AT - Vector3(0.0, CRATE_SIZE.y * 0.5, 0.0)

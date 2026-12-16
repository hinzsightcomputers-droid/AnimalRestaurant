# Busser: a hired helper (see Staff) who keeps the dining room tidy, the same
# way a chef does but on their own and slower: once a table's been messy a few
# seconds, they take a dish bin from the Sink, clear the table into it (a dish
# at a time), wipe it, carry on to the next messy table while the bin has room,
# then wash the bin's dishes at the sink, racking the plates clean, and put the
# bin back. With nothing to do they wait by the sink. They walk the Guide's
# routes round the furniture and are never in anyone's way (no body to bump
# into). A table they're heading for or working at is theirs: the Guide sends
# chefs elsewhere, and its prompts wait while they're at it (DiningTable.helper).
# A chef at the sink comes first: the busser waits for them to finish washing.
# Walking, looks and coming and going are StaffHelper's. Numbers, look and
# name in data/staff.json.
class_name Busser
extends StaffHelper

enum Job { NONE, ENTER, GET_BIN, TO_TABLE, CLEAR, WIPE, TO_SINK, WASH, PUT_BIN, TO_REST, LEAVE }

const REST_FROM_SINK := Vector3(-1.1, 0.0, 0.8)  # Where they wait, from the sink (in its own turn: +z is its front).

var bin: DishBin = null        # The one they're carrying, or null.

var _table: DiningTable = null  # Theirs, while heading for it or working at it.
var _dirty_for := {}           # DiningTable -> seconds it's been messy (they react after react_seconds).
var _bin_model := DishBinModel.new()
var _scrub := AudioStreamPlayer3D.new()  # A cloth or sponge going (wiping, washing).
var _dunked := false            # This dish is in the water already.


func _init() -> void:
	staff_id = "busser"


func _ready() -> void:
	super._ready()
	_bin_model.position = HOLD_AT
	_bin_model.visible = false
	add_child(_bin_model)
	_scrub.stream = CookSounds.get_sound("drizzle")
	_scrub.unit_size = 6.0
	_scrub.position = HOLD_AT
	add_child(_scrub)


func _exit_tree() -> void:
	_let_go_of_table()
	var sink := _sink() if is_inside_tree() else null
	if sink != null:
		sink.helper_wash(false)


# --- Going home ----------------------------------------------------------------

# The day's done: a bin with dishes still in is washed up (they finish that
# off), and the bin goes back by the sink.
func _finish_up() -> void:
	_let_go_of_table()
	var sink := _sink()
	if sink != null:
		sink.helper_wash(false)
	if bin != null:
		if sink != null:
			for i in bin.dishes.size():
				sink.add_clean_plate()
			Staff.note(staff_id, "washed", bin.dishes.size())
			sink.return_bin()
		bin = null
		_show_bin()


# --- Every frame -------------------------------------------------------------

func _every_frame(delta: float) -> void:
	_count_mess(delta)


func _while_walking() -> void:
	_check_still_wanted()


func _at_work(delta: float) -> void:
	match job:
		Job.ENTER, Job.TO_REST:
			job = Job.NONE
		Job.GET_BIN:
			var sink := _sink()
			if sink != null and sink.take_bin():
				bin = DishBin.new()
				_show_bin()
			job = Job.NONE
		Job.TO_TABLE:
			_start_at_table()
		Job.CLEAR:
			_work(delta, _clear_one)
		Job.WIPE:
			_work(delta, _wiped)
		Job.TO_SINK:
			job = Job.WASH
			_work_left = _speed("wash_seconds_per_dish", 2.2)
			_dunked = false
			var sink := _sink()
			if sink != null:
				sink.helper_wash(true)  # The tap on: the basin fills first.
		Job.WASH:
			var sink := _sink()
			if sink == null or bin == null:
				job = Job.NONE
			elif sink.session == null and sink.helper_ready():  # A chef washing up comes first.
				if not _dunked:
					_dunked = true
					sink.helper_dunk()
				_work(delta, _washed_one)
		Job.PUT_BIN:
			var sink := _sink()
			if sink != null:
				sink.helper_wash(false)  # Pull the plug.
			if sink != null and bin != null:
				sink.return_bin()
			bin = null
			_show_bin()
			job = Job.NONE
		_:
			job = Job.NONE


# How long each messy table's been messy (they give the chefs a moment first).
func _count_mess(delta: float) -> void:
	for table in _tables():
		if table.is_clean():
			_dirty_for.erase(table)
		else:
			_dirty_for[table] = float(_dirty_for.get(table, 0.0)) + delta


# --- Deciding what to do -------------------------------------------------------

func _think() -> void:
	var sink := _sink()
	var ready := _tables().filter(_can_take)
	var with_dishes := ready.filter(func(t): return not t.dishes.is_empty())
	var just_spills := ready.filter(func(t): return t.dishes.is_empty() and not t.spills.is_empty())
	if bin != null:
		if not bin.is_full() and not with_dishes.is_empty():
			_head_for(_nearest(with_dishes))
		elif not bin.dishes.is_empty():
			if sink != null:
				_walk(_route_to(_at_sink(sink)), Job.TO_SINK)
				_face = sink.global_position
		elif not just_spills.is_empty():
			_head_for(_nearest(just_spills))
		elif sink != null:
			_walk(_route_to(_at_sink(sink)), Job.PUT_BIN)
			_face = sink.global_position
		return
	if not with_dishes.is_empty() and sink != null and sink.bins_here > 0:
		_walk(_route_to(_at_sink(sink)), Job.GET_BIN)
		_face = sink.global_position
	elif not just_spills.is_empty():
		_head_for(_nearest(just_spills))
	elif sink != null:
		var rest := _rest_spot(sink)
		if Vector2(rest.x - global_position.x, rest.z - global_position.z).length() > 0.6:
			_walk(_route_to(rest), Job.TO_REST)
			_face = sink.global_position


# A messy table nobody's at: no close-up going, not someone else's, not a new
# chef's lesson (see Guide.is_lesson_table), and messy long enough that a chef's
# had a chance at it.
func _can_take(table: DiningTable) -> bool:
	return not table.is_clean() and table.session == null and (table.helper == null or table.helper == self) \
		and float(_dirty_for.get(table, 0.0)) >= _speed("react_seconds", 4.0) \
		and (guide == null or not guide.is_lesson_table(table))


func _head_for(table: DiningTable) -> void:
	_let_go_of_table()
	_table = table
	table.helper = self
	_walk(_route_to(table.global_position), Job.TO_TABLE)
	_face = table.global_position


# On the way to a table: if a chef got there first (or it's clean now), they
# leave it and think again.
func _check_still_wanted() -> void:
	if job != Job.TO_TABLE or _table == null:
		return
	if not is_instance_valid(_table) or _table.is_clean() or _table.session != null or (_table.dishes.size() > 0 and (bin == null or bin.is_full()) and _table.spills.is_empty()):
		_let_go_of_table()
		_path.clear()
		job = Job.NONE


func _start_at_table() -> void:
	if _table == null or not is_instance_valid(_table) or _table.session != null or _table.is_clean():
		_let_go_of_table()
		job = Job.NONE
		return
	_table.helper_working = true
	_work_time = 0.0
	if not _table.dishes.is_empty() and bin != null and not bin.is_full():
		job = Job.CLEAR
		_work_left = _speed("clear_seconds_per_dish", 1.6)
	elif _table.dishes.is_empty() and not _table.spills.is_empty():
		job = Job.WIPE
		_work_left = _speed("wipe_seconds", 3.5)
	else:
		_let_go_of_table()
		job = Job.NONE


func _clear_one() -> void:
	if _table == null or not is_instance_valid(_table) or bin == null or not _table.helper_clear_one(bin):
		_let_go_of_table()
		job = Job.NONE
		return
	_clink()
	_show_bin()
	if _table.dishes.is_empty():
		Staff.note(staff_id, "cleared")
	if not _table.dishes.is_empty() and not bin.is_full():
		_work_left = _speed("clear_seconds_per_dish", 1.6)
	elif _table.dishes.is_empty() and not _table.spills.is_empty():
		job = Job.WIPE
		_work_left = _speed("wipe_seconds", 3.5)
	else:
		_let_go_of_table()
		job = Job.NONE


func _wiped() -> void:
	if _table != null and is_instance_valid(_table):
		_table.helper_wipe()
		_one_shot("ding", -14.0, 1.5)  # Clean.
		Staff.note(staff_id, "wiped")
	_let_go_of_table()
	job = Job.NONE


func _washed_one() -> void:
	var sink := _sink()
	if bin == null or bin.dishes.is_empty() or sink == null:
		job = Job.PUT_BIN
		return
	bin.dishes.pop_back()
	sink.add_clean_plate()
	sink.helper_rack()
	_dunked = false
	Staff.note(staff_id, "washed")
	_show_bin()
	if bin.dishes.is_empty():
		job = Job.PUT_BIN
	else:
		_work_left = _speed("wash_seconds_per_dish", 2.2)


func _let_go_of_table() -> void:
	if _table != null and is_instance_valid(_table) and _table.helper == self:
		_table.helper = null
		_table.helper_working = false
	_table = null


# --- What's about ---------------------------------------------------------------

func _sink() -> Sink:
	return get_tree().get_first_node_in_group(Sink.GROUP) as Sink


func _tables() -> Array[DiningTable]:
	var tables: Array[DiningTable] = []
	for node in get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP):
		var seat := node as Seat
		if seat != null and seat.table != null and not seat.table in tables and seat.table.is_visible_in_tree() and not Rooftop.is_up(seat.table.global_position):
			tables.append(seat.table)
	return tables


func _nearest(tables: Array) -> DiningTable:
	tables.sort_custom(func(a, b): return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	return tables.front()


# Where they wait with nothing to do: a step out from the sink, out of the way.
func _rest_spot(sink: Sink) -> Vector3:
	var at := sink.global_transform * REST_FROM_SINK
	return Vector3(at.x, 0.0, at.z)


# Where a chef stands to use the sink (its front, where the prompt is): the
# middle of it is up against the back wall, and the nearest floor to that can
# be outside.
func _at_sink(sink: Sink) -> Vector3:
	var at := sink.interactable.global_position
	return Vector3(at.x, 0.0, at.z)


# Dishes in their bin, for the closing count (DayManager.cleanup_left()).
static func dishes_held(tree: SceneTree) -> int:
	var count := 0
	for helper in tree.get_nodes_in_group(Staff.GROUP):
		if helper is Busser and helper.bin != null:
			count += helper.bin.dishes.size()
	return count


# --- How they look ---------------------------------------------------------------

func _animate(what: String, delta: float) -> void:
	super._animate(what, delta)
	# At work: a little bob of the bin (clearing, washing) or of themselves (wiping).
	var working := job in [Job.CLEAR, Job.WIPE, Job.WASH] and _path.is_empty()
	var sink := _sink() if job == Job.WASH else null
	var scrubbing := _path.is_empty() and (job == Job.WIPE or (sink != null and sink.session == null and sink.helper_ready()))
	if scrubbing and not _scrub.playing:
		_scrub.play()
	elif not scrubbing and _scrub.playing:
		_scrub.stop()
	if scrubbing:  # Back and forth: louder on each stroke.
		_scrub.volume_db = lerpf(-30.0, -12.0, absf(sin(_work_time * 7.0)))
	_bin_model.position = HOLD_AT + (Vector3(0.0, absf(sin(_work_time * 7.0)) * 0.04, 0.0) if working else Vector3.ZERO)


func _working() -> bool:
	return job in [Job.CLEAR, Job.WIPE, Job.WASH] and _path.is_empty()


func _show_bin() -> void:
	_bin_model.visible = bin != null
	if bin != null:
		_bin_model.set_dishes(bin.dishes)


# --- How they sound ---------------------------------------------------------------

# A dish picked up off the table into the bin.
func _clink() -> void:
	_one_shot("clack", -4.0, randf_range(1.6, 2.0))

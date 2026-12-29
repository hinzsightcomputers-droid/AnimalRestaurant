# CustomerManager: runs each customer's visit. Customers walk in one at a time
# at the pace ArrivalPacing sets (each meal runs on a clock, with a cap on how
# many wait for food at once), with the regulars and critic from today's plan
# (DayPlan) among them, while there are seats at clean tables for them. Each
# visit goes step by step, one interaction each:
#   1. They wait at the host stand (the old order counter). A player seats
#      them there (or by talking to them): a regular says their greeting and
#      what's on their mind, and asks for their usual table if they have one.
#   2. They follow that player, who picks a clean table for them (the table's
#      prompt). They sit and get a menu.
#   3. A player takes their drink order, 4. makes it at the DrinkStation and
#      brings it (a regular's favorite drink adds a little friendship).
#   5. A player takes their food order: a regular's ordering conversation, and
#      the ticket goes on the wheel. 6. The food is cooked and served.
#   7. They eat. A regular lingers until someone chats with them (or about
#      three minutes, saying they should get going first).
#   8. Done, they show "..." over their head. A player goes over to chat, and
#      they ask for the bill: a player prints it at the host stand and brings
#      it. They pay for the food and drink plus a tip by how happy they are, a
#      regular says goodbye, and they leave a dirty table.
# The lines townsfolk say at each step are in data/service.json; regulars use
# their character files. Once the meal's time for arrivals is up and its last
# customer has gone, the host stand's bell (ServiceBell) is rung for the next
# meal (see DayManager).
# Customers walk round the furniture by RoomRoutes (the seating isn't on a
# grid); led to a table, they follow the chef's footsteps.
# It also runs the Gone side of regulars (see Redemption): writing a letter at
# the host stand when nobody's waiting, asking a friend about someone Gone
# while the friend eats, and the return scene when a Gone regular comes back
# at closing time and waits by the door.
class_name CustomerManager
extends Node3D

signal meal_started(meal: int)  # A meal opened for arrivals (PartyRoom waits for its party's meal).

const CUSTOMER_SCENE := preload("res://scenes/customers/customer.tscn")
const SEAT_GROUP := "seats"
const REEL_EXTRA_MEAL_SECONDS := 600.0  # Longer than any reel, so extras stay at the table.
const POP_OFFSET := Vector3(0.8, 1.5, 0.3)  # Where serving and paying pops float, beside a customer.
const POP_FONT_SIZE := 56
const QUALITY_COLORS: Array[Color] = [Color(1.0, 0.85, 0.3), Color(0.55, 0.95, 0.45), Color(1.0, 0.98, 0.92), Color(0.7, 0.72, 0.78)]  # Perfect, Great, Okay, Burnt.
const LAUGH_REACH := 4.0   # Metres: who joins in when Rush gets laughing.
const LAUGH_STEP := 0.35   # Seconds between each one joining in.
const LAUGH_MOOD := 0.02   # What joining in does for their visit.
const TALK_FACE_HEIGHT := 0.9    # Metres: about where a customer's face is, seated or standing.
const TALK_BLOCK_RADIUS := 0.35  # Metres: a body this close to the line of sight blocks the face.
const TALK_FACE_BLOCK_COST := 25.0  # Degrees of extra turn worth one person in front of the customer's face.
const TALK_FACE_ANGLE := 80.0      # Degrees: the chat camera is at most this far round from the way the customer faces.
const TALK_LINE_ANGLE := 40.0      # Degrees: and at least this far off the line through the chef and the customer.
const TALK_YAW_STEP := 5.0         # Degrees between the chat camera angles tried.
const TALK_CLEAR_PART := 0.65       # How much of the line from the chat camera toward the pair must be clear.
const TALK_WALL_GAP := 0.6         # Metres the chat camera keeps from the room's walls.
const TALK_CRAMPED_COST := 30.0    # Degrees of extra turn worth keeping the chat camera out of tight spots...
const TALK_ELBOW_ROOM := 0.9       # ...less than this many metres from something solid.
const TALK_CAMERA_ROOM := 0.35      # Metres of clear space round the chat camera.
const PASSING_REACH := 1.6  # Metres: walking this close past Iddy's table counts as passing.
const COMPANION_GAP := 2.0  # Seconds behind their friend that a semi-regular walking in with them comes in.
const PARTNER_WAIT := 8.0  # Seconds the host stand waits for a regular's friend still coming in (RegularPairs).
const PARTNER_NEAR := 2.5  # ...and greets them once they're this close to the front of the line.
const SITTING_STATES := [Customer.State.WAITING_DRINK_ORDER, Customer.State.WAITING_FOR_DRINK, Customer.State.WAITING_FOOD_ORDER, Customer.State.WAITING_FOR_FOOD, Customer.State.EATING, Customer.State.WANTS_BILL]
const WAITING_STATES := [Customer.State.ARRIVING, Customer.State.WAITING_TO_BE_SEATED, Customer.State.FOLLOWING, Customer.State.WALKING_TO_SEAT, Customer.State.WAITING_DRINK_ORDER, Customer.State.WAITING_FOR_DRINK, Customer.State.WAITING_FOOD_ORDER, Customer.State.WAITING_FOR_FOOD]  # Waiting for food, as ArrivalPacing's cap counts it.

@export var order_counter: Station  # The host stand.
@export var order_board: OrderBoard
var reel_box: ConversationBox = null  # The box open in a reel, for ReelDirector.
@export var spawn_point: Marker3D   # Outside the front door.
@export var door_point: Marker3D    # Just inside the front door, far enough in that the walk along the front of the room clears the menu board.
@export var view_manager: ViewManager  # To show dialogue boxes in the right player's view.
@export var queue_spacing := 0.9    # Gap between customers waiting in line.
@export_group("Order chat")
@export var order_chat_zoom: CameraZoomSettings  # The talking player's camera during the chat.
@export_group("Serving moment")
@export var serve_seconds := 1.5              # How long the server watches the customer start eating.
@export var serve_zoom: CameraZoomSettings    # The serving player's camera during that moment.
@export_group("Eating chat")
@export var eating_chat_zoom: CameraZoomSettings  # The chatting player's camera (falls back to order_chat_zoom).
@export_group("Talking view")  # Any chat with a customer: side on to the pair (_talk_view).
@export var talk_distance := 2.2              # Meters back from the pair (more when they're far apart).
@export var talk_pitch_degrees := 18.0        # How far it looks down: low, to see faces.
@export var talk_look_height := 0.55          # Looks this high: below their heads, so they sit over the dialogue box.

var day_manager: DayManager         # Set by the DayManager: rings the bell.
var accepting_customers := true     # False after closing time.
var _queue: Array[Customer] = []    # Waiting at the host stand to be seated, front of the line first.
var _leading: Dictionary = {}       # Player index -> the Customer following them to a table.
var _leading_partner: Dictionary = {}  # Player index -> the friend following along too (RegularPairs).
var _pair_next: Dictionary = {}     # A regular's friend about to walk in behind them: { id, leader } (RegularPairs).
var _pair_in := -1.0                # Seconds till they do (-1: nobody).
var _greeting: Dictionary = {}      # Player index -> the Customer they're welcoming at the host stand.
var _busy: Array[Customer] = []     # Customers in the middle of a step (so a second press waits).
var _seat_owners: Dictionary = {}   # seat (Station) -> Customer sitting there or walking to it.
var _pending: Array = []            # This meal's planned regulars (and critic) still to come: [plan index, entry].
var _writing_letter := false
var meal_clock := 0.0     # Seconds into this meal (ArrivalPacing's timeline).
var _meal := 0            # Which meal it is.
var _meal_running := false
var _phase_id := ""       # The day curve's phase now (to call out a rush as it starts).
var _players := 1         # Players in when last looked (to rescale the countdown when that changes).
var _next_in := -1.0      # Seconds till the next arrival (-1: none counting down).
var _next_empty := false  # That countdown is the short one for an empty restaurant.
var _surprise_in := -1.0  # Seconds till a rush's surprise extra customer (-1: none).
var _companion_in := -1.0 # Seconds till a friend walks in behind someone (-1: none).
var _passing_left := 0.0   # Seconds till the next look for chefs walking past tables.
var _companion: Dictionary = {}     # A semi-regular walking in right behind their friend (TownsfolkFriends.pair_for).
var _booked := {}                   # This meal's bookings still to sit (TableBookings): table spot -> regular id.
var _fan: Dictionary = {}           # Someone coming in for a rare find in the pantry (RareFinds.pick): { item, dish }.
var _fan_in := -1.0                 # Seconds till they walk in (-1: nobody coming).
var bell := ServiceBell.new()     # On the host stand: rung to start the next meal.


func _ready() -> void:
	order_counter.used.connect(_on_order_counter_used)
	order_counter.interactable.prompt_for_player = _counter_prompt
	order_counter.add_child(bell)
	bell.position = Vector3(-0.5, 0.65, -0.1)  # On the counter top, at the end away from the register.
	bell.scale = Vector3.ONE * 1.8  # Big enough to spot from the usual camera.
	_wire_tables()
	_wire_tables.call_deferred()  # Again once the room's built: SeatingLayout adds the tables after this.


func _process(delta: float) -> void:
	_pace(delta)
	_passing_left -= delta
	if _passing_left <= 0.0:
		_passing_left = 0.4
		_check_passing()
	# Someone leading a customer left the game: the customer goes back in line.
	for player_index in _leading.keys():
		var customer: Customer = _leading[player_index]
		if not is_instance_valid(customer) or customer.state != Customer.State.FOLLOWING:
			_leading.erase(player_index)
		elif Player.find(get_tree(), player_index) == null:
			_leading.erase(player_index)
			customer.stop_following()
			_queue.push_front(customer)
			var partner: Customer = _leading_partner.get(player_index)
			if is_instance_valid(partner) and partner.state == Customer.State.FOLLOWING:
				partner.stop_following()
				_queue.insert(1, partner)
			_move_queue_forward()
	for player_index in _leading_partner.keys():
		if not _leading.has(player_index) or not is_instance_valid(_leading_partner[player_index]):
			_leading_partner.erase(player_index)


# A meal starts: its clock runs from 0 (see ArrivalPacing). Townsfolk walk in
# while it's open for arrivals, as many waiting for food at once as the cap
# allows; the regulars and critic planned for it (`entries`, today's plan) come
# in among them, except any already done (a day picked up again).
func start_phase(entries: Array, done: Array) -> void:
	_pending.clear()
	for i in entries.size():
		if not i in done and not entries[i].has("walk_in"):  # (Walk-ins in a plan saved before pacing: walk-ins come by themselves now.)
			_pending.append([i, entries[i]])
	_meal = DayCycle.meal
	meal_clock = 0.0
	_phase_id = ""
	_players = ArrivalPacing.player_count()
	_next_in = float(ArrivalPacing.settings().get("first_arrival_seconds", 3.0))
	_next_empty = true
	_surprise_in = -1.0
	_companion_in = -1.0
	_companion = {}
	_meal_running = true
	accepting_customers = true
	_booked.clear()
	for entry in _pending:
		if entry[1].has("booking") and entry[1].has("regular"):
			_booked[String(entry[1]["booking"])] = String(entry[1]["regular"])
	_show_bookings(true)
	_fan = RareFinds.pick() if random_arrivals() else {}
	_fan_in = -1.0
	if not _fan.is_empty():
		_fan_in = float(RareFinds.settings().get("arrive_after_seconds", 25))
		RareFinds.mark_came(_fan["item"])
		GameEvents.announce(RareFinds.announcement(_fan["item"]))
	meal_started.emit(_meal)


# The meal's clock, phase and arrivals, every frame while it's open.
func _pace(delta: float) -> void:
	if not _meal_running or not accepting_customers or not DayCycle.is_open():
		return
	if _everyone_talking():
		return  # Chatting is never punished: the meal waits while nobody's free to work.
	meal_clock += delta
	var phase := ArrivalPacing.phase_at(_meal, meal_clock)
	if String(phase.get("id", "")) != _phase_id:
		_phase_id = String(phase.get("id", ""))
		if phase.get("rush", false) and random_arrivals():
			_call_rush(String(ArrivalPacing.settings().get("rush_text", "Here comes the {phase}!")).format({ "phase": String(phase.get("name", "rush")).to_lower() }))
	# Someone joined or left: the countdown speeds up or slows down to match.
	var players := ArrivalPacing.player_count()
	if players != _players:
		if _next_in > 0.0 and not _next_empty:
			_next_in *= ArrivalPacing.gap_middle(players) / ArrivalPacing.gap_middle(_players)
		_players = players
	if _pair_in >= 0.0:
		_pair_in -= delta
		if _pair_in < 0.0:
			_partner_walks_in()
	if _companion_in >= 0.0:
		_companion_in -= delta
		if _companion_in < 0.0:
			if _free_seats().size() > _queue.size() + _leading.size():
				_spawn({ "index": -1, "regular": {}, "townsfolk": _companion }, false)
				_companion = {}
			else:
				_companion_in = float(ArrivalPacing.settings().get("retry_seconds", 1.5))
	if _fan_in >= 0.0:
		_fan_in -= delta
		if _fan_in < 0.0:
			if _has_seat() and waiting_count() <= cap():
				_fan_walks_in()
			else:
				_fan_in = float(ArrivalPacing.settings().get("retry_seconds", 1.5))
	if _surprise_in >= 0.0:
		_surprise_in -= delta
		if _surprise_in < 0.0 and waiting_count() <= cap() and _has_seat():  # At most one over the cap.
			_spawn_next()
	_count_down(delta)


# Someone from town walks in for the rare find (_fan), to order the dish made with it.
func _fan_walks_in() -> void:
	var fan := _fan
	_fan = {}
	if fan.is_empty():
		return
	var person := RareFinds.fan_for(fan["item"], clampf(meal_clock / maxf(ArrivalPacing.arrivals_close_at(_meal), 1.0), 0.0, 1.0))
	if person.is_empty() or int(GameState.pantry.get(fan["item"], 0)) <= 0:
		return
	_spawn({ "index": -1, "regular": {}, "townsfolk": person }, true)
	var customer: Customer = _queue.back()
	customer.dish = fan["dish"]
	customer.rare_item = fan["item"]
	GameEvents.announce(String(RareFinds.settings().get("arrives", "{name} came in for the {item}.")).format({ "name": customer.display_name, "item": Pantry.item_name(fan["item"]) }))


# The next arrival's countdown: it runs while there's room under the cap (short
# when nobody's inside), and someone walks in when it ends, if there's a seat.
func _count_down(delta: float) -> void:
	if not _anyone_to_come() or waiting_count() >= cap():
		_next_in = -1.0
		return
	var empty := not has_customers()
	if _next_in < 0.0 or (empty and not _next_empty):
		var gap := ArrivalPacing.gap(_meal, meal_clock, empty)
		_next_in = gap if _next_in < 0.0 else minf(_next_in, gap)
		_next_empty = empty
	_next_in -= delta
	if _next_in > 0.0:
		return
	if not _has_seat():
		_next_in = float(ArrivalPacing.settings().get("retry_seconds", 1.5))  # Nowhere to sit them yet: they wait outside a moment.
		return
	_next_in = -1.0
	if _spawn_next() and ArrivalPacing.surprise(_meal, meal_clock):
		_surprise_in = ArrivalPacing.surprise_delay()


# Whether anyone could still walk in this meal: while it's open for arrivals,
# and after that the planned regulars still to come (and the debug panel's).
func _anyone_to_come() -> bool:
	if GameState.forced_critic or not GameState.forced_visitors.is_empty() or not _pending.is_empty():
		return true
	return random_arrivals() and ArrivalPacing.arrivals_open(_meal, meal_clock)


# Every player in the game is in a conversation (a customer's chat, the
# birthday question...), so the meal's clock and the next arrival wait.
func _everyone_talking() -> bool:
	var talking := {}
	for box in get_tree().get_nodes_in_group(ConversationBox.GROUP):
		if not box.is_queued_for_deletion():
			talking[box.player_index] = true
	if talking.is_empty():
		return false
	for player in get_tree().get_nodes_in_group(Player.GROUP):
		if player is Player and not talking.has(player.player_index):
			return false
	return true


# Townsfolk walk in by themselves (not in a reel, where only its regular does).
func random_arrivals() -> bool:
	return not ReelSandbox.active()


func cap() -> int:
	return ArrivalPacing.cap(_meal, meal_clock)


# How many arrivals the cap counts: those waiting for food (walking in, at the
# host stand, being seated, or at the table not served yet), or in a phase
# that counts everyone inside, eating and waiting for the bill too. A friend
# who walked in with someone doesn't count.
func waiting_count() -> int:
	var inside := ArrivalPacing.counts_inside(_meal, meal_clock)
	var count := 0
	for child in get_children():
		if child is Customer and child.paced and not child.is_queued_for_deletion() and (child.state in WAITING_STATES or (inside and child.state in [Customer.State.EATING, Customer.State.WANTS_BILL])):
			count += 1
	return count


func _has_seat() -> bool:
	return _free_seats().size() > _queue.size() + _leading.size()


# The rush starts: everyone hears about it.
func _call_rush(text: String) -> void:
	GameEvents.announce(text)
	var ding := AudioStreamPlayer.new()
	ding.stream = CookSounds.get_sound("ding")
	add_child(ding)
	ding.play()
	ding.finished.connect(ding.queue_free)


# The meal's time for arrivals is up, its planned regulars have been, and
# everyone's gone: the bell can be rung.
func phase_finished() -> bool:
	return _meal_running and not _anyone_to_come() and _companion_in < 0.0 and _surprise_in < 0.0 and not has_customers()


# How many customers are inside and haven't left yet.
func customers_left() -> int:
	var inside := 0
	for child in get_children():
		if child is Customer and not child.is_queued_for_deletion() and child.state != Customer.State.LEAVING:
			inside += 1
	return inside


# Where the meal's at, for the HUD and debug panel: { phase (its name), open
# (still open for arrivals), seconds (till arrivals stop), players, cap,
# waiting, next (seconds till the next arrival, -1 when none's coming yet) }.
func status() -> Dictionary:
	return {
		"phase": String(ArrivalPacing.phase_at(_meal, meal_clock).get("name", "")),
		"open": random_arrivals() and ArrivalPacing.arrivals_open(_meal, meal_clock),
		"seconds": maxf(ArrivalPacing.arrivals_close_at(_meal) - meal_clock, 0.0),
		"players": ArrivalPacing.player_count(),
		"cap": cap(),
		"waiting": waiting_count(),
		"counting": "inside" if ArrivalPacing.counts_inside(_meal, meal_clock) else "waiting",
		"next": _next_in,
		"regulars_to_come": _pending.size(),
	}


# Debug: everyone heads straight home, and nobody else comes this meal.
func send_everyone_home() -> void:
	_pending.clear()
	meal_clock = maxf(meal_clock, ArrivalPacing.arrivals_close_at(_meal))
	_next_in = -1.0
	_surprise_in = -1.0
	_companion_in = -1.0
	_pair_in = -1.0
	_pair_next = {}
	_queue.clear()
	_leading.clear()
	_leading_partner.clear()
	_busy.clear()
	for child in get_children():
		if child is Customer and not child.is_queued_for_deletion():
			child.queue_free()
	_seat_owners.clear()


# Closing time: no new arrivals, and anyone not seated yet heads home.
# Customers already at a table stay until they've paid.
func close() -> void:
	accepting_customers = false
	_meal_running = false
	_pending.clear()
	_next_in = -1.0
	_surprise_in = -1.0
	_companion_in = -1.0
	_pair_in = -1.0
	_pair_next = {}
	var unseated: Array[Customer] = _queue.duplicate()
	unseated.append_array(_leading.values())
	unseated.append_array(_leading_partner.values().filter(func(c): return is_instance_valid(c) and c.state == Customer.State.FOLLOWING))
	_queue.clear()
	_leading.clear()
	_leading_partner.clear()
	for customer in unseated:
		var path := _route_out(customer.global_position)
		customer.leave(path, "Oh, you're closing? Next time!", 0)
		if customer.is_regular():
			RegularMemory.end_visit(GameState.regulars[customer.regular_id])
	for record in Redemption.returning_today():
		_bring_back(record)


func has_customers() -> bool:
	for child in get_children():
		if child is Customer and not child.is_queued_for_deletion():
			return true
	return false


# A regular walking in or waiting at the host stand (the phone stays quiet then).
func regular_arriving() -> bool:
	for child in get_children():
		if child is Customer and child.is_regular() and child.state in [Customer.State.ARRIVING, Customer.State.WAITING_TO_BE_SEATED]:
			return true
	return false


# The next arrival walks in (see _next_customer). Whether anyone did.
func _spawn_next() -> bool:
	var next := _next_customer()
	if next.is_empty():
		return false
	if next["regular"].is_empty() and not next.get("critic", false):  # A walk-in: whoever from town is free. Nobody left today: nobody comes.
		var person := Townsfolk.pick_walk_in(clampf(meal_clock / maxf(ArrivalPacing.arrivals_close_at(_meal), 1.0), 0.0, 1.0))
		if person.is_empty():
			person = Townsfolk.pick_again(get_children().filter(func(c): return c is Customer and c.is_townsfolk()).map(func(c): return c.townsfolk_id))
		if person.is_empty():
			return false
		next["townsfolk"] = person
	_spawn(next, true)
	return true


# `next` (from _next_customer) walks in and joins the line at the host stand.
# `paced`: they count toward the cap (not a friend walking in behind someone).
func _spawn(next: Dictionary, paced: bool) -> void:
	var regular: Dictionary = next["regular"]
	var customer: Customer = CUSTOMER_SCENE.instantiate()
	customer.plan_index = next["index"]
	customer.paced = paced
	var critic: bool = next.get("critic", false)
	var person: Dictionary = next.get("townsfolk", {})
	var visitor: Dictionary = next.get("visitor", {})
	if person.is_empty() and regular.is_empty() and not critic and visitor.is_empty():
		person = Townsfolk.pick_walk_in(clampf(meal_clock / maxf(ArrivalPacing.arrivals_close_at(_meal), 1.0), 0.0, 1.0))
		if person.is_empty():  # Never a stranger: someone from town comes in again.
			person = Townsfolk.pick_again(get_children().filter(func(c): return c is Customer and c.is_townsfolk()).map(func(c): return c.townsfolk_id))
	if paced and not person.is_empty() and _companion_in < 0.0:
		_companion = TownsfolkFriends.pair_for(person["id"], ArrivalPacing.pair_scale())
		if PartyBookings.is_guest_today(String(_companion.get("id", ""))):
			_companion = {}  # Upstairs at the party today.
		if not _companion.is_empty():
			_companion_in = COMPANION_GAP
	if critic:
		_setup_critic(customer)
	elif not visitor.is_empty():
		_setup_visitor(customer, visitor)
	elif not person.is_empty():
		_setup_townsfolk(customer, person)
	elif regular.is_empty():
		customer.setup(GameData.random_species(), GameData.random_dish(), null)
	else:
		_setup_regular(customer, regular)
	add_child(customer)
	customer.global_position = next.get("from", spawn_point.global_position)
	customer.reset_physics_interpolation()

	customer.interactable.interacted.connect(_on_customer_interacted.bind(customer))
	customer.finished_eating.connect(_on_customer_finished_eating)
	customer.getting_going.connect(_on_customer_getting_going)
	customer.state_changed.connect(_on_customer_state_changed)

	if next.get("partner_of") is Customer and is_instance_valid(next["partner_of"]):
		customer.partner = next["partner_of"]
		customer.partner.partner = customer
		RegularPairs.came_together(customer.partner.regular_id, customer.regular_id)
	elif not String(next.get("with", "")).is_empty() and not regular.is_empty():
		_pair_next = { "id": String(next["with"]), "leader": customer }
		_pair_in = RegularPairs.gap_seconds()

	_queue.append(customer)
	customer.line_place = _queue.size() - 1
	var path := _routes().through(customer.global_position, [door_point.global_position, _queue_spot(_queue.size() - 1)])
	customer.walk_to(path, Customer.State.WAITING_TO_BE_SEATED)
	if customer.is_critic and not Rating.critic_incognito():
		GameEvents.announce(String(Rating.critic_settings().get("arrives", "")))
	elif not customer.visitor.is_empty():
		pass  # The bus said who came (BusVisitors).
	elif customer.is_townsfolk() or (customer.is_regular() and GameState.regulars[customer.regular_id]["introduced"]):
		GameEvents.announce("%s the %s walked in." % [customer.display_name, customer.species.get("name", "?")])
	else:  # A stranger, or a regular who hasn't told you their name yet.
		var species_name := String(customer.species.get("name", customer.display_name))
		GameEvents.announce("%s %s walked in." % ["An" if species_name.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "A", species_name])


# The friend coming in with a regular today (RegularPairs) walks in behind
# them, if the regular's still on their way in or waiting in line and the friend
# can still come. Their visit counts as done in today's plan already (DayPlan
# took it out).
func _partner_walks_in() -> void:
	var lead: Customer = _pair_next.get("leader")
	var record: Dictionary = GameState.regulars.get(String(_pair_next.get("id", "")), {})
	_pair_next = {}
	if not is_instance_valid(lead) or lead.state in [Customer.State.LEAVING, Customer.State.GONE] or record.is_empty():
		return
	if not RegularMemory.visits_in_person(record) or RegularMemory.visited_today(record):
		return
	_spawn({ "index": -1, "regular": record, "partner_of": lead }, false)


# Debug: two friends walk in together now (the first, then the second behind).
func pair_walks_in(a_id: String, b_id: String) -> void:
	if not GameState.regulars.has(a_id) or not GameState.regulars.has(b_id):
		return
	_spawn({ "index": -1, "regular": GameState.regulars[a_id], "with": b_id }, false)


# Who walks in next: anyone the debug panel sent, else maybe one of the
# regulars (or the critic) planned for this meal: picked now and then, more
# often in their visit_window, and for sure once time's running out for them to
# fit in. Else townsfolk, while the meal's open for arrivals: { index, regular,
# critic?, townsfolk? } (regular {} for townsfolk), or {} for nobody. A planned
# regular who can't come after all (they've stopped visiting, or already came
# today) counts as done.
func _next_customer() -> Dictionary:
	if GameState.forced_critic:
		GameState.forced_critic = false
		return { "index": -1, "regular": {}, "critic": true }
	if not GameState.forced_visitors.is_empty():
		return { "index": -1, "regular": GameState.regulars.get(GameState.forced_visitors.pop_front(), {}) }
	for next in _pending.duplicate():
		var entry: Dictionary = next[1]
		if entry.has("regular"):
			var record: Dictionary = GameState.regulars.get(entry["regular"], {})
			if record.is_empty() or not RegularMemory.visits_in_person(record) or RegularMemory.visited_today(record):
				_pending.erase(next)
				GameState.mark_done(next[0])
				_unbook(String(entry["regular"]))  # Not coming after all: their table's free.
	var open := random_arrivals() and ArrivalPacing.arrivals_open(_meal, meal_clock)
	var urgent := not open or ArrivalPacing.urgent(_meal, meal_clock, _pending.size())
	for next in _pending:
		var regular_id := String(next[1].get("regular", ""))
		if urgent or randf() < ArrivalPacing.regular_chance(regular_id, _meal, meal_clock):
			_pending.erase(next)
			if regular_id.is_empty():
				return { "index": next[0], "regular": {}, "critic": next[1].has("critic") }
			return { "index": next[0], "regular": GameState.regulars[regular_id], "with": String(next[1].get("with", "")) }
	return { "index": -1, "regular": {} } if open else {}


# A regular: their own species and name, an order based on their tastes, and
# a greeting picked from what they remember (before this visit changes anything),
# aimed at the chef here they know best.
func _setup_regular(customer: Customer, record: Dictionary) -> void:
	RegularMemory.begin_visit(record)  # From here, this visit can drop them at most one stage.
	var dish := RegularMemory.choose_dish(record)
	var species := GameData.get_species(record["species"]).duplicate()
	if record.has("color"):
		species["color"] = record["color"]  # Their own tint, e.g. Cheddar's bright orange.
	customer.setup(species, dish, null)
	customer.regular_id = record["id"]
	customer.display_name = _known_name(record)
	var eating: Dictionary = GameData.regular_settings.get("eating_seconds", { "min": 60, "max": 90 })
	customer.eat_duration = randf_range(eating["min"], eating["max"])  # Regulars linger over their meal.
	var context := RegularMemory.dialogue_context(record, RegularMemory.favorite_chef_here(record))
	var greeting := RegularMemory.pick_line(record, "greeting", context)
	customer.greeting_line = DialoguePicker.fill(greeting["text"], context) if not greeting.is_empty() else ""
	customer.greeting_emotion = Conversation.emotion_of(greeting)
	customer.greeting_introduces = greeting.get("introduces", false)


# A visitor off the bus (BusVisitors): a species with a model, a name from
# out of town, and an order (on an event night, likely the night's dish).
func _setup_visitor(customer: Customer, visitor: Dictionary) -> void:
	var species := GameData.get_species(String(visitor["species"])) if visitor.has("species") else GameData.random_species()
	var loves: Array = visitor.get("loves", [])
	var favorites := GameData.meal_menu().filter(func(d): return d["id"] in loves)  # A famous guest (FamousGuests) orders what they love.
	customer.setup(species if not species.is_empty() else GameData.random_species(), favorites.pick_random() if not favorites.is_empty() else GameData.random_dish(), null)
	customer.visitor = visitor
	customer.display_name = String(visitor.get("name", customer.display_name))


# Someone off the bus walks in from `from` (the bus door): an extra customer
# who doesn't use up the cap. Returns them.
func spawn_visitor(visitor: Dictionary, from: Vector3) -> Customer:
	_spawn({ "index": -1, "regular": {}, "visitor": visitor, "from": from }, false)
	for child in get_children():
		if child is Customer and is_same(child.visitor, visitor):
			return child
	return null

# A named walk-in: their species (in their own tint), name and favorites.
func _setup_townsfolk(customer: Customer, person: Dictionary) -> void:
	var species := GameData.get_species(person.get("species", "")).duplicate()
	if person.has("color"):
		species["color"] = person["color"]
	customer.setup(species, Townsfolk.choose(person, "favorite_dish", GameData.meal_menu(), GameData.random_dish()), null)
	customer.townsfolk_id = person["id"]
	customer.display_name = person.get("name", customer.display_name)
	var linger := float(person.get("talk", {}).get("game_day_linger", 1.0))
	if linger != 1.0 and TownsfolkTalk._time_now()["game_day"]:
		customer.eat_duration *= linger  # Chompy stays for the game.


# The critic: the named townsfolk playing them, or the unnamed one from
# data/rating.json. Served like anyone else; see Rating.critic_left.
func _setup_critic(customer: Customer) -> void:
	var person := Rating.critic_person()
	if Rating.critic_incognito():  # In disguise: just another customer, till they pay.
		customer.setup(GameData.random_species(), GameData.random_dish(), null)
	elif not person.is_empty():
		_setup_townsfolk(customer, person)
	else:
		var settings := Rating.critic_settings()
		customer.setup(GameData.get_species(String(settings.get("species", ""))).duplicate(), GameData.random_dish(), null)
		customer.display_name = String(settings.get("name", customer.display_name))
	customer.is_critic = true
	GameState.critic_last_day = GameState.day_number


# What to call a regular: their name once they've told you it, else their animal.
func _known_name(record: Dictionary) -> String:
	return record["name"] if record["introduced"] else GameData.get_species(record["species"]).get("name", "Customer")


# What a regular's lines can depend on, talking to chef `chef_id` about their order.
func _visit_context(customer: Customer, chef_id: String, extra: Dictionary = {}) -> Dictionary:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var context := RegularMemory.dialogue_context(record, chef_id, {
		"dish": customer.dish.get("name", ""),
		"ordered_favorite": customer.dish.get("id", "") == record["favorite_dish"],
		"drink": customer.drink.get("name", ""),
		"fav_drink": GameData.get_drink(record.get("favorite_drink", "")).get("name", ""),
	})
	context.merge(extra, true)
	return context


# What a regular says when the food arrives, to the chef who brought it:
# { text, emotion }. Without an emotion of its own, they feel how it came out.
func _pick_served_line(customer: Customer, chef_id: String) -> Dictionary:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	if not reel_served_line.is_empty():  # A reel wants this one said (its own text, from the regular's file).
		var wanted := reel_served_line
		reel_served_line = {}
		return { "text": DialoguePicker.fill(String(wanted.get("text", "")), _visit_context(customer, chef_id, {})), "emotion": Conversation.emotion_of(wanted), "line": wanted }
	var line := RegularMemory.say_feeling(record, "served", _visit_context(customer, chef_id, {
		"served_quality": customer.served_quality,
		"served_favorite": customer.dish.get("id", "") == record["favorite_dish"],
		"served_disliked": customer.dish.get("id", "") == record["disliked_dish"],
	}))
	if line["emotion"] == &"":
		var quality := customer.served_quality
		line["emotion"] = &"joyful" if quality >= 0.85 else (&"happy" if quality >= 0.5 else &"sad")
	return line


# What a walk-in says at a step of the visit, with {drink} and such filled in:
# a named one's own line (see Townsfolk) if they have one, else one of the
# townsfolk lines (data/service.json).
func _townsfolk_line(customer: Customer, step: String, context: Dictionary = {}) -> String:
	if customer.is_townsfolk():
		var own := Townsfolk.line(customer.townsfolk_id, step, context, customer.last_chef)
		if not own.is_empty():
			return own
	var lines: Array = GameData.service.get("townsfolk", {}).get(step, [])
	return String(LineBag.pick("townsfolk:" + step, lines)).format(context) if not lines.is_empty() else ""


# --- The host stand ------------------------------------------------------------

# After hours: the catalogue (the summary screen's shop, friends and summary),
# or opening up once it's a new day. Once the meal's over, ringing the bell for
# the next one. Otherwise, for free
# hands: "Print the bill" when someone's asked for one that nobody's carrying
# yet, "Seat Mabel" for whoever's first in line, or "Write a letter" when
# nobody's waiting and someone Gone could get one.
func _counter_prompt(player_index: int) -> String:
	if DayCycle.is_after_hours():
		return "Open up for a new day" if DayCycle.is_new_day_waiting() else "Host stand: shop, summary"
	if day_manager != null and day_manager.bell_ready():
		return day_manager.bell_prompt()
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item != null or _writing_letter:
		return ""
	if bills_to_print() > 0:
		return "Print the bill"
	var next := next_to_seat()
	if next != null:
		return "Seat %s" % next.display_name if not _leading.has(player_index) and not _greeting.has(player_index) else ""
	if not Redemption.letter_targets().is_empty():
		return "Write a letter"
	return ""


# The customer following this player to a table, or null.
func leading(player_index: int) -> Customer:
	return _leading.get(player_index)


# The customer this player is welcoming at the host stand, or null.
func greeting(player_index: int) -> Customer:
	return _greeting.get(player_index)


# First in line, standing at the host stand (not still walking up), or null.
func next_to_seat() -> Customer:
	for customer in _queue:
		if customer.state == Customer.State.WAITING_TO_BE_SEATED and not customer.is_walking() and not customer in _busy:
			return customer
	return null


# Customers waiting for a bill that nobody has printed for them yet. Not one
# already paying (still WANTS_BILL while they say goodbye, or while Stitches
# wipes his place): a bill printed for them would have nobody to go to.
func bills_to_print() -> int:
	var wanted := 0
	for child in get_children():
		if child is Customer and child.state == Customer.State.WANTS_BILL and not child in _busy:
			wanted += 1
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		if node is Player and node.held_item is Receipt:
			wanted -= (node.held_item as Receipt).count
	return wanted


func _on_order_counter_used(_station: Station, player_index: int) -> void:
	if _writing_letter:
		return
	var holder := Player.find(get_tree(), player_index)
	if holder != null and holder.held_item is Receipt and bills_to_print() < 0:
		_put_back_bills(holder)  # More bills in hand than anyone's waiting for (before the bell).
		return
	if DayCycle.is_after_hours() and day_manager != null:
		if not day_manager.start_next_day():
			day_manager.open_summary()
		return
	if day_manager != null and day_manager.bell_ready():
		if day_manager.ring_bell():
			bell.ring()
		return
	var player := Player.find(get_tree(), player_index)
	if player == null or player.held_item != null:
		return
	var bills := bills_to_print()
	if bills > 0:  # Every bill that is waiting, in one go.
		player.set_held_item(Receipt.new(bills))
		GameEvents.announce("%s printed the bill." % Accounts.name_of(player_index) if bills == 1 else "%s printed %d bills." % [Accounts.name_of(player_index), bills])
		return
	var next := next_to_seat()
	if next != null:
		_greet(player, next, order_counter.interactable)
		return
	if not Redemption.letter_targets().is_empty():
		_writing_letter = true
		await _write_letter(player)
		_writing_letter = false
		return
	GameEvents.announce("Nobody is waiting to be seated.")


# Bills nobody is waiting for any more go back on the host stand's spike.
func _put_back_bills(player: Player) -> void:
	var receipt := player.held_item as Receipt
	var spare := mini(-bills_to_print(), receipt.count)
	if spare >= receipt.count:
		player.set_held_item(null)
	else:
		receipt.count -= spare
		player.set_held_item(receipt)
	GameEvents.announce("%s put the spare bill away." % Accounts.name_of(player.player_index) if spare == 1 else "%s put %d spare bills away." % [Accounts.name_of(player.player_index), spare])


# Step 1: `player` welcomes `customer` at the host stand (a regular says their
# greeting and so on in a dialogue box), then they follow the player to a table.
func _greet(player: Player, customer: Customer, lock_target: Interactable) -> void:
	if _greeting.has(player.player_index):
		return  # One at a time: still welcoming someone (an extra press at the host stand).
	if _leading.has(player.player_index):
		GameEvents.announce("Seat %s first!" % _who(_leading[player.player_index]))
		return
	_greeting[player.player_index] = customer
	_busy.append(customer)
	var seating := {}
	if customer.is_regular():
		seating = await _regular_greets(player, customer, lock_target)
	else:
		customer.last_chef = Accounts.id_of(player.player_index)
		var hello := TownsfolkTalk.arrival(customer.townsfolk_id, customer.last_chef) if _has_talk(customer) else ""
		if customer.is_critic and _has_talk(customer):
			hello = TownsfolkTalk.fill(String(TownsfolkTalk.talk_of(customer.townsfolk_id).get("critic", {}).get("arrival", hello)), TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef))
		_after_townsfolk_line(customer)
		if hello.is_empty():
			hello = _townsfolk_line(customer, "host_stand")
		var welcome := StageFlow.welcome_line(customer.townsfolk_id) if customer.is_townsfolk() else ""
		if not welcome.is_empty():  # First time in since a stage was built (StageFlow): that instead.
			hello = StageFlow.fill(TownsfolkTalk.fill(welcome, TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef)), Accounts.name_of(player.player_index))
		if customer.is_townsfolk():
			StageFlow.mark_welcomed(customer.townsfolk_id)
		await _talk_at(player, customer, hello, &"", _at_counter(player, customer), order_chat_zoom, lock_target)
		if is_instance_valid(customer) and customer.partner == null and not customer.is_critic and customer.visitor.is_empty():
			var wish := SeatingWishes.pick(_free_seat_kinds(customer))
			if not wish.is_empty():  # "Could I sit in a booth?"
				customer.seat_wish = wish
				await _talk_at(player, customer, SeatingWishes.ask_line(wish), &"", _at_counter(player, customer), order_chat_zoom, lock_target)
				GameEvents.announce(SeatingWishes.announce_text(customer.display_name, wish))
	_busy.erase(customer)
	_greeting.erase(player.player_index)
	if not is_instance_valid(customer) or customer.state != Customer.State.WAITING_TO_BE_SEATED:
		return  # Sent home meanwhile (closing, or the debug panel).
	_queue.erase(customer)
	if _pair_next.get("leader") == customer:
		_pair_in = -1.0
		_partner_walks_in()  # Their friend is right behind them.
	var partner := customer.partner
	if seating.get("seats_self", false) and partner == null and _seat_self(customer, float(seating.get("walk_speed", 1.0))):
		_move_queue_forward()
		return
	if is_instance_valid(partner) and partner.is_walking():
		_lock_player(player, _at_counter(player, customer), order_chat_zoom, lock_target, customer)
		var wait := PARTNER_WAIT
		var front := _queue_spot(0)
		while is_instance_valid(partner) and partner.state in [Customer.State.ARRIVING, Customer.State.WAITING_TO_BE_SEATED] and partner.is_walking() \
				and partner.global_position.distance_to(front) > PARTNER_NEAR and wait > 0.0:
			await get_tree().create_timer(0.25).timeout  # Still coming in the door.
			wait -= 0.25
		if is_instance_valid(partner) and partner.is_walking() and partner.global_position.distance_to(front) <= PARTNER_NEAR:
			var here: Array[Vector3] = [partner.global_position]
			partner.walk_to(here, Customer.State.WAITING_TO_BE_SEATED)  # Stops by their friend rather than in line behind.
			await get_tree().physics_frame
			await get_tree().physics_frame
		_unlock_player(player)
	if not is_instance_valid(customer) or customer.state != Customer.State.WAITING_TO_BE_SEATED:
		return  # Sent home meanwhile.
	_leading[player.player_index] = customer
	customer.follow(player)
	if is_instance_valid(partner) and partner in _queue and partner.state == Customer.State.WAITING_TO_BE_SEATED and not partner in _busy:
		await _greet_partner(player, customer, partner, lock_target)
	_move_queue_forward()
	var together: bool = _leading_partner.get(player.player_index) == partner and partner != null
	if together and seating.get("seats_self", false) and _seat_pair_self(player.player_index, float(seating.get("walk_speed", 1.0))):
		return  # "I'll find my own table": the two of them do.
	if together:
		GameEvents.announce("Lead %s and %s to a clean table for two." % [_who(customer), _who(partner)])
	else:
		GameEvents.announce("Lead %s to a clean table." % _who(customer))


# The friend in with `customer` (RegularPairs): their own hello at the host
# stand, then what the two say together, and they follow along too.
func _greet_partner(player: Player, customer: Customer, partner: Customer, lock_target: Interactable) -> void:
	_busy.append(partner)
	await _regular_greets(player, partner, lock_target)
	var duo := RegularPairs.duo(customer.regular_id, partner.regular_id, "greeting")
	if not duo.is_empty():
		await _say_regular_duo(player, customer, partner, duo, _at_counter(player, partner), lock_target)
	_busy.erase(partner)
	if not is_instance_valid(partner) or partner.state != Customer.State.WAITING_TO_BE_SEATED:
		return
	if not is_instance_valid(customer) or customer.state != Customer.State.FOLLOWING:
		return  # Sent home meanwhile.
	_queue.erase(partner)
	_leading_partner[player.player_index] = partner
	partner.follow(player)


# A duo between two regulars (RegularPairs): each says their part, in one box.
func _say_regular_duo(player: Player, a: Customer, b: Customer, duo: Dictionary, look_from: Vector3, lock_target: Interactable) -> void:
	RegularPairs.heard(a.regular_id, b.regular_id, duo)
	a.talking = true
	b.talking = true
	_lock_player(player, look_from, order_chat_zoom, lock_target, a)
	var box := _open_box(player, a)
	for beat in duo.get("beats", []):
		if beat.has("narration"):
			await box.tell("", String(beat["narration"]))
			continue
		var who: Customer = a if String(beat.get("who", "")) == a.regular_id else b
		if not is_instance_valid(who):
			continue
		var context := _visit_context(who, Accounts.id_of(player.player_index))
		await _say(box, who, DialoguePicker.fill(String(beat.get("text", "")), context))
	box.close()
	_unlock_player(player)
	if is_instance_valid(a):
		a.talking = false
	if is_instance_valid(b):
		b.talking = false


# A regular at the host stand, all in one dialogue box: first the greeting they
# walked in with, then (the first time) learning this chef's name, what they
# think of the restaurant's name, anything they've heard about you from a
# friend (gossip, once), and which table they'd like (their "seating" line,
# which it returns: it can name a "table" spot, or say they "seats_self").
func _regular_greets(player: Player, customer: Customer, lock_target: Interactable) -> Dictionary:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var chef_id := Accounts.id_of(player.player_index)
	_lock_player(player, _at_counter(player, customer), order_chat_zoom, lock_target, customer)
	customer.talking = true
	var box := _open_box(player, customer)
	var arrival := RegularMemory.say(record, "arrival", _visit_context(customer, chef_id))  # e.g. Mabel rings her bell.
	if not arrival.is_empty():
		await box.tell("", arrival)
	if not customer.greeting_line.is_empty():
		await _say(box, customer, customer.greeting_line, customer.greeting_emotion)
	if customer.greeting_introduces and not record["introduced"]:
		record["introduced"] = true
		customer.display_name = record["name"]
		GameEvents.announce("You met %s!" % record["name"])

	# The first time they're close enough, they learn this chef's name (Cheddar
	# also picks a nickname). Plays once per chef.
	var name_line := RegularMemory.pick_line(record, "learn_name", _visit_context(customer, chef_id))
	if name_line.has("choices"):
		await _converse(box, player, customer, name_line)
	elif not name_line.is_empty():
		var text := DialoguePicker.fill(name_line["text"], _visit_context(customer, chef_id))
		await _say(box, customer, text, Conversation.emotion_of(name_line))
		_after_line(customer, name_line, chef_id)

	# The first visit after the restaurant is named (or renamed), they say what they think of the name.
	var context_now := _visit_context(customer, chef_id)
	var restaurant_line := RegularMemory.pick_line(record, "restaurant_name", context_now)
	if not restaurant_line.is_empty():
		var text := DialoguePicker.fill(restaurant_line["text"], context_now)
		await _say(box, customer, text, Conversation.emotion_of(restaurant_line))
		record["restaurant_name_heard"] = GameState.restaurant_name
	elif int(record["times_visited"]) == 0:
		record["restaurant_name_heard"] = GameState.restaurant_name  # First visit: this name is just the name.

	# The first time in since a stage was built: what they think of the new place (StageFlow).
	var welcome := StageFlow.welcome_line(customer.regular_id)
	if not welcome.is_empty():
		var welcome_text := StageFlow.fill(DialoguePicker.fill(welcome, _visit_context(customer, chef_id)), Accounts.name_of(player.player_index))
		await _say(box, customer, welcome_text, &"happy")
	StageFlow.mark_welcomed(customer.regular_id)

	# What's new since they were last in: a star, a dish, some decor (SinceLastVisit).
	var noticed := SinceLastVisit.notice(record, not welcome.is_empty())
	if not noticed.is_empty():
		await _say(box, customer, DialoguePicker.fill(noticed, _visit_context(customer, chef_id)), &"happy")

	# Something a friend told them about you since last time.
	var gossip := Gossip.take_next(record)
	if not gossip.is_empty():
		var gossip_context := Gossip.context(gossip)
		var gossip_line := RegularMemory.pick_line(record, "gossip", _visit_context(customer, chef_id, gossip_context))
		if gossip_line.has("choices"):
			await _converse(box, player, customer, gossip_line, gossip_context)
		elif not gossip_line.is_empty():
			var text := DialoguePicker.fill(gossip_line["text"], _visit_context(customer, chef_id, gossip_context))
			await _say(box, customer, text, Conversation.emotion_of(gossip_line))

	# Where they'd like to sit (e.g. Stitches and the corner table).
	var seating := RegularMemory.pick_line(record, "seating", _visit_context(customer, chef_id))
	customer.wanted_table = seating.get("table", record.get("usual_table", ""))
	customer.seat_note = DialoguePicker.fill(seating.get("on_sit", ""), _visit_context(customer, chef_id))
	# A line marked "seated" is said at the table instead (see _seated_line).
	customer.seated_line_pending = seating.get("seated", false)
	for spot in _booked:  # They booked a table: that's the one they want.
		if _booked[spot] == customer.regular_id:
			customer.wanted_table = spot
	if not customer.seated_line_pending:
		await _say_line(box, customer, seating, _visit_context(customer, chef_id))
	box.close()
	customer.talking = false
	_unlock_player(player)
	return seating


# --- Seating -------------------------------------------------------------------

# Every table with chairs.
# Each table asks this manager whether the customer being led can sit there,
# and tells it when they're seated. Safe to call again.
func _wire_tables() -> void:
	for table in _tables():
		table.seating_prompt = _table_prompt
		if not table.seat_requested.is_connected(_on_table_seat_requested):
			table.seat_requested.connect(_on_table_seat_requested)


func _tables() -> Array[DiningTable]:
	var tables: Array[DiningTable] = []
	for node in get_tree().get_nodes_in_group(SEAT_GROUP):
		var seat := node as Seat
		if seat != null and seat.table != null and not seat.table in tables:
			tables.append(seat.table)
	return tables


# A table's prompt for a player leading someone: "Seat Mabel here" if it's
# clean with a free chair, else "" (and the table offers its own chores).
func _table_prompt(player_index: int, table: DiningTable) -> String:
	var customer: Customer = _leading.get(player_index)
	if customer == null or not table.is_clean() or _free_seat_at(table) == null or _reserved_for_other(table, customer):
		return ""
	var partner: Customer = _leading_partner.get(player_index)
	if is_instance_valid(partner) and partner.state == Customer.State.FOLLOWING:
		if _free_seats_at(table) < 2:
			return ""
		return "Seat %s and %s here" % [customer.display_name, partner.display_name]
	if not customer.seat_wish.is_empty() and customer.seat_wish == table.seat_kind:
		return SeatingWishes.seat_prompt(customer.display_name, customer.seat_wish)  # What they asked for.
	return "Seat %s here" % customer.display_name


# The kinds of seat (DiningTable.seat_kind) with a clean, free table for
# `customer` right now: what they could ask for (SeatingWishes).
func _free_seat_kinds(customer: Customer) -> Array:
	var kinds := []
	for table in _tables():
		if table.is_clean() and _free_seat_at(table) != null and not _reserved_for_other(table, customer) and not Rooftop.is_up(table.global_position) and not table.seat_kind in kinds:
			kinds.append(table.seat_kind)
	return kinds


# Step 2: the leading player picked `table`: the customer sits there. A regular
# who wanted that spot is pleased; townsfolk say something about it.
func _on_table_seat_requested(table: DiningTable, player_index: int) -> void:
	var customer: Customer = _leading.get(player_index)
	var seat := _free_seat_at(table)
	if customer == null or seat == null:
		return
	var partner: Customer = _leading_partner.get(player_index)
	if is_instance_valid(partner) and partner.state == Customer.State.FOLLOWING and _free_seats_at(table) < 2:
		return  # Not room for both.
	_leading.erase(player_index)
	_leading_partner.erase(player_index)
	_seat_owners[seat] = customer
	customer.last_chef = Accounts.id_of(player_index)
	customer.sit_at(seat)
	_on_seated(customer, table)
	if is_instance_valid(partner) and partner.state == Customer.State.FOLLOWING:
		var other := _free_seat_at(table)
		if other != null:
			_seat_owners[other] = partner
			partner.last_chef = customer.last_chef
			partner.sit_at(other)
			_on_seated(partner, table)


# A regular whose seating line "seats_self" walks to a table on their own: the
# one they asked for if it's free, else any free one. False if there's none
# (then they're led as usual).
func _seat_self(customer: Customer, speed_factor: float) -> bool:
	var seats := _free_seats().filter(func(s): return not Rooftop.is_up(s.global_position) and (s.table == null or not _reserved_for_other(s.table, customer)))
	if seats.is_empty():
		return false
	var wanted := seats.filter(func(s): return s.table != null and s.table.spot == customer.wanted_table)
	var seat: Seat = wanted[0] if not wanted.is_empty() else seats.pick_random()
	_seat_owners[seat] = customer
	var approach := seat.approach_point.global_position
	var path := _routes().route(customer.global_position, approach)  # Round the tables...
	path.append(seat.seat_point.global_position)                      # ...and sit.
	customer.seat_self(seat, path, speed_factor)
	_on_seated(customer, seat.table)
	return true


# A pair whose first friend "seats_self" (RegularPairs): both walk off to a
# table with two free chairs, the one they asked for if it has room. False if
# there's none (then the chef leads them as usual).
func _seat_pair_self(player_index: int, speed_factor: float) -> bool:
	var customer: Customer = _leading.get(player_index)
	var partner: Customer = _leading_partner.get(player_index)
	if customer == null or partner == null:
		return false
	var tables := _tables().filter(func(t): return t.is_clean() and _free_seats_at(t) >= 2 and not _reserved_for_other(t, customer) and not Rooftop.is_up(t.global_position))
	if tables.is_empty():
		return false
	var wanted := tables.filter(func(t): return t.spot == customer.wanted_table)
	var table: DiningTable = wanted[0] if not wanted.is_empty() else tables.pick_random()
	_leading.erase(player_index)
	_leading_partner.erase(player_index)
	for who: Customer in [customer, partner]:
		var seat := _free_seat_at(table)
		_seat_owners[seat] = who
		var path := _routes().route(who.global_position, seat.approach_point.global_position)
		path.append(seat.seat_point.global_position)
		who.leader = null
		who.seat_self(seat, path, speed_factor)
		_on_seated(who, table)
	return true


# Someone is on their way to a chair at `table`. A regular remembers it (for
# lines like Stitches trying a middle table), is pleased if it's the one they
# wanted, and may do something as they sit; townsfolk say something about it.
func _on_seated(customer: Customer, table: DiningTable) -> void:
	if customer.is_regular() and customer.regular_id in _booked.values():
		if _booked.get(table.spot, "") == customer.regular_id:  # At the table they booked.
			customer.booked = true
			customer.visit_mood += TableBookings.visit_mood()
			var own := RegularMemory.voice(customer.regular_id, "booked_seat")  # Their own words, if they have some.
			if own.is_empty():
				GameEvents.announce(String(TableBookings.data().get("seated_line", "{name}'s table was ready.")).format({ "name": customer.display_name }))
			else:
				GameEvents.announce(String(TableBookings.data().get("voiced_seated", "{name}: \"{line}\"")).format({ "name": customer.display_name, "line": own }))
		_unbook(customer.regular_id)
	if customer.is_regular():
		var record: Dictionary = GameState.regulars[customer.regular_id]
		record["last_table"] = table.spot
		if not customer.wanted_table.is_empty() and customer.wanted_table == table.spot:
			customer.emote(&"happy")
			GameEvents.announce("%s got the %s table." % [customer.display_name, table.spot])
		if not customer.seat_note.is_empty():
			GameEvents.announce(customer.seat_note)
	elif not customer.seat_wish.is_empty() and customer.seat_wish == table.seat_kind:  # Just where they asked to sit.
		customer.seat_wish_met = true
		customer.visit_mood += SeatingWishes.visit_mood()
		customer.emote(&"happy")
		customer.say(SeatingWishes.pleased_line(customer.seat_wish))
	else:
		var new_seat := TownsfolkSpecials.new_seat(customer.townsfolk_id, table.spot) if _has_talk(customer) else ""
		customer.say(new_seat if not new_seat.is_empty() else _townsfolk_line(customer, "seated"))
	GameEvents.announce("%s sat down. Take their drink order!" % _who(customer).capitalize())


# --- Reels (see ReelDirector) ----------------------------------------------------

# Someone already at `spot`'s table, partway through a long meal.
func reel_extra(species: Dictionary, dish: Dictionary, spot: String) -> Customer:
	return reel_extra_at(species, dish, _reel_seat(spot))


# A party guest (PartyRoom): a regular or someone from town ({ regular } or
# { townsfolk }), outside the front door, having the set menu's `dish`. Served
# like anyone; the party room seats them and settles up. Null if they're unknown.
func party_guest(guest: Dictionary, dish: Dictionary) -> Customer:
	var customer: Customer = CUSTOMER_SCENE.instantiate()
	if guest.has("regular") and GameState.regulars.has(guest["regular"]):
		_setup_regular(customer, GameState.regulars[guest["regular"]])
	else:
		var person: Array = GameData.townsfolk.filter(func(p): return p["id"] == guest.get("townsfolk", ""))
		if person.is_empty():
			customer.free()
			return null
		_setup_townsfolk(customer, person[0])
	customer.dish = dish
	customer.eat_duration = float(GameData.service.get("walk_in_eating_seconds", 20))
	add_child(customer)
	customer.global_position = spawn_point.global_position
	customer.reset_physics_interpolation()
	customer.interactable.interacted.connect(_on_customer_interacted.bind(customer))
	return customer


# Someone already in `seat`, partway through a long meal.
func reel_extra_at(species: Dictionary, dish: Dictionary, seat: Seat) -> Customer:
	var customer: Customer = CUSTOMER_SCENE.instantiate()
	customer.setup(species, dish, null)
	customer.eat_duration = REEL_EXTRA_MEAL_SECONDS
	customer.quiet = true
	add_child(customer)
	_seat_owners[seat] = customer
	customer.seat = seat
	customer.global_position = seat.seat_point.global_position
	customer.rotation.y = seat.global_rotation.y
	customer.reset_physics_interpolation()
	customer.serve(1.0)
	return customer


# A regular comes in the front door and walks to `spot`'s table by themselves.
var reel_served_line: Dictionary = {}  # A reel's pick for the next regular's served line (ReelService), used once.
var reel_cake_line: Dictionary = {}  # A reel's pick for the next birthday_cake line (ReelService), used once.


func reel_walk_in(regular_id: String, spot: String, seated := false, played := false) -> Customer:
	var customer: Customer = CUSTOMER_SCENE.instantiate()
	_setup_regular(customer, GameState.regulars[regular_id])
	add_child(customer)
	customer.global_position = spawn_point.global_position
	customer.reset_physics_interpolation()
	if played:  # Played like any visit (a reel's "serve" job).
		customer.interactable.interacted.connect(_on_customer_interacted.bind(customer))
		customer.finished_eating.connect(_on_customer_finished_eating)
		customer.getting_going.connect(_on_customer_getting_going)
		customer.state_changed.connect(_on_customer_state_changed)
	var seat := _reel_seat(spot)
	_seat_owners[seat] = customer
	if seated:  # Already at the table as the reel starts: just sits down.
		customer.global_position = seat.approach_point.global_position
		customer.reset_physics_interpolation()
		var sit: Array[Vector3] = [seat.seat_point.global_position]
		customer.seat_self(seat, sit)
		return customer
	var door := door_point.global_position
	var approach := seat.approach_point.global_position
	var path := _routes().through(customer.global_position, [door, approach])  # In and round the tables...
	path.append(seat.seat_point.global_position)                               # ...and sit.
	customer.seat_self(seat, path)
	return customer


# A regular comes in like any visit: through the door to the host stand, to be
# greeted and seated by the chef (a reel's "service" beat plays the rest).
func reel_arrive(regular_id: String) -> Customer:
	_spawn({ "index": -1, "regular": GameState.regulars[regular_id] }, false)
	return _queue.back()


# Someone from town walks in like any walk-in and joins the line at the host stand.
func reel_arrive_walk_in() -> void:
	_spawn({ "index": -1, "regular": {} }, false)


# The free chair at `spot`'s table nearest the door.
func _reel_seat(spot: String) -> Seat:
	var seats := _free_seats().filter(func(s): return s.table != null and s.table.spot == spot)
	var door := door_point.global_position
	seats.sort_custom(func(a, b): return a.global_position.distance_to(door) < b.global_position.distance_to(door))
	return seats[0]


# `customer` says `line` to `player`, with its replies if it has any. The
# director answers through reel_box.
func reel_talk(player: Player, customer: Customer, line: Dictionary) -> void:
	_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
	customer.talking = true
	reel_box = _open_box(player, customer)
	if line.has("choices"):
		customer.order_line = await _converse(reel_box, player, customer, line)
	else:
		await _say_line(reel_box, customer, line, _visit_context(customer, Accounts.id_of(player.player_index)))
	reel_box.close()
	reel_box = null
	customer.talking = false
	_unlock_player(player)


# They've ordered `dish`.
func reel_order(customer: Customer, dish: Dictionary) -> Order:
	customer.dish = dish
	customer.place_order()
	return order_board.add_order(customer)


# `player` puts `plate` down in front of them.
func reel_serve(player: Player, customer: Customer, plate: CookedDish) -> void:
	player.set_held_item(null)
	order_board.remove_order(plate.order)
	customer.served_by_account = Accounts.id_of(player.player_index)
	customer.serve(plate.quality, plate)
	_pop_serve(customer)


# A free chair at `table`, or null.
func _free_seat_at(table: DiningTable) -> Seat:
	for seat in _free_seats():
		if seat.table == table:
			return seat
	return null


# How many chairs at `table` are free (a pair needs two, RegularPairs).
func _free_seats_at(table: DiningTable) -> int:
	return _free_seats().filter(func(seat): return seat.table == table).size()


# --- Drinks --------------------------------------------------------------------

# Step 3: they say what they'd like to drink, in a dialogue box. A regular
# uses their "drink_order" lines; townsfolk a line from data/service.json.
func _take_drink_order(player: Player, customer: Customer) -> void:
	_busy.append(customer)
	var drink := _choose_drink(customer)
	if customer.is_regular():
		drink = await _regular_orders_drink(player, customer, drink)
	else:
		customer.last_chef = Accounts.id_of(player.player_index)
		var asked := ""
		if _has_talk(customer):
			var order := TownsfolkTalk.drink_order(customer.townsfolk_id, customer.last_chef)
			drink = order["drink"]
			asked = order["text"]
		if asked.is_empty():
			asked = _townsfolk_line(customer, "drink_order", { "drink": drink.get("name", "drink") })
		await _talk(player, customer, asked, &"")
	_busy.erase(customer)
	if not is_instance_valid(customer) or customer.state != Customer.State.WAITING_DRINK_ORDER:
		return  # Sent home meanwhile.
	customer.order_drink(drink)
	if customer.drink_secret:
		GameEvents.announce("%s would like the usual." % _who(customer).capitalize())
	else:
		GameEvents.announce("%s would like %s." % [_who(customer).capitalize(), _a(drink.get("name", "a drink"))])


# A regular's drink order, in a dialogue box: one of their "drink_order" lines.
# `rolled` is what they'd usually have today (see _choose_drink): lines marked
# "wants_favorite" go with it if there are any. A line's "drink" says what they
# order (see _line_drink); "pick" has the chef choose from the drinks menu.
# Returns the drink they ordered.
func _regular_orders_drink(player: Player, customer: Customer, rolled: Dictionary) -> Dictionary:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var context := _visit_context(customer, Accounts.id_of(player.player_index), {
		"wants_favorite": rolled.get("id", "") == _favorite_drink_of(record),
	})
	var line := RegularMemory.pick_line(record, "drink_order", context)
	if line.is_empty():
		context["wants_favorite"] = not context["wants_favorite"]
		line = RegularMemory.pick_line(record, "drink_order", context)
	var seated := _seated_line(customer, Accounts.id_of(player.player_index))
	if line.is_empty() and seated.is_empty():
		return rolled
	var drink := rolled
	_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
	customer.talking = true
	var box := _open_box(player, customer)
	if not seated.is_empty():
		await _say_line(box, customer, seated, seated["context"])
	if line.is_empty():
		box.close()
		customer.talking = false
		_unlock_player(player)
		return rolled
	if line.get("drink", "") == "pick":  # "Surprise me!": the chef picks.
		var question := DialoguePicker.fill(line["text"], context)
		customer.say(question)
		customer.emote(Conversation.emotion_of(line))
		var menu := GameData.drink_menu()
		drink = menu[await box.ask(customer.display_name, question, menu.map(func(d): return d["name"]), Conversation.emotion_of(line))]
	else:
		drink = _line_drink(line.get("drink", ""), record, rolled)
		context["drink"] = drink.get("name", "")
		await _say_line(box, customer, line, context)
	customer.drink_secret = line.get("secret", false)
	customer.surprise_meal = line.get("surprise_meal", false)
	box.close()
	customer.talking = false
	_unlock_player(player)
	return drink


# A seating line marked "seated" (Zakk's and Evaroo's) waits until a chef first
# comes to their table, then is picked knowing which table they got
# ("seated_at") and said before the drink order. {} if there's none. Its
# "context" is what to fill it in with.
func _seated_line(customer: Customer, chef_id: String) -> Dictionary:
	if not customer.seated_line_pending or customer.seat == null or customer.seat.table == null:
		return {}
	customer.seated_line_pending = false
	var context := _visit_context(customer, chef_id, { "seated_at": customer.seat.table.spot })
	var line := RegularMemory.pick_line(GameState.regulars[customer.regular_id], "seating", context)
	if not line.get("seated", false):
		return {}
	line = line.duplicate()
	line["context"] = context
	return line


# What a drink_order line's "drink" means for this regular:
#   "" (none): `rolled`, what they'd usually have today.
#   "favorite": their favorite_drink, or favorite_drink_fallback until it's unlocked.
#   "other": anything else unlocked (not water).
#   "bold_soda": an unlocked soda tagged "bold", else any unlocked soda.
#   a drink id: that drink, or their favorite if it isn't unlocked.
func _line_drink(ref: String, record: Dictionary, rolled: Dictionary) -> Dictionary:
	match ref:
		"":
			return rolled
		"favorite":
			var favorite := _favorite_drink_of(record)
			return GameData.get_drink(favorite) if not favorite.is_empty() else rolled
		"other":
			var others := GameData.drink_menu().filter(func(d): return d["id"] != _favorite_drink_of(record) and d["id"] != "water")
			return others.pick_random() if not others.is_empty() else rolled
		"bold_soda":
			var sodas := GameData.drink_menu().filter(func(d): return d.get("type", "") == "soda")
			var bold := sodas.filter(func(d): return "bold" in d.get("tags", []))
			if not bold.is_empty():
				return bold.pick_random()
			return sodas.pick_random() if not sodas.is_empty() else rolled
	return GameData.get_drink(ref) if GameData.is_unlocked(ref) else _line_drink("favorite", record, rolled)


# A regular's favorite drink id if it's on the menu, else what they have until
# it is (favorite_drink_fallback, e.g. Cheddar's Koala-Cola), else "".
func _favorite_drink_of(record: Dictionary) -> String:
	for id in [record.get("favorite_drink", ""), record.get("favorite_drink_fallback", "")]:
		if not id.is_empty() and GameData.is_unlocked(id):
			return id
	return ""


# What they'll drink: a regular has their favorite most of the time, else
# something else they can have; townsfolk anything unlocked.
func _choose_drink(customer: Customer) -> Dictionary:
	if customer.is_townsfolk():
		return Townsfolk.choose(GameData.get_townsfolk(customer.townsfolk_id), "favorite_drink", GameData.drink_menu(), GameData.random_drink())
	if not customer.is_regular():
		return GameData.random_drink()
	var favorite := _favorite_drink_of(GameState.regulars[customer.regular_id])
	if not favorite.is_empty() and randf() < float(GameData.drink_settings.get("regular_favorite_chance", 0.7)):
		return GameData.get_drink(favorite)
	var others := GameData.drink_menu().filter(func(d): return d["id"] != favorite and d["id"] != "water")
	return others.pick_random() if not others.is_empty() else GameData.get_drink("water")


# Step 4: `player` brings them `item`. The one they ordered pleases them; a
# regular's favorite adds a little friendship (favorite_relationship_bonus in
# data/drink_kitchen.json). Any drink is accepted.
func _give_drink(player: Player, customer: Customer, item: Drink) -> void:
	_busy.append(customer)
	player.set_held_item(null)
	customer.serve_drink(item.drink, item.quality)
	var right := customer.got_the_drink_they_ordered()
	GameEvents.announce("%s brought %s %s." % [Accounts.name_of(player.player_index), _who(customer), _a(item.display_name())])
	if customer.is_regular():
		var record: Dictionary = GameState.regulars[customer.regular_id]
		var favorite: bool = item.id() == record.get("favorite_drink", "")
		if favorite:
			var before: int = record["relationship"]
			RegularMemory.change_relationship(record, int(GameData.drink_settings.get("favorite_relationship_bonus", 1)))
			_announce_change(record, before, "favorite drink")
		var context := _visit_context(customer, Accounts.id_of(player.player_index), {
			"drink": item.display_name(),
			"right_drink": right,
			"served_favorite_drink": favorite,
			"served_drink": item.id(),
			"served_drink_type": item.drink.get("type", ""),
		})
		var line := RegularMemory.pick_line(record, "drink_served", context)
		if not line.is_empty():
			customer.talking = true
			_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
			var box := _open_box(player, customer)
			await _say_line(box, customer, line, context)
			box.close()
			_unlock_player(player)
			customer.talking = false
		if Conversation.emotion_of(line) == &"":
			customer.emote(&"happy" if right else &"neutral")
	else:
		customer.last_chef = Accounts.id_of(player.player_index)
		await _talk(player, customer, _townsfolk_line(customer, "drink_served" if right else "wrong_drink"), &"happy" if right else &"neutral")
	_busy.erase(customer)


# "a Coffee", "an Apple Cider".
func _a(thing: String) -> String:
	return ("an %s" if thing.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a %s") % thing


# `customer` says one line to `player` in a dialogue box, with the player held
# at the table (camera zoomed by `zoom`, or order_chat_zoom) and the meal's
# timers paused. Nothing for an empty line.
func _talk(player: Player, customer: Customer, text: String, emotion: StringName, zoom: CameraZoomSettings = null) -> void:
	await _talk_at(player, customer, text, emotion, _at_table(customer), zoom if zoom != null else order_chat_zoom, customer.interactable)


# The same anywhere: looking at `point`, with presses stuck to `lock_target`.
func _talk_at(player: Player, customer: Customer, text: String, emotion: StringName, point: Vector3, zoom: CameraZoomSettings, lock_target: Interactable) -> void:
	if text.is_empty():
		return
	customer.talking = true
	_lock_player(player, point, zoom, lock_target, customer)
	var box := _open_box(player, customer)
	await _say(box, customer, text, emotion)
	box.close()
	_unlock_player(player)
	customer.talking = false


# --- Food ----------------------------------------------------------------------

# Step 5: the food order, at the table. A regular has their ordering
# conversation; townsfolk say what they want. The ticket goes in the player's
# pocket for the TicketWheel.
func _take_food_order(player: Player, customer: Customer) -> void:
	if TicketWheel.is_full(get_tree()):
		GameEvents.announce("The ticket wheel is full! Finish an order first.")
		return
	_busy.append(customer)
	var conversed := false
	if customer.is_regular():
		await _regular_orders(player, customer)  # May change what they order.
	elif _has_talk(customer) and customer.rare_item.is_empty():  # (One here for a rare find orders it.)
		conversed = await _townsfolk_orders(player, customer)  # So may this.
	customer.place_order()
	var order := order_board.add_order(customer)
	GameEvents.announce("%s took an order: %s wants %s." % [
		Accounts.name_of(player.player_index), customer.display_name, customer.dish.get("name", "?")])
	if not customer.is_regular() and not conversed:
		customer.last_chef = Accounts.id_of(player.player_index)
		await _talk(player, customer, _fan_line(customer) if not customer.rare_item.is_empty() else _townsfolk_line(customer, "food_order", { "dish": customer.dish.get("name", "special") }), &"")
	await TicketPopup.write(view_manager, player, order)
	_busy.erase(customer)


# What someone in for a rare find says ordering: their own rare_find line, or a placeholder.
func _fan_line(customer: Customer) -> String:
	var context := { "item": Pantry.item_name(customer.rare_item), "dish": customer.dish.get("name", "special") }
	var own := Townsfolk.line(customer.townsfolk_id, "rare_find", context, customer.last_chef) if customer.is_townsfolk() else ""
	if not own.is_empty():
		return own
	var lines: Array = RareFinds.settings().get("order_lines", [])
	return String(LineBag.pick("rare_find", lines)).format(context) if not lines.is_empty() else ""


# Whether this walk-in speaks through TownsfolkTalk.
func _has_talk(customer: Customer) -> bool:
	return customer.is_townsfolk() and TownsfolkTalk.has_talk(customer.townsfolk_id)


# A semi-regular's ordering conversation, in a dialogue box. One that's about
# their favorite dish has them order it. Returns whether they had one to have.
func _townsfolk_orders(player: Player, customer: Customer) -> bool:
	customer.last_chef = Accounts.id_of(player.player_index)
	var line := TownsfolkTalk.pick_order(customer.townsfolk_id, customer.last_chef)
	if line.is_empty():
		return false
	if line.get("fav", false):
		_order_dish(customer, GameData.get_dish(GameData.get_townsfolk(customer.townsfolk_id).get("favorite_dish", "")))
	_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
	customer.talking = true
	var box := _open_box(player, customer)
	await _townsfolk_converse(box, customer, line)
	box.close()
	customer.talking = false
	_unlock_player(player)
	return true


# A semi-regular's `line` with choices: the reply changes their mood this visit.
func _townsfolk_converse(box: ConversationBox, customer: Customer, line: Dictionary) -> void:
	var words := TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef, customer.dish, customer.drink)
	var opening := TownsfolkTalk.fill(line["text"], words)
	customer.say(opening)
	var choices := Conversation.choices_of(line)
	var options := choices.map(func(choice): return TownsfolkTalk.fill(choice["text"], words))
	var picked := await box.ask(customer.display_name, opening, options)
	var result := TownsfolkTalk.answer(customer.townsfolk_id, customer.last_chef, choices[picked])
	customer.visit_mood += result["mood"]
	var reply := TownsfolkTalk.fill(result["reply"], TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef, customer.dish, customer.drink))
	_react_to_reply(box.player_index, String(choices[picked].get("tone", "")), result["emotion"], signf(result["mood"]), choices[picked].get("crash_out", false))
	if not reply.is_empty():
		await _say(box, customer, reply, result["emotion"])
	if result.get("laugh_chain", false):
		await _laugh_chain(box, customer)


# A regular orders, in a dialogue box: usually the ordering conversation from
# their file, sometimes (once they trust you) "What do you recommend?" or
# "Surprise me" instead, where the player picks the dish. Lines without
# choices are just said.
func _regular_orders(player: Player, customer: Customer) -> void:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var chef_id := Accounts.id_of(player.player_index)
	_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
	customer.talking = true
	var box := _open_box(player, customer)
	var context := _visit_context(customer, chef_id)
	var line := {}
	var request := SmallRequests.pick(record, GameData.menu()) if not customer.surprise_meal else {}
	if not request.is_empty():  # "Could you make me something with cinnamon?"
		customer.order_line = await _ask_request(box, player, customer, request)
		box.close()
		customer.talking = false
		_unlock_player(player)
		return
	if customer.surprise_meal or GameState.force_pick_for_me or randf() < GameData.regular_settings.get("pick_for_me_chance", 0.35):
		line = RegularMemory.pick_line(record, "pick_for_me", context)
		if not line.is_empty():
			GameState.force_pick_for_me = false
	if line.is_empty():
		line = RegularMemory.pick_line(record, "order", context)
	if line.has("reactions"):
		customer.order_line = await _pick_for_me(box, player, customer, line)
	elif line.has("choices"):
		customer.order_line = await _converse(box, player, customer, line)
	elif not line.is_empty():
		customer.order_line = DialoguePicker.fill(line["text"], context)
		await _say(box, customer, customer.order_line, Conversation.emotion_of(line))
	box.close()
	customer.talking = false
	_unlock_player(player)


# Once a line has been said: its memory flags, whether they learned the chef's
# name, and whether it made two regulars friends.
func _after_line(customer: Customer, line: Dictionary, chef_id: String) -> void:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	if line.has("hides") and GameState.hidden_secret.is_empty() and customer.seat != null:
		# "I hid something in this restaurant": it's in their chair, to be found (Seat).
		GameState.hidden_secret = { "item": line["hides"], "seat": String(customer.seat.name), "by": record["id"], "found": false }
	if line.has("befriends") and Gossip.befriend(record["id"], line["befriends"]):
		GameEvents.announce("%s and %s are friends now!" % [record["name"], GameState.regulars[line["befriends"]]["name"]])
	if Conversation.apply_line(record, line, chef_id):
		customer.learned_name = true
		GameEvents.announce("%s learned %s's name!" % [record["name"], Accounts.get_account(chef_id).get("name", "your")])
		var nickname: String = record.get("nicknames", {}).get(chef_id, "")
		if not nickname.is_empty():
			GameEvents.announce("%s calls you \"%s\" now." % [record["name"], nickname])


# A dialogue box for `player` talking with `customer`, in that player's view.
func _open_box(player: Player, customer: Customer) -> ConversationBox:
	return ConversationBox.open(_view_of(player), player.player_index, customer.regular_id)


# `customer` says `text` in `box` feeling `emotion` (it shows over their
# head and colors their voice; &"" for nothing in particular).
func _say(box: ConversationBox, customer: Customer, text: String, emotion: StringName = &"") -> void:
	customer.say(text)
	customer.emote(emotion)
	await box.tell(customer.display_name, text, emotion)


# Say a whole `line` in `box`: its "before" beats, its text, then its "after"
# beats. A beat is { "text", "emotion" } said by them, or { "narration" } told
# without a speaker (e.g. "He slurps the pearls loudly on purpose.").
func _say_line(box: ConversationBox, customer: Customer, line: Dictionary, context: Dictionary) -> void:
	for beat in line.get("before", []):
		await _say_beat(box, customer, beat, context)
	if not String(line.get("text", "")).is_empty():
		await _say(box, customer, DialoguePicker.fill(line["text"], context), Conversation.emotion_of(line))
	for beat in line.get("after", []):
		await _say_beat(box, customer, beat, context)


func _say_beat(box: ConversationBox, customer: Customer, beat: Dictionary, context: Dictionary) -> void:
	if beat.has("narration"):
		await box.tell("", DialoguePicker.fill(beat["narration"], context))
	else:
		await _say(box, customer, DialoguePicker.fill(beat.get("text", ""), context), StringName(beat.get("emotion", "")))


# Run a conversation `line` (with choices) between `player` and `customer` in
# `box`. Returns what the customer said last. The line, or the chosen reply, can
# decide what they order, or change how other regulars feel (gossip). `extra`
# adds to what the line can mention (e.g. the gossip's quote).
func _converse(box: ConversationBox, player: Player, customer: Customer, line: Dictionary, extra: Dictionary = {}) -> String:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var chef_id := Accounts.id_of(player.player_index)
	_order_dish(customer, Conversation.dish_of(line, record))
	var context := _visit_context(customer, chef_id, extra)
	var opening := DialoguePicker.fill(line["text"], context)
	customer.say(opening)
	customer.emote(Conversation.emotion_of(line))

	var choices := Conversation.choices_of(line)
	var options := []
	for choice in choices:
		options.append(DialoguePicker.fill(choice["text"], context))
	var picked := await box.ask(customer.display_name, opening, options, Conversation.emotion_of(line))

	var before: int = record["relationship"]
	var others_before := {}
	for other_id in choices[picked].get("others", {}):
		others_before[other_id] = GameState.regulars.get(other_id, {}).get("relationship", 0)
	var result := Conversation.apply_choice(record, choices[picked], options[picked], chef_id)
	TownsfolkFriends.heard(customer.regular_id, chef_id, choices[picked].get("tone", ""), options[picked])
	_after_line(customer, line, chef_id)
	_order_dish(customer, Conversation.dish_of(choices[picked], record))
	context = _visit_context(customer, chef_id, extra)  # The reply can use a nickname just picked.
	_announce_change(record, before, choices[picked].get("tone", ""))
	for other_id in result["others"]:  # e.g. Mabel passes your apology on to Stitches.
		_announce_change(GameState.regulars[other_id], others_before[other_id], "")

	_react_to_reply(player.player_index, String(choices[picked].get("tone", "")), result["emotion"], signf(result["change"]))
	var reply := DialoguePicker.fill(result["reply"], context)
	if not reply.is_empty():
		await _say(box, customer, reply, result["emotion"])
	if choices[picked].has("then"):  # e.g. "Knock knock." -> "...Who's there?" and you finish the joke.
		return await _converse(box, player, customer, choices[picked]["then"], extra)
	return reply if not reply.is_empty() else opening


# The chef's face as the reply comes: pleased when a warm reply goes down well,
# hurt when a rude one lands badly, startled by an outburst (Amy crashing out).
# `went` is how it went: 1 better, -1 worse, 0 neither.
func _react_to_reply(player_index: int, tone: String, emotion: StringName, went: float, outburst := false) -> void:
	if outburst:
		ChefReactions.react(get_tree(), "outburst", player_index)
	elif tone == "warm" and (went > 0.0 or emotion in [&"happy", &"joyful", &"excited"]):
		ChefReactions.react(get_tree(), "warm_reply_liked", player_index)
	elif tone == "rude" and (went < 0.0 or emotion in [&"sad", &"angry"]):
		ChefReactions.react(get_tree(), "rude_reply_hurt", player_index)


# "What do you recommend?" / "Surprise me": the player picks a dish from the
# menu and the regular reacts to it (favorite, disliked, or anything else).
func _pick_for_me(box: ConversationBox, player: Player, customer: Customer, line: Dictionary) -> String:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var context := _visit_context(customer, Accounts.id_of(player.player_index))
	var question := DialoguePicker.fill(line["text"], context)
	customer.say(question)
	customer.emote(Conversation.emotion_of(line))
	var menu := GameData.menu()
	var picked := await box.ask(customer.display_name, question, menu.map(func(d): return d["name"]), Conversation.emotion_of(line))

	_order_dish(customer, menu[picked])
	context["dish"] = customer.dish.get("name", "")
	var before: int = record["relationship"]
	var result := Conversation.apply_dish_pick(record, line, customer.dish, context)
	_announce_change(record, before, "")
	var reply := DialoguePicker.fill(result["reply"], context)
	if not reply.is_empty():
		await _say(box, customer, reply, result["emotion"])
	return reply


# A small request (SmallRequests): they ask for something, the player picks a
# dish from the menu, and they say whether it fits. The payoff comes when it's
# served (_request_served).
func _ask_request(box: ConversationBox, player: Player, customer: Customer, request: Dictionary) -> String:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var context := _visit_context(customer, Accounts.id_of(player.player_index))
	var question := DialoguePicker.fill(String(request["text"]), context)
	customer.say(question)
	SmallRequests.asked(record, request)
	var menu := GameData.menu()
	var picked := await box.ask(customer.display_name, question, menu.map(func(d): return d["name"]))
	_order_dish(customer, menu[picked])
	customer.request = request
	var fits := SmallRequests.fits(request, customer.dish)
	context["dish"] = customer.dish.get("name", "")
	var reply := DialoguePicker.fill(String(request.get("hit" if fits else "miss", "")), context)
	if not reply.is_empty():
		await _say(box, customer, reply, &"happy" if fits else &"")
	return reply


# A dish that fits their small request came, and it's okay or better: their
# "served" line in place of the usual one, and they like you more. {} if not.
func _request_served(customer: Customer) -> Dictionary:
	if customer.request.is_empty() or customer.request_met or customer.served_quality < 0.5 or not SmallRequests.fits(customer.request, customer.dish):
		return {}
	var record: Dictionary = GameState.regulars[customer.regular_id]
	customer.request_met = true
	var before: int = record["relationship"]
	SmallRequests.met(record)
	_announce_change(record, before, "request")
	GameEvents.announce("%s got just what they asked for." % customer.display_name)
	var text := DialoguePicker.fill(String(customer.request.get("served", "")), _visit_context(customer, customer.served_by_account))
	return { "text": text, "emotion": &"joyful" } if not text.is_empty() else {}


# Change what the customer orders (ignored if `dish` is {}).
func _order_dish(customer: Customer, dish: Dictionary) -> void:
	if not dish.is_empty():
		customer.dish = dish


func _announce_change(record: Dictionary, before: int, tone: String) -> void:
	var after: int = record["relationship"]
	if after == before and tone.is_empty():
		return  # e.g. telling Stitches your name: nothing to report.
	var how := " (%s)" % tone if not tone.is_empty() else ""
	GameEvents.announce("%s%s: %+d -> %d (%s)" % [record["name"], how, after - before, after, RegularMemory.stage_name(record)])


# Where a dialogue box goes for this player: their own view (or the screen if
# there's no view manager, e.g. in tests).
func _view_of(player: Player) -> Control:
	return ConversationBox.parent_for(view_manager, player.player_index, self)


# Keep `player` in place for `seconds` with their camera zoomed in on `point`,
# their presses stuck to `lock_target` so they can't drift to something nearby.
func _hold_with_zoom(player: Player, point: Vector3, settings: CameraZoomSettings, seconds: float, lock_target: Interactable, talking_to: Customer = null) -> void:
	_lock_player(player, point, settings, lock_target, talking_to)
	await get_tree().create_timer(seconds, false).timeout
	_unlock_player(player)


# Talking with a customer (`talking_to`, or the one locked onto): the camera
# goes side on to the two of them instead (_talk_view).
func _lock_player(player: Player, point: Vector3, settings: CameraZoomSettings, lock_target: Interactable, talking_to: Customer = null) -> void:
	player.movement_locked = true
	player.interactor.lock_to(lock_target)
	var customer := talking_to
	if customer == null and lock_target != null:
		customer = lock_target.get_parent() as Customer
	if customer != null:  # Talking with someone: side on to the two of them.
		var view := _talk_view(player, customer, settings)
		point = view[0]
		settings = view[1]
	player.request_camera_focus(point, settings)


# [point, zoom] for a chef and a customer talking: the camera low, looking a
# little below their heads so they sit in the top of the view, over the dialogue
# box along the bottom. Of all the angles round the pair, the one that turns
# this player's camera least from where it is now, so it doesn't swing right
# round; whether the chef ends up on the left or the right doesn't matter. The
# angle must show the customer's face (within TALK_FACE_ANGLE of the way they
# face) and see the two of them apart (not within TALK_LINE_ANGLE of the line
# through them, where one hides the other), and the camera mustn't be in or
# behind a wall, the counter or furniture. If nothing meets all of that, the
# closest that misses the least.
func _talk_view(player: Player, customer: Customer, settings: CameraZoomSettings) -> Array:
	var between := customer.global_position - player.global_position
	between.y = 0.0
	if between.length() < 0.05:
		between = -customer.global_basis.z
	var line := between.normalized()
	var face := customer.global_basis.z
	face.y = 0.0
	face = face.normalized() if face.length() > 0.01 else -line
	var middle := (player.global_position + customer.global_position) * 0.5
	var look := middle + Vector3.UP * talk_look_height
	var zoom := CameraZoomSettings.new()
	zoom.duration = settings.duration if settings != null else 0.4
	zoom.pitch_degrees = talk_pitch_degrees
	zoom.distance = clampf(between.length() * 1.2 + talk_distance, talk_distance, talk_distance * 1.8)
	var rig := view_manager.rig_for(player.player_index) if view_manager != null else null
	var now_yaw := 0.0  # The follow camera looks from the front (yaw 0).
	var shrink := 1.0
	if rig != null:
		var from := rig.camera.global_position - rig.global_position
		if Vector2(from.x, from.z).length() > 0.05:
			now_yaw = rad_to_deg(atan2(from.x, from.z))
		shrink = rig.focus_zoom
	var face_ok := cos(deg_to_rad(TALK_FACE_ANGLE))
	var line_ok := cos(deg_to_rad(TALK_LINE_ANGLE))
	var best_yaw := 0.0
	var best_score := INF
	for step in roundi(360.0 / TALK_YAW_STEP):
		var yaw := now_yaw + step * TALK_YAW_STEP
		var toward := Vector3(sin(deg_to_rad(yaw)), 0.0, cos(deg_to_rad(yaw)))
		var score := absf(rad_to_deg(angle_difference(deg_to_rad(now_yaw), deg_to_rad(yaw))))
		if toward.dot(face) < face_ok:
			score += 500.0 + 4.0 * rad_to_deg(acos(clampf(toward.dot(face), -1.0, 1.0)))  # Can't see their face.
		if absf(toward.dot(line)) > line_ok:
			score += 300.0  # One stands in front of the other.
		if score >= best_score:
			continue  # Can't win, so skip the costly checks.
		zoom.yaw_degrees = wrapf(yaw, -180.0, 180.0)
		var eye := look + zoom.offset() * shrink
		if _talk_camera_blocked(look, eye):
			score += 1000.0
		score += TALK_FACE_BLOCK_COST * _faces_blocked(eye, customer)
		if _talk_camera_near_something(eye):
			score += TALK_CRAMPED_COST  # Close to a wall or a door: the other way, if it turns about as far.
		if score < best_score:
			best_score = score
			best_yaw = zoom.yaw_degrees
	zoom.yaw_degrees = best_yaw
	return [look, zoom]


# Whether a chat camera at `eye`, looking at `look`, would be in or behind
# something solid: outside the room's walls, or with a wall, the counter or a
# piece of furniture at the camera or between it and the pair. The last part of
# the line, by the pair, is left out: that's their own table and chairs.
func _talk_camera_blocked(look: Vector3, eye: Vector3) -> bool:
	if not RestaurantGrounds.outdoors(look):
		for nudge in [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			if RestaurantGrounds.outdoors(eye + nudge * TALK_WALL_GAP):
				return true  # In or right up against a wall.
	var space := get_viewport().world_3d.direct_space_state if is_inside_tree() else null
	if space == null:
		return false
	var chefs := _chef_bodies()
	var ray := PhysicsRayQueryParameters3D.create(eye, eye.lerp(look, TALK_CLEAR_PART), 1, chefs)
	if not space.intersect_ray(ray).is_empty():
		return true
	return _talk_camera_near_something(eye, TALK_CAMERA_ROOM)


# Whether anything solid (not a chef) is within `radius` of a chat camera at `eye`.
func _talk_camera_near_something(eye: Vector3, radius := TALK_ELBOW_ROOM) -> bool:
	var space := get_viewport().world_3d.direct_space_state if is_inside_tree() else null
	if space == null:
		return false
	var chefs := _chef_bodies()
	var room := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = radius
	room.shape = ball
	room.transform = Transform3D(Basis(), eye)
	room.collision_mask = 1
	room.exclude = chefs
	return not space.intersect_shape(room, 1).is_empty()


func _chef_bodies() -> Array[RID]:
	var chefs: Array[RID] = []
	for chef in get_tree().get_nodes_in_group(Player.GROUP):
		if chef is CollisionObject3D:
			chefs.append((chef as CollisionObject3D).get_rid())
	return chefs


# How many chefs and other customers stand between a camera at `eye` and
# `customer`'s face (a body counts if its middle or head is within
# TALK_BLOCK_RADIUS of the line of sight).
func _faces_blocked(eye: Vector3, customer: Customer) -> int:
	var face := customer.global_position + Vector3.UP * TALK_FACE_HEIGHT
	var sight := face - eye
	var count := 0
	for body in get_tree().get_nodes_in_group(Player.GROUP) + get_tree().get_nodes_in_group(Customer.GROUP):
		var node := body as Node3D
		if node == null or node == customer or not node.is_visible_in_tree():
			continue
		for height in [0.6, 1.2]:
			var point: Vector3 = node.global_position + Vector3.UP * height
			var along: float = clampf((point - eye).dot(sight) / sight.length_squared(), 0.0, 1.0)
			if along > 0.05 and along < 0.92 and point.distance_to(eye + sight * along) < TALK_BLOCK_RADIUS:
				count += 1
				break
	return count


func _unlock_player(player: Player) -> void:
	player.ignore_interact_until_released()  # The press that ended it shouldn't start something new.
	player.movement_locked = false
	player.interactor.unlock()
	player.release_camera_focus()

# Between the player at the host stand and the customer they're greeting.
func _at_counter(player: Player, customer: Customer) -> Vector3:
	return (player.global_position + customer.global_position) * 0.5 + Vector3.UP * 1.2


# A player pressed interact on a customer: whatever their step needs (see the
# top of this file), or what they're waiting for if the player has nothing for them.
func _on_customer_interacted(player_index: int, customer: Customer) -> void:
	var player := Player.find(get_tree(), player_index)
	# Not while still held in a moment, so one extra press doesn't use up the next step.
	if player == null or player.movement_locked or customer in _busy:
		return
	# Their birthday cake: handed over whatever they're waiting for.
	if customer.is_seated() and not customer.talking and player.bring_to_hand(func(item): return BirthdayCakes.is_cake_for(item, customer)):
		_give_cake(player, customer)
		return
	# Carrying a tray: what's theirs comes to hand first.
	if customer.state == Customer.State.WAITING_FOR_DRINK:
		if not player.bring_to_hand(func(item): return item is Drink and not customer.drink_secret and item.id() == customer.drink.get("id", "")):
			player.bring_to_hand(func(item): return item is Drink)
	elif customer.state == Customer.State.WAITING_FOR_FOOD:
		player.bring_to_hand(func(item): return item is CookedDish and item.order != null and item.order.customer == customer)
	var held := player.held_item
	match customer.state:
		Customer.State.WAITING_TO_BE_SEATED:
			if held == null and not customer.is_walking():
				_greet(player, customer, customer.interactable)
		Customer.State.WAITING_DRINK_ORDER:
			if held == null:
				_take_drink_order(player, customer)
		Customer.State.WAITING_FOR_DRINK:
			if held is Drink:
				_give_drink(player, customer, held)
			else:
				var wanted := "the usual" if customer.drink_secret else _a(customer.drink.get("name", "a drink"))
				GameEvents.announce("%s is waiting for %s. Make it at the drink machines." % [_who(customer).capitalize(), wanted])
		Customer.State.WAITING_FOOD_ORDER:
			if held == null:
				_take_food_order(player, customer)
		Customer.State.WAITING_FOR_FOOD:
			_serve(player, customer)
		Customer.State.EATING:
			if held == null and customer.can_chat():
				_eating_chat(player, customer)
		Customer.State.WANTS_BILL:
			if held is Receipt:
				_settle_bill(player, customer)
			else:
				GameEvents.announce("%s would like the bill. Print it at the host stand." % _who(customer).capitalize())
		Customer.State.WAITING_BY_DOOR:
			if held == null:
				_return_scene(player, customer)


# Their birthday cake (BirthdayCakes): handed over at their table, whatever
# they're waiting for. Their "birthday_cake" line, then friendship.
func _give_cake(player: Player, customer: Customer) -> void:
	var plate := player.held_item as CookedDish
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var chef_id := Accounts.id_of(player.player_index)
	player.set_held_item(null)
	order_board.remove_order(plate.order)
	for display in customer.find_children("*", "CustomerDisplay", true, false):  # It stands on their table.
		(display as CustomerDisplay).show_cake(plate)
	_busy.append(customer)
	customer.talking = true
	_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
	var box := _open_box(player, customer)
	var context := _visit_context(customer, chef_id)
	var line := RegularMemory.pick_line(record, "birthday_cake", context)
	if not reel_cake_line.is_empty():  # A reel's pick (ReelService), used once.
		line = reel_cake_line
		reel_cake_line = {}
	var text := DialoguePicker.fill(line["text"], context) if not line.is_empty() else "A cake? For me? ...Thank you."
	FloatText.pop(self, customer.global_position + Vector3(0.0, 1.8, 0.0), "Happy birthday!", Color(1.0, 0.8, 0.4))
	await _say(box, customer, text, Conversation.emotion_of(line) if not line.is_empty() else &"joyful")
	if not line.is_empty():
		_after_line(customer, line, chef_id)
	var points := BirthdayCakes.given(record, plate.quality)
	FloatText.pop(self, customer.global_position + Vector3(0.0, 1.6, 0.0), "+%d" % points, CookingClass.FRIENDSHIP_COLOR)
	GameEvents.announce(BirthdayCakes.text("given", { "name": record.get("name", customer.display_name), "points": points }))
	box.close()
	_unlock_player(player)
	customer.talking = false
	_busy.erase(customer)
	SaveGame.save_game()


# Step 6: serve them the plate the player's holding, if it's theirs.
func _serve(player: Player, customer: Customer) -> void:
	var customer_name := _who(customer)
	var plate := player.held_item as CookedDish
	if plate == null:
		GameEvents.announce("%s is waiting for %s." % [customer_name.capitalize(), customer.dish.get("name", "their food")])
		return
	if plate.order.customer != customer:
		GameEvents.announce("That's not what %s ordered." % customer_name)
		return

	player.set_held_item(null)
	order_board.remove_order(plate.order)
	customer.served_by_account = Accounts.id_of(player.player_index)
	GameState.record_chef_action(player.player_index, "served")
	customer.serve(plate.quality, plate)
	GameEvents.announce("Served %s to %s." % [plate.dish_name(), customer_name])
	if CookingMinigame.quality_label(customer.served_quality) == "Perfect":
		ChefReactions.react(get_tree(), "perfect_dish", player.player_index)
	if CookingMinigame.quality_label(plate.quality) == "Burnt":
		_oops_near(customer)
	_pop_serve(customer)
	if not customer.is_regular():
		var quality := customer.served_quality
		var tier := "served_" + CookingMinigame.quality_label(quality).to_lower()  # How it looks to them.
		customer.last_chef = customer.served_by_account
		var said := ""
		if _has_talk(customer):
			said = TownsfolkTalk.served(customer.townsfolk_id, customer.last_chef, tier.trim_prefix("served_"), customer.dish)
		if said.is_empty():
			said = _townsfolk_line(customer, tier, { "dish": plate.dish_name() })
		if said.is_empty():
			said = _townsfolk_line(customer, "served", { "dish": plate.dish_name() })
		await _talk(player, customer, said,
			&"joyful" if quality >= 0.85 else (&"happy" if quality >= 0.5 else &"sad"), serve_zoom)
		return

	# A regular says something about the food in a dialogue box (the meal waits).
	var line := _request_served(customer)
	if line.is_empty():
		line = _pick_served_line(customer, customer.served_by_account)
	if String(line["text"]).is_empty():
		_hold_with_zoom(player, _at_table(customer), serve_zoom, serve_seconds, customer.interactable)
		return
	customer.talking = true
	_lock_player(player, _at_table(customer), serve_zoom, customer.interactable)
	var box := _open_box(player, customer)
	await _say(box, customer, line["text"], line["emotion"])
	box.close()
	_unlock_player(player)
	customer.talking = false


# Walking up to a regular mid-meal: they say something fitting how well they
# know you, sometimes with replies to choose from. Once per visit; the player
# stays put and the meal waits while they talk.
func _eating_chat(player: Player, customer: Customer) -> void:
	if customer.is_townsfolk():
		await _townsfolk_eating_chat(player, customer)
		return
	var partner := customer.partner
	if is_instance_valid(partner) and not customer.duo_chatted and partner.state in SITTING_STATES and partner.seat != null and customer.seat != null and partner.seat.table == customer.seat.table:
		var duo := RegularPairs.duo(customer.regular_id, partner.regular_id, "eating_chat")
		if not duo.is_empty():  # The two of them, in place of a chat with one.
			customer.duo_chatted = true
			partner.duo_chatted = true
			GameEvents.announce("%s chatted with %s and %s." % [Accounts.name_of(player.player_index), customer.display_name, partner.display_name])
			customer.chat("")
			await _say_regular_duo(player, customer, partner, duo, _at_table(customer), customer.interactable)
			return
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var context := _visit_context(customer, Accounts.id_of(player.player_index))
	var line := RegularMemory.pick_line(record, "eating_chat", context)
	GameEvents.announce("%s chatted with %s." % [Accounts.name_of(player.player_index), customer.display_name])
	var zoom := eating_chat_zoom if eating_chat_zoom != null else order_chat_zoom
	customer.chat("")  # Uses up the chat; the dialogue box says the lines.
	customer.talking = true
	_lock_player(player, _at_table(customer), zoom, customer.interactable)
	var box := _open_box(player, customer)
	if line.has("choices"):
		await _converse(box, player, customer, line)
	elif line.has("asks_dish"):
		await _ask_dish(box, customer, line, context)
		_after_line(customer, line, Accounts.id_of(player.player_index))
	else:
		var text := DialoguePicker.fill(line["text"], context) if not line.is_empty() else "Mm. It's good."
		await _say(box, customer, text, Conversation.emotion_of(line))
		if not line.is_empty():
			_after_line(customer, line, Accounts.id_of(player.player_index))
	await _ask_about_gone(box, player, customer)
	box.close()
	_unlock_player(player)
	customer.talking = false


# Their friends (from TownsfolkFriends.duo_friends) sitting down in here now:
# { townsfolk id: Customer }.
func _friends_in(customer: Customer) -> Dictionary:
	var ids := TownsfolkFriends.duo_friends(customer.townsfolk_id)
	var found := {}
	for child in get_children():
		if not (child is Customer) or child == customer or not child.state in SITTING_STATES:
			continue
		var id: String = child.townsfolk_id if child.is_townsfolk() else child.regular_id  # A regular friend counts too (Zakk for Cody).
		if not id.is_empty() and id in ids:
			found[id] = child
	return found


# A duo (see TownsfolkFriends): each says their part, from their own table.
func _say_duo(box: ConversationBox, customer: Customer, friend: Customer, duo: Dictionary) -> void:
	TownsfolkFriends.duo_said(customer.townsfolk_id, duo)
	if friend.is_townsfolk():
		var seen: Array = TownsfolkTalk._state(friend.townsfolk_id).get_or_add("seen", [])
		seen.append(TownsfolkTalk._key(duo))  # Their side of it is heard too.
	for beat in duo["beats"]:
		if beat.has("narration"):
			await box.tell("", beat["narration"])
		else:
			var who: Customer = customer if beat.get("who", "") == customer.townsfolk_id else friend
			var text := String(beat.get("text", ""))
			if who.is_regular():  # A regular friend: their own words filled their way.
				await _say(box, who, DialoguePicker.fill(text, _visit_context(who, customer.last_chef)))
			else:
				await _say(box, who, TownsfolkTalk.fill(text, TownsfolkTalk.context(who.townsfolk_id, customer.last_chef)))


# After a semi-regular says something: everyone near jumps if it was loud
# (Amy, Hezzy), and a gift in it comes to you.
func _after_townsfolk_line(customer: Customer) -> void:
	if not _has_talk(customer):
		return
	if TownsfolkTalk.take_startle(customer.townsfolk_id):
		_react_near(customer, &"surprised")
		ChefReactions.react(get_tree(), "outburst", -1, customer.global_position)  # Chefs nearby jump too.
	var gift := TownsfolkSpecials.take_gift(customer.townsfolk_id)
	if not gift.is_empty():
		TownsfolkSpecials.give(customer.townsfolk_id, gift)


# Everyone sitting within LAUGH_REACH of `customer` (not them), nearest first.
func _near(customer: Customer) -> Array:
	var near := []
	for child in get_children():
		if child is Customer and child != customer and child.state in SITTING_STATES and child.global_position.distance_to(customer.global_position) <= LAUGH_REACH:
			near.append(child)
	near.sort_custom(func(a, b): return a.global_position.distance_to(customer.global_position) < b.global_position.distance_to(customer.global_position))
	return near


func _react_near(customer: Customer, emotion: StringName) -> void:
	for other: Customer in _near(customer):
		other.emote(emotion)


# Something went wrong at `customer`'s table (a burnt dish): anyone near with
# an "oops" line (Makayla) covers their eyes and says it.
func _oops_near(customer: Customer) -> void:
	for other: Customer in _near(customer) + [customer]:
		if other.is_townsfolk() and TownsfolkTalk.talk_of(other.townsfolk_id).has("oops"):
			other.emote(&"shy")
			other.say(String(TownsfolkTalk.talk_of(other.townsfolk_id)["oops"]))


# Iddy's "You good?": a chef walking past a semi-regular's table (once a visit).
func _check_passing() -> void:
	for child in get_children():
		if not (child is Customer) or child.passed_by or not child.is_townsfolk() or not child.state in SITTING_STATES or child.talking:
			continue
		if not TownsfolkTalk.talk_of(child.townsfolk_id).has("passing"):
			continue
		for node in get_tree().get_nodes_in_group(Player.GROUP):
			if node is Node3D and node.global_position.distance_to(child.global_position) <= PASSING_REACH:
				child.passed_by = true
				var line := TownsfolkSpecials.passing(child.townsfolk_id)
				if not line.is_empty():
					child.say(line)
				break


# Rush's laugh (a "laugh_chain" line or reply): it ripples out to everyone
# sitting within LAUGH_REACH, nearest first, each a little happier for it. Once
# a visit; then their "laugh_chain_after" line.
func _laugh_chain(box: ConversationBox, customer: Customer) -> void:
	if customer.laughed:
		return
	customer.laughed = true
	customer.emote(&"joyful")
	var near := _near(customer)
	for other: Customer in near:
		await get_tree().create_timer(LAUGH_STEP).timeout
		if is_instance_valid(other):
			other.emote(&"joyful")
			other.visit_mood += LAUGH_MOOD
	var after: String = TownsfolkTalk.talk_of(customer.townsfolk_id).get("laugh_chain_after", "")
	if not near.is_empty() and not after.is_empty():
		await _say(box, customer, TownsfolkTalk.fill(after, TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef)))


# Walking up to a semi-regular mid-meal: a line, or a chat with choices.
func _townsfolk_eating_chat(player: Player, customer: Customer) -> void:
	customer.last_chef = Accounts.id_of(player.player_index)
	var line := TownsfolkTalk.eating(customer.townsfolk_id, customer.last_chef, customer.dish)
	GameEvents.announce("%s chatted with %s." % [Accounts.name_of(player.player_index), customer.display_name])
	customer.chat("")  # Uses up the chat; the dialogue box says the lines.
	customer.talking = true
	_lock_player(player, _at_table(customer), eating_chat_zoom if eating_chat_zoom != null else order_chat_zoom, customer.interactable)
	var box := _open_box(player, customer)
	var friends := _friends_in(customer)
	var duo := TownsfolkFriends.duo(customer.townsfolk_id, friends.keys())
	if not duo.is_empty():
		await _say_duo(box, customer, friends[duo["friend"]], duo)
	elif line.has("choices"):
		await _townsfolk_converse(box, customer, line)
	else:
		var words := TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef, customer.dish, customer.drink)
		await _say(box, customer, TownsfolkTalk.fill(String(line.get("text", "Mm. It's good.")), words))
		_after_townsfolk_line(customer)
		if line.has("then"):
			await _say(box, customer, TownsfolkTalk.fill(String(line["then"]), words))
		if line.get("laugh_chain", false):
			await _laugh_chain(box, customer)
	box.close()
	_unlock_player(player)
	customer.talking = false


# A line that asks the chef to pick a dish from the menu ("What's YOUR
# favorite food?"): the dish id goes in the memory field its "asks_dish" names,
# then they say its "reply".
func _ask_dish(box: ConversationBox, customer: Customer, line: Dictionary, context: Dictionary) -> void:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var question := DialoguePicker.fill(line["text"], context)
	customer.say(question)
	customer.emote(Conversation.emotion_of(line))
	var menu := GameData.menu()
	var picked := await box.ask(customer.display_name, question, menu.map(func(d): return d["name"]), Conversation.emotion_of(line))
	record[line["asks_dish"]] = menu[picked]["id"]
	var reply := DialoguePicker.fill(line.get("reply", ""), RegularMemory.dialogue_context(record, Accounts.id_of(box.player_index)))
	if not reply.is_empty():
		await _say(box, customer, reply, StringName(line.get("reply_emotion", "")))


# --- Gone regulars (see Redemption) ------------------------------------------

# After an eating chat: if this regular is friends with someone Gone and likes
# you enough, you can ask them to talk to that friend.
func _ask_about_gone(box: ConversationBox, player: Player, customer: Customer) -> void:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var chef_id := Accounts.id_of(player.player_index)
	for gone_id in Redemption.friend_can_help(record, chef_id):
		var gone: Dictionary = GameState.regulars[gone_id]
		var asked := await box.ask(customer.display_name, Redemption.text("ask_friend_prompt", { "friend": record["name"], "who": gone["name"] }),
			["\"%s\"" % Redemption.ask_friend_text(gone), Redemption.text("not_now")])
		if asked == 0:
			var context := Redemption.help_context(record, gone_id, chef_id)
			var help_line := RegularMemory.pick_line(record, "gossip", context)
			var text := DialoguePicker.fill(help_line["text"], context)
			await _say(box, customer, text, Conversation.emotion_of(help_line))
			Redemption.friend_agreed(gone)
			GameEvents.announce("%s will talk to %s." % [record["name"], gone["name"]])
		return  # One ask per chat.


# "Write a letter" at the counter: pick who to (if more than one), then each
# part of the letter from three choices. Their file decides which tones make it
# sincere; the choices are shuffled so the right one isn't always first.
func _write_letter(player: Player) -> void:
	var targets := Redemption.letter_targets()
	_lock_player(player, player.global_position + Vector3.UP * 1.2, order_chat_zoom, order_counter.interactable)
	var box := ConversationBox.open(_view_of(player), player.player_index, "")
	var options: Array = targets.map(func(r): return r["name"])
	options.append(Redemption.text("not_now"))
	var picked := await box.ask("Letter", Redemption.text("letter_who"), options)
	if picked < targets.size():
		var record: Dictionary = targets[picked]
		var tones := []
		var title := "Letter to %s" % record["name"]
		for part in Redemption.letter_of(record).get("parts", []):
			var choices: Array = part.get("choices", []).duplicate()
			choices.shuffle()
			var choice: Dictionary = choices[await box.ask(title, part.get("prompt", ""), choices.map(func(c): return c["text"]))]
			tones.append(choice.get("tone", ""))
		var sincere := Redemption.send_letter(record, tones)
		await box.tell(title, Redemption.text("letter_sent", { "who": record["name"] }))
		print("Letter to %s: %s, sincere: %s" % [record["id"], tones, sincere])
		GameEvents.announce("Your letter is on its way to %s." % record["name"])
	box.close()
	_unlock_player(player)


# A Gone regular comes back at closing (after a sincere letter, or a friend's
# word) and waits just inside the door for someone to talk to them.
func _bring_back(record: Dictionary) -> void:
	walk_in(record, Customer.State.WAITING_BY_DOOR)
	GameEvents.announce("%s is standing by the door." % record["name"])


# A regular comes in outside the usual visits (a return or big moment scene)
# and stops just inside the door, switching to `state_on_arrival`.
func walk_in(record: Dictionary, state_on_arrival: Customer.State) -> Customer:
	var customer: Customer = CUSTOMER_SCENE.instantiate()
	var species := GameData.get_species(record["species"]).duplicate()
	if record.has("color"):
		species["color"] = record["color"]
	customer.setup(species, {}, null)
	customer.regular_id = record["id"]
	customer.display_name = _known_name(record)
	add_child(customer)
	customer.global_position = spawn_point.global_position
	customer.reset_physics_interpolation()
	customer.interactable.interacted.connect(_on_customer_interacted.bind(customer))
	customer.state_changed.connect(_on_customer_state_changed)
	var inside := door_point.global_position + Vector3(0.0, 0.0, -0.15)
	var path: Array[Vector3] = [door_point.global_position, inside]
	customer.walk_to(path, state_on_arrival)
	return customer


# Someone from walk_in heads home (from wherever they are).
func walk_out(customer: Customer) -> void:
	var path := _route_out(customer.global_position)
	customer.leave(path, "...", 0)


# Their return scene: the opening, your reply and theirs, their closing line.
# Then they're back at 0 and head home (they'll visit again like before).
func _return_scene(player: Player, customer: Customer) -> void:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var chef_id := Accounts.id_of(player.player_index)
	customer.talking = true
	_lock_player(player, (player.global_position + customer.global_position) * 0.5 + Vector3.UP * 1.2, order_chat_zoom, customer.interactable)
	var box := _open_box(player, customer)
	var opening := RegularMemory.pick_line(record, "return_scene", _visit_context(customer, chef_id))
	if not opening.is_empty():
		await _converse(box, player, customer, opening)
	var context := _visit_context(customer, chef_id)
	var closing := RegularMemory.pick_line(record, "return_closing", context)
	if not closing.is_empty():
		var text := DialoguePicker.fill(closing["text"], context)
		await _say(box, customer, text, Conversation.emotion_of(closing))
		_after_line(customer, closing, chef_id)
	box.close()
	_unlock_player(player)
	customer.talking = false
	Redemption.welcome_back(record)
	GameEvents.announce("%s is back! (%d, %s)" % [record["name"], record["relationship"], RegularMemory.stage_name(record)])
	walk_out(customer)


# Between a seated customer and their plate, a little above the table.
func _at_table(customer: Customer) -> Vector3:
	if customer.seat == null:
		return customer.global_position + Vector3.UP * 1.2
	return (customer.global_position + customer.seat.meal_position()) * 0.5 + Vector3.UP * 0.8


# A regular nobody has chatted with is about to ask for the bill.
func _on_customer_getting_going(customer: Customer) -> void:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var line := RegularMemory.say(record, "get_going", _visit_context(customer, customer.served_by_account))
	customer.say(line if not line.is_empty() else String(GameData.service.get("regular_get_going", "I should get going soon.")))


# Step 7 is over: they want the bill. They say so in their bubble (their own
# "bill" line, or a generic one), then a receipt shows over their head until a
# player prints the bill at the host stand and brings it.
func _on_customer_finished_eating(customer: Customer) -> void:
	customer.finish_eating()
	var line := ""
	if customer.is_regular():
		line = RegularMemory.say(GameState.regulars[customer.regular_id], "bill", _visit_context(customer, customer.served_by_account))
	if line.is_empty():
		line = _townsfolk_line(customer, "bill")
	customer.say(line)
	GameEvents.announce("%s would like the bill." % _who(customer).capitalize())


# Then `player` brings the bill. They work out how happy they are (the food,
# how quickly it came, and the drink), pay for the food and drink plus a tip,
# and walk out, leaving a dirty table. A regular says goodbye and remembers the
# visit. On day 3 or later, before there's a phone, a townsfolk asks whether
# you deliver (the phone goes up the next morning).
func _settle_bill(player: Player, customer: Customer) -> void:
	_busy.append(customer)
	var receipt := player.held_item as Receipt
	if receipt != null and receipt.count > 1:
		receipt.count -= 1  # The rest stay in hand for the next table.
		player.set_held_item(receipt)
	else:
		player.set_held_item(null)
	var satisfaction := Satisfaction.calculate(customer.served_quality, customer.wait_seconds)
	satisfaction = clampf(satisfaction + Satisfaction.drink_mood(customer.drink, customer.served_drink) + customer.visit_mood, 0.0, 1.0)
	var reaction := Satisfaction.reaction_for(satisfaction)
	if reaction.get("id", "") == "unhappy":  # Leaving cross: the chef bringing the bill is crestfallen.
		ChefReactions.react(get_tree(), "customer_left_angry", player.player_index)
	var streak_percent := ServiceStreak.tip_percent(customer.streak)
	var save_percent := float(ServiceStreak.settings().get("just_in_time_tip_percent", 10)) if customer.just_in_time else 0.0
	var bonus_pieces := customer.served_dish.bonus_pieces if customer.served_dish != null else 0
	var bonus_percent := bonus_pieces * float(GameData.service.get("bonus_piece_tip_percent", 5))  # Bonus cookies: part of the tip.
	if not customer.rare_item.is_empty():
		bonus_percent += RareFinds.tip_percent()  # They came for the rare find, and got it.
	if customer.booked:
		bonus_percent += TableBookings.tip_percent()  # Their booked table was kept for them.
	if customer.request_met:
		bonus_percent += SmallRequests.tip_percent()  # Just what they asked for.
	if customer.seat_wish_met:
		bonus_percent += SeatingWishes.tip_percent()  # The seat they asked for.
	if not customer.visitor.is_empty():
		bonus_percent += BusVisitors.tip_percent()  # Out-of-town visitors (stage 5): on holiday, generous.
	var fresh := customer.served_dish != null and customer.served_dish.order != null and customer.served_dish.order.fresh
	if fresh:
		bonus_percent += KitchenGarden.fresh_tip_percent()  # Made with something from the kitchen garden.
		GameEvents.announce(String(KitchenGarden.settings().get("fresh_line", "Fresh from the garden!")))
	var amount := Satisfaction.bill_for(customer.dish, customer.served_drink, reaction, streak_percent + save_percent + bonus_percent)
	var lines: Array = reaction.get("lines", ["Thank you!"])
	var line: String = LineBag.pick("reaction:" + String(reaction.get("id", "")), lines)
	var feeling := &"happy" if satisfaction >= 0.75 else (&"sad" if satisfaction < 0.4 else &"")
	var asks_delivery := false
	var wiped_table := false  # A farewell line with "wipes_table" (Stitches): no spills left behind.
	if customer.is_regular():
		var goodbye := _remember_visit(customer, reaction.get("id", ""))
		wiped_table = goodbye.get("line", {}).get("wipes_table", false)
		line = goodbye["text"]
		feeling = goodbye["emotion"]
	elif customer.is_townsfolk():
		customer.last_chef = Accounts.id_of(player.player_index)
		var farewell := Townsfolk.line(customer.townsfolk_id, "farewell", {}, customer.last_chef)
		if _has_talk(customer):
			farewell = TownsfolkTalk.leaving(customer.townsfolk_id, customer.last_chef, customer.dish)
			_after_townsfolk_line(customer)
			TownsfolkTalk.after_visit(customer.townsfolk_id, customer.dish, customer.served_quality)
		line = farewell if not farewell.is_empty() else line
		Townsfolk.record_visit(customer.townsfolk_id, customer.served_by_account)  # They know who served them now.
	if not customer.is_regular() and _asks_about_delivery():
		asks_delivery = true
		GameState.delivery_asked = true
		SaveGame.save_game()

	# They say goodbye (and maybe ask about delivery) in a dialogue box as they pay.
	customer.talking = true
	_lock_player(player, _at_table(customer), order_chat_zoom, customer.interactable)
	var box := _open_box(player, customer)
	if not line.is_empty():
		await _say(box, customer, line, feeling)
	if asks_delivery:
		await _say(box, customer, String(GameData.service.get("delivery_question", "Do you deliver?")))
	var partner := customer.partner
	if customer.is_regular() and is_instance_valid(partner) and partner.state in SITTING_STATES and not partner.talking:
		var farewell := RegularPairs.duo(customer.regular_id, partner.regular_id, "farewell")
		if not farewell.is_empty():  # The friend they came with, still at the table, says goodbye too.
			RegularPairs.heard(customer.regular_id, partner.regular_id, farewell)
			for beat in farewell.get("beats", []):
				if beat.has("narration"):
					await box.tell("", String(beat["narration"]))
					continue
				var who: Customer = customer if String(beat.get("who", "")) == customer.regular_id else partner
				if is_instance_valid(who):
					await _say(box, who, DialoguePicker.fill(String(beat.get("text", "")), _visit_context(who, Accounts.id_of(player.player_index))))
	box.close()
	_unlock_player(player)
	customer.talking = false
	if not is_instance_valid(customer):
		return

	GameState.add_money(amount)
	var price := roundi(Satisfaction.price_of(customer.dish, customer.served_drink))
	var without_save := Satisfaction.bill_for(customer.dish, customer.served_drink, reaction, streak_percent + bonus_percent)
	var save_bonus := amount - without_save
	var streak_bonus := without_save - Satisfaction.bill_for(customer.dish, customer.served_drink, reaction, bonus_percent)
	_pop_payment(customer, amount, amount - price - streak_bonus - save_bonus, streak_bonus, save_bonus, reaction)
	if amount > price:
		GameEvents.announce("%s paid $%d (+$%d tip%s)." % [_who(customer).capitalize(), amount, amount - price, ", with %d bonus cookie%s" % [bonus_pieces, "" if bonus_pieces == 1 else "s"] if bonus_pieces > 0 else ""])
	else:
		GameEvents.announce("%s paid $%d." % [_who(customer).capitalize(), amount])
	if customer.is_critic:
		if Rating.critic_incognito():
			GameEvents.announce(String(Rating.critic_settings().get("revealed", "That was the food critic!")).format({
				"species": String(customer.species.get("name", "customer")).to_lower(), "dish": String(customer.dish.get("name", "food")) }))
			FloatText.pop(customer.get_parent(), customer.global_position + Vector3.UP * 2.4, "Food critic!", Color(1.0, 0.85, 0.3), 48)
		GameEvents.announce(Rating.critic_left(satisfaction))
		var critic: Dictionary = TownsfolkTalk.talk_of(customer.townsfolk_id).get("critic", {}) if customer.is_townsfolk() else {}
		if not GameState.star_earned and critic.has("not_yet"):
			customer.say(TownsfolkTalk.fill(critic["not_yet"], TownsfolkTalk.context(customer.townsfolk_id, customer.last_chef)))
	GameState.record_service({
		"species": customer.species.get("id", ""),
		"regular": customer.regular_id,
		"dish": customer.dish.get("id", ""),
		"drink": customer.served_drink.get("id", ""),
		"price": price,
		"quality": customer.served_quality,
		"wait_seconds": customer.wait_seconds,
		"satisfaction": satisfaction,
		"reaction": reaction.get("id", ""),
		"payment": amount,
		"streak": customer.streak,
	})

	# They leave their dirty dish behind; the seat isn't reused until the table is cleared and wiped.
	if wiped_table and customer.seat.table != null:  # He wipes his place before he gets up.
		customer.emote(&"happy")
		await get_tree().create_timer(1.6, false).timeout  # Once the pay's popped up and gone.
		if not is_instance_valid(customer):
			return
		await customer.seat.table.show_wipe(customer.seat.meal_position())
		if not is_instance_valid(customer):
			return
	_seat_owners.erase(customer.seat)
	if customer.seat.table != null:
		var wiper := ""
		if wiped_table:  # "Stitches", or "The bear" before you know the name.
			var introduced: bool = GameState.regulars.get(customer.regular_id, {}).get("introduced", false)
			wiper = customer.display_name if introduced else "The " + customer.display_name.to_lower()
		customer.seat.table.make_dirty(customer.seat.meal_position(), customer.dish, not wiped_table, wiper)

	var approach := customer.seat.approach_point.global_position
	var path: Array[Vector3] = [approach]
	path.append_array(_route_out(approach))
	_busy.erase(customer)
	customer.leave(path, line, amount)
	customer.emote(feeling)
	GameEvents.announce("%s paid $%d (%s, waited %ds)." % [
		_who(customer).capitalize(), amount, reaction.get("id", "?"), roundi(customer.wait_seconds)])


# The dish just reached the table: the serving streak grows or ends
# (ServiceStreak), and how it went pops up beside them (with a save, if it came
# in the last few seconds).
func _pop_serve(customer: Customer) -> void:
	var before := ServiceStreak.count
	customer.streak = ServiceStreak.record(customer.served_quality, customer.wait_seconds)
	customer.just_in_time = ServiceStreak.in_the_nick_of_time(customer.wait_seconds)
	var settings := ServiceStreak.settings()
	var text := "%s!" % CookingMinigame.quality_label(customer.served_quality)
	if customer.streak >= 2:
		text += "\n" + String(settings.get("serve_good", "Streak x{count}!")).format({ "count": customer.streak })
	elif customer.streak == 0 and before >= 2:
		var poor := customer.served_quality < float(settings.get("min_quality", 0.7))
		text += "\n" + String(settings.get("lost_poor" if poor else "lost_slow", "Streak lost"))
	if customer.just_in_time:
		text += "\n" + String(settings.get("just_in_time", "Just in time!"))
	FloatText.pop(self, customer.global_position + POP_OFFSET, text, _quality_color(customer.served_quality), POP_FONT_SIZE)


# Paying: the money, the tip, the streak's share and a just-in-time save's pop
# up beside them, coloured by how happy they were.
func _pop_payment(customer: Customer, amount: int, tip: int, streak_bonus: int, save_bonus: int, reaction: Dictionary) -> void:
	var settings := ServiceStreak.settings()
	var text := String(settings.get("paid", "+${amount}")).format({ "amount": amount })
	if tip > 0:
		text += "\n" + String(settings.get("tip", "{reaction}: +${tip} tip")).format({
			"reaction": String(reaction.get("id", "")).capitalize(), "tip": tip })
	if streak_bonus > 0:
		text += "\n" + String(settings.get("streak_tip", "Streak x{count}: +${bonus}")).format({ "count": customer.streak, "bonus": streak_bonus })
	if save_bonus > 0:
		text += "\n%s +$%d" % [String(settings.get("just_in_time", "Just in time!")), save_bonus]
	var colors := { "delighted": QUALITY_COLORS[0], "happy": QUALITY_COLORS[1], "okay": QUALITY_COLORS[2] }
	FloatText.pop(self, customer.global_position + POP_OFFSET, text, colors.get(reaction.get("id", ""), QUALITY_COLORS[3]), POP_FONT_SIZE)


static func _quality_color(quality: float) -> Color:
	return QUALITY_COLORS[0 if quality >= 0.9 else (1 if quality >= 0.7 else (2 if quality >= 0.4 else 3))]


# Whether a townsfolk paying now asks "Do you deliver?": once, from
# delivery_question_day on (data/service.json), while there's no phone yet.
func _asks_about_delivery() -> bool:
	return not GameState.delivery_asked and not GameState.phone_unlocked \
		and GameState.day_number >= int(GameData.service.get("delivery_question_day", 3))


# Update what the regular remembers about this visit and pick their goodbye
# line: { text, emotion }.
func _remember_visit(customer: Customer, reaction_id: String) -> Dictionary:
	var record: Dictionary = GameState.regulars[customer.regular_id]
	var relationship_before: int = record["relationship"]
	var now := GameClock.now_string()  # The real date, unless the debug panel moved it.
	var server_id := customer.served_by_account
	RegularMemory.record_visit(record, customer.served_quality, reaction_id, now, server_id)

	if record["relationship"] != relationship_before:
		GameEvents.announce("%s's friendship: %d -> %d (%s)" % [record["name"], relationship_before, record["relationship"], RegularMemory.stage_name(record)])

	var line := RegularMemory.say_feeling(record, "farewell", RegularMemory.dialogue_context(record, server_id, {
		"reaction": reaction_id,
		"learned_name": customer.learned_name,
		# They've been here before, but this is the first time this chef served them.
		"new_chef_for_them": record["times_visited"] > 1 and record["served_by"].get(server_id, 0) == 1,
	}))
	RegularMemory.end_visit(record)  # After the goodbye: still in the restaurant while saying it (talking_stage).
	return line


# "Mabel" for a regular, "the Frog" for anyone else.
func _who(customer: Customer) -> String:
	var named: bool = customer.is_townsfolk() or (customer.is_regular() and GameState.regulars[customer.regular_id]["introduced"])
	return customer.display_name if named else "the %s" % customer.display_name


func _on_customer_state_changed(customer: Customer) -> void:
	if customer.state == Customer.State.WAITING_DRINK_ORDER and customer.is_regular():
		var forced := GameState.forced_birthdays.has(customer.regular_id)  # The debug panel's "Birthday visit".
		GameState.forced_birthdays.erase(customer.regular_id)
		BirthdayCakes.offer(order_board, customer, forced)  # Their birthday: a cake ticket goes on the wheel.
	if customer.state == Customer.State.LEAVING:
		if customer.is_regular():  # Gone before their birthday cake came: it's off the wheel.
			var cake := BirthdayCakes.order_for(order_board, customer.regular_id)
			if cake != null and cake.state != Order.State.READY:
				order_board.remove_order(cake)
		GameState.mark_done(customer.plan_index)  # Their part of today's plan is done.
	if customer.state == Customer.State.GONE:
		customer.queue_free()


# Everyone still in line steps up one spot.
func _move_queue_forward() -> void:
	for i in _queue.size():
		_queue[i].line_place = i
		_queue[i].set_destination(_queue_spot(i))


# Position in line: spot 0 is at the host stand, later spots line up behind it.
func _queue_spot(index: int) -> Vector3:
	var front: Vector3 = order_counter.get_node("CustomerSpot").global_position
	return front + Vector3(0.0, 0.0, queue_spacing * index)


# Walking routes round the furniture (RoomRoutes), made the first time they're wanted.
# --- Bookings (TableBookings) -----------------------------------------------------

# Whether this table's booked this meal for someone other than this customer.
func _reserved_for_other(table: DiningTable, customer: Customer) -> bool:
	return _booked.has(table.spot) and (not customer.is_regular() or _booked[table.spot] != customer.regular_id)


func _unbook(regular_id: String) -> void:
	for spot in _booked.keys():
		if _booked[spot] == regular_id:
			_booked.erase(spot)
	_show_bookings(false)


# Reserved cards on this meal's booked tables (and off the rest); say: name them.
func _show_bookings(say: bool) -> void:
	var card := String(TableBookings.data().get("card", "Reserved"))
	for table in _tables():
		table.set_reserved(card if _booked.has(table.spot) else "")
	if say:
		for spot in _booked:
			var record: Dictionary = GameState.regulars.get(_booked[spot], {})
			GameEvents.announce(String(TableBookings.data().get("meal_message", "Reserved this meal: {table} for {name}.")).format({ "table": TableBookings.table_words(spot), "name": record.get("name", "a regular") }))


# The way round the room (RoomRoutes), for anyone walking in it (the construction crew too).
func routes() -> RoomRoutes:
	return _routes()


func _routes() -> RoomRoutes:
	var routes := get_node_or_null("Routes") as RoomRoutes
	if routes == null:
		routes = RoomRoutes.new()
		routes.name = "Routes"
		add_child(routes)
	return routes


# From `from` out of the front door and away.
func _route_out(from: Vector3) -> Array[Vector3]:
	var down := Rooftop.route_down(from)  # Up on the roof: to the top of its stairs, and out of sight.
	if not down.is_empty():
		return down
	return _routes().through(from, [door_point.global_position, spawn_point.global_position])


# Seats nobody has claimed, at clean tables (and not stacked up for the night).
func _free_seats() -> Array[Seat]:
	var free_seats: Array[Seat] = []
	for node in get_tree().get_nodes_in_group(SEAT_GROUP):
		var seat := node as Seat
		if seat != null and not _seat_owners.has(seat) and seat.is_table_clean() and not seat.is_put_up():
			free_seats.append(seat)
	return free_seats

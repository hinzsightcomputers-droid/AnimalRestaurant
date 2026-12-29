# Guide: for new chefs, an arrow on the floor round each player pointing the
# way to their next step (seat the customer, take their order, clip the
# ticket, get the ingredients...), with a line saying what it is. Each player
# gets their own: what they carry decides it first, then the restaurant's
# most pressing job that another guided player isn't already heading for. The
# arrow follows a walking route (round counters, through the kitchen doorway),
# turning as you go, and goes away once you're there and the prompt shows.
# Who's guided: a new chef (any account until it has finished its first
# customer, or worked a shift), or everyone with the "Guide arrow" setting on.
# A new chef's first customer is followed through their whole visit, from the
# host stand to a clean table, and then the arrow's done (see _follow_lesson).
# Their first evening after hours, it shows them round once more: the shop,
# fishing at the pond, picking up something growing (see _evening_step). Text
# and sizes in data/service.json "guide".
class_name Guide
extends Node3D

const OFF_TRAIL := 2.0                 # Meters from a trail (OutdoorAreas) before the way back starts at its nearest point.
const CELL := 0.25                    # The walking grid's squares (meters).
const AREA := Rect2(-15.0, -20.0, 31.0, 30.0)  # The building, the patio out front (stage 3) and the back garden (forage spots, the trailheads to the pond and the woods), x/z.
const BODY_RADIUS := 0.3              # Room a chef needs to walk through.
const BODY_BOTTOM := 0.15             # ...from this far off the floor...
const BODY_TOP := 1.4                 # ...up to here.
const GRID_SECONDS := 20.0            # How often the walking grid is redone (it only changes if furniture does).
const GRID_COLUMNS_A_FRAME := 12      # ...a few columns of squares each frame (the whole grid at once is ~19 ms).
const ROUTE_SECONDS := 0.25           # How often each route is redone.
const LOOK_AHEAD := 0.9               # The arrow points at the route this far along.
const ON_TOP := 0.3                   # Closer than this to the step counts as there, whatever's showing.
const CUSTOMER_CELLS := 2               # Squares either side of a standing customer that are in the way.
const EVENING_STEPS := ["shop", "fish", "forage"]  # The first evening's walk-through, in order (GameState.evening_learned).

@export var customer_manager: CustomerManager
@export var delivery_manager: DeliveryManager
@export var day_manager: DayManager
@export var order_board: OrderBoard
@export var view_manager: ViewManager

var _grid := AStarGrid2D.new()
var _next_grid: AStarGrid2D = null  # Being built, a few columns a frame; replaces _grid when done.
var _next_column := 0
var _grid_left := 0.0
var _arrows := {}   # player_index -> GuideArrow
var _routes := {}   # player_index -> { target, left, points }
var _found := {}    # Furniture type -> the nodes of it (see _all).
var _lessons := {}  # player_index -> their first customer: { customer, table, done? } (see _follow_lesson).
var steps := {}     # player_index -> their step this frame (see next_step), for anyone curious.
var _evening_cheer := {}  # player_index -> true: their evening walk-through just ended, the box is still to show.


func _ready() -> void:
	if GameState.guide_old_save:
		# From before the guide: everyone who's already played knows the way.
		for account in Accounts.accounts:
			GameState.mark_guided(account["id"])
		GameState.guide_old_save = false
	if GameState.evening_old_save:
		for account in Accounts.accounts:
			GameState.learn_evening(account["id"], "all")
		GameState.evening_old_save = false
	GameEvents.did.connect(_on_did)


static func settings() -> Dictionary:
	return GameData.service.get("guide", {})


# Whether this player is shown the way.
static func guides(player_index: int) -> bool:
	return Settings.guide_always or is_new_chef(player_index)


func _process(delta: float) -> void:
	var serving := DayCycle.is_open() or DayCycle.is_closing() or DayCycle.is_night() or DayCycle.is_new_day_waiting() or _evening_cooking()
	var players: Array = get_tree().get_nodes_in_group(Player.GROUP).filter(func(p): return p is Player)
	players.sort_custom(func(a, b): return a.player_index < b.player_index)
	var evening := is_evening()
	if (serving and (players.any(func(p): return guides(p.player_index)) or Staff.on_duty(get_tree()))) or (evening and players.any(func(p): return new_to_evening(p.player_index))):
		_grid_left -= delta
		if _grid_left <= 0.0:
			_grid_left = GRID_SECONDS
			_next_grid = _new_grid()
			_next_column = 0
		if _next_grid != null:
			_next_column = _fill_columns(_next_grid, _next_column, GRID_COLUMNS_A_FRAME, players)
			if _next_column >= _next_grid.region.size.x:
				_grid = _next_grid
				_next_grid = null
	var claimed := {}
	steps.clear()
	for player: Player in players:
		if serving:
			_follow_lesson(player)
		var arrow := _arrow_for(player)
		var step := {}
		if serving and guides(player.player_index):
			step = _by_the_stairs(player, next_step(player, claimed))
		elif evening and new_to_evening(player.player_index):
			step = _by_the_stairs(player, _evening_step(player))
			_check_evening(player)
		if _evening_cheer.has(player.player_index) and not player.movement_locked and not player.in_conversation():
			_evening_cheer.erase(player.player_index)
			_celebrate(player, "evening_done_title", "evening_done")
		steps[player.player_index] = step
		if step.has("claim"):
			claimed[step["claim"]] = true
		_show(player, arrow, step, delta)
	for index in _arrows.keys():
		if not players.any(func(p): return p.player_index == index):
			_arrows[index].queue_free()
			_arrows.erase(index)
			_routes.erase(index)


# Where this player should go next and why: { target (Interactable), key, hint, claim? },
# or {} when there's nothing for them. `claimed` holds jobs another player was
# already sent to.
func next_step(player: Player, claimed: Dictionary) -> Dictionary:
	var index := player.player_index
	var held := player.held_item
	var leading := customer_manager.leading(index)
	# Only a table they can sit at (a dirty one's prompt asks for the dish bin);
	# none free, and the arrow goes on to the jobs below (clearing one, say).
	var seats := _tables().filter(func(t): return t.can_seat(index)) if leading != null else []
	if not seats.is_empty():
		var partner: Customer = customer_manager._leading_partner.get(index)
		var names := leading.display_name + (" and " + partner.display_name if is_instance_valid(partner) else "")
		return _nearest(player, seats, "lead", { "name": names })
	if _order_gone(held):  # The class or the show ended without it.
		return _step(_spot(TrashBin), "trash")
	if held is CookedDish:
		var order: Order = held.order
		if order.customer != null and is_instance_valid(order.customer):
			return _step(order.customer.interactable, "serve", { "name": order.customer.display_name })
		if order.caller.get("kind", "") == BirthdayCakes.KIND:  # A regular's birthday cake: to their table.
			var birthday := customer_manager.get_children().filter(func(c): return c is Customer and c.regular_id == order.caller.get("regular_id", "") and c.is_seated())
			return _step(birthday[0].interactable, "serve", { "name": birthday[0].display_name }) if not birthday.is_empty() else {}
		if order.caller.get("kind", "") == "class":  # Stage 4's cooking class.
			var lesson := get_tree().current_scene.find_child("CookingClass", true, false) as CookingClass
			return _step(lesson.interactable, "class") if lesson != null else {}
		if order.caller.get("kind", "") == "tv":  # Stage 5's TV show.
			var show := get_tree().current_scene.find_child("TvShow", true, false) as TvShow
			return _step(show.interactable, "tv") if show != null else {}
		return _step(_spot(TakeoutCounter), "bag")
	if held is TakeoutBag:
		if held.is_delivery() and DeliveryCar.is_far(held.dish.order) and delivery_manager.car != null:  # Across town: the van.
			return _step(delivery_manager.car.interactable, "van")
		var courier := delivery_manager.courier_for(held.dish.order) if held.is_delivery() else null
		return _step(courier.interactable, "courier") if courier != null else {}
	if held is Ingredients:
		if held.needs_chopping():
			var boards := _all(ChoppingBoard)
			return _nearest(player, _free(boards), "chop" if _any_free(boards) else "chop_wait", { "verb": held.prep_verb() })
		if _out_of_plates() and held.order.customer != null:  # Dine-in needs a plate: park it, go and wash some.
			var pass_counter := _first(PassCounter) as PassCounter
			if pass_counter != null and pass_counter._free_slot() != null:
				return _step(pass_counter.interactable, "park")
		var stations := _all(CookingStation).filter(func(s): return s.makes(held.order.dish))
		return _nearest(player, _free(stations), "cook" if _any_free(stations) else "cook_wait", { "station": CookingStation.station_of(held.order.dish), "dish": held.order.dish.get("name", "it") })
	if held is Drink:
		var drink_id: String = held.drink.get("id", "")
		return _nearest(player, _customers(Customer.State.WAITING_FOR_DRINK).filter(func(c): return c.drink.get("id", "") == drink_id), "give_drink")
	if held is Receipt:
		if customer_manager.bills_to_print() < 0 and _customers(Customer.State.WANTS_BILL).is_empty():
			return _step(customer_manager.order_counter.interactable, "bill_back")  # Nobody left to take it.
		return _nearest(player, _customers(Customer.State.WANTS_BILL), "give_bill")
	if held is DishBin:
		var dirty := _tables().filter(func(t): return not t.dishes.is_empty() and t.helper == null)
		if not held.is_full() and not dirty.is_empty() and not (_out_of_plates() and not held.dishes.is_empty()):
			return _nearest(player, dirty, "clear")
		return _step(_spot(Sink), "wash" if not held.dishes.is_empty() else "bin_back")
	if held != null:
		return {}

	# Free hands: the most pressing job nobody else is heading for.
	if DayCycle.is_new_day_waiting():
		return _step(customer_manager.order_counter.interactable, "open_up")
	var wheel := _first(TicketWheel) as TicketWheel
	if not player.tickets.is_empty() and wheel != null and wheel.has_empty_clip():
		return _step(wheel.interactable, "clip")
	var car := delivery_manager.car
	var driving := car.job_for(index) if car != null else ""
	if driving == "wait":  # At the wheel till someone hops in.
		return _wait("van_wait", {})
	# The first customer comes first; while they sit, eat or wait, the arrow shows
	# what else needs doing (so a new chef isn't left standing while others wait).
	var lesson_wait := {}
	if _lessons.has(index) and not _lessons[index].get("done", false):
		var lesson_step := _lesson_step(player)
		if lesson_step.is_empty() or lesson_step.has("target"):
			return lesson_step
		lesson_wait = lesson_step
	var phone := _first(Phone) as Phone
	var jobs: Array[Array] = []  # Most pressing first; each a list of { target, hint, claim }.
	jobs.append([_job(phone.interactable if phone != null and phone.is_ringing() else null, "phone", "phone")])
	var front: Array = []
	# (No clip free on the wheel: no food order can be taken till a dish is done.)
	var ordering := _customers(Customer.State.WAITING_FOOD_ORDER) if not TicketWheel.is_full(get_tree()) else []
	for customer in _customers(Customer.State.WAITING_DRINK_ORDER) + ordering:
		var hint := "drink_order" if customer.state == Customer.State.WAITING_DRINK_ORDER else "food_order"
		front.append(_job(customer.interactable, hint, customer, { "name": customer.display_name }))
	var counter := customer_manager.order_counter.interactable
	for bill in customer_manager.bills_to_print():
		front.append(_job(counter, "print_bill", "bill_%d" % bill))
	if customer_manager.next_to_seat() != null:
		var waiting := _customers(Customer.State.WAITING_TO_BE_SEATED).filter(func(c): return not c.is_walking())
		for i in waiting.size():  # One chef per customer in line.
			front.append(_job(counter, "seat", "seat_%d" % i))
	jobs.append(front)
	# An app order waiting: nothing to walk to, just the phone button to press.
	# (Not while the wheel can't take it: an across-town basket needs a clip for every dish.)
	var app_waiting := phone != null and phone.moober != null and phone.moober.can_open()
	jobs.append([{ "target": null, "button": "phone", "key": "app_order", "claim": "app_order",
			"hint": _hint("app_order", { "button": InputSetup.phone_hint(index) }) }] if app_waiting else [])
	var cleaning: Array = []
	var plates_first := _out_of_plates()  # No clean plates: washing up comes before more cooking.
	if plates_first:
		jobs.append(cleaning)
	var pass_counter := _first(PassCounter) as PassCounter
	var on_pass: Array = pass_counter.items() if pass_counter != null else []
	if plates_first:  # Parked ingredients wait there till there's a plate for them.
		on_pass = on_pass.filter(func(item): return not (item is Ingredients and item.order.customer != null))
	var party_room := _first(PartyRoom) as PartyRoom  # Upstairs, everyone's eaten: the cake (the meal can't end till it's out).
	jobs.append([_job(party_room.cake_job() if party_room != null else null, "cake", "cake")])
	jobs.append([_job(pass_counter.interactable if not on_pass.is_empty() else null, "pick_up", "pass")])
	# What the prep cook chopped, waiting on a board for the stove (see PrepCook).
	var prepped: Array = []
	for board in _all(ChoppingBoard).filter(func(b): return is_instance_valid(b) and b.is_inside_tree() and b.prepped != null):
		prepped.append(_job(board.interactable, "take_prep", "prep_%s" % board.name, { "what": board.prepped.display_name() }))
	jobs.append(prepped)
	# A drink someone's waited a while for, longer than anyone's waited for a dish nobody's started, comes
	# before the next dish: it's quick, and they can't order food till it's there. (Always drinks first, and the dishes pile up.)
	var drinks := DrinkStation.with_work_for(get_tree(), index)
	var drink_job := [_job(drinks.interactable if drinks != null else null, "make_drink", "drinks")]
	var dish_wait := 0.0
	for order: Order in order_board.orders:
		if order.state == Order.State.WAITING and order.customer != null and is_instance_valid(order.customer):
			dish_wait = maxf(dish_wait, order.customer.wait_seconds)
	var drinks_first := drinks != null and drinks.longest_wait() > maxf(float(settings().get("drink_first_after", 30.0)), dish_wait)
	if drinks_first:
		jobs.append(drink_job)
	# One chef per order waiting for its ingredients, up to one per freezer (a bigger kitchen has two).
	var gathering: Array = []
	var waiting_orders := order_board.orders.filter(func(o): return o.state == Order.State.WAITING and o.on_wheel).size()
	var freezers := _all(Freezer).filter(func(n): return is_instance_valid(n) and n.is_inside_tree())
	freezers.sort_custom(func(a, b): return _distance(player, a.interactable) < _distance(player, b.interactable))
	for i in mini(waiting_orders, freezers.size()):
		gathering.append(_job(freezers[i].interactable, "freezer", "freezer_%d" % i))
	jobs.append(gathering)
	if not drinks_first:
		jobs.append(drink_job)
	var sink := _first(Sink) as Sink
	for table in _tables():
		if table.helper != null:
			continue  # Staff have it (see Busser).
		if not table.dishes.is_empty() and sink != null and sink.bins_here > 0:
			cleaning.append(_job(sink.interactable, "take_bin", table))
		elif table.dishes.is_empty() and not table.spills.is_empty():
			cleaning.append(_job(table.interactable, "wipe", table))
	if not plates_first:
		jobs.append(cleaning)
	var chats: Array = []  # Quiet moment: a regular eating would like a word.
	for customer in _customers(Customer.State.EATING).filter(func(c): return c.can_chat()):
		chats.append(_job(customer.interactable, "chat", customer, { "name": customer.display_name }))
	jobs.append(chats)
	var apprentice := _first(Apprentice) as Apprentice  # Stage 5: her mishaps are how she learns.
	jobs.append([_job(apprentice.mishap_job() if apprentice != null else null, "mishap", "mishap", { "name": Apprentice.name_of() })])
	# Bags in the van (or cart) and nothing left to cook: someone has to take them, or the night never ends.
	jobs.append([_job(car.interactable if not driving.is_empty() else null, "van_" + driving, "van", { "vehicle": DeliveryCar.vehicle_word() })])
	var menu_board := MenuBoard.find(get_tree())
	jobs.append([_job(menu_board.interactable if menu_board != null and menu_board.is_waiting() and menu_board.session == null else null, "write_menu", "menu")])
	jobs.append([_job(counter if day_manager.bell_ready() else null, "ring_bell", "bell")])
	for level in jobs:
		var open := level.filter(func(job): return (job["target"] != null or job.has("button")) and not claimed.has(job["claim"]))
		if not open.is_empty():
			open.sort_custom(func(a, b): return _distance(player, a["target"]) < _distance(player, b["target"]))
			if lesson_wait.is_empty():
				return open[0]
			var meanwhile: Dictionary = open[0].duplicate()
			var first: Customer = _lessons[index]["customer"] if is_instance_valid(_lessons[index]["customer"]) else null
			meanwhile["hint"] = String(settings().get("meanwhile", "{job} (then back to {name})")).format({ "job": meanwhile["hint"], "name": first.display_name if first != null else "" })
			return meanwhile
	return lesson_wait


# After hours, a dish on for the cooking class or the TV show (or one that
# came too late still in someone's hands): the arrow helps with it like by day.
func _evening_cooking() -> bool:
	if not is_evening():
		return false
	return order_board.orders.any(func(o): return String(o.caller.get("kind", "")) in ["class", "tv"]) \
		or get_tree().get_nodes_in_group(Player.GROUP).any(func(p): return p is Player and _order_gone(p.held_item))


# Food or ingredients for a class or show that's over (nobody will take it).
func _order_gone(held: RefCounted) -> bool:
	if not (held is CookedDish or held is Ingredients) or held.order == null:
		return false
	return String(held.order.caller.get("kind", "")) in ["class", "tv"] and not held.order in order_board.orders


# --- Upstairs -----------------------------------------------------------------

# The rooms built far off that a chef fades to (the party room, the roof, the
# café): a step in another one than the chef's in goes by the stairs, so the
# arrow points at those first, and the line says where the job is. From one
# upstairs room to the other, it's down first.
func _by_the_stairs(player: Player, step: Dictionary) -> Dictionary:
	var target: Interactable = step.get("target")
	if target == null:
		return step
	var here := _floor_of(player.global_position)
	var there := _floor_of(target.global_position)
	if here == there:
		return step
	var way := step.duplicate()
	var stairs: Interactable = here["out"] if not here.is_empty() else there["in"]
	if stairs == null:
		return step
	way["target"] = stairs
	way["job"] = target
	way["hint"] = String(settings().get("floors", {}).get("back" if not here.is_empty() else there["id"], "{job}")).format({ "job": step.get("hint", "") })
	return way


# Which far-off room `point` is in, and the ways in and out of it: { id, in, out },
# or {} for the restaurant and outdoors.
func _floor_of(point: Vector3) -> Dictionary:
	var party_room := _first(PartyRoom) as PartyRoom
	if party_room != null and party_room.is_upstairs(point):
		return { "id": "party", "in": party_room.stairs_up, "out": party_room.stairs_down }
	if Rooftop.is_up(point):
		return { "id": "roof", "in": Rooftop.current.stairs_up, "out": Rooftop.current.stairs_down }
	var cafe := _first(Cafe) as Cafe
	if cafe != null and cafe.way_out(point) != null:
		return { "id": "cafe", "in": null, "out": cafe.way_out(point) }
	return {}


# --- The first customer -----------------------------------------------------

# A new chef's first customer is theirs from greeting to a clean table: the
# Guide follows that one visit all the way (see _lesson_step) then the arrow
# is done with them for good. Not for those who only see the arrow because of
# the setting (it carries on with whatever's most pressing for them).
func _follow_lesson(player: Player) -> void:
	var index := player.player_index
	if not _lessons.has(index):
		if not is_new_chef(index):
			return
		var customer := customer_manager.greeting(index)
		if customer == null:
			customer = customer_manager.leading(index)
		if customer != null:
			_lessons[index] = { "customer": customer, "table": null }
		return
	var lesson: Dictionary = _lessons[index]
	if lesson.get("done", false):
		if lesson.get("celebrate", false) and not player.movement_locked and not player.in_conversation():
			lesson.erase("celebrate")
			_celebrate(player, "lesson_done_title", "lesson_done")
		return
	var customer: Customer = lesson["customer"] if is_instance_valid(lesson["customer"]) else null
	if customer != null and customer.seat != null and customer.seat.table != null:
		lesson["table"] = customer.seat.table
	var left := customer == null or customer.state in [Customer.State.LEAVING, Customer.State.GONE]
	var table: DiningTable = lesson["table"]
	if left and (table == null or (table.dishes.is_empty() and table.spills.is_empty())):
		lesson["done"] = true
		lesson["celebrate"] = true
		GameState.mark_guided(Accounts.id_of(index))  # They know the way now: no more arrow (unless the setting asks).


# Done with the first customer (or the first evening): a box in their view
# says so, with a chime, and waits for them to carry on. Its title and text
# are under these keys in the guide settings.
func _celebrate(player: Player, title_key: String, text_key: String) -> void:
	player.movement_locked = true
	var chime := AudioStreamPlayer.new()
	chime.stream = CookSounds.get_sound("ding")
	add_child(chime)
	chime.play()
	chime.finished.connect(chime.queue_free)
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, player.player_index, self), player.player_index)
	await box.tell(String(settings().get(title_key, "Tutorial complete!")), String(settings().get(text_key, "")))
	box.close()
	if is_instance_valid(player):
		player.movement_locked = false
		player.ignore_interact_until_released()


static func is_new_chef(player_index: int) -> bool:
	var account := Accounts.id_of(player_index)
	if account.is_empty():
		return GameState.day_number <= 1
	return not account in GameState.guided


# --- The first evening ---------------------------------------------------------

# After hours (before it's a new day), not during the summary.
static func is_evening() -> bool:
	return DayCycle.phase == DayCycle.Phase.AFTER_HOURS and not DayCycle.is_new_day_waiting()


# A chef who's served (done their first customer, or a shift) but hasn't been
# shown round an evening yet.
static func new_to_evening(player_index: int) -> bool:
	var account := Accounts.id_of(player_index)
	return not account.is_empty() and not is_new_chef(player_index) and not GameState.knows_evening(account)


# The first of the evening's things they haven't done yet that they can do
# now: the shop at the host stand, a free fishing spot (hands free), something
# growing outside. {} when none can be done just now.
func _evening_step(player: Player) -> Dictionary:
	var account := Accounts.id_of(player.player_index)
	for what in EVENING_STEPS:
		if GameState.knows_evening(account, what):
			continue
		match what:
			"shop":
				return _step(customer_manager.order_counter.interactable, "evening_shop")
			"fish":
				var spots := _all(FishingSpot).filter(func(s): return s.session == null)
				if player.held_item == null and not spots.is_empty():
					return _nearest(player, spots, "evening_fish")
			"forage":
				var growing := _growing(player)
				if not growing.is_empty():
					return _nearest(player, growing, "evening_forage")
	return {}


# The forage spots with something this chef could pick up now.
func _growing(player: Player) -> Array:
	return _all(ForageSpot).filter(func(s): return is_instance_valid(s) and not s.interactable.prompt_for(player.player_index).is_empty())


# Over once they've found the shop and fished, and picked something up (or
# there's nothing growing to pick).
func _check_evening(player: Player) -> void:
	var account := Accounts.id_of(player.player_index)
	if not (GameState.knows_evening(account, "shop") and GameState.knows_evening(account, "fish")):
		return
	if not GameState.knows_evening(account, "forage") and not _growing(player).is_empty():
		return
	GameState.learn_evening(account, "all")
	_evening_cheer[player.player_index] = true
	SaveGame.save_game()


# They did one of the evening's things (arrow or not): remembered for their
# account, or for everyone playing (-1: the shop is one screen for all).
func _on_did(what: String, player_index: int) -> void:
	if not what in EVENING_STEPS:
		return
	for player in get_tree().get_nodes_in_group(Player.GROUP):
		if player is Player and (player_index < 0 or player.player_index == player_index):
			var account := Accounts.id_of(player.player_index)
			if not GameState.knows_evening(account):
				GameState.learn_evening(account, what)


# The next thing for the lesson's customer, or a "wait" with no target while
# they sit down, eat, or someone else has their dish.
func _lesson_step(player: Player) -> Dictionary:
	var lesson: Dictionary = _lessons[player.player_index]
	var customer: Customer = lesson["customer"] if is_instance_valid(lesson["customer"]) else null
	var words := { "name": customer.display_name if customer != null else "" }
	if customer == null or customer.state in [Customer.State.LEAVING, Customer.State.GONE]:
		var table: DiningTable = lesson["table"]
		var sink := _first(Sink) as Sink
		if table != null and not table.dishes.is_empty() and sink != null:
			return _step(sink.interactable, "take_bin")
		if table != null and not table.spills.is_empty():
			return _step(table.interactable, "wipe")
		return {}
	match customer.state:
		Customer.State.WAITING_TO_BE_SEATED, Customer.State.FOLLOWING, Customer.State.WALKING_TO_SEAT:
			return _wait("wait_sitting", words)
		Customer.State.WAITING_DRINK_ORDER:
			return _lesson_job(customer.interactable, "drink_order", words, customer)
		Customer.State.WAITING_FOR_DRINK:
			var drinks := DrinkStation.with_work_for(get_tree(), player.player_index)
			if drinks != null:
				return _lesson_job(drinks.interactable, "make_drink", words, "drinks")
			return _wait("wait_drink", words)
		Customer.State.WAITING_FOOD_ORDER:
			return _lesson_job(customer.interactable, "food_order", words, customer)
		Customer.State.WAITING_FOR_FOOD:
			return _food_step(player, customer, words)
		Customer.State.EATING:
			return _wait("wait_eating", words)
		Customer.State.WANTS_BILL:
			if customer_manager.bills_to_print() > 0:
				return _lesson_job(customer_manager.order_counter.interactable, "print_bill", words, "bill_0")
			return _wait("wait_bill", words)
	return {}


# Their dish, wherever it's got to: on the wheel waiting for its ingredients,
# cooking, or ready on the pass.
func _food_step(player: Player, customer: Customer, words: Dictionary) -> Dictionary:
	var order: Order = null
	for o in order_board.orders:
		if o.customer == customer:
			order = o
	if order == null:
		words["dish"] = "food"
		return _wait("wait_food", words)
	words["dish"] = order.dish.get("name", "it")
	if order.state == Order.State.WAITING and order.on_wheel:
		var freezer := _nearest_of(player, _all(Freezer)) as Freezer
		return _lesson_job(freezer.interactable if freezer != null else null, "freezer", words, "freezer_0")
	var pass_counter := _first(PassCounter) as PassCounter
	if pass_counter != null and pass_counter.holds_order(order):
		return _lesson_job(pass_counter.interactable, "pick_up", words, "pass")
	return _wait("wait_food", words)


# Claimed like the same job outside the lesson (see next_step), so nobody else is sent too.
func _lesson_job(target: Interactable, hint: String, words: Dictionary, claim: Variant) -> Dictionary:
	var step := _step(target, hint, words)
	if not step.is_empty():
		step["claim"] = claim
	return step


# Nothing to walk to yet: just the line saying what's happening.
func _wait(hint: String, words: Dictionary) -> Dictionary:
	return { "key": hint, "hint": _hint(hint, words) }


func _job(target: Interactable, hint: String, claim: Variant, words := {}) -> Dictionary:
	return { "target": target, "key": hint, "hint": _hint(hint, words), "claim": claim }


func _step(target: Interactable, hint: String, words := {}) -> Dictionary:
	return { "target": target, "key": hint, "hint": _hint(hint, words) } if target != null else {}


# The nearest of `nodes` (each with an interactable) to the player.
func _nearest(player: Player, nodes: Array, hint: String, words := {}) -> Dictionary:
	if nodes.is_empty():
		return {}
	nodes.sort_custom(func(a, b): return _distance(player, a.interactable) < _distance(player, b.interactable))
	return _step(nodes[0].interactable, hint, words)


# The stoves or boards nobody is cooking at (in co-op, the nearest one may be
# in use); all of them if every one is, to wait by.
func _free(nodes: Array) -> Array:
	nodes = nodes.filter(func(n): return is_instance_valid(n) and n.is_inside_tree())  # (One not bought yet is out of the kitchen.)
	var free := _open(nodes)
	return free if not free.is_empty() else nodes


# The ones of `nodes` (stoves or boards) someone could start at right now.
func _open(nodes: Array) -> Array:
	return nodes.filter(func(n): return is_instance_valid(n) and n.is_inside_tree() and n.session == null and (not "minigame" in n or n.minigame == null) and not _prep_cooks(n))


# Whether any is free (or there are none: then there's nothing to wait for).
func _any_free(nodes: Array) -> bool:
	var here := nodes.filter(func(n): return is_instance_valid(n) and n.is_inside_tree())
	return here.is_empty() or not _open(here).is_empty()


# A board the prep cook is at, or has left something on (see PrepCook).
func _prep_cooks(node: Node) -> bool:
	return (node is ChoppingBoard and (node.prepped != null or node.helper != null)) or (node is CookingStation and node.hired_cook != null)  # (Or the hired cook's stove: HiredCook.)


func _hint(hint: String, words: Dictionary) -> String:
	return String(settings().get("hints", {}).get(hint, hint)).format(words)


func _distance(player: Player, target: Interactable) -> float:
	return Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(target.global_position.x, target.global_position.z))


# The rack's empty and there are dirty plates about to wash (on tables or in
# someone's bin), so a dine-in dish can't be cooked till some are washed.
func _out_of_plates() -> bool:
	var sink := _first(Sink) as Sink
	if sink == null or sink.plates > 0:
		return false
	if _tables().any(func(t): return not t.dishes.is_empty()):
		return true
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		if node is Player and node.held_item is DishBin and not (node.held_item as DishBin).dishes.is_empty():
			return true
	return false


func _customers(state: Customer.State) -> Array:
	return customer_manager.get_children().filter(func(c): return c is Customer and c.state == state)


func _tables() -> Array:
	return _all(DiningTable)


# Furniture of one kind (it stays put, so it's found once).
func _all(type: Variant) -> Array:
	if not _found.has(type):
		_found[type] = get_parent().find_children("*", "", true, false).filter(func(n): return is_instance_of(n, type))
	return _found[type].duplicate()


# The one of these nodes (each with an interactable) nearest the player, or null.
func _nearest_of(player: Player, nodes: Array) -> Node:
	nodes = nodes.filter(func(n): return is_instance_valid(n) and n.is_inside_tree())
	nodes.sort_custom(func(a, b): return _distance(player, a.interactable) < _distance(player, b.interactable))
	return nodes[0] if not nodes.is_empty() else null


func _first(type: Variant) -> Node:
	var found := _all(type)
	return found[0] if not found.is_empty() else null


# Where a player uses the first piece of furniture of this kind, or null.
func _spot(type: Variant) -> Interactable:
	var found := _first(type)
	return found.interactable if found != null else null


func _arrow_for(player: Player) -> GuideArrow:
	if not _arrows.has(player.player_index):
		var arrow := GuideArrow.new()
		add_child(arrow)
		_arrows[player.player_index] = arrow
	return _arrows[player.player_index]


# Points the arrow along the route to the step, or hides it when there's
# nothing to do, they're busy, or they've got there.
func _show(player: Player, arrow: GuideArrow, step: Dictionary, delta: float) -> void:
	var target: Interactable = step.get("target")
	# There once its prompt is the one showing (not something else close by), or right on top of it.
	var arrived := target != null and (player.interactor.focused == target or _distance(player, target) <= ON_TOP)
	if target == null or arrived or player.movement_locked:
		arrow.hide_arrow()
		_routes.erase(player.player_index)
		if target == null and step.has("hint") and not player.movement_locked:  # A wait: just the line.
			arrow.show_hint(player, step["hint"], view_manager.view_for(player.player_index) if view_manager != null else null)
		return
	var route: Dictionary = _routes.get(player.player_index, {})
	route["left"] = float(route.get("left", 0.0)) - delta
	if route.get("target") != target or route["left"] <= 0.0:
		route = { "target": target, "left": ROUTE_SECONDS, "points": _route(player.global_position, target.global_position) }
		_routes[player.player_index] = route
	arrow.point(player, _heading(player.global_position, route["points"], target.global_position), step["hint"],
			view_manager.view_for(player.player_index) if view_manager != null else null)


# Which way to walk: toward the route a little way ahead (straight at the target without one).
func _heading(from: Vector3, points: Array, goal: Vector3) -> Vector3:
	var here := Vector2(from.x, from.z)
	var aim := Vector2(goal.x, goal.z)
	for point: Vector2 in points:
		if here.distance_to(point) >= LOOK_AHEAD:
			aim = point
			break
	var heading := Vector3(aim.x - here.x, 0.0, aim.y - here.y)
	return heading.normalized() if heading.length() > 0.01 else Vector3.FORWARD


# The walking grid all at once: which squares a chef fits in.
func _build_grid(players: Array) -> void:
	var grid := _new_grid()
	_fill_columns(grid, 0, grid.region.size.x, players)
	_grid = grid


func _new_grid() -> AStarGrid2D:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, ceili(AREA.size.x / CELL), ceili(AREA.size.y / CELL))
	grid.cell_size = Vector2.ONE
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	return grid


# Marks the squares chefs don't fit in, for count columns from first.
# Returns the column after the last one done.
func _fill_columns(grid: AStarGrid2D, first: int, count: int, players: Array) -> int:
	var last := mini(first + count, grid.region.size.x)
	var shape := CylinderShape3D.new()  # From just off the floor to head height, so low chair seats count.
	shape.radius = BODY_RADIUS
	shape.height = BODY_TOP - BODY_BOTTOM
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.exclude = players.map(func(p): return p.get_rid())
	var space := get_world_3d().direct_space_state
	for x in range(first, last):
		for y in grid.region.size.y:
			query.transform = Transform3D(Basis(), _world(Vector2i(x, y)) + Vector3(0.0, (BODY_TOP + BODY_BOTTOM) / 2.0, 0.0))
			grid.set_point_solid(Vector2i(x, y), not space.intersect_shape(query, 1).is_empty())
	return last


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori((at.x - AREA.position.x) / CELL), floori((at.z - AREA.position.y) / CELL))


func _world(cell: Vector2i) -> Vector3:
	return Vector3(AREA.position.x + (cell.x + 0.5) * CELL, 0.0, AREA.position.y + (cell.y + 0.5) * CELL)


# The nearest square a chef can stand on (a seated customer is in their chair).
func _open_cell(at: Vector3) -> Vector2i:
	var cell := _cell(at)
	for ring in 8:
		var best := Vector2i(-1, -1)
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				var c := cell + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == ring and _grid.is_in_boundsv(c) and not _grid.is_point_solid(c):
					if best.x < 0 or _world(c).distance_to(at) < _world(best).distance_to(at):
						best = c
		if best.x >= 0:
			return best
	return cell


# The walking route as floor points (x, z), or [] if there's none (then
# straight there). To and from the places past the back fence (the pond, the
# woods: OutdoorAreas) it goes by their trails; within one, straight there.
func _route(from: Vector3, to: Vector3) -> Array:
	var from_area := OutdoorAreas.area_at(from)
	var to_area := OutdoorAreas.area_at(to)
	if from_area.is_empty() and to_area.is_empty():
		return _grid_route(from, to)
	if from_area == to_area:
		return []
	var points := []
	var here := from
	if not from_area.is_empty():  # Back up this trail first.
		var back := OutdoorAreas.trail_to(from)
		back.reverse()
		points.append_array(_ahead(back, from))
		here = Vector3(back.back().x, 0.0, back.back().y)
	if to_area.is_empty():
		points.append_array(_grid_route(here, to))
	else:
		var trail := OutdoorAreas.trail_to(to)
		points.append_array(_grid_route(here, Vector3(trail[0].x, 0.0, trail[0].y)))
		points.append_array(trail)
	points.append(Vector2(to.x, to.z))
	return points


# The rest of a trail from `at`: from the end of the stretch they're on, or
# from the nearest point when they're off it (among the trees, say).
static func _ahead(trail: Array, at: Vector3) -> Array:
	var here := Vector2(at.x, at.z)
	var stretch := 0
	var off := INF
	for i in range(trail.size() - 1):
		var gap := here.distance_to(Geometry2D.get_closest_point_to_segment(here, trail[i], trail[i + 1]))
		if gap < off:
			off = gap
			stretch = i
	if off <= OFF_TRAIL:
		return trail.slice(stretch + 1)
	var nearest := 0
	for i in trail.size():
		if here.distance_to(trail[i]) < here.distance_to(trail[nearest]):
			nearest = i
	return trail.slice(nearest)


# Whether a new chef's first customer sat at this table and the lesson isn't
# over: they learn to clear it themselves, so staff leave it to them.
func is_lesson_table(table: DiningTable) -> bool:
	for lesson in _lessons.values():
		if not lesson.get("done", false) and lesson.get("table") == table:
			return true
	return false


# Whether a new chef's lesson is about this order (their first customer's):
# the prep cook leaves it to them, so they learn the freezer and the board.
func is_lesson_order(order: Order) -> bool:
	for lesson in _lessons.values():
		if not lesson.get("done", false) and order.customer != null and lesson.get("customer") == order.customer:
			return true
	return false


# A walking route for someone else (staff: see Busser), as floor points from
# `from` round the furniture to the nearest spot they can stand by `to` (a
# table, the sink); just `to` if there's no way. The grid's built now if
# nobody's needed it yet.
func walking_route(from: Vector3, to: Vector3) -> Array[Vector3]:
	if _grid.region.size == Vector2i.ZERO:
		_build_grid(get_tree().get_nodes_in_group(Player.GROUP).filter(func(p): return p is Player))
	var points: Array[Vector3] = []
	for point in _grid_route(from, to):
		points.append(Vector3(point.x, 0.0, point.y))
	if points.size() > 1:
		points.pop_front()  # Where they're standing.
	if points.is_empty():
		points.append(Vector3(to.x, 0.0, to.z))
	return points


# A route on the walking grid (the building and the back garden), or [].
func _grid_route(from: Vector3, to: Vector3) -> Array:
	if _grid.region.size == Vector2i.ZERO:
		return []
	var start := _open_cell(from)
	var end := _open_cell(to)
	if not _grid.is_in_boundsv(start) or not _grid.is_in_boundsv(end):
		return []
	# Customers on their feet (in line, walking) are in the way too, just for this route.
	var blocked: Array[Vector2i] = []
	for customer in customer_manager.get_children():
		if customer is Customer and not customer.is_seated():
			var at := _cell(customer.global_position)
			for dx in range(-CUSTOMER_CELLS, CUSTOMER_CELLS + 1):
				for dy in range(-CUSTOMER_CELLS, CUSTOMER_CELLS + 1):
					var c := at + Vector2i(dx, dy)
					if c != start and c != end and _grid.is_in_boundsv(c) and not _grid.is_point_solid(c):
						_grid.set_point_solid(c)
						blocked.append(c)
	var path := _grid.get_id_path(start, end, true)
	for c in blocked:
		_grid.set_point_solid(c, false)
	var points: Array = []
	for cell in path:
		var at := _world(cell)
		points.append(Vector2(at.x, at.z))
	return points

# BirthdayCakes: a regular's birthday cake (data/birthday_cake.json). When a
# regular sits down on their birthday, a ticket for a cake with their name on
# it goes on the wheel (optional: nothing happens if it's never made). It's
# gathered and baked like any dish, at the oven (data/recipes/birthday_cake.tres:
# batter, bake, ice, pipe their name, the candle). Carried to their table,
# CustomerManager hands it over (give): their "birthday_cake" line (its "set"
# applies, e.g. Stitches keeping the candle), friendship by how well it came
# out, and it's theirs for the year (record "cake_year").
class_name BirthdayCakes
extends RefCounted

const PATH := "res://data/birthday_cake.json"
const KIND := "birthday"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var file := FileAccess.open(PATH, FileAccess.READ)
		if file != null:
			_data = JSON.parse_string(file.get_as_text())
	return _data


static func text(key: String, values: Dictionary = {}) -> String:
	return String(data().get("words", {}).get(key, "")).format(values)


static func dish() -> Dictionary:
	return data().get("dish", {}).duplicate(true)


static func _year() -> int:
	return int(GameClock.calendar_date().left(4))


# Whether this regular's had their cake this year.
static func had_cake(record: Dictionary) -> bool:
	return int(record.get("cake_year", 0)) == _year()


static func is_birthday(record: Dictionary) -> bool:
	var day: String = record.get("birthday", "")
	return not day.is_empty() and day == GameClock.calendar_date().substr(5)


# The cake order for this regular on the board, or null.
static func order_for(board: OrderBoard, regular_id: String) -> Order:
	if board == null:
		return null
	for order in board.orders:
		if order.caller.get("kind", "") == KIND and order.caller.get("regular_id", "") == regular_id:
			return order
	return null


# Whether `item` is this customer's birthday cake.
static func is_cake_for(item: Variant, customer: Customer) -> bool:
	var plate := item as CookedDish
	return plate != null and plate.order != null and customer != null and customer.is_regular() \
		and plate.order.caller.get("kind", "") == KIND and plate.order.caller.get("regular_id", "") == customer.regular_id


# A regular just sat down: on their birthday (and no cake yet this year), the
# cake's ticket goes on the wheel (any_day: whatever the date, for the debug
# panel). Returns the order, or null.
static func offer(board: OrderBoard, customer: Customer, any_day := false) -> Order:
	if board == null or not customer.is_regular():
		return null
	var record: Dictionary = GameState.regulars.get(customer.regular_id, {})
	if record.is_empty() or (not any_day and (not is_birthday(record) or had_cake(record))) or order_for(board, customer.regular_id) != null:
		return null
	var who := String(record.get("name", customer.display_name))
	var order := board.add_delivery(dish(), { "kind": KIND, "name": text("order_name", { "name": who }), "regular_id": customer.regular_id, "pipe_name": who })
	board.clip(order)  # Straight on the wheel: nobody has to carry its ticket.
	GameEvents.announce(text("offered", { "name": who }))
	return order


# How much friendship a cake this good earns.
static func points_for(quality: float) -> int:
	return roundi(lerpf(float(data().get("min_friendship", 6)), float(data().get("max_friendship", 15)), clampf(quality, 0.0, 1.0)))


# It's been given: friendship, and theirs for the year. Returns the points.
static func given(record: Dictionary, quality: float) -> int:
	var points := points_for(quality)
	RegularMemory.change_relationship(record, points)
	record["cake_year"] = _year()
	return points

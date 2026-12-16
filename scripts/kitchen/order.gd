# Order: one dish someone has asked for, and how far along it is.
# WAITING (needs ingredients) -> GATHERED (ingredients on the way to the stove)
# -> COOKING -> READY (plate waiting to be served, or picked up for delivery).
# Its ticket goes in the pocket of whoever took it, and the kitchen only starts
# on it once that ticket is clipped on the TicketWheel (on_wheel).
class_name Order
extends RefCounted

enum State { WAITING, GATHERED, COOKING, READY }

var customer: Customer        # Who's eating it here, or null for a delivery.
var caller: Dictionary = {}   # For a delivery: who phoned it in, { kind, id, name, species, regular_id }.
var dish: Dictionary  # From GameData.dishes
var state: State = State.WAITING
var number := 0               # On its ticket, e.g. #3. Counts up through the shift.
var on_wheel := false
var fresh := false  # It took a crop from the kitchen garden (KitchenGarden.freshen): a bigger tip.
var pantry_items: Array[String] = []  # What it took from the pantry when it was ordered (see Pantry), e.g. ["bluegill"].


func _init(for_customer: Customer, ordered_dish: Dictionary, delivery_caller: Dictionary = {}) -> void:
	customer = for_customer
	dish = ordered_dish
	caller = delivery_caller


func is_delivery() -> bool:
	return customer == null


# "Mabel" for a regular eating here, "Mouse" for anyone else, "Pip (delivery)"
# for a phone order, "To go" for one the chefs ordered themselves (TakeoutCounter).
func for_name() -> String:
	if caller.get("kind", "") in ["takeout", "class", "tv", "birthday"]:  # (A birthday cake: BirthdayCakes. A cooking class: CookingClass; the TV show: TvShow.)
		return caller.get("name", "To go")
	if is_delivery():
		return "%s (delivery)" % caller.get("name", "?")
	return customer.display_name if not customer.display_name.is_empty() else customer.species.get("name", "?")

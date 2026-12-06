# StarUnlocks: what each star of the rating (Rating) brings, gathered from the
# data so nothing is listed twice by hand:
#   - shop items that wait for it (data/upgrades.json "stars": upgrades, staff,
#     dishes and drinks),
#   - the decor tier it opens (data/decor.json "tier"),
#   - the renovation it lets you buy (data/stages.json "stars", once built),
#   - and anything else written for it in data/rating.json "brings" (seating,
#     the five-star reward...).
# Shown on the Rating page (the next star), at the star award (what just
# opened) and at the bottom of the shop (the next star's items). Pure logic.
class_name StarUnlocks
extends RefCounted


# Everything star n brings, as short phrases ("Fourth Stove", "6 new decor pieces").
static func brings(star: int) -> Array[String]:
	var out: Array[String] = []
	var items := shop_items(star)
	if not items.is_empty():
		out.append(", ".join(items))
	var decor := decor_count(star)
	if decor > 0:
		out.append("%d new decor piece%s" % [decor, "" if decor == 1 else "s"])
	for record in Stages.all():
		if int(record.get("stars", 0)) == star and int(record.get("stage", 1)) > 1 and record.get("built", false):
			out.append("the %s renovation" % record.get("name", "next"))
	for extra in Rating.settings().get("brings", {}).get(str(star), []):
		out.append(String(extra))
	return out


# Names of the shop items (upgrades, staff, dishes, drinks) that need exactly star n.
static func shop_items(star: int) -> Array[String]:
	var names: Array[String] = []
	for item in GameData.upgrades + GameData.shop_dishes() + GameData.shop_drinks():
		if GameData.stars_needed(item["id"]) == star:
			names.append(String(item["name"]))
	return names


# Shop items waiting for the next star that have otherwise arrived: the shop
# shows them as greyed entries ("Needs 2 stars") with price and description,
# so you know what you're working toward. Upgrades and staff, then dishes, drinks.
static func waiting_items() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for item in GameData.upgrades + GameData.shop_dishes() + GameData.shop_drinks():
		var id: String = item["id"]
		if GameData.stars_needed(id) == GameState.stars + 1 and GameData.arrived(id):
			items.append(item)
	return items


# The names of waiting_items().
static func waiting_in_shop() -> Array[String]:
	var names: Array[String] = []
	for item in waiting_items():
		names.append(String(item["name"]))
	return names


# What a shop item costs: upgrades and staff have a "price", dishes and drinks an "unlock_cost".
static func price_of(item: Dictionary) -> int:
	return int(item.get("price", item.get("unlock_cost", 0)))


# How many decor pieces open at star n (gifts come from people, not the shop).
static func decor_count(star: int) -> int:
	return Decor.items().filter(func(item): return int(item.get("tier", 1)) == star and not item.get("gift", false)).size()


# "Star 3 brings: Fourth Stove, Egg Tarts; 4 new decor pieces." or "" when nothing's set.
static func line(star: int) -> String:
	var list := brings(star)
	if list.is_empty():
		return ""
	return String(Rating.settings().get("brings_line", "Star {star} brings: {list}.")).format({ "star": star, "list": "; ".join(list) })


# What the award box adds once star n is given: [speaker, text] lines.
static func award_lines(star: int) -> Array:
	var list := brings(star)
	if list.is_empty():
		return []
	var text := String(Rating.settings().get("unlocked_line", "(New with {stars} stars: {list}.)"))
	return [["", Rating.fill(text.format({ "list": "; ".join(list) }))]]

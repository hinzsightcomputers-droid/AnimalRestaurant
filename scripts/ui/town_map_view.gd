# TownMapView: the guest book's map page (GuestBook, data/visitors.json "map").
# A parchment map with the restaurant in the middle and dashed roads out to
# the towns visitors come from by bus. A town that's signed the book gets a red
# pin with how many of its visitors came and how many postcards they sent;
# the rest are grey dots, "no bus yet".
class_name TownMapView
extends Control

const PARCHMENT := Color("F3E3BF")
const EDGE := Color("B9935F")
const SEA := Color("A9CBD9")
const INK := Color("6B4A33")
const GREY := Color("A89A86")
const PIN := Color("D9483B")
const TREE := Color("8DAA6B")
const HILL := Color("D8C08F")
const SIZE := Vector2(620, 380)


func _init() -> void:
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# Visitors and postcards per town, from the guest book (not the famous guests).
static func tally() -> Dictionary:
	var counts := {}
	for entry in GameState.guest_book:
		if String(entry.get("kind", "")) == "famous":
			continue
		var town := String(entry.get("town", ""))
		var count: Dictionary = counts.get(town, { "visitors": 0, "postcards": 0 })
		count["visitors"] += 1
		if String(entry.get("postcard", "")) != "":
			count["postcards"] += 1
		counts[town] = count
	return counts


func _spot(at: Array) -> Vector2:
	var inset := Vector2(40, 34)
	return inset + Vector2(float(at[0]), float(at[1])) * (size - inset * 2.0)


func _draw() -> void:
	var font := UiStyle.body_font()
	var title_font := UiStyle.title_font()
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, PARCHMENT)
	# The sea down the bottom-left corner, with a wavy coast.
	var coast := PackedVector2Array([Vector2(0, size.y * 0.7)])
	for i in 9:
		var t := i / 8.0
		coast.append(Vector2(size.x * 0.34 * t, size.y * (0.74 + 0.26 * t) + sin(t * 9.0) * 6.0))
	coast.append(Vector2(0, size.y))
	draw_colored_polygon(coast, SEA)
	for i in 4:  # Little waves.
		var at := Vector2(18 + i * 26, size.y * 0.9 + (i % 2) * 12)
		draw_arc(at, 7, PI * 1.1, PI * 1.9, 6, SEA.darkened(0.2), 2.0)
	# Hills and trees, the same every time.
	var map: Dictionary = BusVisitors.data().get("map", {})
	var towns: Dictionary = map.get("towns", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 26:
		var at := Vector2(rng.randf_range(0.05, 0.95) * size.x, rng.randf_range(0.08, 0.92) * size.y)
		if Geometry2D.is_point_in_polygon(at, coast) or at.distance_to(size * 0.5) < 60 or towns.values().any(func(spot): return absf(at.x - _spot(spot).x) < 95 and at.y - _spot(spot).y > -30 and at.y - _spot(spot).y < 50):
			continue
		if i % 3 == 0:
			draw_colored_polygon(PackedVector2Array([at + Vector2(-18, 8), at + Vector2(0, -10), at + Vector2(18, 8)]), HILL)
		else:
			draw_line(at + Vector2(0, 6), at + Vector2(0, 11), INK.lightened(0.3), 2.0)
			draw_circle(at, 6, TREE)
	var home := _spot(map.get("home", [0.5, 0.5]))
	var counts := tally()
	for town in towns:  # Roads first, under everything.
		var visited := counts.has(town)
		draw_dashed_line(home, _spot(towns[town]), INK if visited else GREY, 2.0, 7.0)
	for town in towns:
		var at := _spot(towns[town])
		var count: Dictionary = counts.get(town, {})
		var below := String(BusVisitors.text("map_not_yet"))
		if count.is_empty():
			draw_circle(at, 6, GREY)
		else:
			draw_line(at, at + Vector2(0, -16), INK, 2.0)  # A pin stuck in the map.
			draw_circle(at + Vector2(0, -18), 7, PIN)
			draw_circle(at + Vector2(-2, -20), 2.2, Color(1, 1, 1, 0.7))
			below = BusVisitors.text("map_visited", { "visitors": _many(count["visitors"], "visitor"), "postcards": _many(count["postcards"], "postcard") })
		var width := 170.0
		var name_size := font.get_string_size(String(town), HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		var note_size := font.get_string_size(below, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var patch := maxf(name_size.x, note_size.x) + 10.0
		draw_rect(Rect2(at + Vector2(-patch * 0.5, 6), Vector2(patch, 34)), PARCHMENT)  # So the roads don't run through the words.
		draw_string(font, at + Vector2(-width * 0.5, 20), String(town), HORIZONTAL_ALIGNMENT_CENTER, width, 16, INK if not count.is_empty() else GREY)
		draw_string(font, at + Vector2(-width * 0.5, 36), below, HORIZONTAL_ALIGNMENT_CENTER, width, 12, INK.lightened(0.15) if not count.is_empty() else GREY)
	# The restaurant: a little house with a red roof.
	draw_rect(Rect2(home + Vector2(-14, -8), Vector2(28, 20)), Color("FFF6E2"))
	draw_rect(Rect2(home + Vector2(-14, -8), Vector2(28, 20)), INK, false, 2.0)
	draw_colored_polygon(PackedVector2Array([home + Vector2(-19, -7), home + Vector2(0, -24), home + Vector2(19, -7)]), PIN)
	draw_rect(Rect2(home + Vector2(-4, 2), Vector2(8, 10)), INK)
	draw_string(title_font, home + Vector2(-80, 32), BusVisitors.text("map_home"), HORIZONTAL_ALIGNMENT_CENTER, 160, 18, PIN.darkened(0.2))
	draw_rect(rect, EDGE, false, 4.0)


static func _many(n: int, word: String) -> String:
	return "%d %s%s" % [n, word, "" if n == 1 else "s"]

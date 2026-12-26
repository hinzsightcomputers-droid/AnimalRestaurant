extends Node

# Holiday finds (Forage.growing): an item with "holiday" grows only in that
# holiday's season. Little pumpkins in the grass before Halloween, not after.
#   godot --headless --path . res://tools/holiday_forage_check.tscn

var failures := 0


func _ready() -> void:
	await get_tree().process_frame
	var saved := GameState.date
	GameState.date = "2027-10-28"
	var ids := Forage.growing("meadow").map(func(i): return i["id"])
	_check("pumpkins before Halloween (%s)" % [ids], "little_pumpkin" in ids)
	_check("no eggs then", not "painted_egg" in ids)
	GameState.date = "2027-12-10"
	ids = Forage.growing("meadow").map(func(i): return i["id"])
	_check("no pumpkins in December", not "little_pumpkin" in ids)
	_check("the rest still grows (%d)" % ids.size(), ids.size() > 0)
	var model := Forage.make_model(GameData.forage.filter(func(i): return i["id"] == "little_pumpkin")[0], 0.4)
	_check("a pumpkin model (%d parts)" % model.get_child_count(), model.get_child_count() >= 6)
	model.free()
	GameState.date = saved
	print("HOLIDAY_FORAGE %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check(what: String, ok: bool) -> void:
	print("HOLIDAY_FORAGE   %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1

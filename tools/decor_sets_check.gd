extends Node

# Decor sets (Decor): names (data/decor.json set_names, a catalogue theme's
# set_name), "X of Y out" notes, and the whole set announced once.
#   godot --headless --path . res://tools/decor_sets_check.tscn

var failures := 0
var announced: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	GameEvents.message.connect(func(text): announced.append(text))
	_check("cozy is named (%s)" % Decor.set_title("cozy"), Decor.set_title("cozy") == "Cozy Corner")
	_check("a catalogue theme's own name (%s)" % Decor.set_title("garden"), Decor.set_title("garden") == "Woodland Garden")
	GameState.decor_placed = []
	GameState.decor_sets_done = []
	var cozy := Decor.items().filter(func(i): return i.get("set", "") == "cozy")
	_check("cozy has pieces (%d)" % cozy.size(), cozy.size() >= 3)
	var note := Decor.set_note(cozy[0])
	_check("note: %s" % note, note == "Cozy Corner set: 0 of %d out" % cozy.size())
	_check("no note off-set", Decor.set_note(Decor.get_item("big_planter")) == "")
	for item in cozy:
		GameState.decor_stored[item["id"]] = 1
		GameState.decor_place(item["id"], 0.0, 0.0, 0, -1)
	_check("note full: %s" % Decor.set_note(cozy[0]), Decor.set_note(cozy[0]).contains("%d of %d" % [cozy.size(), cozy.size()]))
	_check("marked done", "cozy" in GameState.decor_sets_done)
	var said := announced.filter(func(t): return "Cozy Corner" in t)
	_check("announced once (%s)" % [said], said.size() == 1)
	GameState.decor_take_back(0)
	GameState.decor_stored[cozy[0]["id"]] = 1
	GameState.decor_place(cozy[0]["id"], 0.0, 0.0, 0, -1)
	_check("not again after a put-back", announced.filter(func(t): return "Cozy Corner" in t).size() == 1)
	_check("saved", GameState.to_save_data().get("decor_sets_done", []).has("cozy"))
	print("SETS %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check(what: String, ok: bool) -> void:
	print("SETS   %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1

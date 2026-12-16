extends Node

# Co-op delivery navigating (DeliveryDrive with a navigator, data/navigator.json).
# Two orders. The navigator's note has a step per turn and the house; every
# crossroads gets a landmark; the first crossroads is driven the wrong way on
# purpose (the step starts again, still step 1), then autopilot drives the note
# and both are delivered. Pictures in SHOTS: nav_XX.png every couple of seconds.
#   SHOTS=<folder> godot --resolution 1600x900 res://tools/navigator_check.tscn

var ok := true


func _ready() -> void:
	GameState.debug_hour_block = "evening"
	var bags: Array = []
	for caller in [
		{ "kind": "townsfolk", "id": "amy", "name": "Amy", "species": "songbird", "regular_id": "" },
		{ "kind": "regular", "id": "mabel", "name": "Mabel", "species": "", "regular_id": "mabel" },
	]:
		bags.append(TakeoutBag.of_dish(CookedDish.new(Order.new(null, GameData.random_dish(), caller), 0.9)))
	var drive := DeliveryDrive.new()
	drive.bags = bags
	drive.navigator = int(OS.get_environment("NAV")) if not OS.get_environment("NAV").is_empty() else 1  # NAV=0: the one-chef preview.
	add_child(drive)
	await drive.shown
	await get_tree().create_timer(0.5).timeout
	_check("the note: %s" % " / ".join(PackedStringArray(drive._note_lines)), drive._note_lines.size() >= 2 and drive._note != null and "1." in drive._note.text)
	_check("the driver's view has no arrows, just '%s'" % drive._prompt.text.replace("\n", " | "), not "Turn left!" in drive._prompt.text and not "Turn right!" in drive._prompt.text)
	# The wrong way at the first crossroads.
	while not drive._listening:
		await get_tree().process_frame
	var want := drive._nav_want
	_check("a landmark stands at the first crossroads (%d)" % _landmarks(drive), _landmarks(drive) >= 1)
	while drive._listening:
		drive._pressed = 1 if want == 0 else -want
		await get_tree().process_frame
	var said := ""
	for i in 40:
		if "Wrong way" in drive._prompt.text:
			said = drive._prompt.text
			break
		await get_tree().create_timer(0.1).timeout
	_check("wrong way: '%s'" % said, "Wrong way" in said)
	_check("still on step 1", drive._note_step == 0)
	await _shot(0)
	drive.autopilot = true
	var shot := 1
	var steps_seen := 0
	while is_instance_valid(drive):
		await get_tree().create_timer(2.0).timeout
		if not is_instance_valid(drive):
			break
		steps_seen = maxi(steps_seen, drive._note_step)
		await _shot(shot)
		shot += 1
		if shot > 120:
			_check("finished in time", false)
			break
	_check("drove the note through (%d steps ticked)" % steps_seen, steps_seen >= 1)
	print("NAV %s" % ("ALL OK" if ok else "SOME FAILED"))
	get_tree().quit(0 if ok else 1)


func _landmarks(drive: DeliveryDrive) -> int:
	return drive._town.get_children().filter(func(n): return n.name.begins_with("Landmark_")).size()


func _shot(i: int) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png("%s/nav_%02d.png" % [OS.get_environment("SHOTS"), i])


func _check(what: String, passed: bool) -> void:
	print("NAV %s %s" % ["ok  " if passed else "FAIL", what])
	ok = ok and passed

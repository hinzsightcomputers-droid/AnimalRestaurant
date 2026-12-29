# Apprentice: stage 5's apprentice and the main story's ending
# (data/apprentice.json; her name, look and every word are PLACEHOLDER drafts).
#
# Training: from the first stage 5 day she stands by the pass while the
# restaurant's open. Every so often she has a mishap (announced, sometimes a
# mess on the floor): talk to her and pick how you react. Kind, playful and
# straight add to her hidden growth; scolding takes some away, brings the next
# mishap sooner, and after a few in a row shows the warning pop-up. Once her
# growth reaches the goal on enough days she's trained, and that night (after
# hours) she asks you up to the roof: the surprise party, her speech, the tears,
# the scrapbook (a page for each regular you've met) and the last line. After
# that she runs the restaurant on days nobody opens up (cover_missed_days, told
# the next morning). SeatingLayout adds her when the stage has "apprentice".
class_name Apprentice
extends Node3D

const PATH := "res://data/apprentice.json"
const CHECK_SECONDS := 1.0
const REACTIONS := ["kind", "playful", "straight", "scold"]
const PARTY_MIDDLE := Vector3(2.4, 0.0, 2.3)   # Where the chef stands up on the roof (its own coordinates).
const CONFETTI := [Color("E8574A"), Color("F4C04E"), Color("6DB36B"), Color("5AA6D6"), Color("E58BB4"), Color("FFFFFF")]
const PHOTO_PIXELS := Vector2i(320, 240)

static var _data: Dictionary = {}
static var current: Apprentice

var customer_manager: CustomerManager
var view_manager: ViewManager
var mishap: Dictionary = {}          # The one waiting for a reaction, or {}.
var partying := false
var reel_quiet := false              # A reel says when the mishaps come (start_mishap with an id).

var _figure: RegularFigure
var _talk_spot: Interactable
var _mishap_left := 0.0
var _check_left := 0.0
var _busy := false
var _told_trained := ""              # The date she last asked you up, so it's once a night.
var _party: Node3D
var _zoom := CameraZoomSettings.new()


static func data() -> Dictionary:
	if _data.is_empty():
		var file := FileAccess.open(PATH, FileAccess.READ)
		if file != null:
			var parsed = JSON.parse_string(file.get_as_text())
			_data = parsed if parsed is Dictionary else {}
	return _data


static func text(key: String, values: Dictionary = {}) -> String:
	values = values.duplicate()
	values["name"] = name_of()
	return String(data().get("text", {}).get(key, key)).format(values)


static func name_of() -> String:
	return String(data().get("name", "Pip"))


static func state() -> Dictionary:
	return GameState.apprentice


static func is_open() -> bool:
	return Stages.has("apprentice")


static func is_trained() -> bool:
	return bool(state().get("trained", false))


static func party_done() -> bool:
	return bool(state().get("party_done", false))


static func make() -> Apprentice:
	var made := Apprentice.new()
	made.name = "Apprentice"
	return made


# GameState.begin_day: `days` restaurant days went by with nobody opening up.
# Once she's had her party, she ran them: their takings, and a note for the morning.
static func cover_missed_days(days: int) -> void:
	if days <= 0 or not party_done():
		return
	var settings: Dictionary = data().get("away", {})
	var ran := mini(days, int(settings.get("max_days", 7)))
	var money := ran * int(settings.get("money_per_day", 120))
	GameState.add_money(money)
	state()["days_run"] = int(state().get("days_run", 0)) + ran
	state()["report"] = String(data().get("lines", {}).get("away", "")).format({
		"days": "%d day%s" % [days, "" if days == 1 else "s"], "money": "$%d" % money })


func _ready() -> void:
	current = self
	if customer_manager == null and get_parent() != null:
		customer_manager = get_parent().find_child("CustomerManager", true, false) as CustomerManager
	if customer_manager != null:
		view_manager = customer_manager.view_manager
	_zoom.distance = 3.2
	if not state().has("started"):
		state()["started"] = GameState.date
	_place_her.call_deferred()
	_mishap_left = float(_training().get("first_mishap_seconds", 25.0))


func _exit_tree() -> void:
	if current == self:
		current = null


func _training() -> Dictionary:
	return data().get("training", {})


# By the pass, facing the kitchen side.
func figure() -> Node3D:
	return _figure


func _place_her() -> void:
	var root := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	var passes := root.find_children("*", "PassCounter", true, false)
	var at := Vector3(-1.0, 0.0, -2.0)
	var facing := 0.0
	if not passes.is_empty():
		var pass_counter: Node3D = passes[0]
		var offset: Array = data().get("spot_from_pass", [0.0, 0.0, 1.1])
		var ahead := Vector3(float(offset[0]), float(offset[1]), float(offset[2]))
		var stoves := root.find_children("*", "CookingStation", true, false)
		at = pass_counter.global_transform * ahead
		if not stoves.is_empty():  # The kitchen side: nearer the stoves.
			var behind := pass_counter.global_transform * Vector3(ahead.x, ahead.y, -ahead.z)
			var nearest := func(point: Vector3) -> float:
				var best := INF
				for stove in stoves:
					best = minf(best, point.distance_to(stove.global_position))
				return best
			if nearest.call(behind) < nearest.call(at):
				at = behind
		at.y = 0.0
		var toward := pass_counter.global_position - at
		facing = atan2(toward.x, toward.z)
	_figure = RegularFigure.make_from(data().get("model", {}), "apprentice")
	add_child(_figure)
	_figure.global_position = at
	_figure.rotation.y = facing
	_talk_spot = Interactable.new()
	_talk_spot.name = "Talk_apprentice"
	_talk_spot.radius = 1.1
	_talk_spot.prompt_height = 1.6
	_talk_spot.prompt_for_player = _prompt
	_talk_spot.interacted.connect(_talk)
	add_child(_talk_spot)
	_talk_spot.global_position = at


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_SECONDS
		_check()
	if is_trained() or _busy or not mishap.is_empty() or not DayCycle.is_open():
		return
	if _mishaps_today() >= int(_training().get("most_a_day", 5)) + int(state().get("scolds_in_row", 0)):
		return
	_mishap_left -= delta
	if _mishap_left <= 0.0:
		start_mishap()


# Once a second: the morning's note, and asking you up once she's ready.
func _check() -> void:
	if state().has("report") and DayCycle.is_open():
		GameEvents.announce(String(state()["report"]))
		state().erase("report")
	if is_trained() and not party_done() and DayCycle.doors_open() and _told_trained != GameState.date:
		_told_trained = GameState.date
		GameEvents.announce(text("trained_announce"))
		_pop("!")


func _mishaps_today() -> int:
	return int(state().get("mishaps_today", 0)) if state().get("mishap_date", "") == GameState.date else 0


# --- Mishaps --------------------------------------------------------------------

func start_mishap(id := "") -> void:  # (A reel or the debug panel can name which.)
	var all: Array = data().get("mishaps", [])
	if all.is_empty():
		return
	var choices := all.filter(func(m): return String(m.get("id", "")) != String(state().get("last_mishap", "")))
	mishap = (choices if not choices.is_empty() else all).pick_random()
	for named: Dictionary in all:
		if String(named.get("id", "")) == id:
			mishap = named
	state()["last_mishap"] = String(mishap.get("id", ""))
	state()["mishaps_today"] = _mishaps_today() + 1
	state()["mishap_date"] = GameState.date
	GameEvents.announce(String(mishap.get("announce", "")))
	_pop("!")
	var mess := String(mishap.get("mess", ""))
	var floor_care := FloorCare.find(get_tree())
	if not mess.is_empty() and floor_care != null and _figure != null:
		floor_care.add_mess(mess, _figure.global_position)


func _next_mishap() -> void:
	if reel_quiet:
		_mishap_left = INF
		return
	var range_of: Array = _training().get("mishap_seconds", [70, 110])
	_mishap_left = randf_range(float(range_of[0]), float(range_of[-1])) * pow(float(_training().get("scold_speedup", 0.75)), int(state().get("scolds_in_row", 0)))


# A reaction to the waiting mishap ("kind", "playful", "straight", "scold").
# Returns her reply.
func react(how: String) -> String:
	var reply := String(mishap.get("replies", {}).get(how, ""))
	mishap = {}
	var growth := int(_training().get("growth", {}).get(how, 0))
	state()["growth"] = int(state().get("growth", 0)) + growth
	state()["scolds_in_row"] = int(state().get("scolds_in_row", 0)) + 1 if how == "scold" else 0
	state()[how] = int(state().get(how, 0)) + 1
	if state().get("last_day", "") != GameState.date:
		state()["last_day"] = GameState.date
		state()["days"] = int(state().get("days", 0)) + 1
	_next_mishap()
	if int(state()["scolds_in_row"]) >= int(_training().get("scold_warning_after", 3)):
		_warn()
	elif growth > 0 and int(state().get("growth", 0)) >= int(_training().get("goal", 18)) / 2 and not state().get("told_half", false):
		state()["told_half"] = true
		GameEvents.announce(text("grew"))
	if int(state().get("growth", 0)) >= int(_training().get("goal", 18)) and int(state().get("days", 0)) >= int(_training().get("min_days", 2)):
		state()["trained"] = true
		state()["trained_on"] = GameState.date
	return reply


# The pop-up when she's scolded again and again.
func _warn() -> void:
	var words: Dictionary = data().get("scold_warning", {})
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("FFF3D6")
	style.border_color = Color("3B1D10")
	style.set_border_width_all(4)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(560, 0)
	layer.add_child(panel)
	var lines := VBoxContainer.new()
	panel.add_child(lines)
	for part in [[String(words.get("title", "")), 34], [String(words.get("text", "")).replace("Pip", name_of()), 24]]:
		var label := Label.new()
		label.text = part[0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", part[1])
		label.add_theme_color_override("font_color", Color("3B1D10"))
		lines.add_child(label)
	panel.position -= Vector2(280, 80)
	var tween := create_tween()
	panel.modulate.a = 0.0
	tween.tween_property(panel, "modulate:a", 1.0, 0.3)
	tween.tween_interval(6.0)
	tween.tween_property(panel, "modulate:a", 0.0, 0.6)
	tween.tween_callback(layer.queue_free)


# --- Talking --------------------------------------------------------------------

func party_waiting() -> bool:
	return is_trained() and not party_done() and DayCycle.doors_open()


# Where to talk to her while a mishap's waiting (the Guide), else null.
func mishap_job() -> Interactable:
	return _talk_spot if not mishap.is_empty() and not _busy else null


func _prompt(player_index: int) -> String:
	var player := Player.find(get_tree(), player_index)
	if _busy or partying or player == null or player.movement_locked or player.in_conversation() or player.held_item != null:
		return ""
	if party_waiting():
		return text("party_prompt")
	return text("mishap_prompt") if not mishap.is_empty() else text("talk")


func _talk(player_index: int) -> void:
	if _prompt(player_index).is_empty():
		return
	var player := Player.find(get_tree(), player_index)
	_busy = true
	player.movement_locked = true
	player.velocity = Vector3.ZERO
	var was_facing := 0.0
	if _figure != null:
		player.request_camera_focus((player.global_position + _figure.global_position) * 0.5 + Vector3.UP, _zoom)
		_figure.talking = true
		was_facing = _figure.rotation.y
		var to_chef := player.global_position - _figure.global_position
		_figure.rotation.y = atan2(to_chef.x, to_chef.z)  # She turns to whoever's talking to her.
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, player_index, self), player_index, "")
	var lines: Dictionary = data().get("lines", {})
	var go_up := false
	if party_waiting():
		for line in lines.get("trained", []):
			await box.tell(name_of(), String(line), &"nervous")
		go_up = true
	elif not mishap.is_empty():
		var options: Array = REACTIONS.map(func(r): return String(data().get("reactions", {}).get(r, r)))
		var picked := await box.ask(name_of(), String(mishap.get("says", "")), options, &"nervous")
		var how: String = REACTIONS[clampi(picked, 0, REACTIONS.size() - 1)]
		var reply := react(how)
		if not reply.is_empty():
			await box.tell(name_of(), reply, &"sad" if how == "scold" else &"happy")
	elif not state().get("intro_done", false):
		for line in lines.get("intro", []):
			await box.tell(name_of(), String(line), &"excited")
		state()["intro_done"] = true
	else:
		var pool: Array = lines.get("after" if is_trained() else "idle", [])
		if not pool.is_empty():
			await box.tell(name_of(), String(pool.pick_random()), &"happy")
	box.close()
	if _figure != null and is_instance_valid(_figure):
		_figure.talking = false
		_figure.rotation.y = was_facing  # Back to the pass.
	if is_instance_valid(player):
		player.release_camera_focus()
		player.ignore_interact_until_released()
		player.movement_locked = go_up
	_busy = false
	if go_up:
		await surprise_party(player_index)


func _pop(what: String) -> void:
	if _figure != null and is_instance_valid(_figure):
		FloatText.pop(self, _figure.global_position + Vector3(0.0, 1.5, 0.0), what, Color(1.0, 0.85, 0.3), 64)


# --- The party ------------------------------------------------------------------

# Up to the roof, where the whole town is waiting.
func surprise_party(player_index: int) -> void:
	var roof := Rooftop.current
	var player := Player.find(get_tree(), player_index)
	if roof == null or not is_instance_valid(roof) or player == null or partying:
		if player != null:
			player.movement_locked = false
		return
	partying = true
	_busy = true
	# Every chef comes up, holding still to watch, but one who's in the middle of
	# something (a talk, fishing, a close-up) isn't pulled out of it.
	var coming: Array[Player] = [player]
	for i in InputSetup.MAX_PLAYERS:
		var someone := Player.find(get_tree(), i)
		if someone != null and someone != player and not someone.movement_locked and not someone.in_conversation():
			coming.append(someone)
	for chef in coming:
		chef.movement_locked = true
		chef.velocity = Vector3.ZERO
		if chef != player:
			roof._fade(chef.player_index, true)
	await roof._fade(player_index, true)
	roof.party = true
	roof._hangout_leave()
	var guests := _build_party(roof)
	var middle := roof._origin + PARTY_MIDDLE
	coming = coming.filter(func(c): return is_instance_valid(c))  # (Someone may have left the game.)
	for index in coming.size():
		roof._place(coming[index], middle + Vector3(0.6 * index, 0.0, 0.3 * index), PI)
	if view_manager != null:
		for _pass in 3:
			for chef in coming:
				var rig := view_manager.rig_for(chef.player_index) if is_instance_valid(chef) else null
				if rig != null:
					rig.snap()
			await get_tree().process_frame
	var wide := CameraZoomSettings.new()
	wide.distance = 6.5
	for chef in coming:
		if is_instance_valid(chef):
			chef.request_camera_focus(middle + Vector3(0.0, 1.0, -1.2), wide)
			if chef != player:
				roof._fade(chef.player_index, false)
	await roof._fade(player_index, false)
	_confetti(roof._roof, PARTY_MIDDLE + Vector3(0.0, 0.5, -1.4))
	var words: Dictionary = data().get("party", {})
	for figure in guests:
		FloatText.pop(roof, figure.global_position + Vector3(0.0, 1.8, 0.0), "!", Color(1.0, 0.85, 0.3), 56)
	var box := ConversationBox.open(ConversationBox.parent_for(view_manager, player_index, self), player_index, "")
	await box.tell("Everyone", String(words.get("surprise", "SURPRISE!")), &"joyful")
	for line in words.get("before_speech", []):
		await box.tell(name_of(), String(line), &"excited")
	for line in words.get("speech", []):
		await box.tell(name_of(), String(line), &"happy")
	_confetti(roof._roof, PARTY_MIDDLE + Vector3(-1.2, 0.5, -1.0))
	var tears: Dictionary = words.get("tears", {})
	for id in tears:
		var who := String(id)
		if who == "apprentice":
			box.speaker_id = ""
			await box.tell(name_of(), String(tears[id]), &"sad")
		elif GameData.characters.has(who):
			box.speaker_id = who
			await box.tell(PartyBookings.guest_name({ "regular": who }), String(tears[id]), &"sad")
	box.speaker_id = ""
	await box.tell(name_of(), String(words.get("scrapbook_intro", "")), &"happy")
	await _scrapbook(box, player_index)
	box.speaker_id = ""
	var restaurant := GameState.restaurant_name if not GameState.restaurant_name.is_empty() else String(words.get("no_name", "this place"))
	await box.tell(name_of(), String(words.get("last_line", "")).format({ "restaurant": restaurant }), &"joyful")
	box.close()
	_confetti(roof._roof, PARTY_MIDDLE + Vector3(0.0, 0.5, -1.4))
	state()["party_done"] = true
	state()["party_on"] = GameState.date
	SaveGame.save_game()
	GameEvents.announce(String(words.get("after", "")))
	for chef in coming:
		if is_instance_valid(chef):
			chef.release_camera_focus()
			chef.ignore_interact_until_released()
			chef.movement_locked = false
	_busy = false


# Everyone in town who knows you, in rows facing the chef, with balloons,
# bunting and a cake. Returns the figures.
func _build_party(roof: Rooftop) -> Array[RegularFigure]:
	_party = Node3D.new()
	_party.name = "SurpriseParty"
	roof._roof.add_child(_party)
	var people: Array[String] = ["apprentice"]
	var regulars: Array = GameState.regulars.keys().filter(func(id): return GameState.regulars[id].get("introduced", false))
	regulars.sort()
	for id in regulars:
		people.append(String(id))
	var townsfolk: Array = GameData.townsfolk.map(func(t): return String(t.get("id", ""))).filter(func(id): return not id.is_empty() and not id in people)
	townsfolk.shuffle()
	for id in townsfolk.slice(0, int(data().get("party", {}).get("guests_from_town", 6))):
		people.append(String(id))
	var figures: Array[RegularFigure] = []
	var per_row := [7, 9, 11]
	var placed := 0
	for row in per_row.size():
		var radius := 1.7 + row * 0.85
		var count: int = per_row[row]
		for i in count:
			if placed >= people.size():
				break
			var angle := deg_to_rad(lerpf(-160.0, -20.0, (i + 0.5) / count))
			var at := PARTY_MIDDLE + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
			if absf(at.x) > 4.6 or absf(at.z) > 3.4:
				continue
			var who := people[placed]
			var figure := RegularFigure.make_from(data().get("model", {}), "apprentice") if who == "apprentice" else PartyPhotos.figure_for(who)
			_party.add_child(figure)
			figure.position = at
			var toward := PARTY_MIDDLE - at
			figure.rotation.y = atan2(toward.x, toward.z)
			figures.append(figure)
			placed += 1
	var decor := HolidayDecor.new()
	decor.name = "PartyDecor"
	_party.add_child(decor)
	decor._balloons(Vector3(-0.2, 0.0, 3.2), ["#E0475E", "#E8C04A", "#6FA8DC"])
	decor._balloons(Vector3(4.5, 0.0, -0.4), ["#E58BB4", "#6DB36B", "#F4C04E"])
	decor._balloons(Vector3(-4.4, 0.0, -3.2), ["#5AA6D6", "#E8574A", "#FFFFFF"])
	decor._bunting(Vector3(-4.8, 2.0, -3.6), Vector3(4.8, 2.0, -3.6), ["#E8574A", "#F4C04E", "#6DB36B", "#5AA6D6"])
	decor._bunting(Vector3(4.8, 2.0, -3.6), Vector3(4.8, 2.0, 1.8), ["#E58BB4", "#F4C04E", "#5AA6D6"])
	_cake(Vector3(-0.4, 0.0, -2.0))
	return figures


# A tall cake with candles on the middle table.
func _cake(at: Vector3) -> void:
	var cake := Node3D.new()
	cake.name = "PartyCake"
	cake.position = at + Vector3(0.0, 0.76, 0.0)
	_party.add_child(cake)
	var layers := [[0.26, 0.14, Color("F7E3C2")], [0.19, 0.12, Color("F2B8C6")], [0.12, 0.1, Color("FFF6E8")]]
	var y := 0.0
	for layer in layers:
		var tier := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = layer[0]
		mesh.bottom_radius = layer[0]
		mesh.height = layer[1]
		tier.mesh = mesh
		tier.material_override = PartyPhotos._material(layer[2])
		tier.position.y = y + layer[1] * 0.5
		cake.add_child(tier)
		y += layer[1]
	for i in 5:
		var candle := MeshInstance3D.new()
		var stick := CylinderMesh.new()
		stick.top_radius = 0.008
		stick.bottom_radius = 0.008
		stick.height = 0.07
		candle.mesh = stick
		candle.material_override = PartyPhotos._material(CONFETTI[i % 5])
		var out := Vector2.from_angle(TAU * i / 5.0) * 0.07
		candle.position = Vector3(out.x, y + 0.035, out.y)
		cake.add_child(candle)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.8, 0.5)
	glow.light_energy = 0.6
	glow.omni_range = 1.2
	glow.position.y = y + 0.15
	cake.add_child(glow)


func _confetti(parent: Node3D, at: Vector3) -> void:
	var burst := CPUParticles3D.new()
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.amount = 90
	burst.lifetime = 2.4
	var bit := QuadMesh.new()
	bit.size = Vector2(0.05, 0.03)
	var paper := StandardMaterial3D.new()
	paper.vertex_color_use_as_albedo = true
	paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	paper.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bit.material = paper
	burst.mesh = bit
	burst.direction = Vector3.UP
	burst.spread = 55.0
	burst.initial_velocity_min = 3.0
	burst.initial_velocity_max = 5.0
	burst.gravity = Vector3(0.0, -4.0, 0.0)
	burst.angular_velocity_min = -360.0
	burst.angular_velocity_max = 360.0
	burst.damping_min = 1.0
	burst.damping_max = 2.0
	var colours := Gradient.new()
	colours.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var offsets := PackedFloat32Array()
	var picked := PackedColorArray()
	for i in CONFETTI.size():
		offsets.append(float(i) / CONFETTI.size())
		picked.append(CONFETTI[i])
	colours.offsets = offsets
	colours.colors = picked
	burst.color_initial_ramp = colours
	burst.position = at
	parent.add_child(burst)
	burst.emitting = true
	get_tree().create_timer(4.0).timeout.connect(burst.queue_free)


# The scrapbook: a page for each regular you've met, their photo, their visits
# and favorite, and their message (read out in the box).
func _scrapbook(box: ConversationBox, player_index: int) -> void:
	var words: Dictionary = data().get("party", {})
	var ids: Array = GameState.regulars.keys().filter(func(id): return GameState.regulars[id].get("introduced", false))
	ids.sort()
	if ids.is_empty():
		return
	var parent := ConversationBox.parent_for(view_manager, player_index, self)
	var holder := Control.new()
	holder.name = "Scrapbook"
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)
	parent.move_child(holder, box.get_index())
	var page := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("FFF3D6")
	style.border_color = Color("8A5A3B")
	style.set_border_width_all(6)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(18)
	page.add_theme_stylebox_override("panel", style)
	page.anchor_left = 0.5
	page.anchor_right = 0.5
	page.anchor_top = 0.06
	page.anchor_bottom = 0.06
	page.offset_left = -200
	page.offset_right = 200
	page.rotation_degrees = -1.5
	holder.add_child(page)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	page.add_child(column)
	var title := _label(String(words.get("scrapbook_title", "")), 22, Color("8A5A3B"))
	column.add_child(title)
	var photo := TextureRect.new()
	photo.custom_minimum_size = Vector2(PHOTO_PIXELS)
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(photo)
	var name_label := _label("", 30, Color("3B1D10"))
	column.add_child(name_label)
	var caption := _label("", 20, Color("6B4A35"))
	column.add_child(caption)
	var messages: Dictionary = words.get("scrapbook", {})
	for i in ids.size():
		var id := String(ids[i])
		var record: Dictionary = GameState.regulars[id]
		var shown := PartyBookings.guest_name({ "regular": id })
		photo.texture = _photo_of(id, PartyPhotos.BACKDROPS[i % PartyPhotos.BACKDROPS.size()])
		name_label.text = shown
		var favorite := RegularMemory._dish_name(String(record.get("favorite_dish", "")))
		caption.text = String(words.get("scrapbook_caption" if not favorite.is_empty() else "scrapbook_caption_no_favorite", "")).format({ "visits": "%d visit%s" % [int(record.get("times_visited", 0)), "" if int(record.get("times_visited", 0)) == 1 else "s"], "favorite": favorite })
		box.speaker_id = id
		await box.tell(shown, String(messages.get(id, words.get("scrapbook_default", ""))).format({ "name": shown }), &"happy")
	holder.queue_free()


func _label(words: String, size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	return label


# A snapshot of one regular, smiling, in front of a backdrop and bunting.
func _photo_of(person_id: String, backdrop: Color) -> Texture2D:
	var viewport := SubViewport.new()
	viewport.size = PHOTO_PIXELS
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = backdrop
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1, 1, 1)
	environment.ambient_light_energy = 0.7
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 20, 0)
	sun.light_energy = 1.1
	viewport.add_child(sun)
	var figure := PartyPhotos.figure_for(person_id)
	viewport.add_child(figure)
	var tall := maxf(0.6, PartyPhotos._height_of(person_id))
	for i in 9:
		var flag := MeshInstance3D.new()
		var flag_mesh := PrismMesh.new()
		flag_mesh.size = Vector3(0.16, 0.2, 0.02)
		flag.mesh = flag_mesh
		flag.material_override = PartyPhotos._material(PartyPhotos.FLAGS[i % PartyPhotos.FLAGS.size()])
		var x := (i - 4) * 0.2
		flag.position = Vector3(x, tall + 0.2 - cos(x) * 0.06, -0.6)
		flag.rotation.z = PI
		viewport.add_child(flag)
	var camera := Camera3D.new()
	camera.fov = 36.0
	camera.position = Vector3(0.0, tall * 0.75, 1.2 + tall * 1.1)
	viewport.add_child(camera)
	camera.look_at(Vector3(0.0, tall * 0.55, 0.0))
	camera.current = true
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(viewport):
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED)
	return viewport.get_texture()


# --- Debug panel ------------------------------------------------------------------

func debug_train() -> void:
	state()["growth"] = int(_training().get("goal", 18))
	state()["days"] = maxi(int(state().get("days", 0)), int(_training().get("min_days", 2)))
	state()["trained"] = true
	state()["trained_on"] = GameState.date
	mishap = {}


func debug_party(player_index := 0) -> void:
	if not is_trained():
		debug_train()
	state()["party_done"] = false
	await surprise_party(player_index)

# ReelMarkers: while a reel plays, the time of every named beat (a customer
# arriving, each cooking step starting and done, the plate, each line of
# dialogue starting and finishing, the director's beats...). The edit
# (tools/reels/make_reel.py) is written in beat names, not seconds, so a
# recording can change length without breaking it.
#
# Times are video seconds: frames drawn since the game started (Movie Maker
# writes every one, from the first), over the
# recording's fixed frame rate (--fixed-fps, 60 by default). Recording with
# --write-movie <video>, they're saved next to it as <video name>.markers.json
# (rewritten as each one comes in, so a reel that stops early keeps them);
# every one is also printed as "MARKER <name> <seconds>".
#
# Names: the same name can come up more than once (a second customer, another
# line); the edit picks "name" (the first), "name#2" (the second) or
# "name@last", and "name:who" narrows it to one customer or speaker (e.g.
# "served:Stitches", "line_started:Stitches#2"). Each has "who" if it's about someone.
#
#   customer_arrives, at_host_stand, seating, seated, drink_ordered,
#   food_ordered, served, wants_bill, leaving   (a customer, "who" their name)
#   step_<step>, <step>   (a cooking step starts / is done: crack, flip, pour,
#                          drizzle... the action's file name without _action;
#                          "who" the recipe)
#   cooking_started, plated                   (a close-up opens / its plate's done)
#   line_started, line_finished               (dialogue: "who" the speaker)
#   beat_<do>                                 (the scenario's own beats: beat_serve...)
#   and the service parts the director already marks (arrival, orders, ...).
class_name ReelMarkers
extends RefCounted

const STATE_NAMES := {
	Customer.State.WAITING_TO_BE_SEATED: "at_host_stand",
	Customer.State.WALKING_TO_SEAT: "seating",
	Customer.State.WAITING_DRINK_ORDER: "seated",
	Customer.State.WAITING_FOOD_ORDER: "drink_ordered",
	Customer.State.WAITING_FOR_FOOD: "food_ordered",
	Customer.State.EATING: "served",
	Customer.State.WANTS_BILL: "wants_bill",
	Customer.State.LEAVING: "leaving",
}

static var markers: Array[Dictionary] = []
static var _started := false
static var _path := ""
static var _fps := 0


# Starts the list (ReelPlayer, as the reel starts).
static func begin() -> void:
	markers.clear()
	_started = true
	_fps = _fixed_fps()
	_path = _markers_path()


static func active() -> bool:
	return _started and ReelSandbox.active()


# Seconds into the video now.
static func now() -> float:
	return float(Engine.get_frames_drawn()) / float(_fps if _fps > 0 else 60)


# `name` happened now (about `who`, if anyone). Nothing outside a reel.
static func mark(name: String, who := "") -> void:
	if not active():
		return
	var marker := { "name": name, "t": snappedf(now(), 0.001), "frame": Engine.get_frames_drawn() }
	if not who.is_empty():
		marker["who"] = who
	markers.append(marker)
	print("MARKER %s %.3f%s" % [name, marker["t"], "" if who.is_empty() else " (%s)" % who])
	save()


# A customer's state changed (Customer._set_state).
static func customer_state(customer: Customer) -> void:
	if active() and STATE_NAMES.has(customer.state):
		mark(STATE_NAMES[customer.state], customer.display_name)


# What a cooking step is called in markers: its file's name, e.g. "crack".
static func step_name(action: Object) -> String:
	var script := action.get_script() as Script if action != null else null
	if script == null:
		return "step"
	return script.resource_path.get_file().get_basename().trim_suffix("_action")


# Writes them next to the video (when recording one).
static func save() -> void:
	if _path.is_empty():
		return
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({ "fps": _fps, "markers": markers }, "\t"))


# <video without its extension>.markers.json, from --write-movie; "" if not recording.
static func _markers_path() -> String:
	var video := Engine.get_write_movie_path()  # (From --write-movie, which scripts don't see in the command line.)
	if video.is_empty():
		return ""
	return video.get_basename() + ".markers.json"


static func _fixed_fps() -> int:
	var fps := int(ProjectSettings.get_setting("editor/movie_writer/fps", 60))
	return Engine.max_fps if fps <= 0 and Engine.max_fps > 0 else maxi(fps, 1)

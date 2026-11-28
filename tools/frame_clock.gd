extends Node

# For perf tools: how long all the game's _process calls take each frame.
# Two of these: one runs first in the frame (process_priority very low), one
# last; the last one's `spent` is the time between them, in ms.

var first: Node = null  # Set on the last one: the first one.
var started := 0
var spent := 0.0


func _process(_delta: float) -> void:
	if first == null:
		started = Time.get_ticks_usec()
	else:
		spent = (Time.get_ticks_usec() - first.started) / 1000.0


var physics_started := 0
var physics_spent := 0.0  # The same for _physics_process (the last one's, ms per physics tick).


func _physics_process(_delta: float) -> void:
	if first == null:
		physics_started = Time.get_ticks_usec()
	else:
		physics_spent = (Time.get_ticks_usec() - first.physics_started) / 1000.0

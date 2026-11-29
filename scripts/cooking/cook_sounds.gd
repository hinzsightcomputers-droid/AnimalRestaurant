# CookSounds: placeholder sounds for close-up cooking, made in code until there
# are real ones. Each is made once and shared.
#   sizzle, pour, drizzle - loops
#   grind - a loop
#   plop, whoosh, tick, ding, chop, clack, knock, crack, creak, crunch - one-shots
class_name CookSounds
extends RefCounted

const RATE := 22050
const LOOPS := ["sizzle", "pour", "drizzle", "grind"]

static var _made := {}


static func get_sound(sound: String) -> AudioStreamWAV:
	if not _made.has(sound):
		_made[sound] = _make(sound)
	return _made[sound]


static func _make(sound: String) -> AudioStreamWAV:
	var seconds := {"sizzle": 1.5, "pour": 1.0, "drizzle": 1.0, "plop": 0.18, "whoosh": 0.3, "tick": 0.05, "ding": 0.7, "chop": 0.12, "clack": 0.08, "knock": 0.6, "thunder": 2.2, "crack": 0.16, "creak": 0.22, "crunch": 0.3, "grind": 1.2}.get(sound, 0.2) as float
	var total := int(RATE * seconds)
	var data := PackedByteArray()
	data.resize(total * 2)
	var low := 0.0      # Running low-pass of the noise.
	var crackle := 0.0
	for i in total:
		var t := float(i) / RATE
		var noise := randf_range(-1.0, 1.0)
		var value := 0.0
		match sound:
			"sizzle":  # Hiss with little pops.
				low += (noise - low) * 0.6
				if randf() < 0.002:
					crackle = randf_range(0.4, 0.9)
				crackle *= 0.97
				value = (noise - low) * 0.25 + crackle * noise * 0.6
			"pour":  # A thick, wobbling glug.
				low += (noise - low) * 0.04
				value = low * (2.2 + 1.2 * sin(TAU * 7.0 * t))
			"drizzle":
				low += (noise - low) * 0.1
				value = low * 1.1
			"plop":
				var pitch := lerpf(240.0, 80.0, t / seconds)
				value = sin(TAU * pitch * t) * exp(-t * 28.0) * 0.8
			"whoosh":
				low += (noise - low) * lerpf(0.05, 0.4, t / seconds)
				value = low * sin(PI * t / seconds) * 1.4
			"tick":
				value = sin(TAU * 1800.0 * t) * exp(-t * 120.0) * 0.5
			"chop":  # A crisp crunch, then the knife hitting wood.
				low += (noise - low) * 0.5
				value = low * exp(-t * 45.0) * 1.2 + sin(TAU * 150.0 * t) * exp(-t * 40.0) * 0.6
			"clack":  # Just the knife on the board.
				value = (sin(TAU * 420.0 * t) * 0.6 + noise * 0.3) * exp(-t * 70.0)
			"knock":  # Three raps on a wooden door.
				var since := fmod(t, 0.17)
				low += (noise - low) * 0.25
				var body := sin(TAU * 95.0 * since) + 0.5 * sin(TAU * 230.0 * since) + 0.25 * sin(TAU * 410.0 * since)  # Hollow wood.
				var click := noise * exp(-since * 400.0) * 0.6  # Knuckle on the door.
				value = (body * 0.55 * exp(-since * 38.0) + low * 0.5 * exp(-since * 60.0) + click) if t < 0.51 else 0.0
			"thunder":  # A sharp crack, then a long low rumble rolling away.
				low += (noise - low) * 0.035
				crackle += (noise - crackle) * 0.5
				var rumble := low * 3.2 * (1.0 + 0.5 * sin(TAU * 3.0 * t) * sin(TAU * 1.3 * t)) * minf(t * 20.0, 1.0) * exp(-t * 1.4)
				value = crackle * exp(-t * 18.0) * 0.9 + rumble
			"crack":  # A shell snapping: a sharp click and a short woody pop.
				crackle += (noise - crackle) * 0.7
				value = crackle * exp(-t * 90.0) * 1.1 + sin(TAU * 620.0 * t) * exp(-t * 60.0) * 0.45 + sin(TAU * 260.0 * t) * exp(-t * 35.0) * 0.3
			"creak":  # Wood and metal straining: a low, rough groan that rises a little.
				var groan := fmod(t * lerpf(95.0, 130.0, t / seconds), 1.0) * 2.0 - 1.0
				low += (noise - low) * 0.2
				value = (groan * 0.35 + low * 0.25) * sin(PI * t / seconds) * (0.7 + 0.3 * sin(TAU * 23.0 * t))
			"crunch":  # A shell crushed: a burst of little cracks.
				if randf() < 0.012:
					crackle = randf_range(0.5, 1.0)
				crackle *= 0.93
				low += (noise - low) * 0.45
				value = (crackle * noise * 0.9 + low * 0.25) * exp(-t * 7.0)
			"grind":  # Stone on stone with grit in between.
				low += (noise - low) * 0.12
				if randf() < 0.004:
					crackle = randf_range(0.3, 0.7)
				crackle *= 0.9
				value = low * 1.3 * (0.75 + 0.25 * sin(TAU * 5.0 * t)) + crackle * noise * 0.5
			"ding":
				value = (sin(TAU * 1046.0 * t) + 0.4 * sin(TAU * 2093.0 * t)) * exp(-t * 5.0) * 0.35
		data.encode_s16(i * 2, int(clampf(value, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	if sound in LOOPS:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = total
	return wav

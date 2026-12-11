# StageFlow: what happens around a new stage (data/stage_flow.json). On the
# evening a star is won, a letter (StarLetter) says so and points to the
# Renovation. On the night a stage is bought, the construction crew come by
# (ConstructionCrew). The next morning the curtains open on it (StageReveal),
# and each character says their welcome line (data/stage_welcome.json) the
# first time they come in to it. Pure data and bookkeeping: the scenes are
# their own nodes.
class_name StageFlow
extends RefCounted

const PATH := "res://data/stage_flow.json"
const WELCOME_PATH := "res://data/stage_welcome.json"

static var _data: Dictionary = {}
static var _welcome: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func section(key: String) -> Dictionary:
	var found = data().get(key, {})
	return found if found is Dictionary else {}


# [restaurant], [stars], [stage_name] (the stage being built, or else the next
# one), and [name] when given.
static func fill(text: String, chef_name := "") -> String:
	var stage := Stages.info(GameState.stage_building) if GameState.stage_building > GameState.stage else Stages.next()
	var words := {
		"restaurant": GameState.restaurant_name if not GameState.restaurant_name.is_empty() else "your restaurant",
		"stars": str(GameState.stars),
		"stage_name": String(stage.get("name", "next stage")),
		"name": chef_name if not chef_name.is_empty() else "Chef",
	}
	var result := text
	for key in words:
		result = result.replace("[%s]" % key, words[key])
	return result


# --- The star letter -------------------------------------------------------------

# Whether today's star letter is still to be read: a star was won today.
static func letter_due() -> bool:
	return GameState.star_awarded_on == GameState.date and GameState.star_letter_read != GameState.date


static func mark_letter_read() -> void:
	GameState.star_letter_read = GameState.date


# Whether the letter can offer the next stage: it's in the game and these stars reach it.
static func can_renovate() -> bool:
	var next := Stages.next()
	return not next.is_empty() and bool(next.get("built", false)) and GameState.stars >= int(next.get("stars", 99)) \
		and GameState.stage_building <= GameState.stage


# The letter's paragraphs, filled in: [greeting, body, renovate or later, sign_off].
static func letter_paragraphs() -> Array[String]:
	var letter := section("letter")
	var out: Array[String] = []
	for key in ["greeting", "body", "renovate" if can_renovate() else "later", "sign_off"]:
		var text := String(letter.get(key, ""))
		if not text.is_empty():
			out.append(fill(text))
	return out


# --- The crew ----------------------------------------------------------------------

# Whether the crew should come by now: a stage is bought and they haven't been yet tonight.
static func crew_due() -> bool:
	return GameState.stage_building > GameState.stage and not GameState.crew_came


# --- The reveal ----------------------------------------------------------------------

# What a stage adds, for the reveal's list.
static func new_things(stage: int) -> Array:
	return Stages.info(stage).get("new_things", [])


# --- Welcome lines -------------------------------------------------------------------

static func welcome_data() -> Dictionary:
	if _welcome.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(WELCOME_PATH))
		_welcome = parsed if parsed is Dictionary else {}
	return _welcome


# The highest stage `character_id` has welcomed (saves from before the lines count as all of them).
static func welcomed(character_id: String) -> int:
	return int(GameState.stage_welcomed.get(character_id, GameState.stage_welcomed.get("*", 1)))


# Their line for the stage as built, unfilled, if they haven't said it yet; "" if not.
static func welcome_line(character_id: String) -> String:
	if GameState.stage < 2 or welcomed(character_id) >= GameState.stage:
		return ""
	var lines = welcome_data().get(character_id, {})
	return String(lines.get(str(GameState.stage), "")) if lines is Dictionary else ""


static func mark_welcomed(character_id: String) -> void:
	GameState.stage_welcomed[character_id] = GameState.stage

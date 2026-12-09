# Wardrobe: everything a chef can wear, one file per item in data/wardrobe/
# (see _template.json there), plus the rest of the look in data/appearance.json
# (base body, body shapes, face parts, colors, the default chef), and the
# starting looks for a new chef in data/presets/.
#
# An item: { id, name, slot, placeholder?, unlock?, hidden?, mesh, parts,
# hides, hat_variant, tint? }
#   slot         hair, top, bottom, dress, shoes, apron, hat, glasses,
#                face_accessory (an apron goes over the top or dress)
#   mesh         skinned to the shared skeleton: { "scene": a .glb/.tscn,
#                "nodes": [mesh names in it] } (no "nodes": every mesh in it)
#   parts        or simple shapes held by a bone (placeholders, glasses):
#                [{ "sphere"|"box"|"cylinder"|"torus": size, "at": [x,y,z],
#                "scale"?, "rotation"? (degrees), "bone"? (default head),
#                "color"? (else the hair color for hair) }]
#   hides        base body regions it covers (torso, arm_left, arm_right,
#                leg_left, leg_right, feet), so they don't poke through
#   hat_variant  hair only: the hair id to wear under a hat instead
#   over_hair    a hat only: worn over the full hair (goggles), no hat_variant swap
#   price        for sale: shown with its price in the customizer, to try on,
#                and bought there with the restaurant's money (once, for every
#                chef: "wardrobe_<id>" in GameState.unlocks); no price: free
#   unlock       only wearable once GameState.unlocks has it
#   auto_wear    with unlock: put on every chef the first time it's unlocked
#                (see Accounts.give_unlocked_items); they can take it off
#   hidden       not offered in the customizer (e.g. hat variants)
#   placeholder  stand-in art, to replace with the real thing
#   replaced_by  a retired item: whoever still wears it wears this one instead
class_name Wardrobe
extends RefCounted

const ITEMS_DIR := "res://data/wardrobe"
const LOOKS_PATH := "res://data/appearance.json"
const PRESETS_DIR := "res://data/presets"
const SLOTS := ["hair", "top", "bottom", "dress", "shoes", "apron", "hat", "glasses", "face_accessory"]
const ACCESSORY_SLOTS := ["hat", "glasses", "face_accessory"]
const REGIONS := ["torso", "hips", "arm_left", "arm_right", "leg_left", "leg_right", "feet"]

static var _items := {}
static var _looks := {}
static var _presets: Array[Dictionary] = []


static func items() -> Dictionary:
	if _items.is_empty():
		for file in DirAccess.get_files_at(ITEMS_DIR):
			if not file.ends_with(".json") or file.begins_with("_"):
				continue
			var item = JSON.parse_string(FileAccess.get_file_as_string(ITEMS_DIR.path_join(file)))
			if item is Dictionary and item.has("id") and item.get("slot", "") in SLOTS:
				_items[item["id"]] = item
			else:
				push_warning("Wardrobe item %s needs an id and a slot" % file)
	return _items


static func get_item(id: String) -> Dictionary:
	var item: Dictionary = items().get(id, {})
	for i in 4:  # A retired item stands for its replacement (a short chain at most).
		if not item.has("replaced_by"):
			break
		item = items().get(String(item["replaced_by"]), {})
	return item


# The items for `slot` someone can pick, by name: the ones owned, and with
# `for_sale` the ones that are for sale too.
static func of_slot(slot: String, for_sale := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in items().values():
		if item["slot"] == slot and not item.get("hidden", false) and not item.has("replaced_by") and is_unlocked(item) and (for_sale or is_owned(item)):
			result.append(item)
	result.sort_custom(func(a, b): return String(a.get("name", a["id"])) < String(b.get("name", b["id"])))
	return result


static func price_of(item: Dictionary) -> int:
	return int(item.get("price", 0))


# Free, or bought.
static func is_owned(item: Dictionary) -> bool:
	return price_of(item) <= 0 or "wardrobe_" + String(item.get("id", "")) in GameState.unlocks


# Buys it with the restaurant's money, for every chef, and saves. False if
# it's owned already or there isn't enough.
static func buy(item_id: String) -> bool:
	var item := get_item(item_id)
	if item.is_empty() or is_owned(item) or GameState.money < price_of(item):
		return false
	GameState.unlocks.append("wardrobe_" + item_id)
	GameState.add_money(-price_of(item))
	SaveGame.save_game()
	return true


# Everything chefs are wearing that costs something counts as theirs (worn
# before it had a price): called once the accounts are loaded.
static func keep_worn(looks: Array) -> void:
	for look: CharacterAppearance in looks:
		for id in look.worn_items():
			var item := get_item(id)
			if not item.is_empty() and not is_owned(item):
				GameState.unlocks.append("wardrobe_" + String(item["id"]))


static func is_unlocked(item: Dictionary) -> bool:
	var unlock: String = item.get("unlock", "")
	return unlock.is_empty() or unlock in GameState.unlocks


# Unlocked items that go straight on every chef the first time (auto_wear).
static func auto_wear_ids() -> Array[String]:
	var ids: Array[String] = []
	for item in items().values():
		if item.get("auto_wear", false) and item.has("unlock") and is_unlocked(item):
			ids.append(item["id"])
	return ids


static func looks() -> Dictionary:
	if _looks.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(LOOKS_PATH))
		_looks = parsed if parsed is Dictionary else {}
	return _looks


# Starting looks for a new chef, one file each in data/presets/ (see
# _template.json there): [{ id, name, order, look }], by order. `look` is a
# saved appearance (CharacterAppearance.to_dict).
static func presets() -> Array[Dictionary]:
	if _presets.is_empty() and DirAccess.dir_exists_absolute(PRESETS_DIR):
		for file in DirAccess.get_files_at(PRESETS_DIR):
			if not file.ends_with(".json") or file.begins_with("_"):
				continue
			var preset = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_DIR.path_join(file)))
			if preset is Dictionary and preset.has("id") and preset.get("look") is Dictionary:
				_presets.append(preset)
			else:
				push_warning("Preset %s needs an id and a look" % file)
		_presets.sort_custom(func(a, b): return [float(a.get("order", 99)), String(a.get("name", ""))] < [float(b.get("order", 99)), String(b.get("name", ""))])
	return _presets


# The choices for a face part ("eyes", "brows", "nose", "mouth", "face_paint"):
# [{ id, name, texture, ... }].
static func face_parts(kind: String) -> Array:
	return looks().get("face", {}).get("parts", {}).get(kind, [])


static func face_part(kind: String, id: String) -> Dictionary:
	for part in face_parts(kind):
		if part["id"] == id:
			return part
	return {}


static func body_shape(id: String) -> Dictionary:
	for shape in looks().get("body_shapes", []):
		if shape["id"] == id:
			return shape
	return {}


# Every placeholder: item and face part ids still waiting for real art.
static func placeholders() -> Array[String]:
	var ids: Array[String] = []
	for item in items().values():
		if item.get("placeholder", false):
			ids.append(item["id"])
	for preset in presets():
		if preset.get("placeholder", false):
			ids.append("preset/%s" % preset["id"])
	for kind in looks().get("face", {}).get("parts", {}):
		for part in face_parts(kind):
			if part.get("placeholder", false):
				ids.append("%s/%s" % [kind, part["id"]])
	return ids

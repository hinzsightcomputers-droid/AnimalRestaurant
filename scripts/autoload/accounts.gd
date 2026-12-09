# Accounts (autoload): the chefs who play here, each { id, name,
# playtime_seconds, last_played_day, played_before, appearance, given_items } (the restaurant days they
# last played and played before that, for days_since_played).
# Saved in their own file (user://accounts.json), separate from the restaurant
# save, so playtime is kept even if you quit mid-day. Also remembers which
# account each joined player is using; like InputSetup, that lasts across days.
# Regulars remember chefs by account id (see RegularMemory).
# appearance: how their chef looks (CharacterAppearance.to_dict), or missing for
# the default chef until they make one.
extends Node

signal player_account_changed(player_index: int)
signal appearance_changed(account_id: String)

const SAVE_PATH := "user://accounts.json"
const AUTOSAVE_SECONDS := 30.0

var accounts: Array[Dictionary] = []
var _by_player: Dictionary = {}  # player_index -> account id.
var _since_save := 0.0


func _ready() -> void:
	_load()
	(func(): GameState.unlocks_changed.connect(_on_unlocks_changed)).call_deferred()  # GameState loads after us.


# Playtime only counts while the game isn't paused (autoloads stop with the tree).
func _process(delta: float) -> void:
	if _by_player.is_empty():
		return
	for player_index in _by_player:
		var account := get_account(_by_player[player_index])
		if not account.is_empty():
			account["playtime_seconds"] += delta
	_since_save += delta
	if _since_save >= AUTOSAVE_SECONDS:
		save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save()


# A new account, saved straight away.
func create(account_name: String) -> Dictionary:
	var account := {
		"id": "chef_%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000],
		"name": account_name,
		"playtime_seconds": 0.0,
	}
	accounts.append(account)
	save()
	return account


# The account with this id, or {} if there is none.
func get_account(id: String) -> Dictionary:
	for account in accounts:
		if account["id"] == id:
			return account
	return {}


# The account with this name (ignoring case), or {}.
func find_by_name(account_name: String) -> Dictionary:
	for account in accounts:
		if account["name"].to_lower() == account_name.to_lower():
			return account
	return {}


func assign(player_index: int, id: String) -> void:
	_by_player[player_index] = id
	_mark_played(get_account(id))
	give_unlocked_items(id)
	player_account_changed.emit(player_index)


func has_account(player_index: int) -> bool:
	return _by_player.has(player_index)


# Restaurant days between this chef's last day playing before today and today:
# 1 if they played yesterday, 0 if this is their first day.
func days_since_played(id: String) -> int:
	return GameClock.days_between(String(get_account(id).get("played_before", "")), GameClock.today())


# They're playing today: what was their last day becomes the one before.
func _mark_played(account: Dictionary) -> void:
	var today := GameClock.today()
	if account.is_empty() or account.get("last_played_day", "") == today:
		return
	account["played_before"] = account.get("last_played_day", "")
	account["last_played_day"] = today
	save()


# The account player `player_index` is using, or {}.
func account_of(player_index: int) -> Dictionary:
	return get_account(_by_player.get(player_index, ""))


func id_of(player_index: int) -> String:
	return _by_player.get(player_index, "")


# What to call a player: their account name, or "Player 2" before they pick one.
func name_of(player_index: int) -> String:
	return account_of(player_index).get("name", "Player %d" % (player_index + 1))


# How the chef on account `id` looks (the default chef if they haven't made one,
# wearing anything unlocked that's worn straight away, like Stitches' apron).
func appearance_of_account(id: String) -> CharacterAppearance:
	var account := get_account(id)
	if account.has("appearance"):
		return CharacterAppearance.from_dict(account["appearance"])
	var look := CharacterAppearance.default_look()
	for item_id in Wardrobe.auto_wear_ids():
		look.wear(item_id)
	return look


# How player `player_index`'s chef looks.
func appearance_of(player_index: int) -> CharacterAppearance:
	return appearance_of_account(id_of(player_index))


func has_appearance(id: String) -> bool:
	return get_account(id).has("appearance")


func set_appearance(id: String, appearance: CharacterAppearance) -> void:
	var account := get_account(id)
	if account.is_empty():
		return
	if not account.has("appearance"):
		account["given_items"] = Wardrobe.auto_wear_ids()  # They've seen those on their first look.
	account["appearance"] = appearance.to_dict()
	save()
	appearance_changed.emit(id)


# Items that go on every chef the first time they're unlocked (Wardrobe "auto_wear",
# e.g. Stitches' apron): put on this chef once, remembered in "given_items" so
# taking it off sticks. Chefs without a look yet get them in their default look.
# Also, whatever this chef has on that costs something counts as bought
# (Wardrobe.keep_worn: they had it before it had a price).
func give_unlocked_items(id: String) -> void:
	var account := get_account(id)
	if not account.has("appearance"):
		return
	var given: Array = account.get_or_add("given_items", [])
	var look := appearance_of_account(id)
	Wardrobe.keep_worn([look])  # Anything they wear that has a price since stays theirs.
	var changed := false
	for item_id in Wardrobe.auto_wear_ids():
		if not item_id in given:
			given.append(item_id)
			look.wear(item_id)
			changed = true
	if changed:
		set_appearance(id, look)


func _on_unlocks_changed() -> void:
	for id in ids_in_play():
		give_unlocked_items(id)


func is_in_use(id: String) -> bool:
	return id in _by_player.values()


# Accounts nobody is playing as right now, most played first.
func available() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.assign(accounts.filter(func(a): return not is_in_use(a["id"])))
	result.sort_custom(func(a, b): return a["playtime_seconds"] > b["playtime_seconds"])
	return result


# Account ids of everyone playing right now.
func ids_in_play() -> Array[String]:
	var result: Array[String] = []
	for player_index in InputSetup.active_players():
		if _by_player.has(player_index):
			result.append(_by_player[player_index])
	return result


# e.g. "2h 05m", "14m", or "under 1m".
static func format_playtime(seconds: float) -> String:
	var minutes := floori(seconds / 60.0)
	if minutes < 1:
		return "under 1m"
	if minutes < 60:
		return "%dm" % minutes
	return "%dh %02dm" % [floori(minutes / 60.0), minutes % 60]


func save() -> void:
	_since_save = 0.0
	if ReelSandbox.active():
		return  # A reel's chef stays in memory.
	SafeFile.write_json(SAVE_PATH, {"accounts": accounts})  # Safely: see SafeFile.


func _load() -> void:
	if ReelSandbox.active() or not SafeFile.exists(SAVE_PATH):
		return
	var parsed := SafeFile.read_json(SAVE_PATH)
	if parsed.is_empty():
		push_warning("Accounts file is damaged and there's no good copy, starting with no accounts.")
		return
	for account in parsed.get("accounts", []):
		if account is Dictionary and account.has("id") and account.has("name"):
			account["playtime_seconds"] = float(account.get("playtime_seconds", 0.0))
			accounts.append(account)

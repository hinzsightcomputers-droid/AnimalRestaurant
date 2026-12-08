# Medals: co-op medals and the day's leaderboard (playtest 2). data/medals.json
# lists the medals: each goes to whoever did the most of its stat today (the
# per-chef counts GameState.record_chef_action keeps), a tie shares it. The
# leaderboard ranks the day's chefs by points. Only with two or more chefs.
# DaySummary puts both in the summary; GameState.close_day adds the medals to
# each chef's account ("medals": medal id -> times won) for the Hall of Fame.
# Pure logic, apart from award().
class_name Medals
extends RefCounted

const PATH := "res://data/medals.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var file := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(file.get_as_text()) if file != null else null
		_data = parsed if parsed is Dictionary else { "medals": [], "points": {} }
	return _data


static func info(medal_id: String) -> Dictionary:
	for medal in data().get("medals", []):
		if medal["id"] == medal_id:
			return medal
	return {}


# Today's medals from `chef_actions` (account id -> { stat: count }):
# [{ id, winners: [account ids], count }], in data order. None for one chef.
static func winners(chef_actions: Dictionary) -> Array:
	var result := []
	if chef_actions.size() < 2:
		return result
	for medal in data().get("medals", []):
		var best := 0
		var who: Array = []
		for account_id in chef_actions:
			var count := int(chef_actions[account_id].get(medal["stat"], 0))
			if count > best:
				best = count
				who = [account_id]
			elif count == best and count > 0:
				who.append(account_id)
		if best > 0:
			result.append({ "id": medal["id"], "winners": who, "count": best })
	return result


# Today's chefs by points, best first: [{ account, points }]. None for one chef.
static func ranking(chef_actions: Dictionary) -> Array:
	var result := []
	if chef_actions.size() < 2:
		return result
	var points: Dictionary = data().get("points", {})
	for account_id in chef_actions:
		var total := 0
		for stat in chef_actions[account_id]:
			total += int(points.get(stat, 0)) * int(chef_actions[account_id][stat])
		result.append({ "account": account_id, "points": total })
	result.sort_custom(func(a, b): return a["points"] > b["points"])
	return result


# How many medals `account_id` won in `summary`'s day.
static func won_today(summary: Dictionary, account_id: String) -> int:
	var count := 0
	for medal in summary.get("medals", []):
		if account_id in medal["winners"]:
			count += 1
	return count


# Every medal they've ever won, counted.
static func total(account_id: String) -> int:
	var count := 0
	var won: Dictionary = Accounts.get_account(account_id).get("medals", {})
	for medal_id in won:
		count += int(won[medal_id])
	return count


# The day's over: its medals go on the winners' accounts.
static func award(summary: Dictionary) -> void:
	var changed := false
	for medal in summary.get("medals", []):
		for account_id in medal["winners"]:
			var account := Accounts.get_account(account_id)
			if account.is_empty():
				continue
			var won: Dictionary = account.get_or_add("medals", {})
			won[medal["id"]] = int(won.get(medal["id"], 0)) + 1
			changed = true
	if changed:
		Accounts.save()


# The Leaderboard page: the ranking, today's medals, and the Hall of Fame.
static func page_text(summary: Dictionary) -> String:
	var lines := PackedStringArray()
	var place := 0
	var last_points := -1
	var ranked: Array = summary.get("leaderboard", [])
	for i in ranked.size():
		var entry: Dictionary = ranked[i]
		if entry["points"] != last_points:
			place = i + 1
			last_points = entry["points"]
		var medals := won_today(summary, entry["account"])
		lines.append("%d. %s  %d points%s" % [place, _name(entry["account"]), entry["points"],
			"  (%d medal%s)" % [medals, "" if medals == 1 else "s"] if medals > 0 else ""])
	var medals: Array = summary.get("medals", [])
	if not medals.is_empty():
		lines.append("")
		lines.append("Today's medals:")
		for medal in medals:
			var about := info(medal["id"])
			var names := PackedStringArray()
			for account_id in medal["winners"]:
				names.append(_name(account_id))
			lines.append("  %s: %s (%s)" % [about.get("name", medal["id"]), " & ".join(names),
				_line(about, int(medal["count"]))])
	lines.append("")
	lines.append("%s:" % data().get("hall_of_fame", "Hall of Fame"))
	for entry in ranked:
		lines.append("  %s: %d medal%s in all" % [_name(entry["account"]), total(entry["account"]), "" if total(entry["account"]) == 1 else "s"])
	return "\n".join(lines)


# A medal's line with its count, e.g. "1 dish washed", "5 dishes washed".
static func _line(about: Dictionary, count: int) -> String:
	var one := count == 1
	return String(about.get("line", "{count}")).format({ "count": count, "s": "" if one else "s", "es": "" if one else "es", "ies": "y" if one else "ies" })


static func _name(account_id: String) -> String:
	return String(Accounts.get_account(account_id).get("name", "?"))

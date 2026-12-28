class_name AiSet
extends RefCounted
## WHAT THIS IS: the computer players' numbers a test may change from the command line (--ai-set, TEST ONLY).
## HOW IT WORKS: TABLE holds bounds, never a default: each reading place passes its own number.
## WHO USES IT: Game, Minion.setup(), WingmanAI, SquadronBrain, Standin, PilotCombat, PilotGoals, AdmiralFleet, RtsHulls.
## WHAT A NUMBER PASSES THROUGH BEFORE IT ACTS:
##   m_*_dmg: times the minion's strength; a torpedo also times its blast share. snub_accel: times the pace 0.8.
##   wing_skill, crew_skill: think intervals stay fixed; 0 also stops energy requests and shield focus.
##   drift_*: no drift on a target too far to fight, or while a Snap is ready; drift_max_secs beats drift_min_secs.
##   wing_home_hull: the share (Ship.hull_frac()) under which a wingman flies home, until it is back to 0.85 or to that
##   share if higher; 0 = never. With damage_model off the share is the hull, with it on the function meter (engines,
##   guns, armour sections, on a Fighter never above the cockpit's health).
##   wing_chase: times how far a wingman may chase (guard, cover, hold, the shape's); 1 = as without the option. An
##   "attack" order keeps its own limit (squad_engine.gd ATTACK_LEASH), which wing_chase does not touch.
##   Both are asked by team, so a person's own wings on that team follow them too; bought ships do not.

## name -> [lowest, highest, may one team be named].
const TABLE := {
	"snub_aim_error": [0.0, 0.5, true], "skiff_aim_error": [0.0, 0.5, true], "leader_aim_error": [0.0, 0.5, true],
	"snub_turn": [0.1, 10.0, true], "skiff_turn": [0.1, 10.0, true], "leader_turn": [0.1, 10.0, true],
	"snub_accel": [10.0, 2000.0, true], "skiff_accel": [10.0, 2000.0, true], "leader_accel": [10.0, 2000.0, true],
	"m_bolt_dmg": [0.0, 200.0, true], "m_torp_dmg": [0.0, 200.0, true], "m_cannon_dmg": [0.0, 200.0, true], "m_pd_dmg": [0.0, 200.0, true],
	"wing_skill": [0.0, 1.0, true], "crew_skill": [0.0, 1.0, true],
	"snap_off_nose": [0.0, 3.2, true], "drift_stop_err": [0.0, 3.2, true], "drift_range": [0.0, 5000.0, true],
	"drift_min_secs": [0.0, 5.0, true], "drift_max_secs": [0.0, 10.0, true], "drift_wait_secs": [0.0, 10.0, true],
	"drift_reserve": [0.0, 200.0, true], "drift_mid_skill": [0.0, 1.0, true], "drift_slow_gap": [0.0, 10.0, true],
	"drift_ahead_secs": [0.0, 3.0, true],
	"refit_price_share": [0.0, 300.0, false],
	"sendhome_share": [0.0, 1.0, true], "sendhome_limit_s": [0.0, 3600.0, true],
	"hurt_rule": [0.0, 1.0, true],
	"crew_seal_s": [0.0, 120.0, true],
	"post_guard": [0.0, 3.0, true],
	"wing_home_hull": [0.0, 0.95, true], "wing_chase": [0.1, 3.0, true],
}
## The start of a minion's names, by minion type.
const MINION_PREFIX := {"fighter": "snub", "bomber": "skiff", "corvette": "leader"}

## "<team>:<name>" -> number; empty without the option.
static var _pairs := {}


## Forget every number.
static func clear() -> void:
	_pairs = {}


## True when a number is set; a place that would build a key asks this first, once.
static func active() -> bool:
	return not _pairs.is_empty()


## Why the command line's words cannot be used ("" when they can): --ai-set may stand there once.
static func words_error(args: PackedStringArray) -> String:
	var n := 0
	for a: String in args:
		if a == "--ai-set" or a.begins_with("--ai-set="):
			n += 1
	return "--ai-set is given more than once" if n > 1 else ""


## Read `text` and keep all its numbers, or none when any part is bad. Returns "" or why the first bad part is bad.
static func take(text: String) -> String:
	_pairs = {}
	var got := {}
	if text.contains(" ") or text.contains(",") or text.contains("\t"):
		return "a space, a tab or a comma is in \"%s\"" % text
	for part: String in text.split(";"):
		var rest := part
		var teams: Array = [0, 1]
		var named := part.begins_with("0:") or part.begins_with("1:")
		if named:
			teams = [int(part.left(1))]
			rest = part.substr(2)
		var kv := rest.split("=")
		if kv.size() != 2 or kv[0] == "" or not kv[1].is_valid_float():
			return "\"%s\" is not a name=value pair" % part
		if not TABLE.has(kv[0]):
			return "unknown name \"%s\"" % kv[0]
		var row: Array = TABLE[kv[0]]
		if named and not bool(row[2]):
			return "\"%s\" takes no team" % kv[0]
		var v := kv[1].to_float()
		if is_nan(v) or is_inf(v) or v < float(row[0]) or v > float(row[1]):
			return "\"%s\" is out of range (%s to %s)" % [part, str(row[0]), str(row[1])]
		if kv[0] == "refit_price_share" and v != floorf(v):
			return "\"%s\" takes whole percents" % kv[0]
		if kv[0] == "post_guard" and v != floorf(v):
			return "\"%s\" takes whole numbers" % kv[0]
		if kv[0] == "post_guard" and (v == 1.0 or v == 2.0):
			return "\"%s\": %d is not built yet" % [kv[0], int(v)]
		for t: int in teams:
			got["%d:%s" % [t, kv[0]]] = v
	_pairs = got
	return ""


## Team `team`'s number `key`: the test's own, or `normal` when none was given.
static func value(team: int, key: String, normal: float) -> float:
	if _pairs.is_empty():
		return normal
	return float(_pairs.get("%d:%s" % [team, key], normal))


## The same for a minion: `key` is "aim_error", "turn" or "accel".
static func minion(team: int, type_id: String, key: String, normal: float) -> float:
	if _pairs.is_empty():
		return normal
	return value(team, "%s_%s" % [str(MINION_PREFIX.get(type_id, type_id)), key], normal)


## The kept numbers, sorted ("none" when there are none).
static func describe() -> String:
	if _pairs.is_empty():
		return "none"
	var keys: Array = _pairs.keys()
	keys.sort()
	var words := PackedStringArray()
	for k: String in keys:
		words.append("%s=%s" % [k, str(_pairs[k])])
	return ";".join(words)

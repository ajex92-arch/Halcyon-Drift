class_name ReplayOptions
extends RefCounted
## WHAT THIS IS: what lets `--replay=<file>` start the match the recording came from with no
## other option. A bug report is "here is the recording": the person who reads it types one
## option and gets the same match, the same rules, the same seat, instead of having to guess
## the seed, the team, the difficulty and the test switches that were on.
##
## HOW IT WORKS: Game calls fill() while it reads the launch options, before anything else
## reads them. fill() reads the first line of the log (its header) and, for each setting the
## header names, adds the matching launch option unless one was given on the command line (an
## option typed by hand always wins, and then the replay's header check says that the match
## differs). It also adds --auto and --bot=replay so that the match starts at once and nothing
## buys or launches for the human: the log's own commands do that. The header's rule variants are
## returned in `variants` for Game to use as they are. The per-team variants (variants_team0 and
## variants_team1, the AI lane's) become --variant-team0 and --variant-team1, and for those the
## header wins over the command line (a replay of a variant match needs no retyped option). The header keeps four groups of
## settings, written by OrderLog.make_header(): the seed, role, team and preset; `play=`
## (difficulty, Unlock everything, the damage and flight switches); `opts=` (the test options
## that change the simulation, such as no-jungle); and the wings. Display-only switches (`screen=`,
## such as No fog) are not applied: they never change the match.
## The header also names the map, as map=<id>, only for a match on a map other than the standard one; fill() gives it as the launch option map.
## parse_until() turns the text of --replay-until (seconds, or minutes and seconds as m:ss)
## into seconds.
##
## recorded_rules() gives the computer Admirals' replay (--admiral-replay) the preset and rule variants
## of its recording, and nothing else.
##
## recorded_model() says which damage model a recording was made with, which a replay plays whatever today's default is.
##
## WHO USES IT: Game._parse_options() (fill, recorded_rules); Game._apply_recorded_model() (recorded_model);
## OrderQueue.configure() (parse_until).

## The test options that change the simulation and that the header lists in `opts=`.
const SIM_OPTIONS := ["no-crew-captains", "no-pilots", "no-jungle", "no-admiral-ai", "no-admiral-field", "no-tail-gun", "skill-jitter", "admiral-ai", "admiral-profile", "admiral-set", "team-view-sees-all", "ai-level", "ai-set", "no-ms-memory", "no-siege-fleet", "parts"]
## The header words that name a team's own rule variants: this text plus the team (0 or 1), for
## example "variants_team0".
const TEAM_KEY := "variants_team"


## The header line of the log in `path` as {key: value}, or {} when it cannot be read or is not
## a match log.
static func header_of(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var line := f.get_line().strip_edges()
	if not line.begins_with("log "):
		return {}
	var head := {}
	for word in line.split(" ", false):
		var eq := word.find("=")
		if eq > 0:
			head[word.substr(0, eq)] = word.substr(eq + 1)
	return head


## Add to `options` the launch options the header of the --replay log asks for (see HOW IT
## WORKS). Returns the header's rule variants as a Dictionary, or {} when there are none or
## there is no replay.
static func fill(options: Dictionary) -> Dictionary:
	var file: Variant = options.get("replay")
	if not (file is String) or (file as String) == "":
		return {}
	var head := header_of(file as String)
	if head.is_empty():
		return {}
	_give(options, "auto", true)
	_give(options, "bot", "replay")
	var role := str(head.get("role", "pilot"))
	if role == "spectator":
		_give(options, "all-ai", true)
	else:
		_give(options, "role", role)
		_give(options, "team", "vhorr" if str(head.get("team", "0")) == "1" else "aurelian")
	if str(head.get("seed", "")).is_valid_int():
		_give(options, "seed", str(head["seed"]))
	if str(head.get("preset", "")) != "":
		_give(options, "preset", str(head["preset"]))
	if str(head.get("map", "")) != "":
		_give(options, "map", str(head["map"]))
	_team_variant_options(options, head)
	_play_options(options, str(head.get("play", "")))
	_sim_options(options, str(head.get("opts", "")))
	_wing_options(options, str(head.get("wings", "off")), str(head.get("cwings", "0")))
	var variants = JSON.parse_string(str(head.get("variants", "")))
	return variants if typeof(variants) == TYPE_DICTIONARY else {}


## For --admiral-replay=<file> (and no --replay): the rules the computer Admirals' recording was
## made with. Adds the header's preset to `options` unless one was typed, and returns the header's
## rule variants; {} when there is no such replay or the file cannot be read. The seed, the map and
## the seat are typed by hand as before.
static func recorded_rules(options: Dictionary) -> Dictionary:
	var file: Variant = options.get("admiral-replay")
	if options.get("replay") is String or not (file is String):
		return {}
	var head := header_of(file as String)
	if head.is_empty():
		return {}
	if str(head.get("preset", "")) != "":
		_give(options, "preset", str(head["preset"]))
	var variants = JSON.parse_string(str(head.get("variants", "")))
	return variants if typeof(variants) == TYPE_DICTIONARY else {}


## The damage model the recording of --replay (or, without one, of --admiral-replay) was made with: its header's
## damage_model, "off" when the header names none (it was made before the standard rules had it on); "" when no
## recording is played or it cannot be read.
static func recorded_model(options: Dictionary) -> String:
	return recorded_key(options, "damage_model")


## recorded_model() for any rule `key` that a recording made before it plays "off" (damage_model, order_hold,
## cpu_templates, move_free, move_dot, move_net, drone_stay, deputy_hand).
static func recorded_key(options: Dictionary, key: String) -> String:
	var file: Variant = options.get("replay")
	if not (file is String) or (file as String) == "":
		file = options.get("admiral-replay")
	if not (file is String) or (file as String) == "":
		return ""
	var head := header_of(file as String)
	if head.is_empty():
		return ""
	return str(_read_variants(str(head.get("variants", ""))).get(key, "off"))


## `--replay-until`'s text as seconds of match time: "150" or "2:30" is 150. Returns -1.0 when the
## text is not a time.
static func parse_until(text: String) -> float:
	var t := text.strip_edges()
	if t.contains(":"):
		var parts := t.split(":")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_float():
			return -1.0
		return float(int(parts[0])) * 60.0 + parts[1].to_float()
	return t.to_float() if t.is_valid_float() else -1.0


## The per-team rule variants of the match (the AI lane's --variant-team0 and --variant-team1).
## When the header has a variants_team0= or variants_team1= word, the log is the one that says: each
## team's variants become that team's option, whatever the command line gave. A team the header
## does not name has none, so a typed option for it is dropped too. An option typed by hand that
## says something else is reported in one line (see conflict_line()). A header with neither word
## (a match played without the option, or a log made before the words existed) leaves the command
## line alone, so an older recording still replays with its option typed again.
static func _team_variant_options(options: Dictionary, head: Dictionary) -> void:
	if not head.has(TEAM_KEY + "0") and not head.has(TEAM_KEY + "1"):
		return
	for team: int in range(2):
		var opt_name := "variant-team%d" % team
		var logged := _read_variants(str(head.get(TEAM_KEY + str(team), "")))
		if options.has(opt_name):
			var typed := _pairs_to_variants(str(options[opt_name]))
			if typed != logged:
				print(conflict_line(team, str(options[opt_name]), logged))
		if logged.is_empty():
			options.erase(opt_name)
		else:
			options[opt_name] = _variants_to_pairs(logged)


## The one line a replay prints when the command line gave team `team` a variant that the recording
## does not agree with: it names the option, what was typed and what the recording holds (and says
## the recording's is used).
static func conflict_line(team: int, typed: String, logged: Dictionary) -> String:
	var held := _variants_to_pairs(logged)
	return "replay: --variant-team%d=%s does not match the recording (%s); using the recording's" % [team, typed, held if held != "" else "no variant for this team"]


## A header's JSON word as a Dictionary (name -> value text), {} when it is not one.
static func _read_variants(word: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(word)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var out := {}
	for k: Variant in (parsed as Dictionary):
		out[str(k)] = str((parsed as Dictionary)[k])
	return out


## A launch option's "name:value,name:value" text as a Dictionary (a part that is not name:value is skipped).
static func _pairs_to_variants(text: String) -> Dictionary:
	var out := {}
	for pair in text.split(",", false):
		var kv := pair.split(":")
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out


## A Dictionary of variants as "name:value,name:value" (names in alphabetical order), the launch option's text.
static func _variants_to_pairs(variants: Dictionary) -> String:
	var keys := variants.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k: Variant in keys:
		parts.append("%s:%s" % [str(k), str(variants[k])])
	return ",".join(parts)


## Add option `key` = `value` unless the command line gave it.
static func _give(options: Dictionary, key: String, value: Variant) -> void:
	if not options.has(key):
		options[key] = value


## The `play=` word ("difficulty:medium,unlock:0,dmg:1,flight:1") as launch options.
static func _play_options(options: Dictionary, word: String) -> void:
	for pair in word.split(",", false):
		var kv := pair.split(":")
		if kv.size() != 2:
			continue
		match kv[0]:
			"difficulty":
				_give(options, "difficulty", kv[1])
			"unlock":
				_give(options, "unlock-all", kv[1])
			"dmg":
				_give(options, "damage-modifiers-removed", kv[1])
			"flight":
				_give(options, "big-hull-flight", kv[1])


## The `opts=` word ("no-jungle,skill-jitter:0.2" or "none") as launch options.
static func _sim_options(options: Dictionary, word: String) -> void:
	if word == "none" or word == "":
		return
	for item in word.split(",", false):
		var colon := item.find(":")
		var key := item if colon < 0 else item.substr(0, colon)
		if SIM_OPTIONS.has(key):
			_give(options, key, true if colon < 0 else item.substr(colon + 1))


## The wings: `wings` is the human seat's wing ("off" or "hull,hull,hull"), `cwings` is 1 when the
## computer pilots' seats have the test wing too.
static func _wing_options(options: Dictionary, wings: String, cwings: String) -> void:
	if wings == "off" or wings == "":
		_give(options, "test-wing", "0")
	elif wings == ",".join(PackedStringArray(Ships.TEST_WING)):
		_give(options, "test-wing", "1")
	else:
		_give(options, "wingmen", wings)
	_give(options, "cpu-wings", "1" if cwings == "1" else "0")

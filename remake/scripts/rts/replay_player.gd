class_name ReplayPlayer
extends RefCounted
## WHAT THIS IS: the part of the order queue that plays a match log back. Two kinds:
## replay 1 (--replay=<file>) plays back what a human did (the "h" order lines, the "c" flight
## controls of the human pilot and the "b" hangar commands) in place of the human, and replay 2
## (--admiral-replay=<file>) plays back the computer Admirals' orders (the "a" lines) and their
## decisions about their own ships (the `f` lines: launch, recall, resume, end) and the fleet layer's
## goal lane (the `f` line "goal") in place of their thinking. Either way the match is run again with the same seed and options, and at every
## fingerprint line of the log the live fingerprint must be the same: it prints "replay: ok
## t=<tick>" or "replay: MISMATCH t=<tick> log=<hash> run=<hash>", and at the end "replay: end ..."
## and a last "replay: ok" or "replay: MISMATCH".
##
## HOW IT WORKS: start() reads the file (OrderLog.read) and files the orders it plays
## by the tick they were carried out on. OrderQueue asks due(tick) at the top of each
## tick, asks check_header() once at the first tick (a log made with another seed,
## preset, rule variants, map or starting state refuses to replay, before any order),
## and calls compare() at every fingerprint tick. A GAME_SPEED line is played as a
## happening only: the person's speed change counted as input to the Deputy's clock, so
## the replay files it on the same tick and leaves the pace to whoever watches. So is an
## `i` line (replay 1), an order of the person that was refused as it was given.
## Replay 1 also plays the human's two other kinds of lines. controls_at(tick, seat) gives the
## flight controls the pilot's ship used on that tick (the last `c` line at or before it), which
## PlayerController puts into the ship in place of the keys and the mouse. commands_due(tick)
## gives the hangar commands given when that many ticks had been taken, which OrderQueue runs
## between two ticks through HumanCmd; a surrender vote answered by a key (commands_inside(tick))
## is played inside its tick, where the keys are read in play. A log made by another build still plays, with a warning
## that names both builds. `until` (--replay-until) is the match time at which the replay stops;
## so does the end of the recording (stop_tick).
##
## WHO USES IT: OrderQueue (OrderQueue.replay); PlayerController (through OrderQueue);
## tests/order_replay.gd and tests/record_check.gd check it.

## Header keys a replay does not compare: the build (a warning instead) and what only the screen shows.
const IGNORED_KEYS := ["build", "screen"]
## Header keys a version 1 log does not have.
const NEW_KEYS := ["play", "opts"]
## What the player is told when another version of the game recorded another opening.
const OTHER_VERSION := "This recording was made with another version of the game and cannot be played."

## The log's contents (OrderLog.read), or empty.
var data := {}
## True for replay 2 (the computer's orders), false for replay 1 (the human's).
var as_computer := false
## The orders to play, by the tick they were carried out on: tick -> Array of records.
var _by_tick := {}
## How many fingerprint lines were compared.
var compared := 0
## How many of them differed.
var mismatches := 0
## The verdict of the closing line (finish()): true for "replay: ok".
var verdict_ok := false
## True if the log's header and the live match agree.
var header_ok := true
## The words for the screen when the last header check refused the recording ("" when it did not).
var refusal := ""
## The rule switches the recording does not name (they did not exist when it was made), from the last header check.
var unnamed := PackedStringArray()
## The match time (seconds) at which the replay stops, or -1.0 for "at the end of the recording".
var until := -1.0
## The last tick the recording knows (its end line, else the highest tick of any line).
var stop_tick := 0
## How many ticks the recorded flight controls were put into the pilot's ship.
var controls_played := 0
## How many hangar commands were run.
var commands_played := 0
## How many hangar commands gave another result than the recording says.
var command_diffs := 0
## Where the next `c` line to read is in data["controls"].
var _c_next := 0
## The newest `c` line read for each seat: seat -> HumanLines.parse_controls() result.
var _c_now := {}
## Where the next `b` command to run is in data["commands"].
var _b_next := 0


## Read `file_path` and file the orders to play. Returns false if it cannot be read.
func start(file_path: String, computer: bool) -> bool:
	as_computer = computer
	data = OrderLog.read(file_path)
	if str(data["header"]) == "":
		print("replay: cannot read a match log from the file given")
		return false
	var want := "a" if computer else "h"
	# Replay 2 also plays the computer Admirals' decisions about their own ships (the `f` lines,
	# AdmiralField), each where the file has it among the orders.
	var field: Array = data["field"] if computer else []
	var f_next := 0
	var orders: Array = data["orders"]
	for i in orders.size() + 1:
		while f_next < field.size() and int((field[f_next] as Dictionary)["after"]) <= i:
			_file(field[f_next])
			f_next += 1
		if i == orders.size():
			break
		var o: Dictionary = orders[i]
		if Order.marker(o) != want:
			continue
		_file(o)
	if not computer:
		for r: Dictionary in data["refusals"]:
			_file(r)
	stop_tick = int(data["last_tick"])
	return true


## File record `o` (an order, or an `f` line's record) under the tick it is played on: the apply tick, but a computer order read
## with a d word (o["decided"], a delayed fleet order) under its decision tick, where the queue takes it in to carry it out later.
func _file(o: Dictionary) -> void:
	var tick := int(o["tick"]) if o.has("decided") else int(o["apply_tick"])
	if not _by_tick.has(tick):
		_by_tick[tick] = []
	(_by_tick[tick] as Array).append(o)


## Do the log's header and the live match agree (seed, preset, rule variants, seat, map
## counts, wing switches, play switches and the starting fingerprint; the build and the screen
## switches are not compared)? Prints "replay: header mismatch" and what differs when they do
## not, says so (OTHER_VERSION) when the one difference is the opening and another build
## recorded it, and keeps the words for the screen in `refusal`; a log from another build whose
## header agrees prints a warning and still plays. A
## rule switch the log does not name is played as absent (see _variants_agree) and said in one
## line.
func check_header(w: World) -> bool:
	var live := OrderLog.make_header(w)
	var logged: String = data["header"]
	var live_head := _head_of(live)
	var log_head: Dictionary = data["head"]
	var old_log := int(data.get("version", 1)) < 2
	# A log that names no parts switch was made before it, or with none typed: a typed --parts is not held against it.
	if not ("," + str(log_head.get("opts", ""))).contains(",parts:"):
		var kept := PackedStringArray()
		for item in str(live_head.get("opts", "")).split(",", false):
			if not item.begins_with("parts:"):
				kept.append(item)
		live_head["opts"] = ",".join(kept) if not kept.is_empty() else "none"
	var diffs := PackedStringArray()
	for key in live_head:
		if IGNORED_KEYS.has(key) or (old_log and NEW_KEYS.has(key)):
			continue
		if key == "variants":
			if not _variants_agree(str(log_head.get(key, "")), str(live_head[key])):
				diffs.append(str(key))
			continue
		if str(log_head.get(key, "")) != str(live_head[key]):
			diffs.append(str(key))
	for key in log_head:
		if not IGNORED_KEYS.has(key) and not live_head.has(key):
			diffs.append(str(key))
	header_ok = diffs.is_empty() and logged != ""
	refusal = ""
	if not header_ok:
		print("replay: header mismatch (%s)" % ", ".join(diffs))
		for key in diffs:
			print("replay: header %s: log %s / run %s" % [key, str(log_head.get(key, "-")).left(80), str(live_head.get(key, "-")).left(80)])
		refusal = "This recording cannot be played (header mismatch: %s)." % ", ".join(diffs)
		# The opening alone differs, with as many units, and another build recorded it: something
		# the fingerprint holds has changed between the versions, as the turrets' hull once did.
		if diffs.size() == 1 and diffs[0] == "fp0" and str(log_head.get("fp0", "")).get_slice(",", 0) == str(live_head.get("fp0", "")).get_slice(",", 0) and str(log_head.get("build", "")) != str(live_head.get("build", BuildId.UNKNOWN)):
			refusal = OTHER_VERSION
			print("replay: %s" % OTHER_VERSION)
	if header_ok:
		if not unnamed.is_empty():
			print("replay: the recording does not name %s: played without them" % ", ".join(unnamed))
		_warn_build(str(log_head.get("build", "")), str(live_head.get("build", BuildId.UNKNOWN)))
	return header_ok


## Do the rule variants of the log (`logged`, the header's variants= word) and of this run
## (`live`) agree? A switch the log does not name goes into `unnamed`: the run must not have it,
## or have it "off". Words that are not both a table are compared as text.
func _variants_agree(logged: String, live: String) -> bool:
	unnamed.clear()
	var from_log: Variant = JSON.parse_string(logged) if logged != "" else null
	var from_run: Variant = JSON.parse_string(live) if live != "" else null
	if not (from_log is Dictionary and from_run is Dictionary):
		return logged == live
	var was: Dictionary = from_log
	var now: Dictionary = from_run
	for key: String in Rules.VARIANT_DEFAULTS:
		if not was.has(key):
			unnamed.append(key)
	var agree := true
	for key: Variant in was:
		if not now.has(key) or str(was[key]) != str(now[key]):
			agree = false
	for key: Variant in now:
		var value := str(now[key])
		if not was.has(key) and value != "" and value != "off":
			print("replay: the recording does not name %s and this run has it as %s: type --variant=%s:off" % [key, value, key])
			agree = false
	return agree


## Say so when the log was made by another build than this one (the replay still runs).
func _warn_build(logged: String, live: String) -> void:
	if logged == live and logged != BuildId.UNKNOWN:
		return
	if logged == "":
		print("replay: warning: the recording does not name its build (an older log); this build is %s" % live)
	elif logged == live:
		print("replay: warning: the build is not known (both are \"%s\"), so the replay cannot tell if the code is the same" % live)
	else:
		print("replay: warning: the recording was made by build %s and this is build %s; the replay still runs, but another build may play differently" % [logged, live])


## The orders to carry out on `tick`, in the file's order (each is returned once).
func due(tick: int) -> Array:
	if not _by_tick.has(tick):
		return []
	var list: Array = _by_tick[tick]
	_by_tick.erase(tick)
	return list


## The flight controls of the pilot in `seat` on `tick`: the newest `c` line at or before it,
## read by HumanLines.parse_controls(). {} when the recording has none for that seat yet.
func controls_at(tick: int, seat: int) -> Dictionary:
	var lines: Array = data["controls"]
	while _c_next < lines.size() and int((lines[_c_next] as Array)[0]) <= tick:
		var row: Array = lines[_c_next]
		_c_next += 1
		var vec := HumanLines.parse_controls(str(row[2]))
		if not vec.is_empty():
			_c_now[int(row[1])] = vec
	return _c_now.get(seat, {})


## The hangar commands to run now: every `b` command given when `tick` ticks or fewer had been
## taken and not run yet, in the file's order (each is returned once). A vote answer given
## inside a tick whose tick has passed without playing it (commands_inside) is not run late:
## it is left out, counted in command_diffs and named in one line.
func commands_due(tick: int) -> Array:
	var out: Array = []
	var cmds: Array = data["commands"]
	while _b_next < cmds.size() and int((cmds[_b_next] as Dictionary)["tick"]) <= tick:
		var cmd: Dictionary = cmds[_b_next]
		_b_next += 1
		if _given_inside(cmd):
			command_diffs += 1
			print("replay: the vote answer of tick %d was not played on its tick and is left out" % int(cmd["tick"]))
			continue
		out.append(cmd)
	return out


## The vote answers given by a key inside tick `tick`: while the next command not yet run is such
## a "vote" of exactly this tick, it is returned (each once).
func commands_inside(tick: int) -> Array:
	var out: Array = []
	var cmds: Array = data["commands"]
	while _b_next < cmds.size() and _given_inside(cmds[_b_next]) and int((cmds[_b_next] as Dictionary)["tick"]) == tick:
		out.append(cmds[_b_next])
		_b_next += 1
	return out


## Is `cmd` a vote answer given inside a tick (a "vote" whose second argument is 1)?
static func _given_inside(cmd: Dictionary) -> bool:
	var args: Array = cmd["args"]
	return str(cmd["kind"]) == "vote" and args.size() > 1 and int(args[1]) == 1


## How many of the orders to play have not been played yet (0 when the run reached the
## last of them).
func left_over() -> int:
	var n := 0
	for tick in _by_tick:
		n += (_by_tick[tick] as Array).size()
	return n


## How many hangar commands of the recording have not been run yet.
func commands_left() -> int:
	return (data["commands"] as Array).size() - _b_next


## Compare the live fingerprint `fp` ("<units>,<hash8>") with the log's line for `tick`,
## if it has one. Prints "replay: ok t=<tick>" or, the first time they differ, the
## MISMATCH line.
func compare(tick: int, fp: String) -> void:
	var hashes: Dictionary = data["hashes"]
	if not hashes.has(tick):
		return
	compared += 1
	var logged := str(hashes[tick])
	var live := fp.replace(",", " ")
	if logged == live:
		print("replay: ok t=%d" % tick)
		return
	mismatches += 1
	if mismatches == 1:
		print("replay: MISMATCH t=%d log=%s run=%s" % [tick, logged.get_slice(" ", 1), live.get_slice(" ", 1)])


## A hangar command gave `got` ("" for success) but the recording says `logged` ("ok" or
## "refused"): count it and say so the first time.
func note_command(cmd: Dictionary, got: String) -> void:
	commands_played += 1
	var now := "ok" if got == "" else "refused"
	if now == str(cmd["result"]):
		return
	command_diffs += 1
	if command_diffs == 1:
		print("replay: a command gave another result than the recording: t=%d %s was %s, now %s" % [int(cmd["tick"]), str(cmd["kind"]), str(cmd["result"]), now])


## The end of the run: print the closing lines. `fp` is the live "<units>,<hash8>"; `decided` is true
## when the match is over (won, or surrendered).
func finish(tick: int, fp: String, decided: bool) -> void:
	var live_end := "%d %s" % [tick, fp.replace(",", " ")]
	print("replay: end %s" % live_end)
	var logged_end := str(data.get("end", ""))
	if logged_end != "" and logged_end != live_end:
		print("replay: the log's end line is %s" % logged_end)
	if not as_computer:
		print("replay: %d control lines and %d hangar commands played (%d commands gave another result)" % [controls_played, commands_played, command_diffs])
	# A playback of a human that plays the whole recording ends on the recording's last tick. One stopped
	# earlier, with the match still in play, has only not played all of it. One whose match is decided on
	# another tick, with or without --replay-until, did not play the same match (the fingerprint knows no
	# votes), and neither did one without --replay-until that goes on past that tick. The tick alone, not
	# the end line's hash: the two runs may close their logs at different moments of the last tick.
	var ends_well := true
	if not as_computer and logged_end != "":
		var last := int(logged_end.get_slice(" ", 0))
		if tick < last and not decided:
			print("replay: stopped before the recording's end (tick %d of %d)" % [tick, last])
		elif tick != last and (decided or until < 0.0):
			ends_well = false
			print("replay: the recording ends at tick %d, this run at tick %d" % [last, tick])
	verdict_ok = header_ok and mismatches == 0 and compared > 0 and command_diffs == 0 and ends_well
	print("replay: %s (%d fingerprint lines compared, %d differ)" % ["ok" if verdict_ok else "MISMATCH", compared, mismatches])


## The key=value words of a header line as a Dictionary.
func _head_of(line: String) -> Dictionary:
	var head := {}
	for word in line.split(" ", false):
		var eq := word.find("=")
		if eq > 0:
			head[word.substr(0, eq)] = word.substr(eq + 1)
	return head

extends Node
## WHAT THIS IS: the check that an Admiral's recording plays back with the same 30-second clock as the match
## (order REPLAY1), and that the Deputy takes its own holds off the build list when the person is back. Every order
## of a person counts as input to the Deputy's clock (Absence), so a playback must file the same happening on the
## same tick for a speed change and for an order refused as it was given, and must read the recorded player's open
## command view or board, not the watcher's.
##
## HOW IT WORKS: matches in the seat of a human Admiral, stepped by hand, one after the other. A recording case
## records a log, plays it back and compares, tick by tick, whether the Deputy holds the seat (deputy.away), the tick
## of the last input (absence.last_input) and, every 100 ticks, the match's fingerprint.
##   n1, v1  a speed change to 75 (the playback keeps the watcher's pace); the watcher's click and speed change
##           at VIEWER_TICK file nothing
##   n2      an order refused as it is given
##   n3      a log with `i` lines reads the same orders and fingerprints
##   v2      after --replay-until the person plays on: their speed change counts
##   n5      a flying Admiral with the command view open: the playback counts the same; a watcher's view changes nothing
##   n4      the Deputy holds a build item by its own rule and the person comes back (an order, flight, the Deputy's
##           button, a CANCEL of that item) or switches the Deputy off or to another preset: the Deputy's hold ends,
##           the person's own stays, nothing is refused. Under the old rules ("order_hold" off) the hold stays.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --force-hud --test=replay1_check
## It prints "replay1_check: <n> checks, <k> failures" and, only when k is 0, "replay1_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=replay1_check (it calls setup()); run_checks has one row for it.

## The scene a match is built from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## The tick on which the recording gives its one thing: the Deputy holds the seat by then (30 s is 1800 ticks).
const ACT_TICK := 2000
## The tick on which the viewer of n1's playback clicks and changes the speed.
const VIEWER_TICK := 3900
## The last tick of each match: past the second time the Deputy takes the seat.
const END_TICK := 4100
## The last tick of n5's flight: launch at 100, thrust 120 to 300, the command view open 320 to 700.
const FLY_END := 900

## The match main.gd built, left standing and not stepped.
var world: World
## How many checks were made.
var _checks := 0
## How many of them failed.
var _fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	w.set_physics_process(false)
	_run.call_deferred()


## All cases, then the closing line.
func _run() -> void:
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	var hold: Variant = Game.variants.get("order_hold", "")
	Game.variants["order_hold"] = "off"
	_speed_case(dir.path_join("replay1_n1.log"))
	_after_stop_case(dir.path_join("replay1_n1.log"))
	_refused_case(dir.path_join("replay1_n2.log"), dir.path_join("replay1_n3.log"), dir.path_join("replay1_n3_with.log"))
	_flight_case(dir.path_join("replay1_n5.log"))
	_hold_case("off", "order")
	Game.variants["order_hold"] = "on"
	for way: String in ["order", "flight", "cell", "cancel", "off", "preset"]:
		_hold_case("on", way)
	Game.variants["order_hold"] = hold
	Game.world = world
	print("replay1_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("replay1_check: 0 failures")
	get_tree().quit()


## Count one check and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("replay1_check: %s %s %s" % ["PASS" if ok else "FAIL", what, detail])


## A new match in the seat of a human Admiral with no computer pilots, stepped by the check.
func _new_world() -> World:
	Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("admiral")
	Game.options.erase("no-pilots")
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## One tick of `w`.
func _step(w: World) -> void:
	Game.world = w
	w._physics_process(1.0 / 60.0)


## The Deputy's clock of `w` as one short text: does it hold the seat, and the tick of the last input.
func _clock(w: World) -> String:
	var d := w.orders.deputy
	return "no deputy" if d == null else "%s %d" % [d.away, d.absence.last_input]


## What a trace holds for tick `i`: the clock, and every 100 ticks the match's fingerprint too.
func _mark(w: World, i: int) -> String:
	return _clock(w) + ("  " + str(OrderLog.fingerprint_pair(w)) if i % 100 == 0 else "")


## An order of the person in the Admiral's seat, from the screen's door; returns the queue's answer.
func _person(w: World, kind: String, settings: Dictionary, target_kind: String = "none", target = null) -> String:
	return w.orders.submit(Order.make(kind, w.human_team, Rules.ADMIRAL_SEAT, true, settings, [], target_kind, target))


## A speed change to 75 (an order of a person).
func _send_speed(w: World) -> String:
	return SpeedControl.send(w, 75)


## An order of the person that is refused as it is given: a Move for a squadron that does not exist.
func _send_refused(w: World) -> String:
	return w.orders.submit(Order.make(OrderKinds.MOVE, w.human_team, Rules.ADMIRAL_SEAT, true, {}, [999999], "point", Vector2(1000.0, 1000.0)))


## Record a match at `path` that gives one thing (`send`) at ACT_TICK; returns the trace of every tick,
## and the answer of `send` as the last entry.
func _record(path: String, send: Callable) -> Array:
	var w := _new_world()
	w.orders.open_log(path)
	var trace: Array = []
	var answer := ""
	for i in range(1, END_TICK + 1):
		_step(w)
		if i == ACT_TICK:
			answer = str(send.call(w))
			# Back to 1x by hand (not an order): at a lower pace the World takes no tick on some steps of this check.
			w.speed.set_hundredths(100)
		trace.append(_mark(w, i))
	w.orders.close(w)
	_drop(w)
	trace.append(answer)
	return trace


## A new match that plays the log at `path` back.
func _replay_world(path: String) -> World:
	var had := Game.options.has("replay")
	var old: Variant = Game.options.get("replay")
	Game.options["replay"] = path
	var w := _new_world()
	Game.options.erase("replay")
	if had:
		Game.options["replay"] = old
	return w


## Play the log at `path` back; with `viewer` the person watching clicks and changes the speed at VIEWER_TICK.
## Returns the trace of every tick, and as the last entry the pace just after ACT_TICK.
func _playback(path: String, viewer: bool) -> Array:
	var w := _replay_world(path)
	var trace: Array = []
	var pace := 0.0
	for i in range(1, END_TICK + 1):
		_step(w)
		if i == ACT_TICK + 5:
			pace = w.speed.factor
		if viewer and i == VIEWER_TICK:
			_send_speed(w)
			_send_refused(w)
			w.speed.set_hundredths(100)
		trace.append(_mark(w, i))
	_drop(w)
	trace.append(str(pace))
	return trace


## The first tick in `from`..`to` on which the two traces differ, or 0 when they agree on all of them.
func _first_difference(a: Array, b: Array, from: int, to: int) -> int:
	for tick in range(from, to + 1):
		if a[tick - 1] != b[tick - 1]:
			return tick
	return 0


## How many lines of the file at `path` begin with `start`.
func _lines_beginning(path: String, start: String) -> int:
	var n := 0
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		if line.begins_with(start):
			n += 1
	return n


## n1 and v1: a speed change, and a viewer's own click and speed change.
func _speed_case(path: String) -> void:
	var rec := _record(path, _send_speed)
	var rep := _playback(path, true)
	var d := _first_difference(rec, rep, 1, VIEWER_TICK - 1)
	var holds: bool = str(rec[ACT_TICK - 2]).begins_with("true") and str(rec[ACT_TICK + 1]).begins_with("false")
	var said := str(rec[END_TICK])
	var pace := str(rep[END_TICK])
	_check("n1 a speed change counts the same in the playback", said == "" and holds and d == 0 and pace == "1.0",
		"answer '%s', the Deputy held and let go %s, the playback's pace after it %s, first difference at tick %d (%s / %s)" % [said,
			holds, pace, d, rec[maxi(d, 1) - 1], rep[maxi(d, 1) - 1]])
	var v := _first_difference(rec, rep, VIEWER_TICK, END_TICK)
	_check("v1 the viewer's own click and speed change file nothing", str(rec[VIEWER_TICK - 1]).begins_with("true") and v == 0,
		"first difference at tick %d (%s / %s)" % [v, rec[maxi(v, 1) - 1], rep[maxi(v, 1) - 1]])


## v2: the playback of n1's log stops at 0:40 (tick 2400); the person who plays on changes the speed at VIEWER_TICK.
func _after_stop_case(path: String) -> void:
	Game.options["replay-until"] = "0:40"
	var rep := _playback(path, true)
	Game.options.erase("replay-until")
	var before := str(rep[VIEWER_TICK - 2])
	var after := str(rep[VIEWER_TICK + 2])
	# (The step on which the replay stops takes no tick, so the tick of the change is just under VIEWER_TICK.)
	_check("v2 after --replay-until the person's speed change counts", before.begins_with("true") and after.begins_with("false") and int(after.get_slice(" ", 1)) > VIEWER_TICK - 5,
		"before '%s', after '%s'" % [before, after])


## Launch the person's own ship, buying the free hull first; returns the answers ("" when both were taken).
func _launch(w: World) -> String:
	var said := ""
	if w.human.hull_id == "":
		said += HumanCmd.run(w, "buy_hull", [Ships.FREE_HULL])
	return said + HumanCmd.run(w, "launch")


## The trace of n5's flight in `w`. With `record` the Admiral launches, thrusts, lets go, opens the command view (the
## ship brakes by itself) and closes it; a playback does that from its log, and `tab` opens the watcher's own view
## while the recorded thrust is held.
func _fly(w: World, record: bool, tab: bool) -> Array:
	var trace: Array = []
	var launched := ""
	for i in range(1, FLY_END + 1):
		_step(w)
		# The mark first: a playback runs the recorded launch at the top of the next tick.
		trace.append(_mark(w, i))
		if record and i == 100:
			launched = _launch(w)
		if record and i == 120:
			Input.action_press("thrust_forward")
		if record and i == 300:
			Input.action_release("thrust_forward")
		if record and i == 320:
			w.view_open = true
		if record and i == 700:
			w.view_open = false
		if tab and (i == 200 or i == 260):
			w.view_open = i == 200
	trace.append(launched)
	trace.append(w.human.ship != null)
	return trace


## n5: a flying Admiral opens the view while the away time runs.
func _flight_case(path: String) -> void:
	var w := _new_world()
	w.orders.open_log(path)
	var rec := _fly(w, true, false)
	w.orders.close(w)
	_drop(w)
	for tab: bool in [false, true]:
		var p := _replay_world(path)
		var rep := _fly(p, false, tab)
		_drop(p)
		var d := _first_difference(rec, rep, 1, FLY_END)
		_check("n5 the open view counts the same in the playback%s" % (", the watcher's view changing nothing" if tab else ""),
			str(rec[FLY_END]) == "" and bool(rec[FLY_END + 1]) and bool(rep[FLY_END + 1]) and d == 0,
			"launch '%s', flying %s/%s, at tick 600 the match reads '%s', first difference at tick %d (%s / %s)" % [rec[FLY_END],
				rec[FLY_END + 1], rep[FLY_END + 1], rec[599], d, rec[maxi(d, 1) - 1], rep[maxi(d, 1) - 1]])


## `n` ticks of a team with an empty treasury, so nothing on its build list can start.
func _poor_steps(w: World, n: int) -> void:
	for i in n:
		w.teams[w.human_team].treasury = 0.0
		_step(w)


## n4: the Deputy holds a build item by its own rule (the person's first), then the person does `way`; `rule` is
## the switch "order_hold".
func _hold_case(rule: String, way: String) -> void:
	var w := _new_world()
	var team := w.human_team
	var production := w.teams[team].production
	var deputy := w.orders.deputy
	var said := ""
	if way == "flight":
		_step(w)
		said += _launch(w)
	for i in 3:
		said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
	_poor_steps(w, 10)
	var listed: bool = production.items.size() >= 3
	var mine := str(production.items[0]["id"]) if listed else ""
	var theirs := str(production.items[2]["id"]) if listed else ""
	said += _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", theirs)
	var present: bool = way == "off" or way == "preset"
	if present:
		said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var held := false
	for i in 8000:
		_poor_steps(w, 1)
		if bool(production.find(mine).get("held", false)) and (present or deputy.away):
			held = true
			break
	var cursor := w.events_rts.next_index(team)
	match way:
		"order":
			_person(w, OrderKinds.DRONE, {"node": ""})
		"flight":
			Input.action_press("thrust_forward")
		"cell":
			_person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
		"cancel":
			_person(w, OrderKinds.CANCEL, {}, "item", mine)
		"off":
			_person(w, OrderKinds.DEPUTY, {"preset": "off"})
		"preset":
			var other := ""
			for key: String in AdmiralProfileData.PRESETS:
				if key != "balanced" and other == "":
					other = key
			_person(w, OrderKinds.DEPUTY, {"preset": other})
	_poor_steps(w, 5)
	Input.action_release("thrust_forward")
	var released := 0
	var refused := 0
	for rec: Dictionary in w.events_rts.read_from(team, cursor):
		var data: Dictionary = rec.get("data", {})
		if str(rec.get("kind", "")) == "item_held" and str(data.get("item", "")) == mine and int(data.get("held", 1)) == 0:
			released += 1
		elif str(rec.get("kind", "")) == "order_refused" and int(data.get("seat", 0)) != Rules.ADMIRAL_SEAT:
			refused += 1
	var still: bool = production.find(mine).get("held", false)
	var theirs_held: bool = production.find(theirs).get("held", false)
	var ok: bool = held and theirs_held and refused == 0
	if way == "cancel":
		ok = ok and production.find(mine).is_empty()
	elif rule == "off":
		ok = ok and released == 0 and still
	else:
		ok = ok and released > 0
	_check("n4 the Deputy's hold, rule %s, then %s" % [rule, way], ok,
		"answers '%s', the Deputy held it %s; then released %d time(s), held still %s, the person's held %s, refused %d" % [said,
			held, released, still, theirs_held, refused])
	_drop(w)


## n2 and n3: an order refused as it is given, and the log reader on a log with an `i` line.
func _refused_case(path: String, without: String, with_line: String) -> void:
	var rec := _record(path, _send_refused)
	var rep := _playback(path, false)
	var d := _first_difference(rec, rep, 1, END_TICK)
	var said := str(rec[END_TICK])
	_check("n2 a refused order counts the same in the playback", said != "" and d == 0,
		"answer '%s', `i` lines %d, first difference at tick %d (%s / %s)" % [said, _lines_beginning(path, "i "), d, rec[maxi(d, 1) - 1], rep[maxi(d, 1) - 1]])
	var kept := PackedStringArray()
	var added := PackedStringArray()
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		if line.begins_with("i "):
			continue
		kept.append(line)
		added.append(line)
		if line.begins_with("h "):
			added.append("i %s 0 %d MOVE gone" % [line.get_slice(" ", 1), Rules.ADMIRAL_SEAT])
	for pair: Array in [[without, kept], [with_line, added]]:
		var f := FileAccess.open(str(pair[0]), FileAccess.WRITE)
		f.store_string("\n".join(pair[1] as PackedStringArray) + "\n")
		f.close()
	var a := OrderLog.read(without)
	var b := OrderLog.read(with_line)
	var same: bool = str(a["header"]) == str(b["header"]) and str(a["orders"]) == str(b["orders"]) and str(a["results"]) == str(b["results"]) \
		and str(a["hashes"]) == str(b["hashes"]) and str(a["end"]) == str(b["end"]) and int(a["last_tick"]) == int(b["last_tick"])
	_check("n3 a log with `i` lines reads the same orders and fingerprints", added.size() > kept.size() and same,
		"%d `i` lines added, orders %d / %d" % [added.size() - kept.size(), (a["orders"] as Array).size(), (b["orders"] as Array).size()])

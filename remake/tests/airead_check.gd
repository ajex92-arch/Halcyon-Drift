extends Node
## WHAT THIS IS: the check of the readings for tuning the computer players: "minion" deaths split by minion type, the map,
## overload and vent counts on the result line, and the fun probe's --fun-wings and --fun-drift parts.
## HOW IT WORKS: setup() sets the two switches, makes a fun probe of its own, launches two ships that nobody flies (a
## Scout as the victim, a computer Fighter as the gunner) and runs all cases at once, by hand. Parts are reached only by
## the probe's names, their own file and has_method(), so that a missing piece fails its own case with no script error.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --sim-only --seed=7 --map=trace --cpu-wings --test=airead_check
## The last line is "airead_check: N failures".
## WHO USES IT: main.gd loads it for --test=airead_check, a check for changes to the fun probe's readings.

## The wings part's file (it may be missing).
const WINGS_PATH := "res://tests/lib/fun_probe_wings.gd"
## The drift part's file (it may be missing).
const DRIFT_PATH := "res://tests/lib/fun_probe_drift.gd"
## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0
## The fun probe under test.
var probe: Node
## The ship that gets hit (a Scout of team 0; null if it did not launch).
var victim: Ship
## The ship that hits (a computer Fighter of team 1; null if it did not launch).
var gunner: Ship


## main.gd calls this once, right after the World is built. The cases run here, in order.
func setup(w: World) -> void:
	world = w
	process_physics_priority = 100
	Game.options["fun-wings"] = true
	Game.options["fun-drift"] = true
	probe = (load("res://tests/fun_probe.gd") as Script).new()
	add_child(probe)
	probe.call("setup", world)
	victim = _pilot(0, "scout")
	gunner = _pilot(1, "fighter")
	for cases: Callable in [_kill_cases, _result_cases, _class_cases, _drift_cases, _tick_cases, _hook_cases, _switch_cases]:
		cases.call()


## The first physics tick: print the result and quit.
func _physics_process(_dt: float) -> void:
	set_physics_process(false)
	print("airead_check: %d checks, %d failures" % [checks, fails])
	print("airead_check: %d failures" % fails)
	get_tree().quit()


## K1, K2: the minion deaths by type in the probe's kill book.
func _kill_cases() -> void:
	var book: Object = probe.get("kills")
	var sent := _minion_dies(book, "bomber")
	var types: Variant = null if book == null else book.get("minion_deaths_by_type")
	var seen := "no part" if types == null else "minion_deaths_by_type %s" % str(types)
	print("REACHED K1: %s" % seen)
	_expect("K1", sent and _num(_at(types, "bomber"), 1.0) and _num(_at(types, "fighter"), 0.0) and _num(_at(types, "corvette"), 0.0), "sent %s, %s" % [sent, seen])
	sent = _minion_dies(book, "fighter") and _minion_dies(book, "fighter")
	var shares: Variant = null
	var by: Variant = null
	if book != null and victim != null:
		var at := victim.global_position
		book.call("on_unit_killed", world, victim, DamageInfo.from_unit(null, 10.0, Rules.W_COLLISION, at))
		var lost := DamageInfo.from_unit(null, 10.0, Rules.W_BOLT, at)
		lost.source_is_minion = true
		lost.source_team = 1
		book.call("on_unit_killed", world, victim, lost)
		by = book.get("deaths_by")
		if book.has_method("_type_shares"):
			shares = book.call("_type_shares")
	seen = "no part" if shares == null else "shares %s deaths_by %s" % [str(shares), str(by)]
	print("REACHED K2: %s" % seen)
	var ok := sent and _num(_at(shares, "fighter"), 0.4) and _num(_at(shares, "bomber"), 0.2) and _num(_at(shares, "corvette"), 0.0)
	# The shot whose minion is gone is a minion's death by cause too (counting=2; before, it was "other").
	ok = ok and _num(_at(shares, "minion_unknown"), 0.2) and _num(_at(by, "minion"), 4.0) and _num(_at(by, "rock"), 1.0) and _at(by, "other") == null
	_expect("K2", ok, "sent %s, shares %s, deaths_by %s" % [sent, str(shares), str(by)])


## M1, M2: the map and the two counts on the result line.
func _result_cases() -> void:
	var out: Variant = probe.call("_results", probe.get("ms"), 100.0)
	var map_id: Variant = _at(out, "map")
	print("REACHED M1: %s" % ("no part" if map_id == null else "map %s" % str(map_id)))
	_expect("M1", map_id is String and str(map_id) == "trace", "map %s" % str(map_id))
	var was: Array = [_at(out, "overloads_started"), _at(out, "vents_started")]
	Game.count_usage("overloads_started")
	Game.count_usage("vents_started", 2)
	var again: Variant = probe.call("_results", probe.get("ms"), 100.0)
	var now: Array = [_at(again, "overloads_started"), _at(again, "vents_started")]
	var seen := "overloads %s then %s, vents %s then %s" % [str(was[0]), str(now[0]), str(was[1]), str(now[1])]
	print("REACHED M2: %s" % ("no part" if now[0] == null else seen))
	_expect("M2", _num(was[0], 0.0) and _num(was[1], 0.0) and _num(now[0], 1.0) and _num(now[1], 2.0), seen)


## W1 to W4: the wings part's classes, rates and wing samples.
func _class_cases() -> void:
	var part := _fresh(WINGS_PATH)
	var got: Array = []
	if part != null and part.has_method("class_for"):
		for a: Array in [[true, "fighter", false, 0, false], [true, "bomber", false, 0, false], [false, "fighter", true, 200, false],
				[false, "fighter", true, 100, false], [false, "fighter", false, 0, true], [false, "scout", false, 0, true]]:
			got.append(part.callv("class_for", a))
	_expect("W1", got == ["minion", "", "wingman", "crew", "pilot", ""], "got %s" % str(got))
	part = _fresh(WINGS_PATH)
	var fighter: Variant = null
	if part != null and part.has_method("add") and part.has_method("results"):
		for a: Array in [["pilot", "secs", 90.0], ["minion", "secs", 120.0], ["pilot", "hits"], ["pilot", "hits"], ["pilot", "hits"],
				["pilot", "kills"], ["minion", "hits"]]:
			part.callv("add", a)
		fighter = _at(part.call("results"), "fighter")
	var pilot: Variant = _at(fighter, "pilot")
	var wingman: Variant = _at(fighter, "wingman")
	var ok := _num(_at(pilot, "minutes"), 1.5) and _num(_at(pilot, "hits_per_min"), 2.0) and _num(_at(pilot, "kills_per_min"), 0.667)
	ok = ok and _num(_at(_at(fighter, "minion"), "hits_per_min"), 0.5)
	ok = ok and wingman is Dictionary and (wingman as Dictionary).has("hits_per_min") and _at(wingman, "hits_per_min") == null
	_expect("W2", ok, "fighter %s" % str(fighter))
	part = _fresh(WINGS_PATH)
	var wing: Variant = null
	if part != null and part.has_method("add_wing_sample") and part.has_method("add_lost") and part.has_method("results"):
		for a: Array in [[false, false], [false, true], [true, true], [true, true], [false, false], [true, true], [false, null]]:
			part.call("add_wing_sample", "wingman", 1, 0.25, a[0], a[1])
		part.call("add_lost", "wingman")
		wing = _at(_at(part.call("results"), "wing"), "wingman")
	ok = _num(_at(wing, "trips_home"), 2.0) and _num(_at(wing, "near_samples"), 3.0) and _num(_at(wing, "near_share"), 0.667)
	ok = ok and _num(_at(wing, "minutes"), 0.029) and _num(_at(wing, "lost"), 1.0)
	_expect("W3", ok, "wingman %s" % str(wing))
	part = _fresh(WINGS_PATH)
	var m := world.spawn_minion(1, "fighter", "mid", Vector2(MapLayout.CX, MapLayout.CY))
	var cls: Variant = null
	if part != null and m != null and part.has_method("class_of"):
		cls = part.call("class_of", m)
	print("REACHED W4: %s" % ("no part" if cls == null else "class_of %s" % str(cls)))
	_expect("W4", cls is String and str(cls) == "minion", "minion %s, class_of %s" % [m != null, str(cls)])


## D1 to D6: the drift part's windows, deaths and self boosts, by hand on one part.
func _drift_cases() -> void:
	var part := _fresh(DRIFT_PATH)
	for f: String in ["note_drift", "note_hit", "close_old", "note_death", "results", "note_boost"]:
		if part != null and not part.has_method(f):
			part = null
	_drift_case("D1", part, [["note_drift", 7, true, 10.0], ["note_drift", 7, true, 10.5], ["note_drift", 7, false, 11.0],
			["note_hit", 7, 12.9], ["note_hit", 7, 12.95], ["close_old", 13.1]], {"drifts": 1, "whole": 1, "followed": 1})
	_drift_case("D2", part, [["note_drift", 7, true, 20.0], ["note_drift", 7, false, 20.4], ["note_drift", 7, true, 21.0],
			["note_drift", 7, false, 21.2], ["note_hit", 7, 22.0], ["close_old", 30.0]], {"drifts": 3, "whole": 3, "followed": 3})
	_drift_case("D3", part, [["note_drift", 7, true, 30.0], ["note_drift", 7, false, 30.4], ["note_hit", 7, 32.5], ["close_old", 40.0]], {"drifts": 4, "whole": 4, "followed": 3})
	_drift_case("D4", part, [["note_drift", 7, true, 50.0], ["note_death", 7, true, 50.2], ["note_drift", 8, true, 60.0],
			["note_drift", 8, false, 60.5], ["note_hit", 8, 60.6], ["note_death", 8, false, 61.0], ["note_death", 9, true, 70.0]], {"drifts": 7, "deaths": 2, "cut": 3, "whole": 4, "followed": 3})
	var out: Variant = null
	if part != null:
		part.set("secs", 300.0)
		out = part.call("results")
		part.set("has_boost_rule", true)
	var ok := _num(_at(out, "drifts_per_10min"), 14.0) and _num(_at(out, "followed_share"), 0.75) and _num(_at(out, "cut"), 3.0)
	ok = ok and out is Dictionary and (out as Dictionary).has("self_boosts") and _at(out, "self_boosts") == null
	_expect("D5", ok, "results %s" % str(out))
	_drift_case("D6", part, [["note_boost", 9, false, false], ["note_boost", 9, true, false], ["note_boost", 9, true, false], ["note_boost", 9, false, false],
			["note_boost", 9, true, true], ["note_boost", 9, false, false], ["note_boost", 9, true, false]], {"self_boosts": 2})


## One drift case: make the calls in `steps` ([name, arguments...]), then every count in `want` must be at its value.
func _drift_case(label: String, part: Object, steps: Array, want: Dictionary) -> void:
	var got := {}
	var ok := part != null
	if ok:
		for s: Array in steps:
			part.callv(s[0], s.slice(1))
	for key: String in want:
		var v: Variant = null if part == null else part.get(key)
		got[key] = v
		ok = ok and _num(v, float(want[key]))
	_expect(label, ok, "no part" if part == null else "got %s, want %s" % [str(got), str(want)])


## T1, T2: one tick of fresh parts with the gunner drifting, then one after it left the world.
func _tick_cases() -> void:
	# Nobody flies the gunner, so its drift stays on (for H1 too). Where the game has the flight's own flag, set it as well.
	if gunner != null:
		gunner.controls.drift = true
		if "drifting" in gunner:
			gunner.set("drifting", true)
	var wings := _fresh(WINGS_PATH)
	var drift := _fresh(DRIFT_PATH)
	var have := gunner != null and wings != null and drift != null and wings.has_method("tick") and drift.has_method("tick")
	if have:
		for part: Object in [wings, drift]:
			part.set("on", true)
			part.set("world", world)
			part.set("_last_tick", world.tick_count - 3)
			part.call("tick", 1.0 / 60.0)
	var w_secs: Variant = _at(_at(null if wings == null else wings.get("fighter"), "pilot"), "secs")
	var d_secs: Variant = null if drift == null else drift.get("secs")
	var drifts: Variant = null if drift == null else drift.get("drifts")
	var seen := "wings pilot secs %s, drift secs %s, drifts %s" % [str(w_secs), str(d_secs), str(drifts)]
	print("REACHED T1: %s" % (seen if have else "no part"))
	_expect("T1", have and _num(w_secs, 0.05) and _num(d_secs, 0.05) and _num(drifts, 1.0), seen)
	if have:
		gunner.alive = false
		drift.set("_last_tick", world.tick_count - 3)
		drift.call("tick", 1.0 / 60.0)
		gunner.alive = true
	var cut: Variant = null if drift == null else drift.get("cut")
	var deaths: Variant = null if drift == null else drift.get("deaths")
	seen = "cut %s, deaths %s" % [str(cut), str(deaths)]
	print("REACHED T2: %s" % (seen if have else "no part"))
	_expect("T2", have and _num(cut, 1.0) and _num(deaths, 0.0), seen)


## H1, H2: the probe passes a hit and a death on to its own two parts.
func _hook_cases() -> void:
	var wings: Object = probe.get("wings")
	var drift: Object = probe.get("drift")
	var have := victim != null and gunner != null and wings != null and drift != null
	var hits: Array = [null, null]
	var drifts: Array = [null, null]
	if have:
		hits[0] = _at(_at(wings.get("fighter"), "pilot"), "hits")
		drifts[0] = drift.get("drifts")
		probe.call("_on_damage_applied", victim, DamageInfo.from_unit(gunner, 10.0, Rules.W_BOLT, gunner.global_position), 10.0, 10.0)
		hits[1] = _at(_at(wings.get("fighter"), "pilot"), "hits")
		drifts[1] = drift.get("drifts")
	var seen := "pilot hits %s then %s, drifts %s then %s" % [str(hits[0]), str(hits[1]), str(drifts[0]), str(drifts[1])]
	print("REACHED H1: %s" % (seen if have else "no part"))
	var ok := have and hits[0] != null and drifts[0] != null
	_expect("H1", ok and _num(hits[1], float(hits[0]) + 1.0) and _num(drifts[1], float(drifts[0]) + 1.0), seen)
	if have:
		probe.call("_on_unit_killed", gunner, DamageInfo.from_unit(victim, 10.0, Rules.W_BOLT, victim.global_position))
	var deaths: Variant = null if drift == null else drift.get("deaths")
	var cut: Variant = null if drift == null else drift.get("cut")
	seen = "deaths %s, cut %s" % [str(deaths), str(cut)]
	print("REACHED H2: %s" % (seen if have else "no part"))
	_expect("H2", have and _num(deaths, 1.0) and _num(cut, 1.0), seen)


## S1 to S3: the two switches, and the line each part prints at its end.
func _switch_cases() -> void:
	var own_w: Object = probe.get("wings")
	var own_d: Object = probe.get("drift")
	_expect("S1", own_w != null and own_d != null and own_w.get("on") == true and own_d.get("on") == true, "wings %s, drift %s" % [own_w != null, own_d != null])
	var wings := _fresh(WINGS_PATH)
	var drift := _fresh(DRIFT_PATH)
	var have := wings != null and drift != null and wings.has_method("start") and drift.has_method("start")
	var states: Array = []
	if have:
		Game.options.erase("fun-wings")
		Game.options.erase("fun-drift")
		wings.call("start", world)
		drift.call("start", world)
		states.append_array([wings.get("on"), drift.get("on")])
		Game.options["fun-wings"] = true
		Game.options["fun-drift"] = "on"
		wings.call("start", world)
		drift.call("start", world)
		states.append_array([wings.get("on"), drift.get("on")])
		Game.options["fun-wings"] = "off"
		wings.call("start", world)
		states.append(wings.get("on"))
	_expect("S2", states == [false, false, true, true, false], "on: %s" % str(states))
	var w_lines: Variant = null
	var d_lines: Variant = null
	if have and wings.has_method("finish") and drift.has_method("finish"):
		wings.call("finish")
		drift.call("finish")
		w_lines = wings.get("lines")
		d_lines = drift.get("lines")
	Game.options.erase("fun-wings")
	Game.options.erase("fun-drift")
	var ok := w_lines is Array and (w_lines as Array).is_empty() and d_lines is Array and (d_lines as Array).size() == 1
	ok = ok and str((d_lines as Array)[0]).begins_with("DRIFT_JSON ")
	_expect("S3", ok, "wings lines %s, drift lines %s" % [str(w_lines), str(d_lines)])


## Count one check; print a FAIL line when it does not hold.
func _expect(label: String, ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL %s: %s" % [label, detail])


## Launch a ship of `hull` for `team` with a pilot record that has no brain, so nobody flies it.
func _pilot(team: int, hull: String) -> Ship:
	var p := PilotProfile.new("airead-%d" % team, team, 20 + world.profiles.size(), false)
	p.hull_id = hull
	world.profiles.append(p)
	return world.launch(p)


## A new part from the file at `path`, or null when there is no such file.
func _fresh(path: String) -> Object:
	if not ResourceLoader.exists(path):
		return null
	return (load(path) as GDScript).new()


## A minion of type `mtype` kills the victim in the books of `book`. False when the part, ship or minion is missing.
func _minion_dies(book: Object, mtype: String) -> bool:
	if book == null or victim == null:
		return false
	var m := world.spawn_minion(1, mtype, "mid", victim.global_position)
	if m == null:
		return false
	book.call("on_unit_killed", world, victim, DamageInfo.from_unit(m, 10.0, Rules.W_BOLT, m.global_position))
	return true


## The entry `key` of `d`, or null when `d` is not a dictionary or has no such entry.
func _at(d: Variant, key: String) -> Variant:
	if not d is Dictionary:
		return null
	return (d as Dictionary).get(key)


## True when `v` is a number within 0.001 of `want`.
func _num(v: Variant, want: float) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and absf(float(v) - want) <= 0.001

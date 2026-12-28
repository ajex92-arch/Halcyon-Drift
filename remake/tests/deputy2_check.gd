extends Node
## WHAT THIS IS: the check of order DEPUTY2: the Deputy respects what the person did in the build list (an item the
## person held or resumed is the person's) and takes its own habit, the Fighter repeat, with it when it goes.
##
## HOW IT WORKS: matches in the seat of a human Admiral, stepped by hand, one after the other, with no computer pilots
## and, where a case needs the Deputy to hold, with an empty treasury so nothing on the build list can start. Every
## act of the person goes through the screen's door (the order queue's submit).
##   r1  the person resumes the item the Deputy holds: 10 seconds later it has not been held again
##   r2  the person resumes it and holds it again before the Deputy's next think: the Deputy does not let it go, not
##       with money to pay it and not when it is switched off
##   r3  the Deputy's own hold still ends when the Deputy is switched off; the person's own hold stays
##   r4  under the old rules ("order_hold" off) a resumed item is held again, so an old recording plays as before
##   p1  the Fighter repeat the Deputy turned on goes off when the Deputy is switched off
##   p2  the same when the person comes back by an order after the Deputy took the seat
##   p3  a repeat the person left on before the Deputy came stays
##   p4  a repeat the person turned on while the Deputy was there stays
##   m1  a recording with a resume and a Deputy switched off plays back the same, with the new behaviour
##   q1  a repeat the person turns off beside the Deputy stays off
##   q2  it stays off when the person changes the Deputy's preset
##   q3  the person switches the Deputy off and on again: the Deputy turns the repeat on as before
##   q4  the person turns the repeat on again: it is on again also after something else took it off
##   t1a a repeat the person turned on stays on beside the Deputy with the fleet at its target
##   t1b the same when the Deputy took the seat on its own
##   t1c the Deputy's own repeat still goes off at the target
##   t1d under the old rules the Deputy turns a person's repeat off at the target, as it did
##   q5  the person comes back by turning it off; the Deputy takes the seat again and leaves it off
##   q6  under the old rules the Deputy turns it on again
##   q7  a buy whose own repeat is off is not turning it off: the Deputy turns it on again
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --force-hud --test=deputy2_check
## It prints "deputy2_check: <n> checks, <k> failures" and, only when k is 0, "deputy2_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=deputy2_check (it calls setup()); run_checks has one row for it.

## The scene a match is built from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## Ten seconds of the match, in ticks.
const TEN_SECONDS := 600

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
	var hold: Variant = Game.variants.get("order_hold", "")
	Game.variants["order_hold"] = "on"
	_resume_case()
	_resume_and_hold_case()
	_own_hold_case()
	_repeat_case("p1 the Deputy's repeat goes off with it", -1, -1, 0)
	_back_by_order_case()
	_repeat_case("p3 a repeat the person left on stays", 1, -1, 1)
	_repeat_case("p4 a repeat the person turned on beside the Deputy stays", -1, 1, 1)
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	_playback_case(dir.path_join("deputy2_m1.log"))
	_off_beside_case()
	_turned_on_again_case()
	_off_on_return_case()
	_buy_case()
	_theirs_case("t1a a repeat the person turned on stays on beside the Deputy, the fleet at its target", false)
	_theirs_case("t1b the same when the Deputy took the seat on its own", true)
	_own_at_target_case()
	Game.variants["order_hold"] = "off"
	_old_rules_case()
	_old_rules_repeat_case()
	_old_rules_target_case()
	Game.variants["order_hold"] = hold
	Game.world = world
	print("deputy2_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("deputy2_check: 0 failures")
	get_tree().quit()


## Count one check and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("deputy2_check: %s %s %s" % ["PASS" if ok else "FAIL", what, detail])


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


## `n` ticks of `w`; with `money` 0 or more the team's treasury is set to it before every tick.
func _steps(w: World, n: int, money: float = -1.0) -> void:
	for i in n:
		if money >= 0.0:
			w.teams[w.human_team].treasury = money
		Game.world = w
		w._physics_process(1.0 / 60.0)


## An order of the person in the Admiral's seat, from the screen's door; returns the queue's answer.
func _person(w: World, kind: String, settings: Dictionary, target_kind: String = "none", target = null) -> String:
	return w.orders.submit(Order.make(kind, w.human_team, Rules.ADMIRAL_SEAT, true, settings, [], target_kind, target))


## Is item `id` of `w`'s build list held?
func _held(w: World, id: String) -> bool:
	return bool(w.teams[w.human_team].production.find(id).get("held", false))


## The Fighter repeat of `w`'s build list: 1 on, 0 off.
func _repeat(w: World) -> int:
	return int(w.teams[w.human_team].production.repeat.get(Ships.DEFAULT_HULL, 0))


## The person queues three Fighter squadrons, holds the third, switches the Deputy on and waits, the treasury empty,
## until the Deputy holds the first. Returns [the first's id, the third's id, whether the Deputy held, the answers].
func _set_up_hold(w: World) -> Array:
	var said := ""
	for i in 3:
		said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
	_steps(w, 10, 0.0)
	var items := w.teams[w.human_team].production.items
	if items.size() < 3:
		return ["", "", false, said + " list %d" % items.size()]
	var first := str(items[0]["id"])
	var third := str(items[2]["id"])
	said += _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", third)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var held := false
	for i in 1800:
		_steps(w, 1, 0.0)
		if _held(w, first):
			held = true
			break
	return [first, third, held, said]


## r1: resume, then ten seconds of the Deputy.
func _resume_case() -> void:
	var w := _new_world()
	var s := _set_up_hold(w)
	var said := str(s[3]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 0}, "item", s[0])
	var again := 0
	for i in TEN_SECONDS:
		_steps(w, 1, 0.0)
		if _held(w, str(s[0])):
			again += 1
	_check("r1 an item the person resumed is not held again", bool(s[2]) and said == "" and again == 0,
		"answers '%s', the Deputy held it first %s, held on %d of the %d ticks after the resume" % [said, s[2], again, TEN_SECONDS])
	_drop(w)


## r2: resume and hold again before the next think, then money for it, then the Deputy switched off.
func _resume_and_hold_case() -> void:
	var w := _new_world()
	var s := _set_up_hold(w)
	var said := str(s[3]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 0}, "item", s[0])
	said += _person(w, OrderKinds.HOLD_ITEM, {"hold": 1}, "item", s[0])
	var let_go := 0
	for i in TEN_SECONDS:
		_steps(w, 1, 100000.0)
		if not _held(w, str(s[0])):
			let_go += 1
	var before := _held(w, str(s[0]))
	said += _person(w, OrderKinds.DEPUTY, {"preset": "off"})
	_steps(w, 5, 0.0)
	_check("r2 an item the person resumed and held again is not let go", bool(s[2]) and said == "" and let_go == 0 and before and _held(w, str(s[0])),
		"answers '%s', the Deputy held it first %s, let go on %d ticks with money, held after the Deputy is off %s" % [said, s[2], let_go, _held(w, str(s[0]))])
	_drop(w)


## r3: the Deputy's own hold ends with it, the person's own hold stays.
func _own_hold_case() -> void:
	var w := _new_world()
	var s := _set_up_hold(w)
	var said := str(s[3]) + _person(w, OrderKinds.DEPUTY, {"preset": "off"})
	_steps(w, 5, 0.0)
	_check("r3 the Deputy's own hold still ends with it", bool(s[2]) and said == "" and not _held(w, str(s[0])) and _held(w, str(s[1])),
		"answers '%s', the Deputy held it %s; after: the Deputy's %s, the person's %s" % [said, s[2], _held(w, str(s[0])), _held(w, str(s[1]))])
	_drop(w)


## r4: under the old rules the Deputy holds a resumed item again.
func _old_rules_case() -> void:
	var w := _new_world()
	var s := _set_up_hold(w)
	var said := str(s[3]) + _person(w, OrderKinds.HOLD_ITEM, {"hold": 0}, "item", s[0])
	var again := false
	for i in TEN_SECONDS:
		_steps(w, 1, 0.0)
		again = again or _held(w, str(s[0]))
	_check("r4 under the old rules a resumed item is held again", bool(s[2]) and said == "" and again,
		"answers '%s', the Deputy held it first %s, held again %s" % [said, s[2], again])
	_drop(w)


## Step until the Fighter repeat is on (the treasury empty), at most `n` ticks; returns whether it is.
func _wait_repeat(w: World, n: int) -> bool:
	for i in n:
		if _repeat(w) == 1:
			return true
		_steps(w, 1, 0.0)
	return _repeat(w) == 1


## p1, p3, p4: the person sets the repeat to `before` (-1: not at all), switches the Deputy on, sets it off and on again
## to `during` (-1: not at all), then switches the Deputy off; the repeat must be `after`.
func _repeat_case(what: String, before: int, during: int, after: int) -> void:
	var w := _new_world()
	var said := ""
	if before >= 0:
		said += _person(w, OrderKinds.SET_REPEAT, {"repeat": before}, "id", Ships.DEFAULT_HULL)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var on := _wait_repeat(w, 1800)
	if during >= 0:
		said += _person(w, OrderKinds.SET_REPEAT, {"repeat": 0}, "id", Ships.DEFAULT_HULL)
		said += _person(w, OrderKinds.SET_REPEAT, {"repeat": during}, "id", Ships.DEFAULT_HULL)
		_steps(w, 120, 0.0)
	var was := _repeat(w)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "off"})
	_steps(w, 5, 0.0)
	_check(what, said == "" and on and was == 1 and _repeat(w) == after,
		"answers '%s', the repeat was on beside the Deputy %s, before it went %d, after %d (wanted %d)" % [said, on, was, _repeat(w), after])
	_drop(w)


## p2: the Deputy takes the seat after the quiet, turns the repeat on, and the person comes back by an order.
func _back_by_order_case() -> void:
	var w := _new_world()
	var deputy := w.orders.deputy
	var on := false
	for i in Absence.AWAY_TICKS + 1800:
		_steps(w, 1, 0.0)
		if deputy.away and _repeat(w) == 1:
			on = true
			break
	var said := _person(w, OrderKinds.DRONE, {"node": ""})
	_steps(w, 5, 0.0)
	_check("p2 the Deputy's repeat goes off when the person is back", on and not deputy.away and _repeat(w) == 0,
		"answer '%s', the Deputy held the seat with the repeat on %s; after: away %s, repeat %d" % [said, on, deputy.away, _repeat(w)])
	_drop(w)


## A match where the person switched the Deputy on, waited for its repeat and turned it off. Returns [the match, the
## answers, whether the repeat was on].
func _turned_off_beside() -> Array:
	var w := _new_world()
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var on := _wait_repeat(w, 1800)
	said += _person(w, OrderKinds.SET_REPEAT, {"repeat": 0}, "id", Ships.DEFAULT_HULL)
	_steps(w, 5, 0.0)
	return [w, said, on]


## Step `n` ticks with an empty treasury; returns on how many of them the repeat was on.
func _ticks_on(w: World, n: int) -> int:
	var on := 0
	for i in n:
		_steps(w, 1, 0.0)
		on += _repeat(w)
	return on


## q1, q2, q3: turned off beside the Deputy, then its preset changed, then the Deputy switched off and on.
func _off_beside_case() -> void:
	var s := _turned_off_beside()
	var w: World = s[0]
	var said := str(s[1])
	var on := _ticks_on(w, TEN_SECONDS)
	_check("q1 a repeat the person turned off beside the Deputy stays off", bool(s[2]) and said == "" and on == 0,
		"answers '%s', it was on before %s, on again on %d of %d ticks" % [said, s[2], on, TEN_SECONDS])
	said += _person(w, OrderKinds.DEPUTY, {"preset": "attack"})
	on = _ticks_on(w, TEN_SECONDS)
	_check("q2 it stays off when the Deputy's preset changes", bool(s[2]) and said == "" and on == 0,
		"answers '%s', on on %d of %d ticks" % [said, on, TEN_SECONDS])
	said += _person(w, OrderKinds.DEPUTY, {"preset": "off"})
	_steps(w, 5, 0.0)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var again := _wait_repeat(w, TEN_SECONDS)
	_check("q3 the Deputy switched off and on again by the person turns it on as before", bool(s[2]) and said == "" and again,
		"answers '%s', on again %s" % [said, again])
	_drop(w)


## q4: turned off and then on again by the person; when it goes off by other means, the Deputy turns it on.
func _turned_on_again_case() -> void:
	var s := _turned_off_beside()
	var w: World = s[0]
	var said := str(s[1]) + _person(w, OrderKinds.SET_REPEAT, {"repeat": 1}, "id", Ships.DEFAULT_HULL)
	_steps(w, 120, 0.0)
	var was := _repeat(w)
	w.teams[w.human_team].production.set_repeat(Ships.DEFAULT_HULL, false)
	var again := _wait_repeat(w, TEN_SECONDS)
	_check("q4 turned on again by the person it is the Deputy's to run", bool(s[2]) and said == "" and was == 1 and again,
		"answers '%s', on after the person's click %d, turned on by the Deputy after it went off %s" % [said, was, again])
	_drop(w)


## q5: the Deputy holds the seat after the quiet, the person's first act turns its repeat off, and the quiet comes again.
func _off_on_return_case() -> void:
	var w := _new_world()
	var deputy := w.orders.deputy
	var on := false
	for i in Absence.AWAY_TICKS + 1800:
		_steps(w, 1, 0.0)
		if deputy.away and _repeat(w) == 1:
			on = true
			break
	var said := _person(w, OrderKinds.SET_REPEAT, {"repeat": 0}, "id", Ships.DEFAULT_HULL)
	_steps(w, 5, 0.0)
	var back := not deputy.away
	var again := false
	for i in Absence.AWAY_TICKS + 1800:
		_steps(w, 1, 0.0)
		if deputy.away:
			again = true
			break
	var ticks := _ticks_on(w, TEN_SECONDS)
	_check("q5 turned off on coming back, it stays off when the Deputy takes the seat again", said == "" and on and back and again and ticks == 0,
		"answer '%s', on with the seat taken %s, the person back %s, away again %s, on on %d of %d ticks" % [said, on, back, again, ticks, TEN_SECONDS])
	_drop(w)


## q6: under the old rules the Deputy turns the repeat on again.
func _old_rules_repeat_case() -> void:
	var s := _turned_off_beside()
	var w: World = s[0]
	var again := _wait_repeat(w, TEN_SECONDS)
	_check("q6 under the old rules the Deputy turns it on again", bool(s[2]) and str(s[1]) == "" and again,
		"answers '%s', on again %s" % [s[1], again])
	_drop(w)


## q7: the person buys a Fighter squadron with the buy's repeat off (as every buy from the screen is unless the person
## picked repeat), then cancels it so the fleet is short again.
func _buy_case() -> void:
	var w := _new_world()
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var on := _wait_repeat(w, 1800)
	said += _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane", "repeat": 0})
	_steps(w, 2, 0.0)
	var items := w.teams[w.human_team].production.items
	if items.size() > 0:
		said += _person(w, OrderKinds.CANCEL, {}, "item", str(items[0]["id"]))
	var again := _wait_repeat(w, TEN_SECONDS)
	_check("q7 a buy whose repeat is off does not turn the Deputy's repeat off for good", said == "" and on and again,
		"answers '%s', the repeat was on %s, on again %s, list %d" % [said, on, again, items.size()])
	_drop(w)


## Eight Fighter squadrons of ours beside the build list: more ships than the schedule asks in the first minutes.
func _fill_fleet(w: World) -> void:
	for i in 8:
		w.teams[w.human_team].production.spawn_now(Ships.DEFAULT_HULL, 3)


## Step at most `n` ticks, the treasury empty, until the Fighter repeat is off; returns whether it went off.
func _wait_off(w: World, n: int) -> bool:
	for i in n:
		_steps(w, 1, 0.0)
		if _repeat(w) == 0:
			return true
	return false


## t1a, t1b: the person turns the repeat on; the Deputy holds the seat (switched on by the person, or with `away` taken
## after the quiet) over a fleet at its target.
func _theirs_case(what: String, away: bool) -> void:
	var w := _new_world()
	var deputy := w.orders.deputy
	var said := _person(w, OrderKinds.SET_REPEAT, {"repeat": 1}, "id", Ships.DEFAULT_HULL)
	if away:
		for i in Absence.AWAY_TICKS + 120:
			_steps(w, 1, 0.0)
			if deputy.away:
				break
	else:
		said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
		_steps(w, 2, 0.0)
	_fill_fleet(w)
	var on := _ticks_on(w, TEN_SECONDS)
	_check(what, said == "" and deputy.away == away and w.admiral_ai[w.human_team] != null and on == TEN_SECONDS,
		"answers '%s', away %s, on on %d of %d ticks" % [said, deputy.away, on, TEN_SECONDS])
	_drop(w)


## t1c: the Deputy turns the repeat on itself; with the fleet at its target it turns it off again.
func _own_at_target_case() -> void:
	var w := _new_world()
	var said := _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var on := _wait_repeat(w, 1800)
	_fill_fleet(w)
	var off := _wait_off(w, TEN_SECONDS)
	_check("t1c the Deputy's own repeat still goes off at the target", said == "" and on and off,
		"answers '%s', on beside the Deputy %s, off with the fleet there %s" % [said, on, off])
	_drop(w)


## t1d: under the old rules a person's repeat goes off at the target.
func _old_rules_target_case() -> void:
	var w := _new_world()
	var said := _person(w, OrderKinds.SET_REPEAT, {"repeat": 1}, "id", Ships.DEFAULT_HULL)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	_steps(w, 2, 0.0)
	_fill_fleet(w)
	var off := _wait_off(w, TEN_SECONDS)
	_check("t1d under the old rules the Deputy turns it off at the target, as it did", said == "" and off,
		"answers '%s', off %s" % [said, off])
	_drop(w)


## The acts of m1 in `w`, one tick after the other; `record` gives the person's orders, a playback reads them from its
## log. Returns the trace (the held items and the repeat after every tick, every 100 ticks the fingerprint too).
func _script(w: World, record: bool) -> Array:
	var trace: Array = []
	var first := ""
	for i in range(1, 2001):
		_steps(w, 1, 0.0)
		var items := w.teams[w.human_team].production.items
		var held := ""
		for it: Dictionary in items:
			held += "1" if it["held"] else "0"
		trace.append("%s r%d%s" % [held, _repeat(w), "  " + str(OrderLog.fingerprint_pair(w)) if i % 100 == 0 else ""])
		if not record:
			continue
		if i >= 10 and i < 13:
			_person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane"})
		if i == 20:
			_person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
		if i == 600 and items.size() > 0:
			first = str(items[0]["id"])
			_person(w, OrderKinds.HOLD_ITEM, {"hold": 0}, "item", first)
		if i == 1500:
			_person(w, OrderKinds.DEPUTY, {"preset": "off"})
	return trace


## m1: record, play back, compare; and read the new behaviour off the playback.
func _playback_case(path: String) -> void:
	var w := _new_world()
	w.orders.open_log(path)
	var rec := _script(w, true)
	w.orders.close(w)
	_drop(w)
	Game.options["replay"] = path
	var p := _new_world()
	Game.options.erase("replay")
	var rep := _script(p, false)
	_drop(p)
	var d := 0
	for tick in range(1, 2001):
		if rec[tick - 1] != rep[tick - 1]:
			d = tick
			break
	# After the resume at 600 the first item is not held again, and after the Deputy is off the repeat is off.
	var held_before := str(rep[598]).begins_with("1")
	var not_again := true
	for tick in range(620, 2001):
		not_again = not_again and str(rep[tick - 1]).begins_with("0")
	var off := str(rep[1999]).contains(" r0")
	_check("m1 a recording with a resume plays back the same", d == 0 and held_before and not_again and off,
		"first difference at tick %d (%s / %s), held before the resume %s, not held again %s, repeat off at the end %s" % [d,
			rec[maxi(d, 1) - 1], rep[maxi(d, 1) - 1], held_before, not_again, off])

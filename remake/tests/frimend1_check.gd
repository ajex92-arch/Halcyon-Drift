extends Node
## WHAT THIS IS: the check of order FRIMEND1, what the pieces of one set do to each other for a team with a human Admiral:
## a first order and the repeat the Deputy turns on, orders a person queued behind the Deputy's, and the Vent key in an
## older recording.
##
## HOW IT WORKS: matches in the seat of a human Admiral, stepped by hand, with no computer pilots and no waves, both
## treasuries empty except while a case pays for one item. Every case is played twice: once recorded, then played back
## from its log, where the person's acts come from the file and everything else is done again by the case.
##   f1a  a first order, the Deputy turns the Fighter repeat on: the second squadron gathers and the Deputy leads it
##   f1b  a repeat the person turned on copies the first order
##   s1   the recordings of f4a and f4b hold the vent (the staging)
##   f2a  the Deputy away again leaves a squadron with a person's queued order alone, and takes one without
##   f2b  so does the call home of a base alarm
##   f4a  a Vent counts as input for the Deputy
##   f4b  under the old rules ("order_hold" off) it does not
##   m1 to m5  the playbacks: the same match tick for tick, with the same behaviour
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --force-hud --test=frimend1_check
## It prints "frimend1_check: <n> checks, <k> failures" and, only when k is 0, "frimend1_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=frimend1_check (it calls setup()); run_checks has one row for it.

## The scene a match is built from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## Ten seconds of the match, in ticks.
const TEN_SECONDS := 600
## How far from our mothership the squadrons of f2 stand.
const FAR := 9500.0
## How far from our mothership the enemy destroyers of the alarm are held.
const FOE_DIST := 3000.0
## A Move whose target is this near the defend point is a Move there.
const NEAR := 2000.0

## The match main.gd built, left standing and not stepped.
var world: World
## How many checks were made.
var _checks := 0
## How many of them failed.
var _fails := 0
## True while a playback runs: the person's acts then come from its log, not from the case.
var _playing := false
## The trace of the run now on, one line a tick.
var _trace: Array = []
## The enemy destroyers that hold the alarm on (empty: no alarm).
var _foes: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	w.set_physics_process(false)
	_run.call_deferred()


## All cases, each recorded and played back, then the closing line.
func _run() -> void:
	var hold: Variant = Game.variants.get("order_hold", "")
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	Game.variants["order_hold"] = "on"
	_through("m1 the Deputy's repeat plays back the same, with the new behaviour", dir.path_join("frimend1_m1.log"), _deputy_repeat_case)
	_through("m2 the person's repeat plays back the same", dir.path_join("frimend1_m2.log"), _person_repeat_case)
	_through("m3 the queued order plays back the same, with the new behaviour", dir.path_join("frimend1_m3.log"), _queued_case)
	_through("m4 a vent plays back the same", dir.path_join("frimend1_m4.log"), _vent_case.bind(true))
	Game.variants["order_hold"] = "off"
	_through("m5 under the old rules a vent plays back the same, with the new behaviour", dir.path_join("frimend1_m5.log"), _vent_case.bind(false))
	Game.variants["order_hold"] = hold
	_check("s1 the recordings hold the vent", _has_vent(dir.path_join("frimend1_m4.log")) and _has_vent(dir.path_join("frimend1_m5.log")))
	Game.world = world
	print("frimend1_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("frimend1_check: 0 failures")
	get_tree().quit()


## Count one check and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("frimend1_check: %s %s %s" % ["PASS" if ok else "FAIL", what, detail])


## Play `case` (it takes the match and returns [[name, ok, detail], ...]) with a recording at `path` and check what it
## returns; then play that log back and check, as `label`, that the trace and the behaviour are the same.
func _through(label: String, path: String, case: Callable) -> void:
	_playing = false
	_trace = []
	var w := _new_world()
	w.orders.open_log(path)
	var got: Array = case.call(w)
	w.orders.close(w)
	_drop(w)
	for v: Array in got:
		_check(str(v[0]), bool(v[1]), str(v[2]))
	var rec := _trace
	_trace = []
	_playing = true
	Game.options["replay"] = path
	w = _new_world()
	Game.options.erase("replay")
	var again: Array = case.call(w)
	_drop(w)
	_playing = false
	var d := 0
	for i in maxi(rec.size(), _trace.size()):
		if i >= rec.size() or i >= _trace.size() or rec[i] != _trace[i]:
			d = i + 1
			break
	var wrong := ""
	for v: Array in again:
		if not bool(v[1]):
			wrong += " [%s: %s]" % [v[0], v[2]]
	var there := "" if d == 0 or d > rec.size() or d > _trace.size() else " (%s / %s)" % [rec[d - 1], _trace[d - 1]]
	_check(label, d == 0 and wrong == "" and not rec.is_empty(), "first difference at line %d of %d and %d%s%s" % [d, rec.size(), _trace.size(), there, wrong])


## Does the log at `path` hold a flight-control line with the vent?
func _has_vent(path: String) -> bool:
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("c ") and line.strip_edges().ends_with(" v"):
			return true
	return false


## A new match in the seat of a human Admiral with no computer pilots and no waves, stepped by the check.
func _new_world() -> World:
	Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("admiral")
	Game.options.erase("no-pilots")
	w.minion_director.next_wave = INF
	_foes = []
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## One tick of `w` with `money` in our treasury and none in the enemy's, the enemy destroyers held; a line of the trace.
func _step(w: World, money: float = 0.0) -> void:
	for t in 2:
		w.teams[t].treasury = money if t == w.human_team else 0.0
	_hold_foes(w)
	Game.world = w
	w._physics_process(1.0 / 60.0)
	var dep := w.orders.deputy
	var squads := ""
	var ids: Array = w.squads.keys()
	ids.sort()
	for id: int in ids:
		var sq: Squad = w.squads[id]
		if sq.team == w.human_team:
			squads += " %d:%s/%d/%d" % [id, str(sq.order.get("kind", "-")), int(sq.order.get("person", 0)), sq.order_list.size()]
	var print_of := "  " + str(OrderLog.fingerprint_pair(w)) if w.tick_count % 100 == 0 else ""
	_trace.append("%d %s %d%s%s" % [w.tick_count, dep.away, dep.absence.last_input, squads, print_of])


## `n` ticks of `w` with empty treasuries.
func _steps(w: World, n: int) -> void:
	for i in n:
		_step(w)


## An act of the person in the Admiral's seat, from the screen's door; returns the queue's answer. A playback does
## nothing here: the act is in its log.
func _person(w: World, kind: String, settings: Dictionary, target_kind: String = "none", target: Variant = null, subjects: Array = [], mode: String = "replace") -> String:
	if _playing:
		return ""
	var o := Order.make(kind, w.human_team, Rules.ADMIRAL_SEAT, true, settings, subjects, target_kind, target)
	o["mode"] = mode
	return w.orders.submit(o)


## Step until the Deputy is away, the squadrons of `puts` ([squadron, place]) set back every five seconds so they never
## arrive anywhere; returns whether it went.
func _wait_away(w: World, puts: Array) -> bool:
	var dep := w.orders.deputy
	for i in Absence.AWAY_TICKS + 120:
		if i % 300 == 0:
			_put_home(w, puts)
		_step(w)
		if dep.away:
			return true
	return false


## The Fighter items in our build list.
func _fighters(w: World) -> Array:
	return w.teams[w.human_team].production.items.filter(func(it: Dictionary) -> bool: return it["kind"] == Production.SHIP and str(it["what"]) == Ships.DEFAULT_HULL)


## Pay for item `id`, finish it on the next tick and return the squadron it launches (null when it does not).
func _launch_item(w: World, id: String) -> Squad:
	var prod := w.teams[w.human_team].production
	for i in 120:
		var waiting := prod.find(id)
		if waiting.is_empty() or bool(waiting["started"]):
			break
		_step(w, float(waiting["price"]))
	var item := prod.find(id)
	if item.is_empty() or not bool(item["started"]):
		return null
	var sid := int(item["squad"])
	item["done"] = int(item["ticks"]) - 1
	for i in 300:
		_step(w)
		if prod.find(id).is_empty():
			return w.squads.get(sid) as Squad
	return null


## The settings of a first order Move to `p`.
func _first_move(p: Vector2) -> Dictionary:
	var at := Order.point(p)
	return {"order": OrderKinds.MOVE, "at": "point", "x": at.x, "y": at.y}


## f1a: a first order Move on one squadron, repeat off; the Deputy turns the repeat on; two squadrons launch.
func _deputy_repeat_case(w: World) -> Array:
	var ms := w.mothership(w.human_team).global_position
	_steps(w, 5)
	var said := _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane", "repeat": 0})
	_steps(w, 2)
	var items := _fighters(w)
	var id := str(items[0]["id"]) if not items.is_empty() else ""
	said += _person(w, OrderKinds.FIRST_ORDER, _first_move(ms + Vector2(FAR, -3000.0)), "item", id)
	said += _person(w, OrderKinds.DEPUTY, {"preset": "balanced"})
	var on := false
	for i in 9000:
		_step(w)
		if int(w.teams[w.human_team].production.repeat.get(Ships.DEFAULT_HULL, 0)) == 1:
			on = true
			break
	var one := _launch_item(w, id)
	var first_person := -1 if one == null else int(one.order.get("person", 0))
	var next := _fighters(w)
	var copied := not next.is_empty() and (next[0] as Dictionary).has("first")
	var two: Squad = null
	if next.size() == 1:
		two = _launch_item(w, str(next[0]["id"]))
	var second_person := -1 if two == null else int(two.order.get("person", 0))
	var away := _wait_away(w, [])
	var led := false
	var first_left := false
	if away and two != null and one != null:
		var free: Array[Squad] = (w.admiral_ai[w.human_team] as AdmiralAI).fleet.free_squads()
		led = free.has(two)
		first_left = not free.has(one)
	return [["f1a the Deputy's repeat does not copy the first order: the second squadron gathers and is led",
		said == "" and on and first_person == 1 and next.size() == 1 and not copied and second_person == 0 and led and first_left,
		"answers '%s', repeat on %s, the first squadron's mark %d, queued again %d with the order %s, the second's mark %d, away %s, led %s, the first left %s" % [said, on, first_person, next.size(), copied, second_person, away, led, first_left]]]


## f1b: the person's own repeat, set on the row of the build list, copies the first order.
func _person_repeat_case(w: World) -> Array:
	var ms := w.mothership(w.human_team).global_position
	_steps(w, 5)
	var said := _person(w, OrderKinds.PRODUCE, {"hull": Ships.DEFAULT_HULL, "count": 3, "rally": "lane", "repeat": 0})
	_steps(w, 2)
	var items := _fighters(w)
	var id := str(items[0]["id"]) if not items.is_empty() else ""
	said += _person(w, OrderKinds.SET_REPEAT, {"repeat": 1}, "id", Ships.DEFAULT_HULL)
	said += _person(w, OrderKinds.FIRST_ORDER, _first_move(ms + Vector2(FAR, -3000.0)), "item", id)
	_steps(w, 2)
	var one := _launch_item(w, id)
	var first_person := -1 if one == null else int(one.order.get("person", 0))
	var next := _fighters(w)
	var copied := not next.is_empty() and (next[0] as Dictionary).has("first")
	var two: Squad = null
	if next.size() == 1:
		two = _launch_item(w, str(next[0]["id"]))
	var kind := "" if two == null else str(two.order.get("kind", ""))
	var second_person := -1 if two == null else int(two.order.get("person", 0))
	return [["f1b a repeat the person turned on copies the first order",
		said == "" and first_person == 1 and next.size() == 1 and copied and kind == OrderKinds.MOVE and second_person == 1,
		"answers '%s', the first squadron's mark %d, queued again %d with the order %s, the second's order '%s' mark %d" % [said, first_person, next.size(), copied, kind, second_person]]]


## A squadron of three fighters of ours standing at `at`.
func _spawn(w: World, at: Vector2) -> Squad:
	var it: Dictionary = w.teams[w.human_team].production.spawn_now(Ships.DEFAULT_HULL, 3)
	var sq: Squad = w.squads.get(int(it["squad"])) as Squad
	_put_home(w, [[sq, at]])
	return sq


## Put each squadron of `puts` ([squadron, place]) at its place, standing still.
func _put_home(w: World, puts: Array) -> void:
	for p: Array in puts:
		var ships := SquadronThink.live_ships(w, p[0])
		for i in ships.size():
			ships[i].global_position = (p[1] as Vector2) + Vector2(0.0, float(i) * 150.0)
			ships[i].velocity = Vector2.ZERO


## Is an order a person gave running or waiting on `sq`?
func _queued(sq: Squad) -> bool:
	if int(sq.order.get("person", 0)) == 1:
		return true
	return sq.order_list.any(func(e: Dictionary) -> bool: return int(e.get("person", 0)) == 1)


## A new enemy destroyer.
func _destroyer(w: World) -> Ship:
	var prod: Production = w.teams[Rules.enemy_of(w.human_team)].production
	var it := prod.spawn_now("destroyer", 1)
	var sq: Squad = w.squads.get(int(it["squad"])) as Squad
	return SquadronThink.live_ships(w, sq)[0]


## Hold every enemy destroyer at its place, whole and in our sight.
func _hold_foes(w: World) -> void:
	if _foes.is_empty():
		return
	var ms := w.mothership(w.human_team).global_position
	for i in _foes.size():
		var s := _foes[i] as Ship
		if not is_instance_valid(s) or not s.alive:
			s = _destroyer(w)
			_foes[i] = s
		s.controller = null
		s.global_position = ms + Vector2(FOE_DIST, 500.0 * float(i))
		s.velocity = Vector2.ZERO
		s.hull = s.hull_max
		s.visible_mask |= 1 << w.human_team


## f2a, f2b: the Deputy moves two squadrons, the person queues a Move behind one of them and leaves again; then an
## alarm at our base.
func _queued_case(w: World) -> Array:
	var team := w.human_team
	var ms := w.mothership(team).global_position
	var dep := w.orders.deputy
	var home_a := ms + Vector2(FAR, -1500.0)
	var home_b := ms + Vector2(FAR, 1500.0)
	var far := Order.point(ms + Vector2(FAR + 12000.0, 0.0))
	_steps(w, 5)
	var away := _wait_away(w, [])
	var a := _spawn(w, home_a)
	var b := _spawn(w, home_b)
	var puts := [[a, home_a], [b, home_b]]
	_steps(w, 2)
	var said := w.orders.apply_now(Order.make(OrderKinds.MOVE, team, OrderKinds.DEPUTY_SEAT, false, {}, [a.id, b.id], "point", far))
	said += _person(w, OrderKinds.MOVE, {}, "point", Order.point(ms + Vector2(FAR, 5000.0)), [a.id], "append")
	_steps(w, 2)
	var staged := away and not dep.away and str(a.order.get("kind", "")) == OrderKinds.MOVE and int(a.order.get("person", 0)) == 0 and a.order_list.size() == 1 and _queued(a)
	var again := _wait_away(w, puts)
	var a_free := true
	var b_free := false
	if again:
		var free: Array[Squad] = (w.admiral_ai[team] as AdmiralAI).fleet.free_squads()
		a_free = free.has(a)
		b_free = free.has(b)
	for i in TEN_SECONDS:
		if i % 300 == 0:
			_put_home(w, puts)
		_step(w)
	var kept := _queued(a)
	var out: Array = [["f2a the Deputy away again leaves a squadron with a person's queued order alone",
		said == "" and staged and again and not a_free and b_free and kept,
		"answers '%s', staged %s, away again %s, free: with the queued order %s, without %s; still queued after 10 s %s" % [said, staged, again, a_free, b_free, kept]]]
	_put_home(w, puts)
	var mark := str(a.order)
	_foes = [_destroyer(w), _destroyer(w)]
	var ts := w.teams[team] as TeamState
	for i in 1200:
		if ts.defending(w.time):
			break
		_step(w)
	var alarm := ts.defending(w.time)
	_steps(w, TEN_SECONDS)
	var stays := str(a.order) == mark and _queued(a)
	var called := str(b.order.get("kind", "")) == OrderKinds.MOVE and Vector2(b.order.get("target", Vector2i.ZERO)).distance_to(ts.defend_point) < NEAR
	out.append(["f2b the call home of a base alarm leaves it too", staged and again and alarm and stays and called,
		"staged %s, alarm %s, its order unchanged and the queued one there %s, the one without is called home %s" % [staged, alarm, stays, called]])
	return out


## Launch the person's own ship, buying the free hull first; returns the answers ("" when both were taken).
func _launch(w: World) -> String:
	var said := ""
	if w.human.hull_id == "":
		said += HumanCmd.run(w, "buy_hull", [Ships.FREE_HULL])
	return said + HumanCmd.run(w, "launch")


## f4a, f4b: the Admiral flies, does nothing for ten seconds, then presses Vent; `counts` says whether the Deputy's
## clock must start anew there.
func _vent_case(w: World, counts: bool) -> Array:
	_steps(w, 5)
	var said := ""
	if not _playing:
		said = _launch(w)
	_steps(w, TEN_SECONDS)
	var dep := w.orders.deputy
	var flying := w.human.ship != null
	var at := w.tick_count
	# (The Vent button of the readout does this; a key press made with Input is not seen by a hand-stepped tick.)
	if not _playing:
		w.speed.tap("vent")
	_steps(w, 31)
	var counted := dep.absence.last_input > at
	var what := "f4a a vent counts as input for the Deputy" if counts else "f4b under the old rules a vent does not count"
	return [[what, said == "" and flying and counted == counts,
		"answers '%s', flying %s, pressed after tick %d, the last input is tick %d (%s)" % [said, flying, at, dep.absence.last_input, dep.absence.last_why]]]

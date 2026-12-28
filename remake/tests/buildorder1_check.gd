extends Node
## WHAT THIS IS: the check of the first order for ships that are still being built: the order is kept on the build item, handed
## to the squadron when it launches, given from the Admiral's screens by picking a row of the build list, and shown on the row.
##
## HOW IT WORKS: team 0 is made a person's team by hand, team 1 stays a computer's; waves and computer pilots are off. It names
## the new things only as words (the order kind "FIRST_ORDER", item.get("first"), overlay.get("build_pick")), so it loads on a
## build without them. A click is a real mouse press and release pushed into the viewport. a13 runs first: its printed
## fingerprint lines must be the same on the build before the change. Each case prints "buildorder1_check: PASS <name>" or
## "buildorder1_check: FAIL <name>: <what>"; the last lines are "buildorder1_check: <n> checks, <k> failures" and, only when
## k is 0, "buildorder1_check: 0 failures".
## With --order-log=<file> it runs only p1's recording; with --replay=<file> only p1's playback, which compares its printed
## lines with the ones the recording wrote beside the log (<file>.lines).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-jungle --no-admiral-ai
##   --force-hud --seed=7 --map=standard --test=buildorder1_check
##
## WHO USES IT: main.gd loads it for --test=buildorder1_check.

## The order kind, as a word.
const FIRST := "FIRST_ORDER"
## The window size the screen cases run at.
const WINDOW := Vector2i(1280, 720)
## A screen point no panel covers.
const FREE := Vector2(640.0, 330.0)
## The real-time guard (milliseconds).
const TIMEOUT_MS := 540000

## The running match (set by setup()).
var world: World
## The HUD and the Admiral's command view (screen cases).
var hud: Hud
## The Admiral's command view of that HUD.
var view: CommandView
## How many checks were made.
var checks := 0
## How many of them failed.
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## Where the cases send squadrons.
var spot := Vector2.ZERO


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	_t0 = Time.get_ticks_msec()
	_run()


## A real-time guard.
func _process(_dt: float) -> void:
	if world != null and Time.get_ticks_msec() - _t0 > TIMEOUT_MS:
		print("buildorder1_check: FAIL timeout")
		get_tree().quit()


## Pick the mode of this run, run it, print the total and quit.
func _run() -> void:
	await get_tree().physics_frame
	var rec: Variant = Game.opt("order-log")
	var play: Variant = Game.opt("replay")
	spot = world.mothership(0).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.45).round()
	if rec != null:
		await _case_p1(str(rec), false)
	elif play != null:
		await _case_p1(str(play), true)
	else:
		await _case_a13()
		if not await _find_view():
			_check("s0 the command view shows", false, "no command view")
			print("buildorder1_check: %d checks, %d failures" % [checks, fails])
			get_tree().quit()
			return
		await _cases_order()
		await _cases_launch()
		await _cases_screen()
	print("buildorder1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("buildorder1_check: 0 failures")
	get_tree().quit()


# --- helpers ----------------------------------------------------------------------

## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("buildorder1_check: PASS %s" % case_name)
	else:
		fails += 1
		print("buildorder1_check: FAIL %s: %s" % [case_name, detail])


## Let `n` ticks of the World pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait until the World has taken tick `t`.
func _until(t: int) -> void:
	while world.tick_count < t:
		await get_tree().physics_frame


## Team `t`'s production.
func _prod(t: int = 0) -> Production:
	return world.teams[t].production


## Take every bought ship out and clear the records, the lists and the screens' state; both teams are the computer's.
func _reset() -> void:
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	for t in 2:
		var p := _prod(t)
		p.items.clear()
		p.repeat.clear()
		p.repeat_person.clear()
		p.fx.clear()
		p.standins.clear()
		p.capacity.reserved = 0
		p._cap_blocked = false
		world.teams[t].treasury = 0.0
		world.teams[t].admiral = "ai"
	for id: int in world.squads.keys():
		world.squads.erase(id)
	world.squad_changes += 1
	world.orders.queue.clear()
	world.teams[0].ems_lost = false
	world.mothership(0).failure_t = 0.0
	if view != null:
		view.overlay.clear_selection()
		view.overlay.disarm()
		view.overlay.next_mode = "replace"


## A fresh start with team 0 a person's team holding `funds`.
func _human(funds: float = 5000.0) -> void:
	_reset()
	world.teams[0].admiral = "human"
	world.teams[0].treasury = funds


## Team 0's person turns the Fighter repeat on, as the row's button does: only a repeat of the person's copies a first order.
func _repeat_on() -> void:
	world.orders.apply_now(Order.make(OrderKinds.SET_REPEAT, 0, Rules.ADMIRAL_SEAT, true, {"repeat": 1}, [], "id", "fighter"))


## A new ship item of team `t`, gathering at `rally` when that is given.
func _buy(count: int = 3, t: int = 0, rally: Vector2 = Vector2.INF) -> Dictionary:
	if rally == Vector2.INF:
		return _prod(t).add_ship("fighter", count)
	return _prod(t).add_ship("fighter", count, Rules.ADMIRAL_SEAT, "point", int(rally.x), int(rally.y))


## The settings of a first order.
func _settings(order: String, at: String = "none", target: Variant = null) -> Dictionary:
	var s := {"order": order, "at": at}
	match at:
		"point":
			var p := Order.point(Vector2(target))
			s["x"] = p.x
			s["y"] = p.y
		"unit":
			s["uid"] = int(target)
		"lane":
			s["lane"] = str(target)
	return s


## Give a first order to item `it` of team `t`, carried out at once. Returns the refusal text.
func _first(it: Dictionary, order: String, at: String = "none", target: Variant = null, t: int = 0) -> String:
	return world.orders.apply_now(Order.make(FIRST, t, Rules.ADMIRAL_SEAT, true, _settings(order, at, target), [], "item", str(it["id"])))


## The first order's kind on item `it` ("" for none).
func _first_kind(it: Dictionary) -> String:
	var f: Variant = it.get("first")
	return "" if f == null else str((f as Dictionary).get("kind", ""))


## Is item `it` still in team 0's list?
func _listed(it: Dictionary) -> bool:
	return not _prod().find(str(it["id"])).is_empty()


## Let item `it` start (its funds must be there) and, when `force`, be complete on the next tick.
func _start(it: Dictionary, force: bool = false) -> void:
	for i in 120:
		if bool(it["started"]):
			break
		await get_tree().physics_frame
	if force and bool(it["started"]):
		it["done"] = int(it["ticks"]) - 1


## Complete item `it` and wait until it has launched. Returns the squadron record (null when it did not launch).
func _launch(it: Dictionary) -> Squad:
	await _start(it, true)
	for i in 300:
		if not _listed(it):
			return world.squads.get(int(it["squad"])) as Squad
		await get_tree().physics_frame
	return null


## The living ships of `sq`.
func _ships(sq: Squad) -> Array[Ship]:
	return SquadronThink.live_ships(world, sq)


## The middle of the ships of `sq` (INF with none).
func _mid(sq: Squad) -> Vector2:
	if sq == null or _ships(sq).is_empty():
		return Vector2.INF
	var sum := Vector2.ZERO
	for s in _ships(sq):
		sum += s.global_position
	return sum / float(_ships(sq).size())


## Wait until the middle of `sq` is within `near` of `p`, `n` ticks at most. Returns the last distance.
func _arrive_at(sq: Squad, p: Vector2, near: float, n: int = 1800) -> float:
	var d := INF
	for i in n:
		d = _mid(sq).distance_to(p)
		if d <= near:
			break
		await get_tree().physics_frame
	return d


## A squadron of `count` ships of team `t` standing at `at`; an inert one (`still`) does not move.
func _spawn(t: int, count: int, at: Vector2, still: bool = false) -> Squad:
	var it := _prod(t).spawn_now("fighter", count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	var ships := _ships(sq)
	for i in ships.size():
		ships[i].global_position = at + Vector2(0.0, float(i) * 120.0)
		ships[i].velocity = Vector2.ZERO
		if still:
			ships[i].controller = null
	sq.rally = Vector2i(at)
	return sq


## An inert enemy ship at `at`, marked seen by team 0 for now.
func _enemy(at: Vector2) -> Ship:
	var s := _ships(_spawn(1, 1, at, true))[0]
	s.visible_mask |= 1
	return s


## A living structure of team `t` of one of `kinds`, or null.
func _structure(t: int, kinds: Array) -> Unit:
	for u: Variant in world.by_uid.values():
		if u != null and is_instance_valid(u) and u is Unit and (u as Unit).alive and (u as Unit).team == t and kinds.has((u as Unit).kind):
			return u as Unit
	return null


## The "order_refused" events team 0 has got since `cursor`.
func _refused(cursor: int) -> Array:
	return world.events_rts.read_from(0, cursor).filter(func(e: Dictionary) -> bool: return str(e["kind"]) == "order_refused")


## Where team 0's event stream stands now.
func _cursor() -> int:
	return world.events_rts.next_index(0)


## The alert team 0's list makes of the first of `events`, as "row / tooltip" ("" for none).
func _note_line(events: Array) -> String:
	if events.is_empty():
		return ""
	return _line(AlertList.new(0).on_event(events[0], world.tick_count))


## An alert as "row / tooltip".
func _line(a: Dictionary) -> String:
	return "%s / %s" % [a.get("text", ""), a.get("tip", "")]


## Is the point of item `it`'s first order the world point `p`, x and y each?
func _at(it: Dictionary, p: Vector2) -> bool:
	var t: Variant = (it.get("first", {}) as Dictionary).get("target")
	if not (t is Vector2 or t is Vector2i):
		return false
	return absf(float(t.x) - p.x) <= 10.0 and absf(float(t.y) - p.y) <= 10.0


## The target of item `it`'s first order as text ("" for none).
func _target(it: Dictionary) -> String:
	return str((it.get("first", {}) as Dictionary).get("target", ""))


## Give the squadrons `ids` one person's Attack on `prey`, added to their lists when `mode` is "append". Returns the
## refusal text.
func _attack(ids: Array, prey: Ship, mode: String = "replace") -> String:
	var o := Order.make(OrderKinds.ATTACK, 0, Rules.ADMIRAL_SEAT, true, {}, ids, "unit", prey.uid)
	o["mode"] = mode
	return world.orders.apply_now(o)


## Hide `prey` from team 0 until `sq` has given its Attack on it up (900 ticks at most).
func _until_lost(sq: Squad, prey: Ship) -> void:
	for i in 900:
		if _order_kind(sq) != OrderKinds.ATTACK or int(sq.order.get("target", 0)) != prey.uid:
			break
		prey.visible_mask &= ~1
		await get_tree().physics_frame
	await _ticks(2)


## The "squadron_idle" records team 0 has got since `cursor`.
func _idle(cursor: int) -> Array:
	return world.events_rts.read_from(0, cursor).filter(func(e: Dictionary) -> bool: return str(e["kind"]) == "squadron_idle")


## The lines of the alerts a new list of team 0 makes of `events`.
func _rows_of(events: Array) -> Array:
	var al := AlertList.new(0)
	for e: Dictionary in events:
		al.on_event(e, world.tick_count)
	return al.live(world.tick_count).map(_line)


## The alert of a given-up Attack: the row, and the tooltip that says what the squadrons do now.
const LOST_ROW := "Target lost: Fighter"
const LOST_WHY := " / It lost its target, or chased it too far. "
const LOST_STOPS := "Target lost: Fighter / It lost its target, or chased it too far. It stops here."


## m4 and m11-m16: a person's Attack given up, what its line says, and one row for one lost target.
func _cases_lost(far: Vector2) -> void:
	# m4: lost from sight with nothing else to do; it is not the person's input.
	_human()
	var hunter := _spawn(0, 3, spot)
	var prey := _enemy(far)
	var c := _cursor()
	var why := _attack([hunter.id], prey)
	var absence := Absence.new(world, 0)
	var input := absence.last_input
	await _until_lost(hunter, prey)
	absence.read_orders()
	var got := _rows_of(_idle(c))
	_check("m4 a lost target is said once", why == "" and _order_kind(hunter) == OrderKinds.STOP and got == [LOST_STOPS] and absence.last_input == input,
			"answer '%s' order '%s' lines %s input %d then %d" % [why, _order_kind(hunter), str(got), input, absence.last_input])
	# m11: too far (the squadron is put far off while its target stays in sight).
	_human()
	hunter = _spawn(0, 3, spot)
	prey = _enemy(spot + Vector2(0.0, 1500.0))
	c = _cursor()
	why = _attack([hunter.id], prey)
	await _ticks(10)
	var noted: bool = hunter.engine.has("chase_tick")
	var off := (Vector2(MapLayout.W, MapLayout.H) * 0.5 - spot).normalized() * (SquadronRules.CHASE_PAST + 4000.0)
	for s in _ships(hunter):
		s.global_position += off
	for i in 300:
		if _order_kind(hunter) != OrderKinds.ATTACK:
			break
		prey.visible_mask |= 1
		await get_tree().physics_frame
	await _ticks(2)
	got = _rows_of(_idle(c))
	_check("m11 too far says the same", why == "" and noted and got == [LOST_STOPS],"answer '%s' noted %s order '%s' lines %s" % [why, noted, _order_kind(hunter), str(got)])
	# m12: with a goal. The Attack is given the person's way (Ctrl and a right click), which leaves the goal standing.
	_human()
	hunter = _spawn(0, 3, spot)
	prey = _enemy(far)
	world.orders.apply_now(Order.make(OrderKinds.PUSH_LANE, 0, Rules.ADMIRAL_SEAT, true, {}, [hunter.id], "lane", "mid"))
	var sel: Array[int] = [hunter.id]
	view.overlay.set_selection(sel, false)
	await _look(far)
	c = _cursor()
	prey.visible_mask |= 1
	_click(_screen(prey.global_position), MOUSE_BUTTON_RIGHT, false, true)
	await _ticks(3)
	var had := _order_kind(hunter) == OrderKinds.ATTACK and not hunter.goal.is_empty()
	await _until_lost(hunter, prey)
	got = _rows_of(_idle(c))
	view.overlay.clear_selection()
	await _look(spot)
	_check("m12 with a goal it goes back to it", had and got == [LOST_ROW + LOST_WHY + "It goes back to its goal."], "attack with goal %s order '%s' lines %s" % [had, _order_kind(hunter), str(got)])
	# m23: an Escort goal whose charge is dead: there is nothing to go back to.
	_human()
	hunter = _spawn(0, 3, spot)
	var charge := _ships(_spawn(0, 1, spot + Vector2(600.0, 0.0)))[0]
	prey = _enemy(far)
	world.orders.apply_now(Order.make(OrderKinds.ESCORT, 0, Rules.ADMIRAL_SEAT, true, {}, [hunter.id], "unit", charge.uid))
	c = _cursor()
	why = _attack([hunter.id], prey, "front")
	var escorting := _goal(hunter) == OrderKinds.ESCORT
	world.combat.kill_silently(charge)
	await _until_lost(hunter, prey)
	got = _rows_of(_idle(c))
	_check("m23 an Escort with its charge gone stops here", why == "" and escorting and got == [LOST_STOPS], "answer '%s' escort goal %s lines %s" % [why, escorting, str(got)])
	# m13: with a waiting order.
	_human()
	hunter = _spawn(0, 3, spot)
	prey = _enemy(far)
	c = _cursor()
	why = _attack([hunter.id], prey)
	var move := Order.make(OrderKinds.MOVE, 0, Rules.ADMIRAL_SEAT, true, {}, [hunter.id], "point", Order.point(spot))
	move["mode"] = "append"
	world.orders.apply_now(move)
	var waiting := hunter.order_list.size()
	await _until_lost(hunter, prey)
	got = _rows_of(_idle(c))
	_check("m13 with a waiting order it goes on to it", why == "" and waiting == 1 and _order_kind(hunter) == OrderKinds.MOVE and got == [LOST_ROW + LOST_WHY + "It goes on to its next order."],
			"answer '%s' waiting %d order '%s' lines %s" % [why, waiting, _order_kind(hunter), str(got)])
	# m14: the waiting order is an Attack whose target is dead by then.
	_human()
	hunter = _spawn(0, 3, spot)
	prey = _enemy(far)
	var second := _enemy(far + Vector2(400.0, 0.0))
	c = _cursor()
	why = _attack([hunter.id], prey)
	_attack([hunter.id], second, "append")
	waiting = hunter.order_list.size()
	world.combat.kill_silently(second)
	await _until_lost(hunter, prey)
	got = _rows_of(_idle(c))
	_check("m14 a dead waiting Attack leaves it standing", why == "" and waiting == 1 and got == [LOST_STOPS],"answer '%s' waiting %d order '%s' lines %s" % [why, waiting, _order_kind(hunter), str(got)])
	# m15: two squadrons lose one target: one row, no "x2"; a dropped first order of one of them is its own row.
	_human()
	hunter = _spawn(0, 3, spot)
	var other := _spawn(0, 3, spot + Vector2(0.0, 600.0))
	prey = _enemy(far)
	c = _cursor()
	why = _attack([hunter.id, other.id], prey)
	await _until_lost(hunter, prey)
	await _until_lost(other, prey)
	var events := _idle(c)
	got = _rows_of(events)
	_check("m15 one lost target is one row", why == "" and events.size() == 2 and got == ["Target lost: 2 squadrons / They lost their target, or chased it too far. They stop here."], "answer '%s' records %d lines %s" % [why, events.size(), str(got)])
	events.append({"kind": "order_refused", "team": 0, "pos": null, "uid": 0, "data": {"note": "Order dropped: Fighter x3", "squad": hunter.id, "reason": "gone", "own_end": true}})
	var both := _rows_of([events[0], events.back()])
	_check("m16 a lost target and a dropped order of one squadron are two rows", both.size() == 2 and both.has(LOST_STOPS) and both.has("Order dropped: Fighter x3 / "), str(both))


## The goal's kind and the standing order's kind of `sq`.
func _goal(sq: Squad) -> String:
	return "" if sq == null else str(sq.goal.get("kind", ""))


## The standing order's kind of `sq`, "" for none.
func _order_kind(sq: Squad) -> String:
	return "" if sq == null else str(sq.order.get("kind", ""))


# --- a13: nothing changes for an item with no first order ------------------------

## Buy, wait, move, hold and launch with no first order; print the fingerprint every 300 ticks.
func _case_a13() -> void:
	world.teams[0].admiral = "human"
	world.teams[0].treasury = float(RtsHulls.price_of("fighter", 3))
	await _until(10)
	var a := _buy()
	var b := _buy()
	await _until(20)
	world.orders.apply_now(Order.make(OrderKinds.MOVE_ITEM, 0, Rules.ADMIRAL_SEAT, true, {"dir": 1}, [], "item", str(a["id"])))
	world.orders.apply_now(Order.make(OrderKinds.HOLD_ITEM, 0, Rules.ADMIRAL_SEAT, true, {"hold": 1}, [], "item", str(b["id"])))
	await _until(40)
	world.teams[0].treasury = 5000.0
	var prints: Array = []
	for t in [300, 600, 900]:
		await _until(t)
		prints.append("buildorder1_check: fingerprint %d %s" % [t, OrderLog.fingerprint_pair(world)])
		print(prints.back())
	world.orders.apply_now(Order.make(OrderKinds.HOLD_ITEM, 0, Rules.ADMIRAL_SEAT, true, {"hold": 0}, [], "item", str(b["id"])))
	for t in [1200, 1500, 1800, 2100, 2400]:
		await _until(t)
		prints.append("buildorder1_check: fingerprint %d %s" % [t, OrderLog.fingerprint_pair(world)])
		print(prints.back())
	var sq: Squad = world.squads.get(int(a["squad"])) as Squad
	_check("a13 no first order: launched with no order and no goal", not _listed(a) and sq != null and sq.order.is_empty() and sq.goal.is_empty(), "listed %s order %s goal %s" % [_listed(a), _order_kind(sq), _goal(sq)])
	# With --a13-out=<file> the lines are written; with --a13-base=<file> (the base run's lines) they are compared here.
	var text := "\n".join(PackedStringArray(prints))
	var out_path: Variant = Game.opt("a13-out")
	if out_path != null:
		var out := FileAccess.open(str(out_path), FileAccess.WRITE)
		out.store_string(text)
		out.close()
	var base_path: Variant = Game.opt("a13-base")
	if base_path != null:
		var base := FileAccess.get_file_as_string(str(base_path))
		_check("a13b the fingerprint lines are the base's", base == text, "base:\n%s\nhere:\n%s" % [base, text])


# --- part 1: the order and where it is kept --------------------------------------

## Cases f1-f7: the order and the build item that keeps it.
func _cases_order() -> void:
	# f1
	var price := float(RtsHulls.price_of("fighter", 3))
	_human(price)
	var a := _buy()
	await _start(a)
	var b := _buy()
	await _ticks(2)
	var funds: float = world.teams[0].treasury
	var ids := _prod().items.map(func(i: Dictionary) -> String: return str(i["id"]))
	var squads := world.squads.size()
	var ra := _first(a, OrderKinds.MOVE, "point", spot)
	var rb := _first(b, OrderKinds.MOVE, "point", spot)
	_check("f1 a waiting and a building item take a Move", a["started"] and not b["started"] and ra == "" and rb == "" and _first_kind(a) == OrderKinds.MOVE and _first_kind(b) == OrderKinds.MOVE \
			and world.teams[0].treasury == funds and ids == _prod().items.map(func(i: Dictionary) -> String: return str(i["id"])) and world.squads.size() == squads,
			"started %s/%s, answers '%s' '%s', first '%s' '%s'" % [a["started"], b["started"], ra, rb, _first_kind(a), _first_kind(b)])
	# f2
	_first(b, OrderKinds.DEFEND, "lane", "mid")
	var second := _first_kind(b)
	var stop := _first(b, OrderKinds.STOP)
	_check("f2 a second first order replaces, Stop takes it off", second == OrderKinds.DEFEND and stop == "" and not b.has("first"), "second '%s', stop '%s', has %s" % [second, stop, b.has("first")])
	# f3
	_human(0.0)
	var held := _buy()
	var other := _buy()
	_prod().hold(str(held["id"]), true)
	_first(held, OrderKinds.MOVE, "point", spot)
	world.orders.apply_now(Order.make(OrderKinds.MOVE_ITEM, 0, Rules.ADMIRAL_SEAT, true, {"dir": 1}, [], "item", str(held["id"])))
	world.teams[0].treasury = price
	await _start(other)
	var before: float = world.teams[0].treasury
	var paid := int(other["paid"])
	world.orders.apply_now(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(other["id"])))
	var refund: float = world.teams[0].treasury - before
	var kept := _listed(held) and _first_kind(held) == OrderKinds.MOVE and _prod().items.size() == 1
	_human(0.0)
	var one := _buy()
	var two := _buy()
	_first(one, OrderKinds.MOVE, "point", spot)
	var had := _first_kind(one)
	world.orders.apply_now(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(one["id"])))
	_check("f3 the order stays with its item", paid == int(price) and is_equal_approx(refund, price) and kept and had == OrderKinds.MOVE and not two.has("first"),
			"paid %d refund %.0f kept %s had '%s' other has %s" % [paid, refund, kept, had, two.has("first")])
	# f4
	_human(0.0)
	var w4 := _buy()
	var bad: Array = [{"order": OrderKinds.MOVE, "at": "point", "x": 1}, {"order": OrderKinds.STOP, "at": "none", "x": 1},
			{"order": OrderKinds.PUSH_LANE, "at": "lane", "lane": "mid", "uid": 3}, {"order": OrderKinds.MOVE, "at": "unit", "uid": 5}]
	var answers: Array = []
	for s: Dictionary in bad:
		answers.append(world.orders.apply_now(Order.make(FIRST, 0, Rules.ADMIRAL_SEAT, true, s, [], "item", str(w4["id"]))))
	_check("f4 each wrong shape is refused value", answers.all(func(x: String) -> bool: return x == OrderKinds.TEXT_VALUE) and not w4.has("first"), str(answers))
	# f5
	_human(0.0)
	var theirs := _buy(3, 1)
	var was := theirs.duplicate(true)
	var r5 := _first(theirs, OrderKinds.MOVE, "point", spot, 1)
	_check("f5 a computer team's item takes none", r5 != "" and theirs == was, "answer '%s', first '%s'" % [r5, _first_kind(theirs)])
	# f6
	_human(0.0)
	var old := _buy()
	_first(old, OrderKinds.MOVE, "point", spot)
	world.orders.apply_now(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(old["id"])))
	var again := _buy()
	_check("f6 a cancelled order does not come back with the hull", not again.has("first"), "first '%s'" % _first_kind(again))
	# f7
	var shapes: Array = [_settings(OrderKinds.MOVE, "point", spot), _settings(OrderKinds.ATTACK, "unit", 77), _settings(OrderKinds.DEFEND, "point", spot),
			_settings(OrderKinds.DEFEND, "unit", 5), _settings(OrderKinds.DEFEND, "lane", "top"), _settings(OrderKinds.ESCORT, "unit", 9),
			_settings(OrderKinds.PUSH_LANE, "lane", "bot"), _settings(OrderKinds.STOP)]
	var broken: Array = []
	for s: Dictionary in shapes:
		var o := Order.make(FIRST, 0, Rules.ADMIRAL_SEAT, true, s, [], "item", "t0i3")
		o["tick"] = 100
		o["apply_tick"] = 101
		o["id"] = 4
		var back := Order.from_line(Order.to_line(o, "ok"))
		var got: Dictionary = back.get("settings", {})
		var same := str(back.get("kind", "")) == FIRST and str(back.get("target", "")) == "t0i3" and got.size() == s.size() and OrderKinds.value_check(back) == ""
		for k: String in s:
			same = same and got.has(k) and typeof(got[k]) == typeof(s[k]) and got[k] == s[k]
		if not same:
			broken.append("%s %s" % [s, got])
	_check("f7 every shape survives the log line", broken.is_empty(), str(broken))


# --- part 2: the launch hands it over -----------------------------------------------

## The a cases: the launch hands the first order to the squadron.
func _cases_launch() -> void:
	var rally := spot + Vector2(0.0, 2500.0)
	# a1
	_human()
	var it := _buy(3, 0, rally)
	_first(it, OrderKinds.MOVE, "point", spot)
	var sq := await _launch(it)
	var kind := _order_kind(sq)
	var at: Variant = null if sq == null else sq.order.get("target")
	var person := -1 if sq == null else int(sq.order.get("person", 0))
	var d := await _arrive_at(sq, spot, 600.0)
	_check("a1 a Move is carried out after the launch", kind == OrderKinds.MOVE and at == Vector2i(spot) and person == 1 and d <= 600.0 and _mid(sq).distance_to(rally) > 600.0,
			"order '%s' at %s person %d, %.0f from the point" % [kind, str(at), person, d])
	# a2
	_human(0.0)
	it = _buy()
	var r2 := _first(it, OrderKinds.PUSH_LANE, "lane", "mid")
	var waiting: bool = not it["started"]
	world.teams[0].treasury = 5000.0
	sq = await _launch(it)
	_check("a2 Push lane on a waiting item", r2 == "" and waiting and _goal(sq) == OrderKinds.PUSH_LANE and sq.order.is_empty(), "answer '%s' waiting %s goal '%s' order '%s'" % [r2, waiting, _goal(sq), _order_kind(sq)])
	# a3 (the target dies) and its repeat half
	_human()
	_repeat_on()
	var foe := _enemy(spot)
	it = _buy(3, 0, rally)
	var r3 := _first(it, OrderKinds.ATTACK, "unit", foe.uid)
	await _start(it)
	world.combat.kill_silently(foe)
	var c := _cursor()
	sq = await _launch(it)
	var ev := _refused(c)
	var queued: Array = _prod().items.filter(func(i: Dictionary) -> bool: return i["kind"] == Production.SHIP)
	var data: Dictionary = {} if ev.size() != 1 else ev[0]["data"]
	_prod().items.clear()
	_prod().capacity.reserved = 0
	d = await _arrive_at(sq, rally, 700.0)
	_check("a3 a dead target drops the order", r3 == "" and sq != null and sq.order.is_empty() and sq.goal.is_empty() and ev.size() == 1 and str(data.get("reason", "")) == "value" and bool(data.get("own_end", false)) and d <= 700.0,
			"answer '%s' order '%s' events %d %s, %.0f from the rally" % [r3, _order_kind(sq), ev.size(), str(data), d])
	_check("a3r a dropped order is not repeated", queued.size() == 1 and r3 == "" and not (queued[0] as Dictionary).has("first"), "queued %d" % queued.size())
	var gone_note := _note_line(ev)
	var gone_placed: bool = ev.size() == 1 and ev[0].get("pos") != null
	# a4
	_human()
	var far: Vector2 = world.mothership(1).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.15)
	foe = _enemy(far)
	it = _buy(3, 0, rally)
	var r4 := _first(it, OrderKinds.ATTACK, "unit", foe.uid)
	c = _cursor()
	await _start(it)
	foe.visible_mask &= ~1
	sq = await _launch(it)
	ev = _refused(c)
	data = {} if ev.size() != 1 else ev[0]["data"]
	_check("a4 an unseen ship drops the order", r4 == "" and sq != null and sq.order.is_empty() and ev.size() == 1 and str(data.get("reason", "")) == "gone" and not foe.visible_to(0),
			"answer '%s' order '%s' events %d %s seen %s" % [r4, _order_kind(sq), ev.size(), str(data), foe.visible_to(0)])
	# m5: the alert of a dropped first order says which ships and why.
	var unseen_note := _note_line(ev)
	var unseen_placed: bool = ev.size() == 1 and ev[0].get("pos") != null
	_check("m5 a dropped order says which ships and why", gone_note == "Order dropped: Fighter x3 / The first order's target is out of sight. The ships gather as usual." and unseen_note == "Order dropped: Fighter x3 / The first order's target is out of sight. The ships gather as usual.",
			"'%s' and '%s'" % [gone_note, unseen_note])
	_check("m17 the alert of a dropped Attack has the ships' place", gone_placed and unseen_placed, "%s %s" % [gone_placed, unseen_placed])
	# m25: one ship gathers, "it", not "they".
	_human()
	foe = _enemy(far)
	it = _buy(1, 0, rally)
	var r25 := _first(it, OrderKinds.ATTACK, "unit", foe.uid)
	c = _cursor()
	await _start(it)
	world.combat.kill_silently(foe)
	sq = await _launch(it)
	var one_note := _note_line(_refused(c))
	_check("m25 a dropped order of one ship says it gathers", r25 == "" and one_note == "Order dropped: Fighter / The first order's target is out of sight. It gathers as usual.", "answer '%s' '%s'" % [r25, one_note])
	await _cases_lost(far)
	# a5
	var post := _structure(1, [Unit.K_TURRET, Unit.K_POST, Unit.K_BAY, Unit.K_WARD])
	var ems: Mothership = world.mothership(1)
	var got: Array = []
	for u: Unit in [post, ems, ems]:
		_human()
		if u == null:
			got.append("no unit")
			continue
		it = _buy()
		u.visible_mask |= 1
		var r5 := _first(it, OrderKinds.ATTACK, "unit", u.uid)
		world.teams[0].ems_lost = got.size() == 2
		c = _cursor()
		await _start(it)
		u.visible_mask &= ~1
		sq = await _launch(it)
		ev = _refused(c)
		got.append("%s|%s|%s|%s" % [r5, _order_kind(sq), "" if ev.is_empty() else str(ev[0]["data"].get("reason", "")), u.visible_to(0)])
	world.teams[0].ems_lost = false
	_check("a5 an unseen turret and the unseen mothership are attacked, a lost one is dropped", got == ["|ATTACK||false", "|ATTACK||false", "||gone|false"], str(got))
	# a6
	_human()
	var charge := _ships(_spawn(0, 1, spot, true))[0]
	it = _buy()
	_first(it, OrderKinds.ESCORT, "unit", charge.uid)
	sq = await _launch(it)
	var waited := false if sq == null else bool(sq.engine.get("escort_wait", false))
	for i in 1800:
		if sq != null and not _ships(sq).is_empty():
			var lead := _ships(sq)[0].global_position
			charge.global_position = lead + Vector2(9000.0 if lead.x < MapLayout.W * 0.5 else -9000.0, 0.0)
		await get_tree().physics_frame
	_check("a6 Escort does not give up before it has been near", waited and _goal(sq) == OrderKinds.ESCORT, "wait mark %s goal '%s'" % [waited, _goal(sq)])
	# a7
	var res: Array = []
	for order: String in [OrderKinds.ESCORT, OrderKinds.DEFEND]:
		_human()
		var u: Unit = _ships(_spawn(0, 1, spot, true))[0] if order == OrderKinds.ESCORT else _structure(0, [Unit.K_TURRET, Unit.K_POST, Unit.K_BAY, Unit.K_WARD])
		if u == null:
			res.append("no unit")
			continue
		it = _buy(3, 0, rally)
		var r7 := _first(it, order, "unit", u.uid)
		await _start(it)
		var is_ship := u is Ship
		if is_ship:
			world.combat.kill_silently(u as Ship)
		else:
			u.alive = false
		c = _cursor()
		sq = await _launch(it)
		ev = _refused(c)
		if not is_ship:
			u.alive = true
		d = await _arrive_at(sq, rally, 700.0)
		res.append("%s|%s|%s|%s" % [r7, _goal(sq), "" if ev.size() != 1 else str(ev[0]["data"].get("reason", "")), d <= 700.0])
	_check("a7 a dead Escort or Defend unit drops the goal", res == ["||gone|true", "||gone|true"], str(res))
	# a9
	_human()
	_repeat_on()
	it = _buy()
	_first(it, OrderKinds.MOVE, "point", spot)
	sq = await _launch(it)
	queued = _prod().items.filter(func(i: Dictionary) -> bool: return i["kind"] == Production.SHIP)
	var copy: Dictionary = {} if queued.size() != 1 else queued[0]
	_check("a9 Repeat queues the same first order", _order_kind(sq) == OrderKinds.MOVE and it.has("first") and copy.get("first") == it.get("first") and copy.has("first") and not is_same(copy["first"], it["first"]),
			"queued %d first '%s'" % [queued.size(), _first_kind(copy) if not copy.is_empty() else ""])
	# a10
	_human()
	it = _buy()
	_first(it, OrderKinds.MOVE, "point", spot)
	world.mothership(0).failure_t = 1000.0
	await _start(it, true)
	c = _cursor()
	await _ticks(30)
	var stayed := _listed(it) and _first_kind(it) == OrderKinds.MOVE
	world.mothership(0).failure_t = 0.0
	sq = await _launch(it)
	_check("a10 a blocked launch keeps the order", stayed and _order_kind(sq) == OrderKinds.MOVE and _refused(c).is_empty(), "stayed %s order '%s'" % [stayed, _order_kind(sq)])
	# a11
	_human()
	var joins: Dictionary = view.groups.join.duplicate()
	view.groups.join["fighter"] = 2
	it = _buy()
	_first(it, OrderKinds.MOVE, "point", spot)
	view.groups.sync()
	sq = await _launch(it)
	view.groups.sync()
	_check("a11 a group join keeps both", sq != null and view.groups.members(2).has(sq.id) and _order_kind(sq) == OrderKinds.MOVE,
			"members %s order '%s'" % [str(view.groups.members(2)), _order_kind(sq)])
	view.groups.join = joins
	# a12
	_human()
	it = _buy()
	var r12 := _first(it, OrderKinds.MOVE, "point", spot)
	world.teams[0].admiral = "ai"
	c = _cursor()
	sq = await _launch(it)
	_check("a12 after the person's seat is lost, silently nothing", r12 == "" and sq != null and sq.order.is_empty() and sq.goal.is_empty() and _refused(c).is_empty() and not it.has("first"),
			"answer '%s' order '%s' events %d" % [r12, _order_kind(sq), _refused(c).size()])
	# a8 (last: it installs a deputy)
	_human()
	world.human_team = 0
	var saved: Dictionary = world.orders.handlers.duplicate()
	Deputy.install(world)
	var dep: Deputy = world.orders.deputy
	it = _buy()
	_first(it, OrderKinds.MOVE, "point", spot)
	await _ticks(3)  # the deputy reads that order as the person's input first
	if dep != null:
		dep.away = true
		dep.absence.last_input = world.tick_count - Absence.away_ticks()
	sq = await _launch(it)
	var still_away: bool = dep != null and dep.away
	var fleet := AdmiralFleet.new(world, 0, AdmiralLanes.new(world, 0), null, AdmiralProfile.make("standard", 0))
	var free: Array = fleet.free_squads().map(func(r: Squad) -> int: return r.id)
	var plain := _spawn(0, 3, spot)
	var free2: Array = fleet.free_squads().map(func(r: Squad) -> int: return r.id)
	_check("a8 the deputy leaves a launched Move alone", still_away and sq != null and _order_kind(sq) == OrderKinds.MOVE and not free.has(sq.id) and free2.has(plain.id),
			"deputy %s away %s order '%s' free %s then %s" % [dep != null, still_away, _order_kind(sq), str(free), str(free2)])
	if dep != null:
		dep.away = false
	world.orders.deputy = null
	world.orders.handlers = saved


# --- the mouse and the keys -------------------------------------------------------------

## One motion of the pointer to the viewport point `p`, through Godot's input so that the viewport's pointer moves too.
func _motion(p: Vector2, held: bool = false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	if held:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## One button down or up at viewport point `p`.
func _button(p: Vector2, down: bool, index: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, ctrl: bool = false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## A click (press and release) at viewport point `p`; no frame passes.
func _click(p: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, ctrl: bool = false) -> void:
	_motion(p)
	_button(p, true, index, shift, ctrl)
	_button(p, false, index, shift, ctrl)


## A key pressed and let go.
func _key(code: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	return ev


## The viewport point of world point `p`, and the world point under viewport point `s`.
func _screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p


## The world point under viewport point `s`.
func _under(s: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * s


## Put the camera on world point `p` and let it settle. The pointer is put in the middle first: at the window's corner it
## would scroll the camera.
func _look(p: Vector2) -> void:
	_motion(FREE)
	Groups.centre_on(world, p)
	var last := Vector2.INF
	for i in 240:
		await get_tree().process_frame
		if world.camera.global_position.distance_to(last) < 0.5:
			break
		last = world.camera.global_position
	await _frames(2)


## The build list's row of item `id` (null when none shows it).
func _row(id: String) -> ProductionRow:
	view.prod.refresh()
	for i in view.prod._entries.size():
		if (view.prod._entries[i]["ids"] as Array).has(id):
			return view.prod._rows[i]
	return null


## The viewport point at `x` pixels along the row of item `id`, halfway down.
func _row_at(id: String, x: float = 70.0) -> Vector2:
	var r := _row(id)
	return Vector2(-100.0, -100.0) if r == null else r.get_global_transform_with_canvas() * Vector2(x, r.size.y * 0.5)


## Close the research board a locked hull cell opens (Esc), so that it does not lie over the next case.
func _close_board() -> void:
	await _frames(3)
	if not view.card.is_visible_in_tree():
		get_viewport().push_input(_key(KEY_ESCAPE))
		await _frames(3)


## Click the card's tab of page `page`.
func _click_tab(page: String) -> void:
	await _frames(2)
	var tab: Button = view.card._tabs[page]
	_click(tab.get_global_transform_with_canvas() * (tab.size * 0.5))
	await _frames(2)


## Click the row of `it` (the list is drawn first).
func _click_row(it: Dictionary) -> void:
	await _frames(2)
	_click(_row_at(str(it["id"])))


## The id the overlay has picked in the build list ("" for none).
func _pick_id() -> String:
	var v: Variant = view.overlay.get("build_pick")
	return "" if v == null else str(v)


## The state line of the row of `it`.
func _state(it: Dictionary) -> String:
	var r := _row(str(it["id"]))
	return "" if r == null else str(r._state.text)


## How many orders of `kind` team 0 has sent ("" for every kind).
func _sent(kind: String = "") -> int:
	var n := 0
	var t: Dictionary = world.orders.counters().get("t0", {})
	for k: String in t:
		if kind == "" or k == kind:
			n += int(t[k].get("submitted", 0))
	return n


## Run an Orders cell of the card.
func _cell(id: String) -> void:
	CardActions.run(view.card, "orders", id)


## A fresh screen case: the lists cleared, the camera on the spot, a row for `count` fighters that waits for funds.
func _fresh() -> Dictionary:
	_human(0.0)
	await _look(spot)
	var it := _buy()
	view.refresh()
	await _frames(2)
	return it


## A deployed squadron of ours a little off the spot.
func _deployed() -> Squad:
	return _spawn(0, 3, spot + Vector2(0.0, 900.0))


# --- parts 3 and 4: the screens ------------------------------------------------------

## Wait for the HUD and its command view, at the window size the screen cases use. False when there is none.
func _find_view() -> bool:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.is_showing():
			break
		await get_tree().process_frame
	if hud == null or hud.command_view == null:
		return false
	view = hud.command_view
	get_tree().root.size = WINDOW
	return true


## The s and t cases: the clicks, the keys and what the build list shows.
func _cases_screen() -> void:
	world.teams[0].admiral_docked = true
	await _frames(6)
	var ov := view.overlay
	# s10 and s1, t1
	var it: Dictionary = await _fresh()
	var sq := _deployed()
	ov.set_selection([sq.id], false)
	await _frames(2)
	var p := _row_at(str(it["id"]))
	_motion(p)
	_button(p, true)
	var at_press := _pick_id()
	_button(p, false)
	var at_release := _pick_id()
	_check("s10 the release picks, not the press", at_press == "" and at_release == str(it["id"]), "press '%s' release '%s'" % [at_press, at_release])
	var page := view.card.page
	var f := _sent(FIRST)
	var m := _sent(OrderKinds.MOVE)
	await _frames(2)
	var clicked := _under(FREE)
	_click(_screen(clicked), MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	_check("s1 a picked row takes the right-click Move", ov.sel_squads.is_empty() and page == "orders" and _sent(FIRST) == f + 1 and _sent(OrderKinds.MOVE) == m and _first_kind(it) == OrderKinds.MOVE and _at(it, clicked),
			"sel %s page %s sent %d/%d first '%s' said '%s'" % [str(ov.sel_squads), page, _sent(FIRST) - f, _sent(OrderKinds.MOVE) - m, _first_kind(it), ov.result_text])
	var shown := _state(it)
	_cell("stop")
	await _ticks(2)
	_check("t1 the row says first: Move, and not after Stop", shown.begins_with("first: Move") and not _state(it).begins_with("first:"), "'%s' then '%s'" % [shown, _state(it)])
	# s2
	it = await _fresh()
	await _click_row(it)
	var got: Array = []
	var foe := _enemy(_under(FREE))
	await _ticks(3)
	foe.visible_mask |= 1
	_click(_screen(foe.global_position), MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	got.append(_first_kind(it))
	var hits: Array = [_target(it) == str(foe.uid)]
	world.combat.kill_silently(foe)
	_cell("defend")
	_click(FREE)
	await _ticks(2)
	got.append(_first_kind(it))
	hits.append(_at(it, _under(FREE)))
	var ship := _ships(_spawn(0, 1, _under(FREE), true))[0]
	await _ticks(3)
	_cell("escort")
	_click(_screen(ship.global_position))
	await _ticks(2)
	got.append(_first_kind(it))
	hits.append(_target(it) == str(ship.uid))
	world.combat.kill_silently(ship)
	var lane_point: Vector2 = GoalPoints.lane_anchor(world, 0, "mid")
	await _look(lane_point)
	_cell("push_lane")
	_click(_screen(lane_point))
	await _ticks(2)
	got.append(_first_kind(it))
	hits.append(_target(it) == "mid")
	await _look(spot)
	_first(it, OrderKinds.STOP)
	# Goal is the one of these cells that has a key in this layout.
	var key := str(CardState.snapshot(view.card, "orders", "goal")["key"])
	view.key(_key(OS.find_keycode_from_string(key)))
	var armed := ov.tool
	_click(FREE)
	await _ticks(2)
	got.append(_first_kind(it))
	# A Goal click on open ground is Push lane inside a lane, else Defend.
	var goal_word := "PUSH_LANE" if GoalPoints.lane_at(world, _under(FREE)) != "" else "DEFEND"
	hits.append(_target(it) == GoalPoints.lane_at(world, _under(FREE)) if goal_word == "PUSH_LANE" else _at(it, _under(FREE)))
	_check("s2 Attack, Defend, Escort, Push lane, and Goal by its card key", got == ["ATTACK", "DEFEND", "ESCORT", "PUSH_LANE", goal_word] and armed == "verb_goal" and hits == [true, true, true, true, true],
			"%s %s armed '%s' key '%s' said '%s'" % [str(got), str(hits), armed, key, ov.result_text])
	# s3
	it = await _fresh()
	sq = _deployed()
	await _click_row(it)
	var all := _sent()
	var said: Array = []
	for id: String in ["hold", "retreat", "merge", "then"]:
		ov.say("")
		_cell(id)
		said.append(ov.result_text)
	await _look(world.mothership(0).global_position)
	ov.say("")
	_click(_screen(world.mothership(0).global_position), MOUSE_BUTTON_RIGHT)
	said.append(ov.result_text)
	await _ticks(2)
	var arms: Array = []
	for id: String in ["full_retreat", "full_assault", "rally_all"]:
		_cell(id)
		arms.append(RtsSquadOrders.mass_armed(ov))
		RtsSquadOrders.mass_disarm(ov)
	var draft := Rules.display_label("Not before it is built")
	_check("s3 the other orders wait for the ships", _pick_id() == str(it["id"]) and said.all(func(x: String) -> bool: return x == draft) and _sent() == all and arms == ["retreat", "assault", "rally"],
			"said %s sent %d armed %s" % [str(said), _sent() - all, str(arms)])
	# s4
	it = await _fresh()
	_first(it, OrderKinds.MOVE, "point", spot)
	sq = _deployed()
	ov.clear_selection()
	view.refresh()
	await _frames(2)
	p = _row_at(str(it["id"]))
	var made := _sent(OrderKinds.PRODUCE)
	_click(p)
	view.key(_key(KEY_G))
	await _ticks(2)
	_check("s4 G right after the click is Stop", not it.has("first") and _sent(OrderKinds.PRODUCE) == made and _pick_id() == str(it["id"]),
			"first '%s' produce %d said '%s'" % [_first_kind(it), _sent(OrderKinds.PRODUCE) - made, ov.result_text])
	# s5
	it = await _fresh()
	await _click_row(it)
	get_tree().paused = true
	await _frames(2)
	_cell("move")
	_click(FREE)
	var during := _state(it)
	_cell("stop")
	var after := _state(it)
	get_tree().paused = false
	await _ticks(3)
	_check("s5 Move then Stop in one pause", during.begins_with("first: Move") and not after.begins_with("first:") and not it.has("first"), "'%s' then '%s', first '%s'" % [during, after, _first_kind(it)])
	# s6
	it = await _fresh()
	await _click_row(it)
	f = _sent(FIRST)
	await _frames(2)
	_click(FREE, MOUSE_BUTTON_RIGHT, true)
	var said_shift := ov.result_text
	await _ticks(2)
	var one := _at(it, _under(FREE))
	_click(FREE + Vector2(90.0, 40.0), MOUSE_BUTTON_RIGHT, false, true)
	var said_ctrl := ov.result_text
	await _ticks(2)
	var two := _at(it, _under(FREE + Vector2(90.0, 40.0)))
	_check("s6 Shift and Ctrl give the plain order", _sent(FIRST) == f + 2 and one and two and ov.next_mode == "replace" and not said_shift.contains("(") and said_ctrl.contains("(replaces the one before)"),
			"sent %d targets %s %s mode %s said '%s' then '%s'" % [_sent(FIRST) - f, one, two, ov.next_mode, said_shift, said_ctrl])
	# s7
	it = await _fresh()
	var map := _find_minimap(hud)
	var q := Vector2.ZERO if map == null else map.get_global_transform_with_canvas() * (map.size * Vector2(0.3, 0.7))
	# A plain Move at the same minimap pixel says which world point it stands for.
	sq = _deployed()
	ov.set_selection([sq.id], false)
	await _frames(2)
	_click(q, MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	var plain_at: Variant = sq.order.get("target", Vector2i.ZERO)
	await _click_row(it)
	f = _sent(FIRST)
	_click(q, MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	_check("s7 the minimap's right-click", map != null and _sent(FIRST) == f + 1 and _first_kind(it) == OrderKinds.MOVE and _at(it, Vector2(plain_at)), "minimap %s sent %d first '%s' %s plain %s" % [map != null, _sent(FIRST) - f, _first_kind(it), _target(it), str(plain_at)])
	# s8
	it = await _fresh()
	await _click_row(it)
	var picked := _pick_id()
	get_viewport().push_input(_key(KEY_ESCAPE))
	await _frames(2)
	var esc := _pick_id()
	await _click_row(it)
	var picked2 := _pick_id()
	world.teams[0].treasury = 5000.0
	_motion(FREE)
	await _frames(2)
	var cam := world.camera.global_position
	var born := int(it["squad"])
	await _launch(it)
	await _frames(3)
	var launched := _pick_id()
	var moved := world.camera.global_position.distance_to(cam)
	var sel_after := ov.sel_squads.duplicate()
	it = await _fresh()
	await _click_row(it)
	var picked3 := _pick_id()
	world.orders.submit(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(it["id"])))
	await _ticks(3)
	await _frames(3)
	_check("s8 Esc, a launch and a cancel end the pick", picked != "" and esc == "" and picked2 != "" and launched == "" and sel_after == [born] and picked3 != "" and _pick_id() == "" and ov.sel_squads.is_empty() and moved < 1.0,
			"'%s' '%s' '%s' '%s' '%s' '%s' sel %s camera moved %.0f" % [picked, esc, picked2, launched, picked3, _pick_id(), str(sel_after), moved])
	# s9
	it = await _fresh()
	await _click_row(it)
	_cell("move")
	armed = ov.tool
	f = _sent(FIRST)
	m = _sent()
	world.teams[0].admiral_docked = false
	await _frames(4)
	var slim := FieldMode.active(world, 0)
	map = _find_minimap(hud)
	if map != null:
		_click(map.get_global_transform_with_canvas() * (map.size * 0.5), MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	var p9 := _pick_id()
	var tool9 := ov.tool
	world.teams[0].admiral_docked = true
	await _frames(4)
	_check("s9 flying drops the pick and its tool", armed == "verb_move" and slim and p9 == "" and tool9 == "" and _sent() == m and _sent(FIRST) == f,
			"armed '%s' slim %s pick '%s' tool '%s' sent %d" % [armed, slim, p9, tool9, _sent() - m])
	# s11
	it = await _fresh()
	var it2 := _buy()
	sq = _deployed()
	ov.set_selection([sq.id], false)
	view.refresh()
	await _frames(2)
	p = _row_at(str(it["id"]), 8.0)
	var down := _row_at(str(it2["id"]), 8.0)
	_motion(p)
	_button(p, true)
	_motion(down, true)
	await _frames(1)
	_button(down, false)
	await _ticks(2)
	var order_now: Array = _prod().items.map(func(i: Dictionary) -> String: return str(i["id"]))
	var after_drag := "%s %s" % [_pick_id(), str(ov.sel_squads)]
	view.refresh()
	await _frames(2)
	var x: Button = _row(str(it2["id"]))._cancel
	_click(x.get_global_transform_with_canvas() * (x.size * 0.5))
	await _ticks(3)
	_check("s11 the grip and the x pick nothing", after_drag == " [%d]" % sq.id and order_now == [str(it2["id"]), str(it["id"])] and not _listed(it2) and _pick_id() == "" and ov.sel_squads == [sq.id],
			"after drag '%s' order %s cancelled %s then pick '%s' sel %s" % [after_drag, str(order_now), not _listed(it2), _pick_id(), str(ov.sel_squads)])
	# s12
	it = await _fresh()
	await _click_row(it)
	picked = _pick_id()
	ship = _ships(_spawn(0, 1, _under(FREE), true))[0]
	var rec: Squad = world.squads.values().filter(func(r: Squad) -> bool: return r.member_uids.has(ship.uid))[0]
	await _frames(2)
	_click(_screen(ship.global_position))
	var sel12 := ov.sel_squads.duplicate()
	f = _sent(FIRST)
	m = _sent(OrderKinds.MOVE)
	await _frames(2)
	_click(FREE + Vector2(160.0, 60.0), MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	_check("s12 a map selection ends the pick", sel12 == [rec.id] and _pick_id() == "" and _sent(OrderKinds.MOVE) == m + 1 and _sent(FIRST) == f and not it.has("first"),
			"picked '%s' sel %s pick '%s' move %d first %d" % [picked, str(sel12), _pick_id(), _sent(OrderKinds.MOVE) - m, _sent(FIRST) - f])
	# s13
	_human(0.0)
	await _look(spot)
	var res := _prod().add_research(str(Tech.TECHS.keys()[0]))
	sq = _deployed()
	ov.set_selection([sq.id], false)
	view.refresh()
	await _frames(2)
	await _click_row(res)
	m = _sent(OrderKinds.MOVE)
	f = _sent(FIRST)
	await _frames(2)
	_click(FREE, MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	var found: Array = [_row(str(res["id"])) != null]
	for other: Dictionary in [_prod().add_refit(_deployed(), 1), _prod().add_drone("")]:
		view.refresh()
		await _frames(2)
		found.append(_row(str(other["id"])) != null)
		await _click_row(other)
		await _frames(2)
		_click(FREE, MOUSE_BUTTON_RIGHT)
		await _ticks(2)
	_check("s13 a research row does not take the selection", found == [true, true, true] and ov.sel_squads == [sq.id] and _sent(OrderKinds.MOVE) == m + 3 and _sent(FIRST) == f, "found %s sel %s move %d first %d" % [str(found), str(ov.sel_squads), _sent(OrderKinds.MOVE) - m, _sent(FIRST) - f])
	# s14
	it = await _fresh()
	await _click_row(it)
	var counts := world.orders.counters()
	var queue := world.orders.queue.size()
	var c := _cursor()
	world.orders.replaying = true
	_click(FREE, MOUSE_BUTTON_RIGHT)
	var said14 := ov.result_text
	world.orders.replaying = false
	_check("s14 a playback files nothing", _pick_id() != "" and world.orders.counters() == counts and world.orders.queue.size() == queue and _cursor() == c and said14 == Rules.display_label(OrderKinds.TEXT_REPLAY),
			"pick '%s' queue %d/%d events %d/%d said '%s'" % [_pick_id(), queue, world.orders.queue.size(), c, _cursor(), said14])
	# t2
	it = await _fresh()
	var words: Array = []
	var ours := _ships(_spawn(0, 1, spot, true))[0]
	foe = _enemy(spot + Vector2(600.0, 0.0))
	for row: Array in [[OrderKinds.MOVE, "point", spot], [OrderKinds.ATTACK, "unit", foe.uid], [OrderKinds.DEFEND, "point", spot], [OrderKinds.ESCORT, "unit", ours.uid], [OrderKinds.PUSH_LANE, "lane", "mid"]]:
		foe.visible_mask |= 1
		_first(it, row[0], row[1], row[2])
		words.append(_state(it).get_slice(" · ", 0))
	var waiting_line := _state(it)
	var tip := _row(str(it["id"])).tooltip_text
	world.teams[0].treasury = 5000.0
	await _start(it)
	var building := _state(it)
	_check("t2 the five words, waiting and building", words == ["first: Move", "first: Attack", "first: Defend", "first: Escort", "first: Push lane"] and building.begins_with("first: Push lane · building") \
			and tip == waiting_line + "\nFirst order: Push lane. The ships follow it once built, instead of gathering. Stop takes it off.", "%s building '%s' tip '%s'" % [str(words), building, tip])
	# t3
	it = await _fresh()
	var plain := _state(it)
	var tip3 := "" if _row(str(it["id"])) == null else _row(str(it["id"])).tooltip_text
	_check("t3 a row with no first order reads as before", plain != "" and plain == view.prod._state_text(_prod(), it), "'%s', base '%s'" % [plain, view.prod._state_text(_prod(), it)])
	_check("t4 the tooltip of a ship row", tip3 == plain + "\nClick this row, then give an order on the map. The ships follow it once built.", "'%s'" % tip3)
	await _cases_mends()


## The m cases: the arrows, the end of a pick, the words while a row is picked and Hold's pending Then.
func _cases_mends() -> void:
	var ov := view.overlay
	# m1: the arrows show under the mouse, and pressing one neither picks nor touches the selection.
	var it: Dictionary = await _fresh()
	var it2 := _buy()
	var sq := _deployed()
	ov.set_selection([sq.id], false)
	view.refresh()
	await _frames(2)
	_motion(_row_at(str(it2["id"])))
	await _frames(2)
	var up: Button = _row(str(it2["id"]))._up
	var seen := up.visible
	if seen:
		_click(up.get_global_transform_with_canvas() * (up.size * 0.5))
	await _ticks(3)
	var order_now: Array = _prod().items.map(func(i: Dictionary) -> String: return str(i["id"]))
	var m := _sent(OrderKinds.MOVE)
	await _frames(2)
	_click(FREE, MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	_check("m1 an arrow under the mouse moves the row and keeps the selection", seen and order_now == [str(it2["id"]), str(it["id"])] and _pick_id() == "" and ov.sel_squads == [sq.id] and _sent(OrderKinds.MOVE) == m + 1,
			"arrow %s order %s pick '%s' sel %s move %d" % [seen, str(order_now), _pick_id(), str(ov.sel_squads), _sent(OrderKinds.MOVE) - m])
	# m2: the picked item is launched: the new squadron is selected, and G is Stop.
	it = await _fresh()
	await _click_row(it)
	world.teams[0].treasury = 5000.0
	_motion(FREE)
	sq = await _launch(it)
	await _frames(3)
	var sel := ov.sel_squads.duplicate()
	var page := view.card.page
	m = _sent(OrderKinds.MOVE)
	var made := _sent(OrderKinds.PRODUCE)
	_click(FREE, MOUSE_BUTTON_RIGHT)
	await _ticks(2)
	var went := _sent(OrderKinds.MOVE) == m + 1 and _order_kind(sq) == OrderKinds.MOVE
	view.key(_key(KEY_G))
	await _ticks(2)
	_check("m2 a launch under the pick selects the new squadron", sq != null and sel == [sq.id] and page == "orders" and went and _order_kind(sq) == OrderKinds.STOP and _sent(OrderKinds.PRODUCE) == made,
			"sel %s page %s went %s order '%s' produce %d" % [str(sel), page, went, _order_kind(sq), _sent(OrderKinds.PRODUCE) - made])
	# m3: the picked item is cancelled: the card stays on Orders until the player's next click or key.
	it = await _fresh()
	await _click_row(it)
	world.orders.submit(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(it["id"])))
	await _ticks(3)
	await _frames(3)
	world.teams[0].treasury = 5000.0
	page = view.card.page
	made = _sent(OrderKinds.PRODUCE)
	view.key(_key(KEY_G))
	await _ticks(2)
	var bought := _sent(OrderKinds.PRODUCE) - made
	_click(FREE)
	await _frames(3)
	_check("m3 after a cancel the card stays on Orders and G buys nothing", _pick_id() == "" and ov.sel_squads.is_empty() and page == "orders" and bought == 0 and view.card.page == "build",
			"pick '%s' page %s bought %d then page %s" % [_pick_id(), page, bought, view.card.page])
	# m6: the words while a row is picked.
	it = await _fresh()
	await _click_row(it)
	_cell("move")
	var banner := ov.tool_text()
	ov.disarm()
	var stop_tip := str(CardState.snapshot(view.card, "orders", "stop")["tip"])
	_check("m6 the banner and the Stop tip of a picked row", banner == "Click where the ships you picked should move" and stop_tip.begins_with("Stop: takes the first order off."), "'%s' '%s'" % [banner, stop_tip])
	# m8: Hold on a picked row drops a pending Then, as Retreat does.
	ov.next_mode = "append"
	_cell("hold")
	var by_cell := ov.next_mode
	ov.next_mode = "append"
	var held := RtsSquadOrders.hold(ov)
	_check("m8 Hold drops a pending Then", by_cell == "replace" and ov.next_mode == "replace" and held == RtsSquadOrders.TEXT_NOT_BUILT, "cell %s hold() %s said '%s'" % [by_cell, ov.next_mode, held])
	ov.clear_selection()
	# m9: a tab chosen by hand ends the pick, so a launch moves nothing under the fingers.
	it = await _fresh()
	await _click_row(it)
	_first(it, OrderKinds.MOVE, "point", spot)
	await _click_tab("build")
	var picked := _pick_id()
	world.teams[0].treasury = 5000.0
	sq = await _launch(it)
	await _frames(3)
	made = _sent(OrderKinds.PRODUCE)
	view.key(_key(KEY_H))
	await _ticks(2)
	_check("m9 a tab chosen by hand ends the pick", picked == "" and ov.sel_squads.is_empty() and view.card.page == "build" and _sent(OrderKinds.PRODUCE) == made + 1,
			"pick '%s' sel %s page %s bought %d" % [picked, str(ov.sel_squads), view.card.page, _sent(OrderKinds.PRODUCE) - made])
	await _close_board()
	# m10: Base tab with a pick, then Undo last twice (C in layout A): nothing is bought.
	var layout := KeyMap.preset_choice("home_layout")
	KeyMap.set_preset("home_layout", "A")
	view.card.relayout()
	it = await _fresh()
	await _click_row(it)
	await _click_tab("base")
	view.key(_key(KEY_C))
	await _ticks(3)
	await _frames(3)
	var cancelled := not _listed(it)
	world.teams[0].treasury = 5000.0
	made = _sent(OrderKinds.PRODUCE)
	view.key(_key(KEY_C))
	await _ticks(2)
	_check("m10 Undo last twice on the Base page buys nothing", cancelled and view.card.page == "base" and _sent(OrderKinds.PRODUCE) == made,
			"cancelled %s page %s bought %d said '%s'" % [cancelled, view.card.page, _sent(OrderKinds.PRODUCE) - made, ov.result_text])
	KeyMap.set_preset("home_layout", layout)
	view.card.relayout()
	await _close_board()
	# m18: a second press on an arrow's place within a second moves the same item again, though the list was drawn anew.
	it = await _fresh()
	it2 = _buy()
	var it3 := _buy()
	view.refresh()
	await _frames(2)
	_motion(_row_at(str(it3["id"])))
	await _frames(2)
	up = _row(str(it3["id"]))._up
	var at := up.get_global_transform_with_canvas() * (up.size * 0.5)
	_click(at)
	await _ticks(3)
	view.prod.refresh()
	await _frames(2)
	_click(at)
	await _ticks(3)
	order_now = _prod().items.map(func(i: Dictionary) -> String: return str(i["id"]))
	_check("m18 two presses on one arrow lift one item two places", order_now == [str(it3["id"]), str(it["id"]), str(it2["id"])], str(order_now))
	# m24: the moved item has left the list: the second press at its place moves nothing.
	it = await _fresh()
	it2 = _buy()
	it3 = _buy()
	view.refresh()
	await _frames(2)
	_motion(_row_at(str(it3["id"])))
	await _frames(2)
	up = _row(str(it3["id"]))._up
	at = up.get_global_transform_with_canvas() * (up.size * 0.5)
	_click(at)
	await _ticks(3)
	_prod().items.erase(it3)
	var it4 := _buy()  # the list is as long as before, so its rows stand where they stood
	view.prod.refresh()
	await _frames(2)
	_click(at)
	await _ticks(3)
	order_now = _prod().items.map(func(i: Dictionary) -> String: return str(i["id"]))
	_check("m24 a press on the place of an item that has left moves nothing", order_now == [str(it["id"]), str(it2["id"]), str(it4["id"])], str(order_now))
	# m19: the alert row says the short line only, with no place behind it.
	var alert := AlertList.new(0).on_event({"kind": "squadron_idle", "team": 0, "pos": Vector2i(spot), "uid": 0, "data": {"note": LOST_ROW, "tip": "t", "squad": 1, "own_end": true}}, world.tick_count)
	var feed := _find_feed(hud)
	var label: Label = feed._rows[0]._text
	var font := label.get_theme_font("font")
	var px := label.get_theme_font_size("font_size")
	var wide := func(t: String) -> bool: return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > label.size.x
	var cut: Array = []
	for hull: String in Ships.HULLS:
		for row: String in ["Target lost: %s" % Ships.HULLS[hull]["label"], "Order dropped: %s x3" % Ships.HULLS[hull]["label"]]:
			if wide.call(row):
				cut.append(row)
	print("buildorder1_check: NOTE row width %d, lines too wide for it: %s" % [int(label.size.x), str(cut)])
	_check("m19 the alert row has no place behind it, and fits", feed.alert_text(alert) == LOST_ROW and not wide.call(LOST_ROW) and not wide.call("Order dropped: Fighter x3"),
			"'%s' width %d" % [feed.alert_text(alert), int(label.size.x)])
	# m20: the four banners of a picked row stand whole under the card.
	it = await _fresh()
	await _click_row(it)
	var banners: Array = []
	var whole: Array = []
	for verb: String in ["move", "defend", "escort", "push_lane"]:
		ov.disarm()
		_cell(verb)
		await _frames(2)
		banners.append(ov.tool_text())
		whole.append(view.card._result.get_line_count() <= view.card._result.get_visible_line_count())
	ov.disarm()
	_check("m20 the banners of a picked row are whole", banners[1] == "Click what the ships you picked should defend" and whole == [true, true, true, true], "%s whole %s" % [str(banners), str(whole)])
	# m21: a locked cell of a picked row says its name and the reason, nothing else.
	var tips: Array = []
	for id: String in ["hold", "retreat", "merge", "then"]:
		tips.append(str(CardState.snapshot(view.card, "orders", id)["tip"]))
	_check("m21 a locked cell of a picked row says why, only", tips == ["Hold: Not before it is built.", "Retreat: Not before it is built.", "Merge: Not before it is built.", "Then: Not before it is built."], str(tips))
	ov.clear_selection()
	# m26: the tooltip of the two short alerts starts with the whole line, so a cut row can be read.
	var tipped := AlertList.new(0).on_event({"kind": "squadron_idle", "team": 0, "pos": Vector2i(spot), "uid": 0, "data": {"note": "Order dropped: Heavy Bomber x3", "tip": "Rest.", "squad": 1, "own_end": true}}, world.tick_count)
	feed._fill(feed._rows[0], tipped, world.tick_count)
	var shown_tip: String = feed._rows[0].tooltip_text
	_check("m26 the tooltip starts with the whole line", shown_tip == "Order dropped: Heavy Bomber x3\nRest.", "'%s'" % shown_tip)
	# m22: a selected squadron dies and the card keeps the page it shows; a selection by hand still chooses it.
	_human(0.0)
	await _look(spot)
	var pages: Array = []
	var first_sq := _deployed()
	var second_sq := _spawn(0, 3, spot + Vector2(0.0, 1300.0))
	await _select([first_sq.id, second_sq.id])
	await _click_tab("build")
	await _destroy(second_sq)
	pages.append(view.card.page)
	var third_sq := _spawn(0, 3, spot + Vector2(0.0, 1700.0))
	await _select([third_sq.id])
	pages.append(view.card.page)
	await _click_tab("base")
	await _destroy(third_sq)
	pages.append(view.card.page)
	await _select([first_sq.id])
	await _destroy(first_sq)
	pages.append(view.card.page)
	_check("m22 a squadron that dies does not turn the card's page", pages == ["build", "orders", "base", "orders"] and ov.sel_squads.is_empty(), "pages %s sel %s" % [str(pages), str(ov.sel_squads)])
	ov.clear_selection()


## Select the squadrons `ids`, as the person would, and draw the screen.
func _select(ids: Array) -> void:
	var sel: Array[int] = []
	sel.assign(ids)
	view.overlay.set_selection(sel, false)
	view.refresh()
	await _frames(2)


## Kill every ship of `sq` and draw the screen.
func _destroy(sq: Squad) -> void:
	for s in _ships(sq):
		world.combat.kill_silently(s)
	await _ticks(3)
	view.refresh()
	await _frames(2)


## The alert feed under `n`, or null.
func _find_feed(n: Node) -> AlertFeed:
	if n is AlertFeed:
		return n as AlertFeed
	for c in n.get_children():
		var got := _find_feed(c)
		if got != null:
			return got
	return null


## The minimap under `n`, or null.
func _find_minimap(n: Node) -> Control:
	if n is Minimap:
		return n as Control
	for c in n.get_children():
		var got := _find_minimap(c)
		if got != null:
			return got
	return null


# --- p1: the playback ------------------------------------------------------------------

## The recording (`play` false) orders a ship item and gives it a first order; the playback of its log (`play` true) gives
## nothing itself. Both set the same things by hand at the same ticks and print the same lines.
func _case_p1(path: String, play: bool) -> void:
	var lines: Array = []
	await _until(5)
	world.teams[0].admiral = "human"
	world.teams[0].treasury = 5000.0
	await _until(10)
	if not play:
		world.orders.submit(Order.make(OrderKinds.PRODUCE, 0, Rules.ADMIRAL_SEAT, true, {"hull": "fighter", "count": 3}, [], "none", 0))
	await _until(20)
	if not play and not _prod().items.is_empty():
		var id := str(_prod().items[0]["id"])
		world.orders.submit(Order.make(FIRST, 0, Rules.ADMIRAL_SEAT, true, _settings(OrderKinds.MOVE, "point", spot), [], "item", id))
	await _until(40)
	var it: Dictionary = {} if _prod().items.is_empty() else _prod().items[0]
	lines.append("t40 first %s %s" % [str(it.get("first")), OrderLog.fingerprint_pair(world)])
	if not it.is_empty() and bool(it["started"]):
		it["done"] = int(it["ticks"]) - 30
	var squad := 0 if it.is_empty() else int(it["squad"])
	for t: int in [120, 400, 700]:
		await _until(t)
		var sq: Squad = world.squads.get(squad) as Squad
		lines.append("t%d order %s %s goal %s %s" % [t, _order_kind(sq), "" if sq == null else str(sq.order.get("target")), _goal(sq), OrderLog.fingerprint_pair(world)])
	for l: String in lines:
		print("buildorder1_check: p1 %s" % l)
	var text := "\n".join(PackedStringArray(lines))
	var ordered: bool = not it.is_empty() and str(lines[0]).contains("MOVE") and str(lines[2]).contains("order MOVE")
	if play:
		var was := FileAccess.get_file_as_string(path + ".lines")
		_check("p1 the playback gives the same lines", ordered and was == text, "ordered %s, recorded:\n%s" % [ordered, was])
	else:
		var out := FileAccess.open(path + ".lines", FileAccess.WRITE)
		if out != null:
			out.store_string(text)
			out.close()
		_check("p1 the recording gave and carried out a first order", ordered and out != null, "ordered %s wrote %s" % [ordered, out != null])
		# Past the last printed tick, then the log's end line: the playback runs as far as it.
		await _until(760)
		world.orders.close(world)

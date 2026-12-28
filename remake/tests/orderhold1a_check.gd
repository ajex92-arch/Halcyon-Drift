extends Node
## WHAT THIS IS: the check of "a person's order holds": a Move or an Attack a person gives ends the squadron's goal, a
## squadron with nothing left stands where it is, three smaller faults of the same orders, a person's Attack that ends,
## the deputy's late order and the switch "order_hold" that keeps the old rules for old recordings.
##
## HOW IT WORKS: a small match (no waves, no computer pilots) in which team 0 is made a person's team by hand; team 1
## stays a computer's. Orders go through the order queue with human = true. Cases that need a unit hidden think by hand
## (SquadronThink.think) so that no fog refresh runs between. The first case prints the match's fingerprint while the
## switch is off: the same lines must come out of the build before the change. Each case prints
## "orderhold1a_check: PASS <name>" or "orderhold1a_check: FAIL <name>: <what>"; the last lines are
## "orderhold1a_check: <n> checks, <k> failures" and, only when k is 0, "orderhold1a_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --map=standard --test=orderhold1a_check
##
## WHO USES IT: main.gd loads it for --test=orderhold1a_check; the lead's check list runs it.

## The place most cases start from (on the mid lane).
const P := Vector2(8000.0, 15600.0)

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0
## True once the cases have started.
var _started := false
## The inert enemies of the running case (kept seen on every awaited tick).
var _enemies: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Start the cases in the first frame.
func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


## Every group, then the result (r3 first: its printed lines must come from a fresh match).
func _run() -> void:
	await _case_r3()
	await _cases_goal()
	await _cases_stand()
	_cases_blocked()
	_cases_chase()
	await _cases_short_move()
	await _cases_deputy()
	_reset()
	_cases_replay()
	_cases_texts()
	print("orderhold1a_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("orderhold1a_check: 0 failures")
	get_tree().quit()


## Two tooltips of these orders, word for word: the goal chip's and the Cancel retreat cell's.
func _cases_texts() -> void:
	var rec := Squad.new()
	rec.goal = {"kind": OrderKinds.DEFEND}
	var chips := OrderLines.chip_items(world, rec)
	var chip := "" if chips.is_empty() else str(chips[chips.size() - 1]["tip"])
	_check("w1 the goal chip says what cancels a goal", chip == "Its goal: Defend. It runs when its orders are done. Stop, or a plain Move or Attack, cancels it; Hold pauses it.", "'%s'" % chip)
	var tip := str(CardPages.cell("orders", "cancel_retreat").get("tip", ""))
	_check("w2 Cancel retreat says what comes next", tip == "Cancel retreat: a squadron on its way home with no ship inside goes on with its next order or its goal, else it stops.", "'%s'" % tip)


# --- helpers ----------------------------------------------------------------------

## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("orderhold1a_check: PASS %s" % case_name)
	else:
		fails += 1
		print("orderhold1a_check: FAIL %s: %s" % [case_name, detail])


## Let `n` ticks pass, the enemies of the case kept in sight.
func _ticks(n: int) -> void:
	for i in n:
		_show_enemies()
		await get_tree().physics_frame
	_show_enemies()


## Mark every enemy of the case as seen by team 0.
func _show_enemies() -> void:
	for e: Variant in _enemies:
		if is_instance_valid(e):
			(e as Ship).visible_mask |= 1


## Team `t`'s production.
func _prod(t: int) -> Production:
	return world.teams[t].production


## Take every bought ship out and clear the records; both teams are the computer's again, the switch is on.
func _reset() -> void:
	_enemies.clear()
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	for t in 2:
		var p := _prod(t)
		p.items.clear()
		p.repeat.clear()
		p.fx.clear()
		p.standins.clear()
		p.capacity.reserved = 0
		p._cap_blocked = false
	for id: int in world.squads.keys():
		world.squads.erase(id)
	for t in 2:
		world.teams[t].treasury = 0.0
		world.teams[t].admiral = "ai"
	Game.variants["order_hold"] = "on"


## A fresh start with team 0 a person's team.
func _human() -> void:
	_reset()
	world.teams[0].admiral = "human"
	world.teams[0].treasury = 5000.0


## A squadron of `count` ships of team `t` standing at `at`, its rally there too.
func _spawn(t: int, count: int, at: Vector2) -> Squad:
	var it := _prod(t).spawn_now("fighter", count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	var ships := _ships(sq)
	for i in ships.size():
		ships[i].global_position = at + Vector2(0.0, float(i - 1) * 150.0)
		ships[i].velocity = Vector2.ZERO
		ships[i].rotation = 0.0
	sq.rally = Vector2i(at)
	return sq


## The living ships of `sq`.
func _ships(sq: Squad) -> Array[Ship]:
	return SquadronThink.live_ships(world, sq)


## Where the leading ship of `sq` is (INF with no ship).
func _lead(sq: Squad) -> Vector2:
	var ships := _ships(sq)
	return ships[0].global_position if not ships.is_empty() else Vector2.INF


## Move the whole squadron by hand so that its leading ship stands at `at`.
func _put(sq: Squad, at: Vector2) -> void:
	var by := at - _lead(sq)
	for s in _ships(sq):
		s.global_position += by
		s.velocity = Vector2.ZERO


## An inert enemy ship of team 1 at `at`, seen by team 0.
func _enemy(at: Vector2) -> Ship:
	var sq := _spawn(1, 1, at)
	var s := _ships(sq)[0]
	s.controller = null
	s.global_position = at
	s.visible_mask |= 1
	_enemies.append(s)
	return s


## Destroy `u` unless it died already (the squadron may have shot it while ticks passed).
func _kill(u: Variant) -> void:
	_enemies.erase(u)
	if is_instance_valid(u) and (u as Unit).alive:
		world.combat.kill_silently(u as Ship)


## One order of team 0 with human = true, carried out at once. Returns the refusal text.
func _order(kind: String, ids: Array, target_kind: String = "none", target: Variant = 0, mode: String = "replace", settings: Dictionary = {}, seat: int = Rules.ADMIRAL_SEAT) -> String:
	var o := Order.make(kind, 0, seat, true, settings, ids, target_kind, target)
	if mode != "replace":
		o["mode"] = mode
	_show_enemies()
	var why := world.orders.apply_now(o)
	if why != "":
		print("orderhold1a_check: note: %s refused: %s" % [kind, why])
	return why


## A Move of `sq` to `to`.
func _move(sq: Squad, to: Vector2, mode: String = "replace") -> void:
	_order(OrderKinds.MOVE, [sq.id], "point", Vector2i(to), mode)


## A Defend of the point `at`.
func _defend(sq: Squad, at: Vector2) -> void:
	_order(OrderKinds.DEFEND, [sq.id], "point", Vector2i(at))


## An Attack of `sq` on `foe`.
func _attack(sq: Squad, foe: Unit, mode: String = "replace") -> void:
	_order(OrderKinds.ATTACK, [sq.id], "unit", foe.uid, mode)


## The kind of the standing order of `sq` ("" for none).
func _kind(sq: Squad) -> String:
	return str(sq.order.get("kind", ""))


## The kind of the goal of `sq` ("" for none).
func _goal(sq: Squad) -> String:
	return str(sq.goal.get("kind", ""))


## Let `n` ticks pass by the count only and think by hand (no frame runs, so what is hidden stays hidden).
func _think_after(sq: Squad, n: int) -> void:
	world.tick_count += n
	SquadronThink.think(world, sq)


# --- A0: the switch ----------------------------------------------------------------

## r3: with the switch off a person's orders must play tick for tick as before: compare the printed lines of two builds.
func _case_r3() -> void:
	_human()
	Game.variants["order_hold"] = "off"
	await _ticks(2)
	var sq := _spawn(0, 3, P)
	var foe := _enemy(P + Vector2(6000.0, 0.0))
	var steps: Array = [[OrderKinds.PUSH_LANE, "lane", "mid"], [OrderKinds.MOVE, "point", Vector2i(P + Vector2(2500.0, 0.0))],
		[OrderKinds.HOLD, "point", Vector2i(P)], [OrderKinds.RETREAT, "none", 0], [OrderKinds.ATTACK, "unit", foe.uid]]
	for i in steps.size():
		# The first enemy does not live until the Attack: it gets one made now.
		if str(steps[i][0]) == OrderKinds.ATTACK:
			steps[i][2] = _enemy(P + Vector2(6000.0, 0.0)).uid
		_order(str(steps[i][0]), [sq.id], str(steps[i][1]), steps[i][2])
		await _ticks(300)
		print("orderhold1a_check: fingerprint %d %s" % [i, OrderLog.fingerprint_pair(world)])
	_check("r3 switch off: the orders ran (a PERSON compares the fingerprint lines above with the base build's)",_goal(sq) == OrderKinds.PUSH_LANE, "goal %s order %s" % [_goal(sq), _kind(sq)])


## r1 and r2: what a recording's header gives the switch, read by Game's own parser.
func _cases_replay() -> void:
	var saved_options: Dictionary = Game.options.duplicate()
	var none := _log("none", "{\"retreat\":\"systems_failure\"}")
	var on := _log("on", "{\"order_hold\":\"on\",\"retreat\":\"systems_failure\"}")
	var a := _start({"replay": none})
	var b := _start({"admiral-replay": none})
	var c := _start({"replay": _log("bare", "")})
	_check("r1 a recording without order_hold plays it off", a == "off" and b == "off" and c == "off", "replay '%s', admiral replay '%s', no variants word '%s'" % [a, b, c])
	var d := _start({"replay": on})
	_check("r2 a recording that names it on plays it on", d == "on", "got '%s'" % d)
	Game.options = saved_options


## The switch after a start with the launch options `given`.
func _start(given: Dictionary) -> String:
	Game.options = given.duplicate()
	Game.call("_parse_options")
	return str(Game.variants.get("order_hold", ""))


## Write a match log whose header names the rules `rules` ("" for no variants word) and return its path.
func _log(tag: String, rules: String) -> String:
	var path := "user://orderhold1a_%s.log" % tag
	var f := FileAccess.open(path, FileAccess.WRITE)
	var word := "" if rules == "" else " variants=%s" % rules
	f.store_line("log v2 seed=7 preset=%s role=spectator team=0 wings=off cwings=0" % word)
	f.close()
	return path


# --- A1: a Move or an Attack ends the goal ------------------------------------------

## g1 to g8, g10 and g11.
func _cases_goal() -> void:
	var Q := P + Vector2(2500.0, 0.0)
	# g1
	_human()
	var sq := _spawn(0, 3, P)
	await _ticks(5)
	_order(OrderKinds.PUSH_LANE, [sq.id], "lane", "mid")
	await _ticks(60)
	_move(sq, Q)
	var cleared := sq.goal.is_empty()
	for i in 200:
		if _lead(sq).distance_to(Q) <= 300.0:
			break
		await _ticks(10)
	await _ticks(900)
	_check("g1 a Move ends Push lane and the squadron stays at the point", cleared and _kind(sq) == OrderKinds.MOVE and _lead(sq).distance_to(Q) <= 900.0 and not SelectionTools.is_idle(sq),
		"cleared %s, order %s, goal %s, from the point %d, idle %s" % [str(cleared), _kind(sq), _goal(sq), int(_lead(sq).distance_to(Q)), str(SelectionTools.is_idle(sq))])
	# g2, g3
	_human()
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_defend(sq, P)
	_order(OrderKinds.HOLD, [sq.id], "point", Vector2i(Q))
	await _ticks(900)
	_check("g2 a Hold keeps the goal and the squadron stays", _goal(sq) == OrderKinds.DEFEND and _kind(sq) == OrderKinds.HOLD and _lead(sq).distance_to(Q) <= 600.0, "goal %s, order %s, from the point %d" % [_goal(sq), _kind(sq), int(_lead(sq).distance_to(Q))])
	_move(sq, P)
	_check("g3 Defend, Hold, then Move: the goal ends", sq.goal.is_empty(), "goal %s" % _goal(sq))
	# g4
	_human()
	var charge := _spawn(0, 1, P)
	sq = _spawn(0, 3, P + Vector2(0.0, 600.0))
	await _ticks(5)
	_order(OrderKinds.ESCORT, [sq.id], "unit", _ships(charge)[0].uid)
	var foe := _enemy(P + Vector2(2500.0, 0.0))
	_attack(sq, foe)
	await _ticks(90)
	_kill(foe)
	await _ticks(30)
	var here := _lead(sq)
	await _ticks(600)
	_check("g4 Escort, then Attack, the target killed: it stands there", sq.goal.is_empty() and _kind(sq) == OrderKinds.STOP and _lead(sq).distance_to(here) <= 600.0, "goal %s, order %s, moved %d" % [_goal(sq), _kind(sq), int(_lead(sq).distance_to(here))])
	# g5: the wheel with nothing selected
	_human()
	world.human_team = 0
	sq = _spawn(0, 3, P)
	var other := _spawn(0, 3, P + Vector2(0.0, 1500.0))
	await _ticks(5)
	_defend(sq, P)
	_defend(other, P)
	var ids := FieldOrders.ids_for(null, world)
	var why := FieldOrders.give(world, "move", ids, Q)
	await _ticks(20)
	_check("g5 the wheel with nothing selected ends every goal", why == "" and ids.size() == 2 and sq.goal.is_empty() and other.goal.is_empty(), "'%s', ids %s, goals %s %s" % [why, str(ids), _goal(sq), _goal(other)])
	# g6: one order to both, as after a stored group is recalled
	_defend(sq, P)
	_defend(other, P)
	_order(OrderKinds.MOVE, [sq.id, other.id], "point", Vector2i(Q))
	_check("g6 one Move to two squadrons ends both goals", sq.goal.is_empty() and other.goal.is_empty(), "goals %s %s" % [_goal(sq), _goal(other)])
	# g7: docked
	_human()
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_order(OrderKinds.RETREAT, [sq.id])
	var home := world.mothership(0).global_position
	for s in _ships(sq):
		s.global_position = home
		s.velocity = Vector2.ZERO
	for i in 120:
		if sq.aboard == 3:
			break
		await _ticks(5)
	var inside := sq.aboard == 3
	_order(OrderKinds.PUSH_LANE, [sq.id], "lane", "mid")
	var to := home + Vector2(9000.0, 0.0)
	_move(sq, to)
	var at_once := sq.goal.is_empty()
	for i in 400:
		if sq.member_uids.size() == 3:
			break
		await _ticks(10)
	var d0 := _lead(sq).distance_to(to)
	await _ticks(120)
	_check("g7 a docked squadron: the goal ends at once and the Move is flown after the launch", inside and at_once and _kind(sq) == OrderKinds.MOVE and _lead(sq).distance_to(to) < d0,
		"inside %s, at once %s, order %s, distance %d to %d" % [str(inside), str(at_once), _kind(sq), int(d0), int(_lead(sq).distance_to(to))])
	# g12: a group stored and recalled (set_group, then the list a group key selects)
	_human()
	sq = _spawn(0, 3, P)
	other = _spawn(0, 3, P + Vector2(0.0, 1500.0))
	_defend(sq, P)
	_defend(other, P)
	var groups := Groups.new()
	groups.setup(world, null, 0, "user://orderhold1a_groups.cfg")
	var pair: Array[int] = [sq.id, other.id]
	groups.set_group(1, pair)
	var recalled := groups.members(1)
	_order(OrderKinds.MOVE, recalled, "point", Vector2i(Q))
	_check("g12 one Move to a recalled group ends both goals", recalled.size() == 2 and sq.goal.is_empty() and other.goal.is_empty(), "recalled %s, goals %s %s" % [str(recalled), _goal(sq), _goal(other)])
	# k1: the first ship dies under a Move
	_human()
	sq = _spawn(0, 3, P)
	var on := P + Vector2(5000.0, 0.0)
	await _ticks(5)
	_move(sq, on)
	await _ticks(90)
	var next_uid: int = _ships(sq)[1].uid
	_kill(_ships(sq)[0])
	await _ticks(30)
	var leads := _ships(sq)[0].uid == next_uid
	await _ticks(900)
	_check("k1 the first ship dies: the next one leads and the Move holds", leads and _kind(sq) == OrderKinds.MOVE and SquadronThink.point_of(sq.order.get("target")) == on and _lead(sq).distance_to(on) <= 900.0,
		"leads %s, order %s, from the point %d" % [str(leads), _kind(sq), int(_lead(sq).distance_to(on))])
	# g8: Shift and Ctrl keep the goal
	_human()
	sq = _spawn(0, 3, P)
	_defend(sq, P)
	_move(sq, Q, "append")
	var R := P + Vector2(0.0, 2500.0)
	_move(sq, R, "front")
	var kept := _goal(sq) == OrderKinds.DEFEND and sq.order_list.size() == 1
	SquadronThink.think(world, sq)
	_put(sq, R)
	_think_after(sq, 15)
	_put(sq, Q)
	_think_after(sq, 15)
	_think_after(sq, 15)
	_check("g8 Shift Move and Ctrl Move keep the goal and it runs after them", kept and _goal(sq) == OrderKinds.DEFEND and sq.order.is_empty() and str(sq.engine.get("mode", "")) == "defend",
		"kept %s, goal %s, order %s, mode %s" % [str(kept), _goal(sq), _kind(sq), str(sq.engine.get("mode", ""))])
	# g10, g11
	_human()
	sq = _spawn(0, 3, P)
	_defend(sq, P)
	_order(OrderKinds.RETREAT, [sq.id])
	_check("g10 Retreat keeps the goal", _goal(sq) == OrderKinds.DEFEND and _kind(sq) == OrderKinds.RETREAT, "goal %s order %s" % [_goal(sq), _kind(sq)])
	_human()
	Game.variants["order_hold"] = "off"
	sq = _spawn(0, 3, P)
	_defend(sq, P)
	_move(sq, Q)
	var off_kept := _goal(sq) == OrderKinds.DEFEND
	SquadronThink.think(world, sq)
	_put(sq, Q)
	_think_after(sq, 15)
	_check("g11 switch off: a Move keeps the goal and the goal returns", off_kept and sq.order.is_empty() and str(sq.engine.get("mode", "")) == "defend", "kept %s, order %s, mode %s" % [str(off_kept), _kind(sq), str(sq.engine.get("mode", ""))])


# --- A1b: nothing left, so it stands here -------------------------------------------

## 900 ticks after `here` was noted: is the leading ship still within 600 of it?
func _stands(case_name: String, sq: Squad) -> void:
	var here := _lead(sq)
	await _ticks(900)
	_check(case_name, _lead(sq).distance_to(here) <= 600.0, "moved %d, order %s, goal %s" % [int(_lead(sq).distance_to(here)), _kind(sq), _goal(sq)])


## h1 to h5.
func _cases_stand() -> void:
	var Q := P + Vector2(6000.0, 0.0)
	_human()
	var sq := _spawn(0, 3, P)
	await _ticks(5)
	_defend(sq, P)
	_move(sq, Q)
	await _ticks(240)
	_order(OrderKinds.STOP, [sq.id], "none", 0, "replace", {"entry": 0})
	await _stands("h1 the chip's x on a far Move: it stands where the x found it", sq)
	_human()
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_defend(sq, P)
	_move(sq, Q)
	await _ticks(240)
	_order(OrderKinds.RETREAT, [sq.id])
	await _ticks(30)
	_order(OrderKinds.RETREAT, [sq.id], "none", 0, "replace", {"cancel": 1})
	await _stands("h2 Cancel retreat after a Move: it stands where the cancel found it", sq)
	_human()
	sq = _spawn(0, 3, P)
	await _ticks(5)
	var foe := _enemy(Q)
	_attack(sq, foe)
	await _ticks(240)
	_order(OrderKinds.RETREAT, [sq.id], "none", 0, "front")
	await _ticks(30)
	_kill(foe)
	_order(OrderKinds.RETREAT, [sq.id], "none", 0, "replace", {"cancel": 1})
	await _stands("h3 Cancel retreat with only a dead Attack listed: it stands", sq)
	_human()
	sq = _spawn(0, 3, P)
	await _ticks(5)
	var first := _enemy(P + Vector2(2500.0, 0.0))
	var second := _enemy(Q)
	_attack(sq, first)
	_attack(sq, second, "append")
	await _ticks(240)
	_kill(second)
	_kill(first)
	await _ticks(30)
	await _stands("h4 a dead Attack behind the first: it stands where the first ended", sq)
	_human()
	sq = _spawn(0, 3, P)
	sq.rally = Vector2i(P + Vector2(2000.0, 0.0))
	await _ticks(600)
	_check("h5 a new squadron with no order flies to its rally", _lead(sq).distance_to(Vector2(sq.rally)) <= 600.0, "from the rally %d" % int(_lead(sq).distance_to(Vector2(sq.rally))))
	# h6: an escort paused by a Hold, its charge dies meanwhile, then the chip's x
	_human()
	var charge := _spawn(0, 1, P)
	sq = _spawn(0, 3, P + Vector2(0.0, 600.0))
	await _ticks(5)
	_order(OrderKinds.ESCORT, [sq.id], "unit", _ships(charge)[0].uid)
	await _ticks(120)
	_order(OrderKinds.HOLD, [sq.id], "point", Vector2i(P + Vector2(4000.0, 0.0)))
	await _ticks(600)
	_kill(_ships(charge)[0])
	await _ticks(30)
	_order(OrderKinds.STOP, [sq.id], "none", 0, "replace", {"entry": 0})
	await _stands("h6 Escort, Hold, the charge dies, the chip's x: it stays", sq)
	# h7: the charge dies while it is escorted: the charge's last place counts
	_human()
	charge = _spawn(0, 1, P + Vector2(4000.0, 0.0))
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_order(OrderKinds.ESCORT, [sq.id], "unit", _ships(charge)[0].uid)
	await _ticks(30)
	var last := _ships(charge)[0].global_position
	_kill(_ships(charge)[0])
	await _ticks(900)
	_check("h7 an escorted charge that dies: the squadron holds its last place", _lead(sq).distance_to(last) <= 900.0, "from the place %d" % int(_lead(sq).distance_to(last)))
	# h1 with the switch off: nothing left, so back to the rally as before
	_human()
	Game.variants["order_hold"] = "off"
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_move(sq, Q)
	await _ticks(240)
	_order(OrderKinds.STOP, [sq.id], "none", 0, "replace", {"entry": 0})
	var found := _lead(sq)
	await _ticks(900)
	_check("h1off switch off: after the chip's x it flies to its rally", found.distance_to(P) > 900.0 and _lead(sq).distance_to(Vector2(sq.rally)) <= 600.0,
		"x found it %d from the rally, now %d" % [int(found.distance_to(P)), int(_lead(sq).distance_to(Vector2(sq.rally)))])


# --- A2: a road that bends away is not blocked ---------------------------------------

## A Move 9,000 away; after the first think the leader is moved by `by` and 600 ticks pass. Returns [blocked, events].
func _blocked_case(human: bool, by: Vector2, off: bool = false) -> Array:
	if human:
		_human()
	else:
		_reset()
	if off:
		Game.variants["order_hold"] = "off"
	var saved := world.tick_count
	var sq := _spawn(0, 3, P)
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, P + Vector2(9000.0, 0.0))
	SquadronThink.think(world, sq)
	_put(sq, _lead(sq) + by)
	_think_after(sq, 600)
	var n := 0
	for e: Dictionary in world.events_rts.read_from(0, cursor):
		if str(e["kind"]) == "squadron_blocked":
			n += 1
	world.tick_count = saved
	return [bool(sq.engine.get("blocked", false)), n]


## b1 to b3.
func _cases_blocked() -> void:
	var away := Vector2(-500.0, 2000.0)
	var r := _blocked_case(true, away)
	_check("b1 a road that bends away is not blocked", not r[0] and r[1] == 0, str(r))
	r = _blocked_case(true, Vector2.ZERO)
	_check("b2 a person's leader that stands is blocked, one event", r[0] and r[1] == 1, str(r))
	r = _blocked_case(false, away)
	_check("b3 a computer's squadron is blocked as before", r[0] and r[1] == 1, str(r))
	r = _blocked_case(true, away, true)
	_check("b1off switch off: the bending road is blocked as before", r[0] and r[1] == 1, str(r))


# --- A3: a person's Attack ends -------------------------------------------------------

## A person's squadron at P with an Attack on an enemy 800 east, thought once.
func _chase_scene() -> Array:
	_human()
	var sq := _spawn(0, 3, P)
	var foe := _enemy(P + Vector2(800.0, 0.0))
	_attack(sq, foe)
	SquadronThink.think(world, sq)
	return [sq, foe]


## Take `u` out of team 0's sight.
func _hide(u: Unit) -> void:
	_enemies.erase(u)
	u.visible_mask &= ~1


## a1 to a6, thought by hand.
func _cases_chase() -> void:
	var saved := world.tick_count
	# a1
	var sc := _chase_scene()
	var sq: Squad = sc[0]
	var foe: Ship = sc[1]
	var lost := _lead(sq)
	foe.global_position = P + Vector2(9000.0, 0.0)
	_hide(foe)
	_think_after(sq, 30)
	var anchor: Vector2 = sq.engine.get("anchor", Vector2.INF)
	_think_after(sq, 240)
	var still := _kind(sq) == OrderKinds.ATTACK
	_think_after(sq, 45)
	_check("a1 unseen: it waits where sight was lost, then the Attack ends", anchor.distance_to(lost) <= 600.0 and still and _kind(sq) == OrderKinds.STOP,
		"anchor %d from the place, still %s, order %s" % [int(anchor.distance_to(lost)), str(still), _kind(sq)])
	# a2
	sc = _chase_scene()
	sq = sc[0]
	_put(sq, _lead(sq) + Vector2(-4200.0, 0.0))
	_think_after(sq, 15)
	_check("a2 the centre past the start distance plus 3,000: the Attack ends", _kind(sq) == OrderKinds.STOP, "order %s" % _kind(sq))
	# a3
	sc = _chase_scene()
	sq = sc[0]
	foe = sc[1]
	_move(sq, P + Vector2(0.0, 2500.0), "append")
	_hide(foe)
	_think_after(sq, 15)
	_think_after(sq, 315)
	_check("a3 the listed Move starts", _kind(sq) == OrderKinds.MOVE, "order %s" % _kind(sq))
	# a4
	sc = _chase_scene()
	sq = sc[0]
	foe = sc[1]
	var next := _enemy(P + Vector2(7000.0, 0.0))
	_attack(sq, next, "append")
	_hide(next)
	world.combat.kill_silently(foe)
	var here := _lead(sq)
	_think_after(sq, 15)
	_think_after(sq, 15)
	anchor = sq.engine.get("anchor", Vector2.INF)
	var waits := _kind(sq) == OrderKinds.ATTACK and anchor.distance_to(here) <= 600.0
	_think_after(sq, 315)
	_check("a4 a listed Attack on an unseen target waits, then ends", waits and _kind(sq) == OrderKinds.STOP, "waits %s, order %s" % [str(waits), _kind(sq)])
	# a5
	_human()
	var tower: Turret = null
	for t: Turret in world.turrets:
		if t.team == 1 and t.alive:
			tower = t
			break
	if tower == null:
		_check("a5 an Attack on an unseen turret stands", false, "no enemy turret on this map")
	else:
		sq = _spawn(0, 3, P)
		tower.visible_mask |= 1
		_attack(sq, tower)
		SquadronThink.think(world, sq)
		tower.visible_mask &= ~1
		_think_after(sq, 15)
		_think_after(sq, 600)
		_check("a5 an Attack on an unseen turret stands", _kind(sq) == OrderKinds.ATTACK, "order %s" % _kind(sq))
	# a6
	_human()
	sq = _spawn(0, 3, P)
	foe = _enemy(P + Vector2(9000.0, 0.0))
	_attack(sq, foe)
	SquadronThink.think(world, sq)
	_put(sq, P + Vector2(8000.0, 0.0))
	_think_after(sq, 600)
	_check("a6 a long Attack ordered on purpose is not cut short", _kind(sq) == OrderKinds.ATTACK, "order %s" % _kind(sq))
	# a7: a merge with a donor far away
	_human()
	sq = _spawn(0, 1, P)
	var donor := _spawn(0, 2, P + Vector2(-6000.0, 0.0))
	foe = _enemy(P + Vector2(800.0, 0.0))
	_attack(sq, foe)
	SquadronThink.think(world, sq)
	_order(OrderKinds.MERGE, [donor.id], "squadron", sq.id)
	_think_after(sq, 15)
	_check("a7 a merge with a donor 6,000 away does not end the Attack", sq.member_uids.size() == 3 and _kind(sq) == OrderKinds.ATTACK, "ships %d, order %s" % [sq.member_uids.size(), _kind(sq)])
	# a1 with the switch off: the Attack stands and flies to the ship, as before
	_human()
	Game.variants["order_hold"] = "off"
	sq = _spawn(0, 3, P)
	foe = _enemy(P + Vector2(800.0, 0.0))
	_attack(sq, foe)
	SquadronThink.think(world, sq)
	foe.global_position = P + Vector2(9000.0, 0.0)
	_hide(foe)
	_think_after(sq, 30)
	_think_after(sq, 600)
	anchor = sq.engine.get("anchor", Vector2.INF)
	_check("a1off switch off: the Attack on an unseen ship stands and flies to it", _kind(sq) == OrderKinds.ATTACK and anchor.distance_to(foe.global_position) <= 1.0,
		"order %s, anchor %d from the ship" % [_kind(sq), int(anchor.distance_to(foe.global_position))])
	world.tick_count = saved


# --- A4: a short Move is flown ----------------------------------------------------------

## m1 to m3.
func _cases_short_move() -> void:
	var near := P + Vector2(500.0, 0.0)
	var far := P + Vector2(3000.0, 0.0)
	# m1
	_human()
	var sq := _spawn(0, 3, P)
	await _ticks(5)
	_defend(sq, P)
	_move(sq, _lead(sq) + Vector2(500.0, 0.0), "front")
	var to := SquadronThink.point_of(sq.order.get("target"))
	SquadronThink.think(world, sq)
	var first := _kind(sq) == OrderKinds.MOVE
	var closest := INF
	for i in 120:
		if _kind(sq) != OrderKinds.MOVE:
			break
		closest = minf(closest, _lead(sq).distance_to(to))
		await _ticks(5)
	_check("m1 a short Ctrl Move is flown before it ends", first and closest <= 350.0 and sq.order.is_empty(), "after the first think %s, closest %d, order %s" % [str(first), int(closest), _kind(sq)])
	# m2
	_human()
	sq = _spawn(0, 3, P)
	_move(sq, near, "append")
	_move(sq, far, "append")
	SquadronThink.think(world, sq)
	_check("m2 the first Move of a Shift list is not dropped at the first think", SquadronThink.point_of(sq.order.get("target")) == near and sq.order_list.size() == 1, "order %s, listed %d" % [str(sq.order.get("target")), sq.order_list.size()])
	# m3
	var saved := world.tick_count
	_human()
	sq = _spawn(0, 3, P)
	_put(sq, P)
	_move(sq, near, "append")
	_move(sq, far, "append")
	SquadronThink.think(world, sq)
	_think_after(sq, 200)
	_check("m3 an old Move within 600 ends and the next order starts", SquadronThink.point_of(sq.order.get("target")) == far, "order %s" % str(sq.order.get("target")))
	world.tick_count = saved
	# m4: two way points 500 apart, the first far: the second is not dropped as old when it comes up
	_human()
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_defend(sq, P)
	var one := P + Vector2(4000.0, 0.0)
	var two := one + Vector2(500.0, 0.0)
	_move(sq, one, "append")
	_move(sq, two, "append")
	var near_one := INF
	var near_two := INF
	for i in 240:
		if _kind(sq) != OrderKinds.MOVE:
			break
		near_one = minf(near_one, _lead(sq).distance_to(one))
		near_two = minf(near_two, _lead(sq).distance_to(two))
		await _ticks(5)
	_check("m4 both places of a Shift list of two near Moves are reached", near_one <= 350.0 and near_two <= 350.0 and sq.order.is_empty(),
		"closest %d and %d, order %s" % [int(near_one), int(near_two), _kind(sq)])
	# m1 with the switch off: the short Move is dropped at the first think, as before
	_human()
	Game.variants["order_hold"] = "off"
	sq = _spawn(0, 3, P)
	await _ticks(5)
	_defend(sq, P)
	_move(sq, _lead(sq) + Vector2(500.0, 0.0), "front")
	SquadronThink.think(world, sq)
	_check("m1off switch off: a short Ctrl Move ends at its first think", sq.order.is_empty() and _goal(sq) == OrderKinds.DEFEND, "order %s, goal %s" % [_kind(sq), _goal(sq)])


# --- A6 and g9: the deputy's orders ------------------------------------------------------

## d1, g9 and d2, with the match's deputy made by hand and taken away again.
func _cases_deputy() -> void:
	var saved_team := world.human_team
	var saved_handlers: Dictionary = world.orders.handlers.duplicate()
	_human()
	world.human_team = 0
	Deputy.install(world)
	var dep: Deputy = world.orders.deputy
	if dep == null:
		_check("d1 a late deputy order does not land", false, "no deputy was installed")
		return
	var sq := _spawn(0, 3, P)
	dep.away = true
	world.orders.apply_later(Order.make(OrderKinds.STOP, 0, OrderKinds.DEPUTY_SEAT, true, {}, [sq.id]), 5)
	dep.away = false
	_defend(sq, P)
	await _ticks(10)
	_check("d1 a late deputy order does not land", _goal(sq) == OrderKinds.DEFEND and sq.order.is_empty(), "goal %s, order %s" % [_goal(sq), _kind(sq)])
	# g9 has a goal of its own: it does not lean on d1 (which is red on the build before the change).
	_defend(sq, P)
	dep.away = true
	_order(OrderKinds.MOVE,[sq.id], "point", Vector2i(P + Vector2(2500.0, 0.0)), "replace", {}, OrderKinds.DEPUTY_SEAT)
	_check("g9 a deputy's Move keeps the goal", _goal(sq) == OrderKinds.DEFEND and _kind(sq) == OrderKinds.MOVE, "goal %s, order %s" % [_goal(sq), _kind(sq)])
	_order(OrderKinds.STOP, [sq.id], "none", 0, "replace", {}, OrderKinds.DEPUTY_SEAT)
	_check("d2 an away deputy's order lands as before", sq.goal.is_empty() and _kind(sq) == OrderKinds.STOP, "goal %s, order %s" % [_goal(sq), _kind(sq)])
	# d3, d4: what the deputy's fleet layer may order
	_human()
	var foe := _enemy(P + Vector2(2500.0, 0.0))
	var moved := _spawn(0, 1, P)
	var held := _spawn(0, 1, P + Vector2(0.0, 800.0))
	var sent := _spawn(0, 1, P + Vector2(0.0, 1600.0))
	var idle := _spawn(0, 1, P + Vector2(0.0, 2400.0))
	var theirs := _spawn(0, 1, P + Vector2(0.0, 3200.0))
	_move(moved, P + Vector2(2000.0, 0.0))
	_order(OrderKinds.HOLD, [held.id], "point", Vector2i(P))
	_attack(sent, foe)
	_order(OrderKinds.MOVE, [theirs.id], "point", Vector2i(P), "replace", {}, OrderKinds.DEPUTY_SEAT)
	var fleet := AdmiralFleet.new(world, 0, AdmiralLanes.new(world, 0), null, AdmiralProfile.make("standard", 0))
	var free: Array = []
	for rec: Squad in fleet.free_squads():
		free.append(rec.id)
	_check("d3 a person's Move, Hold and Attack are not the deputy's to order", not free.has(moved.id) and not free.has(held.id) and not free.has(sent.id), "moved %d, held %d, sent %d, free %s" % [moved.id, held.id, sent.id, str(free)])
	_check("d4 a squadron without an order and one the deputy ordered are free", free.has(idle.id) and free.has(theirs.id), "idle %d, deputy's %d, free %s" % [idle.id, theirs.id, str(free)])
	# d5: a deputy's Attack on a ship out of sight stands
	var saved := world.tick_count
	_human()
	sq = _spawn(0, 3, P)
	foe = _enemy(P + Vector2(800.0, 0.0))
	_order(OrderKinds.ATTACK, [sq.id], "unit", foe.uid, "replace", {}, OrderKinds.DEPUTY_SEAT)
	SquadronThink.think(world, sq)
	_hide(foe)
	_think_after(sq, 30)
	_think_after(sq, 600)
	_check("d5 a deputy's Attack on an unseen ship stands", _kind(sq) == OrderKinds.ATTACK, "order %s" % _kind(sq))
	world.tick_count = saved
	world.orders.deputy = null
	world.orders.handlers = saved_handlers
	world.human_team = saved_team

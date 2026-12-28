extends Node
## WHAT THIS IS: the check of the order list of a bought squadron and of the three mass orders (RT13 part B): orders lined up
## behind the standing one (mode "append"), put first (mode "front"), removed one by one (a Stop with an entry setting), kept
## behind a Retreat and carried out after the launch, and Full Retreat, Full Assault and Rally sent to every squadron in the
## field with a second press to send. One case for each label of LABELS.
##
## HOW IT WORKS: it runs in a small match (no waves, no computer pilots, no income), buys squadrons for team 0 the way
## dock_check does (Production.spawn_now), puts them 6,000 units from the mothership and lets the world tick (one physics frame is
## one tick). Orders are sent from the Admiral's seat with the mode set on the record after Order.make. The test names nothing this
## build added except through get_script_constant_map(), get_script_method_list(), load() behind ResourceLoader.exists and
## Object.get(), so on the base commit it prints a FAIL line for each case that needs the list (the constant ORDER_LIST_CAP does
## not exist) and never fails to parse. A case counts as skipped when it needs something the build lacks; when the build is present
## and any case was skipped the check prints FAIL "no case is skipped". Each case prints "order_list_check: PASS <label>" or
## "order_list_check: FAIL <label>: <what>"; the last lines are "order_list_check: <n> checks, <k> failures" and, only when k is 0,
## "order_list_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=order_list_check
##
## WHO USES IT: main.gd loads it for --test=order_list_check; the lead's check list runs it.

## The labels of the cases, by case number (the probes name them).
const LABELS := {
	"L01": "list: six appends fit behind the running order and the seventh is refused: the order list is full",
	"L02": "list: an order appended to an idle squadron stands at once and uses no place of the list",
	"L03": "list: append after a Hold is refused: nothing runs after that order; append behind a Retreat is accepted and listed",
	"L04": "list: put first with two waiting makes the new order stand and the old Move entry 1",
	"L05": "list: put first over a Hold drops the Hold",
	"L06": "list: put first with the list full and a running Move is refused; over a Hold it is accepted",
	"L07": "list: the entries run in order: a Move that arrives starts the next entry, even with no goal",
	"L08": "list: an Attack entry whose unit is gone is dropped and the next runs; an empty list gives the goal, else Stop",
	"L09": "list: a replace order clears the list and keeps the goal; a Stop clears both",
	"L10": "list: a goal sent append is set for when the list ends and leaves the list and the standing order alone; sent replace it clears them",
	"L11": "list: SET_STANCE and SET_FORMATION ignore the mode and apply at once",
	"L12": "list: DRONE in mode append is still unbuilt; an unknown mode is refused as not valid; STOP and MERGE in append are refused: Not in an order list",
	"L13": "list: the order log line round-trips mode append and front, and the settings entry and mass come back whole numbers",
	"L14": "remove: Stop with entry 2 removes the second waiting order, the goal and the standing order stay",
	"L15": "remove: Stop with entry 0 drops the running order and starts the next entry; the goal stays",
	"L16": "remove: Stop with an entry above the list's size is refused: That order is not valid; the list is unchanged",
	"L17": "retreat: a Retreat sent replace clears the list and keeps the goal; an order appended while the squadron is inside is kept and runs after the launch",
	"L18": "mass: Full Retreat names every squadron in the field once; docked, retreating and launching records are left out; one order",
	"L19": "mass: Full Assault makes one PUSH_LANE order for each lane that has a squadron, each on the lane nearest its centre, at most 3 orders",
	"L20": "mass: Rally sends one Move to the team's waypoint when it is live, else to the mothership's rally point, for every squadron in the field",
	"L21": "mass: a squadron that docked between the press and the apply is skipped and the order still applies to the rest; with none left it is refused: No squadron can take that",
	"L22": "mass: the first press arms and sends nothing; the second press within MASS_ARM_S sends one order; Esc or the time disarms",
	"L23": "stop: an order appended behind a standing Stop stands at once; the same after an Attack that ended into a Stop (stands, movement not claimed)",
	"L24": "lines: an Attack entry's point is not given for an enemy the team cannot see",
	"L25": "then: a stance, a formation, a Cancel retreat and a mass order put the pending Then or First back to a plain order",
	"L26": "retreat: after a Cancel retreat the first order lined up during the retreat starts at once, and the next one waits behind it",
	"L27": "retreat: a capital ship under Retreat starts the first order lined up behind it once it reaches its home spot",
}
## The most ticks a case waits for a dock, a launch or an entry to start.
const BUDGET := 6000
## How far from the mothership a case's squadron starts (world units).
const AT_DIST := 6000.0

## The refusal text of an append or a put-first over a full list (compared as plain text).
const T_FULL := "The order list is full"
## The refusal text of an order appended behind a Hold.
const T_AFTER := "Nothing runs after that order"
## The refusal text of a Stop or a Merge sent in a list mode.
const T_NOT_LISTED := "Not in an order list"
## The refusal text of a mass order that no squadron can take.
const T_NONE_JOIN := "No squadron can take that"
## The refusal text of an order the game has no applier for in that mode.
const T_UNBUILT := "Unavailable"
## The refusal text of an order that is not valid (an unknown mode, an entry out of range).
const T_VALUE := "That order is not valid"

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0
## True once the cases have started.
var _started := false
## The inert enemies of the running case (their visibility is kept on every tick).
var _enemies: Array = []
## The script of the screens' squad orders (RtsSquadOrders), or null when the build lacks it.
var RSO: Variant = null
## The labels of the cases that were skipped because the build lacks something.
var _skipped: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	# No income: the treasury of a case changes only by what the case does.
	for t in 2:
		world.teams[t].income_mult = 0.0
	RSO = _cls("ui/rts/rts_squad_orders")


## The script of scripts/<name>.gd when this build has it, else null.
func _cls(name: String) -> Variant:
	var path := "res://scripts/%s.gd" % name
	if ResourceLoader.exists(path):
		return load(path)
	return null


## Run every group in the first frame (the groups wait on the physics frames themselves).
func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


## Every case, then the result.
func _run() -> void:
	if _cap() < 1:
		for key: String in LABELS:
			if key != "L12" and key != "L13":
				_skip(key, "ORDER_LIST_CAP exists")
		# These two read only tables and records the base has, so they fail by assertion.
		await _case_l12()
		await _case_l13()
	else:
		await _case_l01()
		await _case_l02()
		await _case_l03()
		await _case_l04()
		await _case_l05()
		await _case_l06()
		await _case_l07()
		await _case_l08()
		await _case_l09()
		await _case_l10()
		await _case_l11()
		await _case_l12()
		await _case_l13()
		await _case_l14()
		await _case_l15()
		await _case_l16()
		await _case_l17()
		await _case_l18()
		await _case_l19()
		await _case_l20()
		await _case_l21()
		await _case_l22()
		await _case_l23()
		await _case_l24()
		await _case_l25()
		await _case_l26()
		await _case_l27()
		_check("no case is skipped", _skipped.is_empty(), "skipped: %s" % str(_skipped))
	_reset()
	print("order_list_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("order_list_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Print one PASS or FAIL line for the case `key` (a key of LABELS) or for a free label.
func _check(key: String, ok: bool, detail: String = "") -> void:
	var name := str(LABELS.get(key, key))
	checks += 1
	if ok:
		print("order_list_check: PASS %s" % name)
	else:
		fails += 1
		print("order_list_check: FAIL %s: %s" % [name, detail])


## Fail case `key` because the build lacks `thing`, and note it as skipped.
func _skip(key: String, thing: String) -> void:
	_skipped.append(key)
	_check(key, false, "%s: not in this build (case skipped)" % thing)


## Let `n` ticks pass (the enemies stay visible).
func _ticks(n: int) -> void:
	for i in n:
		for e: Variant in _enemies:
			if is_instance_valid(e):
				(e as Ship).visible_mask |= 1
		await get_tree().physics_frame


## Team `t`'s production.
func _prod(t: int) -> Production:
	return world.teams[t].production


## The mothership of team 0.
func _ms0() -> Vector2:
	return world.mothership(0).global_position


## Where a case's squadron starts: 6,000 units ahead of the bow of team 0's mothership.
func _at() -> Vector2:
	return _ms0() + Vector2(AT_DIST, 0.0)


## The point number `i` of a case: far from where the squadron starts, each a different place (whole numbers, as a screen sends).
func _pt(i: int) -> Vector2i:
	return Vector2i(_ms0() + Vector2(AT_DIST + 3000.0 + 700.0 * float(i), 400.0 * float(i)))


## The list's cap, ORDER_LIST_CAP of the build (-1 when it has none).
func _cap() -> int:
	var m: Dictionary = _consts("rts/order_kinds")
	return int(m["ORDER_LIST_CAP"]) if m.has("ORDER_LIST_CAP") else -1


## The arm window of the mass orders in seconds, MASS_ARM_S of the build (-1.0 when it has none).
func _arm_s() -> float:
	var m: Dictionary = _consts("ui/rts/rts_squad_orders")
	return float(m["MASS_ARM_S"]) if m.has("MASS_ARM_S") else -1.0


## The constants of the script scripts/<name>.gd (an empty Dictionary when it is not there).
func _consts(name: String) -> Dictionary:
	var s: Variant = _cls(name)
	return (s as Script).get_script_constant_map() if s != null else {}


## Does the script RSO have a static function called `name`?
func _rso_has(name: String) -> bool:
	if RSO == null:
		return false
	return not (RSO as Script).get_script_method_list().filter(func(m: Dictionary) -> bool: return str(m["name"]) == name).is_empty()


## Take every bought ship out quietly, forget every docked crew and clear the records, so a case starts empty.
func _reset() -> void:
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	# A docked crew is in no world.ships: its profile must go by hand.
	for p: PilotProfile in world.profiles.duplicate():
		if p.is_crew and p.state == "docked":
			world.profiles.erase(p)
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
	_enemies.clear()
	for t in 2:
		world.teams[t].treasury = 0.0
		world.teams[t].admiral = "ai"
		world.teams[t].waypoint = Vector2.INF
	var ms := world.mothership(0)
	if ms != null:
		ms.failure_t = 0.0


## Buy `count` ships of `hull` for team `team` now, stand them round `at` (a line, 150 apart), at rest, and return the record.
func _spawn(team: int, hull: String, count: int, at: Vector2) -> Squad:
	var it := _prod(team).spawn_now(hull, count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	_place(sq, at)
	sq.rally = Vector2i(at)
	return sq


## Stand the living ships of `sq` round `at` (a line, 150 apart), at rest.
func _place(sq: Squad, at: Vector2) -> void:
	var ships := _ships(sq)
	for i in ships.size():
		var s := ships[i]
		s.global_position = at + Vector2(0.0, float(i - 1) * 150.0)
		s.velocity = Vector2.ZERO
		s.rotation = 0.0


## The living ships of record `sq`, in member order.
func _ships(sq: Squad) -> Array[Ship]:
	var out: Array[Ship] = []
	for uid: int in sq.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			out.append(u as Ship)
	return out


## An inert enemy ship (team 1, no brain, always seen by team 0) of `hull` at `at`.
func _enemy(at: Vector2, hull: String = "fighter") -> Ship:
	var it := _prod(1).spawn_now(hull, 1)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	var s := _ships(sq)[0]
	s.controller = null
	s.global_position = at
	s.velocity = Vector2.ZERO
	s.visible_mask |= 1
	_enemies.append(s)
	return s


## The order of `kind` as the Admiral's screen builds it, with the mode set on the record afterwards.
func _mk(kind: String, ids: Array, target_kind: String = "none", target: Variant = 0, settings: Dictionary = {}, mode: String = "replace") -> Dictionary:
	var o := Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, settings, ids, target_kind, target)
	o["mode"] = mode
	return o


## Send an order from the Admiral's seat of team 0 in `mode` and let it apply. Returns the refusal text ("" for none).
func _order(kind: String, ids: Array, target_kind: String = "none", target: Variant = 0, settings: Dictionary = {}, mode: String = "replace") -> String:
	var r := world.orders.submit(_mk(kind, ids, target_kind, target, settings, mode))
	await _ticks(2)
	return r


## Send a Retreat (with `settings`) and let it apply. Returns the refusal text.
func _retreat(sq: Squad, settings: Dictionary = {}) -> String:
	return await _order(OrderKinds.RETREAT, [sq.id], "none", 0, settings)


## Put a goal straight into record `sq` (as the goal order would) without an order's wait.
func _set_goal(sq: Squad, kind: String, target_kind: String, target: Variant) -> void:
	sq.goal = {"kind": kind, "target_kind": target_kind, "target": target, "tick": world.tick_count, "settings": {}, "phase": ""}
	sq.order = {}


## A fresh squadron of `count` ships of `hull` 6,000 units from the mothership with a Defend goal on its own spot.
func _fresh(hull: String = "fighter", count: int = 3) -> Squad:
	_reset()
	var sq := _spawn(0, hull, count, _at())
	_set_goal(sq, OrderKinds.DEFEND, "point", Vector2i(_at()))
	return sq


## A fresh squadron with its goal and a standing Move to point 0, and `n` Move entries (points 1 to n) appended behind it.
func _listed(n: int) -> Squad:
	var sq := _fresh()
	await _ticks(5)
	await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0))
	for i in n:
		await _order(OrderKinds.MOVE, [sq.id], "point", _pt(i + 1), {}, "append")
	return sq


## The targets of the entries of `sq`'s list, as text, in order.
func _list_targets(sq: Squad) -> Array:
	var out: Array = []
	for e: Dictionary in sq.order_list:
		out.append(str(e["target"]))
	return out


## The kind of the standing order of `sq` ("" for none).
func _kind(sq: Squad) -> String:
	return str(sq.order.get("kind", ""))


## Does the standing order of `sq` aim at point `i` of the case?
func _aims(sq: Squad, i: int) -> bool:
	return sq.order.has("target") and str(sq.order["target"]) == str(_pt(i))


## The ships of `sq` aboard.
func _aboard(sq: Squad) -> int:
	var v: Variant = sq.get("aboard")
	return int(v) if v != null else 0


## Put the first `n` ships of `sq` aboard at once with the dock's own function (the trip is not flown).
func _dock_now(sq: Squad, n: int) -> void:
	var ships := _ships(sq)
	for i in mini(n, ships.size()):
		DockRefit.dock_ship(world, sq, ships[i])


## Wait (in steps of `step` ticks) until `cond` holds; returns the ticks waited or -1 after `limit`.
func _wait(cond: Callable, step: int = 60, limit: int = BUDGET) -> int:
	var n := 0
	while n <= limit:
		if bool(cond.call()):
			return n
		await _ticks(step)
		n += step
	return -1


## Wait until every ship of `sq` is aboard and the dock is complete (the record has `docked_at`).
func _wait_docked(sq: Squad, step: int = 1) -> int:
	return await _wait(func() -> bool: return sq.engine.has("docked_at"), step)


## Write the ticks a case took on the log (the lead reads them).
func _took(key: String, n: int) -> void:
	print("order_list_check: TICKS %s %d" % [key, n])


## The event records of `kind` of team 0 from the running index `cursor`.
func _events_since(cursor: int, kind: String) -> Array:
	return world.events_rts.read_from(0, cursor).filter(func(e: Dictionary) -> bool: return str(e["kind"]) == kind)


## How many orders of `kind` team 0 has submitted so far (the queue's own counters).
func _submitted(kind: String) -> int:
	var c: Dictionary = world.orders.counters()
	var row: Dictionary = (c.get("t0", {}) as Dictionary).get(kind, {})
	return int(row.get("submitted", 0))


## An overlay of team 0 on the running match, the way squad_check makes one.
func _overlay() -> CommandOverlay:
	var ov := CommandOverlay.new()
	ov.world = world
	ov.team = 0
	return ov


## The ids a mass set `which` names for overlay `ov`, as plain ints ([] when the build has no mass_set).
func _mass_ids(ov: CommandOverlay, which: String) -> Array:
	var out: Array = []
	if not _rso_has("mass_set"):
		return out
	for v: Variant in RSO.mass_set(ov, which):
		out.append(int(v))
	return out


## Press the mass order `which` twice, the second press `gap_ms` after the first (a fake clock in milliseconds). Returns the second answer.
func _press_twice(ov: CommandOverlay, which: String, t0: int, gap_ms: int) -> String:
	RSO.mass_press(ov, which, t0)
	return str(RSO.mass_press(ov, which, t0 + gap_ms))


# --- L01 to L06: the list's rules --------------------------------------------------------

## L01: six appends fit behind the running order and the seventh is refused; the standing order and the goal never count.
func _case_l01() -> void:
	var cap := _cap()
	var sq := await _listed(0)
	var goal0 := str(sq.goal)
	var answers: Array = []
	for i in cap:
		answers.append(await _order(OrderKinds.MOVE, [sq.id], "point", _pt(i + 1), {}, "append"))
	var all_ok := true
	for a: Variant in answers:
		all_ok = all_ok and str(a) == ""
	var held := sq.order_list.size() == cap
	var seventh := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(cap + 1), {}, "append")
	_check("L01", all_ok and held and seventh == T_FULL and OrderKinds.reason_code(seventh) == "room" and sq.order_list.size() == cap and _aims(sq, 0) and str(sq.goal) == goal0, "answers %s, size %d of %d, seventh '%s' (code %s), standing %s, goal same %s" % [str(answers), sq.order_list.size(), cap, seventh, OrderKinds.reason_code(seventh), str(sq.order.get("target", "none")), str(str(sq.goal) == goal0)])
	_reset()


## L02: an order appended to an idle squadron stands at once and the list stays empty.
func _case_l02() -> void:
	_reset()
	var sq := _spawn(0, "fighter", 3, _at())
	await _ticks(5)
	var r := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0), {}, "append")
	_check("L02", r == "" and _kind(sq) == OrderKinds.MOVE and _aims(sq, 0) and sq.order_list.is_empty(), "answer '%s', standing %s, list %d" % [r, str(sq.order), sq.order_list.size()])
	_reset()


## L03: append after a Hold is refused (Nothing runs after that order); append behind a Retreat is accepted and listed.
func _case_l03() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _order(OrderKinds.HOLD, [sq.id], "point", _pt(0))
	var held := _kind(sq) == OrderKinds.HOLD
	var a := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(1), {}, "append")
	var hold_ok := held and a == T_AFTER and OrderKinds.reason_code(a) == "value" and sq.order_list.is_empty()
	var sq2 := _fresh()
	await _ticks(5)
	await _retreat(sq2)
	await _ticks(20)
	var b := await _order(OrderKinds.MOVE, [sq2.id], "point", _pt(1), {}, "append")
	var list_ok := sq2.order_list.size() == 1 and str((sq2.order_list[0] as Dictionary).get("kind", "")) == OrderKinds.MOVE and str((sq2.order_list[0] as Dictionary).get("target", "")) == str(_pt(1))
	_check("L03", hold_ok and b == "" and _kind(sq2) == OrderKinds.RETREAT and list_ok, "hold: held %s, answer '%s' (code %s), list %d; retreat: answer '%s', standing %s, list %d" % [str(held), a, OrderKinds.reason_code(a), sq.order_list.size(), b, _kind(sq2), sq2.order_list.size()])
	_reset()


## L04: put first with two waiting orders: the new Move stands, the old standing Move is entry 1, then the two.
func _case_l04() -> void:
	var sq := await _listed(2)
	var r := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(3), {}, "front")
	var want := [str(_pt(0)), str(_pt(1)), str(_pt(2))]
	_check("L04", r == "" and _aims(sq, 3) and _list_targets(sq) == want, "answer '%s', standing %s, list %s, wanted %s" % [r, str(sq.order.get("target", "none")), str(_list_targets(sq)), str(want)])
	_reset()


## L05: put first over a Hold drops the Hold: the new Move stands and no Hold is in the list.
func _case_l05() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _order(OrderKinds.HOLD, [sq.id], "point", _pt(0))
	var r := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(1), {}, "front")
	var hold_listed := false
	for e: Dictionary in sq.order_list:
		hold_listed = hold_listed or str(e.get("kind", "")) == OrderKinds.HOLD
	_check("L05", r == "" and _kind(sq) == OrderKinds.MOVE and _aims(sq, 1) and not hold_listed and sq.order_list.is_empty(), "answer '%s', standing %s, hold listed %s, list %d" % [r, str(sq.order), str(hold_listed), sq.order_list.size()])
	_reset()


## L06: put first with a full list and a running Move is refused; over a Hold (built by hand) it is accepted and nothing grows.
func _case_l06() -> void:
	var cap := _cap()
	var sq := await _listed(cap)
	var r := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(cap + 1), {}, "front")
	var refused := r == T_FULL and sq.order_list.size() == cap and _aims(sq, 0)
	# The Hold over a full list: no order sequence gives this state, so it is set by hand.
	var sq2 := _fresh()
	await _ticks(5)
	sq2.order = {"kind": OrderKinds.HOLD, "target_kind": "point", "target": _pt(0), "tick": world.tick_count, "settings": {}}
	sq2.order_list = []
	for i in cap:
		sq2.order_list.append({"kind": OrderKinds.MOVE, "target_kind": "point", "target": _pt(i + 1), "tick": world.tick_count, "settings": {}})
	var r2 := await _order(OrderKinds.MOVE, [sq2.id], "point", _pt(cap + 2), {}, "front")
	var hold_listed := false
	for e: Dictionary in sq2.order_list:
		hold_listed = hold_listed or str(e.get("kind", "")) == OrderKinds.HOLD
	var accepted := r2 == "" and _kind(sq2) == OrderKinds.MOVE and _aims(sq2, cap + 2) and sq2.order_list.size() == cap and not hold_listed
	_check("L06", refused and accepted, "full list: answer '%s', size %d; over a Hold: answer '%s', standing %s, size %d, hold listed %s" % [r, sq.order_list.size(), r2, str(sq2.order.get("target", "none")), sq2.order_list.size(), str(hold_listed)])
	_reset()


# --- L07, L08: running the entries -------------------------------------------------------

## L07: two Moves queued with no goal: the guide reaches the first (the case places the ships there) and the second starts.
func _case_l07() -> void:
	_reset()
	var sq := _spawn(0, "fighter", 3, _at())
	await _ticks(5)
	await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0))
	await _order(OrderKinds.MOVE, [sq.id], "point", _pt(1), {}, "append")
	var queued := sq.order_list.size() == 1 and sq.goal.is_empty()
	_place(sq, Vector2(_pt(0)))
	var waited := await _wait(func() -> bool: return _aims(sq, 1), 5, 900)
	_took("L07", waited)
	_check("L07", queued and waited >= 0 and _kind(sq) == OrderKinds.MOVE and sq.order_list.is_empty(), "queued %s, started the second after %d ticks, standing %s, list %d" % [str(queued), waited, str(sq.order.get("target", "none")), sq.order_list.size()])
	_reset()


## L08: an Attack entry whose unit died is dropped with one order_refused event and the next entry stands; with the list empty
## after a Move the goal runs; with no goal an Attack that ended becomes a Stop.
func _case_l08() -> void:
	# (1) The dead Attack entry is dropped.
	var sq := _fresh()
	await _ticks(5)
	await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0))
	var foe := _enemy(_at() + Vector2(0.0, 5000.0))
	var a1 := await _order(OrderKinds.ATTACK, [sq.id], "unit", foe.uid, {}, "append")
	var a2 := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(1), {}, "append")
	var listed := a1 == "" and a2 == "" and sq.order_list.size() == 2
	world.combat.kill_silently(foe)
	var cursor := world.events_rts.next_index(0)
	_place(sq, Vector2(_pt(0)))
	var waited := await _wait(func() -> bool: return _aims(sq, 1), 5, 900)
	_took("L08", waited)
	var refused := _events_since(cursor, "order_refused").size()
	var dropped := listed and waited >= 0 and refused == 1 and sq.order_list.is_empty() and _kind(sq) == OrderKinds.MOVE
	# (2) The list ends: the goal runs.
	var sq2 := await _listed(1)
	_place(sq2, Vector2(_pt(0)))
	await _wait(func() -> bool: return _aims(sq2, 1), 5, 900)
	_place(sq2, Vector2(_pt(1)))
	var cleared := await _wait(func() -> bool: return sq2.order.is_empty(), 5, 900)
	var goal_ok := cleared >= 0 and str(sq2.goal.get("kind", "")) == OrderKinds.DEFEND and sq2.order_list.is_empty()
	# (3) No goal: an Attack that ended becomes a Stop.
	_reset()
	var sq3 := _spawn(0, "fighter", 3, _at())
	var foe3 := _enemy(_at() + Vector2(0.0, 5000.0))
	await _ticks(5)
	var a3 := await _order(OrderKinds.ATTACK, [sq3.id], "unit", foe3.uid)
	world.combat.kill_silently(foe3)
	var stopped := await _wait(func() -> bool: return _kind(sq3) == OrderKinds.STOP, 5, 900)
	_check("L08", dropped and goal_ok and a3 == "" and stopped >= 0, "dropped %s (listed %s, waited %d, refused events %d, list %d), goal ran %s (cleared after %d, goal %s), stop: answer '%s', after %d" % [str(dropped), str(listed), waited, refused, sq.order_list.size(), str(goal_ok), cleared, str(sq2.goal.get("kind", "")), a3, stopped])
	_reset()


# --- L09 to L11: the modes and the goal --------------------------------------------------

## L09: a replace order clears the list and keeps the goal; a Stop clears both.
func _case_l09() -> void:
	var sq := await _listed(2)
	_check("list holds 2 entries (L09)", sq.order_list.size() == 2, "list %d" % sq.order_list.size())
	var goal0 := str(sq.goal)
	var r := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(5))
	var replaced := r == "" and sq.order_list.is_empty() and str(sq.goal) == goal0 and _aims(sq, 5)
	var sq2 := await _listed(2)
	var pre := sq2.order_list.size() == 2
	var s := await _order(OrderKinds.STOP, [sq2.id], "none", 0)
	var stopped := pre and s == "" and sq2.order_list.is_empty() and sq2.goal.is_empty() and _kind(sq2) == OrderKinds.STOP
	_check("L09", replaced and stopped, "replace: answer '%s', list %d, goal same %s; stop: list held %s, answer '%s', list %d, goal %s, standing %s" % [r, sq.order_list.size(), str(str(sq.goal) == goal0), str(pre), s, sq2.order_list.size(), str(sq2.goal), _kind(sq2)])
	_reset()


## L10: a goal sent append (or front) is set and leaves the standing order and the list alone; sent replace it clears them.
func _case_l10() -> void:
	var sq := await _listed(1)
	var order0 := str(sq.order)
	var list0 := str(sq.order_list)
	var p2 := Vector2i(_at() + Vector2(500.0, 0.0))
	var r1 := await _order(OrderKinds.DEFEND, [sq.id], "point", p2, {}, "append")
	var app_ok := r1 == "" and str(sq.goal.get("kind", "")) == OrderKinds.DEFEND and str(sq.goal.get("target", "")) == str(p2) and str(sq.order) == order0 and str(sq.order_list) == list0
	var p3 := Vector2i(_at() + Vector2(900.0, 0.0))
	var r2 := await _order(OrderKinds.DEFEND, [sq.id], "point", p3)
	var rep_ok := r2 == "" and str(sq.goal.get("target", "")) == str(p3) and sq.order.is_empty() and sq.order_list.is_empty()
	var sq2 := await _listed(1)
	var order1 := str(sq2.order)
	var list1 := str(sq2.order_list)
	var p4 := Vector2i(_at() + Vector2(1300.0, 0.0))
	var r3 := await _order(OrderKinds.DEFEND, [sq2.id], "point", p4, {}, "front")
	var front_ok := r3 == "" and str(sq2.goal.get("target", "")) == str(p4) and str(sq2.order) == order1 and str(sq2.order_list) == list1
	_check("L10", app_ok and rep_ok and front_ok, "append: answer '%s', goal %s, order kept %s, list kept %s; replace: answer '%s', order %s, list %d; front: answer '%s', goal %s, order kept %s, list kept %s" % [r1, str(sq.goal.get("target", "")), str(str(sq.order) == order0), str(str(sq.order_list) == list0), r2, str(sq.order), sq.order_list.size(), r3, str(sq2.goal.get("target", "")), str(str(sq2.order) == order1), str(str(sq2.order_list) == list1)])
	_reset()


## L11: SET_STANCE and SET_FORMATION in mode append apply at once and leave the list alone.
func _case_l11() -> void:
	var sq := await _listed(1)
	var list0 := str(sq.order_list)
	var order0 := str(sq.order)
	var fire0 := sq.fire_stance
	var form0 := sq.formation
	var a := await _order(OrderKinds.SET_STANCE, [sq.id], "none", 0, {"fire": 2}, "append")
	var fire_ok := a == "" and sq.fire_stance == 2 and fire0 != 2
	var b := await _order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, {"formation": 2}, "append")
	var form_ok := b == "" and sq.formation == 2 and form0 != 2
	_check("L11", fire_ok and form_ok and str(sq.order_list) == list0 and str(sq.order) == order0, "stance: answer '%s', fire %d (was %d); formation: answer '%s', formation %d (was %d); list kept %s, order kept %s" % [a, sq.fire_stance, fire0, b, sq.formation, form0, str(str(sq.order_list) == list0), str(str(sq.order) == order0)])
	_reset()


# --- L12, L13: the words and the log line ------------------------------------------------

## L12: DRONE in mode append is still unbuilt; an unknown mode is not valid; STOP and MERGE in append are refused Not in an order list.
func _case_l12() -> void:
	_reset()
	var sq := _spawn(0, "fighter", 3, _at())
	var host := _spawn(0, "fighter", 1, _at() + Vector2(0.0, 900.0))
	var donor := _spawn(0, "fighter", 1, _at() + Vector2(0.0, 1500.0))
	await _ticks(3)
	var drone := world.orders.submit(_mk(OrderKinds.DRONE, [], "none", 0, {"node": ""}, "append"))
	var odd := world.orders.submit(_mk(OrderKinds.MOVE, [sq.id], "point", _pt(0), {}, "sideways"))
	var stop := world.orders.submit(_mk(OrderKinds.STOP, [sq.id], "none", 0, {}, "append"))
	var merge := world.orders.submit(_mk(OrderKinds.MERGE, [donor.id], "squadron", host.id, {}, "append"))
	var ok := drone == T_UNBUILT and odd == T_VALUE and stop == T_NOT_LISTED and merge == T_NOT_LISTED and OrderKinds.reason_code(stop) == "value" and OrderKinds.reason_code(merge) == "value"
	_check("L12", ok, "drone '%s', unknown mode '%s', stop '%s', merge '%s'" % [drone, odd, stop, merge])
	_reset()


## L13: the log line of an order round-trips the mode and the settings entry and mass as whole numbers.
func _case_l13() -> void:
	var rows := [
		{"label": "move append", "o": _mk(OrderKinds.MOVE, [1], "point", Vector2i(100, 200), {}, "append"), "mode": "append", "settings": {}},
		{"label": "move front", "o": _mk(OrderKinds.MOVE, [1], "point", Vector2i(100, 200), {}, "front"), "mode": "front", "settings": {}},
		{"label": "stop entry", "o": _mk(OrderKinds.STOP, [1], "none", 0, {"entry": 2}), "mode": "replace", "settings": {"entry": 2}},
		{"label": "push mass", "o": _mk(OrderKinds.PUSH_LANE, [1], "lane", "top", {"mass": 1}), "mode": "replace", "settings": {"mass": 1}},
	]
	var ok := true
	var detail := ""
	for row: Dictionary in rows:
		var back := Order.from_line(Order.to_line(row["o"], "ok"))
		var settings: Dictionary = back.get("settings", {})
		var want: Dictionary = row["settings"]
		var whole := true
		for key: String in want:
			whole = whole and settings.has(key) and typeof(settings[key]) == TYPE_INT
		var row_ok: bool = str(back.get("mode", "")) == str(row["mode"]) and settings == want and whole
		ok = ok and row_ok
		if not row_ok:
			detail += " %s: mode '%s', settings %s;" % [str(row["label"]), str(back.get("mode", "")), str(settings)]
	_check("L13", ok, detail)


# --- L14 to L16: removal ----------------------------------------------------------------

## L14: Stop with entry 2 removes the second waiting order; the standing order and the goal stay.
func _case_l14() -> void:
	var sq := await _listed(2)
	var pre := sq.order_list.size() == 2
	_check("list holds 2 entries (L14)", pre, "list %d" % sq.order_list.size())
	var goal0 := str(sq.goal)
	var r := await _order(OrderKinds.STOP, [sq.id], "none", 0, {"entry": 2})
	_check("L14", pre and r == "" and _list_targets(sq) == [str(_pt(1))] and _kind(sq) == OrderKinds.MOVE and _aims(sq, 0) and str(sq.goal) == goal0, "answer '%s', list %s, standing %s, goal same %s" % [r, str(_list_targets(sq)), str(sq.order), str(str(sq.goal) == goal0)])
	_reset()


## L15: Stop with entry 0 drops the running order and starts the next entry; the goal stays.
func _case_l15() -> void:
	var sq := await _listed(2)
	var pre := sq.order_list.size() == 2
	_check("list holds 2 entries (L15)", pre, "list %d" % sq.order_list.size())
	var goal0 := str(sq.goal)
	var r := await _order(OrderKinds.STOP, [sq.id], "none", 0, {"entry": 0})
	_check("L15", pre and r == "" and _kind(sq) == OrderKinds.MOVE and _aims(sq, 1) and _list_targets(sq) == [str(_pt(2))] and str(sq.goal) == goal0, "answer '%s', standing %s, list %s, goal same %s" % [r, str(sq.order), str(_list_targets(sq)), str(str(sq.goal) == goal0)])
	_reset()


## L16: Stop with an entry above the list's size is refused as not valid and the list is unchanged.
func _case_l16() -> void:
	var sq := await _listed(2)
	var list0 := str(sq.order_list)
	var order0 := str(sq.order)
	var a := await _order(OrderKinds.STOP, [sq.id], "none", 0, {"entry": 3})
	var b := await _order(OrderKinds.STOP, [sq.id], "none", 0, {"entry": _cap() + 1})
	_check("L16", sq.order_list.size() == 2 and a == T_VALUE and b == T_VALUE and str(sq.order_list) == list0 and str(sq.order) == order0, "entry 3: '%s', entry cap+1: '%s', list %d, list kept %s, order kept %s" % [a, b, sq.order_list.size(), str(str(sq.order_list) == list0), str(str(sq.order) == order0)])
	_reset()


# --- L17: the list and a retreat --------------------------------------------------------

## L17: a Retreat sent replace clears the list and keeps the goal; an order appended while the squadron is inside is kept and runs
## after the launch; a Cancel retreat starts the entry at once.
func _case_l17() -> void:
	# First half: replace clears the list, the goal stays.
	var sq := await _listed(2)
	_check("list holds 2 entries (L17)", sq.order_list.size() == 2, "list %d" % sq.order_list.size())
	var goal0 := str(sq.goal)
	var r := await _retreat(sq)
	var first_ok := r == "" and _kind(sq) == OrderKinds.RETREAT and sq.order_list.is_empty() and str(sq.goal) == goal0
	# Second half: docked inside, an order appended is kept and carried out after the launch.
	var sq2 := _fresh()
	var goal2 := str(sq2.goal)
	await _ticks(5)
	await _retreat(sq2)
	_dock_now(sq2, 3)
	await _wait_docked(sq2)
	var inside := _aboard(sq2) == 3 and sq2.member_uids.is_empty()
	var a := await _order(OrderKinds.MOVE, [sq2.id], "point", _pt(1), {}, "append")
	var kept := a == "" and sq2.order_list.size() == 1
	var waited := await _wait(func() -> bool: return sq2.member_uids.size() == 3, 5)
	await _wait(func() -> bool: return _aims(sq2, 1), 5, 600)
	_took("L17", waited)
	var second_ok := inside and kept and waited >= 0 and _kind(sq2) == OrderKinds.MOVE and _aims(sq2, 1) and sq2.order_list.is_empty() and str(sq2.goal) == goal2
	# Third: a Cancel retreat of a flying squadron starts the appended entry at once.
	var sq3 := _fresh()
	await _ticks(5)
	await _retreat(sq3)
	await _ticks(20)
	var b := await _order(OrderKinds.MOVE, [sq3.id], "point", _pt(1), {}, "append")
	var c := await _retreat(sq3, {"cancel": 1})
	await _ticks(3 * SquadronRules.THINK_EVERY)
	var third_ok := b == "" and c == "" and sq3.order_list.is_empty() and _kind(sq3) == OrderKinds.MOVE and _aims(sq3, 1)
	_check("L17", first_ok and second_ok and third_ok, "replace: answer '%s', standing %s, list %d; inside: inside %s, answer '%s', kept %s, launched after %d, standing %s, list %d; cancel: append '%s', cancel '%s', list %d, standing %s" % [r, _kind(sq), sq.order_list.size(), str(inside), a, str(kept), waited, _kind(sq2), sq2.order_list.size(), b, c, sq3.order_list.size(), _kind(sq3)])
	_reset()


# --- L18 to L22: the mass orders --------------------------------------------------------

## L18: Full Retreat's set holds only the squadron that flies free; a docked record, one under Retreat, a capital ship under Retreat and a
## launching new build are left out; the second press sends one Retreat order with the mass setting for that squadron.
func _case_l18() -> void:
	if not _rso_has("mass_set") or not _rso_has("mass_press"):
		_skip("L18", "RtsSquadOrders.mass_set and mass_press exist")
		return
	_reset()
	var flying := _spawn(0, "fighter", 3, _at())
	_set_goal(flying, OrderKinds.DEFEND, "point", Vector2i(_at()))
	var homing := _spawn(0, "fighter", 3, _at() + Vector2(0.0, 900.0))
	var docked := _spawn(0, "fighter", 3, _at() + Vector2(0.0, 1800.0))
	var capital := _spawn(0, "destroyer", 1, _at() + Vector2(0.0, 2700.0))
	var launching := Squad.new()
	launching.id = world.registry.next_uid()
	launching.team = 0
	launching.owner_seat = Rules.ADMIRAL_SEAT
	launching.kind = "squadron"
	launching.hull_id = "fighter"
	launching.max_members = 3
	launching.state = 6
	launching.brain = SquadronRules.BRAIN_SQUAD
	launching.created_tick = world.tick_count
	world.squads[launching.id] = launching
	await _ticks(5)
	await _retreat(homing)
	await _retreat(capital)
	await _retreat(docked)
	_dock_now(docked, 3)
	await _wait_docked(docked)
	var ov := _overlay()
	var got := _mass_ids(ov, "retreat")
	var set_ok := got == [flying.id]
	var before := _submitted("RETREAT")
	_press_twice(ov, "retreat", 100000, 500)
	var sent := _submitted("RETREAT") - before
	var last := world.orders.last_submitted
	await _ticks(3)
	var order_ok := sent == 1 and str(last.get("kind", "")) == OrderKinds.RETREAT and (last.get("subjects", []) as Array) == [flying.id] and int((last.get("settings", {}) as Dictionary).get("mass", 0)) == 1 and str(last.get("mode", "")) == "replace"
	_check("L18", set_ok and order_ok and _kind(flying) == OrderKinds.RETREAT, "set %s (wanted [%d]), orders sent %d, last %s, standing %s" % [str(got), flying.id, sent, str(last), _kind(flying)])
	ov.free()
	_reset()


## L19: Full Assault sends one PUSH_LANE order for each lane that has a squadron, each squadron on the lane nearest its centre, never more than 3.
func _case_l19() -> void:
	if not _rso_has("mass_set") or not _rso_has("mass_press"):
		_skip("L19", "RtsSquadOrders.mass_set and mass_press exist")
		return
	_reset()
	var squads: Array[Squad] = []
	for lane: String in MapLayout.LANE_ORDER:
		squads.append(_spawn(0, "fighter", 3, GoalPoints.lane_anchor(world, 0, lane)))
	squads.append(_spawn(0, "fighter", 3, GoalPoints.lane_anchor(world, 0, MapLayout.LANE_ORDER[0]) + Vector2(400.0, 0.0)))
	for sq in squads:
		_set_goal(sq, OrderKinds.DEFEND, "point", Vector2i(_at()))
	await _ticks(3)
	var want: Array = []
	for sq in squads:
		var centre := RtsSelect.centre_of(world, sq)
		var best := ""
		var best_d := INF
		for lane: String in MapLayout.LANE_ORDER:
			var d := centre.distance_to(GoalPoints.lane_anchor(world, 0, lane))
			if d < best_d:
				best_d = d
				best = lane
		want.append(best)
	var lanes_used: Array = []
	for lane: String in want:
		if not lanes_used.has(lane):
			lanes_used.append(lane)
	var ov := _overlay()
	var before := _submitted("PUSH_LANE")
	_press_twice(ov, "assault", 100000, 500)
	var sent := _submitted("PUSH_LANE") - before
	await _ticks(3)
	var goals_ok := true
	var got: Array = []
	for i in squads.size():
		got.append(str(squads[i].goal.get("target", "")))
		goals_ok = goals_ok and str(squads[i].goal.get("kind", "")) == OrderKinds.PUSH_LANE and str(squads[i].goal.get("target", "")) == str(want[i])
	_check("L19", sent == lanes_used.size() and sent <= 3 and sent >= 1 and goals_ok, "orders sent %d (wanted %d), lanes wanted %s, got %s" % [sent, lanes_used.size(), str(want), str(got)])
	ov.free()
	_reset()


## L20: Rally sends one Move to the live waypoint, else to the mothership's rally point, for every squadron in the field.
func _case_l20() -> void:
	if not _rso_has("mass_set") or not _rso_has("mass_press"):
		_skip("L20", "RtsSquadOrders.mass_set and mass_press exist")
		return
	_reset()
	var a := _spawn(0, "fighter", 3, _at())
	var b := _spawn(0, "fighter", 3, _at() + Vector2(0.0, 900.0))
	await _ticks(3)
	var wp := _ms0() + Vector2(AT_DIST + 4000.0, 2500.0)
	world.teams[0].set_waypoint(wp, true)
	var ov := _overlay()
	var before := _submitted("MOVE")
	_press_twice(ov, "rally", 100000, 500)
	var sent_a := _submitted("MOVE") - before
	await _ticks(3)
	var want_a := Vector2i(Order.point(wp))
	var wp_ok := sent_a == 1 and _kind(a) == OrderKinds.MOVE and _kind(b) == OrderKinds.MOVE and Vector2i(a.order["target"]) == want_a and Vector2i(b.order["target"]) == want_a
	world.teams[0].waypoint = Vector2.INF
	var before2 := _submitted("MOVE")
	_press_twice(ov, "rally", 200000, 500)
	var sent_b := _submitted("MOVE") - before2
	await _ticks(3)
	var want_b := _prod(0).rally_point("mothership", 0, 0)
	var ms_ok := sent_b == 1 and _kind(a) == OrderKinds.MOVE and Vector2i(a.order["target"]) == want_b and Vector2i(b.order["target"]) == want_b
	_check("L20", wp_ok and ms_ok, "waypoint: orders %d, targets %s and %s (wanted %s); rally point: orders %d, targets %s and %s (wanted %s)" % [sent_a, str(a.order.get("target", "")), str(b.order.get("target", "")), str(want_a), sent_b, str(a.order.get("target", "")), str(b.order.get("target", "")), str(want_b)])
	ov.free()
	_reset()


## L21: a squadron that docked after the order was sent and before it was carried out is skipped and the rest take the order; with none left
## the order is refused No squadron can take that.
func _case_l21() -> void:
	_reset()
	var a := _spawn(0, "fighter", 3, _at())
	var b := _spawn(0, "fighter", 3, _at() + Vector2(0.0, 900.0))
	_set_goal(a, OrderKinds.DEFEND, "point", Vector2i(_at()))
	_set_goal(b, OrderKinds.DEFEND, "point", Vector2i(_at() + Vector2(0.0, 900.0)))
	await _ticks(5)
	var r := world.orders.submit(_mk(OrderKinds.RETREAT, [a.id, b.id], "none", 0, {"mass": 1}))
	# The second squadron docks after the submit and before the tick that carries the order out.
	_dock_now(b, 3)
	await _ticks(3)
	var applied := r == "" and _kind(a) == OrderKinds.RETREAT and _kind(b) != OrderKinds.RETREAT
	var none := world.orders.submit(_mk(OrderKinds.RETREAT, [b.id], "none", 0, {"mass": 1}))
	await _ticks(2)
	_check("L21", applied and none == T_NONE_JOIN and OrderKinds.reason_code(none) == "gone", "submit '%s', first standing %s, second standing %s, none left '%s' (code %s)" % [r, _kind(a), _kind(b), none, OrderKinds.reason_code(none)])
	_reset()


## L22: the first press arms and sends nothing; the second press within the window sends one order; Esc (mass_disarm) and the time disarm.
func _case_l22() -> void:
	if not _rso_has("mass_press") or not _rso_has("mass_disarm") or _arm_s() <= 0.0:
		_skip("L22", "RtsSquadOrders.mass_press, mass_disarm and MASS_ARM_S exist")
		return
	_reset()
	var a := _spawn(0, "fighter", 3, _at())
	var b := _spawn(0, "fighter", 3, _at() + Vector2(0.0, 900.0))
	await _ticks(3)
	var window := int(_arm_s() * 1000.0)
	var ov := _overlay()
	var moves := _submitted("MOVE")
	var pushes := _submitted("PUSH_LANE")
	# The first press arms and says what will happen.
	var text := str(RSO.mass_press(ov, "rally", 100000))
	var first_ok := _submitted("MOVE") == moves and text.contains("Press again")
	# Another press of a different one only arms that one.
	RSO.mass_press(ov, "assault", 100050)
	var cross_ok := _submitted("MOVE") == moves and _submitted("PUSH_LANE") == pushes
	# Esc disarms: the next press of the first one arms again and sends nothing.
	RSO.mass_disarm(ov)
	RSO.mass_press(ov, "rally", 100100)
	var esc_ok := _submitted("MOVE") == moves
	# The time disarms: a second press after the window arms again and sends nothing.
	RSO.mass_press(ov, "rally", 100100 + window + 1)
	var late_ok := _submitted("MOVE") == moves
	# A second press exactly at the end of the window sends one order.
	RSO.mass_press(ov, "rally", 300000)
	RSO.mass_press(ov, "rally", 300000 + window)
	var sent := _submitted("MOVE") - moves
	await _ticks(3)
	_check("L22", first_ok and cross_ok and esc_ok and late_ok and sent == 1 and _kind(a) == OrderKinds.MOVE and _kind(b) == OrderKinds.MOVE, "first press: sent nothing %s (text '%s'); cross press sent nothing %s; after Esc sent nothing %s; after the window sent nothing %s; second press in time sent %d, standing %s and %s" % [str(first_ok), text, str(cross_ok), str(esc_ok), str(late_ok), sent, _kind(a), _kind(b)])
	ov.free()
	_reset()


# --- L23 to L25: the three faults of the first read ---------------------------------------

## L23: an order appended behind a standing Stop becomes the standing order at once (a Stop never ends by itself), a second append goes
## behind it, and the same holds for a squadron that stands under a Stop because its Attack ended with no goal. The case claims the
## kind and the aim of the standing order only: it does not claim that the squadron has moved.
func _case_l23() -> void:
	# (1) A Stop stands, a Move is appended: it stands at once and the list stays empty.
	var sq := _fresh()
	await _ticks(5)
	await _order(OrderKinds.STOP, [sq.id])
	var stop_stands := _kind(sq) == OrderKinds.STOP
	var a1 := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0), {}, "append")
	await _ticks(3 * SquadronRules.THINK_EVERY)
	var kind1 := _kind(sq)
	var list1 := sq.order_list.size()
	var first_ok := stop_stands and a1 == "" and kind1 == OrderKinds.MOVE and _aims(sq, 0) and list1 == 0
	# (2) A second append goes behind that Move.
	var a2 := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(1), {}, "append")
	var second_ok := a2 == "" and _aims(sq, 0) and _list_targets(sq) == [str(_pt(1))]
	var list2 := str(_list_targets(sq))
	# (3) No goal: an Attack that ended gives a Stop, and a Move appended behind it stands at once.
	_reset()
	var sq3 := _spawn(0, "fighter", 3, _at())
	var foe3 := _enemy(_at() + Vector2(0.0, 5000.0))
	await _ticks(5)
	var a3 := await _order(OrderKinds.ATTACK, [sq3.id], "unit", foe3.uid)
	world.combat.kill_silently(foe3)
	var stopped := await _wait(func() -> bool: return _kind(sq3) == OrderKinds.STOP, 5, 900)
	var a4 := await _order(OrderKinds.MOVE, [sq3.id], "point", _pt(0), {}, "append")
	await _ticks(3 * SquadronRules.THINK_EVERY)
	var kind3 := _kind(sq3)
	var list3 := sq3.order_list.size()
	var third_ok := a3 == "" and stopped >= 0 and a4 == "" and kind3 == OrderKinds.MOVE and _aims(sq3, 0) and list3 == 0
	_check("L23", first_ok and second_ok and third_ok, "after a Stop: stop stood %s, answer '%s', standing %s, list %d; second append: answer '%s', list %s; after an ended Attack: attack '%s', stop after %d, answer '%s', standing %s, list %d" % [str(stop_stands), a1, kind1, list1, a2, list2, a3, stopped, a4, kind3, list3])
	_reset()


## L24: the line of an Attack entry follows the enemy while the team sees it and gives no point (Vector2.INF, for the entry and for its
## mark) once the team has lost sight of it.
func _case_l24() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0))
	var foe := _enemy(_at() + Vector2(0.0, 5000.0))
	var a := await _order(OrderKinds.ATTACK, [sq.id], "unit", foe.uid, {}, "append")
	var listed := a == "" and sq.order_list.size() == 1
	var seen_p := Vector2.INF
	var hidden_p := Vector2.ZERO
	var mark_n := -1
	var mark_p := Vector2.ZERO
	var foe_at := foe.global_position
	if listed:
		var entry: Dictionary = sq.order_list[0]
		# No await between the lines: the case's own tick would set the bit again.
		foe.visible_mask |= 1
		seen_p = OrderLines.point_of(world, sq, entry)
		foe.visible_mask &= ~1
		hidden_p = OrderLines.point_of(world, sq, entry)
		var ms := OrderLines.marks(world, sq)
		if ms.size() >= 2:
			mark_n = int((ms[1] as Dictionary)["n"])
			mark_p = (ms[1] as Dictionary)["p"]
		foe.visible_mask |= 1
	var fog_free := not FogOff.is_on()
	_check("L24", listed and fog_free and seen_p == foe_at and hidden_p == Vector2.INF and mark_n == 1 and mark_p == Vector2.INF, "answer '%s', list %d, fog on as in play %s; seen: point %s (enemy at %s); unseen: point %s, mark %d point %s" % [a, sq.order_list.size(), str(fog_free), str(seen_p), str(foe_at), str(hidden_p), mark_n, str(mark_p)])
	_reset()


## L25: a stance, a formation, a Position pick, a mass order and a Cancel retreat each use up a pending Then or First: the overlay's
## next mode is "replace" after each of them. The detail names the ones that stayed armed.
func _case_l25() -> void:
	for fn: String in ["cycle_stance", "cycle_formation", "set_position", "mass_press", "cancel_retreat"]:
		if not _rso_has(fn):
			_skip("L25", "RtsSquadOrders.%s exists" % fn)
			return
	var sq := _fresh()
	await _ticks(5)
	var ov := _overlay()
	ov.sel_squads.append(sq.id)
	var armed: Array = []
	ov.next_mode = "append"
	RSO.cycle_stance(ov)
	if ov.next_mode != "replace":
		armed.append("stance")
	ov.next_mode = "front"
	RSO.cycle_formation(ov)
	if ov.next_mode != "replace":
		armed.append("formation")
	ov.next_mode = "append"
	RSO.set_position(ov, 2)
	if ov.next_mode != "replace":
		armed.append("position")
	# The first press of a mass order only arms; the mode is read after the second press, which sends.
	ov.next_mode = "front"
	_press_twice(ov, "rally", 100000, 500)
	if ov.next_mode != "replace":
		armed.append("mass order")
	await _ticks(3)
	# A second squadron flies home under a Retreat; the Cancel retreat cell is pressed for it.
	var sq2 := _spawn(0, "fighter", 3, _at() + Vector2(0.0, 900.0))
	_set_goal(sq2, OrderKinds.DEFEND, "point", Vector2i(_at() + Vector2(0.0, 900.0)))
	await _ticks(5)
	await _retreat(sq2)
	await _ticks(20)
	ov.sel_squads.clear()
	ov.sel_squads.append(sq2.id)
	var retreating := _kind(sq2) == OrderKinds.RETREAT
	ov.next_mode = "append"
	RSO.cancel_retreat(ov)
	if ov.next_mode != "replace":
		armed.append("cancel retreat")
	_check("L25", armed.is_empty() and retreating, "stayed armed: %s; second squadron under Retreat before the cancel: %s" % [str(armed), str(retreating)])
	ov.free()
	_reset()


## L26: after a Cancel retreat the first order lined up during the retreat starts at once; the second waits behind it.
func _case_l26() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	await _ticks(20)
	var a := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(1), {}, "append")
	var b := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(2), {}, "append")
	var c := await _retreat(sq, {"cancel": 1})
	await _ticks(2 * SquadronRules.THINK_EVERY)
	var ok := a == "" and b == "" and c == "" and _kind(sq) == OrderKinds.MOVE and _aims(sq, 1) and _list_targets(sq) == [str(_pt(2))]
	_check("L26", ok, "answers '%s', '%s', cancel '%s'; standing %s, aims at point 1 %s, list %s" % [a, b, c, _kind(sq), str(_aims(sq, 1)), str(_list_targets(sq))])
	_reset()


## L27: a capital ship under a Retreat that reaches its berth starts the first order lined up behind the Retreat; the Retreat ends there.
func _case_l27() -> void:
	var sq := _fresh("destroyer", 1)
	var spot0 := Vector2(Arrivals.warp_spot(world, world.mothership(0), "destroyer"))
	await _ticks(5)
	var r := await _retreat(sq)
	var b := await _order(OrderKinds.MOVE, [sq.id], "point", _pt(0), {}, "append")
	var waited := await _wait(func() -> bool: return not _ships(sq).is_empty() and _ships(sq)[0].global_position.distance_to(spot0) <= SquadronRules.MOVE_END, 60, BUDGET)
	await _ticks(3 * SquadronRules.THINK_EVERY)
	var ok := r == "" and b == "" and waited >= 0 and _kind(sq) == OrderKinds.MOVE and _aims(sq, 0) and sq.order_list.is_empty()
	_check("L27", ok, "answers '%s', '%s'; at the spot after %d ticks (the ship is %.0f from it); then standing %s, aims at point 0 %s, list %d" % [r, b, waited, (-1.0 if _ships(sq).is_empty() else _ships(sq)[0].global_position.distance_to(spot0)), _kind(sq), str(_aims(sq, 0)), sq.order_list.size()])
	_reset()

extends Node
## WHAT THIS IS: the check of the retreat, the dock, the refit and the relaunch of a bought squadron (RT13 part A): the Retreat
## order, the trip home, docking at the mothership, the missing ships rebuilt as a build-list item, the early launch (cancel the
## item, get the ore back), the relaunch with the record's goal, the capital ship that holds beside the mothership, the cancel
## of a retreat, the refusals, the alert rule and the escort give-up clock. One case for each label of LABELS.
##
## HOW IT WORKS: it runs in a small match (no waves, no computer pilots, no income), buys squadrons for team 0 the way
## squad_check does (Production.spawn_now), puts them 6,000 units from the mothership and lets the world tick (one physics frame is
## one tick). Enemies of a case are bought for team 1 and made inert. A case that wants a dock without the trip puts ships aboard
## with the dock's own function (DockRefit.dock_ship) and says so. The test names nothing this build added except through
## load() behind ResourceLoader.exists, get_script_constant_map(), get_script_method_list() and Object.get(), so on the base
## commit it prints a FAIL line for every case (the class DockRefit does not exist) and never fails to parse. A case counts
## as skipped when it needs something the build lacks; when the build is present and any case was skipped the check prints
## FAIL "no case is skipped". Each case prints "dock_check: PASS <label>" or "dock_check: FAIL <label>: <what>"; the last
## lines are "dock_check: <n> checks, <k> failures" and, only when k is 0, "dock_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=dock_check
##
## WHO USES IT: main.gd loads it for --test=dock_check; the lead's check list runs it.

## The labels of the cases, by case number (the probes name them).
const LABELS := {
	"D01": "dock: a Retreat order puts the squadron in state 3 with RETREAT standing and its goal kept",
	"D02": "dock: each ship inside the dock radius docks: member_uids shrink, aboard grows, the crew reads docked, the ship is gone",
	"D03": "dock: the fleet places used are the same before, during and after the dock",
	"D04": "dock: with every ship aboard the record is state 4, not gone, and takes a new order",
	"D05": "refit: one missing ship makes one refit item with the unit price and 400 ticks",
	"D06": "refit: starting it pays the price, reserves one place and shows state 5",
	"D07": "refit: done, the same record comes out whole with its goal, stances, formation and rally, the RETREAT cleared",
	"D08": "refit: with the ore short it waits for ore and reserves nothing",
	"D09": "refit: Launch now refunds in full, keeps the record and the survivors launch after the minimum stay",
	"D10": "dock: a whole squadron stays inside exactly the minimum stay and launches with no refit item",
	"D11": "dock: a ship shot on the way gives its place back and the refit counts it; all dead, the record is gone",
	"D12": "dock: with the mothership down the ships hold, dock when it is back and launch only when it can",
	"D13": "dock: a mothership that moved 3000 on the way is still reached",
	"D14": "capital: a Retreat flies it to the spot beside the mothership and holds, never docked",
	"D15": "dock: a frigate docks, makes no refit item and launches after the minimum stay",
	"D16": "inside: an order given to a docked squadron is kept and carried out after the launch",
	"D17": "cancel: Cancel retreat clears the RETREAT of a squadron with none aboard and the goal runs; it is refused with ships aboard and when not retreating",
	"D18": "refusals: Retreat to a docked squadron says Already docked; with no mothership No mothership to dock at",
	"D19": "alert: the last flying ship dying while others are aboard raises no squadron lost",
	"D20": "retreat fire: the fire stance is left as set, shots land under stances 0 and 1 and none under 2, and an enemy beside the route never stops the trip",
	"D21": "refit: an item over a full build list is still made, outside the depth of five",
	"D22": "refit: a hull on repeat never requeues a finished refit",
	"D23": "words: RETREAT is a bought kind, applies next, takes target none and the settings cancel 0 or 1, and every new text maps to a code",
	"D24": "escort: after a relaunch the 20 second give-up clock waits for the first approach",
	"D25": "refit: a held finished refit keeps the squadron inside and nothing relaunches it",
	"D26": "inside: with some ships aboard and some still out every order but a stance or a formation is refused Already docked and the retreat goes on",
	"D27": "dock: the last ship in space dying while others are aboard completes the dock: state 4, a refit item for the dead ship",
	"D28": "pull-back: a human Admiral's squadron of 3 that lost one ship (2 living) fights on: no Retreat stands",
	"D29": "pull-back: a human Admiral's squadron down to its last ship (peak 3) gets a standing Retreat by itself, its goal kept, the note read, one squadron_retreating event",
	"D30": "pull-back: the squadron that pulled back docks, the refit item is made for the 2 missing ships and it launches with 3 and its goal",
	"D31": "pull-back: Cancel retreat after the automatic Retreat is accepted and the squadron is not sent home again (the hold)",
	"D32": "pull-back: a computer Admiral's squadron down to its last ship gets no Retreat from this rule",
	"D33": "pull-back: a squadron of one big ship (max_members 1) is not covered",
	"D34": "pull-back: a squadron with a ship aboard, or one already under a Retreat, gets no second squadron_retreating event",
	"D35": "pull-back: a squadron of 3 under a Move with an order waiting is left as it is",
	"D36": "pull-back: a fresh one-ship purchase on a human team does not retreat, dock or refit (the peak is 1)",
	"D37": "pull-back: Launch now at one ship does not send the survivor home again (no second dock)",
	"D38": "pull-back: a manual Retreat at 2 ships then a loss to 1 and Cancel retreat: the squadron is not sent home again",
	"D39": "pull-back (known limit): a deputy's Move after the automatic Retreat reads as a cancel: the Move stands and the hold is set",
}
## The most ticks a case waits for a dock, a launch or a refit.
const BUDGET := 6000
## How far from the mothership a case's squadron starts (world units).
const AT_DIST := 6000.0

## One tick, in seconds.
const DT := 1.0 / 60.0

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
## DockRefit (null on the base commit).
var DR: Variant = null
## RtsHulls, for the constants this build adds.
var RH: Variant = null
## The labels of the cases that were skipped because the build lacks something.
var _skipped: Array = []
## The result of the first half of D11 (a ship shot on the way), kept for the second half.
var _d11a := false
## How many of the pull-back cases D29, D30, D31 and D39 found the rule's note (auto true) while the Retreat stood.
var _reached := 0
## The event cursor a pull-back case took just before it took ships out.
var _cur := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	# No income: the treasury of a case changes only by what the case does.
	for t in 2:
		world.teams[t].income_mult = 0.0
	DR = _cls("rts/dock_refit")
	RH = load("res://scripts/data/rts_hulls.gd")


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
	if DR == null:
		for key: String in LABELS:
			if key != "D23":
				_skip(key, "DockRefit exists")
		# The words case reads only tables the base has, so it fails by assertion.
		await _case_words()
	else:
		await _case_d01_to_d04()
		await _case_d05_d11a()
		await _case_d06()
		await _case_d07()
		await _case_d08()
		await _case_d09()
		await _case_d10()
		await _case_d11b()
		await _case_d12()
		await _case_d13()
		await _case_d14()
		await _case_d15()
		await _case_d16()
		await _case_d17()
		await _case_d18()
		await _case_d19()
		await _case_d20()
		await _case_d21()
		await _case_d22()
		await _case_words()
		await _case_d24()
		await _case_d25()
		await _case_d26()
		await _case_d27()
		await _case_r1()
		await _case_r2()
		await _case_r3()
		await _case_r4()
		await _case_r5()
		await _case_r7()
		await _case_r8()
		await _case_r9()
		await _case_r11()
		await _case_r12()
		await _case_r13()
		await _case_r14()
		_check("no case is skipped", _skipped.is_empty(), "skipped: %s" % str(_skipped))
	_reset()
	# The REACHED counter: how many of the four cases that read the note saw it (auto true) while the Retreat stood.
	print("dock_check REACHED auto_retreat: %d of 4" % _reached)
	print("dock_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("dock_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Print one PASS or FAIL line for the case `key` (a key of LABELS) or for a free label.
func _check(key: String, ok: bool, detail: String = "") -> void:
	var name := str(LABELS.get(key, key))
	checks += 1
	if ok:
		print("dock_check: PASS %s" % name)
	else:
		fails += 1
		print("dock_check: FAIL %s: %s" % [name, detail])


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
	var ms := world.mothership(0)
	if ms != null:
		ms.failure_t = 0.0


## Buy `count` ships of `hull` for team `team` now, stand them round `at` (a line, 150 apart), at rest, and return the record.
func _spawn(team: int, hull: String, count: int, at: Vector2) -> Squad:
	var it := _prod(team).spawn_now(hull, count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	var ships := _ships(sq)
	for i in ships.size():
		var s := ships[i]
		s.global_position = at + Vector2(0.0, float(i - 1) * 150.0)
		s.velocity = Vector2.ZERO
		s.rotation = 0.0
	sq.rally = Vector2i(at)
	return sq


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


## Send an order from the Admiral's seat of team 0 and let it apply. Returns the refusal text ("" for none).
func _order(kind: String, ids: Array, target_kind: String = "none", target: Variant = 0, settings: Dictionary = {}) -> String:
	var r := world.orders.submit(Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, settings, ids, target_kind, target))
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


## The ships of `sq` aboard (0 when the build has no such field).
func _aboard(sq: Squad) -> int:
	var v: Variant = sq.get("aboard")
	return int(v) if v != null else 0


## The id of the refit item of `sq` ("" for none).
func _refit_id(sq: Squad) -> String:
	var v: Variant = sq.get("refit_item")
	return str(v) if v != null else ""


## The refit item of record `sq` in team 0's build list, or an empty Dictionary.
func _refit_item(sq: Squad) -> Dictionary:
	for it: Dictionary in _prod(0).items:
		if bool(it.get("refit", false)) and int(it["squad"]) == sq.id:
			return it
	return {}


## The constants of the script scripts/<name>.gd (an empty Dictionary when it is not there).
func _consts(name: String) -> Dictionary:
	var s: Variant = _cls(name)
	return (s as Script).get_script_constant_map() if s != null else {}


## An integer constant this build added to RtsHulls (-1 when it has none).
func _k(name: String) -> int:
	var m: Dictionary = RH.get_script_constant_map()
	return int(m[name]) if m.has(name) else -1


## The refit price of `missing` ships of `hull`, from the unit price and the share (as the build states it).
func _price_for(hull: String, missing: int) -> int:
	return roundi(float(RtsHulls.unit_price(hull) * missing) * float(_k("REFIT_PRICE_SHARE")) / 100.0)


## The refit ticks of `missing` ships of `hull`, from the build time and the share (whole-number division).
func _ticks_for(hull: String, missing: int) -> int:
	return int(float(RtsHulls.build_ticks(hull) * missing * _k("REFIT_TICKS_SHARE")) / float(RtsHulls.max_count(hull) * 100))


## The minimum stay in ticks.
func _stay() -> int:
	return _k("DOCK_TURNAROUND_TICKS")


## Put the first `n` ships of `sq` aboard at once with the dock's own function (the trip is not flown).
func _dock_now(sq: Squad, n: int) -> void:
	var ships := _ships(sq)
	for i in mini(n, ships.size()):
		DR.dock_ship(world, sq, ships[i])


## Wait (in steps of `step` ticks) until `cond` holds; returns the ticks waited or -1 after `limit`.
func _wait(cond: Callable, step: int = 60, limit: int = BUDGET) -> int:
	var n := 0
	while n <= limit:
		if bool(cond.call()):
			return n
		await _ticks(step)
		n += step
	return -1


## Wait until every ship of `sq` is aboard or lost and the dock is complete (the record has `docked_at`).
func _wait_docked(sq: Squad, step: int = 1) -> int:
	return await _wait(func() -> bool: return sq.engine.has("docked_at"), step)


## Write the ticks a case took on the log (the lead reads them).
func _took(key: String, n: int) -> void:
	print("dock_check: TICKS %s %d" % [key, n])


## The live alerts of kind squadron_lost of team 0.
func _lost_alerts() -> int:
	return (world.alerts[0] as AlertList).live(world.tick_count).filter(func(a: Dictionary) -> bool: return a["kind"] == "squadron_lost").size()


## The event records of `kind` of team 0 from the running index `cursor`.
func _events_since(cursor: int, kind: String) -> Array:
	return world.events_rts.read_from(0, cursor).filter(func(e: Dictionary) -> bool: return str(e["kind"]) == kind)


## Has unit `u` been hurt at all, or destroyed (hull and shields under 100 percent)?
func _touched(u: Variant) -> bool:
	return not is_instance_valid(u) or not (u as Unit).alive or (u as Unit).total_frac() < 1.0


# --- D01 to D04: the trip and the dock ---------------------------------------------------

## A Fighter squadron of 3 flies home from 6,000 away (D01), docks ship by ship (D02), keeps its places (D03), and with every ship
## aboard is a docked record that takes an order and is not selectable (D04).
func _case_d01_to_d04() -> void:
	var sq := _fresh()
	var goal0 := str(sq.goal)
	var uids := sq.member_uids.duplicate()
	var cap := _prod(0).capacity
	var used0 := cap.used()
	await _ticks(5)
	var r := await _retreat(sq)
	await _ticks(20)
	_check("D01", r == "" and sq.state == 3 and str(sq.order.get("kind", "")) == "RETREAT" and str(sq.goal) == goal0, "answer '%s', state %d, order %s, goal same %s" % [r, sq.state, str(sq.order.get("kind", "")), str(str(sq.goal) == goal0)])
	var sum_ok := true
	var used_ok := cap.used() == used0
	var waited := 0
	while waited < BUDGET and _aboard(sq) < 3:
		if sq.member_uids.size() + _aboard(sq) != 3:
			sum_ok = false
		if cap.used() != used0:
			used_ok = false
		await _ticks(1)
		waited += 1
	_took("D02", waited)
	var all_docked := true
	var crews := 0
	for p: PilotProfile in world.profiles:
		if p.is_crew and p.squad_id == sq.id:
			crews += 1
			all_docked = all_docked and p.state == "docked"
	var gone := true
	for uid: int in uids:
		var u: Variant = world.by_uid.get(uid)
		gone = gone and (u == null or not is_instance_valid(u) or not (u as Unit).alive)
	_check("D02", _aboard(sq) == 3 and sum_ok and crews == 3 and all_docked and gone, "aboard %d, sum ok %s, crews %d, docked %s, ships gone %s, waited %d" % [_aboard(sq), str(sum_ok), crews, str(all_docked), str(gone), waited])
	_check("D03", used_ok and cap.used() == used0 and used0 == 3, "used before %d, after %d, same all along %s" % [used0, cap.used(), str(used_ok)])
	await _ticks(2)
	var state4 := sq.state == 4
	var r2 := await _order(OrderKinds.MOVE, [sq.id], "point", Vector2i(_ms0() + Vector2(9000.0, 0.0)))
	_check("D04", state4 and r2 == "" and not RtsSelect.is_selectable(world, sq), "state %d, move answer '%s', selectable %s" % [sq.state, r2, str(RtsSelect.is_selectable(world, sq))])
	_reset()


# --- D05 and D11 (first part): a ship shot on the way ------------------------------------

## Two of three ships dock and the third is shot on the way: one refit item with the price and the ticks (D05); the dead ship gave
## its place back at once and the refit counts it (D11, first part).
func _case_d05_d11a() -> void:
	var sq := _fresh()
	var cap := _prod(0).capacity
	await _ticks(5)
	await _retreat(sq)
	await _ticks(20)
	var used_before := cap.used()
	var victim := _ships(sq)[2]
	world.combat.kill_silently(victim)
	var used_after := cap.used()
	var waited := await _wait(func() -> bool: return _refit_id(sq) != "", 30)
	_took("D05", waited)
	var it := _refit_item(sq)
	var price := _price_for("fighter", 1)
	var ticks := _ticks_for("fighter", 1)
	var ok := not it.is_empty() and str(it["kind"]) == "ship" and bool(it["refit"]) and int(it["squad"]) == sq.id and int(it["count"]) == 1
	_check("D05", ok and int(it["price"]) == price and int(it["ticks"]) == ticks and ticks == 400 and price == RtsHulls.unit_price("fighter"), "item %s, expected price %d ticks %d" % [str(it), price, ticks])
	var d11 := used_after == used_before - 1 and not it.is_empty() and int(it["count"]) == 1
	# The rest of D11 is in _case_d11b: remember this half.
	_d11a = d11
	_reset()


# --- D06 to D09: the refit item ----------------------------------------------------------

## A squadron of 3 with 2 aboard (the third lost), the treasury set to `money`, ticked until the record has its refit item.
func _refit_setup(money_extra: float) -> Squad:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	var price := _price_for("fighter", 1)
	world.teams[0].treasury = float(price) + money_extra
	var ships := _ships(sq)
	_dock_now(sq, 2)
	world.combat.kill_silently(ships[2])
	await _wait(func() -> bool: return _refit_id(sq) != "", 1, 60)
	return sq


## D06: the refit starts: it pays the price, reserves a place and the record reads 5.
func _case_d06() -> void:
	var sq := await _refit_setup(100.0)
	await _ticks(3)
	var cap := _prod(0).capacity
	var it := _refit_item(sq)
	var text := _prod(0).state_text(it) if not it.is_empty() else ""
	_check("D06", not it.is_empty() and absf(world.teams[0].treasury - 100.0) < 0.01 and cap.reserved == 1 and cap.used() == 3 and sq.state == 5 and text.begins_with("building"), "treasury %.2f, reserved %d, used %d, state %d, text '%s'" % [world.teams[0].treasury, cap.reserved, cap.used(), sq.state, text])
	_reset()


## D07: the item runs to its end: the same record comes out whole.
func _case_d07() -> void:
	var sq := await _refit_setup(100.0)
	var id := sq.id
	sq.fire_stance = 1
	sq.move_stance = 2
	sq.formation = 1
	var rally := sq.rally
	var goal0 := str(sq.goal)
	var cursor := world.events_rts.next_index(0)
	# One tick at a time: the state is read on the tick of the launch (a think after it writes the goal's own state).
	var waited := await _wait(func() -> bool: return sq.member_uids.size() == 3 and _aboard(sq) == 0, 1)
	_took("D07", waited)
	var cap := _prod(0).capacity
	var launched := _events_since(cursor, "squadron_launched")
	var count_ok := launched.size() == 1 and int((launched[0]["data"] as Dictionary).get("count", -1)) == 1
	_check("D07", waited >= 0 and sq.id == id and world.squads.get(id) == sq and sq.member_uids.size() == 3 and _aboard(sq) == 0 and cap.reserved == 0 and cap.used() == 3 and sq.state == 0 and sq.fire_stance == 1 and sq.move_stance == 2 and sq.formation == 1 and sq.rally == rally and str(sq.goal) == goal0 and sq.order.is_empty() and _refit_id(sq) == "" and count_ok, "waited %d, members %d, aboard %d, reserved %d, used %d, state %d, goal same %s, order %s, refit '%s', launched events %d" % [waited, sq.member_uids.size(), _aboard(sq), cap.reserved, cap.used(), sq.state, str(str(sq.goal) == goal0), str(sq.order), _refit_id(sq), launched.size()])
	_reset()


## D08: with no ore the item waits for ore and reserves nothing.
func _case_d08() -> void:
	var sq := await _refit_setup(-10000.0)
	world.teams[0].treasury = 0.0
	await _ticks(3)
	var cap := _prod(0).capacity
	var it := _refit_item(sq)
	var text := _prod(0).state_text(it) if not it.is_empty() else ""
	_check("D08", not it.is_empty() and str(it["why"]) == "ore" and cap.reserved == 0 and text.begins_with("waiting: funds") and sq.state == 5 and _aboard(sq) == 2, "why '%s', reserved %d, text '%s', state %d, aboard %d" % [str(it.get("why", "")), cap.reserved, text, sq.state, _aboard(sq)])
	_reset()


## D09: Launch now: cancel the started item, get the ore back, the survivors launch after the minimum stay.
func _case_d09() -> void:
	var sq := await _refit_setup(100.0)
	await _ticks(3)
	var cap := _prod(0).capacity
	var before := float(_price_for("fighter", 1)) + 100.0
	var it := _refit_item(sq)
	var started := not it.is_empty() and bool(it["started"])
	var r := world.orders.submit(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(it.get("id", ""))))
	await _ticks(3)
	var docked_at := int(sq.engine.get("docked_at", -1))
	var kept: bool = world.squads.get(sq.id) == sq and _refit_id(sq) == "" and sq.state == 4
	var money_ok := absf(world.teams[0].treasury - before) < 0.01 and cap.reserved == 0
	var early := false
	while world.tick_count < docked_at + _stay() - 1:
		if sq.member_uids.size() > 0:
			early = true
		await _ticks(1)
	var late := await _wait(func() -> bool: return sq.member_uids.size() == 2, 1, 40)
	_check("D09", started and r == "" and kept and money_ok and not early and late >= 0 and sq.member_uids.size() == 2, "started %s, answer '%s', kept %s, money ok %s (treasury %.2f, expected %.2f, reserved %d), out early %s, launched within %d, members %d" % [str(started), r, str(kept), str(money_ok), world.teams[0].treasury, before, cap.reserved, str(early), late, sq.member_uids.size()])
	_reset()


# --- D10 to D13 -------------------------------------------------------------------------

## D10: a whole squadron stays inside exactly the minimum stay and launches with no refit item.
func _case_d10() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	_dock_now(sq, 3)
	await _wait_docked(sq)
	var docked_at := int(sq.engine.get("docked_at", -1))
	var no_item := _refit_item(sq).is_empty() and _refit_id(sq) == ""
	var early := false
	while world.tick_count < docked_at + _stay() - 1:
		if sq.member_uids.size() > 0:
			early = true
		await _ticks(1)
	var late := await _wait(func() -> bool: return sq.member_uids.size() == 3, 1, 40)
	_check("D10", docked_at >= 0 and no_item and not early and late >= 0 and str(sq.goal.get("kind", "")) == OrderKinds.DEFEND, "docked_at %d, no item %s, out early %s, 3 out within %d, goal %s" % [docked_at, str(no_item), str(early), late, str(sq.goal)])
	_reset()


## D11 (second part): a squadron whose three ships all die leaves a record that is gone.
func _case_d11b() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	await _ticks(20)
	for s: Ship in _ships(sq):
		world.combat.kill_silently(s)
	await _ticks(3)
	var r := world.orders.submit(Order.make(OrderKinds.MOVE, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "point", Vector2i(_at())))
	_check("D11", _d11a and sq.member_uids.is_empty() and _aboard(sq) == 0 and _refit_item(sq).is_empty() and r == OrderKinds.TEXT_GONE_SQUAD, "first half %s, members %d, aboard %d, item %s, move answer '%s'" % [str(_d11a), sq.member_uids.size(), _aboard(sq), str(_refit_item(sq)), r])
	_reset()


## D12: the mothership is down: no ship docks; back, they dock; down again at the end of the stay, the record reads 6 and
## nothing launches until it is back.
func _case_d12() -> void:
	_reset()
	var ms := world.mothership(0)
	var sq := _spawn(0, "fighter", 3, _ms0() + Vector2(3000.0, 0.0))
	_set_goal(sq, OrderKinds.DEFEND, "point", Vector2i(_ms0() + Vector2(3000.0, 0.0)))
	ms.failure_t = 100000.0
	await _ticks(5)
	await _retreat(sq)
	await _ticks(900)
	var held := _aboard(sq) == 0 and sq.state == 3 and not ms.available()
	ms.failure_t = 0.0
	var waited := await _wait_docked(sq, 5)
	var docked := _aboard(sq) == 3 and waited >= 0
	var docked_at := int(sq.engine.get("docked_at", -1))
	while world.tick_count < docked_at + _stay() - 30:
		await _ticks(1)
	ms.failure_t = 100000.0
	await _ticks(120)
	var six := sq.state == 6 and sq.member_uids.is_empty() and _aboard(sq) == 3
	ms.failure_t = 0.0
	var out := await _wait(func() -> bool: return sq.member_uids.size() == 3, 5, 120)
	_check("D12", held and docked and six and out >= 0, "held while down %s, docked when back %s, state read 6 while down at the end of the stay %s (state %d), launched after it was back %d" % [str(held), str(docked), str(six), sq.state, out])
	_reset()


## D13: the mothership moves 3,000 units while the squadron flies home; the ships dock all the same.
func _case_d13() -> void:
	_reset()
	var ms := world.mothership(0)
	var origin := ms.global_position
	var sq := _spawn(0, "fighter", 3, origin + Vector2(AT_DIST, 0.0))
	_set_goal(sq, OrderKinds.DEFEND, "point", Vector2i(origin + Vector2(AT_DIST, 0.0)))
	await _ticks(5)
	await _retreat(sq)
	await _ticks(100)
	ms.global_position = origin + Vector2(0.0, 3000.0)
	var waited := await _wait(func() -> bool: return _aboard(sq) == 3, 30)
	_took("D13", waited)
	var ok := _aboard(sq) == 3 and waited >= 0
	ms.global_position = origin
	_check("D13", ok, "aboard %d after %d ticks" % [_aboard(sq), waited])
	_reset()


# --- D14, D15: a capital ship and a frigate ----------------------------------------------

## D14: a Destroyer flies to the spot beside the mothership and holds there: alive, in its spot, never docked.
func _case_d14() -> void:
	_reset()
	var ms := world.mothership(0)
	var sq := _spawn(0, "destroyer", 1, _at())
	_set_goal(sq, OrderKinds.DEFEND, "point", Vector2i(_at()))
	await _ticks(5)
	var spot0 := Vector2(Arrivals.warp_spot(world, ms, "destroyer"))
	var r := await _retreat(sq)
	var waited := -1
	for step in 20:
		waited = await _wait(func() -> bool: return not _ships(sq).is_empty() and _ships(sq)[0].global_position.distance_to(spot0) <= SquadronRules.MOVE_END, 60, 300)
		if waited >= 0:
			waited += step * 360
			break
		var look := _ships(sq)
		var brain: Variant = look[0].controller if not look.is_empty() else null
		var path_n := -1
		var rock := false
		if brain != null and brain.get("path") != null:
			path_n = (brain.path as PackedVector2Array).size()
			rock = bool(brain.rock_between)
		print("dock_check: D14 look %d: ship at %s (speed %d, nose %.2f), the check's spot %s, anchor %s, mode %s, state %d, route-flying %s (path points %d), f_max %d" % [step * 360, str(look[0].global_position) if not look.is_empty() else "none", int(look[0].velocity.length()) if not look.is_empty() else 0, look[0].rotation if not look.is_empty() else 0.0, str(spot0), str(sq.engine.get("anchor", "none")), str(sq.engine.get("mode", "")), sq.state, str(rock), path_n, int(look[0].f_max) if not look.is_empty() else 0])
	_took("D14", waited)
	await _ticks(300)
	var ships := _ships(sq)
	var near := not ships.is_empty() and ships[0].global_position.distance_to(spot0) <= SquadronRules.MOVE_END
	_check("D14", r == "" and waited >= 0 and near and sq.member_uids.size() == 1 and _aboard(sq) == 0 and sq.state != 4 and str(sq.order.get("kind", "")) == "RETREAT" and _refit_item(sq).is_empty(), "answer '%s', waited %d, near spot %s, members %d, aboard %d, state %d, order %s" % [r, waited, str(near), sq.member_uids.size(), _aboard(sq), sq.state, str(sq.order.get("kind", ""))])
	_reset()


## D15: a Flak Frigate (one ship, not a capital) docks, makes no refit item and launches after the minimum stay.
func _case_d15() -> void:
	var sq := _fresh("flak", 1)
	var kind_ok := sq.kind == "ship" and not RtsHulls.is_capital("flak") and RtsHulls.max_count("flak") == 1
	await _ticks(5)
	await _retreat(sq)
	var waited := await _wait_docked(sq, 5)
	_took("D15", waited)
	var docked_at := int(sq.engine.get("docked_at", -1))
	var no_item := _refit_item(sq).is_empty()
	var aboard := _aboard(sq)
	var out := await _wait(func() -> bool: return sq.member_uids.size() == 1, 5)
	var stay_ok := world.tick_count - docked_at >= _stay()
	_check("D15", kind_ok and waited >= 0 and aboard == 1 and no_item and out >= 0 and stay_ok, "kind ok %s, waited %d, aboard %d, no item %s, out after %d, stay ok %s" % [str(kind_ok), waited, aboard, str(no_item), out, str(stay_ok)])
	_reset()


# --- D16 to D18: orders inside, the cancel, the refusals ---------------------------------

## D16: an order given to a docked squadron is kept and carried out after the launch.
func _case_d16() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	_dock_now(sq, 3)
	await _wait_docked(sq)
	var point := _ms0() + Vector2(9000.0, 0.0)
	var r := await _order(OrderKinds.MOVE, [sq.id], "point", Vector2i(point))
	var docked_at := int(sq.engine.get("docked_at", -1))
	while world.tick_count < docked_at + _stay() - 30:
		await _ticks(1)
	var inside := _aboard(sq) == 3 and sq.member_uids.is_empty()
	var out := await _wait(func() -> bool: return sq.member_uids.size() == 3, 1, 120)
	var kept := str(sq.order.get("kind", "")) == OrderKinds.MOVE
	var d0 := _ships(sq)[0].global_position.distance_to(point) if not _ships(sq).is_empty() else INF
	await _ticks(120)
	var d1 := _ships(sq)[0].global_position.distance_to(point) if not _ships(sq).is_empty() else INF
	_check("D16", r == "" and inside and out >= 0 and kept and d1 < d0 and str(sq.order.get("kind", "")) != "RETREAT", "answer '%s', inside %s, out %d, kept %s, distance %d to %d" % [r, str(inside), out, str(kept), int(d0), int(d1)])
	_reset()


## D17: Cancel retreat: clears a retreat with none aboard (the goal runs); refused with a ship aboard; refused when not retreating.
func _case_d17() -> void:
	var sq := _fresh()
	var goal0 := str(sq.goal)
	await _ticks(5)
	await _retreat(sq)
	await _ticks(20)
	var a := await _retreat(sq, {"cancel": 1})
	var cleared := sq.order.is_empty() and str(sq.goal) == goal0
	var sq2 := _fresh()
	await _ticks(5)
	await _retreat(sq2)
	await _ticks(5)
	_dock_now(sq2, 1)
	var b := await _retreat(sq2, {"cancel": 1})
	var sq3 := _fresh()
	await _ticks(5)
	var c := await _retreat(sq3, {"cancel": 1})
	var texts: Dictionary = _consts("rts/order_kinds")
	var t_not := str(texts.get("TEXT_NOT_RETREATING", "?"))
	var t_docked := str(texts.get("TEXT_DOCKED", "?"))
	_check("D17", a == "" and cleared and b == "Already docked" and t_docked == "Already docked" and c == "Not retreating" and t_not == "Not retreating", "cancel answer '%s', cleared %s, with a ship aboard '%s', not retreating '%s'" % [a, str(cleared), b, c])
	_reset()


## D18: a Retreat to a docked squadron says Already docked; with no mothership it says No mothership to dock at.
func _case_d18() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	_dock_now(sq, 3)
	await _wait_docked(sq)
	var a := world.orders.submit(Order.make(OrderKinds.RETREAT, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "none", 0))
	var sq2 := _fresh()
	await _ticks(5)
	var ms := world.motherships[0]
	world.motherships[0] = null
	var b := world.orders.submit(Order.make(OrderKinds.RETREAT, 0, Rules.ADMIRAL_SEAT, true, {}, [sq2.id], "none", 0))
	world.motherships[0] = ms
	_check("D18", a == "Already docked" and b == "No mothership to dock at", "docked answer '%s', no mothership answer '%s'" % [a, b])
	_reset()


# --- D19: the alert ----------------------------------------------------------------------

## D19: the last flying ship dying while others are aboard is not a lost squadron; a squadron whose ships all die is.
func _case_d19() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	var rules := AlertRules.new()
	rules.setup(world, 0)
	var before := _lost_alerts()
	var ships := _ships(sq)
	_dock_now(sq, 2)
	world.combat.kill_silently(ships[2])
	await _ticks(2)
	rules.poll()
	var after_a := _lost_alerts()
	var sq2 := _fresh()
	await _ticks(5)
	for s: Ship in _ships(sq2):
		world.combat.kill_silently(s)
	await _ticks(2)
	rules.poll()
	var after_b := _lost_alerts()
	_check("D19", after_a == before and after_b == before + 1, "alerts before %d, after the half-docked loss %d, after the control %d" % [before, after_a, after_b])
	_reset()


# --- D20: fire while retreating ----------------------------------------------------------

## One 300-tick retreat of a fresh Fighter squadron under fire stance `stance` with an inert enemy standing beside the first leg;
## `hurt_every` above 0 hurts the guide's record of the enemy every that many ticks (the return-fire form). Returns the facts.
func _fire_run(stance: int, hurt_every: int) -> Dictionary:
	var sq := _fresh()
	sq.fire_stance = stance
	var ms := world.mothership(0)
	var guide0 := _ships(sq)[0]
	var reach: float = PilotTargeting.main_reach(guide0)
	var radius := float(Ships.get_def("fighter")["radius"])
	var dock_pt := ms.launch_point(sq.id % 5, radius)
	# The enemy (a Destroyer: a 180-unit hull is hit by the guns of ships whose nose is some tens of units off it, which a
	# Fighter's 13 units is not: a Fighter on the first leg was missed by 55 to 80 units in the first runs) stands right on the first
	# leg 1,200 units ahead of the guide: inside the nose arc of 0.25 radian and inside the reach as the ships close in, so the
	# shots the retreat takes can land. Its lateral offset is 0.
	var off := 0.0
	var foe := _enemy(guide0.global_position + (dock_pt - guide0.global_position).normalized() * 1200.0, "destroyer")
	await _ticks(5)
	var d_start := guide0.global_position.distance_to(dock_pt)
	await _retreat(sq)
	var kept_stance := sq.fire_stance == stance and sq.move_stance == 1
	var mode_ok := str(sq.engine.get("mode", "")) == "retreat"
	var min_d := d_start
	var grew := 0.0
	var modes_ok := true
	var fire_ticks := 0
	var fire_looks := 0
	var min_frac := 1.0
	for k in 300:
		await _ticks(1)
		var ships := _ships(sq)
		if ships.is_empty():
			break
		if hurt_every > 0 and k % hurt_every == 0:
			ships[0].damage_log[foe.uid] = [10.0, world.time, null]
		for s: Ship in ships:
			if s.controls.fire:
				fire_ticks += 1
				if stance == 0 and s == ships[0] and fire_looks < 4 and is_instance_valid(foe) and k % 3 == 0:
					fire_looks += 1
					var pr: Projectiles = world.projectiles
					var live_n := 0
					var near := INF
					for pi in pr.cap:
						if pr.live[pi] == 1 and pr.team[pi] == 0:
							live_n += 1
							near = minf(near, pr.pos[pi].distance_to(foe.global_position))
					print("dock_check: D20 fire look k %d: guide at %s, nose %.3f, aim %s, direction to the foe %.3f, foe at %s, team-0 shots in the air %d, nearest to the foe %d, mount type %s" % [k, str(s.global_position), s.rotation, str(s.controls.aim_point), (foe.global_position - s.global_position).angle(), str(foe.global_position), live_n, int(near) if live_n > 0 else -1, str(s.mounts[0].mount_type) if not s.mounts.is_empty() else "none"])
		if is_instance_valid(foe):
			min_frac = minf(min_frac, foe.total_frac())
		if k % 15 == 0:
			modes_ok = modes_ok and str(sq.engine.get("mode", "")) == "retreat"
			var d := ships[0].global_position.distance_to(dock_pt)
			min_d = minf(min_d, d)
			grew = maxf(grew, d - min_d)
			if k % 60 == 0:
				var foe_d := ships[0].global_position.distance_to(foe.global_position) if is_instance_valid(foe) else -1.0
				print("dock_check: D20 look stance %d k %d target %d (foe %d) foe distance %d, to dock %d, nose %.2f, fire %s, foe fraction %.2f" % [stance, k, int(sq.engine.get("target", 0)), foe.uid, int(foe_d), int(d), ships[0].rotation, str(ships[0].controls.fire), foe.total_frac() if is_instance_valid(foe) else -1.0])
	var ships_end := _ships(sq)
	var d_end := ships_end[0].global_position.distance_to(dock_pt) if not ships_end.is_empty() else 0.0
	return {"touched": _touched(foe), "closer": d_end < d_start, "kept": kept_stance, "mode": mode_ok, "modes_ok": modes_ok, "grew": grew, "reach": reach, "off": off, "fire_ticks": fire_ticks, "min_frac": min_frac}


## D20: the fire stance is left as set; shots land under stances 0 and 1 and none under 2; an enemy beside the route never stops the trip.
func _case_d20() -> void:
	var a := await _fire_run(2, 0)
	var b := await _fire_run(0, 0)
	var c := await _fire_run(1, 60)
	print("dock_check: D20 main reach %d, lateral offset of the enemy %d" % [int(b["reach"]), int(b["off"])])
	var ok_a: bool = bool(a["kept"]) and bool(a["mode"]) and not bool(a["touched"]) and bool(a["closer"])
	var ok_b: bool = bool(b["touched"]) and bool(b["closer"])
	var ok_c: bool = bool(c["touched"]) and bool(c["closer"])
	var ok_d: bool = bool(b["modes_ok"]) and float(b["grew"]) < 1500.0
	_check("D20", ok_a and ok_b and ok_c and ok_d, "stance 2: %s, stance 0: %s, stance 1: %s, trip not stopped: %s (modes ok %s, grew %d)" % [str(a), str(b), str(c), str(ok_d), str(b["modes_ok"]), int(b["grew"])])
	_reset()


# --- D21, D22: the build list ------------------------------------------------------------

## D21: an item over a full build list is still made, outside the depth of five.
func _case_d21() -> void:
	var sq := _fresh()
	await _ticks(5)
	for i in 5:
		_prod(0).add_ship("fighter", 1)
	await _retreat(sq)
	var ships := _ships(sq)
	_dock_now(sq, 2)
	world.combat.kill_silently(ships[2])
	await _wait(func() -> bool: return _refit_id(sq) != "", 1, 60)
	var p := _prod(0)
	var has_fn: bool = p.has_method("refit_items")
	var refits: int = int(p.call("refit_items")) if has_fn else -1
	_check("D21", not _refit_item(sq).is_empty() and p.ship_items() == 5 and has_fn and refits == 1, "item made %s, ship_items %d, refit_items %d" % [str(not _refit_item(sq).is_empty()), p.ship_items(), refits])
	_reset()


## D22: a hull on repeat never requeues a finished refit.
func _case_d22() -> void:
	var sq := await _refit_setup(100.0)
	_prod(0).repeat["fighter"] = 1
	var waited := await _wait(func() -> bool: return sq.member_uids.size() == 3 and _aboard(sq) == 0, 30)
	await _ticks(10)
	var fighters := 0
	for it: Dictionary in _prod(0).items:
		if str(it["what"]) == "fighter":
			fighters += 1
	_check("D22", waited >= 0 and fighters == 0, "waited %d, fighter items in the list %d" % [waited, fighters])
	_reset()


# --- D23: the words ----------------------------------------------------------------------

## D23: Retreat is a bought kind that applies next, takes target none and the setting cancel 0 or 1, and every new text maps to its code.
func _case_words() -> void:
	var kinds: Array = OrderKinds.BOUGHT_KINDS
	var applies := str(OrderKinds.APPLIES.get("RETREAT", ""))
	var o1 := Order.make("RETREAT", 0, Rules.ADMIRAL_SEAT, true, {}, [1], "none", 0)
	var o2 := Order.make("RETREAT", 0, Rules.ADMIRAL_SEAT, true, {"cancel": 1}, [1], "none", 0)
	var o3 := Order.make("RETREAT", 0, Rules.ADMIRAL_SEAT, true, {"cancel": 2}, [1], "none", 0)
	var values_ok := OrderKinds.value_check(o1) == "" and OrderKinds.value_check(o2) == "" and OrderKinds.value_check(o3) == OrderKinds.TEXT_VALUE
	var m: Dictionary = _consts("rts/order_kinds")
	var codes_ok := true
	var detail := ""
	var want := {"TEXT_DOCKED": "time", "TEXT_NO_HOME": "gone", "TEXT_NOT_RETREATING": "value"}
	for name: String in want:
		if not m.has(name):
			codes_ok = false
			detail += " %s missing;" % name
			continue
		var code := OrderKinds.reason_code(str(m[name]))
		if code != str(want[name]):
			codes_ok = false
			detail += " %s -> %s;" % [name, code]
	if OrderKinds.reason_code("Not while docked") != "time":
		codes_ok = false
		detail += " Not while docked -> %s;" % OrderKinds.reason_code("Not while docked")
	var back := Order.from_line(Order.to_line(o2, "ok"))
	var settings: Dictionary = back.get("settings", {})
	var round_ok := settings == {"cancel": 1} and typeof(settings.get("cancel")) == TYPE_INT
	_check("D23", kinds.has("RETREAT") and applies == "next" and values_ok and codes_ok and round_ok, "bought %s, applies '%s', values ok %s, codes ok %s%s, round trip %s" % [str(kinds.has("RETREAT")), applies, str(values_ok), str(codes_ok), detail, str(settings)])


# --- D24: the escort clock ---------------------------------------------------------------

## Run `ticks` ticks with the ships of `sq` held where they are (their speed is set to nothing after every tick), so they cannot
## come near a far charge inside the give-up clock: no Fighter is slow enough to stay beyond 6,000 units of a charge the map can hold.
func _crawl_for(sq: Squad, ticks: int) -> void:
	for n in ticks:
		for s: Ship in _ships(sq):
			s.velocity = Vector2.ZERO
		await _ticks(1)


## D24: after a relaunch the 20 second give-up clock waits for the first approach; a squadron never retreated gives its goal up.
func _case_d24() -> void:
	var m: Dictionary = _consts("rts/squad_engine")
	var strag_dist := float(m.get("STRAGGLER_DIST", 6000.0))
	var strag_ticks := int(m.get("STRAGGLER_TICKS", 1200))
	var far := _ms0() + Vector2(strag_dist * 3.0, 0.0)
	# The retreated squadron.
	_reset()
	var charge_sq := _spawn(0, "fighter", 1, far)
	var charge := _ships(charge_sq)[0]
	var sq := _spawn(0, "fighter", 3, _at())
	_set_goal(sq, OrderKinds.ESCORT, "unit", charge.uid)
	await _ticks(5)
	await _retreat(sq)
	_dock_now(sq, 3)
	await _wait(func() -> bool: return sq.member_uids.size() == 3 and _aboard(sq) == 0, 1)
	await _crawl_for(sq, strag_ticks + 300)
	var kept := str(sq.goal.get("kind", "")) == OrderKinds.ESCORT
	var waiting := bool(sq.engine.get("escort_wait", false))
	# The control: never retreated, the same far charge.
	var sq2 := _spawn(0, "fighter", 3, _at())
	_set_goal(sq2, OrderKinds.ESCORT, "unit", charge.uid)
	await _crawl_for(sq2, strag_ticks + 300)
	var given_up := sq2.goal.is_empty()
	print("dock_check: D24 charge distance from the mothership %d (STRAGGLER_DIST %d x 3), the ships held in place; control: goal %s, strag %s" % [int(far.distance_to(_ms0())), int(strag_dist), str(sq2.goal.get("kind", "none")), str(sq2.engine.get("strag", "none"))])
	_check("D24", kept and waiting and given_up, "goal kept %s, escort_wait %s, control gave its goal up %s" % [str(kept), str(waiting), str(given_up)])
	_reset()


# --- D25: a held finished refit ----------------------------------------------------------

## D25: a refit item held while complete keeps the squadron inside and its places taken; let go, the squadron launches whole.
func _case_d25() -> void:
	var sq := await _refit_setup(100.0)
	var cap := _prod(0).capacity
	var it := _refit_item(sq)
	var id := str(it.get("id", ""))
	await _wait(func() -> bool: return not _refit_item(sq).is_empty() and int(_refit_item(sq)["done"]) >= int(_refit_item(sq)["ticks"]), 1)
	_prod(0).hold(id, true)
	var out_early := false
	for k in _stay() + 60:
		await _ticks(1)
		if sq.member_uids.size() > 0:
			out_early = true
	var held := not out_early and _aboard(sq) == 2 and _refit_id(sq) == id and cap.reserved == 1
	_prod(0).hold(id, false)
	var waited := await _wait(func() -> bool: return sq.member_uids.size() == 3, 5, 600)
	_check("D25", held and waited >= 0 and cap.reserved == 0 and _aboard(sq) == 0, "held %s (out early %s, aboard %d, item '%s', reserved %d), launched %d, reserved after %d" % [str(held), str(out_early), _aboard(sq), _refit_id(sq), cap.reserved, waited, cap.reserved])
	_reset()


# --- D26, D27: a half-docked record ------------------------------------------------------

## D26: with one ship aboard and two still flying home every order but a stance or a formation is refused Already docked; the retreat goes on.
func _case_d26() -> void:
	var sq := _fresh()
	var goal0 := str(sq.goal)
	await _ticks(5)
	await _retreat(sq)
	await _ticks(5)
	_dock_now(sq, 1)
	var p := Vector2i(_at())
	var answers: Array = []
	for o: Dictionary in [
		Order.make(OrderKinds.MOVE, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "point", p),
		Order.make(OrderKinds.HOLD, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "point", p),
		Order.make(OrderKinds.STOP, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "none", 0),
		Order.make(OrderKinds.DEFEND, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "point", p),
		Order.make(OrderKinds.RETREAT, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "none", 0),
		Order.make(OrderKinds.RETREAT, 0, Rules.ADMIRAL_SEAT, true, {"cancel": 1}, [sq.id], "none", 0),
	]:
		answers.append(world.orders.submit(o))
	await _ticks(3)
	var refused := true
	for a: Variant in answers:
		refused = refused and str(a) == "Already docked"
	var unchanged := str(sq.order.get("kind", "")) == "RETREAT" and str(sq.goal) == goal0
	var s1 := world.orders.submit(Order.make(OrderKinds.SET_STANCE, 0, Rules.ADMIRAL_SEAT, true, {"fire": 1}, [sq.id], "none", 0))
	var s2 := world.orders.submit(Order.make(OrderKinds.SET_FORMATION, 0, Rules.ADMIRAL_SEAT, true, {"formation": 1}, [sq.id], "none", 0))
	var waited := await _wait_docked(sq, 5)
	_took("D26", waited)
	_check("D26", refused and unchanged and s1 == "" and s2 == "" and waited >= 0 and sq.state == 4 and _aboard(sq) == 3, "answers %s, unchanged %s, stance '%s', formation '%s', docked after %d, state %d, aboard %d" % [str(answers), str(unchanged), s1, s2, waited, sq.state, _aboard(sq)])
	_reset()


# --- D28 to D39: the pull-back rule (a human Admiral's squadron leaves the fight at its last ship) -------------------

## Does record `sq` stand under a Retreat?
func _stands(sq: Squad) -> bool:
	return str(sq.order.get("kind", "")) == OrderKinds.RETREAT


## The pull-back note of record `sq` in its engine (an empty Dictionary when it has none): keys peak, auto and hold.
func _note(sq: Squad) -> Dictionary:
	var v: Variant = sq.engine.get("auto_retreat", {})
	return v as Dictionary if v is Dictionary else {}


## Make the team of `sq` a human Admiral's (the fixture sets "ai"; _reset sets it again).
func _human(sq: Squad) -> void:
	world.teams[sq.team].admiral = "human"


## Kill the last `n` living ships of `sq`, quietly.
func _lose(sq: Squad, n: int) -> void:
	var ships := _ships(sq)
	for i in mini(n, ships.size()):
		world.combat.kill_silently(ships[ships.size() - 1 - i])


## How many "squadron_retreating" events of squad `sq` were filed since `cursor`.
func _retreats_since(cursor: int, sq: Squad) -> int:
	return _events_since(cursor, "squadron_retreating").filter(func(e: Dictionary) -> bool: return int((e["data"] as Dictionary).get("squad", -1)) == sq.id).size()


## A squadron of 3 (a human Admiral's when `human`) that ran five ticks with all three, then lost two ships; waits up to three thinks for a
## standing Retreat. The event cursor of the loss is in _cur.
func _lost_two(human: bool = true) -> Squad:
	var sq := _fresh()
	if human:
		_human(sq)
	await _ticks(5)
	_cur = world.events_rts.next_index(0)
	_lose(sq, 2)
	await _wait(func() -> bool: return _stands(sq), 1, 3 * SquadronRules.THINK_EVERY)
	return sq


## Count the case as REACHED when the Retreat stands and the note reads auto true.
func _reach(sq: Squad) -> void:
	if _stands(sq) and bool(_note(sq).get("auto", false)):
		_reached += 1


## D28 (R1): 3 ships, one lost (2 living): it fights on.
func _case_r1() -> void:
	var sq := _fresh()
	_human(sq)
	await _ticks(5)
	var cursor := world.events_rts.next_index(0)
	_lose(sq, 1)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	_check("D28", _ships(sq).size() == 2 and not _stands(sq) and _retreats_since(cursor, sq) == 0, "living %d, Retreat stands %s, retreating events %d" % [_ships(sq).size(), str(_stands(sq)), _retreats_since(cursor, sq)])
	_reset()


## D29 (R2): down to the last ship (peak 3): a Retreat by itself, the goal kept, the note, one event.
func _case_r2() -> void:
	var sq := await _lost_two()
	var note := _note(sq)
	_reach(sq)
	var goal_ok := str(sq.goal.get("kind", "")) == OrderKinds.DEFEND
	var n := _retreats_since(_cur, sq)
	_check("D29", _stands(sq) and goal_ok and bool(note.get("auto", false)) and int(note.get("peak", 0)) == 3 and n == 1, "order %s, goal ok %s, note %s, retreating events %d" % [str(sq.order.get("kind", "")), str(goal_ok), str(note), n])
	_reset()


## D30 (R3): R2 carried on: the survivor docks, the refit item is for 2 ships, the squadron launches with 3 and its goal.
func _case_r3() -> void:
	var sq := await _lost_two()
	_reach(sq)
	var stood := _stands(sq)
	var price := _price_for("fighter", 2)
	world.teams[0].treasury = float(price) + 100.0
	var rich := world.teams[0].treasury > float(price)
	if not stood:
		_check("D30", false, "no Retreat stands, order '%s', note %s" % [str(sq.order.get("kind", "")), str(_note(sq))])
		_reset()
		return
	var docked := await _wait_docked(sq, 5)
	await _ticks(3)
	var it := _refit_item(sq)
	var item_ok := not it.is_empty() and int(it.get("count", 0)) == 2
	var out := await _wait(func() -> bool: return sq.member_uids.size() == 3 and _aboard(sq) == 0, 10)
	var goal_ok := str(sq.goal.get("kind", "")) == OrderKinds.DEFEND
	_check("D30", rich and docked >= 0 and item_ok and out >= 0 and goal_ok, "rich %s, docked after %d, item count %s, launched with 3 after %d (members %d), goal ok %s" % [str(rich), docked, str(it.get("count", 0)), out, sq.member_uids.size(), str(goal_ok)])
	_reset()


## D31 (R4): R2, then Cancel retreat: accepted, no Retreat for ten thinks, the hold is set, no new event.
func _case_r4() -> void:
	var sq := await _lost_two()
	_reach(sq)
	var stood := _stands(sq)
	var cursor := world.events_rts.next_index(0)
	var a := await _retreat(sq, {"cancel": 1})
	var cleared := sq.order.is_empty()
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var again := _stands(sq)
	var n := _retreats_since(cursor, sq)
	var hold := bool(_note(sq).get("hold", false))
	_check("D31", stood and a == "" and cleared and not again and n == 0 and hold, "stood before %s, cancel answer '%s', cleared %s, Retreat again %s, new events %d, hold %s, note %s" % [str(stood), a, str(cleared), str(again), n, str(hold), str(_note(sq))])
	_reset()


## D32 (R5): the R2 scene on a computer Admiral's team: no Retreat from this rule.
func _case_r5() -> void:
	var sq := await _lost_two(false)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var n := _retreats_since(_cur, sq)
	_check("D32", _ships(sq).size() == 1 and not _stands(sq) and n == 0, "living %d, Retreat stands %s, events %d" % [_ships(sq).size(), str(_stands(sq)), n])
	_reset()


## D33 (R7): a squadron of one big ship (a record with max_members 1) is not covered: a flak frigate alone; and a record of 3 made max_members 1.
func _case_r7() -> void:
	var sq := _fresh("flak", 1)
	_human(sq)
	var mm := sq.max_members
	await _ticks(5)
	var cursor := world.events_rts.next_index(0)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var one_ok := mm == 1 and not _stands(sq) and _retreats_since(cursor, sq) == 0
	var sq2 := _fresh()
	_human(sq2)
	await _ticks(5)
	sq2.max_members = 1
	var cursor2 := world.events_rts.next_index(0)
	_lose(sq2, 2)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var two_ok := not _stands(sq2) and _retreats_since(cursor2, sq2) == 0
	_check("D33", one_ok and two_ok, "flak: max_members %d, Retreat stands %s; 3 ships with max_members 1: Retreat stands %s" % [mm, str(_stands(sq)), str(_stands(sq2))])
	_reset()


## D34 (R8): a squadron with a ship aboard, and one already under a Retreat: no second "squadron_retreating" event.
func _case_r8() -> void:
	var sq := _fresh()
	_human(sq)
	await _ticks(5)
	var cursor := world.events_rts.next_index(0)
	_dock_now(sq, 1)
	_lose(sq, 1)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var a_ok := _aboard(sq) == 1 and _ships(sq).size() == 1 and not _stands(sq) and _retreats_since(cursor, sq) == 0
	var a_text := "aboard %d, living %d, Retreat stands %s, events %d" % [_aboard(sq), _ships(sq).size(), str(_stands(sq)), _retreats_since(cursor, sq)]
	var sq2 := _fresh()
	_human(sq2)
	await _ticks(5)
	await _retreat(sq2)
	var cursor2 := world.events_rts.next_index(0)
	_lose(sq2, 2)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var b_ok := _retreats_since(cursor2, sq2) == 0
	_check("D34", a_ok and b_ok, "ship aboard: %s; under a Retreat: new events %d" % [a_text, _retreats_since(cursor2, sq2)])
	_reset()


## D35 (R9): 3 ships living under a Move far away with an order waiting: nothing changes.
func _case_r9() -> void:
	var sq := _fresh()
	_human(sq)
	await _ticks(5)
	await _order(OrderKinds.MOVE, [sq.id], "point", Vector2i(_at() + Vector2(0.0, 5000.0)))
	sq.order_list = [{"kind": OrderKinds.HOLD, "target_kind": "none", "target": 0, "tick": world.tick_count, "settings": {}}]
	var cursor := world.events_rts.next_index(0)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var same := str(sq.order.get("kind", "")) == OrderKinds.MOVE and sq.order_list.size() == 1 and _ships(sq).size() == 3 and _retreats_since(cursor, sq) == 0
	_check("D35", same, "order %s, list %d, living %d, events %d" % [str(sq.order.get("kind", "")), sq.order_list.size(), _ships(sq).size(), _retreats_since(cursor, sq)])
	_reset()


## D36 (R11): a fresh ONE-ship purchase on a human team (max_members 3) does not retreat, dock or refit.
func _case_r11() -> void:
	var sq := _fresh("fighter", 1)
	_human(sq)
	var cursor := world.events_rts.next_index(0)
	await _ticks(5 * SquadronRules.THINK_EVERY)
	var docked := _events_since(cursor, "squadron_docked").size()
	_check("D36", sq.max_members == 3 and not _stands(sq) and _retreats_since(cursor, sq) == 0 and docked == 0 and _refit_item(sq).is_empty(), "max_members %d, Retreat stands %s, retreating events %d, docked events %d, refit item %s" % [sq.max_members, str(_stands(sq)), _retreats_since(cursor, sq), docked, str(not _refit_item(sq).is_empty())])
	_reset()


## D37 (R12): Launch now at one ship on a human team: the survivor launches alone and is not sent home again.
func _case_r12() -> void:
	var sq := _fresh()
	_human(sq)
	await _ticks(5)
	var cursor := world.events_rts.next_index(0)
	_lose(sq, 2)
	await _retreat(sq)
	world.teams[0].treasury = float(_price_for("fighter", 2)) + 100.0
	var docked_at_wait := await _wait_docked(sq, 5)
	await _ticks(3)
	var it := _refit_item(sq)
	var had_item := not it.is_empty()
	var r := ""
	if had_item:
		r = world.orders.submit(Order.make(OrderKinds.CANCEL, 0, Rules.ADMIRAL_SEAT, true, {}, [], "item", str(it.get("id", ""))))
	await _ticks(3)
	var out := await _wait(func() -> bool: return sq.member_uids.size() == 1, 5)
	await _ticks(_stay() + 120)
	var docked_events := _events_since(cursor, "squadron_docked").size()
	_check("D37", docked_at_wait >= 0 and had_item and r == "" and out >= 0 and not _stands(sq) and docked_events == 1 and _ships(sq).size() == 1, "docked after %d, item %s, answer '%s', launched after %d, Retreat stands %s, docked events %d, living %d" % [docked_at_wait, str(had_item), r, out, str(_stands(sq)), docked_events, _ships(sq).size()])
	_reset()


## D38 (R13): a manual Retreat at 2 ships, a loss to 1, Cancel retreat at once: not sent home again.
func _case_r13() -> void:
	var sq := _fresh()
	_human(sq)
	await _ticks(5)
	_lose(sq, 1)
	await _retreat(sq)
	var cursor := world.events_rts.next_index(0)
	await _ticks(2)
	_lose(sq, 1)
	var stood := _stands(sq)
	# The Cancel goes in at once after the loss: no tick between them.
	var a := await _retreat(sq, {"cancel": 1})
	var cleared := sq.order.is_empty()
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var n := _retreats_since(cursor, sq)
	_check("D38", stood and a == "" and cleared and not _stands(sq) and n == 0 and _ships(sq).size() == 1, "stood before %s, cancel answer '%s', cleared %s, Retreat again %s, new events %d, living %d" % [str(stood), a, str(cleared), str(_stands(sq)), n, _ships(sq).size()])
	_reset()


## D39 (R14, a pin of the known limit): the automatic Retreat, then a Move from the deputy seat: it reads as a cancel (hold true).
func _case_r14() -> void:
	var sq := await _lost_two()
	_reach(sq)
	var stood := _stands(sq)
	var cursor := world.events_rts.next_index(0)
	var r := world.orders.submit(Order.make(OrderKinds.MOVE, 0, OrderKinds.DEPUTY_SEAT, true, {}, [sq.id], "point", Vector2i(_at() + Vector2(0.0, 5000.0))))
	print("dock_check: R14 deputy Move answer '%s'" % r)
	await _ticks(2)
	await _ticks(10 * SquadronRules.THINK_EVERY)
	var moving := str(sq.order.get("kind", "")) == OrderKinds.MOVE
	var n := _retreats_since(cursor, sq)
	var hold := bool(_note(sq).get("hold", false))
	_check("D39", stood and r == "" and moving and not _stands(sq) and n == 0 and hold, "Retreat stood before %s, Move answer '%s', Move stands %s, Retreat stands %s, new events %d, hold %s, note %s" % [str(stood), r, str(moving), str(_stands(sq)), n, str(hold), str(_note(sq))])
	_reset()


## D27: the last ship in space dies while others are aboard: the tick completes the dock (state 5 with a refit item for the dead ship).
func _case_d27() -> void:
	var sq := _fresh()
	await _ticks(5)
	await _retreat(sq)
	var cursor := world.events_rts.next_index(0)
	var ships := _ships(sq)
	_dock_now(sq, 2)
	world.combat.kill_silently(ships[2])
	await _ticks(3)
	var docked := _events_since(cursor, "squadron_docked")
	var missing_ok := docked.size() == 1 and int((docked[0]["data"] as Dictionary).get("missing", -1)) == 1
	var it := _refit_item(sq)
	_check("D27", sq.engine.has("docked_at") and missing_ok and not it.is_empty() and int(it["count"]) == 1 and sq.state == 5, "docked_at %s, docked events %d, item %s, state %d" % [str(sq.engine.has("docked_at")), docked.size(), str(it.get("count", 0)), sq.state])
	_reset()

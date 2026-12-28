extends Node
## WHAT THIS IS: the order check. It proves the order record, the order queue, the
## refusals, the event stream, the alert list, the match log and the game speed order
## do what they promise: an order given at tick n is carried out at tick n+1 and not
## before, two orders in one tick go in (seat, id) order, an order given while the game
## is paused is carried out on the first tick after it resumes, every kind of refusal
## comes back with the right code, a written record reads back equal, and the computer
## Admiral's orders are in the log marked "a". It prints PASS or FAIL lines and a last
## line "order_check: N failures".
##
## HOW IT WORKS: setup() starts a coroutine. The checks that need no running match are
## in tests/lib/order_check_pure.gd (the records, the word list, the refusal texts, the
## alert list), the refusal table, the speed order, the stream and the lookups are in
## tests/lib/order_check_refusals.gd, and check (v) (the Admiral's screens) is in
## tests/lib/order_check_screens.gd and runs with --screens. The checks here use the
## queue between ticks and wait for physics frames: after `await physics_frame` the
## World has not yet taken that frame's tick, so one await is one tick.
## One case (_freed_queries_cases) frees units by hand while they stand in the spatial hash and checks the questions about enemy ships near a site and a turret order that falls due on that tick.
## A second case (_freed_nearest_cases) does the same for World.nearest_enemy and for the backdoor rule's search for a friendly minion (CombatScaling.friendly_minion_near).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that
## holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --check-log=<file> --test=order_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-admiral-ai --force-hud --screens --test=order_check
## --check-log is where the check writes its match log (a scratch file; without it the
## file goes to the game's user folder).
##
## WHO USES IT: main.gd loads it for --test=order_check; docs/CODE_GUIDE.md and the
## README list it.

## The checks that need no running match.
const Pure := preload("res://tests/lib/order_check_pure.gd")
## The refusal table, the speed order, the stream, the ship-lost record and the id lookup.
const Refusals := preload("res://tests/lib/order_check_refusals.gd")
## The Admiral's screens (check v).
const Screens := preload("res://tests/lib/order_check_screens.gd")

## The running match (set by setup()).
var world: World
## How many checks failed.
var fails := 0
## The order numbers a stub handler saw, in the order it saw them.
var _seen: Array = []
## Where this check writes its match log.
var _log_path := ""
## How many of the two freed-unit scenes reached their point (printed by that case).
var _freed_reached := 0
## How many of the one nearest-enemy scene reached its point (printed by that case).
var _nearest_reached := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_log_path = str(Game.opt("check-log", "user://order_check.log"))
	_run()


## Print a PASS or FAIL line for the check `what`, with a `detail`, and count failures.
func check(what: String, ok: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", what, detail if not ok else ""])
	if not ok:
		fails += 1


## One tick passes (the World takes the tick of the frame that follows).
func _tick() -> void:
	await get_tree().physics_frame


## The whole check, as a coroutine.
func _run() -> void:
	for i in 3:
		await _tick()
	if bool(Game.opt("screens", false)):
		await Screens.run(self)
	else:
		Pure.texts(self)
		Pure.words(self)
		Pure.round_trips(self)
		Pure.floats(self)
		Pure.alerts(self)
		Refusals.table(self)
		Refusals.hooks(self)
		Refusals.speed(self)
		Refusals.stream(self)
		Refusals.ship_lost(self)
		Refusals.by_uid(self)
		await _queue_checks()
		await _freed_queries_cases()
		await _fingerprint_check()
		_freed_nearest_cases()
	print("order_check: %d failures" % fails)
	get_tree().quit()


## How many entries of spatial hash `h` within `rad` of `p` are freed instances.
func _freed_stale_in(h: SpatialHash, p: Vector2, rad: float) -> int:
	var found: Array = []
	h.query(p, rad, found)
	var n := 0
	for v: Variant in found:
		if not is_instance_valid(v):
			n += 1
	return n


## A unit that died and was freed after the spatial hash was filled stays in it until the next rebuild. Scene one: the questions about enemy ships near a point (World.any_enemy_ship_near, World.enemy_ships_summary, ResourceNode.build_blocker) must skip the freed unit, raise no error and still count the live one filed after it. Scene two: a turret order that falls due on a tick whose hash holds a freed unit must be refused for the live enemy, never lost. The units are freed by hand (Node.free), because a queue_free acts only at the end of the frame.
func _freed_queries_cases() -> void:
	var ts := world.teams[0]
	var q := world.orders
	ts.treasury = 20000.0
	ts.production.items.clear()
	var tsite: ResourceNode = null
	for n in world.nodes:
		if tsite == null and n.free_slot() >= 0 and n.build_blocker(0, "pd") == "":
			tsite = n
	check("(freed) the test found a turret site", tsite != null)
	if tsite == null:
		return
	var centre := tsite.global_position
	var rad: float = tsite.site.build_radius
	var at := centre + Vector2(120.0, 0.0)
	# Scene one: two enemy minions at one point; the first one made is filed first in its cell and is the one that is freed.
	var gone: Minion = world.spawn_minion(Rules.CINDER, "fighter", tsite.lane, at)
	var live: Minion = world.spawn_minion(Rules.CINDER, "fighter", tsite.lane, at)
	gone.global_position = at
	live.global_position = at
	world.registry.rebuild_hashes()
	var s0: Variant = world.enemy_ships_summary(centre, rad, 0)
	var n0: Variant = world.any_enemy_ship_near(centre, rad, 0)
	var w0: Variant = tsite.build_blocker(0, "pd")
	var two: bool = s0 is Dictionary and int((s0 as Dictionary).get("minions", -1)) == 2 and n0 == true and str(w0).begins_with("Enemy ships are too close")
	check("(freed) before: two enemy minions near the site are counted and the site is blocked", two, "%s %s %s" % [str(s0), str(n0), str(w0)])
	world.combat.kill_silently(gone)
	gone.free()
	var stale := _freed_stale_in(world.unit_hash, centre, rad)
	var gone_freed := not is_instance_valid(gone)
	check("(freed) the freed minion is still in the hash", gone_freed and stale >= 1, "%d stale" % stale)
	var near: Variant = world.any_enemy_ship_near(centre, rad, 0)
	check("(freed) any_enemy_ship_near sees the live minion filed after a freed one", near == true, str(near))
	var sum: Variant = world.enemy_ships_summary(centre, rad, 0)
	var sum_ok: bool = sum is Dictionary and int((sum as Dictionary).get("minions", -1)) == 1 and int((sum as Dictionary).get("pilots", -1)) == 0 and absf(float((sum as Dictionary).get("nearest", -1.0)) - 120.0) < 2.0
	check("(freed) enemy_ships_summary counts the live minion and not the freed one", sum_ok, str(sum))
	live.visible_mask |= 1  # our team sees it, so the words count it
	var why: Variant = tsite.build_blocker(0, "pd")
	check("(freed) the build rule refuses for the live minion filed after a freed one", str(why).begins_with("Enemy ships are too close") and str(why).contains("1 minion"), str(why))
	# The live minion dies too (it is a dead node until the end of the frame); only dead and freed entries are left.
	world.combat.kill_silently(live)
	var near2: Variant = world.any_enemy_ship_near(centre, rad, 0)
	check("(freed) with only a dead minion left any_enemy_ship_near says no", near2 == false, str(near2))
	var sum2: Variant = world.enemy_ships_summary(centre, rad, 0)
	var sum2_ok: bool = sum2 is Dictionary and int((sum2 as Dictionary).get("minions", -1)) == 0 and int((sum2 as Dictionary).get("pilots", -1)) == 0 and float((sum2 as Dictionary).get("nearest", 0.0)) < 0.0
	check("(freed) with only a dead minion left enemy_ships_summary counts none", sum2_ok, str(sum2))
	var why2: Variant = tsite.build_blocker(0, "pd")
	check("(freed) with only a dead minion left the build rule does not refuse", str(why2) == "", str(why2))
	if two and gone_freed and stale >= 1:
		_freed_reached += 1
	# Clean the hash by hand (no tick is stepped here: the case steps exactly one tick, below).
	world.registry.rebuild_hashes()
	# Scene two: a turret order is accepted, then two enemy minions stand in the circle and the first is freed; the order falls due on the next tick, whose first step reads the hash before it is rebuilt.
	ts.treasury = 20000.0
	var order := Refusals.rec(OrderKinds.TURRET, 5, true, {"ttype": "pd"}, [], "node", tsite.node_id)
	var accepted := q.submit(order)
	check("(freed) a turret order for the site is accepted", accepted == "", accepted)
	var gone2: Minion = world.spawn_minion(Rules.CINDER, "fighter", tsite.lane, at)
	var live2: Minion = world.spawn_minion(Rules.CINDER, "fighter", tsite.lane, at)
	gone2.global_position = at
	live2.global_position = at
	world.registry.rebuild_hashes()
	world.combat.kill_silently(gone2)
	gone2.free()
	var stale2 := _freed_stale_in(world.unit_hash, centre, rad)
	var gone2_freed := not is_instance_valid(gone2)
	check("(freed) the freed minion stands in the hash when the order falls due", gone2_freed and stale2 >= 1, "%d stale" % stale2)
	var cursor := world.events_rts.next_index(0)
	await _tick()
	var reason := ""
	var phase := ""
	var done := false
	# Both ends of an order are read: the refusal event (order_refused) and the success event (order_done), each for this order's id.
	for e: Dictionary in world.events_rts.read_from(0, cursor):
		if e["kind"] == "order_refused" and int((e["data"] as Dictionary)["id"]) == int(order["id"]):
			reason = str((e["data"] as Dictionary)["reason"])
			phase = str((e["data"] as Dictionary)["at"])
		elif e["kind"] == "order_done" and int((e["data"] as Dictionary)["id"]) == int(order["id"]):
			done = true
	# X12 asserts the order_refused event of this order id with the reason code time at apply, and that no order_done event was filed for it.
	check("(freed) the order that falls due with a freed unit in the hash is refused for the live minion, not lost", reason == "time" and phase == "apply" and not done, "reason '%s' at '%s' done %s" % [reason, phase, str(done)])
	check("(freed) and no turret was built and no money was paid", tsite.turret_count(0) == 0 and ts.treasury >= 19999.0, "%d turrets, %.1f credits" % [tsite.turret_count(0), ts.treasury])
	# REACHED counts scene two only when the order was accepted, the freed entry stood in the hash AND the order's end was read from an event (a refusal or a success, never silence).
	if accepted == "" and gone2_freed and stale2 >= 1 and (reason != "" or done):
		_freed_reached += 1
	world.combat.kill_silently(live2)
	world.registry.rebuild_hashes()
	print("order_check REACHED freed_queries: %d of 2" % _freed_reached)


## World.nearest_enemy and the backdoor rule's search for a friendly minion (CombatScaling.friendly_minion_near) read the spatial hash too. A minion freed after the hash was filled stays in it until the next rebuild: both must skip it, raise no error and still find the live minion filed after it, and find none once only dead and freed minions are left. No tick is stepped: the hash is filled and the first minion freed by hand (Node.free).
func _freed_nearest_cases() -> void:
	var spot: Vector2 = Vector2.ZERO
	var lane: String = ""
	var found_spot: bool = false
	for n: ResourceNode in world.nodes:
		if found_spot:
			break
		var cand: Vector2 = n.global_position + Vector2(120.0, 0.0)
		var quiet: bool = true
		for uv: Variant in world.units:
			if uv == null or not is_instance_valid(uv):
				continue
			var u: Unit = uv as Unit
			if not u.alive:
				continue
			var d: float = u.global_position.distance_to(cand)
			if u.team == Rules.CINDER and u.kind == Unit.K_MINION and d < 1900.0:
				quiet = false
			if u.team != 0 and u.team != Rules.NEUTRAL and d < 500.0:
				quiet = false
		if quiet:
			spot = cand
			lane = n.lane
			found_spot = true
	check("(freed nearest) the test found a spot with no cinder minion and no enemy near", found_spot)
	if not found_spot:
		return
	# Two cinder minions at one point: the first one made is filed first in its cell and is the one that is freed.
	var gone: Minion = world.spawn_minion(Rules.CINDER, "fighter", lane, spot)
	var live: Minion = world.spawn_minion(Rules.CINDER, "fighter", lane, spot)
	gone.global_position = spot
	live.global_position = spot
	world.registry.rebuild_hashes()
	var e0: Variant = world.nearest_enemy(spot, 400.0, 0)
	var f0: Variant = world.combat.scaling.friendly_minion_near(spot, Rules.CINDER)
	var before: bool = (e0 == gone or e0 == live) and f0 == true
	check("(freed nearest) before: nearest_enemy finds a minion at the spot and the backdoor search finds a friendly one", before, "%s %s" % [str(e0), str(f0)])
	world.combat.kill_silently(gone)
	gone.free()
	var stale: int = _freed_stale_in(world.unit_hash, spot, 400.0)
	var gone_freed: bool = not is_instance_valid(gone)
	check("(freed nearest) the freed minion is still in the hash", gone_freed and stale >= 1, "%d stale" % stale)
	var e1: Variant = world.nearest_enemy(spot, 400.0, 0)
	check("(freed nearest) nearest_enemy finds the live minion filed after a freed one", e1 == live, str(e1))
	var f1: Variant = world.combat.scaling.friendly_minion_near(spot, Rules.CINDER)
	check("(freed nearest) the backdoor search finds the live minion filed after a freed one", f1 == true, str(f1))
	# The live minion dies too (a dead node until the end of the frame); only dead and freed entries are left.
	world.combat.kill_silently(live)
	var e2: Variant = world.nearest_enemy(spot, 400.0, 0)
	check("(freed nearest) with only a dead minion left nearest_enemy finds none", e2 == null, str(e2))
	var f2: Variant = world.combat.scaling.friendly_minion_near(spot, Rules.CINDER)
	check("(freed nearest) with only a dead minion left the backdoor search finds none", f2 == false, str(f2))
	if before and gone_freed and stale >= 1:
		_nearest_reached += 1
	# Clean the hash by hand: no tick follows (the run quits after the last print).
	world.registry.rebuild_hashes()
	print("order_check REACHED freed_nearest: %d of 1" % _nearest_reached)


## Checks (a), (b), (c), (e), (h), (l), (m), (u), (x): the queue between and across ticks.
func _queue_checks() -> void:
	var q := world.orders
	var ts := world.teams[0]
	q.log = OrderLog.new()
	check("the match log opens", q.log.open(_log_path, world))
	q.log.header()
	ts.treasury = 20000.0
	# (a) An order submitted at tick n is carried out at tick n+1, and not before.
	var n0 := world.tick_count
	var drones0 := ts.drones_queued()
	var o := Refusals.rec(OrderKinds.DRONE, 5, true, {"node": ""})
	check("(a) the order is accepted", q.submit(o) == "")
	check("(a) it is stamped tick n and carried out at tick n+1", int(o["tick"]) == n0 and int(o["apply_tick"]) == n0 + 1 and int(o["id"]) > 0)
	check("(a) it is not carried out before the tick", ts.drones_queued() == drones0 and q.queue.size() == 1)
	await _tick()
	check("(a) it is carried out by the next tick", ts.drones_queued() == drones0 + 1 and q.queue.is_empty() and world.tick_count == n0 + 1)
	# (b) Two orders in one tick go in (seat, id) order.
	q.handlers[OrderKinds.PING] = func(r: Dictionary) -> String:
		_seen.append(int(r["id"]))
		return ""
	var late_seat := Refusals.rec(OrderKinds.PING, 3, true, {}, [], "point", Vector2i(1, 1))
	var early_a := Refusals.rec(OrderKinds.PING, 1, true, {}, [], "point", Vector2i(1, 1))
	var early_b := Refusals.rec(OrderKinds.PING, 1, true, {}, [], "point", Vector2i(1, 1))
	q.submit(late_seat)
	q.submit(early_a)
	q.submit(early_b)
	await _tick()
	q.handlers.erase(OrderKinds.PING)
	check("(b) two orders in one tick go in (seat, id) order", _seen == [int(early_a["id"]), int(early_b["id"]), int(late_seat["id"])], str(_seen))
	# (c) An order given while the game is paused is carried out on the first tick after.
	get_tree().paused = true
	await _tick()
	await _tick()
	var paused_tick := world.tick_count
	var before := ts.drones_queued()
	var held := Refusals.rec(OrderKinds.DRONE, 5, true, {"node": ""})
	check("(c) an order is accepted while paused", q.submit(held) == "")
	check("(c) a refusal comes back at once while paused", q.submit(Refusals.rec(OrderKinds.BAY, 5, true, {}, [], "point", Vector2i(5, 5))) != "")
	await _tick()
	await _tick()
	check("(c) nothing is carried out while paused", ts.drones_queued() == before and world.tick_count == paused_tick and q.queue.size() == 1)
	get_tree().paused = false
	await _tick()
	check("(c) it is carried out on the first tick after the resume", ts.drones_queued() == before + 1 and int(held["apply_tick"]) == paused_tick + 1 and world.tick_count == paused_tick + 1)
	# (e) A refusal at submit is not logged; one at apply is, with its code.
	q.flush()
	var logged_before := (OrderLog.read(_log_path)["orders"] as Array).size()
	var cursor := world.events_rts.next_index(0)
	var refused := q.submit(Refusals.rec(OrderKinds.BAY, 5, true, {}, [], "point", Vector2i(5, 5)))
	q.flush()
	var at_submit := ""
	for e: Dictionary in world.events_rts.read_from(0, cursor):
		if e["kind"] == "order_refused":
			at_submit = str((e["data"] as Dictionary)["at"])
	check("(e) a refusal at submit is not logged and its event says submit", refused != "" and at_submit == "submit" and (OrderLog.read(_log_path)["orders"] as Array).size() == logged_before, at_submit)
	ts.treasury = 20000.0
	# A turret pays when it is ordered (a drone, a module and a research pay when their
	# build starts), so it is the order whose money runs out between submit and apply.
	var site: ResourceNode = null
	for n in world.nodes:
		if site == null and n.free_slot() >= 0 and n.build_blocker(0, "pd") == "":
			site = n
	check("(e) the test found a turret site", site != null)
	var doomed := Refusals.rec(OrderKinds.TURRET, 5, true, {"ttype": "pd"}, [], "node", site.node_id)
	check("(e) an order that passes the first checks is accepted", q.submit(doomed) == "")
	ts.treasury = 0.0
	cursor = world.events_rts.next_index(0)
	await _tick()
	q.flush()
	var read := OrderLog.read(_log_path)
	var last_result := ""
	for i in (read["orders"] as Array).size():
		var r: Dictionary = (read["orders"] as Array)[i]
		if int(r["id"]) == int(doomed["id"]):
			last_result = str((read["results"] as Array)[i])
	var at_apply := ""
	for e: Dictionary in world.events_rts.read_from(0, cursor):
		if e["kind"] == "order_refused" and int((e["data"] as Dictionary)["id"]) == int(doomed["id"]):
			at_apply = str((e["data"] as Dictionary)["at"])
	check("(e) a refusal at apply is logged with its code and its event says apply", last_result == "money" and at_apply == "apply", "%s / %s" % [last_result, at_apply])
	ts.treasury = 20000.0
	# (h) The counters count submitted, carried out and refused per kind.
	var c0 := _kind_counts("DRONE")
	q.submit(Refusals.rec(OrderKinds.DRONE, 5, true, {"node": ""}))
	q.submit(Refusals.rec(OrderKinds.DRONE, 5, true, {"node": ""}))
	var saved_queue := ts.drone_queue.duplicate()
	for i in 6:
		ts.drone_queue.append("")
	q.submit(Refusals.rec(OrderKinds.DRONE, 5, true, {"node": ""}))
	ts.drone_queue = saved_queue
	await _tick()
	var c1 := _kind_counts("DRONE")
	check("(h) DRONE counters: 3 submitted, 2 carried out, 1 refused: room", c1[0] - c0[0] == 3 and c1[1] - c0[1] == 2 and c1[2] - c0[2] == 1, "%s -> %s" % [str(c0), str(c1)])
	# (l) The computer's direct orders are in the log with marker a and the tick of the call.
	ts.drone_queue.clear()
	ts.production.items.clear()
	var think_tick := world.tick_count
	check("(l) a direct call works at once", world.command.build_drone(0) == "")
	q.flush()
	var found := false
	for r: Dictionary in OrderLog.read(_log_path)["orders"]:
		if r["kind"] == OrderKinds.DRONE and Order.marker(r) == "a" and int(r["apply_tick"]) == think_tick:
			found = true
	check("(l) it is in the log with marker a and the tick of the call", found)
	# (m) set_siege writes the three fields as the old lines did.
	var cmd := world.command
	var saved_time := world.time
	ts.siege_lane = ""
	ts.siege_phase = ""
	ts.siege_t = 0.0
	world.time = 100.0
	cmd.set_siege(0, "mid", "gather")
	check("(m) a gather starts: lane, phase and the time it began", ts.siege_lane == "mid" and ts.siege_phase == "gather" and ts.siege_t == 100.0)
	world.time = 130.0
	cmd.set_siege(0, "top", "gather")
	check("(m) a change of lane alone leaves the time", ts.siege_lane == "top" and ts.siege_t == 100.0)
	cmd.set_siege(0, "top", "assault")
	check("(m) gather to assault sets the time", ts.siege_phase == "assault" and ts.siege_t == 130.0)
	world.time = 160.0
	cmd.set_siege(0, "", "")
	check("(m) a call-off clears lane and phase and leaves the time", ts.siege_lane == "" and ts.siege_phase == "" and ts.siege_t == 130.0)
	world.time = saved_time
	q.flush()
	var siege_lines := 0
	for r: Dictionary in OrderLog.read(_log_path)["orders"]:
		if r["kind"] == OrderKinds.SIEGE:
			siege_lines += 1
	check("(m) each siege call is one log line", siege_lines == 4, str(siege_lines))
	# (u) The switch that queues the computer's orders: on, a direct call waits for the next tick.
	ts.drone_queue.clear()
	ts.production.items.clear()
	var d0 := ts.drones_queued()
	OrderQueue.AI_THROUGH_QUEUE = true
	var queued := world.command.build_drone(0)
	OrderQueue.AI_THROUGH_QUEUE = false
	check("(u) with the switch on a direct call is queued, not carried out", queued == "" and q.queue.size() == 1 and ts.drones_queued() == d0)
	await _tick()
	check("(u) it is carried out on the next tick with the same result", q.queue.is_empty() and ts.drones_queued() == d0 + 1)
	var d1 := ts.drones_queued()
	world.command.build_drone(0)
	check("(u) with the switch off a direct call is carried out at once", ts.drones_queued() == d1 + 1 and q.queue.is_empty())
	# (x) During a replay of the computer's orders a direct call is refused and changes nothing.
	var counts_before := q.counters()
	var d2 := ts.drones_queued()
	var money := ts.treasury
	q.replaying_ai = true
	var direct := world.command.build_drone(0)
	q.replaying_ai = false
	check("(x) a direct call during a replay of the computer's orders changes nothing", direct == "" and ts.drones_queued() == d2 and ts.treasury == money and q.counters() == counts_before)


## The counters of kind `kind` for team 0 as [submitted, ok, refused (all codes)].
func _kind_counts(kind: String) -> Array:
	var row: Dictionary = (world.orders.counters().get("t0", {}) as Dictionary).get(kind, {})
	var refused := 0
	for code in (row.get("refused", {}) as Dictionary):
		refused += int((row["refused"] as Dictionary)[code])
	return [int(row.get("submitted", 0)), int(row.get("ok", 0)), refused]


## Check (g): the match log's fingerprint is the same text as the det_hash test's, tick
## for tick, for 60 ticks.
func _fingerprint_check() -> void:
	var det: Node = load("res://tests/det_hash.gd").new()
	det.set("world", world)
	var differ := 0
	for i in 60:
		await _tick()
		if OrderLog.fingerprint(world) != str(det.call("_fingerprint")):
			differ += 1
	det.free()
	check("(g) the log's fingerprint equals det_hash's for 60 ticks", differ == 0, "%d differ" % differ)

extends "res://tests/rockmove1_check.gd"
## WHAT THIS IS: the test of the limits of "move_dot" (rockmove2_check.gd shows that it works): that a Move which works
## without it is flown as before, how long a road it may choose, which orders it reaches, how wide a big ship must see,
## what it does when no dot sees a point, how often it searches, and when a ship forgets that it was stopped.
##
## HOW IT WORKS: it uses rockmove1_check.gd's helpers. Most cases look at the road a squadron's leading ship plans. A road
## "as before" ends at the dot nearest_level() takes. A ship may take the longer road only after it was stopped on the last
## leg of its road; where a case is about what happens then, _stopped() tells the ships so by hand. The Trace cases and the
## standard cases run on their own maps.
##
## WHO USES IT: run by hand with --test=rockmove2_who_check, on --map=trace and on --map=standard.

## Trace: where the reported squadron stood and the point none of the 8 nearest dots sees; the dot that sees it lies about
## 60,000 of road farther on.
const TRACE_FROM := Vector2(12710.0, 20336.0)
## The reported point.
const TRACE_POINT := Vector2(16448.0, 19916.0)
## Standard: a point whose road by the dot that sees it is about 10,100 longer than the near road.
const STD_POINT := Vector2(18654.0, 17488.0)
## Trace: points a Destroyer can stand at, whose road by a dot that sees them only 16 wide was taken before the mends.
const BIG_POINTS: Array[Vector2] = [Vector2(3750.0, 4250.0), Vector2(12250.0, 1250.0)]
## Standard: places around that point, tried in turn until a squadron's road ends out of the near dot's sight.
const OFFSETS: Array[Vector2] = [Vector2(0.0, 150.0), Vector2(0.0, 400.0), Vector2(200.0, 300.0), Vector2(400.0, 200.0), Vector2(0.0, 600.0), Vector2(400.0, 500.0), Vector2(-300.0, 500.0), Vector2(-200.0, 200.0), Vector2(200.0, 0.0), Vector2(-400.0, 300.0), Vector2(600.0, 300.0), Vector2(-2300.0, -1000.0), Vector2(-2300.0, -600.0), Vector2(200.0, 600.0)]


## Trace: points a road by a farther dot serves, and where the squadron starts (the dot the short road ends at), that a
## squadron gets to without that road too.
const EASY: Array = [[Vector2(12750.0, 9250.0), Vector2(11110.0, 5820.0)], [Vector2(27750.0, 8250.0), Vector2(27940.0, 5820.0)], [Vector2(27750.0, 9750.0), Vector2(30194.0, 11419.0)]]
## The same for points a squadron does not get to without that road.
const STUCK: Array = [[Vector2(3750.0, 4250.0), Vector2(6282.0, 6279.0)], [Vector2(16750.0, 12250.0), Vector2(20940.0, 11270.0)]]
## One more such point, flown and printed, not judged: enemy guns destroy the ships at the wall about 5 s after they come to
## rest there, before the game counts them as stopped (some 8 s for a squadron's ship), so the longer road is never taken.
const SHOT_DOWN: Array = [Vector2(12250.0, 1250.0), Vector2(12557.0, 3770.0)]
## Places less than 600 from a point, tried in turn for a second order near the first.
const NEAR_BY: Array[Vector2] = [Vector2(300.0, 0.0), Vector2(-300.0, 0.0), Vector2(0.0, 300.0), Vector2(0.0, -300.0), Vector2(350.0, 350.0), Vector2(-350.0, -350.0), Vector2(400.0, -300.0), Vector2(-400.0, 300.0), Vector2(150.0, 0.0), Vector2(0.0, 150.0), Vector2(-150.0, 0.0), Vector2(0.0, -150.0)]


## The cases, then the result (the parent calls it in the first frame).
func _run() -> void:
	if str(Game.opt("map", "standard")) == "trace":
		await _case_flights()
		await _case_forget()
		await _case_limit()
		await _case_big()
		await _case_crowd(TRACE_POINT, TRACE_FROM)
	else:
		await _case_others()
		await _case_crowd(STD_POINT, _near_of(STD_POINT))
	await _case_none()
	_end()


## Print the result and leave.
func _end() -> void:
	print("rockmove2_who_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("rockmove2_who_check: 0 failures")
	get_tree().quit()


## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("rockmove2_who_check: PASS %s" % case_name)
	else:
		fails += 1
		print("rockmove2_who_check: FAIL %s: %s" % [case_name, detail])


## rockmove1_check's fresh start, with move_dot on.
func _reset() -> void:
	super()
	Game.variants["move_dot"] = "on"


## The dot the planner takes for `p` at level `lv`, as before the rule.
func _near_of(p: Vector2, lv: int = 0) -> Vector2:
	return world.map.route.pos[world.map.route.nearest_level(p, lv)]


## Does the road `road` end as before the rule, at the near dot of level `lv`?
func _as_before(road: PackedVector2Array, lv: int = 0) -> bool:
	return road.size() >= 3 and road[road.size() - 2].distance_to(_near_of(road[road.size() - 1], lv)) < 1.0


## Is the end of the road `road` out of sight of the near dot?
func _blind(road: PackedVector2Array) -> bool:
	return road.size() >= 3 and not bool(world.map.route.clear_fn.call(road[road.size() - 1], _near_of(road[road.size() - 1])))


## Does some dot within 8,000 of `p` see it?
func _seen_by_some(p: Vector2) -> bool:
	var route := world.map.route
	return Array(route.pos).any(func(d: Vector2) -> bool: return d.distance_to(p) <= 8000.0 and bool(route.clear_fn.call(p, d)))


## Is the road `road`'s end one that only a dot farther out sees: the case the rule is for?
func _for_rule(road: PackedVector2Array) -> bool:
	return _blind(road) and _seen_by_some(road[road.size() - 1])


## Wait until the leading ship of `sq` holds a route ending within `by` of `to`, and give it back (empty after 900 ticks).
func _road_to(sq: Squad, to: Vector2, by: float = 1.0) -> PackedVector2Array:
	for i in 900:
		await get_tree().physics_frame
		var ships := _ships(sq)
		if ships.is_empty():
			continue
		var ai := ships[0].controller as PilotAI
		if ai != null and ai.path.size() >= 3 and ai.path[ai.path.size() - 1].distance_to(to) <= by:
			return ai.path.duplicate()
	return PackedVector2Array()


## Run `ticks` ticks.
func _wait(ticks: int) -> void:
	for i in ticks:
		await get_tree().physics_frame


## Drop the road `ai` holds, so that it plans again.
func _drop(ai: PilotAI) -> void:
	ai.path = PackedVector2Array()
	ai.path_goal = Vector2.INF


## Have every ship of `sq` plan again.
func _replan(sq: Squad) -> void:
	for s in _ships(sq):
		if s.controller is PilotAI:
			_drop(s.controller as PilotAI)


## Tell every ship of `sq` that holds a road that it was stopped on its last leg, and have it plan again.
func _stopped(sq: Squad) -> void:
	for s in _ships(sq):
		var ai := s.controller as PilotAI
		if ai != null and not ai.path.is_empty() and ai.has_method("pinned_on_last_leg"):
			ai.call("pinned_on_last_leg", ai.path[ai.path.size() - 1])
			_drop(ai)


## Write the mark of a stop into every ship of `sq` that holds a road, to that road's end and under whatever order it
## flies (the brain itself takes a stop only on the way to an ordered point), and have it plan again. Gives back how many
## ships were marked.
func _mark(sq: Squad) -> int:
	var n := 0
	for s in _ships(sq):
		var ai := s.controller as PilotAI
		if ai != null and not ai.path.is_empty():
			ai.set("_pin_to", ai.path[ai.path.size() - 1])
			ai.set("_pin_order", sq.order)
			_drop(ai)
			n += 1
	return n


## The road the leading ship of `sq` plans to within `by` of `to`, and the one it plans with the mark written in.
func _road_marked(sq: Squad, to: Vector2, by: float) -> PackedVector2Array:
	var road := await _road_to(sq, to, by)
	if road.is_empty() or _mark(sq) == 0:
		return PackedVector2Array()
	return await _road_to(sq, to, by)


## The road the leading ship of `sq` plans to `to`, and the one it plans after it was stopped.
func _road_after_stop(sq: Squad, to: Vector2, by: float = 1.0) -> PackedVector2Array:
	var road := await _road_to(sq, to, by)
	if road.is_empty():
		return road
	_stopped(sq)
	return await _road_to(sq, to, by)


## Fly 3 fighters from `from` to `point` with the rule as `word`, for up to 120 s: the tick the leading ship came within
## ANCHOR_NEAR (-1: never).
func _fly(from: Vector2, point: Vector2, word: String) -> int:
	_human()
	Game.variants["move_dot"] = word
	var sq := _spawn(0, 3, _open(from, 200.0))
	_move(sq, point)
	var to := _point(sq)
	for i in 7200:
		await get_tree().physics_frame
		var lead := _lead(sq)
		if lead == Vector2.INF:
			break
		if lead.distance_to(to) <= SquadronRules.ANCHOR_NEAR:
			return i
	return -1


## Trace: a Move that gets there without the rule is flown in the same time with it, and no longer look is made; a
## squadron that does not get there without it does with it.
func _case_flights() -> void:
	var route := world.map.route
	for c: Array in EASY:
		var off := await _fly(c[1], c[0], "off")
		var looked := route.looked_on
		var on := await _fly(c[1], c[0], "on")
		print("rockmove2_who_check: note: %s: %.1f s without the rule, %.1f s with it, %d looks" % [str(c[0]), float(off) / 60.0, float(on) / 60.0, route.looked_on - looked])
		_check("w8 %s is flown in today's time (within a tenth)" % str(c[0]), off >= 0 and on >= 0 and on <= off + off / 10, "off %d on %d" % [off, on])
		_check("w9 %s: a Move that is never stopped makes no longer look" % str(c[0]), route.looked_on == looked, str(route.looked_on - looked))
	for c: Array in STUCK:
		var on := await _fly(c[1], c[0], "on")
		print("rockmove2_who_check: note: %s: there with the rule after %.1f s" % [str(c[0]), float(on) / 60.0])
		_check("w10 %s: the squadron arrives" % str(c[0]), on >= 0, str(on))
	var shot := await _fly(SHOT_DOWN[1], SHOT_DOWN[0], "on")
	print("rockmove2_who_check: note: %s, not judged: %s" % [str(SHOT_DOWN[0]), ("there after %.1f s" % (float(shot) / 60.0)) if shot >= 0 else "not there"])


## A person's squadron of 3 at the start of the Trace case `c`, sent to its point by a Move.
func _sent(c: Array) -> Squad:
	_human()
	var sq := _spawn(0, 3, _open(c[1], 200.0))
	_move(sq, c[0])
	return sq


## A point less than 600 from `to` that a Fighter can stand at and that only a dot farther out sees (INF with none).
func _near_by(to: Vector2) -> Vector2:
	for off: Vector2 in NEAR_BY:
		var p := (to + off).round()
		if not world.asteroids.blocked(p, _radius("fighter") + SquadronRules.ROCK_PAD) and not bool(world.map.route.clear_fn.call(p, _near_of(p))) and _seen_by_some(p):
			return p
	return Vector2.INF


## How much room the leading ship of `sq` asks of a last leg to `to`: more than 0 while it may go round, -1 while not.
func _pad(sq: Squad, to: Vector2) -> float:
	var ship := _ships(sq)[0]
	return (ship.controller as PilotAI).sight_pad(ship, to)


## Trace: what a ship that was stopped keeps and what it forgets.
func _case_forget() -> void:
	var first: Array = STUCK[0]
	var sq := _sent(first)
	var to := _point(sq)
	var road := await _road_after_stop(sq, to)
	_check("w11 stopped: the next road goes by a dot that sees the point", not road.is_empty() and not _as_before(road), str(road))
	# A new order less than 600 away: to a ship it is the same goal and it keeps its road, so it is told to plan again (and
	# may plan to the old place still: it moves its own goal only when the new one is far from it).
	_move(sq, _near_by(to))
	var next := _point(sq)
	await _wait(5)
	_replan(sq)
	road = await _road_to(sq, next, 600.0)
	_check("w12 a new order less than 600 away: the short road again first", next.distance_to(to) > 1.0 and next.distance_to(to) < 600.0 and _for_rule(road) and _as_before(road), "%s %s" % [str(next), str(road)])
	# A squadron the game holds as blocked is asked about its hold, far from the stop.
	sq = _sent(first)
	await _road_after_stop(sq, to)
	var away := _pad(sq, to + Vector2(-3000.0, 0.0))
	var back := _pad(sq, to)
	_check("w14 a goal far from the stop (a blocked squadron's hold) takes the short road and keeps the stop", away < 0.0 and back > 0.0, "%.0f then %.0f" % [away, back])
	# A follower stopped on the way to its place by a leader far from the point.
	sq = _sent(first)
	await _road_to(sq, to)
	var ship := _ships(sq)[0]
	var slot := to + Vector2(1000.0, 0.0)
	(ship.controller as PilotAI).call("pinned_on_last_leg", slot)
	_check("w15 a stop on the way to a place far from the ordered point counts for nothing", _pad(sq, slot) < 0.0, str(_pad(sq, slot)))
	# A Ctrl order goes before the Move and is taken off again: the same order record comes back.
	sq = _sent(first)
	await _road_after_stop(sq, to)
	_order(OrderKinds.MOVE, [sq.id], "point", Order.point(_near_by(to)), "front")
	await _wait(5)
	_order(OrderKinds.STOP, [sq.id], "none", 0, "replace", {"entry": 0})
	await _wait(5)
	_check("w16 a Ctrl order in between forgets the stop", _point(sq).distance_to(to) < 1.0 and _pad(sq, to) < 0.0, "%s %.0f" % [str(_point(sq)), _pad(sq, to)])
	# The Deputy's Move.
	_human()
	sq = _spawn(0, 3, _open(first[1], 200.0))
	var why := world.orders.apply_now(Order.make(OrderKinds.MOVE, 0, OrderKinds.DEPUTY_SEAT, false, {}, [sq.id], "point", Order.point(first[0])))
	road = await _road_after_stop(sq, _point(sq))
	_check("w17 the Deputy's Move, stopped, plans the road it had", why == "" and int(sq.order.get("person", 0)) == 0 and _for_rule(road) and _as_before(road), "%s %s" % [why, str(road)])
	sq = _sent(first)
	road = await _road_after_stop(sq, to)
	var there := false
	for i in 7200:
		await get_tree().physics_frame
		if _lead(sq) != Vector2.INF and _lead(sq).distance_to(to) <= SquadronRules.ANCHOR_NEAR:
			there = true
			break
	await _wait(120)
	_put(sq, _open(first[1], 200.0))
	road = await _road_to(sq, to, 900.0)
	_check("w13 after arriving, the short road again first", there and _as_before(road), "there %s %s" % [str(there), str(road)])


## Trace, the reported point: the road by the dot that sees it is far longer than the limit, so a Move and a Hold keep the road
## they had, stopped or not.
func _case_limit() -> void:
	for kind: String in [OrderKinds.MOVE, OrderKinds.HOLD]:
		_human()
		var sq := _spawn(0, 3, _open(TRACE_FROM, 200.0))
		_order(kind, [sq.id], "point", Order.point(TRACE_POINT))
		var road := await _road_after_stop(sq, TRACE_POINT)
		_check("w1 a long way round is not taken: the %s keeps the road it had" % kind, _as_before(road), str(road))


## Standard: a Stop, a Retreat and an Escort plan as with the rule off, though the point they fly to is one that the 8
## nearest dots do not see.
func _case_others() -> void:
	var near := _near_of(STD_POINT)
	# Stop: the ships are moved off their stop points and fly back to them. (The leading ship is spawned 150 above the
	# place given.)
	var sq: Squad = null
	var road := PackedVector2Array()
	for off: Vector2 in OFFSETS:
		_human()
		sq = _spawn(0, 3, STD_POINT + off)
		await _wait(30)
		_order(OrderKinds.STOP, [sq.id], "none", 0)
		await _wait(30)
		_put(sq, _open(near, 200.0))
		road = await _road_marked(sq, STD_POINT + off, 900.0)
		if _for_rule(road):
			break
	_check("w2 a Stop, its ships marked, flies back by the road it had (to a place only a dot farther out sees)", _for_rule(road) and _as_before(road), "for the rule %s %s" % [str(_for_rule(road)), str(road)])
	# Retreat: the mothership is put where its dock point is that point.
	_human()
	sq = _spawn(0, 3, _open(near, 200.0))
	var ms := world.mothership(0)
	var home := ms.global_position
	ms.global_position = STD_POINT - (DockRefit.dock_point(ms, sq) - home)
	_order(OrderKinds.RETREAT, [sq.id], "none", 0)
	await _wait(30)
	var way := PackedVector2Array()
	for p: Vector2 in sq.engine.get("route", []):
		way.append(p)
	road = await _road_marked(sq, STD_POINT, 900.0)
	_check("w3 a Retreat, its ships marked, plans the road it had", _as_before(way) and _for_rule(road) and _as_before(road), "dock route %s, the leader's %s" % [str(way), str(road)])
	ms.global_position = home
	# Escort: the charge stands by that point.
	for off: Vector2 in OFFSETS:
		_human()
		var charge := _spawn(0, 1, STD_POINT + off)
		await _wait(30)
		var lead := _ships(charge)[0]
		sq = _spawn(0, 3, _open(near, 200.0))
		_order(OrderKinds.ESCORT, [sq.id], "unit", lead.uid)
		road = await _road_marked(sq, lead.global_position, 900.0)
		if _for_rule(road):
			break
	_check("w4 an Escort, its ships marked, flies by the road it had (to a place only a dot farther out sees)",_for_rule(road) and _as_before(road), "for the rule %s %s" % [str(_for_rule(road)), str(road)])


## Trace: a Destroyer takes no road whose last leg rocks cross at its own width, unless it is the road it had.
func _case_big() -> void:
	var radius := _radius("destroyer")
	var n := 0
	for point: Vector2 in BIG_POINTS:
		n += 1
		_human()
		var sq := _spawn(0, 1, _open(world.mothership(0).global_position + Vector2(1500.0, -1500.0), 400.0), "destroyer")
		_move(sq, point)
		var to := _point(sq)
		var road := await _road_after_stop(sq, to)
		var ok := road.size() >= 3
		if ok:
			var end := road[road.size() - 2]
			ok = bool(world.map.route.clear_pad_fn.call(to, end, radius + RouteGraph.ENTRY_MARGIN)) or _as_before(road, 3) or _as_before(road, RouteGraph.LEVEL_LANES)
		_check("w5.%d a Destroyer's road ends with a leg it fits, or as before" % n, ok, str(road))


## A point that no dot within 8,000 sees: the road ends as before. The place is the first of a grid that is free for a
## strike craft and that no dot sees.
func _case_none() -> void:
	var route := world.map.route
	var point := Vector2.INF
	for j in range(8, int(MapLayout.H / 500.0)):
		for i in range(8, int(MapLayout.W / 500.0)):
			var p := Vector2(float(i) * 500.0 + 250.0, float(j) * 500.0 + 250.0)
			if world.asteroids.blocked(p, _radius("fighter") + SquadronRules.ROCK_PAD):
				continue
			if route.pos.size() > 0 and not Array(route.pos).any(func(d: Vector2) -> bool: return d.distance_to(p) <= 8000.0 and bool(route.clear_fn.call(p, d))):
				point = p
				break
		if point != Vector2.INF:
			break
	_human()
	var sq := _spawn(0, 3, _open(world.mothership(0).global_position + Vector2(1500.0, -1500.0), 200.0))
	_move(sq, point)
	var to := _point(sq)
	var road := await _road_after_stop(sq, to)
	var ships := _ships(sq)
	var ai := ships[0].controller as PilotAI if not ships.is_empty() else null
	_check("w6 no dot sees %s: the road ends as before" % str(to), _as_before(road), "%s; the leader at %s holds %s to %s" % [str(road), str(_lead(sq)),
		str(ai.path) if ai != null else "-", str(ai.path_goal) if ai != null else "-"])


## Ten squadrons of one ship, on their way elsewhere, are sent to `point` in one tick: no tick searches for that one point
## more than twice.
func _case_crowd(point: Vector2, from: Vector2) -> void:
	var route := world.map.route
	_human()
	var squads: Array[Squad] = []
	for k in 10:
		squads.append(_spawn(0, 1, _open(from + Vector2(float(k % 5) * 250.0 - 500.0, float(k) * 120.0 - 500.0), 100.0)))
	var away := _open(world.mothership(0).global_position + Vector2(3000.0, 0.0), 200.0)
	for sq in squads:
		_move(sq, away)
	await _wait(90)
	for sq in squads:
		_move(sq, point)
	await _wait(90)
	var total := 0
	var most := 0
	var seen := route.looked_on
	# All ten are told in one tick that they were stopped, so all ten plan again at once.
	for sq in squads:
		_stopped(sq)
	for i in 120:
		await get_tree().physics_frame
		var now := route.looked_on - seen
		seen = route.looked_on
		total += now
		most = maxi(most, now)
	print("rockmove2_who_check: note: ten squadrons sent to %s: %d searches in 120 ticks, %d in the busiest tick" % [str(point), total, most])
	_check("w7 ten squadrons: at least one search and at most 2 in a tick", total >= 1 and most <= 2, "total %d most %d" % [total, most])

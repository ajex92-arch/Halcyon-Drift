extends Node
## WHAT THIS IS: the check of a person's Move onto a rock: the point they give is taken as the nearest free place outside
## the rock and the marks stand there ("move_free"); and, with "move_net" on, a Move that comes no nearer on the way still
## to fly counts as blocked, so that the order behind it starts.
##
## HOW IT WORKS: two kinds of run from one file. Without a match log it is a small match (no waves, no computer pilots, no
## jungle) in which team 0 is made a person's team by hand: orders go in with human = true and are carried out at once; both
## switches are on unless a case says otherwise. A squadron that goes round and round is made by hand (its leader is put to
## and fro and its route is written for it). Some cases let the ships really fly: a big ship from the top lane to the mid
## lane of the standard map, the same with a second click on the way, a point walled in with rocks of the check's own, and,
## with move_net off (as the standard rules have it), each place where a whole match found the fault. With --order-log it is a match in which a person's orders go through the queue, and
## with --replay the same match from that log: both runs make the same ships at the same tick, and the playback's own
## lines say whether they stayed equal. With --rm-old besides, the match runs with move_free off and the recording run
## also writes <file>.old, the log with that word taken out, as a recording made before the rule. Each case prints
## "rockmove1_check: PASS <name>" or "rockmove1_check: FAIL <name>: <what>"; the last lines are
## "rockmove1_check: <n> checks, <k> failures" and, only when k is 0, "rockmove1_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --map=trace --test=rockmove1_check
##   the same with --map=standard; and with --role=admiral --bot=input in place of --all-ai, once with --order-log=<file>
##   and once with --replay=<file>; the pair again with --rm-old, --variant=move_free:off on the first and
##   --replay=<file>.old on the second; with --rm-loop it prints the flight round a rock and judges nothing
##
## WHO USES IT: main.gd loads it for --test=rockmove1_check; the lead's check list runs it.

## The places of the two Halcyon maps where a whole match of a person's orders found the fault, by map id.
const FOUND := {"trace": [Vector2(17853.0, 36188.0), Vector2(16823.0, 21080.0), Vector2(20302.0, 28002.0)], "standard": [Vector2(3000.0, 8659.0)]}
## Where the leading ship stood when the whole match saw it far from each of these places.
const SEEN_AT := {Vector2(17853.0, 36188.0): Vector2(14449.0, 33262.0), Vector2(16823.0, 21080.0): Vector2(20015.0, 23861.0), Vector2(20302.0, 28002.0): Vector2(22690.0, 25149.0), Vector2(3000.0, 8659.0): Vector2(5155.0, 9053.0)}
## A place where the match also saw the leading ship standing against the rock, 460 from its point.
const ALSO_SEEN := {Vector2(20302.0, 28002.0): Vector2(20558.0, 28383.0)}
## The places the point rule alone does not cure: the point was only just inside a rock's clearance, and the flight goes
## round the rock between (the pilots' route flying, not changed here). Their flight is printed and not judged.
const NOT_REACHED: Array[Vector2] = [Vector2(3000.0, 8659.0)]
## The most a taken point may lie past the nearest free one (the test's clearance and step on top of the rule's).
const SLACK := 90.0
## The clearance past a ship's radius that the nearest free point is measured with.
const CLEARANCE := 30.0
## The last tick of the match of the logged runs.
const MATCH_END := 7200

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0
## True once the cases have started.
var _started := false
## True in the two logged runs.
var _match := false
## The inert enemies of the running case (kept seen on every awaited tick).
var _enemies: Array = []
## The logged match: the squadron whose Move goes onto the rock, the place it waits to go to next and the second squadron.
var _mover: Squad = null
## The point of the waiting Move of the logged match.
var _next := Vector2i.ZERO
## The squadron given the Hold of the logged match.
var _holder: Squad = null
## The rock the orders of the logged match are aimed into.
var _rock := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	_match = Game.options.has("order-log") or Game.options.has("replay")


## The cases start in the first frame; the logged match is stepped every tick.
func _physics_process(_dt: float) -> void:
	if world == null:
		return
	if _match:
		_step_match()
		return
	if _started:
		return
	_started = true
	_run()


## Every group of cases, then the result; with --rm-loop the prints of the flight round a rock instead.
func _run() -> void:
	if Game.options.has("rm-loop"):
		await _probe_loop()
		print("rockmove1_check: probe done")
		get_tree().quit()
		return
	_cases_point()
	_cases_room()
	_cases_mark()
	_cases_net()
	_case_new_leader()
	if str(Game.opt("map", "standard")) == "standard":
		await _case_lanes("f1", false)
		await _case_lanes("f2", true)
	await _case_found()
	await _case_walled()
	await _cases_parked()
	_end()


## Print the result and leave.
func _end() -> void:
	print("rockmove1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("rockmove1_check: 0 failures")
	get_tree().quit()


## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("rockmove1_check: PASS %s" % case_name)
	else:
		fails += 1
		print("rockmove1_check: FAIL %s: %s" % [case_name, detail])


# --- helpers ----------------------------------------------------------------------

## Team `t`'s production.
func _prod(t: int) -> Production:
	return world.teams[t].production


## Take every bought ship out and clear the records; both teams are the computer's again, the switches are on.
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
	Game.variants["move_free"] = "on"
	Game.variants["move_net"] = "on"


## A fresh start with team 0 a person's team.
func _human() -> void:
	_reset()
	world.teams[0].admiral = "human"
	world.teams[0].treasury = 5000.0


## A squadron of `count` ships of hull `hull` of team `t` standing at `at`, its rally there too.
func _spawn(t: int, count: int, at: Vector2, hull: String = "fighter") -> Squad:
	var it := _prod(t).spawn_now(hull, count)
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


## Mark every enemy of the case as seen by team 0.
func _show_enemies() -> void:
	for e: Variant in _enemies:
		if is_instance_valid(e):
			(e as Ship).visible_mask |= 1


## One order of team 0 with human = true, carried out at once. A refusal is printed.
func _order(kind: String, ids: Array, target_kind: String, target: Variant, mode: String = "replace", settings: Dictionary = {}) -> void:
	var o := Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, settings, ids, target_kind, target)
	if mode != "replace":
		o["mode"] = mode
	_show_enemies()
	var why := world.orders.apply_now(o)
	if why != "":
		print("rockmove1_check: note: %s refused: %s" % [kind, why])


## A Move of `sq` to `to`.
func _move(sq: Squad, to: Vector2, mode: String = "replace") -> void:
	_order(OrderKinds.MOVE, [sq.id], "point", Order.point(to), mode)


## The point of the standing order of `sq` (INF with none).
func _point(sq: Squad) -> Vector2:
	return SquadronThink.point_of(sq.order.get("target")) if sq.order.has("target") else Vector2.INF


## The radius of a ship of hull `hull`.
func _radius(hull: String) -> float:
	return float(Ships.get_def(hull)["radius"])


## The distance from `p` to the nearest place a circle of radius `r` clears every rock, looked for all round (0 when `p` is
## one, INF with none within 2,500 on the map); with `lane` the place must be on an open lane too.
func _nearest_free(p: Vector2, r: float, lane: bool = false) -> float:
	if not world.asteroids.blocked(p, r):
		return 0.0
	var inside := Rect2(Vector2.ZERO, Vector2(MapLayout.W, MapLayout.H)).grow(-r)
	for ring in range(1, 251):
		for k in 180:
			var q := p + Vector2.from_angle(TAU * float(k) / 180.0) * (float(ring) * 10.0)
			if inside.has_point(q) and (not lane or world.map.in_open_lane(q)) and not world.asteroids.blocked(q, r):
				return float(ring) * 10.0
	return INF


## How far from its point the farthest of `count` ships of hull `hull` has its place in the shape, clicked at `at`.
func _reach(hull: String, count: int, at: Vector2) -> float:
	var shape := SquadEngine.effective_formation(0, SquadEngine.in_jungle(world, at))
	var far := 0.0
	for k in count:
		far = maxf(far, SquadEngine.slot_offset(shape, k, SquadEngine.spacing(_radius(hull))).length())
	return far


## A place at or near `from` with no rock within `r` of it.
func _open(from: Vector2, r: float) -> Vector2:
	if not world.asteroids.blocked(from, r):
		return from.round()
	for ring in range(1, 400):
		for k in 64:
			var q := (from + Vector2.from_angle(TAU * float(k) / 64.0) * (float(ring) * 50.0)).round()
			if q.x > r and q.y > r and q.x < MapLayout.W - r and q.y < MapLayout.H - r and not world.asteroids.blocked(q, r):
				return q
	return from.round()


## The live rock, not an ore rock, of radius `least` or more that is nearest `from` (the largest when there is none such).
func _big_rock(from: Vector2, least: float) -> int:
	var a := world.asteroids
	var best := -1
	var near := INF
	var widest := 0
	for i in a.pos.size():
		if a.alive[i] == 0 or a.node_rock[i] == 1:
			continue
		if a.rad[i] > a.rad[widest]:
			widest = i
		if a.rad[i] >= least and from.distance_to(a.pos[i]) < near:
			near = from.distance_to(a.pos[i])
			best = i
	return best if best >= 0 else widest


## The middle of a gap between two rocks too narrow for a ship of radius `r` (INF when the map has none).
func _narrow_gap(r: float) -> Vector2:
	var a := world.asteroids
	var near := PackedInt32Array()
	for i in a.pos.size():
		if a.alive[i] == 0 or a.rad[i] < 120.0:
			continue
		a.nearby(a.pos[i], a.rad[i] + 400.0, near)
		for j in near:
			if j <= i or a.alive[j] == 0 or a.rad[j] < 120.0:
				continue
			var gap := a.pos[i].distance_to(a.pos[j]) - a.rad[i] - a.rad[j]
			if gap > 2.0 and gap < 2.0 * r - 4.0:
				var way := (a.pos[j] - a.pos[i]).normalized()
				return (a.pos[i] + way * (a.rad[i] + gap * 0.5)).round()
	return Vector2.INF


## Was the click `click`, inside a rock or too close to one, taken as `got`: a place where a ship of hull `hull` stands clear
## of every rock, and no farther from the click than the nearest such place (for a big ship on the standard map the nearest
## on an open lane, when there is one), the reach of its shape and a little?
func _taken_free(case_name: String, click: Vector2, got: Vector2, hull: String = "fighter") -> void:
	var r := _radius(hull)
	var was := world.asteroids.blocked(click, r)
	var free := got != Vector2.INF and not world.asteroids.blocked(got, r)
	var least := _nearest_free(click, r + CLEARANCE)
	var big := int(Ships.get_def(hull)["size"]) > Rules.SIZE_SMALL
	if big and not JungleBigFeature.new_map_levels():
		var lane := _nearest_free(click, r + CLEARANCE, true)
		if lane < INF:
			least = lane
	var most := least + _reach(hull, 1 if big else 3, click) + SLACK
	_check(case_name, was and free and got.distance_to(click) <= most,
		"click %s (blocked %s) taken as %s (clear %s), %.0f away, nearest free %.0f, at most %.0f" % [str(click), str(was), str(got), str(free), got.distance_to(click), least, most])


# --- 1: the point ------------------------------------------------------------------

## p1 to p12: where a click into a rock goes.
func _cases_point() -> void:
	var middle := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 600.0)
	var rock := _big_rock(middle, 150.0)
	var centre := world.asteroids.pos[rock].round()
	var edge := (world.asteroids.pos[rock] + Vector2.RIGHT * (world.asteroids.rad[rock] - 10.0)).round()
	_human()
	var sq := _spawn(0, 3, middle)
	_move(sq, centre)
	_taken_free("p1 a Move into the middle of a big rock", centre, _point(sq))
	_move(sq, edge)
	_taken_free("p2 a Move just inside a rock's edge", edge, _point(sq))
	var hull := "fighter"
	var gap := _narrow_gap(_radius(hull))
	if gap == Vector2.INF:
		hull = "destroyer"
		gap = _narrow_gap(_radius(hull))
	_human()
	sq = _spawn(0, 1 if hull == "destroyer" else 3, middle, hull)
	_move(sq, gap)
	_taken_free("p3 a Move between two rocks, too narrow for a %s" % hull, gap, _point(sq), hull)
	_human()
	sq = _spawn(0, 3, middle)
	var map := str(Game.opt("map", "standard"))
	var n := 0
	for place: Vector2 in FOUND.get(map, []):
		n += 1
		var depth := -INF
		for i in world.asteroids.pos.size():
			if world.asteroids.alive[i] == 1:
				depth = maxf(depth, world.asteroids.rad[i] - place.distance_to(world.asteroids.pos[i]))
		print("rockmove1_check: note: place %d of %s %s is %.0f inside the nearest rock" % [n, map, str(place), depth])
		_move(sq, place)
		var near := _radius("fighter")
		if world.asteroids.blocked(place, near):
			_taken_free("p4.%d the found place %s" % [n, str(place)], place, _point(sq))
		elif world.asteroids.blocked(place, near + CLEARANCE):
			_check("p4.%d the found place %s is too near a rock and is moved clear" % [n, str(place)], _point(sq) != place and not world.asteroids.blocked(_point(sq), near + CLEARANCE),
				"taken as %s" % str(_point(sq)))
		else:
			_check("p4.%d the found place %s is free and stays" % [n, str(place)], _point(sq) == place, "taken as %s" % str(_point(sq)))
	_human()
	sq = _spawn(0, 3, middle)
	var open := _open(middle + Vector2(1500.0, 700.0), 200.0)
	_move(sq, open)
	_check("p5 a free point stays exactly where it was clicked", _point(sq) == open, "clicked %s, got %s" % [str(open), str(_point(sq))])
	_move(sq, centre, "append")
	var waiting: Vector2 = SquadronThink.point_of((sq.order_list[0] as Dictionary).get("target")) if not sq.order_list.is_empty() else Vector2.INF
	_taken_free("p6 a waiting Move (Then) into a rock", centre, waiting)
	_human()
	sq = _spawn(0, 3, middle)
	_order(OrderKinds.HOLD, [sq.id], "point", Order.point(centre))
	_taken_free("p7 a Hold at a point in a rock", centre, _point(sq))
	_order(OrderKinds.DEFEND, [sq.id], "point", Order.point(centre))
	_taken_free("p8 a Defend of a point in a rock", centre, SquadronThink.point_of(sq.goal.get("target")) if sq.goal.has("target") else Vector2.INF)
	_human()
	var item := _prod(0).add_ship("fighter", 3)
	_order(OrderKinds.FIRST_ORDER, [], "item", str(item["id"]), "replace", {"order": OrderKinds.MOVE, "at": "point", "x": int(centre.x), "y": int(centre.y)})
	var first: Dictionary = item.get("first", {})
	_taken_free("p9 the first order of ships being built", centre, SquadronThink.point_of(first.get("target")) if first.has("target") else Vector2.INF)
	_reset()
	sq = _spawn(0, 3, middle)
	_move(sq, centre)
	_check("p10 a computer's Move into a rock stays as sent", _point(sq) == centre, "got %s" % str(_point(sq)))
	_human()
	Game.variants["move_free"] = "off"
	sq = _spawn(0, 3, middle)
	_move(sq, centre)
	_check("p11 switch off: the point stays as clicked", _point(sq) == centre, "got %s" % str(_point(sq)))
	_human()
	sq = _spawn(0, 1, middle, "destroyer")
	_move(sq, edge)
	_taken_free("p12 a Destroyer stands farther out", edge, _point(sq), "destroyer")


# --- 1b: room for the whole squadron, and the marks ------------------------------------------

## p13 and p14: the shape has room round the point too, and a big ship takes a place on an open lane.
func _cases_room() -> void:
	var middle := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 600.0)
	var centre := world.asteroids.pos[_big_rock(middle, 150.0)].round()
	_human()
	var sq := _spawn(0, 3, middle)
	_move(sq, centre)
	var r := _radius("fighter") + CLEARANCE
	var reach := _reach("fighter", 3, centre)
	var narrow := _nearest_free(centre, r)
	# (20 more than the reach: the search walks in steps of 10.)
	if _nearest_free(centre, r + reach) <= narrow + reach + 20.0:
		_check("p13 the ships' places round the point are clear as well", not world.asteroids.blocked(_point(sq), r + reach),
			"taken as %s, reach %.0f, nearest free %.0f, %.0f away" % [str(_point(sq)), reach, narrow, _point(sq).distance_to(centre)])
	else:
		print("rockmove1_check: note: p13 not tried, no place with room for the shape near %s" % str(centre))
	if JungleBigFeature.new_map_levels():
		_case_jungle_edge(middle)
		return
	# A rock whose nearest free place for a Destroyer is off the lanes while one on a lane is near.
	var big := _radius("destroyer") + CLEARANCE
	var a := world.asteroids
	var click := Vector2.INF
	for i in a.pos.size():
		if a.alive[i] == 0 or a.rad[i] < 150.0:
			continue
		var c := a.pos[i].round()
		var near := INF
		var on_lane := INF
		for ring in range(1, 61):
			for k in 72:
				var q := c + Vector2.from_angle(TAU * float(k) / 72.0) * (float(ring) * 25.0)
				if not a.blocked(q, big):
					near = minf(near, float(ring) * 25.0)
					if world.map.in_open_lane(q):
						on_lane = minf(on_lane, float(ring) * 25.0)
			if on_lane < INF:
				break
		if on_lane < INF and on_lane >= near + 200.0:
			click = c
			break
	if click == Vector2.INF:
		print("rockmove1_check: note: p14 not tried, the map has no rock with a lane place behind a nearer one")
		return
	_human()
	sq = _spawn(0, 1, middle, "destroyer")
	_move(sq, click)
	_check("p14 a Destroyer takes a place on an open lane", _point(sq) != click and world.map.in_open_lane(_point(sq)) and not a.blocked(_point(sq), _radius("destroyer")),
		"click %s taken as %s, on a lane %s" % [str(click), str(_point(sq)), str(world.map.in_open_lane(_point(sq)))])


## p15 (the new map, where a big ship has jungle roads of its own): a Destroyer clicked at the edge of a jungle rock, with a
## free place beside it and a lane place much farther off, stays in the jungle.
func _case_jungle_edge(middle: Vector2) -> void:
	var big := _radius("destroyer") + CLEARANCE
	var a := world.asteroids
	var click := Vector2.INF
	var near := INF
	for i in a.pos.size():
		if a.alive[i] == 0 or a.rad[i] < 150.0:
			continue
		for k in 8:
			var q := (a.pos[i] + Vector2.from_angle(TAU * float(k) / 8.0) * a.rad[i]).round()
			if not SquadEngine.in_jungle(world, q) or not a.blocked(q, big):
				continue
			var beside := _nearest_free(q, big)
			if beside > 300.0:
				continue
			var lane := _nearest_free(q, big, true)
			if lane < INF and lane >= beside + 400.0:
				click = q
				near = beside
				break
		if click != Vector2.INF:
			break
	if click == Vector2.INF:
		_check("p15 a jungle rock with a lane place behind a nearer one is on the map", false, "none found")
		return
	_human()
	var sq := _spawn(0, 1, middle, "destroyer")
	_move(sq, click)
	var got := _point(sq)
	_check("p15 a Destroyer clicked at a jungle rock's edge stays in the jungle", SquadEngine.in_jungle(world, got) and not a.blocked(got, _radius("destroyer")) \
			and got.distance_to(click) <= near + _reach("destroyer", 1, click) + SLACK, "click %s taken as %s, %.0f away (nearest free %.0f), in the jungle %s" % [str(click), str(got), got.distance_to(click), near, str(SquadEngine.in_jungle(world, got))])


## k1 to k3: the marks of a Move into a rock stand where the ships go (OrderFeedback; the pause's line asks the same).
func _cases_mark() -> void:
	var middle := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 600.0)
	var centre := world.asteroids.pos[_big_rock(middle, 150.0)].round()
	_human()
	var sq := _spawn(0, 3, middle)
	_move(sq, centre)
	var t := int(sq.order.get("tick", -1))
	var line := {"kind": OrderKinds.MOVE, "tick": t, "apply_tick": t, "subjects": [sq.id], "target_kind": "point", "target": Order.point(centre)}
	var fb := OrderFeedback.new()
	_check("k1 the dashed line of a moved Move stands", fb.line_starts(world, line).size() == 1, "order %s, noted %s" % [str(sq.order), str(line)])
	var ends: Array = fb.call("line_pairs", world, line) if fb.has_method("line_pairs") else []
	_check("k2 the line ends where the squadron goes", ends.size() == 1 and ends[0][1] == _point(sq), "ends %s, order %s" % [str(ends), str(_point(sq))])
	var shown: Variant = fb.call("shown_place", world, sq, centre) if fb.has_method("shown_place") else null
	_check("k3 the ring and the pause's mark are put where the squadron goes", shown is Vector2 and shown == _point(sq), "shown %s, order %s" % [str(shown), str(_point(sq))])


# --- 2: the net under it ----------------------------------------------------------------

## The row of the alert list for `sq` being blocked ({} with none).
func _blocked_row(sq: Squad) -> Dictionary:
	for a: Dictionary in world.alerts[0].live(world.tick_count):
		if str(a["kind"]) == "squadron_blocked" and str(a["key"]).ends_with("|%d" % sq.id):
			return a
	return {}


## Write the route of the leading ship of `sq` to `to` by the corners `road`; with no corner it flies straight.
func _route(sq: Squad, road: Array, to: Vector2) -> void:
	var ai := _ships(sq)[0].controller as PilotAI
	if ai == null:
		_check("the leading ship has a pilot brain to write a route into", false, str(_ships(sq)[0].controller))
		return
	var path := PackedVector2Array()
	for c: Vector2 in road:
		path.append(c)
	if not road.is_empty():
		path.append(to)
	ai.path = path
	ai.path_i = 0
	ai.path_goal = to if not road.is_empty() else Vector2.INF


## How many "squadron_blocked" events team 0 has had since `cursor`.
func _blocked_since(cursor: int) -> int:
	var n := 0
	for e: Dictionary in world.events_rts.read_from(0, cursor):
		if str(e["kind"]) == "squadron_blocked":
			n += 1
	return n


## A squadron of team 0 with a Move to a far place and, with `waiting`, a second Move behind it, thought once; "how" says
## what its leader does in each of `steps` steps of 600 ticks: "loop" (to and fro on a route that stays as long), "flip"
## (the same, the route there in every other step only), "longer" (the same, planned a much longer way round in every
## other step), "detour" (along a route that first leads away), "near" (400 nearer), "stand", "fight" (round its point
## with an enemy in reach). "who" is "person", "computer" or "off" (a person with move_net off, as the standard rules have
## it). Returns [order point, far place, next place, events, blocked mark, alert row, engine notes].
func _net_case(who: String, how: String, steps: int, waiting: bool) -> Array:
	if who == "computer":
		_reset()
	else:
		_human()
	if who == "off":
		Game.variants["move_net"] = "off"
	var saved := world.tick_count
	var start := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 600.0)
	var far := _open(start + Vector2(9000.0, 0.0), 200.0)
	var then := _open(start + Vector2(0.0, 5000.0), 200.0)
	var sq := _spawn(0, 3, start)
	var foe: Ship = null
	if how == "fight":
		var enemy := _spawn(1, 1, start + Vector2(300.0, 0.0))
		foe = _ships(enemy)[0]
		foe.controller = null
		_enemies.append(foe)
		# No frame runs in this case, so the new ship is not in the spatial hash: the target is handed to the first think.
		sq.engine["target"] = foe.uid
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, far)
	if waiting:
		_move(sq, then, "append")
	# (The loop is wide enough that the older rule, a leader that stayed within 300, does not call it standing.)
	var spots: Array = [start + Vector2(0.0, -500.0), start + Vector2(0.0, 500.0)]
	var corner := start + Vector2(1500.0, 0.0)
	var aside := start + Vector2(-3000.0, 0.0)
	var away := start + Vector2(-5000.0, 0.0)
	if how == "loop" or how == "flip" or how == "longer":
		_route(sq, [corner], far)
	elif how == "detour":
		_route(sq, [away, away + Vector2(0.0, 5000.0)], far)
	_show_enemies()
	SquadronThink.think(world, sq)
	for i in steps:
		var lead := _lead(sq)
		if how == "loop" or how == "flip" or how == "longer":
			_put(sq, spots[i % 2])
			if how == "flip":
				_route(sq, [] if i % 2 == 0 else [corner], far)
			elif how == "longer":
				_route(sq, [aside, corner] if i % 2 == 0 else [corner], far)
		elif how == "fight":
			_put(sq, far + (lead - far).rotated(0.7))
		elif how == "detour":
			_put(sq, lead + (away - lead).normalized() * 400.0)
		elif how == "near":
			_put(sq, lead + (far - lead).normalized() * 400.0)
		if foe != null:
			foe.global_position = _lead(sq) + Vector2(300.0, 0.0)
			foe.velocity = Vector2.ZERO
		_show_enemies()
		world.tick_count += 600
		SquadronThink.think(world, sq)
	var row := _blocked_row(sq)
	world.tick_count = saved
	return [_point(sq), far, then, _blocked_since(cursor), bool(sq.engine.get("blocked", false)), row, sq.engine]


## n1 to n12 and al1 to al4: a Move that comes no nearer, and what the person is told.
func _cases_net() -> void:
	var r := _net_case("person", "loop", 1, true)
	_check("n1a going round for 10 seconds is not yet blocked", r[0] == r[1] and r[3] == 0, str(r))
	r = _net_case("person", "loop", 2, true)
	_check("n1 after 20 seconds round a loop the waiting order starts, one alert", r[0] == r[2] and r[3] == 1, str(r))
	_row_check("al1 the row and its words, with an order waiting", r[5], "It goes on to its next order.")
	r = _net_case("person", "loop", 3, false)
	_check("n2 with nothing behind, it holds as a blocked squadron, one alert", r[0] == r[1] and r[3] == 1 and r[4], str(r))
	_row_check("al2 the row and its words, with nothing waiting", r[5], "It holds and tries again.")
	r = _net_case("person", "near", 4, true)
	_check("n3 a squadron that comes nearer is not blocked", r[0] == r[1] and r[3] == 0, str(r))
	r = _net_case("person", "fight", 3, true)
	_check("n4 with an enemy in reach it is not blocked", r[0] == r[1] and r[3] == 0, str(r))
	r = _net_case("computer", "loop", 2, true)
	_check("n5 a computer's squadron keeps its order", r[0] == r[1], str(r))
	r = _net_case("off", "loop", 3, true)
	_check("n6 move_net off: it goes round as before, nothing blocked and no count kept", r[0] == r[1] and r[3] == 0 and not r[4] and not r[6].has("net_t"), str(r))
	r = _net_case("off", "stand", 3, false)
	_check("n11 move_net off: a squadron that stands gets no alert row", r[5].is_empty(), str(r))
	r = _net_case("person", "stand", 2, true)
	_check("n7 a squadron that stands: blocked once, then the waiting order starts", r[0] == r[2] and r[3] == 1, str(r))
	r = _net_case("person", "detour", 4, true)
	_check("n8 a route that first leads away is no block", r[0] == r[1] and r[3] == 0, str(r))
	r = _net_case("person", "flip", 6, true)
	_check("n9 a loop that is now routed, now straight, is blocked all the same", r[0] == r[2] and r[3] == 1, str(r))
	r = _net_case("person", "longer", 9, true)
	_check("n10 a loop whose route is planned longer again and again is blocked all the same", r[0] == r[2] and r[3] == 1, str(r))
	r = _net_case("person", "stand", 6, false)
	_check("al3 one order is said at most once a minute", r[3] == 1, str(r))
	r = _net_case("person", "stand", 7, true)
	_check("al4 a second order that is given up within the same minute is said too", r[3] == 2, str(r))
	r = _net_case("person", "longer", 9, false)
	_check("n12 while it is held, the new starts its way used up come back", r[4] and int(r[6].get("net_again", -1)) == 0, str(r))

## One check of the alert row `row`: its line and the second line under the mouse.
func _row_check(case_name: String, row: Dictionary, tip: String) -> void:
	_check(case_name, str(row.get("text", "")) == "Way blocked: Fighter x3" and str(row.get("tip", "")) == "It cannot reach the point. " + tip, str(row))


## g1: the leading ship dies and the next one is farther back: it is measured from where it is.
func _case_new_leader() -> void:
	_human()
	var saved := world.tick_count
	var start := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 600.0)
	var far := _open(start + Vector2(9000.0, 0.0), 200.0)
	var sq := _spawn(0, 3, start)
	var ships := _ships(sq)
	ships[1].global_position = start + Vector2(-3000.0, 0.0)
	ships[2].global_position = start + Vector2(-3000.0, 200.0)
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, far)
	SquadronThink.think(world, sq)
	world.combat.kill_silently(ships[0])
	for i in 4:
		var lead := _lead(sq)
		_put(sq, lead + (far - lead).normalized() * 400.0)
		world.tick_count += 600
		SquadronThink.think(world, sq)
	world.tick_count = saved
	_check("g1 a new leading ship farther back that comes nearer is not blocked", _point(sq) == far and _blocked_since(cursor) == 0 and not bool(sq.engine.get("blocked", false)),
		"order %s, %d alerts, blocked %s" % [str(_point(sq)), _blocked_since(cursor), str(sq.engine.get("blocked", false))])


# --- a big ship from lane to lane, flown ------------------------------------------------

## f1 and f2 (standard map): a big ship sent from the top lane to the mid lane goes a long way round; it is never blocked on
## it and it arrives. With `again` (f2) it is clicked a second time, 1,500 from the first point, while it is still on its way
## out: the pilot keeps the old route for so near a point, and the net must not measure that in a straight line.
func _case_lanes(case_name: String, again: bool) -> void:
	_human()
	# (A little left of the map's middle, so that the way round goes by our own base and not the enemy's.)
	var from := _open(Vector2(18000.0, 4200.0), 250.0)
	var to := _open(Vector2(18800.0, 14200.0), 250.0)
	var sq := _spawn(0, 1, from, "flak")
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, to)
	var at := -1
	var widest := 0.0
	var left := from.distance_to(to)
	for i in 18000:
		await get_tree().physics_frame
		var lead := _lead(sq)
		if i % 600 == 0:
			_note_flight(case_name, i, sq, to)
		if lead == Vector2.INF:
			break
		if again and i == 300:
			to = _open(to + Vector2(1500.0, 0.0), 250.0)
			_move(sq, to)
		left = lead.distance_to(to)
		widest = maxf(widest, left)
		if bool(sq.engine.get("blocked", false)) or _blocked_since(cursor) > 0:
			break
		if left <= 1500.0:
			at = i
			break
	_check("%s a big ship from the top lane to the mid lane%s is never blocked and arrives" % [case_name, ", clicked again on the way," if again else ""], at >= 0 and _blocked_since(cursor) == 0,
		"arrived after %d ticks, %d alerts, %.0f left, farthest %.0f in a straight line" % [at, _blocked_since(cursor), left, widest])
	print("rockmove1_check: note: %s took %d ticks, the farthest point of the way %.0f in a straight line from the end" % [case_name, at, widest])


# --- parked squadrons -----------------------------------------------------------------

## With move_net on, all flown by the real brains. s1 to s3, s5 and s6: a squadron that has arrived is not blocked,
## although its leading ship stands at its own place in the shape, more than ANCHOR_NEAR from the point (a Destroyer in
## the Wedge, Fighters in Loose, a Battlecruiser in Line; s5 and s6 the Battlecruiser after a short hop). s7: a Destroyer
## in Loose that arrives in a fight with an order waiting goes on to it once it is calm. s8: a squadron that loses its
## leader after it arrived says nothing. s4 (Trace): a point that no road reaches is said, and again a minute later at the
## soonest. The last three leave rocks of their own: s9, a parked ship pushed behind a rock is said; s10, so is one that
## keeps moving there (by the net); s11, a Battlecruiser that flies out to its place with a rock between it and the point
## is not.
func _cases_parked() -> void:
	await _case_parked("s1", "destroyer", 1, Formations.WEDGE)
	await _case_parked("s2", "fighter", 3, Formations.LOOSE)
	await _case_parked("s3", "battlecruiser", 1, Formations.LINE)
	# (A short hop: a heavy hull arrives slowly and takes more than BLOCKED_TICKS to get from the point to its place.)
	await _case_parked("s5", "battlecruiser", 1, Formations.LINE, Vector2(0.0, -1500.0))
	await _case_parked("s6", "battlecruiser", 1, Formations.LOOSE, Vector2(0.0, -1500.0))
	await _case_fight_then()
	await _case_leader_lost()
	if str(Game.opt("map", "standard")) == "trace":
		await _case_unreached()
	await _case_pushed()
	_case_behind_moving()
	await _case_flies_out()


## A free point near our side and another 4,000 across the way to the middle from it.
func _park_points() -> Array:
	var home := world.mothership(0).global_position
	var mid := Vector2(MapLayout.W, MapLayout.H) * 0.5
	var start := _open(home.lerp(mid, 0.45), 1200.0)
	return [start, _open(start + (mid - home).normalized().orthogonal() * 4000.0, 1200.0)]


## Send `sq` to `to` and wait (two and a half minutes at most) until it has been marked arrived for `after` ticks.
func _park(sq: Squad, to: Vector2, after: int) -> bool:
	_move(sq, to)
	var arrived := -1
	for i in 9000:
		await get_tree().physics_frame
		if arrived < 0 and bool(sq.engine.get("anchored", false)):
			arrived = world.tick_count
		if arrived >= 0 and world.tick_count - arrived >= after:
			return true
	return false


## Where the leading ship of `sq` stands when it is parked at `to`: its place in the shape.
func _place(sq: Squad, to: Vector2) -> Vector2:
	var e := sq.engine
	return to + SquadEngine.slot_offset(int(e.get("shape", 0)), 0, float(e.get("spacing", 110.0))).rotated(deg_to_rad(float(e.get("heading", 0.0))))


## s7's enemy at `at`: a Support Frigate without a pilot.
func _foe_at(at: Vector2) -> Ship:
	var foe := _ships(_spawn(1, 1, at, "support"))[0]
	foe.controller = null
	foe.hull_max = 1.0e9
	foe.hull = 1.0e9
	_enemies.append(foe)
	return foe


## s7: an enemy (held where it is, and set there again when it dies) keeps the Destroyer in a fight at the point for half
## a minute; then the enemy goes, the ship stands at its own place, 855 from the point, and the waiting Move has to start.
func _case_fight_then() -> void:
	_human()
	var pts := _park_points()
	var to: Vector2 = pts[1]
	var then := _open(to + Vector2(0.0, 3000.0), 200.0)
	var sq := _spawn(0, 1, pts[0], "destroyer")
	await get_tree().physics_frame
	_order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, "replace", {"formation": Formations.LOOSE})
	var spot := to + Vector2(900.0, 0.0)
	var foe := _foe_at(spot)
	_move(sq, to)
	_move(sq, then, "append")
	var arrived := -1
	var shot_at := 0
	for i in 12600:
		if not is_instance_valid(foe) or not foe.alive:
			foe = _foe_at(spot)
			print("rockmove1_check: note s7: its enemy died too early, at tick %d, and another was put there" % world.tick_count)
		foe.global_position = spot
		foe.velocity = Vector2.ZERO
		_show_enemies()
		await get_tree().physics_frame
		if arrived < 0 and bool(sq.engine.get("anchored", false)):
			arrived = world.tick_count
		if arrived >= 0 and int(sq.engine.get("target", 0)) != 0:
			shot_at += 1
		if arrived >= 0 and world.tick_count - arrived >= 1800:
			break
	var fought := shot_at > 900
	var waited := _point(sq) == to
	if is_instance_valid(foe) and foe.alive:
		world.combat.kill_silently(foe)
	# The fight leaves it anywhere near the point; where it parks is its place.
	_put(sq, _place(sq, to))
	var out := _lead(sq).distance_to(to)
	var marked := bool(sq.engine.get("anchored", false))
	var started := -1
	for i in 1800:
		await get_tree().physics_frame
		if _point(sq) == then:
			started = i
			break
	_check("s7 a Destroyer in Loose that arrived in a fight goes on to its waiting order", arrived >= 0 and fought and waited and marked and out > SquadronRules.MOVE_END and started >= 0,
		"arrived %s, fighting %s, still waiting %s, marked %s, the leader %d from the point, next order after %d ticks" % [arrived >= 0, fought, waited, marked, roundi(out), started])


## s8: Fighters in Loose park, their leading ship is destroyed, and half a minute passes.
func _case_leader_lost() -> void:
	_human()
	var pts := _park_points()
	var sq := _spawn(0, 3, pts[0])
	await get_tree().physics_frame
	_order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, "replace", {"formation": Formations.LOOSE})
	var parked := await _park(sq, pts[1], 600)
	var cursor: int = world.events_rts.next_index(0)
	var first := _ships(sq)[0]
	world.combat.kill_silently(first)
	for i in 1800:
		await get_tree().physics_frame
	_check("s8 a parked squadron that loses its leader says nothing", parked and _ships(sq).size() == 2 and _blocked_since(cursor) == 0 and not bool(sq.engine.get("blocked", false)),
		"parked %s, %d ships, %d events, the leader %d from the point" % [parked, _ships(sq).size(), _blocked_since(cursor), roundi(_lead(sq).distance_to(pts[1]))])


## s9: one Fighter in Loose parks and is put into a ring of rocks of the check's own, 500 from its place and farther
## from the point, so that it cannot get back. It has to be said as for any blocked squadron (about 10 seconds).
func _case_pushed() -> void:
	_human()
	var pts := _park_points()
	var to: Vector2 = pts[1]
	var sq := _spawn(0, 1, pts[0])
	await get_tree().physics_frame
	_order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, "replace", {"formation": Formations.LOOSE})
	var parked := await _park(sq, to, 600)
	var own := _lead(sq)
	var behind := own + (own - to).normalized() * 500.0
	var a := world.asteroids
	for k in 12:
		a._add(behind + Vector2.from_angle(TAU * float(k) / 12.0) * 220.0, 100.0, false, Mulberry.new(2000 + k))
	a.queries.make_room(a.pos.size())
	a.queries.reset_clear()
	var cursor: int = world.events_rts.next_index(0)
	_put(sq, behind)
	var said_at := -1
	for i in 2400:
		await get_tree().physics_frame
		if _blocked_since(cursor) > 0:
			said_at = i
			break
	_check("s9 a parked ship pushed behind a rock is said", parked and said_at >= 0,
		"parked %s, said after %d ticks, the leader %d from the point" % [parked, said_at, roundi(_lead(sq).distance_to(to))])


## s10: a parked squadron held behind a rock while its leader keeps moving: the rule that asks every BLOCKED_TICKS ticks
## for a leader that stood does not fire, so the net has to say it. (Thought by hand, as _net_case does.)
func _case_behind_moving() -> void:
	_human()
	var saved := world.tick_count
	var to := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 1200.0)
	var sq := _spawn(0, 1, to)
	_order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, "replace", {"formation": Formations.WEDGE})
	_move(sq, to)
	_put(sq, to)
	SquadronThink.think(world, sq)
	var parked := bool(sq.engine.get("anchored", false))
	var a := world.asteroids
	for k in 7:
		a._add(to + Vector2(300.0, float(k - 3) * 120.0), 90.0, false, Mulberry.new(3000 + k))
	a.queries.make_room(a.pos.size())
	a.queries.reset_clear()
	var cursor: int = world.events_rts.next_index(0)
	for i in 6:
		_put(sq, to + Vector2(550.0, 160.0 if i % 2 == 0 else -160.0))
		world.tick_count += 600
		SquadronThink.think(world, sq)
	var said := _blocked_since(cursor)
	world.tick_count = saved
	_check("s10 a parked squadron that keeps moving behind a rock is said", parked and said >= 1,
		"parked %s, %d events, anchored %s" % [parked, said, bool(sq.engine.get("anchored", false))])


## s11: a Battlecruiser in Loose, whose own place is 916 from the point, gets a rock between the point and that place as
## soon as it counts as arrived, and flies out. Nothing may be said.
func _case_flies_out() -> void:
	_human()
	var pts := _park_points()
	var to: Vector2 = pts[1]
	var sq := _spawn(0, 1, pts[0], "battlecruiser")
	await get_tree().physics_frame
	_order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, "replace", {"formation": Formations.LOOSE})
	var cursor: int = world.events_rts.next_index(0)
	var parked := await _park(sq, to, 1)
	var own := _place(sq, to)
	var mid := to.lerp(own, 0.5)
	var clear := _lead(sq).distance_to(mid)
	var a := world.asteroids
	a._add(mid, 100.0, false, Mulberry.new(4000))
	a.queries.make_room(a.pos.size())
	a.queries.reset_clear()
	var far := 0.0
	for i in 4200:
		await get_tree().physics_frame
		far = maxf(far, _lead(sq).distance_to(to))
	_check("s11 a Battlecruiser that flies out past a rock to its place says no Way blocked", parked and clear > 340.0 and _blocked_since(cursor) == 0 and not bool(sq.engine.get("blocked", false)),
		"parked %s, the rock %d from the leader, %d events, the leader up to %d from the point and %d from its place at the end" % [parked, roundi(clear), _blocked_since(cursor), roundi(far), roundi(_lead(sq).distance_to(own))])


## A squadron of `count` ships of `hull` in shape `form` is sent to a free point and watched for 70 seconds from the
## tick it arrives (three minutes and a half at most for the whole of it). `hop` is where the point lies from the start
## (none: 4,000 across the way to the middle).
func _case_parked(case_name: String, hull: String, count: int, form: int, hop: Vector2 = Vector2.ZERO) -> void:
	_human()
	var home := world.mothership(0).global_position
	var mid := Vector2(MapLayout.W, MapLayout.H) * 0.5
	var start := _open(home.lerp(mid, 0.45), 1200.0)
	var to := _open(start + (hop if hop != Vector2.ZERO else (mid - home).normalized().orthogonal() * 4000.0), 1200.0)
	var sq := _spawn(0, count, start, hull)
	await get_tree().physics_frame
	_order(OrderKinds.SET_FORMATION, [sq.id], "none", 0, "replace", {"formation": form})
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, to)
	var arrived := -1
	var far := 0.0
	for i in 12600:
		await get_tree().physics_frame
		if arrived < 0 and bool(sq.engine.get("anchored", false)):
			arrived = world.tick_count
		if arrived >= 0:
			far = maxf(far, _lead(sq).distance_to(to))
		if arrived >= 0 and world.tick_count - arrived >= 4200:
			break
	var said := _blocked_since(cursor)
	# The case means something only in the shape asked for (off an open lane it is the narrow jungle shape) and with the
	# leader farther from the point than ANCHOR_NEAR.
	var shape := int(sq.engine.get("shape", -1))
	_check("%s a parked %s in %s says no Way blocked" % [case_name, hull, Formations.NAMES[form]], arrived >= 0 and said == 0 and _blocked_row(sq).is_empty() and not bool(sq.engine.get("blocked", false))
		and shape == form and far > SquadronRules.ANCHOR_NEAR,
		"arrived %s, %d events, row %s, shape %d, the leader up to %d from the point" % [arrived >= 0, said, not _blocked_row(sq).is_empty(), shape, roundi(far)])


## The reported point of Halcyon Trace, behind a wall of jungle rocks: six minutes, every event's tick kept.
func _case_unreached() -> void:
	_human()
	var sq := _spawn(0, 3, _open(Vector2(12710.0, 20336.0), 200.0))
	await get_tree().physics_frame
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, Vector2(16448.0, 19916.0))
	var at: Array = []
	for i in 21600:
		await get_tree().physics_frame
		if _blocked_since(cursor) > at.size():
			at.append(world.tick_count)
	var close := 0
	for i in range(1, at.size()):
		if int(at[i]) - int(at[i - 1]) < SquadronRules.BLOCKED_SAY:
			close += 1
	_check("s4 a point no road reaches says Way blocked, and again a minute later at the soonest", at.size() >= 2 and close == 0,
		"%d events at ticks %s, the leader %d from the point" % [at.size(), str(at), roundi(_lead(sq).distance_to(Vector2(16448.0, 19916.0)))])
	print("rockmove1_check: note s4: events at ticks %s, the leader ends %d from the point" % [str(at), roundi(_lead(sq).distance_to(Vector2(16448.0, 19916.0)))])


# --- the found places, flown ----------------------------------------------------------

## v1 and on: with move_free on and move_net off (the standard rules), a squadron is flown from where a whole match saw it to
## each place of this map where that match found the fault. It arrives when its leading ship is ANCHOR_NEAR from the point
## the order took; three minutes at most.
func _case_found() -> void:
	var map := str(Game.opt("map", "standard"))
	var n := 0
	for place: Vector2 in FOUND.get(map, []):
		var starts: Array = [SEEN_AT[place]]
		if ALSO_SEEN.has(place):
			starts.append(ALSO_SEEN[place])
		for from: Vector2 in starts:
			n += 1
			_human()
			Game.variants["move_net"] = "off"
			var sq := _spawn(0, 3, _open(from, 200.0))
			_move(sq, place)
			var goal := _point(sq)
			var at := -1
			var least := INF
			for i in 10800:
				await get_tree().physics_frame
				var lead := _lead(sq)
				if lead == Vector2.INF:
					break
				least = minf(least, lead.distance_to(goal))
				if least <= SquadronRules.ANCHOR_NEAR:
					at = i
					break
			var last := _lead(sq)
			var told := "from %s to %s (clicked %s): %s, nearest %.0f, last seen at %s" % [str(from), str(goal), str(place),
				"arrived after %d ticks" % at if at >= 0 else "DOES NOT ARRIVE in 3 minutes", least, str(last.round()) if last != Vector2.INF else "no ship left"]
			print("rockmove1_check: note: v%d %s" % [n, told])
			if not NOT_REACHED.has(place):
				_check("v%d a found place is reached with move_net off" % n, at >= 0, told)


# --- a point walled in, flown ---------------------------------------------------------

## w1: a free point shut in by rocks on all sides; the ships fly, are blocked and go on with the waiting order. It stands on
## our own half, out of the enemy's turrets, and has 100 seconds: each new longer road starts the count again, three times.
func _case_walled() -> void:
	_human()
	var centre := _open(world.mothership(0).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.5), 1000.0)
	var side := Vector2.RIGHT
	for k in 8:
		side = Vector2.from_angle(TAU * float(k) / 8.0)
		if not world.asteroids.blocked(centre + side * 1800.0, 250.0):
			break
	var start := _open(centre + side * 1800.0, 200.0)
	var then := _open(centre + side * 3200.0, 200.0)
	var a := world.asteroids
	for k in 16:
		a._add(centre + Vector2.from_angle(TAU * float(k) / 16.0) * 700.0, 170.0, false, Mulberry.new(1000 + k))
	a.queries.make_room(a.pos.size())
	a.queries.reset_clear()
	var sq := _spawn(0, 3, start)
	var cursor: int = world.events_rts.next_index(0)
	_move(sq, centre)
	_move(sq, then, "append")
	var kept := _point(sq) == centre
	var at := -1
	for i in 6000:
		await get_tree().physics_frame
		if i % 600 == 0:
			_note_flight("w1", i, sq, centre)
		if _point(sq) == then:
			at = i
			break
	_check("w1 a point walled in: it is left after being blocked and the next order starts", kept and at >= 0 and _blocked_since(cursor) >= 1,
		"point kept %s, next order after %d ticks, %d alerts, the leader %.0f from the point" % [str(kept), at, _blocked_since(cursor), _lead(sq).distance_to(centre)])


## One line on how a flown case stands: where the leading ship of `sq` is, how far from `to`, and what the net holds.
func _note_flight(case_name: String, i: int, sq: Squad, to: Vector2) -> void:
	var lead := _lead(sq)
	if lead == Vector2.INF:
		print("rockmove1_check: note: %s tick %d no ship left" % [case_name, i])
		return
	var e := sq.engine
	var s := _ships(sq)[0]
	var ai := s.controller as PilotAI
	print("rockmove1_check: note: %s tick %d at %s left %.0f v %.0f route %d/%d target %s blocked %s net d %.0f way %.0f t %s again %s order %s" % [case_name, i, str(lead.round()), lead.distance_to(to),
		s.velocity.length(), ai.path_i if ai != null else -1, ai.path.size() if ai != null else -1, str(e.get("target", 0)), str(e.get("blocked", false)), float(e.get("net_d", -1.0)), float(e.get("net_way", -1.0)),
		str(e.get("net_t", -1)), str(e.get("net_again", -1)), str(sq.order.get("target", "-"))])


# --- why a flight goes round ----------------------------------------------------------

## No verdicts: with the rule off, fly a squadron at each found place of the map from where it was seen going round, and
## print every two seconds what its leader's flight is doing (the route, a rock on the straight line, an escape, backing off).
func _probe_loop() -> void:
	var map := str(Game.opt("map", "standard"))
	for place: Vector2 in FOUND.get(map, []):
		_human()
		Game.variants["move_free"] = "off"
		var sq := _spawn(0, 2, _open(SEEN_AT.get(place, place + Vector2(-3000.0, -2000.0)), 200.0))
		_move(sq, place)
		for i in 5400:
			await get_tree().physics_frame
			var ships := _ships(sq)
			if ships.is_empty():
				break
			if i % 120 == 0:
				var s := ships[0]
				var ai := s.controller as SquadronBrain
				var way := "none" if ai == null else "rock_between=%s route=%d/%d route_goal=%s escape=%s backing=%.1f waypoint=%s" % [str(ai.rock_between), ai.path_i, ai.path.size(),
					str(ai.route_goal), str(ai.flight.escape.is_active()), ai.flight._unstick_t, str(ai.path[ai.path_i].round()) if ai.path_i < ai.path.size() else "-"]
				print("rockmove1_check: probe place=%s t=%d at %s to_point=%.0f v=%.0f blocked=%s %s" % [str(place), int(float(i) / 60.0), str(s.global_position.round()),
					s.global_position.distance_to(place), s.velocity.length(), str(sq.engine.get("blocked", false)), way])


# --- the logged match ----------------------------------------------------------------

## One tick of the match of the two logged runs: the same ships in both, the person's orders in the recording alone.
func _step_match() -> void:
	var t := world.tick_count
	var team := world.human_team
	var p := _prod(team)
	var recording: bool = not world.orders.replaying
	if t == 10:
		world.teams[team].treasury = 5000.0
		var start := _open(Vector2(MapLayout.W, MapLayout.H) * 0.5, 600.0)
		_rock = _big_rock(start, 300.0)
		_next = Order.point(start)
		_mover = _spawn(team, 3, start)
		_holder = _spawn(team, 3, _open(start + Vector2(0.0, 900.0), 300.0))
		return
	if _mover == null:
		return
	var into := Order.point(world.asteroids.pos[_rock])
	if recording and t == 60:
		_send(OrderKinds.MOVE, [_mover.id], "point", into, "replace")
		_send(OrderKinds.MOVE, [_mover.id], "point", _next, "append")
	if recording and t == 70:
		_send(OrderKinds.HOLD, [_holder.id], "point", into, "replace")
	if recording and t == 80:
		var why := world.orders.submit(Order.make(OrderKinds.PRODUCE, team, Rules.ADMIRAL_SEAT, true, {"rally": "mothership", "hull": "fighter", "count": 3, "repeat": 0}))
		if why != "":
			print("rockmove1_check: note: PRODUCE refused: %s" % why)
	if recording and t == 100 and not p.items.is_empty():
		var item: Dictionary = p.items[p.items.size() - 1]
		var why := world.orders.submit(Order.make(OrderKinds.FIRST_ORDER, team, Rules.ADMIRAL_SEAT, true, {"order": OrderKinds.MOVE, "at": "point", "x": into.x, "y": into.y}, [], "item", str(item["id"])))
		if why != "":
			print("rockmove1_check: note: FIRST_ORDER refused: %s" % why)
	if t % 1200 == 0:
		print("rockmove1_check: note: tick %d mover %s at %s, holder %s" % [t, str(_mover.order.get("target")), str(_lead(_mover).round()), str(_holder.order.get("target"))])
	if t == MATCH_END:
		var old := Game.options.has("rm-old")
		if old:
			_check("x1 the match runs with move_free off", Game.variant("move_free") == "off", Game.variant("move_free"))
		else:
			var held := _point(_holder)
			_check("m1 the Move behind the one onto the rock started", _point(_mover) == Vector2(_next), "order %s, want %s" % [str(_mover.order), str(_next)])
			_check("m2 the Hold onto the rock stands clear of it", held != Vector2.INF and not world.asteroids.blocked(held, _radius("fighter")), str(held))
		world.orders.close(world)
		if old and recording:
			_strip_log()
		_verdicts()
		_end()


## Write <log>.old: the recording just closed without its move_free word, as one made before the rule.
func _strip_log() -> void:
	var path := str(Game.opt("order-log", ""))
	var text := FileAccess.get_file_as_string(path)
	var bare := text
	for word: String in ["\"move_free\":\"off\"", "\"move_net\":\"off\""]:
		bare = bare.replace("," + word, "").replace(word + ",", "")
	var f := FileAccess.open(path + ".old", FileAccess.WRITE)
	if f != null:
		f.store_string(bare)
		f.close()
	_check("x2 the copy for the old playback names no move_free", f != null and bare != text and not bare.contains("move_free"), path)


## Submit one order of the person in the logged match; a refusal is printed.
func _send(kind: String, ids: Array, target_kind: String, target: Variant, mode: String) -> void:
	var o := Order.make(kind, world.human_team, Rules.ADMIRAL_SEAT, true, {}, ids, target_kind, target)
	if mode != "replace":
		o["mode"] = mode
	var why := world.orders.submit(o)
	if why != "":
		print("rockmove1_check: note: %s refused: %s" % [kind, why])


## In the playback: what the replay itself says.
func _verdicts() -> void:
	if not Game.options.has("replay"):
		return
	var r := world.orders.replay
	_check("r1 the replay started", r != null)
	if r == null:
		return
	_check("r2 fingerprint lines compared (%d)" % r.compared, r.compared > 0)
	_check("r3 the replay's header agreed", r.header_ok)
	_check("r4 no fingerprint line differed (%d)" % r.mismatches, r.mismatches == 0)
	_check("r5 every order of the log was played (%d left over)" % r.left_over(), r.left_over() == 0)
	_check("r6 the playback's own verdict", r.verdict_ok)

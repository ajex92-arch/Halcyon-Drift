extends "res://tests/rockmove1_check.gd"
## WHAT THIS IS: the test of a route to a point that none of the 8 nearest route dots sees. With "move_dot" on (the
## standard rules) the route of a person's squadron ends at the nearest dot that does see it, within 8,000, and the
## squadron gets there; computer teams and recordings made before the rule keep the route they had.
##
## HOW IT WORKS: it uses rockmove1_check.gd's helpers. With --order-log or --replay it is a logged match of one Move to
## such a point; with --rm-old besides, the match runs with move_dot off and the recording run writes a copy without the
## word, as one made before the rule.
##
## WHO USES IT: run by hand with --test=rockmove2_check, on --map=trace and on --map=standard;
##   the logged pair: --role=admiral --bot=input --map=trace --order-log=<file> and once with --replay=<file>;
##   the pair again with --rm-old, --variant=move_dot:off on the first and <file>.old on the second.

## For each map: where the squadron stands (INF: at the dot the old road ends at) and a point that none of the 8 dots
## nearest to it sees.
const CASE := {"trace": [Vector2.INF, Vector2(3750.0, 4250.0)], "standard": [Vector2.INF, Vector2(18654.0, 17488.0)]}
## How long a flight may take, in ticks.
const FLIGHT := 7200
## The logged match ends at this tick.
const LOG_END := 3600


## The cases, then the result (the parent calls it in the first frame).
func _run() -> void:
	await _cases_dot()
	_end()


## Print the result and leave.
func _end() -> void:
	print("rockmove2_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("rockmove2_check: 0 failures")
	get_tree().quit()


## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("rockmove2_check: PASS %s" % case_name)
	else:
		fails += 1
		print("rockmove2_check: FAIL %s: %s" % [case_name, detail])


## rockmove1_check's fresh start, with move_dot on.
func _reset() -> void:
	super()
	Game.variants["move_dot"] = "on"


## The leading ship's brain (null with no ship).
func _brain(sq: Squad) -> PilotAI:
	var ships := _ships(sq)
	return ships[0].controller as PilotAI if not ships.is_empty() else null


## Wait until the leading ship of `sq` holds a route to a place within 1 of `to`, and give it back (empty after `ticks`).
func _road_to(sq: Squad, to: Vector2, ticks: int = 600) -> PackedVector2Array:
	for i in ticks:
		await get_tree().physics_frame
		var ai := _brain(sq)
		if ai != null and ai.path.size() >= 3 and ai.path[ai.path.size() - 1].distance_to(to) < 1.0:
			return ai.path.duplicate()
	var left := _brain(sq)
	print("rockmove2_check: note: no road to %s: lead %s path %s path_goal %s mode %s anchor %s" % [str(to), str(_lead(sq)), str(left.path) if left != null else "-",
		str(left.path_goal) if left != null else "-", str(sq.engine.get("mode", "-")), str(sq.engine.get("anchor", "-"))])
	return PackedVector2Array()


## Does the last dot of the route `road` see the route's end?
func _end_seen(road: PackedVector2Array) -> bool:
	return road.size() >= 3 and bool(world.map.route.clear_fn.call(road[road.size() - 1], road[road.size() - 2]))


## Wait until the leading ship of `sq` holds a route to a place within 1 of `to` whose last dot sees it: the road it takes
## after it was stopped on the last leg of its first one. Give it back (empty when it arrives without that, or after
## `ticks`).
func _seen_road(sq: Squad, to: Vector2, ticks: int = 1800) -> PackedVector2Array:
	for i in ticks:
		await get_tree().physics_frame
		if _lead(sq) != Vector2.INF and _lead(sq).distance_to(to) <= SquadronRules.ANCHOR_NEAR:
			break
		var ai := _brain(sq)
		if ai != null and ai.path.size() >= 3 and ai.path[ai.path.size() - 1].distance_to(to) < 1.0 and _end_seen(ai.path):
			return ai.path.duplicate()
	return PackedVector2Array()


## Does the leading ship of `sq` hold the mark of a stop?
func _marked(sq: Squad) -> bool:
	var ai := _brain(sq)
	return ai != null and ai.get("_pin_to") != null and ai.get("_pin_to") != Vector2.INF


## Tell every ship of `sq` that holds a road that it was stopped on its last leg, have it plan again and give back the
## road the leading ship then holds (empty with none). For the cases about which orders the rule reaches: whether a
## squadron that is left to fly gets stopped turns on the tick it sets out.
func _road_once_stopped(sq: Squad, to: Vector2) -> PackedVector2Array:
	if (await _road_to(sq, to)).is_empty():
		return PackedVector2Array()
	for s in _ships(sq):
		var ai := s.controller as PilotAI
		if ai != null and not ai.path.is_empty() and ai.has_method("pinned_on_last_leg"):
			ai.call("pinned_on_last_leg", ai.path[ai.path.size() - 1])
			ai.path = PackedVector2Array()
			ai.path_goal = Vector2.INF
	return await _road_to(sq, to)


## The length of the route `road`.
func _length(road: PackedVector2Array) -> float:
	var sum := 0.0
	for i in range(1, road.size()):
		sum += road[i - 1].distance_to(road[i])
	return sum


## Fly `sq` for up to FLIGHT ticks: {"at": the tick its leading ship came within ANCHOR_NEAR of `to` (-1: never),
## "all": the tick every ship was within ANCHOR_FAR (-1: never), "best": the leader's closest, "end": where it is}.
func _flight(sq: Squad, to: Vector2) -> Dictionary:
	var out := {"at": -1, "all": -1, "best": INF, "end": Vector2.INF}
	for i in FLIGHT:
		await get_tree().physics_frame
		var lead := _lead(sq)
		if lead == Vector2.INF:
			break
		out["end"] = lead.round()
		out["best"] = minf(out["best"], lead.distance_to(to))
		if out["at"] < 0 and lead.distance_to(to) <= SquadronRules.ANCHOR_NEAR:
			out["at"] = i
		if out["at"] >= 0 and _ships(sq).all(func(s: Ship) -> bool: return s.global_position.distance_to(to) <= SquadronRules.ANCHOR_FAR):
			out["all"] = i
			break
	return out


## Where the map's squadron stands before the order.
func _start(map: String) -> Vector2:
	var at: Vector2 = CASE[map][0]
	return _open(at if at != Vector2.INF else world.map.route.pos[world.map.route.nearest_level(CASE[map][1], RouteGraph.LEVEL_STRIKE)], 200.0)


## A squadron of 3 at the map's start: the computer's (`person` false) or a person's, the rule as `word`, ordered to the
## map's point.
func _ordered(person: bool, word: String) -> Squad:
	var map := str(Game.opt("map", "standard"))
	if person:
		_human()
	else:
		_reset()
	Game.variants["move_dot"] = word
	var sq := _spawn(0, 3, _start(map))
	_move(sq, CASE[map][1])
	return sq


## Every case of the map that was asked for.
func _cases_dot() -> void:
	var map := str(Game.opt("map", "standard"))
	var to: Vector2 = CASE[map][1]
	var from := _start(map)
	var route := world.map.route
	var near := route.pos[route.nearest_level(to, 0)]
	_check("d0 none of the 8 nearest dots sees the point", not bool(route.clear_fn.call(to, near)), "%s sees %s" % [str(near), str(to)])
	# The road of a person's squadron: its last dot sees the point. The red check.
	var looked := route.looked_on
	var sq := _ordered(true, "on")
	print("rockmove2_check: note: %s point %s, the order's point %s" % [map, str(to), str(_point(sq))])
	var road := await _road_to(sq, to)
	_check("d1a the short way first: the first road is the road it had, and no longer look is made", road.size() >= 3 and not _end_seen(road) and route.looked_on == looked, "%d looks, %s" % [route.looked_on - looked, str(road)])
	# Whether the ships stop against the wall or slide past it turns on the tick they set out: a squadron that slides past
	# gets there by the short road, and another one sets out a little later.
	var asked := world.tick_count
	road = await _seen_road(sq, to)
	var tries := 1
	while road.is_empty() and tries < 8:
		for i in tries * 37:
			await get_tree().physics_frame
		looked = route.looked_on
		sq = _ordered(true, "on")
		asked = world.tick_count
		road = await _seen_road(sq, to)
		tries += 1
	var waited := world.tick_count - asked
	_check("d1 a person's squadron, stopped on the last leg: the last dot of its next road sees the point", _end_seen(road), "after %d tries %s" % [tries, str(road)])
	print("rockmove2_check: note: %s: the squadron that was stopped was number %d to set out" % [map, tries])
	var long := _length(road)
	var on := await _flight(sq, to)
	print("rockmove2_check: note: %s move_dot on: %.1f s on the short road, then a road %.0f long from %s, leader there %.1f s later, all ships %.1f s, closest %.0f" % [map, float(waited) / 60.0, long, str(from), float(on["at"]) / 60.0, float(on["all"]) / 60.0, on["best"]])
	_check("d2 the squadron arrives", on["at"] >= 0 and on["all"] >= 0, str(on))
	# Asked for a new road, not at each tick: 3 ships, a whole flight.
	print("rockmove2_check: note: %s the longer look was made %d times in that flight of %d ticks" % [map, route.looked_on - looked, maxi(on["at"], on["all"])])
	_check("d8 the longer look: once or a few times a ship, not each tick", route.looked_on - looked >= 1 and route.looked_on - looked <= 12, str(route.looked_on - looked))
	# The same with the rule off, the ships stopped too: the road it had.
	looked = route.looked_on
	sq = _ordered(true, "off")
	road = await _road_once_stopped(sq, to)
	_check("d3 move_dot off: a stopped squadron plans the road it had", _marked(sq) and road.size() >= 3 and not _end_seen(road), str(road))
	# A computer's squadron keeps the road it had, stopped or not.
	sq = _ordered(false, "on")
	road = await _road_once_stopped(sq, to)
	_check("d5 a computer's squadron, stopped, plans the road it had", _marked(sq) and road.size() >= 3 and not _end_seen(road), str(road))
	_check("d9 no longer look with the rule off or for a computer", route.looked_on == looked, str(route.looked_on - looked))
	_case_cost()
	# A Hold at the point.
	_human()
	sq = _spawn(0, 3, from)
	_order(OrderKinds.HOLD, [sq.id], "point", Order.point(to))
	road = await _road_once_stopped(sq, to)
	_check("d6 a person's Hold, stopped: the last dot sees the point", _end_seen(road), str(road))
	# The first Move of ships that are being built.
	await _case_first(to)


## What the longer look costs, for every free place of a grid that the 8 nearest dots do not see, for a strike craft and
## for the lane level: the search itself (the fastest of three goes, so that other work on the PC counts less) and one
## whole road from the computer's mothership with it, asked for the first time. The worst and the mean are printed; a road
## is one ship's, so an order of 8 ships that all look costs 8 of them.
func _case_cost() -> void:
	var map := str(Game.opt("map", "standard"))
	var route := world.map.route
	var from := world.mothership(0).global_position
	var radius := _radius("fighter")
	var pad := radius + RouteGraph.ENTRY_MARGIN
	for lv: int in [RouteGraph.LEVEL_STRIKE, RouteGraph.LEVEL_LANES]:
		var bad: Array[Vector2] = []
		for j in int(MapLayout.H / 500.0):
			for i in int(MapLayout.W / 500.0):
				var p := Vector2(float(i) * 500.0 + 250.0, float(j) * 500.0 + 250.0)
				if world.asteroids.blocked(p, radius + SquadronRules.ROCK_PAD):
					continue
				var near := route.nearest_level(p, lv)
				if near >= 0 and not bool(route.clear_fn.call(p, route.pos[near])):
					bad.append(p)
		var worst := [0.0, 0.0]
		var sum := [0.0, 0.0]
		var searches: Array[float] = []
		var found := 0
		for p in bad:
			var near := route.nearest_level(p, lv)
			var fastest := INF
			var far := -1
			# Without the memory of the tick, or the second go would be a look-up.
			var remembers := route.tick_fn
			route.tick_fn = Callable()
			for k in 3:
				var t0 := Time.get_ticks_usec()
				far = route.seeing_dot(p, lv, near, pad)
				fastest = minf(fastest, float(Time.get_ticks_usec() - t0) / 1000.0)
			route.tick_fn = remembers
			if far >= 0:
				found += 1
			var t1 := Time.get_ticks_usec()
			route.path_level(from, p, lv, radius, PackedInt32Array(), pad)
			var whole := float(Time.get_ticks_usec() - t1) / 1000.0
			searches.append(fastest)
			for k in 2:
				var ms: float = [fastest, whole][k]
				worst[k] = maxf(worst[k], ms)
				sum[k] += ms
		var n := float(maxi(1, bad.size()))
		searches.sort()
		# The 99th of 100: one stall of a busy PC does not fail the case, and the worst is printed beside it.
		var high: float = searches[int(float(searches.size() - 1) * 0.99)] if not searches.is_empty() else 0.0
		print("rockmove2_check: note: %s level %d: %d bad places, %d with a seeing dot; the search itself %.2f ms mean %.2f ms at 99 of 100 %.2f ms worst; one whole road with it %.2f ms mean %.2f ms worst" % [map, lv, bad.size(), found,
			sum[0] / n, high, worst[0], sum[1] / n, worst[1]])
		_check("c%d 99 of 100 longer searches stay under 25 ms" % lv, high < 25.0, "%.2f ms" % high)


## The first Move of ships being built, given before they launch.
func _case_first(to: Vector2) -> void:
	_human()
	var why := world.orders.apply_now(Order.make(OrderKinds.PRODUCE, 0, Rules.ADMIRAL_SEAT, true, {"rally": "mothership", "hull": "fighter", "count": 3, "repeat": 0}))
	if why != "":
		print("rockmove2_check: note: PRODUCE refused: %s" % why)
	var p := _prod(0)
	if p.items.is_empty():
		_check("d7 a first Move: the order to build was taken", false)
		return
	var at := Order.point(to)
	_order(OrderKinds.FIRST_ORDER, [], "item", str(p.items[p.items.size() - 1]["id"]), "replace", {"order": OrderKinds.MOVE, "at": "point", "x": at.x, "y": at.y})
	var sq: Squad = null
	for i in 7200:
		await get_tree().physics_frame
		for id: int in world.squads:
			var s: Squad = world.squads[id]
			if s.team == 0 and not _ships(s).is_empty():
				sq = s
		if sq != null:
			break
	if sq == null:
		_check("d7 a first Move: the ships launched", false)
		return
	var road := await _road_once_stopped(sq, to)
	_check("d7 a first Move of ships being built, stopped: the last dot sees the point", _end_seen(road), str(road))


## One tick of the logged match: the same ships in both runs, the person's Move in the recording alone.
func _step_match() -> void:
	var t := world.tick_count
	var team := world.human_team
	var map := str(Game.opt("map", "standard"))
	var recording: bool = not world.orders.replaying
	if t == 10:
		world.teams[team].treasury = 5000.0
		_mover = _spawn(team, 3, _start(map))
		return
	if _mover == null:
		return
	var to: Vector2 = CASE[map][1]
	if recording and t == 60:
		_send(OrderKinds.MOVE, [_mover.id], "point", Order.point(to), "replace")
	if t == LOG_END:
		var old := Game.options.has("rm-old")
		var lead := _lead(_mover)
		if old:
			_check("x1 the match runs with move_dot off", Game.variant("move_dot") == "off", Game.variant("move_dot"))
			_check("x3 it does not get there, as before the rule", lead.distance_to(to) > SquadronRules.ANCHOR_NEAR, str(lead))
		else:
			_check("x1 the match runs with move_dot on", Game.variant("move_dot") == "on", Game.variant("move_dot"))
			_check("x3 the squadron got there", lead.distance_to(to) <= SquadronRules.ANCHOR_NEAR, str(lead))
		world.orders.close(world)
		if old and recording:
			_strip_log()
		_verdicts()
		_end()


## Write <log>.old: the recording just closed without its move_dot word, as one made before the rule.
func _strip_log() -> void:
	var path := str(Game.opt("order-log", ""))
	var text := FileAccess.get_file_as_string(path)
	var bare := text.replace(",\"move_dot\":\"off\"", "").replace("\"move_dot\":\"off\",", "")
	var f := FileAccess.open(path + ".old", FileAccess.WRITE)
	if f != null:
		f.store_string(bare)
		f.close()
	_check("x2 the copy for the old playback names no move_dot", f != null and bare != text and not bare.contains("move_dot"), path)

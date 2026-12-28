extends Node
## WHAT THIS IS: the check of two faults of the computer players: the Admiral's Fighter repeat keeps to the Admiral's
## own plan (the cases a1 to a8), and the leading ship of a bought squadron shoots on its way (the cases c1 to c6).
## The two captains on two sides of a siege are in captain_check.
##
## HOW IT WORKS: setup() makes the world quiet; the cases run from the first physics tick. The yard cases empty team 0's
## yard and fleet, give it money, let an AdmiralProduction of their own think by hand with all of the money to spare and
## read the repeat switch, the list and the mix counter. The squadron cases take the rocks away, buy a squadron at once,
## stand an enemy ship with no brain (its hull and shields filled every tick) beside the way, send an order from the
## Admiral's seat and let the world tick, reading the ships' controls and the squadron's notes. The case c4 also prints a
## number made of every tick of a Retreat, to compare one build with another. It prints one PASS or FAIL line for each
## case and "aifix_check: N failures (M checks)".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=aifix_check
##
## WHO USES IT: main.gd loads it for --test=aifix_check (it calls setup()).

const DT := 1.0 / 60.0

## The running match (set by setup()).
var world: World
## How many checks failed, and how many were made.
var fails := 0
var checks := 0
## True once the cases have started.
var _started := false
## Team 0's facilities and finished research at the start; _reset() puts them back.
var _facs := {}
var _done := {}
## The enemy ships of a squadron case: kept whole and seen by team 0 every tick.
var _enemies: Array[Ship] = []
## Where a squadron case starts (team 0's side of the middle), and the direction toward the enemy and across it.
var _from := Vector2.ZERO
var _dir := Vector2.RIGHT
var _side := Vector2.DOWN


func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


## Every group, then the result.
func _run() -> void:
	_facs = _ts().facilities.duplicate()
	_done = _ts().done.duplicate()
	var saved_time := world.time
	_repeat_cases()
	_reset(0.0)
	world.time = saved_time
	await _shot_cases()
	print("aifix_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


# --- helpers -------------------------------------------------------------------------

## Count one case and print its line.
func _check(name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])


## Team 0's state.
func _ts() -> TeamState:
	return world.teams[0]


## Team 0's build list.
func _prod() -> Production:
	return world.teams[0].production


## Team 0 back to an empty yard and fleet, the unlocks of the start, a computer Admiral, the clock at `at`, `money` credits.
func _reset(money: float, at: float = 1000.0) -> void:
	var ts := _ts()
	var prod := ts.production
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	prod.items.clear()
	prod.repeat.clear()
	prod.requeued.clear()
	prod.standins.clear()
	prod.capacity.reserved = 0
	prod._cap_blocked = false
	ts.research.clear()
	ts.building.clear()
	ts.drone_queue.clear()
	ts.facilities.clear()
	ts.facilities.merge(_facs)
	ts.done.clear()
	ts.done.merge(_done)
	ts.treasury = money
	for id: int in world.squads.keys():
		if (world.squads[id] as Squad).team == 0:
			world.squads.erase(id)
	Game.unlock_everything = false
	ts.admiral = "ai"
	world.time = at


## A computer Admiral's yard of team 0 that buys, repeats and saves for capital ships, with no Scouts, no head rule, no
## cap-full reaction and a fleet target of the whole limit.
func _yard() -> AdmiralProduction:
	var a := AdmiralProduction.new(world, 0, AdmiralLanes.new(world, 0))
	for key: String in ["buys", "repeats", "saves_capital"]:
		a.prof.set_value(key, 1)
	for key: String in ["scouts", "holds_head", "react_cap_full"]:
		a.prof.set_value(key, 0)
	for key: String in ["fill_p1_pct", "fill_p2_pct", "fill_p3_pct"]:
		a.prof.set_value(key, 100000)
	return a


## `n` pretend ships in team 0's fleet (a record with no living hull).
func _pad_fleet(n: int) -> void:
	var s := Squad.new()
	s.id = world.next_uid()
	s.team = 0
	s.kind = "ship"
	s.max_members = n
	for i in n:
		s.member_uids.append(-1 - i)
	world.squads[s.id] = s


## The Fighter repeat switch of team 0: 1 on, 0 off.
func _repeat_on() -> int:
	return int(_prod().repeat.get("fighter", 0))


## How many items of hull `hull` the list holds.
func _listed(hull: String) -> int:
	var n := 0
	for it: Dictionary in _prod().items:
		if str(it["what"]) == hull:
			n += 1
	return n


# --- the Fighter repeat ---------------------------------------------------------------

## The cases a1 to a8: what the computer Admiral does with the Fighter repeat.
func _repeat_cases() -> void:
	var ts := _ts()
	var prod := _prod()
	var squadron := float(RtsHulls.price_of("fighter", 3))
	var corvette := float(RtsHulls.price_of("logistics", 1))
	# a1: a corvette is due: the Fighter repeat does not buy past it.
	# (The fleet floor at 0 for these: under the floor the repeat stays on, on purpose; the lines below look at that.)
	for full: bool in [false, true]:
		_reset(0.0)
		var ap := _yard()
		ap.prof.set_value("fleet_floor_pct", 0)
		ts.facilities["corvette"] = true
		ap._since_corvette = 3
		if full:
			for i in 5:
				prod.add_ship("fighter", 3)
		prod.set_repeat("fighter", true)
		ts.treasury = corvette + ap.prof.f("reserve") - 1.0 + (5.0 * squadron if full else 0.0)
		ap.run(ts, ts.treasury)
		var label := "a full list" if full else "a list with room"
		_check("a1 a corvette is due and is not bought, %s: the repeat is off after the think" % label, _repeat_on() == 0 and _listed("logistics") == 0, "repeat %d, corvettes %d" % [_repeat_on(), _listed("logistics")])
	# a1 with the fleet floor at 60 percent: under it the repeat stays on, above it the rule of a1 stands.
	for above: bool in [false, true]:
		_reset(0.0)
		var apf := _yard()
		apf.prof.set_value("fleet_floor_pct", 60000)
		ts.facilities["corvette"] = true
		apf._since_corvette = 3
		if above:
			_pad_fleet(ceili(float(prod.capacity.limit()) * 0.7))
		prod.set_repeat("fighter", true)
		ts.treasury = corvette + apf.prof.f("reserve") - 1.0
		var under := apf.under_floor(ts)
		apf.run(ts, ts.treasury)
		var side := "above" if above else "under"
		_check("a1 the floor at 60 percent, a fleet %s it: the repeat is %s after the think" % [side, "off" if above else "on"], under != above and _repeat_on() == (0 if above else 1) and _listed("logistics") == 0, "under %s, repeat %d, corvettes %d" % [str(under), _repeat_on(), _listed("logistics")])
	_reset(100000.0)
	var ap1 := _yard()
	ts.facilities["corvette"] = true
	ap1._since_corvette = 3
	ap1.run(ts, 100000.0)
	_check("a1 when the corvette can be paid it is bought, the count starts again and the repeat may be on", _listed("logistics") == 1 and ap1._since_corvette == 0 and _repeat_on() == 1, "corvettes %d, since %d, repeat %d" % [_listed("logistics"), ap1._since_corvette, _repeat_on()])
	# a2: a squadron the repeat queued counts for the mix, a repeat taken out of a full list and queued again does not.
	_reset(0.0)
	var ap2 := _yard()
	for i in 3:
		prod.requeued.append({"hull": "fighter", "count": 3, "price": int(squadron)})
	ap2.run(ts, 0.0)
	_check("a2 three squadrons queued by the repeat count three for the mix", ap2._since_corvette == 3, "since %d" % ap2._since_corvette)
	_reset(0.0)
	var ap2b := _yard()
	for i in 5:
		prod.add_ship("fighter", 3)
	prod.set_repeat("fighter", true)
	ap2b._since_corvette = 1
	var made := ap2b._make_room(prod)
	var after_cancel := _listed("fighter")
	ap2b.run(ts, 0.0)
	_check("a2 an item taken out of a full list and queued again leaves the count as it was", made and after_cancel == 4 and _listed("fighter") == 5 and ap2b._since_corvette == 1, "made %s, listed %d then %d, since %d" % [str(made), after_cancel, _listed("fighter"), ap2b._since_corvette])
	# a3: the repeat's own money rule, with an empty list.
	_reset(0.0)
	var ap3 := _yard()
	var need := ap3.prof.f("reserve") + squadron
	var has := ap3.has_method("_repeat_due")
	ts.treasury = need - 1.0
	_check("a3 one credit under the reserve and one squadron: not due", has and ap3.call("_repeat_due", ts, prod, need - 1.0) == false)
	ts.treasury = need
	_check("a3 the reserve and one squadron exactly: due", has and ap3.call("_repeat_due", ts, prod, need) == true)
	ts.treasury = 100000.0
	_check("a3 a full treasury with too little to spare: not due", has and ap3.call("_repeat_due", ts, prod, need - 1.0) == false)
	# a4: a human Admiral: without a deputy the repeat stays as set, a deputy keeps the old rule.
	_reset(0.0)
	ts.admiral = "human"
	for on: int in [1, 0]:
		prod.items.clear()
		prod.set_repeat("fighter", on == 1)
		var it := prod.add_ship("fighter", 3)
		it["started"] = true
		it["running"] = true
		it["done"] = int(it["ticks"]) - 1
		prod.capacity.reserve(3)
		prod.tick(DT)
		_check("a4 a human Admiral without a deputy, repeat %d: it stays as set" % on, _repeat_on() == on and prod.ship_items() == on, "repeat %d, items %d" % [_repeat_on(), prod.ship_items()])
	_reset(0.0)
	var ap4 := _yard()
	ts.facilities["corvette"] = true
	ap4._since_corvette = 3
	ts.admiral = "human"
	ap4.run(ts, 0.0)
	_check("a4 a deputy that buys: below the target the repeat is on though a corvette is due", _repeat_on() == 1, "repeat %d" % _repeat_on())
	# a5: nothing but Fighters unlocked.
	_reset(100000.0)
	var ap5 := _yard()
	ap5.run(ts, 100000.0)
	_check("a5 with only Fighters unlocked the repeat is on below the target", _repeat_on() == 1, "repeat %d" % _repeat_on())
	# a6: five waiting squadrons of our own, repeat off: they give a place to a capital ship.
	_reset(100000.0)
	var ap6 := _yard()
	ts.done["destroyerChassis"] = true
	ts.facilities["capital"] = true
	for i in 5:
		prod.add_ship("fighter", 3)
	ap6.run(ts, 100000.0)
	_check("a6 a full list of waiting squadrons, repeat off: the Destroyer is saved for and one gives its place up", _listed("destroyer") == 1 and _listed("fighter") == 4, "destroyers %d, squadrons %d" % [_listed("destroyer"), _listed("fighter")])
	# a7: two squadrons finish in one tick.
	_reset(0.0)
	var ap7 := _yard()
	prod.set_repeat("fighter", true)
	for i in 2:
		var it := prod.add_ship("fighter", 3)
		it["started"] = true
		it["running"] = true
		it["done"] = int(it["ticks"]) - 1
		prod.capacity.reserve(3)
	ts.treasury = squadron
	prod.tick(DT)
	var queued := prod.requeued.size()
	var left := ts.treasury
	ap7.run(ts, left)
	_check("a7 two squadrons finish in one tick: both are queued again, both count, the treasury is not below zero", queued == 2 and prod.ship_items() == 2 and ap7._since_corvette == 2 and left >= 0.0 and ts.treasury >= 0.0, "queued %d, items %d, since %d, treasury %d" % [queued, prod.ship_items(), ap7._since_corvette, int(left)])
	# a8: the fleet is counted again after the purchase of the same think.
	_reset(100000.0)
	var ap8 := _yard()
	_pad_fleet(RtsHulls.CAP_IN_FORCE - 3)
	ap8.run(ts, 100000.0)
	_check("a8 the squadron bought in this think fills the target: the repeat is off", _listed("fighter") == 1 and _repeat_on() == 0, "squadrons %d, repeat %d" % [_listed("fighter"), _repeat_on()])


# --- shooting on the way --------------------------------------------------------------

## Take every bought ship and record out of the match, so a squadron case starts empty.
func _clear() -> void:
	_enemies.clear()
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	for t in 2:
		var prod: Production = world.teams[t].production
		prod.items.clear()
		prod.repeat.clear()
		prod.fx.clear()
		prod.standins.clear()
		prod.capacity.reserved = 0
		prod._cap_blocked = false
		world.teams[t].treasury = 0.0
		world.teams[t].admiral = "ai"
	world.squads.clear()


## Let `n` ticks pass; the enemies stay whole and seen.
func _ticks(n: int) -> void:
	for i in n:
		for e: Ship in _enemies:
			e.hull = e.hull_max
			if e.shields != null:
				e.shields.fill()
			e.visible_mask |= 1
		await get_tree().physics_frame


## The living ships of record `sq`, in member order.
func _ships(sq: Squad) -> Array[Ship]:
	var out: Array[Ship] = []
	for uid: int in sq.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			out.append(u as Ship)
	return out


## Buy `count` ships of `hull` for team `team` now, stand them at `at` (a line across the way), nose to the enemy, at rest.
func _spawn(team: int, hull: String, count: int, at: Vector2) -> Squad:
	var it: Dictionary = world.teams[team].production.spawn_now(hull, count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	var ships := _ships(sq)
	for i in ships.size():
		var s := ships[i]
		s.global_position = at + _side * (150.0 * float(i))
		s.velocity = Vector2.ZERO
		s.rotation = _dir.angle()
	sq.rally = Vector2i(at)
	return sq


## An enemy corvette with no brain at `at` (its turret never fires by itself).
func _enemy(at: Vector2) -> Ship:
	var s := _ships(_spawn(1, "logistics", 1, at))[0]
	s.controller = null
	s.visible_mask |= 1
	_enemies.append(s)
	return s


## Send an order for squadron `sq` from the Admiral's seat of team 0 and let it apply.
func _order(kind: String, sq: Squad, target: Variant = null) -> void:
	world.orders.submit(Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "none" if target == null else "point", 0 if target == null else Vector2i(target)))
	await _ticks(2)


## Fly a fresh squadron on a Move from the start to `to`, with an enemy at `foe_at` (INF: none), and read every tick until the
## guide is within 450 of the point: the arrival tick, the guide's shots at the enemy, all its trigger ticks, the energy
## settings every half second and how far the guide's nose left the way.
func _sail(hull: String, count: int, to: Vector2, foe_at: Vector2) -> Dictionary:
	_clear()
	var sq := _spawn(0, hull, count, _from)
	var foe: Ship = _enemy(foe_at) if foe_at != Vector2.INF else null
	await _ticks(2)
	await _order(OrderKinds.MOVE, sq, to)
	var out := {"arrived": -1, "aimed": 0, "with_target": 0, "gun": 0, "led": 0, "turn": 0.0, "energy": [], "reach": 0.0}
	for k in 4000:
		await _ticks(1)
		var ships := _ships(sq)
		if ships.is_empty():
			break
		var g := ships[0]
		out["reach"] = PilotTargeting.main_reach(g)
		if g.controls.fire:
			out["led"] += 1
		if foe != null and g.controls.fire and g.controls.aim_point.distance_to(foe.global_position) < 100.0:
			out["aimed"] += 1
			if g.controller.get("target") != null:
				out["with_target"] += 1
		if foe != null and g.mounts[0].cd > 0.0:
			out["gun"] += 1
		if k % 30 == 0:
			(out["energy"] as Array).append(g.energy.mode)
		if k >= 60 and g.global_position.distance_to(to) > 1200.0:
			out["turn"] = maxf(float(out["turn"]), absf(Util.ang_diff(_dir.angle(), g.rotation)))
		if g.global_position.distance_to(to) <= 450.0:
			out["arrived"] = k
			break
	return out


## A fresh flak frigate under a Move to `to`, held at `pin` for `n` ticks, with or without an enemy beside it. Returns
## whether the squadron reads blocked at the end and how many ticks the guide held its trigger.
func _pinned(pin: Vector2, to: Vector2, foe: bool, n: int) -> Dictionary:
	_clear()
	var sq := _spawn(0, "flak", 1, pin)
	if foe:
		_enemy(pin + _side * 500.0)
	await _ticks(2)
	await _order(OrderKinds.MOVE, sq, to)
	var shots := 0
	for k in n:
		var g := _ships(sq)[0]
		g.global_position = pin
		g.velocity = Vector2.ZERO
		await _ticks(1)
		if g.controls.fire:
			shots += 1
	return {"blocked": bool(sq.engine.get("blocked", false)), "shots": shots}


## The cases c1 to c6: the leading ship of a bought squadron shoots on its way, and nothing else changes.
func _shot_cases() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	var mp0: Vector2 = world.map.mothership_pos[0]
	_dir = (world.map.mothership_pos[1] - mp0).normalized()
	_side = _dir.orthogonal()
	_from = mp0 + _dir * 2500.0
	var to := _from + _dir * 4000.0
	# c4 runs first, so that it starts from the same state on any build: a Retreat past an enemy, every tick written down.
	_clear()
	var back := _spawn(0, "flak", 1, _from + _dir * 2500.0)
	_enemy(_from + _dir * 2200.0 + _side * 500.0)
	await _ticks(2)
	await _order(OrderKinds.RETREAT, back)
	var trace := PackedStringArray()
	var fired := 0
	for k in 600:
		await _ticks(1)
		var s := _ships(back)[0]
		trace.append("%.3f %.3f %.4f %s %.3f %.3f" % [s.global_position.x, s.global_position.y, s.rotation, str(s.controls.fire), s.controls.aim_point.x, s.controls.aim_point.y])
		if s.controls.fire:
			fired += 1
	print("aifix_check: c4 retreat trace %d over %d ticks, %d with the trigger held" % ["\n".join(trace).hash(), trace.size(), fired])
	_check("c4 a Retreat past an enemy still takes its shots (the trace line compares the builds)", fired > 0, "trigger ticks %d" % fired)
	# c1: an enemy in reach of the way. The control is the same enemy just past gun reach: any enemy this near takes the lane's
	# extra speed away, so a way with no enemy at all is faster for a reason that has nothing to do with shooting.
	var clean: Dictionary = await _sail("flak", 1, to, Vector2.INF)
	var far: Dictionary = await _sail("flak", 1, to, _from + _dir * 2000.0 + _side * (float(clean["reach"]) + 120.0))
	var past: Dictionary = await _sail("flak", 1, to, _from + _dir * 2000.0 + _side * 600.0)
	_check("c1 on a Move the leading frigate fires its main gun at an enemy in reach", int(past["aimed"]) > 0 and int(past["gun"]) > 0, "trigger on the enemy %d ticks, gun recharging %d ticks" % [past["aimed"], past["gun"]])
	_check("c1 and arrives at the same tick as past an enemy it cannot shoot, within 5 percent", int(far["arrived"]) > 0 and int(past["arrived"]) > 0 and absf(float(past["arrived"]) - float(far["arrived"])) <= 0.05 * float(far["arrived"]), "cannot shoot %d, can %d (no enemy %d)" % [far["arrived"], past["arrived"], clean["arrived"]])
	_check("c1 with no target on the brain while it shoots", int(past["aimed"]) > 0 and int(past["with_target"]) == 0, "ticks with a target %d of %d" % [past["with_target"], past["aimed"]])
	_check("c1 and the same energy setting as past an enemy it cannot shoot, every half second", past["energy"] == far["energy"], "cannot shoot %s, can %s" % [str(far["energy"]), str(past["energy"])])
	# c2: outside the arc (small ships, an enemy abeam) and out of gun reach (the frigate).
	var wing: Dictionary = await _sail("fighter", 3, to, Vector2.INF)
	var abeam: Dictionary = await _sail("fighter", 3, to, _from + _dir * 2000.0 - _side * 450.0)
	_check("c2 an enemy outside the leading ship's arc: no shot from it and no turn", int(abeam["arrived"]) > 0 and int(abeam["led"]) == 0 and float(abeam["turn"]) <= float(wing["turn"]) + 0.05, "leading ship's trigger ticks %d, nose off the way %.3f against %.3f" % [abeam["led"], abeam["turn"], wing["turn"]])
	_check("c2 an enemy just past gun reach: no shot and no turn", int(far["arrived"]) > 0 and int(far["aimed"]) == 0 and float(far["turn"]) <= float(clean["turn"]) + 0.05, "shots at it %d, nose off the way %.3f against %.3f" % [far["aimed"], far["turn"], clean["turn"]])
	# c3: anchored at its place it fights as before.
	_clear()
	var post := _from + _dir * 800.0
	var stood := _spawn(0, "flak", 1, _from)
	await _order(OrderKinds.MOVE, stood, post)
	for k in 900:
		await _ticks(1)
		if bool(stood.engine.get("anchored", false)):
			break
	var anchored := bool(stood.engine.get("anchored", false))
	var foe := _enemy(post + _side * 600.0)
	var fights := 0
	for k in 300:
		await _ticks(1)
		var s := _ships(stood)[0]
		if s.controls.fire and s.controller.get("target") == foe:
			fights += 1
	_check("c3 anchored at its place it fights as before, with the enemy as its target", anchored and fights > 0, "anchored %s, ticks firing with the target %d" % [str(anchored), fights])
	# c5 and c6: the blocked-route timer.
	var free: Dictionary = await _pinned(_from, to, false, 700)
	var held: Dictionary = await _pinned(_from, to, true, 700)
	_check("c5 a guide that cannot move for 600 ticks reads blocked, with no enemy", free["blocked"] == true, str(free))
	_check("c5 and with an enemy in reach the whole time", held["blocked"] == true, str(held))
	var near: Dictionary = await _pinned(_from + _dir * 200.0, _from, true, 700)
	_check("c6 a fight within the hold leash of its place for 600 ticks is not blocked", near["blocked"] == false and int(near["shots"]) > 0, str(near))
	_clear()

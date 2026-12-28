extends Node
## WHAT THIS IS: the check of how wingmen and the computer Admiral's bought ships mind a broken ship (damage_model
## "on"): a wingman with a dead engine or dead guns, a broken squadron sent home to dock, the slow seal of a bought
## capital ship (RepairData.CREW_SEAL_S; --ai-set=crew_seal_s=0 turns it off) and what the fun meter counts of it.
## HOW IT WORKS: the match is frozen (the world's own physics is off) and each case builds its own ships, breaks them
## by hand and asks for one think; the "live" steps let whole world ticks run. No Admiral of the match plays: the check
## makes its own AdmiralAI, only for its parts, so the only fleet thinks are the ones a case asks for. New members are
## reached by get(), call() and has_method(), so the check also runs, red, on the game without the change.
## WHO USES IT: main.gd with --test=damage5b_check (the check list's damage5b row: --no-pilots --no-jungle
## --no-admiral-ai --map=trace).

## One tick in seconds.
const DT := 1.0 / 60.0
## The match second a case starts at.
const T0 := 500.0
## The cases that must run.
const EXPECTED_CHECKS := 42
## The fun meter's part that reads broken ships.
const METER_PATH := "res://tests/lib/fun_probe_hurt.gd"

## The running match (set by setup()).
var world: World
## Cases counted so far.
var checks := 0
## Cases failed so far.
var failures := 0
## This check's own Admiral of each team, for its lanes and field.
var _ais: Array = []
## The pilot profiles a case made.
var _pilots: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	for t in 2:
		world.teams[t].income_mult = 0.0
	world.set_physics_process(false)
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what"; then clear the field.
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("damage5b_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage5b_check: FAIL %s: %s" % [case_name, what])
	_reset()


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was: Variant = Game.variants.get("damage_model", null)
	for t in 2:
		var ai := AdmiralAI.new(world, t)
		ai.lanes.view.prof.set_value("team_view", 0)
		_ais.append(ai)
	_reset()
	_case("w1_engine_home", _w1())
	_case("w2_back_follows", _w2())
	_case("w2_strayed_before", _w2_strayed())
	_case("w3_no_gun", _w3())
	_case("w3_both_out", _w3_both())
	_case("w4_controls", _w4())
	_case("w5_docks_live", _w5())
	_case("f1_flak_home_and_back", await _f1())
	_case("f2_near_and_doomed", _f2())
	_case("f3_half_the_ships", _f3())
	_case("f4_capital", _f4())
	_case("f5_assault", _f5())
	_case("f6_alarm", _f6())
	_case("f7_cap_full", _f7_cap())
	_case("f7_limit", _f7_limit())
	_case("f7_half_docked", _f7_half())
	_case("f7_one_dies", await _f7_delay())
	_case("f7_refused_renewal", await _f7_refused())
	_case("f8_no_merge", _f8_merge())
	_case("f8_no_helper", _f8_help())
	_case("f9_no_power", await _f9_power())
	_case("f9_docked", _f9_docked())
	_case("f10_human_and_rule", _f10())
	_case("f10_one_team", _f10_team())
	_case("g1_who_orders_home", _g1())
	_case("f11_short_refit", await _f11())
	_case("s1_seal", _s1())
	_case("s2_off_dies", _s2())
	_case("s3_work", _s3())
	_case("s4_others", _s4())
	_case("h1_no_option", _h1())
	_case("h2_two_holes", _h2())
	_case("h3_another_section", _h3())
	_case("h4_with_a_drone", _h4())
	_case("h5_one_team", _h5())
	_case("h6_same_section", _h6())
	_case("h7_another_controller", _h7())
	_case("h8_other_team_only", _h8())
	_case("h9_under_a_retreat", _h9())
	_case("o1_off", _o1())
	_case("r1_twice", _r1())
	_case("r2_probe", _r2())
	_costs()
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("damage5b_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("damage5b_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage5b_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Take every ship out quietly, forget the crews, the pilots a case made and the records, and put the teams, the
## switches and the clock back.
func _reset() -> void:
	world.set_physics_process(false)
	for s: Ship in world.ships.duplicate():
		world.combat.kill_silently(s)
	for p: PilotProfile in world.profiles.duplicate():
		if p.is_crew or _pilots.has(p):
			world.profiles.erase(p)
	_pilots.clear()
	for t in 2:
		var prod: Production = world.teams[t].production
		prod.items.clear()
		prod.repeat.clear()
		prod.standins.clear()
		prod.capacity.reserved = 0
		prod._cap_blocked = false
		var ts: TeamState = world.teams[t]
		ts.admiral = "ai"
		ts.treasury = 0.0
		ts.defend_point = Vector2.INF
		ts.defend_until = 0.0
		ts.siege_lane = ""
		ts.siege_phase = ""
		Game.team_variants[t] = {}
	world.squads.clear()
	world.orders.queue.clear()
	AiSet.clear()
	Game.variants["damage_model"] = "on"
	world.time = T0
	world.registry.rebuild_hashes()


## The reading "want x, got y" when `got` is not `want`, else "".
func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if got == want else " %s: %s, want %s;" % [label, str(got), str(want)]


## The point `d` from team `team`'s mothership toward the other one.
func _at(team: int, d: float) -> Vector2:
	var home := world.mothership(team).global_position
	return home + (world.mothership(1 - team).global_position - home).normalized() * d


## Stand ship `s` still at `at`, facing its own mothership.
func _put(s: Ship, at: Vector2) -> void:
	s.global_position = at
	s.rotation = (world.mothership(s.team).global_position - at).angle()
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()


## `count` bought ships of `hull` for team `team`, made at once: the record.
func _squad(hull: String, count: int, team: int = 0) -> Squad:
	var it: Dictionary = (world.teams[team].production as Production).spawn_now(hull, count)
	return world.squads.get(int(it["squad"])) as Squad


## The living ships of `rec`, in member order.
func _ships(rec: Squad) -> Array[Ship]:
	return SquadronThink.live_ships(world, rec)


## Stand the ships of `rec` at `at`, 60 apart.
func _place(rec: Squad, at: Vector2) -> void:
	var i := 0
	for s: Ship in _ships(rec):
		_put(s, at + Vector2(0.0, float(i) * 60.0))
		i += 1


## The kind of the standing order of `rec`, "" for none.
func _kind(rec: Squad) -> String:
	return str(rec.order.get("kind", ""))


## Open a breach in section `sec` of `s`.
func _hole(s: Ship, sec: int = 0) -> void:
	s.air_crew.open_breach(sec, 71, null)


## Set the crew of `s` to `pct` percent, and the hull's picture with it.
func _crew(s: Ship, pct: int) -> void:
	s.air_crew.set_alive(s.air_crew.full * pct / 100)
	s.follow_meter()


## Knock part `i` of `s` offline, now.
func _out(s: Ship, i: int) -> void:
	s.parts.hp[i] = 0
	s.parts.offline[i] = 1
	s.parts.since[i] = s.parts.tick_n


## Leave part `i` of `s` online at `pct` percent of its health.
func _mend(s: Ship, i: int, pct: int) -> void:
	s.parts.hp[i] = int(s.parts.rows[i]["hp_max"]) * pct / 100
	s.parts.offline[i] = 0


## The part numbers of the engine or the pods of `s`.
func _pods(s: Ship) -> Array:
	var out: Array = []
	if s.parts != null:
		for i in s.parts.count():
			if int(s.parts.rows[i]["cls"]) == ShipParts.CLASS_POD:
				out.append(i)
	return out


## Knock out every engine or pod of `s`.
func _engines_out(s: Ship) -> void:
	for i: int in _pods(s):
		_out(s, i)


## The part numbers of the guns of `s` that are aimed.
func _guns(s: Ship) -> Array:
	var out: Array = []
	if s.parts != null:
		for i in s.mounts.size():
			if s.mounts[i].mount_type != WeaponMount.AUTO and i < s.parts.mount_part.size() and s.parts.mount_part[i] >= 0:
				out.append(s.parts.mount_part[i])
	return out


## Launch a ship of hull `hid` for a new pilot of `team` in seat `seat`, with no brain at its sticks, at `at`.
func _pilot(hid: String, at: Vector2, team: int = 0, seat: int = 7) -> Ship:
	var p := PilotProfile.new("Check %d" % seat, team, seat, false)
	p.role = "mid"
	p.hull_id = hid
	world.profiles.append(p)
	_pilots.append(p)
	var s := world.launch(p)
	s.controller = null
	_put(s, at)
	s.visible_mask = 0xFF
	return s


## A leader pilot with one Fighter wingman of team 0: the leader `lead_d` from home with no brain, the wingman `behind`
## nearer home. {"pilot", "lead", "ship", "rec", "brain"}.
func _wing(lead_d: float, behind: float = 200.0) -> Dictionary:
	var pilot := PilotProfile.new("Lead", 0, 3, false)
	pilot.role = "mid"
	pilot.hull_id = "fighter"
	world.profiles.append(pilot)
	_pilots.append(pilot)
	var recs := Squads.make_wing(world, pilot, PackedStringArray(["fighter"]))
	var lead := world.launch(pilot)
	lead.controller = null
	_put(lead, _at(0, lead_d))
	lead.visible_mask = 0xFF
	var crew := Squads.crew_of(world, recs[0])
	var ship: Ship = crew.ship
	_put(ship, _at(0, lead_d - behind))
	var b := WingmanAI.new(world, crew)
	b.start(ship)
	ship.controller = b
	return {"pilot": pilot, "lead": lead, "ship": ship, "rec": recs[0], "brain": b}


## Give the wing of record `rec` the order `kind` on `target`, applied now.
func _order(rec: Squad, kind: String, target: Variant, settings: Dictionary = {}, target_kind: String = "unit") -> void:
	rec.order = {"kind": kind, "target_kind": target_kind, "target": target, "tick": world.tick_count, "settings": settings}


## One think of the wingman of scene `sc`, a think's ticks on.
func _wthink(sc: Dictionary) -> void:
	world.tick_count += WingmanAI.THINK_EVERY
	world.time += WingmanAI.THINK_EVERY * DT
	world.registry.rebuild_hashes()
	(sc["brain"] as WingmanAI).call("_think", sc["ship"])


## Fly ship `s` for up to `n` ticks with its brain, until `done` answers true: true when it did.
func _fly(s: Ship, n: int, done: Callable) -> bool:
	for i in n:
		world.time += DT
		world.tick_count += 1
		if i % 10 == 0:
			world.registry.rebuild_hashes()
		if not s.alive:
			return false
		s.sim_update(DT)
		if bool(done.call()):
			return true
	return false


## The count `key` of the brain of scene `sc`.
func _brain_count(sc: Dictionary, key: String) -> int:
	var counts: Variant = (sc["brain"] as WingmanAI).get("hurt_count")
	return int((counts as Dictionary).get(key, 0)) if counts is Dictionary else 0


## A fleet of team `team` on this check's Admiral, with an order delay of `delay` ticks. {"fleet", "react", "prof"}.
func _fleet(team: int = 0, delay: int = 0) -> Dictionary:
	var ai: AdmiralAI = _ais[team]
	var p := AdmiralProfile.make("standard", team)
	p.set_value("fleet_play", 1)
	p.set_value("fleet_order_delay_ticks", delay * 1000)
	p.set_value("react_under_attack", 1)
	p.set_value("fleet_retreat_below", 0)
	var react := AdmiralReactions.new(world, team, ai.lanes, ai.field, p)
	var f := AdmiralFleet.new(world, team, ai.lanes, react, p)
	f.replay_goal("bot")
	return {"fleet": f, "react": react, "prof": p}


## One think of fleet `f` at match second `at`, with the order cap's window empty.
func _think(f: AdmiralFleet, at: float) -> void:
	world.time = at
	world.tick_count += 301
	f.think(world.teams[f.team])


## Counter `key` of fleet `f`.
func _cnt(f: AdmiralFleet, key: String) -> int:
	return int(f.counters.get(key, 0))


## Counter `key` of the outbox of fleet `f`.
func _sent_cnt(f: AdmiralFleet, key: String) -> int:
	return int(f.outbox.stats().get(key, 0))


## Is `rec` among the free squadrons of `f`?
func _free(f: AdmiralFleet, rec: Squad) -> bool:
	return f.free_squads().has(rec)


## A squadron of `n` Fighters of `team`, `d` from home, the first `out` of them without an engine.
func _fighters(d: float, out: int, n: int = 3, team: int = 0) -> Squad:
	var rec := _squad("fighter", n, team)
	_place(rec, _at(team, d))
	var ships := _ships(rec)
	for i in out:
		_engines_out(ships[i])
	return rec


## A Flak `d` from home with one hole.
func _flak(d: float, holed: bool = true) -> Squad:
	var rec := _squad("flak", 1)
	_place(rec, _at(0, d))
	if holed:
		_hole(_ships(rec)[0])
	return rec


## Let whole world ticks run until `done` answers true or `n` ticks passed, calling `each` (when given) every 300th:
## true when `done` did.
func _live(n: int, done: Callable = Callable(), each: Callable = Callable()) -> bool:
	world.registry.rebuild_hashes()
	world.set_physics_process(true)
	var start := world.tick_count
	var next := start + 300
	var got := false
	while world.tick_count < start + n:
		await get_tree().physics_frame
		if each.is_valid() and world.tick_count >= next:
			next += 300
			each.call()
		if done.is_valid() and bool(done.call()):
			got = true
			break
	world.set_physics_process(false)
	return got


# --- wingmen -----------------------------------------------------------------------

## w1: a wingman without an engine goes home, whatever its order, and is back at it at the first think with one.
func _w1() -> String:
	var what := ""
	for word: String in ["follow", "guard", "hold"]:
		var sc := _wing(12000.0)
		var s: Ship = sc["ship"]
		var rec: Squad = sc["rec"]
		if word == "guard":
			_order(rec, OrderKinds.GUARD, _pilot("flak", _at(0, 12300.0)).uid)
		elif word == "hold":
			_order(rec, OrderKinds.HOLD, Vector2i(_at(0, 11800.0)), {"heading": 0}, "point")
		_wthink(sc)
		var b: WingmanAI = sc["brain"]
		var normal: String = b.mode
		what += _eq(word + ", whole", normal, word)
		_engines_out(s)
		for i in 3:
			_wthink(sc)
		what += _eq(word + ", engine out: mode", b.mode, "home") + _eq(word + ": state", b.state, "home")
		what += _eq(word + ": no stray", rec.engine.has("strayed"), false) + _eq(word + ": counted", _brain_count(sc, "wing home"), 1)
		for i: int in _pods(s):
			_mend(s, i, 100)
		_wthink(sc)
		what += _eq(word + ", engine back", b.mode, normal)
		_reset()
	return what


## w2: 9,000 from its leader when the engine is back, it follows again and is no straggler; flown, it is under 6,000
## within 20 s.
func _w2() -> String:
	var sc := _wing(20000.0, 9000.0)
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	var b: WingmanAI = sc["brain"]
	_engines_out(s)
	for i in 100:
		_wthink(sc)
	var what := _eq("engine out: mode", b.mode, "home") + _eq("engine out: strayed", rec.engine.has("strayed"), false)
	for i: int in _pods(s):
		_mend(s, i, 100)
	_wthink(sc)
	what += _eq("engine back: mode", b.mode, "follow") + _eq("engine back: strayed", rec.engine.has("strayed"), false)
	var lead: Ship = sc["lead"]
	var near := _fly(s, 1200, func() -> bool: return s.global_position.distance_to(lead.global_position) < 6000.0)
	return what + _eq("under 6,000 within 20 s", near, true)


## w2 (a control): a wingman that strayed before its engine died goes on home.
func _w2_strayed() -> String:
	var sc := _wing(20000.0, 9000.0)
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	var b: WingmanAI = sc["brain"]
	for i in 100:
		_wthink(sc)
	var what := _eq("strayed", rec.engine.has("strayed"), true)
	_engines_out(s)
	_wthink(sc)
	for i: int in _pods(s):
		_mend(s, i, 100)
	_wthink(sc)
	return what + _eq("mode", b.mode, "home")


## w3: without its guns a wingman picks no target and shoots nothing; an attack order still ends with its target.
func _w3() -> String:
	var what := ""
	for word: String in ["follow", "cover", "attack"]:
		var sc := _wing(12000.0)
		var s: Ship = sc["ship"]
		var rec: Squad = sc["rec"]
		var b: WingmanAI = sc["brain"]
		var e := _pilot("fighter", _at(0, 12300.0), 1, 8)
		if word == "cover":
			_order(rec, OrderKinds.ESCORT, (sc["lead"] as Ship).uid, {"role": "defend"})
		elif word == "attack":
			_order(rec, OrderKinds.ATTACK, e.uid)
		_wthink(sc)
		what += _eq(word + ", whole: target", b.target == e, true)
		for i: int in _guns(s):
			_out(s, i)
		_wthink(sc)
		what += _eq(word + ": mode", b.mode, word) + _eq(word + ": target", b.target == null and b.lock_target == null, true)
		var shot := [false]
		var watch := func() -> bool:
			shot[0] = shot[0] or s.controls.fire
			return false
		_fly(s, 60, watch)
		what += _eq(word + ": fired", shot[0], false) + _eq(word + ": counted", _brain_count(sc, "wing no gun"), 1)
		if word == "attack":
			world.combat.kill_silently(e)
			_wthink(sc)
			what += _eq("attack, target dead: order", _kind(rec), OrderKinds.ESCORT)
		_reset()
	return what


## w3: engine and guns out: home, no target though an enemy is within 900; an attack order ends at the first think back.
func _w3_both() -> String:
	var sc := _wing(12000.0)
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	var b: WingmanAI = sc["brain"]
	var e := _pilot("fighter", _at(0, 12100.0), 1, 8)
	_order(rec, OrderKinds.ATTACK, e.uid)
	_engines_out(s)
	for i: int in _guns(s):
		_out(s, i)
	_wthink(sc)
	var what := _eq("mode", b.mode, "home") + _eq("target", b.target == null and b.lock_target == null, true)
	world.combat.kill_silently(e)
	_wthink(sc)
	what += _eq("still under the order", _kind(rec), OrderKinds.ATTACK)
	for i: int in _pods(s):
		_mend(s, i, 100)
	_wthink(sc)
	return what + _eq("first think back: order", _kind(rec), OrderKinds.ESCORT)


## w4 (a control): a hurt engine that is online and a dead booster send nobody home; a stray and a gone leader are as
## before, and a leader that dies while its wingman is on the way home leaves no old state for the next launch.
func _w4() -> String:
	var sc := _wing(12000.0)
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	var b: WingmanAI = sc["brain"]
	for i: int in _pods(s):
		_mend(s, i, 30)
	if s.parts.booster >= 0:
		_out(s, s.parts.booster)
	_wthink(sc)
	var what := _eq("hurt engine, no booster", b.mode, "follow")
	world.combat.kill_silently(sc["lead"])
	_wthink(sc)
	what += _eq("leader gone", b.mode, "home")
	_reset()
	sc = _wing(20000.0, 9000.0)
	s = sc["ship"]
	rec = sc["rec"]
	b = sc["brain"]
	for i in 100:
		_wthink(sc)
	what += _eq("a real stray", b.mode, "home") + _eq("strayed", rec.engine.has("strayed"), true)
	_reset()
	sc = _wing(12000.0)
	s = sc["ship"]
	rec = sc["rec"]
	b = sc["brain"]
	_engines_out(s)
	_wthink(sc)
	world.combat.kill_silently(sc["lead"])
	_wthink(sc)
	what += _eq("leader gone on the way", b.mode, "home")
	for i: int in _pods(s):
		_mend(s, i, 100)
	# (As after a respawn: only a docked pilot can launch.)
	var pilot: PilotProfile = sc["pilot"]
	pilot.state = "docked"
	pilot.hull_id = "fighter"
	pilot.ship = null
	var lead := world.launch(pilot)
	if lead == null:
		return what + " no new launch: state %s, hull '%s', mothership %s;" % [pilot.state, pilot.hull_id, str(world.mothership(0).available())]
	lead.controller = null
	_put(lead, s.global_position + Vector2(200.0, 0.0))
	_wthink(sc)
	return what + _eq("new launch: mode", b.mode, "follow") + _eq("strayed", rec.engine.has("strayed"), false)


## w5: flown live, a wingman without an engine gets to the dock.
func _w5() -> String:
	var sc := _wing(2700.0)
	var s: Ship = sc["ship"]
	var crew := Squads.crew_of(world, sc["rec"])
	_engines_out(s)
	_wthink(sc)
	var what := _eq("mode", (sc["brain"] as WingmanAI).mode, "home")
	var done := func() -> bool:
		_engines_out(s)
		return crew.state == "docked"
	return what + _eq("docked without an engine", _fly(s, 7200, done), true)


# --- the fleet ---------------------------------------------------------------------

## f1: a holed Flak gets one Retreat and is not free; flown live it docks, comes out whole and gets a Move.
func _f1() -> String:
	var made := _fleet()
	var f: AdmiralFleet = made["fleet"]
	var rec := _flak(20000.0)
	_think(f, T0)
	var what := _eq("order", _kind(rec), OrderKinds.RETREAT) + _eq("broken_orders", _cnt(f, "broken_orders"), 1)
	for i in 3:
		_think(f, T0 + 6.0 * (i + 1))
	what += _eq("applied", _cnt(f, "broken_applied"), 1) + _eq("orders after three more", _cnt(f, "broken_orders"), 1)
	what += _eq("free", _free(f, rec), false) + _eq("leak trip", _cnt(f, "broken_leak"), 1)
	if what != "":
		return what
	var think := func() -> void: f.think(world.teams[0])
	var docked: bool = await _live(18000, func() -> bool: return rec.aboard > 0, think)
	if not docked:
		return " never docked: %s, order %s;" % [str(_ships(rec).size()), _kind(rec)]
	var out: bool = await _live(3600, func() -> bool: return rec.aboard == 0 and not _ships(rec).is_empty(), think)
	if not out:
		return " never came out;"
	var s := _ships(rec)[0]
	what += _eq("holes", s.air_crew.open.size(), 0) + _eq("crew", s.air_crew.alive, s.air_crew.full)
	var moved: bool = await _live(1800, func() -> bool: return _kind(rec) == OrderKinds.MOVE, think)
	return what + _eq("a Move", moved, true)


## f2: a holed Flak near home stays, one that cannot get there stays (also without engines); under half its crew it goes.
func _f2() -> String:
	var probe := _ships(_flak(10000.0))[0]
	var per_tick := 10000.0 / float(HurtRule.way(probe, 10000.0))
	print("damage5b_check: a holed Flak goes home by the leak from %d out and is doomed from %d out" % [
			roundi(HurtRule.until(probe, 50) * 100.0 / LifeData.WAY_PCT * per_tick), roundi(HurtRule.until(probe, 0) * 100.0 / LifeData.WAY_PCT * per_tick)])
	_reset()
	var what := ""
	for row: Array in [[10000.0, true, false, 100, false], [38000.0, true, false, 100, false], [38000.0, true, true, 100, false], [10000.0, false, false, 45, true]]:
		var f: AdmiralFleet = _fleet()["fleet"]
		var rec := _flak(row[0], row[1])
		var s := _ships(rec)[0]
		if row[2]:
			_engines_out(s)
		_crew(s, row[3])
		_think(f, T0)
		what += _eq("at %d holed %s engines out %s crew %d%%: sent" % [roundi(row[0]), str(row[1]), str(row[2]), row[3]], _kind(rec) == OrderKinds.RETREAT, row[4])
		_reset()
	return what


## f3: a squadron goes when at least half of its living ships are hurt.
func _f3() -> String:
	var what := ""
	for row: Array in [[3, 1, false], [3, 2, true], [2, 1, true]]:
		var f: AdmiralFleet = _fleet()["fleet"]
		var rec := _fighters(15000.0, row[1])
		if int(row[0]) == 2:
			world.combat.kill_silently(_ships(rec)[2])
		_think(f, T0)
		what += _eq("%d living, %d without an engine: sent" % [row[0], row[1]], _kind(rec) == OrderKinds.RETREAT, row[2])
		_reset()
	# The hurt ones looked at last count as much as the first.
	var late: AdmiralFleet = _fleet()["fleet"]
	var last := _fighters(15000.0, 0)
	_engines_out(_ships(last)[1])
	_engines_out(_ships(last)[2])
	_think(late, T0)
	what += _eq("the last two of three without an engine: sent", _kind(last), OrderKinds.RETREAT)
	_reset()
	return what


## f4: a holed Destroyer gets no order (a capital ship never docks).
func _f4() -> String:
	var f: AdmiralFleet = _fleet()["fleet"]
	var rec := _squad("destroyer", 1)
	_place(rec, _at(0, 15000.0))
	_hole(_ships(rec)[0])
	_think(f, T0)
	return _eq("broken_orders", _cnt(f, "broken_orders"), 0) + _eq("retreat", _kind(rec) == OrderKinds.RETREAT, false)


## f5: no broken squadron is sent home during an assault; one already on its way goes on. After the assault a siege
## frigate gets its rally Move first and the Retreat after the resend gap.
func _f5() -> String:
	var f: AdmiralFleet = _fleet()["fleet"]
	var ts: TeamState = world.teams[0]
	var a := _fighters(15000.0, 2)
	_think(f, T0)
	var what := _eq("before the assault: sent", _kind(a), OrderKinds.RETREAT)
	ts.siege_lane = "bot"
	ts.siege_phase = "assault"
	var b := _fighters(12000.0, 2)
	for i in 5:
		_think(f, T0 + 6.0 * (i + 1))
	what += _eq("in the assault: orders", _cnt(f, "broken_orders"), 1) + _eq("the one on its way", _kind(a), OrderKinds.RETREAT)
	what += _eq("the new one", _kind(b) == OrderKinds.RETREAT, false)
	ts.siege_phase = "gather"
	_think(f, T0 + 40.0)
	what += _eq("gather: sent", _kind(b), OrderKinds.RETREAT)
	_reset()
	f = _fleet()["fleet"]
	ts.siege_lane = "bot"
	ts.siege_phase = "assault"
	var fr := _flak(20000.0)
	_think(f, T0)
	what += _eq("siege frigate: not sent home", _cnt(f, "broken_orders"), 0)
	ts.siege_lane = ""
	ts.siege_phase = ""
	_think(f, T0 + 10.0)
	what += _eq("assault over: a Move first", _kind(fr), OrderKinds.MOVE)
	_think(f, T0 + 11.0)
	what += _eq("1 s on: no Retreat", _kind(fr) == OrderKinds.RETREAT, false)
	_think(f, T0 + 15.5)
	what += _eq("5 s on: Retreat", _kind(fr), OrderKinds.RETREAT)
	# An assault that begins 200 s after the Retreat: past the time limit the one on its way still flies on.
	_reset()
	f = _fleet()["fleet"]
	var slow := _flak(20000.0)
	_think(f, T0)
	what += _eq("slow one sent", _kind(slow), OrderKinds.RETREAT)
	ts.siege_lane = "bot"
	ts.siege_phase = "assault"
	_think(f, T0 + 200.0)
	_think(f, T0 + 241.0)
	_think(f, T0 + 300.0)
	return what + _eq("past the limit in the assault: free", _free(f, slow), false) + _eq("its order", _kind(slow), OrderKinds.RETREAT)


## f6: the base alarm calls a squadron on its way home back only within its reach (a big ship 18,000, strike craft
## 12,000); afterwards it is sent home again.
func _f6() -> String:
	var what := ""
	for row: Array in [["flak", 15000.0, true], ["fighter", 15000.0, false], ["fighter", 9000.0, true]]:
		var made := _fleet()
		var f: AdmiralFleet = made["fleet"]
		var react: AdmiralReactions = made["react"]
		var ts: TeamState = world.teams[0]
		var point := _at(0, 3000.0)
		var rec := _flak(3000.0 + float(row[1])) if str(row[0]) == "flak" else _fighters(3000.0 + float(row[1]), 2)
		var label := "%s %d from the point" % [row[0], roundi(row[1])]
		_think(f, T0)
		what += _eq(label + ": sent", _kind(rec), OrderKinds.RETREAT)
		ts.defend_point = point
		ts.defend_until = T0 + 13.0
		world.time = T0 + 1.0
		react._attack_act(ts)
		what += _eq(label + ", alarm: order", _kind(rec), OrderKinds.MOVE if row[2] else OrderKinds.RETREAT)
		_think(f, T0 + 2.0)
		ts.defend_until = 0.0
		world.time = T0 + 13.0
		react._attack_act(ts)
		_think(f, T0 + 13.5)
		what += _eq(label + ", just after: a second order", _cnt(f, "broken_orders"), 1)
		_think(f, T0 + 19.0)
		what += _eq(label + ", after the gap: order", _kind(rec), OrderKinds.RETREAT) + _eq(label + ": orders", _cnt(f, "broken_orders"), 2 if row[2] else 1)
		_reset()
	return what


## One think of the fleet `made` with the order cap's one place taken: an order of the Admiral's seat was just given.
func _think_crowded(made: Dictionary, at: float) -> void:
	var f: AdmiralFleet = made["fleet"]
	world.time = at
	(made["react"] as AdmiralReactions).send("cap_full", OrderKinds.SET_REPEAT, {"repeat": 0}, [], "id", "fighter")
	f.think(world.teams[f.team])


## f7: a Retreat dropped by a full order cap (one order here) is asked for again at the next think.
func _f7_cap() -> String:
	var made := _fleet()
	var f: AdmiralFleet = made["fleet"]
	(made["prof"] as AdmiralProfile).set_value("fleet_cap_orders", 1000)
	var rec := _fighters(15000.0, 2)
	_think_crowded(made, T0)
	var what := _eq("cap full: dropped", _sent_cnt(f, "dropped_retreat"), 1) + _eq("order", _kind(rec), "")
	_think(f, T0 + 1.0)
	return what + _eq("next think: sent", _kind(rec), OrderKinds.RETREAT)


## f7: after sendhome_limit_s the Retreat is renewed, also when the renewal is dropped once.
func _f7_limit() -> String:
	AiSet.take("sendhome_limit_s=50")
	var made := _fleet()
	AiSet.clear()
	var f: AdmiralFleet = made["fleet"]
	(made["prof"] as AdmiralProfile).set_value("fleet_cap_orders", 1000)
	var rec := _fighters(15000.0, 2)
	_think(f, T0)
	_think(f, T0 + 49.0)
	var what := _eq("at 49 s", _sent_cnt(f, "broken_ok"), 1)
	_think(f, T0 + 51.0)
	what += _eq("at 51 s", _sent_cnt(f, "broken_ok"), 2)
	_think_crowded(made, T0 + 102.0)
	what += _eq("renewal dropped", _sent_cnt(f, "dropped_retreat"), 1)
	_think(f, T0 + 103.0)
	return what + _eq("asked again", _sent_cnt(f, "broken_ok"), 3) + _eq("order", _kind(rec), OrderKinds.RETREAT)


## f7: a renewal the order cap drops leaves the old Retreat's note: a squadron that docks a ship before the next think is
## still not free.
func _f7_half() -> String:
	AiSet.take("sendhome_limit_s=50")
	var made := _fleet()
	AiSet.clear()
	var f: AdmiralFleet = made["fleet"]
	(made["prof"] as AdmiralProfile).set_value("fleet_cap_orders", 1000)
	var rec := _fighters(15000.0, 2)
	_think(f, T0)
	_think_crowded(made, T0 + 51.0)
	var what := _eq("renewal dropped", _sent_cnt(f, "dropped_retreat"), 1)
	DockRefit.dock_ship(world, rec, _ships(rec)[0])
	return what + _eq("aboard", rec.aboard, 1) + _eq("free", _free(f, rec), false)


## f7: one order for two squadrons, one of which dies before it lands: the other is sent after the gap.
func _f7_delay() -> String:
	var f: AdmiralFleet = _fleet(0, 18)["fleet"]
	var a := _fighters(15000.0, 2)
	var b := _fighters(12000.0, 2)
	_think(f, T0)
	var what := _eq("one order", _sent_cnt(f, "broken_ok"), 1) + _eq("squadrons", _cnt(f, "broken_squads"), 2)
	for s: Ship in _ships(a):
		world.combat.kill_silently(s)
	await _live(30)
	what += _eq("refused: no Retreat", _kind(b) == OrderKinds.RETREAT, false)
	_think(f, T0 + 6.0)
	await _live(30)
	return what + _eq("sent again", _kind(b), OrderKinds.RETREAT)


## f7: a renewal that is refused is not counted as applied: the old Retreat still standing proves nothing.
func _f7_refused() -> String:
	AiSet.take("sendhome_limit_s=50")
	var made := _fleet(0, 18)
	AiSet.clear()
	var f: AdmiralFleet = made["fleet"]
	var a := _fighters(15000.0, 2)
	var b := _fighters(12000.0, 2)
	_think(f, T0)
	await _live(30)
	_think(f, T0 + 6.0)
	var what := _eq("applied", _cnt(f, "broken_applied"), 2)
	_think(f, T0 + 60.0)
	what += _eq("renewed", _sent_cnt(f, "broken_ok"), 2)
	for s: Ship in _ships(a):
		world.combat.kill_silently(s)
	await _live(30)
	_think(f, T0 + 66.0)
	return what + _eq("applied after the refused renewal", _cnt(f, "broken_applied"), 2) + _eq("the other's order", _kind(b), OrderKinds.RETREAT)


## f8: two broken short squadrons side by side are not merged.
func _f8_merge() -> String:
	# (The control: two whole short squadrons standing there do merge.)
	var made := _fleet()
	var f: AdmiralFleet = made["fleet"]
	(made["prof"] as AdmiralProfile).set_value("fleet_merge", 1)
	_fighters(15000.0, 0, 2)
	_fighters(15300.0, 0, 2)
	_think(f, T0)
	var what := _eq("control merges", _sent_cnt(f, "merge_ok"), 1)
	_reset()
	made = _fleet()
	f = made["fleet"]
	(made["prof"] as AdmiralProfile).set_value("fleet_merge", 1)
	var a := _fighters(15000.0, 1, 2)
	var b := _fighters(15300.0, 1, 2)
	_think(f, T0)
	return what + _eq("merges", _sent_cnt(f, "merge_ok"), 0) + _eq("first", _kind(a), OrderKinds.RETREAT) + _eq("second", _kind(b), OrderKinds.RETREAT)


## f8: a helper group whose only squadron is broken is emptied.
func _f8_help() -> String:
	var f: AdmiralFleet = _fleet()["fleet"]
	var pts: PackedVector2Array = f.influence.lane_pts("bot")
	var at: Vector2 = pts[pts.size() / 2]
	_pilot("fighter", at)
	for i in 3:
		_pilot("destroyer", at + Vector2(1500.0, 300.0 * i), 1, 10 + i)
	var rec := _fighters(15000.0, 2)
	_place(rec, at + Vector2(-500.0, 0.0))
	f._help = {"lane": "bot", "ids": [rec.id], "point": at}
	_think(f, T0)
	return _eq("order", _kind(rec), OrderKinds.RETREAT) + _eq("helper group", f._help.get("ids", []), [])


## The posture's share after a think, then after a second one 30 ticks of play later, with a Flak (`flak`: 0 none, 1
## holed, 2 whole) beside three Fighters and one enemy Destroyer.
func _power_run(flak: int) -> Array:
	var made := _fleet(0, 18)
	var f: AdmiralFleet = made["fleet"]
	# (The whole map is the fight area and turrets count nothing: the enemy's strength is the one Destroyer's.)
	(made["prof"] as AdmiralProfile).set_value("fleet_area_radius", 100000000)
	(made["prof"] as AdmiralProfile).set_value("fleet_turret_pts", 0)
	_pilot("destroyer", _at(0, 38000.0), 1, 10)
	_fighters(9000.0, 0)
	if flak > 0:
		_flak(20000.0, flak == 1)
	_think(f, T0)
	var out: Array = [snappedf(f.posture.ratio, 0.000001)]
	await _live(30)
	_think(f, T0 + 6.0)
	out.append(snappedf(f.posture.ratio, 0.000001))
	_reset()
	return out


## f9: a broken Flak adds nothing to our strength, in the think that sends it and in the next.
func _f9_power() -> String:
	var none: Array = await _power_run(0)
	var holed: Array = await _power_run(1)
	var whole: Array = await _power_run(2)
	print("damage5b_check: shares without a Flak %s, with a holed one %s, a whole one %s" % [str(none), str(holed), str(whole)])
	return _eq("shares with a holed Flak", holed, none) + _eq("a whole Flak counts", whole[0] > none[0] and whole[1] > none[1], true)


## f9: a squadron with one ship docked is not free and another squadron's Move goes through, also past the time limit.
func _f9_docked() -> String:
	var f: AdmiralFleet = _fleet()["fleet"]
	var a := _fighters(15000.0, 2)
	_think(f, T0)
	DockRefit.dock_ship(world, a, _ships(a)[0])
	var b := _fighters(9000.0, 0)
	_think(f, T0 + 6.0)
	var what := _eq("aboard", a.aboard, 1) + _eq("free", _free(f, a), false) + _eq("the other's Move", _kind(b), OrderKinds.MOVE)
	_think(f, T0 + 300.0)
	return what + _eq("free past the limit", _free(f, a), false)


## f11: a broken squadron short of a ship docks and its refit is not paid: flown live, the fleet cancels the refit after
## 30 s and the two launch. A squadron it did not send home keeps its unpaid refit.
func _f11() -> String:
	var f: AdmiralFleet = _fleet()["fleet"]
	var other := _squad("fighter", 2)
	for s: Ship in _ships(other).duplicate():
		DockRefit.dock_ship(world, other, s)
	DockRefit.complete_dock(world, other)
	var rec := _fighters(9000.0, 1, 2)
	_think(f, T0)
	var what := _eq("order", _kind(rec), OrderKinds.RETREAT) + _eq("the other's refit", other.refit_item != "", true)
	var think := func() -> void: f.think(world.teams[0])
	var docked_now := func() -> bool:
		world.teams[0].treasury = 0.0
		return rec.aboard == 2
	var docked: bool = await _live(18000, docked_now, think)
	if not docked:
		return what + " never docked: aboard %d, order %s;" % [rec.aboard, _kind(rec)]
	what += _eq("refit waiting", rec.refit_item != "", true)
	var since := world.tick_count
	var out_now := func() -> bool:
		world.teams[0].treasury = 0.0
		return rec.aboard == 0 and _ships(rec).size() == 2
	var out: bool = await _live(3600, out_now, think)
	if not out:
		return what + " never came out: aboard %d, refit '%s';" % [rec.aboard, rec.refit_item]
	what += _eq("not before 30 s", world.tick_count - since >= 1790, true) + _eq("cancels", _cnt(f, "broken_refits_cancelled"), 1)
	what += _eq("the other still waits", [other.aboard, other.refit_item != ""], [2, true])
	_think(f, world.time + 6.0)
	return what + _eq("the trip is over", f._broken.has(rec.id), false)


## f10: a human Admiral's team is left alone, and so is a team with hurt_rule=0 (with a computer team: sent).
func _f10() -> String:
	var what := ""
	for row: Array in [["computer", true], ["human", false], ["rule 0", false]]:
		var f: AdmiralFleet = _fleet()["fleet"]
		var rec := _fighters(15000.0, 2)
		if str(row[0]) == "human":
			world.teams[0].admiral = "human"
		elif str(row[0]) == "rule 0":
			AiSet.take("hurt_rule=0")
		_think(f, T0)
		what += _eq(str(row[0]) + ": sent", _kind(rec) == OrderKinds.RETREAT, row[1])
		_reset()
	# The human's own pull-back at the last ship stays.
	var f2: AdmiralFleet = _fleet()["fleet"]
	world.teams[0].admiral = "human"
	var last := _fighters(15000.0, 0, 2)
	SquadronThink.think(world, last)
	world.combat.kill_silently(_ships(last)[0])
	_engines_out(_ships(last)[0])
	_think(f2, T0)
	what += _eq("human, last ship: fleet orders", _cnt(f2, "broken_orders"), 0)
	SquadronThink.think(world, last)
	what += _eq("human, last ship: pulled back", _kind(last), OrderKinds.RETREAT)
	_reset()
	return what


## f10: with the model on for one team only, only that team's squadron is sent.
func _f10_team() -> String:
	var what := ""
	for on_team in 2:
		var a := _fighters(15000.0, 2, 3, 0)
		var b := _fighters(15000.0, 2, 3, 1)
		for t in 2:
			Game.team_variants[t]["damage_model"] = "on" if t == on_team else "off"
		for t in 2:
			var f: AdmiralFleet = _fleet(t)["fleet"]
			_think(f, T0)
		what += _eq("team %d on: team 0 sent" % on_team, _kind(a) == OrderKinds.RETREAT, on_team == 0)
		what += _eq("team %d on: team 1 sent" % on_team, _kind(b) == OrderKinds.RETREAT, on_team == 1)
		_reset()
	return what


## g1: a holed Flak far out: a human Admiral's fleet gets no Retreat (that Admiral orders it home), a computer's does.
func _g1() -> String:
	var what := ""
	for admiral: String in ["human", "ai"]:
		var f: AdmiralFleet = _fleet()["fleet"]
		world.teams[0].admiral = admiral
		var rec := _flak(20000.0)
		for i in 20:
			_think(f, T0 + 6.0 * i)
			SquadronThink.think(world, rec)
		var home := _kind(rec) == OrderKinds.RETREAT
		what += _eq("Admiral %s: a Retreat" % admiral, home, admiral == "ai")
		if admiral == "human":
			what += _eq("Admiral human: broken_orders", _cnt(f, "broken_orders"), 0)
		_reset()
	return what


# --- the seal ----------------------------------------------------------------------

## A bought capital `hull` with one hole: {"rec", "ship"}.
func _holed(hull: String) -> Dictionary:
	var rec := _squad(hull, 1)
	_place(rec, _at(0, 15000.0))
	var s := _ships(rec)[0]
	_hole(s)
	return {"rec": rec, "ship": s}


## One tick by hand: the clocks, then for the ship (and for `other` when given) its team's squadron thinks and its timers.
func _seal_tick(s: Ship, other: Ship = null) -> void:
	world.tick_count += 1
	world.time += DT
	for ship: Ship in [s, other]:
		if ship == null:
			continue
		SquadronThink.tick_team(world, ship.team)
		if ship.alive:
			ship._timers(DT)


## Tick a holed `hull` until the hole is shut or the ship is dead: [the ticks, sealed, the crew's share in percent].
## With `busy`, a new order every 3 ticks.
func _seal_run(hull: String, busy: bool) -> Array:
	var sc := _holed(hull)
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	var n := 0
	while s.alive and s.air_crew.alive > 0 and not s.air_crew.open.is_empty() and n < 12000:
		if busy and n % 3 == 0:
			_order(rec, OrderKinds.STOP, 0, {}, "none")
		_seal_tick(s)
		n += 1
	var out: Array = [n, s.alive and s.air_crew.open.is_empty(), roundi(s.air_crew.share() * 100.0)]
	_reset()
	return out


## s1: with crew_seal_s=60 the crew shuts one hole in 240 regular thinks, extra thinks or not.
func _s1() -> String:
	var what := ""
	for row: Array in [["destroyer", 84, 86], ["battlecruiser", 94, 95]]:
		for busy: bool in [false, true]:
			AiSet.take("crew_seal_s=60")
			var got := _seal_run(row[0], busy)
			print("damage5b_check: seal %s busy %s: %d ticks, sealed %s, crew %d%%" % [row[0], str(busy), got[0], str(got[1]), got[2]])
			what += _eq("%s busy %s: sealed" % [row[0], str(busy)], got[1], true)
			what += _eq("%s busy %s: %d ticks in 3,585 to 3,601" % [row[0], str(busy), got[0]], got[0] >= 3585 and got[0] <= 3601, true)
			what += _eq("%s busy %s: crew %d%% in band" % [row[0], str(busy), got[2]], got[2] >= int(row[1]) and got[2] <= int(row[2]), true)
	return what


## s2 (a control): with the seal off a holed capital ship with no drone dies.
func _s2() -> String:
	var what := ""
	for row: Array in [["destroyer", 8700], ["battlecruiser", 9300]]:
		AiSet.take("crew_seal_s=0")
		var got := _seal_run(row[0], false)
		what += _eq("%s: dead" % row[0], got[1], false) + _eq("%s: after %d ticks, want %d" % [row[0], got[0], row[1]], absi(int(got[0]) - int(row[1])) <= 2, true)
	return what


## The seal work on a holed Destroyer after one regular think, `set_up` done to it first; -1 without the member.
func _one_think(set_up: Callable) -> int:
	var sc := _holed("destroyer")
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	set_up.call(s)
	world.tick_count = 15 * (world.tick_count / 15 + 1) + rec.id % 15
	SquadronThink.think(world, rec)
	var got := s.repair.seal_work
	# (A ship a case only marked dead is still in the world: alive again, so that the clearing takes it out.)
	s.alive = true
	_reset()
	return got


## s3: one regular think does 375 of the capital's seal; none under 40% crew, dead or with 0 seconds; a drone adds.
func _s3() -> String:
	AiSet.take("crew_seal_s=60")
	var what := _eq("40% crew", _one_think(func(s: Ship) -> void: _crew(s, 40)), 375)
	AiSet.take("crew_seal_s=60")
	what += _eq("no air", _one_think(func(s: Ship) -> void: s.air_crew.air = 0), 375)
	AiSet.take("crew_seal_s=60")
	what += _eq("39% crew", _one_think(func(s: Ship) -> void: _crew(s, 39)), 0)
	AiSet.take("crew_seal_s=60")
	what += _eq("dead", _one_think(func(s: Ship) -> void: s.alive = false), 0)
	AiSet.take("crew_seal_s=0")
	what += _eq("0 seconds", _one_think(func(_s: Ship) -> void: pass), 0)
	AiSet.take("crew_seal_s=60")
	var sc := _holed("destroyer")
	var s2: Ship = sc["ship"]
	for i in 15:
		world.tick_count += 1
		s2.repair.mend(s2, 100)
		SquadronThink.tick_team(world, 0)
	return what + _eq("beside a drone, 15 ticks", s2.repair.seal_work, 1875)


## s4: a Flak and a pilot's Destroyer shut nothing themselves.
func _s4() -> String:
	AiSet.take("crew_seal_s=60")
	var f := _ships(_flak(15000.0))[0]
	var d := _pilot("destroyer", _at(0, 12000.0))
	_hole(d)
	for i in 45:
		_seal_tick(f)
		d._timers(DT)
	return _eq("flak", f.repair.seal_work, 0) + _eq("pilot's destroyer", d.repair.seal_work, 0)


# --- the seal with no option given -------------------------------------------------

## h1: with no option given a bought capital ship's own crew shuts one hole in a minute.
func _h1() -> String:
	var what := ""
	for row: Array in [["destroyer", 84, 86], ["battlecruiser", 94, 95]]:
		var got := _seal_run(row[0], false)
		what += _eq("%s: sealed" % row[0], got[1], true)
		what += _eq("%s: %d ticks in 3,585 to 3,601" % [row[0], got[0]], got[0] >= 3585 and got[0] <= 3601, true)
		what += _eq("%s: crew %d%% in band" % [row[0], got[2]], got[2] >= int(row[1]) and got[2] <= int(row[2]), true)
	return what


## Tick a holed ship until it dies (or `n` ticks pass), calling `each` before every tick: the ticks passed.
func _ticks_to_death(s: Ship, n: int, each: Callable = Callable()) -> int:
	for i in n:
		if not s.alive or s.air_crew.alive <= 0:
			return i
		if each.is_valid():
			each.call(i)
		_seal_tick(s)
	return n


## Tick a holed ship until no hole is open (up to `n` ticks): the ticks, or -1.
func _ticks_to_seal(s: Ship, n: int = 3700) -> int:
	for i in n:
		if s.air_crew.open.is_empty():
			return i
		_seal_tick(s)
	return -1


## h2: two holes at once: the crew shuts one in a minute and loses the ship to the other.
func _h2() -> String:
	var what := ""
	for row: Array in [["destroyer", 6900], ["battlecruiser", 7200]]:
		var s: Ship = _holed(row[0])["ship"]
		_hole(s, 1)
		var first := [-1]
		var died := _ticks_to_death(s, 12000, func(i: int) -> void:
			if first[0] < 0 and s.air_crew.open.size() == 1:
				first[0] = i)
		print("damage5b_check: h2 %s: one sealed at %d, dead at %d" % [row[0], first[0], died])
		what += _eq("%s: one sealed by 3,601 (%d)" % [row[0], first[0]], first[0] > 0 and first[0] <= 3601, true)
		what += _eq("%s: dead at %d, want %d" % [row[0], died, row[1]], absi(died - int(row[1])) <= 2, true)
		_reset()
	return what


## h3: a second hole in another section, right after the seal: the air never comes back, and the ship is lost.
func _h3() -> String:
	var what := ""
	for row: Array in [["destroyer", 4800], ["battlecruiser", 5400]]:
		var s: Ship = _holed(row[0])["ship"]
		var shut := _ticks_to_seal(s)
		if shut < 0:
			what += " %s: never sealed;" % row[0]
		else:
			_hole(s, 1)
			var died := _ticks_to_death(s, 12000)
			print("damage5b_check: h3 %s: sealed at %d, another section, dead %d later" % [row[0], shut, died])
			what += _eq("%s: dead %d later, want %d" % [row[0], died, row[1]], absi(died - int(row[1])) <= 20, true)
		_reset()
	return what


## h4: as h3 with a drone's work each tick from the second hole on: the hole is shut and the ship lives.
func _h4() -> String:
	var what := ""
	for hull: String in ["destroyer", "battlecruiser"]:
		var s: Ship = _holed(hull)["ship"]
		if _ticks_to_seal(s) < 0:
			what += " %s: never sealed;" % hull
		else:
			_hole(s, 1)
			_ticks_to_death(s, 1200, func(_i: int) -> void:
				if s.air_crew.open.size() > 0:
					s.repair.mend(s, 100))
			what += _eq(hull + ": sealed", s.air_crew.open.size(), 0) + _eq(hull + ": alive", s.alive and s.air_crew.alive > 0, true)
		_reset()
	return what


## h5: with the model on for team 0 only, team 1's bought ship has no repair and seals nothing.
func _h5() -> String:
	return _one_team(0)


## h8: the same with the model on for team 1 only.
func _h8() -> String:
	return _one_team(1)


## With the model on for team `on` only: its holed capital ship shuts the hole; the other team's has no repair, and a
## hole staged in it is still open after as many thinks.
func _one_team(on: int) -> String:
	Game.team_variants[on]["damage_model"] = "on"
	Game.team_variants[1 - on]["damage_model"] = "off"
	var ours := _ships(_squad("destroyer", 1, on))[0]
	var theirs := _ships(_squad("destroyer", 1, 1 - on))[0]
	var what := _eq("team %d's has repair" % on, ours.repair != null, true) + _eq("team %d's has none" % (1 - on), theirs.repair == null, true)
	if what != "":
		return what
	_put(ours, _at(on, 15000.0))
	_put(theirs, _at(1 - on, 15000.0))
	# (Staged: with the model off a ship has no crew to hole; it is given one here.)
	theirs.air_crew = ShipCrew.make("destroyer")
	_hole(ours)
	_hole(theirs)
	for i in 3700:
		_seal_tick(ours, theirs)
	return _eq("team %d's hole open" % on, ours.air_crew.open.size(), 0) + _eq("team %d's hole open" % (1 - on), theirs.air_crew.open.size(), 1)


## h9: a squadron under a Retreat order shuts its hole all the same.
func _h9() -> String:
	var sc := _holed("destroyer")
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	_order(rec, OrderKinds.RETREAT, 0, {}, "none")
	var shut := _ticks_to_seal(s)
	var what := _eq("under a Retreat: sealed at %d, in 3,585 to 3,601" % shut, shut >= 3585 and shut <= 3601, true)
	return what + _eq("the order stands", _kind(rec), OrderKinds.RETREAT) + _eq("alive", s.alive, true)


## h6: the same section opened again 300 ticks after the seal: the ship is lost.
func _h6() -> String:
	var what := ""
	for row: Array in [["destroyer", 5100], ["battlecruiser", 5700]]:
		var s: Ship = _holed(row[0])["ship"]
		var shut := _ticks_to_seal(s)
		if shut < 0:
			what += " %s: never sealed;" % row[0]
		else:
			for i in 300:
				_seal_tick(s)
			_hole(s, 0)
			var died := _ticks_to_death(s, 12000)
			print("damage5b_check: h6 %s: sealed at %d, the same section 300 ticks on, dead %d later" % [row[0], shut, died])
			what += _eq("%s: dead %d later, want %d" % [row[0], died, row[1]], absi(died - int(row[1])) <= 20, true)
		_reset()
	return what


## h7 (staged): under another controller than its squadron's brain the crew does no seal work; given back, it shuts the
## hole.
func _h7() -> String:
	var s: Ship = _holed("destroyer")["ship"]
	var brain: Variant = s.controller
	s.controller = PilotAI.new(world, s.profile)
	for i in 45:
		_seal_tick(s)
	var what := _eq("another controller: seal work", s.repair.seal_work, 0)
	s.controller = brain
	var shut := _ticks_to_seal(s)
	return what + _eq("given back: sealed (%d)" % shut, shut >= 0, true)


# --- controls, twice, the meter ----------------------------------------------------

## o1 (a control): with the model off, or on with hurt_rule=0, nobody is sent anywhere and the wingman fights on.
func _o1() -> String:
	var what := ""
	for word: String in ["model off", "rule 0"]:
		Game.variants["damage_model"] = "off" if word == "model off" else "on"
		if word == "rule 0":
			AiSet.take("hurt_rule=0")
		var f: AdmiralFleet = _fleet()["fleet"]
		var flak := _flak(15000.0, false)
		var k := _ships(flak)[0]
		_engines_out(k)
		for i: int in _guns(k):
			_out(k, i)
		var fighters := _fighters(12000.0, 3 if word == "rule 0" else 0)
		var sc := _wing(9000.0)
		var s: Ship = sc["ship"]
		if word == "rule 0":
			_engines_out(s)
			for i: int in _guns(s):
				_out(s, i)
		var e := _pilot("fighter", _at(0, 9300.0), 1, 8)
		_wthink(sc)
		var b: WingmanAI = sc["brain"]
		what += _eq(word + ": wing mode", b.mode, "follow") + _eq(word + ": wing target", b.target == e, true)
		_think(f, T0)
		what += _eq(word + ": flak", _kind(flak) == OrderKinds.RETREAT, false) + _eq(word + ": fighters", _kind(fighters) == OrderKinds.RETREAT, false)
		what += _eq(word + ": broken_orders", _cnt(f, "broken_orders"), 0)
		_reset()
	return what


## One run of r1: 3,700 ticks of a holed Destroyer that shuts its hole and a broken Fighter squadron, as a list.
func _twice_run() -> Array:
	AiSet.take("crew_seal_s=60")
	var f: AdmiralFleet = _fleet()["fleet"]
	var sc := _holed("destroyer")
	var s: Ship = sc["ship"]
	var rec: Squad = sc["rec"]
	var fighters := _fighters(12000.0, 2)
	world.tick_count = 600000 + rec.id % 15
	var log: Array = []
	var sealed := -1
	for i in 3700:
		_seal_tick(s)
		if i % 300 == 0:
			f.think(world.teams[0])
			log.append([i, _cnt(f, "broken_orders"), _cnt(f, "broken_applied"), _kind(rec), _kind(fighters), s.repair.seal_work, s.air_crew.alive])
		if sealed < 0 and s.air_crew.open.is_empty():
			sealed = i
	log.append(["sealed at", sealed, _cnt(f, "broken_orders")])
	_reset()
	return log


## r1: the same ticks twice give the same orders, counts, seal work, crew and seal tick.
func _r1() -> String:
	var a := _twice_run()
	var b := _twice_run()
	var last: Array = a[-1]
	return _eq("the two runs equal", a == b, true) + _eq("sealed", int(last[1]) >= 0, true) + _eq("sent", int(last[2]) >= 1, true)


## r2: the fun meter names a bought ship and a wingman, and takes the fleet's broken counts by team.
func _r2() -> String:
	var meter: Object = (load(METER_PATH) as Script).new()
	meter.set("on", true)
	var f: AdmiralFleet = _fleet()["fleet"]
	var rec := _fighters(15000.0, 2)
	var sc := _wing(9000.0)
	var what := _eq("bought", str(meter.call("_who", _ships(rec)[0])).get_slice(" ", 0), "bought")
	what += _eq("wingman", str(meter.call("_who", sc["ship"])).get_slice(" ", 0), "wingman")
	_think(f, T0)
	var ai: AdmiralAI = _ais[0]
	var was := ai.fleet
	ai.fleet = f
	world.admiral_ai[0] = ai
	world.tick_count += 1
	meter.call("sample", world)
	world.admiral_ai[0] = null
	ai.fleet = was
	var rows: Dictionary = (meter.call("report") as Dictionary).get("fleet", {})
	var row: Dictionary = rows.get("t0", {})
	what += _eq("rows %s" % str(rows), [int(row.get("broken_orders", 0)), int(row.get("broken_ok", 0))], [1, 1])
	return what + _eq("the other team", rows.has("t1"), false)


## Print what 1,000 calls of each new question cost, in microseconds a call (a number, no pass line).
func _costs() -> void:
	var sc := _wing(9000.0)
	var s: Ship = sc["ship"]
	var t0 := Time.get_ticks_usec()
	for i in 1000:
		var _a := HurtRule.on(s) and HurtRule.engines_out(s)
	var t1 := Time.get_ticks_usec()
	for i in 1000:
		var _b := HurtRule.on(s) and HurtRule.guns_out(s)
	var t2 := Time.get_ticks_usec()
	print("damage5b_check: us a call, wing engine %.2f, wing guns %.2f" % [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0])
	_reset()
	var f: AdmiralFleet = _fleet()["fleet"]
	for i in 20:
		_fighters(9000.0 + 200.0 * i, 0, 1)
	var free := f.free_squads()
	if f.has_method("_send_broken"):
		t0 = Time.get_ticks_usec()
		for i in 1000:
			f.call("_send_broken", free, T0)
		print("damage5b_check: us a call, _send_broken with %d squadrons %.2f" % [free.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	_reset()
	f = _fleet()["fleet"]
	for i in 20:
		_fighters(9000.0 + 200.0 * i, 0)
	free = f.free_squads()
	if f.has_method("_send_broken"):
		t0 = Time.get_ticks_usec()
		for i in 1000:
			f.call("_send_broken", free, T0)
		print("damage5b_check: us a call, _send_broken with %d squadrons of 3 whole Fighters %.2f" % [free.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	_reset()
	for seconds: int in [0, 60]:
		AiSet.take("crew_seal_s=%d" % seconds)
		var holed := _holed("destroyer")
		var rec: Squad = holed["rec"]
		world.tick_count = 15 * (world.tick_count / 15 + 1) + rec.id % 15
		t0 = Time.get_ticks_usec()
		for i in 1000:
			SquadronThink.think(world, rec)
		print("damage5b_check: us a call, a squadron think of a holed capital, crew_seal_s %d: %.2f" % [seconds, (Time.get_ticks_usec() - t0) / 1000.0])
		_reset()

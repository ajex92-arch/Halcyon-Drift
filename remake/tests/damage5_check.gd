extends Node
## WHAT THIS IS: the check of how computer pilots and captains mind a broken ship (damage_model "on"): when they turn
## home with a breach, a thin crew or dead parts, where they go, what a repair kit is spent on and when they stay.
## HOW IT WORKS: the match is frozen (the world's own physics is off). Each case launches its ships, breaks them by
## hand, asks ai/hurt_rule.gd or one think of a PilotAI, or flies them tick by tick, and returns "" or what was wrong.
## New members are reached by get(), call() and load(), so the check also runs, red, on the game without the rule.
## WHO USES IT: main.gd with --test=damage5_check (the check list's damage5 row; --map=trace).

## One tick in seconds.
const DT := 1.0 / 60.0
## The rule's script.
const RULE_PATH := "res://scripts/ai/hurt_rule.gd"
## The cases that must run.
const EXPECTED_CHECKS := 51
## The repair numbers' script.
const REPAIR_PATH := "res://scripts/data/repair_data.gd"
## The fun meter's part that reads broken ships.
const METER_PATH := "res://tests/lib/fun_probe_hurt.gd"

## The running match (set by setup()).
var world: World
## Cases counted so far.
var checks := 0
## Cases failed so far.
var failures := 0
## The ships launched by the case that runs, put away after it.
var _made: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what".
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("damage5_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage5_check: FAIL %s: %s" % [case_name, what])
	for s: Variant in _made:
		_retire(s)
	_made.clear()


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was: Variant = Game.variants.get("damage_model", null)
	_case("c1_until", _c1())
	_case("c2_far_leak", _c2())
	_case("c2_no_air_jungler", _c2_jungle())
	_case("c3_bay", _c3(false))
	_case("c3_bay_busy", _c3(true))
	_case("c4_sealing", _c4())
	_case("c5_crew", _c5())
	_case("c6_captain", _c6())
	_case("c7_engine", _c7())
	_case("c8_guns", _c8())
	_case("c9_half_guns", _c9())
	_case("c10_worn", _c10())
	_case("c11_kit_helps", _c11())
	_case("c11_kits_live", _c11_live())
	_case("c11_kit_kept", _c11_kept())
	_case("c12_tail", _c12())
	_case("c13_where", _c13())
	_case("c14_soft_goes_on", _c14())
	_case("c14_dock", _c14_dock())
	_case("c15_off", _c15_off())
	_case("c15_rule_0", _c15_rule_0())
	_case("c15_one_team", _c15_one_team())
	_case("c15_parts_off", _c15_parts_off())
	_case("c15_bought", _c15_bought())
	_case("c16_twice", _c16())
	_case("c17_counts", _c17())
	_case("c18_emergency", _c18())
	_case("c19_cockpit_first", _c19())
	_case("c20_bay_thin_crew", _c20())
	_case("c21_reserve", _c21())
	_case("c22_bay_kept", _c22())
	_case("c23_bay_small", _c23())
	_case("c24_bay_given_up", _c24())
	_case("c25_mate_at_a_think", _c25())
	_case("c26_bought_cast", _c26())
	_case("c27_meter_leaks", _c27())
	_case("c28_bay_no_delay", _c28())
	_case("c29_bay_wait_sum", _c29())
	_case("c30_emergency_sides", _c30())
	_case("c31_emergency_gun", _c31())
	_case("c32_emergency_nothing", _c32())
	_case("c33_emergency_amount", _c33())
	_case("c34_emergency_cost", _c34())
	_case("c35_bay_one_engine", _c35())
	_case("m1_kit_cockpit_first", _m1())
	_case("m2_cockpit_to_half", _m2())
	_case("m3_cast_cockpit", _m3())
	_case("m4_kit_helps_cockpit", _m4())
	_case("m5_bay_for_cockpit", _m5())
	_case("m6_corvette_order", _m6())
	_case("m7_no_turn_back", _m7())
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("damage5_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("damage5_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage5_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## The rule's script, or null on a game without it.
func _rule() -> Script:
	return load(RULE_PATH) if ResourceLoader.exists(RULE_PATH) else null


## The point `d` from team `team`'s mothership toward the other one.
func _at(team: int, d: float) -> Vector2:
	var home := world.mothership(team).global_position
	return home + (world.mothership(1 - team).global_position - home).normalized() * d


## Launch a computer pilot's ship of hull `hid` for `team`, the model set to `mode` at its making, `d` from home, facing
## home.
func _launch(hid: String, d: float = 8000.0, mode: String = "on", team: int = 0) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	_put(s, _at(team, d))
	s.rotation = (world.mothership(team).global_position - s.global_position).angle()
	s.velocity = Vector2.ZERO
	_made.append(s)
	return s


## Stand ship `s` at `at`.
func _put(s: Ship, at: Vector2) -> void:
	s.global_position = at
	world.registry.rebuild_hashes()


## Put ship `s` away without a death's consequences, so nothing looks at it again.
func _retire(s: Variant) -> void:
	if s != null and is_instance_valid(s) and (s as Unit).alive:
		(s as Unit).global_position = Vector2(-5000.0, -5000.0)
		world.combat.kill_silently(s)


## A fresh computer brain for `s`, on the lane.
func _brain(s: Ship) -> PilotAI:
	var b := PilotAI.new(world, s.profile)
	b.launched_at = world.time
	b.state = "lane"
	return b


## One think of brain `b` for ship `s`.
func _think(b: PilotAI, s: Ship) -> void:
	s.controls.use_kit = false
	b.call("_think", s)


## The brain's reason to be on its way home, "" for none (and on a game without one).
func _home_why(b: PilotAI) -> String:
	var v: Variant = b.get("home_why")
	return "" if v == null else str(v)


## The brain's "no way home alive" mark.
func _doomed(b: PilotAI) -> bool:
	return b.get("doomed") == true


## The rule's why() for `s` with the given ways in ticks.
func _why(s: Ship, way: int, bay: int = -1, jungle: bool = false) -> String:
	var r := _rule()
	return "no rule" if r == null else str(r.call("why", s, way, bay, jungle))


## `n` ticks of ship `s`'s own timers, both clocks going on.
func _ticks(s: Ship, n: int) -> void:
	for i in n:
		world.time += DT
		world.tick_count += 1
		if s.alive:
			s._timers(DT)


## Fly ship `s` for up to `n` ticks with brain `b` at the sticks, its drones and `drones` working, until `done` answers
## true: true when it did.
func _fly(s: Ship, b: PilotAI, n: int, done: Callable = Callable(), drones: Array = []) -> bool:
	s.controller = b
	for i in n:
		world.time += DT
		world.tick_count += 1
		if i % 10 == 0:
			world.registry.rebuild_hashes()
		if not s.alive:
			return false
		s.sim_update(DT)
		for d: Variant in drones + s.kit_drones.duplicate():
			if is_instance_valid(d) and d.alive:
				d.sim_update(DT)
		if done.is_valid() and bool(done.call()):
			return true
	return false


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
func _hurt(s: Ship, i: int, pct: int) -> void:
	s.parts.hp[i] = int(s.parts.rows[i]["hp_max"]) * pct / 100
	s.parts.offline[i] = 0


## The part numbers of the guns of `s` that are aimed (every gun that does not aim itself).
func _guns(s: Ship) -> Array:
	var out: Array = []
	for i in s.mounts.size():
		if s.mounts[i].mount_type != WeaponMount.AUTO and i < s.parts.mount_part.size() and s.parts.mount_part[i] >= 0:
			out.append(s.parts.mount_part[i])
	return out


## Knock out both pods, or the one engine, of `s`.
func _engines_out(s: Ship) -> void:
	for i in s.parts.count():
		if int(s.parts.rows[i]["cls"]) == ShipParts.CLASS_POD:
			_out(s, i)


## Give the pilot of `s` `n` repair kits.
func _kits(s: Ship, n: int) -> void:
	s.profile.inventory[0] = {"id": Items.KIT["id"], "count": n}


## An enemy ship (or any ship of `team`) at `at` that team `seen_by` sees.
func _enemy(hid: String, at: Vector2, team: int = 1, seen_by: int = 0) -> Ship:
	var e := _launch(hid, 8000.0, "on", team)
	_put(e, at)
	e.visible_mask |= 1 << seen_by
	return e


## A minion of `team` at `at`, seen by the other team.
func _minion(team: int, at: Vector2) -> Minion:
	var m := world.spawn_minion(team, "fighter", "mid", at)
	m.global_position = at
	m.visible_mask |= 1 << (1 - team)
	world.registry.rebuild_hashes()
	_made.append(m)
	return m


## An anchored repair bay of `team` at `at` with one drone out.
func _bay(team: int, at: Vector2) -> RepairBay:
	var bay := world.spawn_bay(team, at)
	bay.state = "anchored"
	bay.global_position = at
	bay.drones.append(world.spawn_repair_drone(bay, team, at, RepairDrone.MODE_BAY))
	world.registry.rebuild_hashes()
	_made.append(bay)
	for d: Variant in bay.drones:
		_made.append(d)
	return bay


## The reading "want x, got y" when `got` is not `want`, else "".
func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if got == want else " %s: %s, want %s;" % [label, str(got), str(want)]


## Open every hull to team 0's pilots, so that a sound ship far out has a trip home to make; the answer is what
## _shut_hulls() puts back.
func _open_hulls() -> Array:
	var ts: TeamState = world.teams[0]
	var saved := [ts.facilities.duplicate(), ts.done.duplicate()]
	for f: String in ["fighter", "corvette", "frigate", "capital"]:
		ts.facilities[f] = true
	for h: String in Ships.ORDER:
		var u := str(Ships.HULLS[h]["unlock"])
		if u.begins_with("fac:"):
			ts.facilities[u.substr(4)] = true
		elif u != "":
			ts.done[u] = true
	return saved


## Put team 0's hulls back as _open_hulls() found them.
func _shut_hulls(saved: Array) -> void:
	var ts: TeamState = world.teams[0]
	ts.facilities = saved[0]
	ts.done = saved[1]


## A brain for `s` long after its launch and past the opening, so that nothing but the ship's state holds a trip home.
func _old_brain(s: Ship) -> PilotAI:
	var b := _brain(s)
	b.launched_at = -999.0
	b.opening_done = true
	return b


# --- cases -------------------------------------------------------------------------

## c1: the ticks until the crew is gone equal the ship's own timers, with one hole, two holes and no air; the way home.
func _c1() -> String:
	var r := _rule()
	if r == null:
		return "no rule"
	var what := ""
	for row: Array in [["support", 1, true, 7500], ["destroyer", 1, true, 8700], ["battlecruiser", 1, true, 9300],
			["destroyer", 2, true, -1], ["destroyer", 1, false, -1]]:
		var s := _launch(row[0])
		what += _eq("%s no hole" % row[0], int(r.call("until", s, 0)), -1)
		for h in int(row[1]):
			_hole(s, h)
		if not bool(row[2]):
			s.air_crew.air = 0
		var got := int(r.call("until", s, 0))
		var n := 0
		while s.alive and s.air_crew.alive > 0 and n < 20000:
			_ticks(s, 1)
			n += 1
		if absi(got - n) > 2:
			what += " %s %d holes air %s: until %d, the timers %d;" % [row[0], row[1], str(row[2]), got, n]
		if int(row[3]) > 0 and absi(got - int(row[3])) > 2:
			what += " %s: until %d, want %d;" % [row[0], got, row[3]]
	var d := _launch("destroyer")
	what += _eq("way of 17,500", int(r.call("way", d, 17500.0)), 6000)
	return what


## c2: one hole and no bay: near enough it stays until the margin is gone, farther it turns at once, too far it fights on.
func _c2() -> String:
	var what := ""
	var s := _launch("destroyer", 12000.0)
	_hole(s)
	var b := _brain(s)
	_think(b, s)
	what += _eq("at 12,000 at once", _home_why(b), "")
	_ticks(s, 600)
	_think(b, s)
	what += _eq("at 12,000 after 10 s", _home_why(b), "leak") + _eq("state", b.state, "retreat")
	var mid := _launch("destroyer", 20000.0)
	_hole(mid)
	var bm := _brain(mid)
	_think(bm, mid)
	what += _eq("at 20,000", _home_why(bm), "leak")
	var far := _launch("destroyer", 29000.0)
	_hole(far)
	_crew(far, 30)
	far.profile.credits = 100000.0
	var saved := _open_hulls()
	var bf := _old_brain(far)
	_think(bf, far)
	what += _eq("at 29,000 state", bf.state, "lane") + _eq("why", _home_why(bf), "") + _eq("doomed", _doomed(bf), true)
	# The same ship unbroken shops.
	var twin := _launch("destroyer", 29000.0)
	twin.profile.credits = 100000.0
	var bt := _old_brain(twin)
	_think(bt, twin)
	what += _eq("an unbroken one at 29,000", bt.state, "home")
	_shut_hulls(saved)
	return what


## c2: a Support without air at half crew, too far from home, stays on its jungle job.
func _c2_jungle() -> String:
	var s := _launch("support", 29000.0)
	_hole(s)
	s.air_crew.air = 0
	_crew(s, 50)
	s.profile.role = "jungle"
	var b := _brain(s)
	b.state = "jungle"
	_think(b, s)
	var what := _eq("doomed", _doomed(b), true)
	if b.state == "retreat" or b.state == "home":
		what += " state %s;" % b.state
	return what


## c3: a bay 3,000 nearer home takes a holed Destroyer too far from home; it is sealed and goes on to the mothership.
## With the bay's one drone busy elsewhere the ship has no way home.
func _c3(busy: bool) -> String:
	var s := _launch("destroyer", 29000.0)
	_hole(s)
	s.air_crew.air = 0
	_crew(s, 70)
	var bay := _bay(0, _at(0, 26000.0))
	if busy:
		var other := _launch("fighter", 26000.0)
		(bay.drones[0] as RepairDrone).lock_target(other)
	var b := _brain(s)
	_think(b, s)
	if busy:
		return _eq("doomed", _doomed(b), true) + _eq("state", b.state, "lane") + _eq("why", _home_why(b), "")
	var what := _eq("why", _home_why(b), "leak") + _eq("state", b.state, "retreat") + _eq("goal is the bay", b.goal.is_equal_approx(bay.global_position), true)
	if what != "":
		return what
	var sealed := _fly(s, b, 5400, func() -> bool: return s.air_crew.open.is_empty(), bay.drones)
	if not sealed:
		return " not sealed: alive %s, %d from the bay, crew %d%%;" % [str(s.alive), roundi(s.global_position.distance_to(bay.global_position)), roundi(s.air_crew.share() * 100.0)]
	_think(b, s)
	var ms := world.mothership(0)
	return _eq("state", b.state, "retreat") + _eq("on to the mothership", b.goal.distance_to(ms.global_position) < b.goal.distance_to(bay.global_position), true)


## c4: while a drone seals and air is left there is no trip; 31 ticks after its last work there is.
func _c4() -> String:
	var s := _launch("destroyer")
	_hole(s)
	# (6,000 ticks: with the reserve still inside the 8,700 the crew has.)
	var what := _eq("before", _why(s, 6000), "leak")
	s.repair.mend(s, 100)
	what += _eq("sealing", _why(s, 6000), "")
	for i in 31:
		s.repair.tick()
	return what + _eq("31 ticks later", _why(s, 6000), "leak")


## c5: under half its crew is a reason, just over it is none.
func _c5() -> String:
	var s := _launch("destroyer")
	_crew(s, 49)
	var what := _eq("49%", _why(s, 1000), "crew")
	_crew(s, 51)
	return what + _eq("51%", _why(s, 1000), "")


## c6: a pod out and a leak: the retreat starts though the captain would hold. A pod out alone starts none, and still
## holds the shopping trip.
func _c6() -> String:
	var s := _launch("destroyer", 15000.0)
	_out(s, s.parts.index_of("pod_l"))
	_hole(s)
	var b := _brain(s)
	var what := _eq("captain_holds", s.parts.captain_holds(), true)
	_think(b, s)
	what += _eq("state", b.state, "retreat") + _eq("why", _home_why(b), "leak")
	var t := _launch("destroyer", 15000.0)
	_out(t, t.parts.index_of("pod_l"))
	t.profile.credits = 100000.0
	var saved := _open_hulls()
	var bt := _old_brain(t)
	_think(bt, t)
	what += _eq("one pod alone", bt.state, "lane")
	# The same ship unbroken shops.
	var u := _launch("destroyer", 15000.0)
	u.profile.credits = 100000.0
	var bu := _old_brain(u)
	_think(bu, u)
	what += _eq("an unbroken one", bu.state, "home")
	_shut_hulls(saved)
	return what


## c7: a Fighter's engine out, or both of a Destroyer's pods, is a reason; one pod is none.
func _c7() -> String:
	var f := _launch("fighter")
	_engines_out(f)
	var what := _eq("fighter", _why(f, 1000), "engine")
	var d := _launch("destroyer")
	_out(d, d.parts.index_of("pod_l"))
	what += _eq("one pod", _why(d, 1000), "")
	_engines_out(d)
	return what + _eq("both pods", _why(d, 1000), "engine")


## c8: every aimed gun out: far from home it falls back and waits, near home or in the jungle it goes home.
func _c8() -> String:
	var s := _launch("destroyer", 20000.0)
	var guns := _guns(s)
	for i: int in guns:
		_out(s, i)
	var e := _enemy("destroyer", _at(0, 21000.0))
	var b := _brain(s)
	_think(b, s)
	var what := _eq("aimed guns", guns.size(), 6) + _eq("state", b.state, "lane") + _eq("fallback_t", b.fallback_t, 4.0)
	var before := s.global_position.distance_to(e.global_position)
	_fly(s, b, 300)
	if s.global_position.distance_to(e.global_position) < before + 100.0:
		what += " from the enemy %d, then %d;" % [roundi(before), roundi(s.global_position.distance_to(e.global_position))]
	var near := _launch("destroyer", 3000.0)
	for i: int in _guns(near):
		_out(near, i)
	var bn := _brain(near)
	_think(bn, near)
	what += _eq("at 3,000", _home_why(bn), "guns") + _eq("near state", bn.state, "retreat")
	what += _eq("a jungler", _why(s, 20000, -1, true), "guns")
	var flak := _launch("flak", 20000.0)
	for i: int in _guns(flak):
		_out(flak, i)
	var bk := _brain(flak)
	_think(bk, flak)
	return what + _eq("flak state", bk.state, "lane") + _eq("flak fallback_t", bk.fallback_t, 4.0)


## c9: under half its guns a Destroyer starts nothing (no push, no farm) but still shoots and still joins the assault.
func _c9() -> String:
	var s := _launch("destroyer", 8000.0)
	var guns := _guns(s)
	var b := _brain(s)
	var ems := world.mothership(1)
	ems.visible_mask |= 1
	var station := ems.global_position + (world.mothership(0).global_position - ems.global_position).normalized() * (ems.half_len + 1000.0)
	var front := _minion(0, s.global_position + Vector2(0.0, 600.0))
	_minion(1, s.global_position + Vector2(0.0, 900.0))
	var what := ""
	for out: int in [3, 4]:
		for i: int in guns.slice(0, out):
			_out(s, i)
		var push := b.targeting.push_target(s, station)
		var farm := b.targeting.farm_target(s, front)
		what += _eq("%d out, push" % out, push == null, out == 4) + _eq("%d out, farm" % out, farm == null, out == 4)
	_enemy("destroyer", _at(0, 9000.0))
	what += _eq("still picks a target", b.targeting.pick_target(s, 2000.0) != null, true)
	_put(s, station)
	var ts := world.teams[0]
	var phase := ts.siege_phase
	ts.siege_phase = "assault"
	b.goals.think_lane(s)
	ts.siege_phase = phase
	ems.visible_mask &= ~1
	return what + _eq("the assault", b.target == ems, true)


## c10: worn parts send a quiet ship home only on a short trip, and never while a kit works or is being spent.
func _c10() -> String:
	var what := ""
	for row: Array in [[5000.0, 10.5, "worn"], [29000.0, 10.5, ""], [5000.0, 3.0, ""]]:
		var s := _launch("fighter", row[0])
		for i: int in _guns(s):
			_hurt(s, i, 30)
		s.last_hull_damage_time = world.time - float(row[1])
		var b := _brain(s)
		_think(b, s)
		what += _eq("at %d, hit %.1f s ago" % [roundi(row[0]), row[1]], _home_why(b), row[2])
	var k := _launch("fighter", 5000.0)
	for i: int in _guns(k):
		_hurt(k, i, 30)
	k.last_hull_damage_time = world.time - 20.0
	_kits(k, 2)
	var bk := _brain(k)
	_think(bk, k)
	what += _eq("the think that spends a kit: use", k.controls.use_kit, true) + _eq("why", _home_why(bk), "")
	ShipAbilities.use_repair_kit(k)
	for n in 20:
		_think(bk, k)
		if _home_why(bk) != "":
			return what + " with a kit at work, think %d: %s;" % [n, _home_why(bk)]
	return what


## c11: how many kits it takes before spending one helps.
func _c11() -> String:
	var r := _rule()
	if r == null:
		return "no rule"
	var c := _launch("logistics")
	_hole(c)
	var what := _eq("corvette 1", r.call("kit_helps", c, 1), false) + _eq("corvette 2", r.call("kit_helps", c, 2), true)
	c.air_crew.air = 0
	_crew(c, 49)
	what += _eq("corvette, 49% no air", r.call("kit_helps", c, 2), false)
	var d := _launch("destroyer")
	_hole(d)
	what += _eq("destroyer 2", r.call("kit_helps", d, 2), false)
	var f := _launch("fighter")
	var engine := f.parts.index_of("engine")
	_hurt(f, engine, 30)
	what += _eq("engine 30%, 1", r.call("kit_helps", f, 1), true)
	_hurt(f, engine, 15)
	return what + _eq("engine 15%, 1", r.call("kit_helps", f, 1), false) + _eq("engine 15%, 2", r.call("kit_helps", f, 2), true)


## c11, flown: a fresh leak in a corvette near full function takes both kits and is sealed.
func _c11_live() -> String:
	var c := _launch("logistics", 8000.0)
	_kits(c, 2)
	_hole(c)
	var b := _brain(c)
	_fly(c, b, 1800)
	return _eq("alive", c.alive, true) + _eq("holes", c.air_crew.open.size(), 0) + _eq("kits left", c.profile.kit_count(), 0)


## c11: a kit that cannot help stays in the hand, though the old rule's hull share asks for one.
func _c11_kept() -> String:
	var d := _launch("destroyer", 8000.0)
	_kits(d, 2)
	_hole(d)
	_crew(d, 45)
	d.last_hull_damage_time = world.time - 20.0
	var b := _brain(d)
	var what := ""
	for n in 3:
		_think(b, d)
		what += _eq("think %d spends" % n, d.controls.use_kit, false)
	return what


## c12: a small craft with a hurt engine or a dead booster, hit just now with an enemy minion close, gets out.
func _c12() -> String:
	var what := ""
	for row: Array in [["engine", 1.0, 800.0, 4.0], ["whole", 1.0, 800.0, 0.0], ["engine", 3.0, 800.0, 0.0],
			["engine", 1.0, 1500.0, 0.0], ["booster", 1.0, 800.0, 4.0]]:
		var f := _launch("fighter", 8000.0)
		if str(row[0]) == "engine":
			_hurt(f, f.parts.index_of("engine"), 30)
		elif str(row[0]) == "booster":
			_out(f, f.parts.index_of("booster"))
		f.last_damage_time = world.time - float(row[1])
		var m := _minion(1, _at(0, 8000.0 + float(row[2])))
		var b := _brain(f)
		b.consider_fallback(f)
		what += _eq("%s, hit %.0f s ago, minion at %d" % [row[0], row[1], roundi(row[2])], b.fallback_t, row[3])
		if float(row[3]) > 0.0 and str(row[0]) == "engine":
			f.rotation = (m.global_position - f.global_position).angle()
			var before := f.global_position.distance_to(m.global_position)
			_fly(f, b, 180)
			if f.global_position.distance_to(m.global_position) < before + 200.0:
				what += " from the minion %d, then %d;" % [roundi(before), roundi(f.global_position.distance_to(m.global_position))]
		_retire(m)
		_retire(f)
	return what


## c13: a Fighter with a hurt engine goes to a near bay, a Destroyer with a broken pod goes home.
func _c13() -> String:
	var what := ""
	var ms := world.mothership(0)
	for row: Array in [["fighter", true], ["destroyer", false]]:
		var s := _launch(row[0])
		_put(s, ms.global_position.lerp(world.mothership(1).global_position, 0.3))
		var bay := _bay(0, s.global_position + (ms.global_position - s.global_position).normalized() * 600.0)
		s.last_damage_time = world.time
		if bool(row[1]):
			_hurt(s, s.parts.index_of("engine"), 30)
		else:
			_out(s, s.parts.index_of("pod_l"))
		var b := _brain(s)
		b.state = "retreat"
		b.goals.think_home(s, ms)
		what += _eq("%s goes to the bay" % row[0], b.goal.is_equal_approx(bay.global_position), row[1])
		_retire(bay)
	return what


## c14: a soft retreat that gets a hole goes on when the shields are back, and ends when the ship is mended.
func _c14() -> String:
	var s := _launch("support")
	_put(s, _at(0, 4000.0 * s.f_max / 60.0))
	_hole(s)
	var b := _brain(s)
	b.state = "retreat"
	b.soft_retreat = true
	s.shields.fill()
	_think(b, s)
	var what := _eq("state", b.state, "retreat") + _eq("why", _home_why(b), "leak") + _eq("soft", b.soft_retreat, false)
	s.air_crew.seal(0)
	_crew(s, 100)
	_think(b, s)
	return what + _eq("mended: state", b.state, "lane") + _eq("why", _home_why(b), "")


## c14: a real dock gives a whole ship.
func _c14_dock() -> String:
	var s := _launch("support")
	var ms := world.mothership(0)
	_put(s, ms.global_position + Vector2.from_angle(ms.rotation) * (ms.half_len + 200.0))
	_hole(s)
	_crew(s, 40)
	var p := s.profile
	var b := _brain(s)
	b.state = "retreat"
	_fly(s, b, 1200, func() -> bool: return p.state == "docked")
	if p.state != "docked":
		return " never docked: state %s, %d from the hull;" % [p.state, roundi(ms.hull_dist(s.global_position))]
	var again := world.launch(p)
	if again == null:
		return " no new launch;"
	again.controller = null
	_made.append(again)
	return _eq("holes", again.air_crew.open.size(), 0) + _eq("crew", again.air_crew.alive, again.air_crew.full)


## c15 (a control): with the model off a Destroyer with every pod and aimed gun out plays as before.
func _c15_off() -> String:
	var s := _launch("destroyer", 20000.0, "off")
	_engines_out(s)
	for i: int in _guns(s):
		_out(s, i)
	var b := _brain(s)
	_think(b, s)
	return _eq("state", b.state, "lane") + _eq("why", _home_why(b), "") + _eq("fallback_t", b.fallback_t, 0.0) + _eq("target", b.target == null, true)


## c15 (a control): with hurt_rule=0 a holed Destroyer plays as before.
func _c15_rule_0() -> String:
	AiSet.take("hurt_rule=0")
	var s := _launch("destroyer", 20000.0)
	_hole(s)
	var b := _brain(s)
	_think(b, s)
	var what := _eq("state", b.state, "lane") + _eq("why", _home_why(b), "")
	AiSet.clear()
	return what


## c15: with the model on for one team only, only that team's ship turns home.
func _c15_one_team() -> String:
	var what := ""
	var kept: Array = [Game.team_variants[0].duplicate(), Game.team_variants[1].duplicate()]
	for on_team in 2:
		for t in 2:
			Game.team_variants[t]["damage_model"] = "on" if t == on_team else "off"
		for t in 2:
			var s := _launch("destroyer", 15000.0, "off", t)
			_engines_out(s)
			var b := _brain(s)
			_think(b, s)
			what += _eq("team %d with team %d on" % [t, on_team], b.state, "retreat" if t == on_team else "lane")
	for t in 2:
		Game.team_variants[t] = kept[t]
	return what


## c15: with the parts switch off a holed Destroyer still goes home and a Fighter plays as before.
func _c15_parts_off() -> String:
	var had := Game.options.has("parts")
	var was: Variant = Game.options.get("parts")
	Game.options["parts"] = "off"
	var s := _launch("destroyer", 15000.0)
	_hole(s)
	var b := _brain(s)
	_think(b, s)
	var what := _eq("destroyer parts", s.parts == null, true) + _eq("destroyer", b.state, "retreat")
	var f := _launch("fighter", 15000.0)
	var bf := _brain(f)
	_think(bf, f)
	what += _eq("fighter", bf.state, "lane")
	if had:
		Game.options["parts"] = was
	else:
		Game.options.erase("parts")
	return what


## c15 (a control): a bought ship's stand-in plays as before.
func _c15_bought() -> String:
	var s := _launch("destroyer", 15000.0)
	s.profile.is_crew = true
	_hole(s)
	var b := _brain(s)
	_think(b, s)
	return _eq("state", b.state, "lane") + _eq("why", _home_why(b), "")


## c16: the same ticks twice give the same decisions.
func _c16() -> String:
	var runs: Array = []
	var ticks0 := world.tick_count
	for n in 2:
		seed(7)
		world.tick_count = ticks0
		var s := _launch("destroyer", 12000.0)
		# The seat decides the brain's temperament and skill: the same one for both runs.
		s.profile.slot = 55
		var at := s.global_position
		_hole(s)
		var b := _brain(s)
		var seen: Array = []
		var t0 := world.time
		s.controller = b
		for i in 3000:
			world.time += DT
			world.tick_count += 1
			if i % 10 == 0:
				world.registry.rebuild_hashes()
			if not s.alive:
				break
			s.sim_update(DT)
			if i % 60 == 0:
				seen.append("%s %s %d" % [b.state, _home_why(b), roundi(at.distance_to(s.global_position) / 50.0)])
		world.time = t0
		runs.append(seen)
		_retire(s)
	# (Two runs that decide nothing would be equal too: a "leak" trip has to be among them.)
	return "" if runs[0] == runs[1] and str(runs[0]).contains(" leak ") and _rule() != null \
			else " the two runs differ, no leak trip, or no rule: %s / %s;" % [str(runs[0].slice(-3)), str(runs[1].slice(-3))]


## c18: under the crew that may repair its own ship, a computer's Logistics ship casts Emergency Repair only for a
## neighbour that needs it.
func _c18() -> String:
	var what := ""
	for row: Array in [[60, false, true], [30, false, false], [30, true, true]]:
		var s := _launch("logistics", 8000.0)
		_hurt(s, s.parts.index_of("pod_l"), 30)
		_crew(s, row[0])
		var e := _enemy("destroyer", _at(0, 8400.0))
		var mate: Ship = null
		if bool(row[1]):
			mate = _launch("destroyer", 8000.0)
			_put(mate, s.global_position + Vector2(0.0, 300.0))
			_out(mate, mate.parts.index_of("pod_l"))
		var b := _brain(s)
		_think(b, s)
		b.state = "lane"
		b.target = e
		b.combat.steer(s)
		what += _eq("crew %d%%, a hurt neighbour %s: cast" % [row[0], str(row[1])], s.controls.special, row[2])
		_retire(s)
		_retire(e)
		_retire(mate)
	return what


## c19: with RepairData.COCKPIT_FIRST off a drone mends a small craft's engine before its cockpit, as always; with it on
## a cockpit under half comes first.
func _c19() -> String:
	var f := _launch("fighter")
	var engine := f.parts.index_of("engine")
	var cockpit := f.parts.index_of("cockpit")
	_hurt(f, engine, 30)
	_hurt(f, cockpit, 30)
	if not f.repair.has_method("next_work"):
		return "no next_work"
	var numbers := load(REPAIR_PATH) as Script
	var found: Variant = numbers.get("COCKPIT_FIRST")
	numbers.set("COCKPIT_FIRST", false)
	var what := _eq("off: part", int((f.repair.call("next_work", f) as Array)[1]), engine)
	numbers.set("COCKPIT_FIRST", true)
	what += _eq("on: part", int((f.repair.call("next_work", f) as Array)[1]), cockpit)
	_hurt(f, cockpit, 60)
	what += _eq("on, a sound cockpit: part", int((f.repair.call("next_work", f) as Array)[1]), engine)
	numbers.set("COCKPIT_FIRST", found)
	return what


## c20: a holed ship takes the bay with a thin crew too (90% and 84%), is sealed there and goes on home.
func _c20() -> String:
	var what := ""
	var ms := world.mothership(0)
	for pct: int in [90, 84]:
		var s := _launch("destroyer", 14000.0)
		_hole(s)
		s.air_crew.air = 0
		_crew(s, pct)
		var bay := _bay(0, _at(0, 12000.0))
		var b := _brain(s)
		_think(b, s)
		var took := _eq("crew %d%%: the bay" % pct, b.goal.is_equal_approx(bay.global_position), true)
		what += took
		if took == "":
			if _fly(s, b, 3600, func() -> bool: return s.air_crew.open.is_empty(), bay.drones):
				_think(b, s)
				what += _eq("crew %d%%: the bay after the seal" % pct, b.goal.is_equal_approx(bay.global_position), false)
				# (At 85% function and more the retreat is over; while it goes on, it goes home.)
				if b.state == "retreat":
					what += _eq("crew %d%%: then home" % pct, b.goal.distance_to(ms.global_position) < b.goal.distance_to(bay.global_position), true)
			else:
				what += " crew %d%%: not sealed;" % pct
		_retire(s)
		_retire(bay)
	return what


## c21: the reserve counts everywhere: a holed Destroyer whose way and a quarter do not fit in its crew's time fights
## on (25,000), a nearer one leaves (20,000).
func _c21() -> String:
	var what := ""
	for row: Array in [[25000.0, true, "", "lane"], [20000.0, false, "leak", "retreat"]]:
		var s := _launch("destroyer", row[0])
		_hole(s)
		var b := _brain(s)
		_think(b, s)
		var at := "at %d " % roundi(row[0])
		what += _eq(at + "doomed", _doomed(b), row[1]) + _eq(at + "why", _home_why(b), row[2]) + _eq(at + "state", b.state, row[3])
		_retire(s)
	return what


## c22: the bay of a trip is chosen once: hit every 10 s while the ship flies to it, the goal does not change.
func _c22() -> String:
	var s := _launch("destroyer", 14000.0)
	_hole(s)
	var bay := _bay(0, _at(0, 8000.0))
	var b := _brain(s)
	b.state = "retreat"
	b.home_why = "leak"
	_think(b, s)
	var what := _eq("first goal is the bay", b.goal.is_equal_approx(bay.global_position), true)
	if what != "":
		return what
	# (Ticks flown, ticks with another goal.)
	var n := [0, 0]
	var watch := func() -> bool:
		n[0] += 1
		if n[0] % 600 == 1:
			bay.last_hull_damage_time = world.time
		if not b.goal.is_equal_approx(bay.global_position):
			n[1] += 1
		return false
	_fly(s, b, 1500, watch, bay.drones)
	return _eq("ticks with another goal", n[1], 0)


## c23: a ship with no breach takes a bay only when its drone is free, and keeps it then.
func _c23() -> String:
	var what := ""
	var ms := world.mothership(0)
	for busy: bool in [true, false]:
		var f := _launch("fighter", 14000.0)
		_out(f, f.parts.index_of("engine"))
		var bay := _bay(0, _at(0, 12000.0))
		var other := _launch("fighter", 12000.0)
		var drone := bay.drones[0] as RepairDrone
		if busy:
			drone.lock_target(other)
		var b := _brain(f)
		b.state = "retreat"
		b.goals.think_home(f, ms)
		what += _eq("drone busy %s: the bay" % str(busy), b.goal.is_equal_approx(bay.global_position), not busy)
		if not busy:
			drone.lock_target(other)
			b.goals.think_home(f, ms)
			what += _eq("busy later: still the bay", b.goal.is_equal_approx(bay.global_position), true)
		_retire(f)
		_retire(other)
		_retire(bay)
	return what


## c24: waiting inside a bay's range with its drone elsewhere, the ship gives that bay up after 10 s and does not take
## it again in this trip; a dead bay is given up at once.
func _c24() -> String:
	var ms := world.mothership(0)
	var s := _launch("destroyer", 12500.0)
	_hole(s)
	var bay := _bay(0, _at(0, 12000.0))
	var other := _launch("fighter", 12000.0)
	var drone := bay.drones[0] as RepairDrone
	var b := _brain(s)
	b.state = "retreat"
	var goes := func(to: RepairBay) -> bool:
		b.goals.think_home(s, ms)
		return b.goal.is_equal_approx(to.global_position)
	var what := _eq("at first", goes.call(bay), true)
	drone.lock_target(other)
	what += _eq("drone busy", goes.call(bay), true)
	_ticks(s, 300)
	what += _eq("after 5 s", goes.call(bay), true)
	_ticks(s, 360)
	what += _eq("after 11 s", goes.call(bay), false)
	drone.target = null
	what += _eq("drone free again", goes.call(bay), false)
	var t := _launch("destroyer", 16000.0)
	_hole(t)
	var second := _bay(0, _at(0, 15000.0))
	var bt := _brain(t)
	bt.state = "retreat"
	bt.goals.think_home(t, ms)
	what += _eq("the second bay", bt.goal.is_equal_approx(second.global_position), true)
	second.alive = false
	bt.goals.think_home(t, ms)
	what += _eq("after it died", bt.goal.is_equal_approx(second.global_position), false)
	second.alive = true
	return what


## c25: the search for a neighbour to mend is made at a think, not at every tick.
func _c25() -> String:
	var s := _launch("logistics", 8000.0)
	_hurt(s, s.parts.index_of("pod_l"), 30)
	_crew(s, 30)
	var e := _enemy("destroyer", _at(0, 8400.0))
	var b := _brain(s)
	var cast := func(think: bool) -> bool:
		if think:
			_think(b, s)
		b.state = "lane"
		b.target = e
		b.combat.steer(s)
		return s.controls.special
	var what := _eq("nobody near", cast.call(true), false)
	var mate := _launch("destroyer", 8000.0)
	_put(mate, s.global_position + Vector2(0.0, 300.0))
	_out(mate, mate.parts.index_of("pod_l"))
	what += _eq("before the next think", cast.call(false), false)
	return what + _eq("after it", cast.call(true), true)


## c26: a bought squadron's Logistics ship casts as on the game without the rule: with something to mend on itself.
func _c26() -> String:
	var s := _launch("logistics", 8000.0)
	_hurt(s, s.parts.index_of("pod_l"), 30)
	_crew(s, 30)
	s.profile.is_crew = true
	var e := _enemy("destroyer", _at(0, 8400.0))
	var b := _brain(s)
	b.target = e
	b.combat.steer(s)
	return _eq("cast", s.controls.special, true)


## c27: the fun meter's leak trips: the share of the crew's time the way takes, trips lived and trips the drain ended.
func _c27() -> String:
	var meter: Object = (load(METER_PATH) as Script).new()
	meter.set("on", true)
	var ms := world.mothership(0)
	var ships: Array[Ship] = []
	var brains: Array[PilotAI] = []
	var shares := 0.0
	for d: float in [12000.0, 16000.0]:
		var s := _launch("destroyer", d)
		_hole(s)
		var b := _brain(s)
		s.controller = b
		b.state = "retreat"
		b.home_why = "leak"
		shares += float(HurtRule.way_home(s, ms)) / float(HurtRule.until(s, 0))
		ships.append(s)
		brains.append(b)
	world.tick_count += 1
	meter.call("sample", world)
	var info := DamageInfo.new()
	info.slow = true
	meter.call("note_death", world, ships[1], info)
	ships[1].controller = null
	_retire(ships[1])
	brains[0].state = "lane"
	world.tick_count += 1
	meter.call("sample", world)
	ships[0].controller = null
	var report: Dictionary = meter.call("report")
	var rows: Dictionary = report.get("leak", {})
	var row: Dictionary = rows.get(str(meter.call("_who", ships[0])) + " leak", {})
	var what := _eq("trips, lived, drain (rows %s)" % str(rows), [row.get("trips"), row.get("lived"), row.get("drain")], [2, 1, 1])
	return what + _eq("mean share", absf(float(row.get("mean_share", 0.0)) - shares / 2.0) < 0.01, true)


## c28: a bay near by does not delay the leaving: flown, a Destroyer 14,000 out turns home when it would without the
## bay, and flies to it; its drone takes another patient on the way, and the ship still gets home alive.
func _c28() -> String:
	var twin := _launch("destroyer", 14000.0)
	_hole(twin)
	var bt := _brain(twin)
	var t0 := world.tick_count
	_fly(twin, bt, 6000, func() -> bool: return _home_why(bt) != "")
	var plain := world.tick_count - t0
	twin.controller = null
	_retire(twin)
	var s := _launch("destroyer", 14000.0)
	_hole(s)
	var bay := _bay(0, _at(0, 12000.0))
	var b := _brain(s)
	var t1 := world.tick_count
	_fly(s, b, 6000, func() -> bool: return _home_why(b) != "")
	var near := world.tick_count - t1
	var what := _eq("turns with the one without a bay (%d, %d ticks)" % [near, plain], absi(near - plain) <= 60, true)
	what += _eq("to the bay", b.goal.is_equal_approx(bay.global_position), true)
	if what != "":
		return what
	var other := _launch("fighter", 12000.0)
	(bay.drones[0] as RepairDrone).lock_target(other)
	var p := s.profile
	_fly(s, b, 8000, func() -> bool: return p.state == "docked")
	return _eq("home", p.state, "docked")


## c29: the waiting inside a bay's range adds up: with a look a second and the drone free at every second one, the bay
## is given up at the look where the waited seconds reach 10.
func _c29() -> String:
	var ms := world.mothership(0)
	var s := _launch("destroyer", 12500.0)
	_hole(s)
	var bay := _bay(0, _at(0, 12000.0))
	var other := _launch("fighter", 12000.0)
	var drone := bay.drones[0] as RepairDrone
	var b := _brain(s)
	b.state = "retreat"
	b.goals.think_home(s, ms)
	var first := b.goal.is_equal_approx(bay.global_position)
	var gave := -1
	for k in range(1, 31):
		drone.target = other if k % 2 == 1 else null
		b.goals.think_home(s, ms)
		if not b.goal.is_equal_approx(bay.global_position):
			gave = k
			break
		_ticks(s, 60)
	return _eq("at first", first, true) + _eq("given up at look", gave, 21)


## One cast of Emergency Repair by `caster`, then 130 ticks of each of `ships`' own timers (the cast's work takes 120).
func _cast(caster: Ship, ships: Array) -> void:
	ShipAbilities.use_special(caster)
	for s: Ship in ships:
		_ticks(s, 130)


## A Logistics Corvette and a Support Corvette beside it: [caster, patient].
func _pair() -> Array:
	var caster := _launch("logistics")
	var c := _launch("support")
	_put(c, caster.global_position + Vector2(0.0, 300.0))
	return [caster, c]


## c30: Emergency Repair goes on from one job to the next: two sides worn by a tenth each are both whole after a cast.
func _c30() -> String:
	var p := _pair()
	var c: Ship = p[1]
	var a := c.armour
	for i in 2:
		a.a_hp[i] = a.a_max[i] * 9 / 10
	_cast(p[0], [c])
	return _eq("the first side", a.a_hp[0], a.a_max[0]) + _eq("the second side", a.a_hp[1], a.a_max[1])


## c31: a breach half sealed by a drone closes, and the rest of the cast's work goes on to a worn gun.
func _c31() -> String:
	var p := _pair()
	var c: Ship = p[1]
	c.armour.a_hp[0] = 0
	_hole(c)
	c.repair.seal_work = 24000
	var g := -1
	for i in c.parts.count():
		var cls := int(c.parts.rows[i]["cls"])
		if g < 0 and (cls == ShipParts.CLASS_MAIN or cls == ShipParts.CLASS_LIGHT):
			g = i
	if g < 0:
		return "no gun part"
	_hurt(c, g, 30)
	var before: int = c.parts.hp[g]
	_cast(p[0], [c])
	return _eq("breaches", c.air_crew.open.size(), 0) + _eq("the gun gets work (%d to %d)" % [before, c.parts.hp[g]], c.parts.hp[g] > before, true)


## c32: a whole ship is left as it is.
func _c32() -> String:
	var p := _pair()
	var c: Ship = p[1]
	_cast(p[0], [c])
	# (And nothing of the cast's work is kept for damage that comes later.)
	return _eq("step", c.repair.step, ShipRepair.IDLE) + _eq("under repair", c.repair.busy, 0) + _eq("seal work", c.repair.seal_work, 0) + _eq("work kept", c.repair.rush, 0)


## c33: the amount of the work is one drone's for LifeData.EMERGENCY_S, no more: a bare side gets that share of itself.
func _c33() -> String:
	var p := _pair()
	var c: Ship = p[1]
	c.armour.a_hp[0] = 0
	_cast(p[0], [c])
	var den: int = int(RepairData.ARMOUR_S[Rules.size_index(c.size_class)]) * 60 * 100
	return _eq("the bare side", c.armour.a_hp[0], c.armour.a_max[0] * (100 * 60 * LifeData.EMERGENCY_S) / den)


## c34: what it costs on a capital. First every part worn but over half (the job is a pod's, found early in the last pass):
## printed are the whole work in single ticks in one call, the cast itself, and the ship's next tick. Then only the sensor
## worn, a job found last, so that each tick of work goes through every pass: the ship's next tick, the dearest there is.
func _c34() -> String:
	var caster := _launch("logistics")
	var b := _launch("battlecruiser")
	_put(b, caster.global_position + Vector2(0.0, 500.0))
	var wear := func() -> void:
		for i in b.parts.count():
			_hurt(b, i, 90)
	var whole := 1 << 30
	var cast := 1 << 30
	var tick := 1 << 30
	var quiet := 1 << 30
	var n := 0
	for turn in 5:
		b.repair.rush = 0
		wear.call()
		var t0 := Time.get_ticks_usec()
		n = 0
		for i in 60 * LifeData.EMERGENCY_S:
			if not b.repair.mend(b, 100):
				break
			n += 1
		whole = mini(whole, int(Time.get_ticks_usec() - t0))
		t0 = Time.get_ticks_usec()
		_ticks(b, 1)
		quiet = mini(quiet, int(Time.get_ticks_usec() - t0))
		wear.call()
		t0 = Time.get_ticks_usec()
		ShipAbilities.use_special(caster)
		cast = mini(cast, int(Time.get_ticks_usec() - t0))
		t0 = Time.get_ticks_usec()
		_ticks(b, 1)
		tick = mini(tick, int(Time.get_ticks_usec() - t0))
		_ticks(b, 129)
	print("damage5_check: INFO emergency repair on a capital with %d parts, fastest of 5: %d single ticks in one call %d us; the cast %d us; the ship's next tick %d us (without a cast %d us)" % [b.parts.count(), n, whole, cast, tick, quiet])
	var sensor := b.parts.index_of("sensor")
	var last := 1 << 30
	var job := -1
	for turn in 5:
		for i in b.parts.count():
			_hurt(b, i, 100)
		_hurt(b, sensor, 90)
		b.repair.rush = 0
		job = b.repair.next_work(b)[1]
		ShipAbilities.use_special(caster)
		var t0 := Time.get_ticks_usec()
		_ticks(b, 1)
		last = mini(last, int(Time.get_ticks_usec() - t0))
	print("damage5_check: INFO emergency repair with only the sensor worn, fastest of 5: the ship's next tick %d us" % last)
	return _eq("ticks of work", n, 60 * LifeData.EMERGENCY_S) + _eq("the sensor's job", job, sensor)


## c35: a computer's corvette with one of its two engines hurt, waiting at a bay whose drone is busy every other look:
## one trip, the waiting adds up and it does not turn to and fro; it leaves when the bay cannot help, and when the engine
## is mended.
func _c35() -> String:
	var ms := world.mothership(0)
	var s := _launch("logistics", 12500.0)
	var pod := s.parts.index_of("pod_l")
	_hurt(s, pod, 30)
	var bay := _bay(0, _at(0, 12000.0))
	var other := _launch("fighter", 12000.0)
	var drone := bay.drones[0] as RepairDrone
	var b := _brain(s)
	b.state = "retreat"
	var goes := func(brain: PilotAI, ship: Ship) -> bool:
		brain.goals.think_home(ship, ms)
		return brain.goal.is_equal_approx(bay.global_position)
	var what := _eq("at first", goes.call(b, s), true)
	var gave := -1
	for k in range(1, 31):
		drone.target = other if k % 2 == 1 else null
		if not goes.call(b, s):
			gave = k
			break
		_ticks(s, 60)
	what += _eq("given up at look", gave, 21)
	drone.target = null
	what += _eq("not back once the drone is free", goes.call(b, s), false)
	var t := _launch("logistics", 12500.0)
	_hurt(t, pod, 30)
	var bt := _brain(t)
	bt.state = "retreat"
	what += _eq("the second ship goes to the bay", goes.call(bt, t), true)
	_hurt(t, pod, 100)
	return what + _eq("and leaves with its engine mended", goes.call(bt, t), false)


## The health of part `i` of `s` as a whole percent.
func _pct(s: Ship, i: int) -> int:
	return int(s.parts.hp[i]) * 100 / int(s.parts.rows[i]["hp_max"])


## A Fighter with its engine at 30% and its cockpit at `cockpit` percent.
func _hurt_fighter(cockpit: int) -> Ship:
	var f := _launch("fighter")
	_hurt(f, f.parts.index_of("engine"), 30)
	_hurt(f, f.parts.index_of("cockpit"), cockpit)
	return f


## m1: with a worn side and a hurt engine, one repair kit's drone mends a hurt cockpit first: flown to its end.
func _m1() -> String:
	var f := _hurt_fighter(20)
	f.armour.a_hp[1] = f.armour.a_max[1] / 2
	_kits(f, 1)
	ShipAbilities.use_repair_kit(f)
	if f.kit_drones.is_empty():
		return "no kit drone"
	for i in 900:
		world.time += DT
		world.tick_count += 1
		f._timers(DT)
		for d: Variant in f.kit_drones.duplicate():
			if is_instance_valid(d) and d.alive:
				d.sim_update(DT)
	var cockpit := _pct(f, f.parts.index_of("cockpit"))
	var engine := _pct(f, f.parts.index_of("engine"))
	return _eq("cockpit 44 or 45 (%d)" % cockpit, cockpit >= 44 and cockpit <= 45, true) + _eq("engine", engine, 30)


## m2: one drone brings a cockpit from a fifth to half in 432 ticks of work, then goes on to the engine.
func _m2() -> String:
	var f := _hurt_fighter(20)
	var cockpit := f.parts.index_of("cockpit")
	var n := 0
	while int(f.parts.hp[cockpit]) * 2 < int(f.parts.rows[cockpit]["hp_max"]) and n < 2000:
		f.repair.mend(f, 100)
		n += 1
	return _eq("calls to half 431 to 433 (%d)" % n, n >= 431 and n <= 433, true) + _eq("the next job", f.repair.next_work(f)[1], f.parts.index_of("engine"))


## m3: one cast of Emergency Repair on a Fighter's cockpit at a tenth goes to the cockpit, a third of it.
func _m3() -> String:
	var caster := _launch("logistics")
	var f := _hurt_fighter(10)
	_put(f, caster.global_position + Vector2(0.0, 300.0))
	_cast(caster, [f])
	var cockpit := _pct(f, f.parts.index_of("cockpit"))
	return _eq("cockpit 42 to 44 (%d)" % cockpit, cockpit >= 42 and cockpit <= 44, true) + _eq("engine", _pct(f, f.parts.index_of("engine")), 30)


## m4: a computer keeps a kit for a cockpit under half (one kit cannot finish it, but it is what keeps the ship), and
## does not spend it on an engine one kit cannot bring to half behind a sound cockpit.
func _m4() -> String:
	var r := _rule()
	if r == null:
		return "no rule"
	var f := _launch("fighter")
	_hurt(f, f.parts.index_of("cockpit"), 20)
	var what := _eq("cockpit 20%", r.call("kit_helps", f, 1), true)
	var g := _launch("fighter")
	_hurt(g, g.parts.index_of("cockpit"), 60)
	_hurt(g, g.parts.index_of("engine"), 15)
	return what + _eq("cockpit 60%, engine 15%", r.call("kit_helps", g, 1), false)


## m5: a cockpit under half turns a computer's Fighter to a bay near by, and once it is half mended the ship goes on
## home.
func _m5() -> String:
	var f := _launch("fighter")
	var cockpit := f.parts.index_of("cockpit")
	_hurt(f, cockpit, 30)
	var bay := _bay(0, _at(0, 7400.0))
	var b := _brain(f)
	f.follow_meter()
	_think(b, f)
	var what := _eq("state", b.state, "retreat") + _eq("goal the bay", b.goal.is_equal_approx(bay.global_position), true)
	var half := int(f.parts.rows[cockpit]["hp_max"])
	var left := 0
	for i in 40:
		for j in 30:
			f.repair.mend(f, 100)
		f.follow_meter()
		_think(b, f)
		var under := int(f.parts.hp[cockpit]) * 2 < half
		if under and not b.goal.is_equal_approx(bay.global_position):
			left += 1
		if not under:
			return what + _eq("left the bay while under half", left, 0) + _eq("at half: state", b.state, "retreat") + _eq("at half: goal the bay", b.goal.is_equal_approx(bay.global_position), false)
	return what + " never at half: %d%%;" % _pct(f, cockpit)


## m7: after a trip for the cockpit ends at half, the next hit that takes it just under half does not turn the ship back
## to the bay; under 40 percent a new trip starts.
func _m7() -> String:
	var f := _launch("fighter")
	var cockpit := f.parts.index_of("cockpit")
	_hurt(f, cockpit, 30)
	var bay := _bay(0, _at(0, 7400.0))
	var b := _brain(f)
	f.follow_meter()
	_think(b, f)
	var what := _eq("goal the bay", b.goal.is_equal_approx(bay.global_position), true)
	_hurt(f, cockpit, 50)
	f.follow_meter()
	_think(b, f)
	what += _eq("at half: goal the bay", b.goal.is_equal_approx(bay.global_position), false)
	_hurt(f, cockpit, 49)
	f.follow_meter()
	var back := 0
	for i in 3:
		_think(b, f)
		if b.goal.is_equal_approx(bay.global_position):
			back += 1
	what += _eq("just under half: thinks that turn back to the bay", back, 0) + _eq("just under half: state", b.state, "retreat")
	_hurt(f, cockpit, 39)
	f.follow_meter()
	_think(b, f)
	return what + _eq("under 40%: goal the bay", b.goal.is_equal_approx(bay.global_position), true)


## m6: a corvette with a hurt engine, gun and side mends them in the old order.
func _m6() -> String:
	var c := _launch("support")
	var pod := c.parts.index_of("pod_l")
	var gun := -1
	for i in c.parts.count():
		var cls := int(c.parts.rows[i]["cls"])
		if gun < 0 and (cls == ShipParts.CLASS_MAIN or cls == ShipParts.CLASS_LIGHT):
			gun = i
	if pod < 0 or gun < 0:
		return "no pod or gun part"
	_hurt(c, pod, 30)
	_hurt(c, gun, 30)
	c.armour.a_hp[1] = c.armour.a_max[1] / 2
	var seen: Array = []
	for i in 6000:
		var w: Array = c.repair.next_work(c)
		var job := [w[0], w[1] if w[0] != ShipRepair.ARMOUR else w[2]]
		if seen.is_empty() or seen[-1] != job:
			seen.append(job)
		if w[0] == ShipRepair.ARMOUR:
			break
		c.repair.mend(c, 100)
	return _eq("jobs in order", seen, [[ShipRepair.ENGINE, pod], [ShipRepair.GUN, gun], [ShipRepair.ARMOUR, 1]])


## c17: the brain counts its own trips, fall-backs and kits.
func _c17() -> String:
	var s := _launch("destroyer", 15000.0)
	_hole(s)
	var b := _brain(s)
	_think(b, s)
	var far := _launch("destroyer", 29000.0)
	_hole(far)
	var bf := _brain(far)
	_think(bf, far)
	_think(bf, far)
	var gunless := _launch("destroyer", 20000.0)
	for i: int in _guns(gunless):
		_out(gunless, i)
	var bg := _brain(gunless)
	_think(bg, gunless)
	_think(bg, gunless)
	var c := _launch("logistics", 8000.0)
	_kits(c, 2)
	_hole(c)
	var bc := _brain(c)
	_think(bc, c)
	var got := {}
	for brain: PilotAI in [b, bf, bg, bc]:
		var counts: Variant = brain.get("hurt_count")
		if not counts is Dictionary:
			return "no counts"
		for key: String in counts:
			got[key] = int(got.get(key, 0)) + int(counts[key])
	var what := _eq("counts", got, {"trip leak": 1, "doomed": 1, "fall gun": 1, "kit breach": 1})
	# The fun meter's name for a ship: a bought squadron's brain extends the wingman's, and is not one.
	var meter: Object = (load(METER_PATH) as Script).new()
	var bought := _launch("fighter")
	bought.controller = SquadronBrain.new(world, bought.profile)
	var wing := _launch("fighter")
	wing.controller = WingmanAI.new(world, wing.profile)
	for row: Array in [[bought, "bought"], [wing, "wingman"]]:
		var key := str(meter.call("_who", row[0]))
		what += _eq("the meter's name", key.get_slice(" ", 0), row[1])
		(row[0] as Ship).controller = null
		_retire(row[0])
	return what

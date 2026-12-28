extends Node
## WHAT THIS IS: the check of the two test options for wingmen (--ai-set, TEST ONLY): wing_home_hull sends a badly hurt
## wingman home until it is mended, wing_chase says how far one may chase before it gives a target up. Bought ships are
## not reached by either.
## HOW IT WORKS: the match is frozen and each case builds its own scene (the helpers are tests/damage5b_check.gd's, with
## the team as a parameter), gives the options to AiSet, sets the hull by hand and asks for thinks; two cases fly one ship
## by whole ticks. It prints a PASS or FAIL line a case and "wing_home_check: N checks, K failures".
## WHO USES IT: main.gd with --test=wing_home_check --no-pilots --no-jungle --no-admiral-ai --map=trace, once with
## --variant=damage_model:on and once with --variant=damage_model:off.

## One tick in seconds.
const DT := 1.0 / 60.0
## The match second a case starts at.
const T0 := 500.0
## The cases that must run.
const EXPECTED_CHECKS := 14

## The running match (set by setup()).
var world: World
## Cases counted so far.
var checks := 0
## Cases failed so far.
var failures := 0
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
		print("wing_home_check: PASS %s" % case_name)
	else:
		failures += 1
		print("wing_home_check: FAIL %s: %s" % [case_name, what])
	_reset()


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_reset()
	_case("h1_goes_home", _h1_home())
	_case("h1_forty_percent_stays", _h1_stays())
	_case("h2_home_until_mended", _h2_until())
	_case("h2_high_value", _h2_high())
	_case("h3_value_zero", _h3_zero())
	_case("h3_other_team", _h3_other())
	_case("h4_docks_and_flies_again", _h4())
	_case("c1_wedge", _c1_wedge())
	_case("c1_hold", _c1_hold())
	_case("c1_attack_order", _c1_attack())
	_case("c1_named_team", _c1_team())
	_case("c1_steer", _c1_steer())
	_case("c1_four_limits", _c1_four())
	_case("c2_bought_ship", _c2())
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("wing_home_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("wing_home_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("wing_home_check: 0 failures")
	get_tree().quit()


# --- helpers (tests/damage5b_check.gd's, with the team as a parameter) ----------------

## Take every ship out quietly, forget the crews, the pilots a case made, the records and the options, and put the teams
## and the clock back. (The damage_model variant is the command line's and stays.)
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
	world.squads.clear()
	world.orders.queue.clear()
	AiSet.clear()
	world.time = T0
	world.registry.rebuild_hashes()


## Give the options `text` to AiSet (after a reset, which clears them): "" or why it refused them.
func _opt(text: String) -> String:
	var why := AiSet.take(text)
	return "" if why == "" else " options refused: %s;" % why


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


## Launch a ship of hull `hid` for a new pilot of `team` in seat `seat`, with no brain at its sticks, at `at`.
func _pilot(hid: String, at: Vector2, team: int, seat: int = 7) -> Ship:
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


## A leader pilot with one Fighter wingman of team `team`: the leader `lead_d` from home with no brain, the wingman
## `behind` nearer home. {"pilot", "lead", "ship", "rec", "brain"}.
func _wing(team: int, lead_d: float, behind: float = 200.0) -> Dictionary:
	var pilot := PilotProfile.new("Lead", team, 3, false)
	pilot.role = "mid"
	pilot.hull_id = "fighter"
	world.profiles.append(pilot)
	_pilots.append(pilot)
	var recs := Squads.make_wing(world, pilot, PackedStringArray(["fighter"]))
	var lead := world.launch(pilot)
	lead.controller = null
	_put(lead, _at(team, lead_d))
	lead.visible_mask = 0xFF
	var crew := Squads.crew_of(world, recs[0])
	var ship: Ship = crew.ship
	_put(ship, _at(team, lead_d - behind))
	var b := WingmanAI.new(world, crew)
	b.start(ship)
	ship.controller = b
	return {"pilot": pilot, "lead": lead, "ship": ship, "rec": recs[0], "brain": b, "team": team}


## Give the wing of record `rec` the order `kind` on `target`, applied now.
func _order(rec: Squad, kind: String, target: Variant, settings: Dictionary = {}, target_kind: String = "unit") -> void:
	rec.order = {"kind": kind, "target_kind": target_kind, "target": target, "tick": world.tick_count, "settings": settings}


## Give the wing of scene `sc` the order named `word` ("follow" needs none): the enemy of an attack is returned.
func _give(sc: Dictionary, word: String, lead_d: float) -> Ship:
	var rec: Squad = sc["rec"]
	var team: int = sc["team"]
	if word == "guard":
		_order(rec, OrderKinds.GUARD, _pilot("flak", _at(team, lead_d + 300.0), team, 9).uid)
	elif word == "hold":
		_order(rec, OrderKinds.HOLD, Vector2i(_at(team, lead_d - 200.0)), {"heading": 0}, "point")
	elif word == "attack":
		var e := _pilot("fighter", _at(team, lead_d + 300.0), 1 - team, 8)
		_order(rec, OrderKinds.ATTACK, e.uid)
		return e
	return null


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


## The hull of `s` at `pct` percent: with the damage model on by the cockpit (the meter would overwrite a number written
## into the hull alone), else by the hull itself. Returns the share it reads, and prints it.
func _pct(s: Ship, pct: int) -> float:
	if s.parts != null:
		s.parts.hp[s.parts.cockpit] = int(s.parts.rows[s.parts.cockpit]["hp_max"]) * pct / 100
		s.follow_meter()
	else:
		s.hull = s.hull_max * pct / 100.0
	print("wing_home_check: REACHED a hull set to %d%% reads %.3f (damage model %s)" % [pct, s.hull_frac(), "on" if s.parts != null else "off"])
	return s.hull_frac()


# --- wing_home_hull -------------------------------------------------------------------

## h1: with the value on both teams a wingman at 30 percent goes home under each order, and 100 thinks far from its
## leader make no stray of it.
func _h1_home() -> String:
	var what := ""
	for team in 2:
		for word: String in ["follow", "guard", "hold", "attack"]:
			var sc := _wing(team, 20000.0, 9000.0)
			var s: Ship = sc["ship"]
			var rec: Squad = sc["rec"]
			var b: WingmanAI = sc["brain"]
			what += _opt("wing_home_hull=0.35")
			_give(sc, word, 20000.0)
			var share := _pct(s, 30)
			what += _eq("the hull reads under the value", share < 0.35, true)
			for i in 100:
				_wthink(sc)
			what += _eq("team %d %s: mode" % [team, word], b.mode, "home") + _eq("team %d %s: strayed" % [team, word], rec.engine.has("strayed"), false)
			_reset()
	return what


## h1: at 40 percent, over the value 0.35, it keeps the order's mode.
func _h1_stays() -> String:
	var what := ""
	for team in 2:
		var sc := _wing(team, 12000.0)
		var b: WingmanAI = sc["brain"]
		what += _opt("wing_home_hull=0.35")
		_give(sc, "hold", 12000.0)
		var share := _pct(sc["ship"], 40)
		what += _eq("the hull reads over the value", share > 0.35, true)
		_wthink(sc)
		what += _eq("team %d: mode" % team, b.mode, "hold")
		_reset()
	return what


## h2: on the way home it stays on it at 60 percent and takes the order's mode again at 90.
func _h2_until() -> String:
	var sc := _wing(0, 12000.0)
	var s: Ship = sc["ship"]
	var b: WingmanAI = sc["brain"]
	var what := _opt("wing_home_hull=0.35")
	_pct(s, 30)
	_wthink(sc)
	what += _eq("at 30: mode", b.mode, "home")
	_pct(s, 60)
	_wthink(sc)
	what += _eq("back at 60: mode", b.mode, "home")
	_pct(s, 90)
	_wthink(sc)
	return what + _eq("back at 90: mode", b.mode, "follow")


## h2: a value over 0.85 holds up to that value: 0.95 keeps a hull of 90 percent on the way home.
func _h2_high() -> String:
	var sc := _wing(0, 12000.0)
	var b: WingmanAI = sc["brain"]
	var what := _opt("wing_home_hull=0.95")
	_pct(sc["ship"], 90)
	for i in 3:
		_wthink(sc)
		what += _eq("think %d: mode" % (i + 1), b.mode, "home")
	return what


## h3: the value 0 sends nobody home, not even at 5 percent.
func _h3_zero() -> String:
	var sc := _wing(0, 12000.0)
	var b: WingmanAI = sc["brain"]
	var what := _opt("wing_home_hull=0")
	_pct(sc["ship"], 5)
	for i in 3:
		_wthink(sc)
	return what + _eq("mode", b.mode, "follow")


## h3: a value of the other team alone does nothing.
func _h3_other() -> String:
	var what := ""
	for team in 2:
		var sc := _wing(team, 12000.0)
		var b: WingmanAI = sc["brain"]
		what += _opt("%d:wing_home_hull=0.9" % (1 - team))
		_pct(sc["ship"], 5)
		for i in 3:
			_wthink(sc)
		what += _eq("team %d: mode" % team, b.mode, "follow")
		_reset()
	return what


## h4: flown home from 4,000 it docks; when its leader comes near the mothership it flies again under the standing order.
func _h4() -> String:
	var sc := _wing(0, 12000.0, 8000.0)
	var s: Ship = sc["ship"]
	var lead: Ship = sc["lead"]
	var b: WingmanAI = sc["brain"]
	var crew := Squads.crew_of(world, sc["rec"])
	var ms := world.mothership(0)
	var what := _opt("wing_home_hull=0.35")
	_give(sc, "hold", 12000.0)
	_pct(s, 30)
	_wthink(sc)
	what += _eq("mode", b.mode, "home") + _eq("leader farther than 3,000 from the mothership", lead.global_position.distance_to(ms.global_position) > 3000.0, true)
	var docked := _fly(s, 7200, func() -> bool: return crew.state == "docked")
	what += _eq("docked", docked, true)
	if not docked:
		return what
	_put(lead, _at(0, 2500.0))
	world.tick_count = (world.tick_count / Squads.TICK_EVERY + 1) * Squads.TICK_EVERY
	world.registry.rebuild_hashes()
	Squads.tick(world)
	what += _eq("flies again", crew.state, "flying")
	if crew.state != "flying":
		return what
	var again: Ship = crew.ship
	var b2: WingmanAI = again.controller
	world.tick_count += WingmanAI.THINK_EVERY
	b2.call("_think", again)
	return what + _eq("mode after one think", b2.mode, "hold")


# --- wing_chase -----------------------------------------------------------------------

## A wing scene with a wingman `dist` from its place under the order `word` and an enemy 700 from the place on the same
## side, settled by a few thinks first: the scene, with "enemy" and "slot" added.
func _chase(team: int, options: String, word: String, dist: float) -> Dictionary:
	var sc := _wing(team, 12000.0)
	var s: Ship = sc["ship"]
	var b: WingmanAI = sc["brain"]
	var rec: Squad = sc["rec"]
	if options != "":
		_opt(options)
	if word == "hold":
		_give(sc, "hold", 12000.0)
	for i in 4:
		_wthink(sc)
	var slot: Vector2 = b.call("_slot", s)
	var out := (slot - (sc["lead"] as Ship).global_position).normalized()
	_put(s, slot + out * dist)
	var enemy := _pilot("fighter", slot + out * 700.0, 1 - team, 8)
	if word == "attack":
		_order(rec, OrderKinds.ATTACK, enemy.uid)
	sc["enemy"] = enemy
	sc["slot"] = slot
	sc["out"] = out
	return sc


## Does the wingman of that scene keep the enemy as its target after one think?
func _keeps(team: int, options: String, word: String, dist: float) -> bool:
	var sc := _chase(team, options, word, dist)
	_wthink(sc)
	var got: bool = (sc["brain"] as WingmanAI).target == sc["enemy"]
	_reset()
	return got


## c1: the wedge's chase of 900: 600 from the place is given up with 0.5 and kept with 1, 400 is kept with both.
func _c1_wedge() -> String:
	var what := ""
	for team in 2:
		var tag := "team %d, " % team
		what += _eq(tag + "600 with 0.5: kept", _keeps(team, "%d:wing_chase=0.5" % team, "follow", 600.0), false)
		what += _eq(tag + "600 with 1: kept", _keeps(team, "%d:wing_chase=1" % team, "follow", 600.0), true)
		what += _eq(tag + "400 with 0.5: kept", _keeps(team, "%d:wing_chase=0.5" % team, "follow", 400.0), true)
		what += _eq(tag + "400 with 1: kept", _keeps(team, "%d:wing_chase=1" % team, "follow", 400.0), true)
	return what


## c1: "Hold here" (250): 200 from the place is given up with 0.5 and kept with 1.
func _c1_hold() -> String:
	var what := _eq("200 with 0.5: kept", _keeps(0, "wing_chase=0.5", "hold", 200.0), false)
	return what + _eq("200 with 1: kept", _keeps(0, "wing_chase=1", "hold", 200.0), true)


## c1: an attack order has its own limit: the factor changes nothing there.
func _c1_attack() -> String:
	var what := _eq("attack, 600 with 0.5: kept", _keeps(0, "wing_chase=0.5", "attack", 600.0), true)
	return what + _eq("attack, 600 with 1: kept", _keeps(0, "wing_chase=1", "attack", 600.0), true)


## c1: only the named team's wingmen are changed.
func _c1_team() -> String:
	var what := ""
	for team in 2:
		what += _eq("team %d, the other team has 0.5: kept" % team, _keeps(team, "%d:wing_chase=0.5" % (1 - team), "follow", 600.0), true)
	return what


## c1: between two thinks the steering gives the target up by the same limit.
func _c1_steer() -> String:
	var what := ""
	for row: Array in [["wing_chase=0.5", false], ["wing_chase=1", true]]:
		var sc := _chase(0, str(row[0]), "follow", 400.0)
		var s: Ship = sc["ship"]
		var b: WingmanAI = sc["brain"]
		_wthink(sc)
		what += _eq("%s: target at 400" % row[0], b.target == sc["enemy"], true)
		var slot: Vector2 = sc["slot"]
		var out: Vector2 = sc["out"]
		_put(s, slot + out * 600.0)
		b.call("_steer", s)
		what += _eq("%s: kept by a steer at 600" % row[0], b.target == sc["enemy"], row[1])
		_reset()
	return what


## c1: all four limits (guard, cover, hold, the shape's) are times the factor.
func _c1_four() -> String:
	var sc := _wing(0, 12000.0)
	var b: WingmanAI = sc["brain"]
	var what := _opt("wing_chase=0.5")
	_wthink(sc)
	var want := {"guard": SquadEngine.GUARD_LEASH, "cover": SquadEngine.COVER_LEASH, "hold": SquadEngine.HOLD_LEASH, "follow": SquadEngine.leash(b.shape, b.jungle)}
	for m: String in want:
		b.mode = m
		var got: float = b.call("_leash_length")
		what += _eq("%s: half its limit" % m, is_equal_approx(got, float(want[m]) * 0.5), true)
	return what


## c2: a bought squadron's ship at 30 percent, its target inside the squadron's chase but farther than a tenth of it, with
## both options: after 60 ticks it still has the target and has not turned for home.
func _c2() -> String:
	var it: Dictionary = (world.teams[0].production as Production).spawn_now("fighter", 1)
	var rec := world.squads.get(int(it["squad"])) as Squad
	var s: Ship = SquadronThink.live_ships(world, rec)[0]
	var place := _at(0, 12000.0)
	_put(s, place + Vector2(400.0, 0.0))
	var b := SquadronBrain.attach(world, s, rec)
	var enemy := _pilot("fighter", place + Vector2(700.0, 0.0), 1, 8)
	rec.engine.clear()
	rec.engine.merge({"mode": "move", "guide": s.uid, "anchored": false, "anchor": place, "uids": [s.uid], "target": enemy.uid,
		"chase": 1500.0, "leash": "slot", "spacing": 110.0})
	var what := _opt("wing_home_hull=0.9;wing_chase=0.1")
	_pct(s, 30)
	var lost := [0]
	var watch := func() -> bool:
		if b.target != enemy or b.state == "home":
			lost[0] += 1
		return false
	_fly(s, 2, func() -> bool: return false)
	what += _eq("has the target after its first steer", b.target == enemy, true)
	_fly(s, 60, watch)
	return what + _eq("ticks without the target or turned for home", lost[0], 0)

extends Node
## WHAT THIS IS: the check for two flight rules. A ship that can boost starts its boost by itself when W is held at top speed
## in a straight line (never on a torpedo run, never under a floor of energy, and a computer pilot only inside its own
## limits). When a Fighter's drift ends no boost works for a moment, the readout says "drifting" while the drift runs,
## and the Vector drive counts only the larger of its two turn bonuses. It prints one REACHED line per group, then
## "flightw_check: N checks, K failures" (and, only when K is 0, "flightw_check: 0 failures").
##
## HOW IT WORKS: it freezes the match, launches pilot ships and flies them through the real flight function
## (ShipFlight.fly, one 1/60 s step at a time), as tests/drift_check.gd does. A "human" ship gets a PlayerController as its
## controller, which is run once a step with the keys pressed (it writes the controls); another ship has no controller; a
## computer pilot's ship is steered only by the calls a case makes (travel() of its brain, or _fly_to() of a wingman's or a
## bought ship's brain). Members that a build may not have are reached only through set(), get(), has_method(), call() and
## the script's method list, so the file also loads on a game without them and fails there on its own lines. The groups:
## (A) the boost that starts by itself (11 checks); (T) a torpedo run (4); (D) after a drift and the readout (7);
## (G) the speed a drift needs (3); (V) the Vector drive (3); (S) a ship of the line with a Boost Cell (2); (K) a slow turn
## and a creep (2); (P) a computer pilot's own limits (8); (W) a wingman and a bought ship (4); (E) the floor of energy (2).
## P4 on and W3 on run whole match steps, as does (F) a wing and a bought squadron behind a leader (6 checks).
## EXPECTED_CHECKS (52) is the run's count: a different one is itself a failure.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=flightw_check
##
## WHO USES IT: main.gd loads it for --test=flightw_check; a check list may run it. It changes only units of a frozen
## match that is thrown away.

## The step of the flight, in seconds (60 steps a second).
const DT := 1.0 / 60.0
## How far away (world units) the spot the nose is told to point at is put.
const FAR := 1000000.0
## How many checks one run must make.
const EXPECTED_CHECKS := 52

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## Where the ships are flown: open ground between the lanes.
var _home := Vector2(MapLayout.CX, MapLayout.H * 0.3)
## One launched ship per hull, flown again and again (a case puts it back at the start).
var _ships := {}


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_check_boost()
	_check_torpedo()
	_check_after_drift()
	_check_gate()
	_check_vector()
	_check_line()
	_check_keeps_off()
	_check_pilot_limits()
	_check_wingmen()
	_check_floor()
	_check_live()
	_check_followers()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("flightw_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("flightw_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("flightw_check: 0 failures")
	get_tree().quit()


## Count one case; `label` starts with the case's name, `detail` says what was seen when `ok` is false.
func _expect(ok: bool, label: String, detail: String) -> void:
	checks += 1
	if ok:
		print("flightw_check: PASS %s" % label)
	else:
		failures += 1
		print("flightw_check: FAIL %s: %s" % [label, detail])


## Launch a ship of hull `hid` with nobody at the controls.
func _launch(hid: String) -> Ship:
	var p := PilotProfile.new("fw-" + hid, 0, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	return s


## The one launched ship of hull `hid` (made the first time it is asked for).
func _ship_of(hid: String) -> Ship:
	if not _ships.has(hid):
		_ships[hid] = _launch(hid)
	return _ships[hid] as Ship


## Put ship `s` at its start, nose to the right. `speed` at 2.0 or under is a share of its top speed, above that world units a second.
func _reset(s: Ship, speed: float, forward: float, boost: bool, mods: Array = []) -> void:
	s.modules.assign(mods)
	s.global_position = _home
	s.rotation = 0.0
	s.emp_t = 0.0
	s.special_t = 0.0
	s.fill_energy()
	s.recompute_stats(true)
	s.velocity = Vector2(speed * s.f_max if speed <= 2.0 else speed, 0.0)
	s.energy.value = s.energy.max_value
	s.throttle = 1.0
	s.swivel = 0.0
	s.ang_vel = 0.0
	s.toe = 0.0
	s.brake_t = 0.0
	s.engine_help = false
	s.kick_keys = false
	s.set("straight_t", 0.0)
	s.set("drift_wait_t", 0.0)
	s.set("drifting", false)
	var c := s.controls
	c.clear_edges()
	c.forward = forward
	c.strafe = 0.0
	c.boost = boost
	c.fire = false
	c.assist = true
	c.face_point = _home + Vector2(FAR, 0.0)
	c.aim_point = c.face_point


## The human's controller reads the keys for `s`: Shift (`boost`) and W or S (`forward`, -1 to 1) are pressed, the controller runs
## once and the keys are let go; the aim and the face point the case set are put back.
func _keys(s: Ship, boost: bool, forward: float) -> void:
	var c := s.controls
	var face := c.face_point
	var aim := c.aim_point
	if boost:
		Input.action_press("boost")
	if forward > 0.0:
		Input.action_press("thrust_forward", forward)
	elif forward < 0.0:
		Input.action_press("thrust_back", -forward)
	s.controller.update(s, DT)
	for a: String in ["boost", "thrust_forward", "thrust_back"]:
		Input.action_release(a)
	c.face_point = face
	c.aim_point = aim


## The readout's words for `s` (ShipStatus.boost_hint()), or "?" where the game has no such function (BASE).
func _hint(s: Ship) -> String:
	var rs: Script = load("res://scripts/ui/ship_status.gd")
	for m: Dictionary in rs.get_script_method_list():
		if String(m["name"]) == "boost_hint":
			return String(rs.call("boost_hint", s))
	return "?"


## Fly `ticks` steps; answers ship.boosting after each. A human's controller reads the keys on every step, and the edges are cleared
## after it, as a match does. `turn` is a turn to hold, in radians a second (0.0: the face point stays where it is).
func _fly(s: Ship, ticks: int, turn := 0.0) -> Array:
	var out: Array = []
	for _i in ticks:
		if turn != 0.0:
			s.controls.face_point = s.global_position + Vector2.from_angle(s.rotation + turn * DT) * FAR
		if s.controller is PlayerController:
			_keys(s, s.controls.boost, s.controls.forward)
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT
		out.append(s.boosting)
		s.controls.clear_edges()
	return out


## The 1-based step of the first boosting step of `a`, or -1.
func _first(a: Array) -> int:
	var i := a.find(true)
	return i + 1 if i >= 0 else -1


## True when the first boosting step of `a` is in `lo` to `hi`.
func _first_in(a: Array, lo: int, hi: int) -> bool:
	var f := _first(a)
	return f >= lo and f <= hi


## One 15-step run with the nose told 170 degrees away, W let go; answers how far the nose turned, in degrees.
func _turn(s: Ship, speed: float, shift: bool, mods: Array = []) -> float:
	_reset(s, speed, 0.0, shift, mods)
	s.controls.face_point = _home + Vector2.from_angle(deg_to_rad(170.0)) * FAR
	_fly(s, 15)
	return absf(rad_to_deg(Util.wrap_angle(s.rotation)))


## Set the controls of `s` to look straight ahead of its nose, with the boost button `boost` and W at `forward`.
func _ahead(s: Ship, boost: bool, forward: float) -> void:
	var c := s.controls
	c.boost = boost
	c.forward = forward
	c.face_point = s.global_position + Vector2.from_angle(s.rotation) * FAR
	c.aim_point = c.face_point


## The turn of a drift over the plain turn at the start speed `speed`, both as _turn() flies them.
func _pair(s: Ship, speed: float, mods: Array = []) -> float:
	var a := _turn(s, speed, true, mods)
	var b := _turn(s, speed, false, mods)
	return a / maxf(b, 0.0001)


## A computer pilot's ship of hull `hid` flown by a live computer pilot's brain (the controller World.launch gives it).
func _launch_ai(hid: String) -> Ship:
	var p := PilotProfile.new("ai-" + hid, 0, 20 + world.profiles.size(), false)
	p.hull_id = hid
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	return world.launch(p)


## A computer Fighter at `at`, its nose and top speed along `heading` (radians); null when the ship or its brain is missing.
func _computer(at: Vector2, heading: float) -> Ship:
	var s := _launch_ai("fighter")
	if s == null or not (s.controller is PilotAI):
		return null
	(s.controller as PilotAI)._reset_after_launch()
	_reset(s, 1.0, 1.0, false)
	s.global_position = at
	s.rotation = heading
	s.velocity = Vector2.from_angle(heading) * s.f_max
	s.controls.face_point = at + Vector2.from_angle(heading) * FAR
	s.controls.aim_point = s.controls.face_point
	return s


## Fly computer ship `s` for `ticks` steps by its brain's travel() toward `goal` (`arrive`: how close counts as there).
## `energy_share` at 0 or more puts the battery at that share before every step. Answers "own" (steps boosting without the
## key: a boost that started by itself), "key" (steps boosting with it) and "fwd" (the smallest W seen).
func _travel(s: Ship, goal: Vector2, arrive: float, ticks: int, energy_share := -1.0) -> Dictionary:
	var brain := s.controller as PilotAI
	var own := 0
	var key := 0
	var fwd := 2.0
	for _i in ticks:
		if energy_share >= 0.0:
			s.energy.value = energy_share * s.energy.max_value
		world.time += DT
		brain.flight.travel(s, goal, arrive)
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT
		if s.boosting:
			if s.controls.boost:
				key += 1
			else:
				own += 1
		fwd = minf(fwd, s.controls.forward)
		s.controls.clear_edges()
	return {"own": own, "key": key, "fwd": fwd}


## A real wingman (`bought` false: WingmanAI) or a real bought ship (`bought` true: SquadronBrain) behind a leader that
## holds W: 180 steps in its place, then 180 more from 900 behind. {} when a ship did not launch; else "own", "key" and the
## largest W of each half.
func _wing_case(bought: bool) -> Dictionary:
	var lead := _launch("fighter")
	var wing := _launch("fighter")
	if lead == null or wing == null:
		return {}
	_reset(lead, 1.0, 1.0, false)
	_reset(wing, 1.0, 0.0, false)
	wing.global_position = lead.global_position + Vector2(-80.0, -80.0)
	var b: WingmanAI
	if bought:
		var sb := SquadronBrain.new(world, wing.profile)
		sb.sq = Squad.new()
		sb.sq.team = 0
		sb.sq.engine = {"guide": lead.uid}
		b = sb
	else:
		var r := Squad.new()
		r.team = 0
		r.kind = "wing"
		r.owner_seat = lead.profile.slot
		r.leader_uid = lead.uid
		r.engine = {}
		var wb := WingmanAI.new(world, wing.profile)
		wb.rec = r
		wb.leader = lead
		wb.mode = "follow"
		b = wb
	wing.controller = b
	var own := 0
	var key := 0
	var big: Array[float] = [0.0, 0.0]
	for half in 2:
		if half == 1:
			wing.global_position = lead.global_position - Vector2(900.0, 0.0)
		for _i in 180:
			world.time += DT
			ShipFlight.fly(lead, DT)
			lead.global_position += lead.velocity * DT
			b._fly_to(wing, lead.global_position + Vector2(-80.0, -80.0))
			ShipFlight.fly(wing, DT)
			wing.global_position += wing.velocity * DT
			if wing.boosting:
				if wing.controls.boost:
					key += 1
				else:
					own += 1
			big[half] = maxf(big[half], wing.controls.forward)
			lead.controls.clear_edges()
			wing.controls.clear_edges()
	return {"own": own, "key": key, "first": big[0], "second": big[1]}


## Group (A): 10 checks, the boost that starts by itself (cases A1 to A10).
func _check_boost() -> void:
	var s := _ship_of("fighter")
	_reset(s, 1.0, 1.0, false)
	s.controller = PlayerController.new(world)
	var a1 := _fly(s, 150)
	_expect(_first_in(a1, 85, 100), "A1 a human Fighter holding W straight boosts after the run-up", "first boosting step %d, wanted 85 to 100" % _first(a1))
	s.controller = null
	_reset(s, 1.0, 1.0, false)
	var a2 := _fly(s, 150)
	_expect(_first_in(a2, 85, 100), "A2 a Fighter with no controller boosts after the run-up", "first boosting step %d, wanted 85 to 100" % _first(a2))
	var scout := _ship_of("scout")
	_reset(scout, 1.0, 1.0, false)
	var a3s := _fly(scout, 150)
	var lance := _ship_of("lance")
	_reset(lance, 1.0, 1.0, false)
	var a3l := _fly(lance, 150)
	_expect(_first_in(a3s, 85, 100) and _first_in(a3l, 85, 100), "A3 a Scout and a Lance boost after the run-up", "first boosting steps %d and %d, wanted 85 to 100" % [_first(a3s), _first(a3l)])
	_reset(s, 1.0, 0.0, false)
	var a4 := _fly(s, 150)
	_expect(not a4.has(true), "A4 without W there is no boost", "first boosting step %d" % _first(a4))
	_reset(s, 0.5, 1.0, false)
	var a5 := _fly(s, 180)
	_expect(_first_in(a5, 110, 140), "A5 the run-up starts at top speed, not at W", "first boosting step %d, wanted 110 to 140" % _first(a5))
	_reset(s, 1.0, 1.0, false)
	var a6 := _fly(s, 150, 3.0)
	_expect(not a6.has(true), "A6 a turning ship never boosts by itself", "first boosting step %d" % _first(a6))
	_reset(s, 1.0, 1.0, false)
	var a7a := _fly(s, 120)
	var a7b := _fly(s, 30, 3.0)
	var late: Array = a7b.slice(15)
	_expect(bool(a7a[119]) and not late.has(true), "A7 the boost ends when the nose leaves the line", "boosting on step 120 %s, boosting in turn steps 16 to 30 %s" % [str(a7a[119]), str(late.has(true))])
	_reset(s, 1.0, 1.0, false)
	s.energy.value = 1.0
	var a8 := _fly(s, 150)
	_expect(not a8.has(true), "A8 with 1 energy there is no boost", "first boosting step %d" % _first(a8))
	_reset(s, 1.0, 1.0, true)
	var a9 := _fly(s, 1)
	_expect(bool(a9[0]), "A9 the boost key boosts at once", "boosting on step 1 %s" % str(a9[0]))
	_reset(s, 1.0, 1.0, false)
	_run_up_done(s)
	var before := s.energy.spent
	var a10 := _fly(s, 60)
	var n := a10.count(true)
	var spent := s.energy.spent - before
	_expect(n == 60 and absf(spent - 32.0) <= 1.0, "A10 a second of boost costs a Fighter 32 energy", "%d boosting steps of 60, %.3f spent, wanted 31 to 33" % [n, spent])
	s.set("straight_t", 1.0)
	s.controller = PlayerController.new(world)
	var taken := float(s.get("straight_t"))
	s.set("straight_t", 1.0)
	s.controller = null
	var back := float(s.get("straight_t"))
	_expect(taken == 0.0 and back == 0.0, "A11 a new controller starts the straight run again", "%.2f after a takeover, %.2f after the hand back" % [taken, back])
	print("flightw_check: REACHED A first boosting steps: human %d, no controller %d, scout %d, lance %d, from half speed %d; turning %d; A7 step 120 %s, later turn steps %s; 1 energy %d; key %s; A10 %d steps, %.3f spent; A11 %.2f and %.2f" % [_first(a1), _first(a2), _first(a3s), _first(a3l), _first(a5), _first(a6), str(a7a[119]), str(late.has(true)), _first(a8), str(a9[0]), n, spent, taken, back])


## Group (T): 4 checks, a Bomber and its torpedo run (cases T0 to T3).
func _check_torpedo() -> void:
	var s := _ship_of("bomber_light")
	if s.run_mount == null:
		for case_id: String in ["T0", "T1", "T2", "T3"]:
			_expect(false, "%s the Bomber has a torpedo run" % case_id, "no run mount")
		return
	_reset(s, 1.0, 1.0, false)
	var t0 := _fly(s, 150)
	_expect(_first_in(t0, 85, 100), "T0 a Bomber holding W straight boosts after the run-up", "first boosting step %d, wanted 85 to 100" % _first(t0))
	_reset(s, 1.0, 1.0, false)
	s.run_mount.run.on = true
	var t1 := _fly(s, 200)
	s.run_mount.run.on = false
	_expect(not t1.has(true), "T1 on a torpedo run nothing boosts by itself", "first boosting step %d" % _first(t1))
	_reset(s, 1.0, 1.0, true)
	s.run_mount.run.on = true
	var t2 := _fly(s, 1)
	s.run_mount.run.on = false
	_expect(bool(t2[0]), "T2 on a torpedo run the key still boosts", "boosting on step 1 %s" % str(t2[0]))
	_reset(s, 1.0, 1.0, false)
	var t3a := _fly(s, 120)
	s.run_mount.run.on = true
	var t3b := _fly(s, 30)
	s.run_mount.run.on = false
	var during: Array = t3b.slice(1)
	_expect(bool(t3a[119]) and not during.has(true), "T3 a boost that started by itself ends when the run starts", "boosting on step 120 %s, boosting in run steps 2 to 30 %s" % [str(t3a[119]), str(during.has(true))])
	print("flightw_check: REACHED T Bomber first boosting step %d, with a run on %d, key on a run %s, step 120 before the run %s, run steps boosting %d" % [_first(t0), _first(t1), str(t2[0]), str(t3a[119]), t3b.count(true)])


## Group (D): 5 checks, after a drift and the readout (cases D1 to D5), a human Fighter.
func _check_after_drift() -> void:
	var s := _ship_of("fighter")
	s.controller = PlayerController.new(world)
	var turned := _turn(s, 0.9, true)
	_ahead(s, true, 1.0)
	var d1 := _fly(s, 30)
	_expect(turned > 60.0 and not d1.has(true), "D1 no boost works right after a drift", "the drift turned %.1f degrees, first boosting step after it %d" % [turned, _first(d1)])
	var d2 := _fly(s, 15)
	_expect(d2.has(true), "D2 the boost works again after a moment", "no boosting step in the next 15")
	var turned3 := _turn(s, 0.9, true)
	_ahead(s, false, 0.0)
	var v3 := s.velocity.length()
	var d3 := _fly(s, 30)
	var v3b := s.velocity.length()
	_expect(v3b <= v3 + 0.5 and not d3.has(true), "D3 nothing pushes the ship when a drift ends", "speed %.1f to %.1f, first boosting step %d" % [v3, v3b, _first(d3)])
	_turn(s, 0.9, true)
	s.rotation = 0.0
	s.velocity = Vector2(s.f_max, 0.0)
	s.controls.face_point = _home + Vector2(FAR, 0.0)
	s.controls.aim_point = s.controls.face_point
	s.controls.boost = false
	s.controls.forward = 1.0
	var d4 := _fly(s, 200)
	_expect(_first_in(d4, 115, 145), "D4 the run-up starts after the wait", "first boosting step %d, wanted 115 to 145" % _first(d4))
	_turn(s, 0.9, true)
	var h1 := _hint(s)
	_ahead(s, false, 1.0)
	_fly(s, 1)
	var h2 := _hint(s)
	_fly(s, 40)
	var h3 := _hint(s)
	_expect(h1.contains("drifting") and not h1.contains("Shift boost") and not h2.contains("Shift boost") and not h2.contains("drifting") and h3.contains("Shift boost"), "D5 the readout says drifting in a drift and offers the boost only after the wait", "in the drift '%s', just after '%s', later '%s'" % [h1, h2, h3])
	_reset(s, 1.0, 1.0, true)
	s.set("drift_wait_t", ShipFlight.DRIFT_NO_BOOST)
	var d6 := _first(_fly(s, 60))
	_expect(d6 == 37, "D6 exactly 36 steps go without a boost after a drift", "first boosting step %d" % d6)
	var human := world.human
	world.human = s.profile
	s.profile.ship = s
	s.set("drift_wait_t", 0.5)
	PracticeActions.reset_cooldowns(world)
	world.human = human
	_expect(float(s.get("drift_wait_t")) == 0.0, "D7 the practice range's cooldown reset clears the wait", "%.2f s left" % float(s.get("drift_wait_t")))
	print("flightw_check: REACHED D drift turned %.1f and %.1f degrees; boosting steps after it %d, then %d; speed %.1f to %.1f; D4 first boosting step %d; D6 step %d; D7 %.2f s left; readout in the drift '%s', after '%s', later '%s'" % [turned, turned3, d1.count(true), d2.count(true), v3, v3b, _first(d4), d6, float(s.get("drift_wait_t")), h1, h2, h3])
	s.controller = null


## Group (G): 3 checks, the speed a drift needs (cases G1 to G3), a human Fighter.
func _check_gate() -> void:
	var s := _ship_of("fighter")
	s.controller = PlayerController.new(world)
	s.energy.mode = Rules.ENERGY_THRUSTERS
	var g1 := _pair(s, 430.0)
	_expect(g1 >= 2.0, "G1 at 430 with energy to thrusters a drift runs", "the drift turn is x%.2f the plain turn, wanted 2.0 or more" % g1)
	s.energy.mode = Rules.ENERGY_WEAPONS
	var g2 := _pair(s, 395.0)
	_expect(g2 < 1.05, "G2 at 395 with energy to weapons there is no drift", "the drift turn is x%.2f the plain turn, wanted under 1.05" % g2)
	s.energy.mode = Rules.ENERGY_BALANCED
	var low := _pair(s, 405.0)
	var high := _pair(s, 415.0)
	_expect(low < 1.05 and high >= 2.0, "G3 the gate lies between 405 and 415", "at 405 x%.2f (wanted under 1.05), at 415 x%.2f (wanted 2.0 or more)" % [low, high])
	print("flightw_check: REACHED G gate %.1f; drift turn over plain: at 430 thrusters x%.2f, at 395 weapons x%.2f, at 405 x%.2f, at 415 x%.2f" % [ShipFlight.drift_floor(s), g1, g2, low, high])
	s.controller = null


## Group (V): 3 checks, the Vector drive's two bonuses (cases V1 to V3), a human Fighter.
func _check_vector() -> void:
	var s := _ship_of("fighter")
	s.controller = PlayerController.new(world)
	s.energy.mode = Rules.ENERGY_BALANCED
	var v1 := _pair(s, 420.0, ["vector_drive"])
	_expect(v1 >= 2.35 and v1 <= 2.65, "V1 the Vector drive's larger bonus counts once in a drift", "the drift turn is x%.2f the plain turn, wanted 2.35 to 2.65" % v1)
	var stock := maxf(_turn(s, 420.0, true), 0.0001)
	s.profile.inventory.append({"id": "stick_precision"})
	s.profile.set("_gear_dirty", true)
	var v2 := _turn(s, 420.0, true, ["vector_drive"]) / stock
	s.profile.inventory.pop_back()
	s.profile.set("_gear_dirty", true)
	var v3 := _turn(s, 420.0, true, ["vector_drive", "heavy_plating"]) / stock
	_expect(absf(v2 - 1.25) <= 0.03, "V2 the turn bonus counts when it is the larger", "x%.3f the stock drift turn, wanted 1.22 to 1.28" % v2)
	_expect(absf(v3 - 1.15) <= 0.03, "V3 the drift bonus counts when it is the larger", "x%.3f the stock drift turn, wanted 1.12 to 1.18" % v3)
	print("flightw_check: REACHED V Vector drive fitted at 420: drift turn x%.2f the plain turn (parts %s); over the stock drift turn of %.1f degrees: x%.3f with the stick, x%.3f with plating" % [v1, str(s.modules), stock, v2, v3])
	s.controller = null


## Group (S): 2 checks, a ship of the line with a Boost Cell (cases S1 and S2).
func _check_line() -> void:
	var s := _ship_of("flak")
	_reset(s, 1.0, 1.0, false, ["boost_cell"])
	var line := s.f_line
	var can := s.can_boost
	var s1 := _fly(s, 200)
	_expect(line and can and _first_in(s1, 85, 100), "S1 a Flak Frigate with a Boost Cell boosts after the run-up", "ship of the line %s, can boost %s, first boosting step %d, wanted 85 to 100" % [str(line), str(can), _first(s1)])
	_reset(s, 1.0, 1.0, false)
	var can2 := s.can_boost
	var s2 := _fly(s, 200)
	_expect(not can2 and not s2.has(true), "S2 a stock Flak Frigate never boosts by itself", "can boost %s, first boosting step %d" % [str(can2), _first(s2)])
	print("flightw_check: REACHED S Flak: line flight %s, with a Boost Cell can boost %s first step %d; stock can boost %s first step %d" % [str(line), str(can), _first(s1), str(can2), _first(s2)])


## Group (K): 2 checks, a slow steady turn and a creep (cases K1 and K2).
func _check_keeps_off() -> void:
	var s := _ship_of("fighter")
	_reset(s, 1.0, 1.0, false)
	var k1 := _fly(s, 400, 0.19)
	_expect(not k1.has(true), "K1 a slow steady turn never boosts by itself", "first boosting step %d" % _first(k1))
	var turned := rad_to_deg(Util.wrap_angle(s.rotation))
	_reset(s, 1.0, 0.3, false)
	var k2 := _fly(s, 400)
	_expect(not k2.has(true), "K2 a creep never boosts by itself", "first boosting step %d" % _first(k2))
	print("flightw_check: REACHED K 400 steps of 0.19 turn: nose at %.1f degrees, first boosting step %d; 400 steps of W 0.3: first boosting step %d, speed %.1f" % [turned, _first(k1), _first(k2), s.velocity.length()])


## Group (P): 3 checks, a computer pilot's own limits (cases P1 to P3).
func _check_pilot_limits() -> void:
	var mp0: Vector2 = world.map.mothership_pos[0]
	var mp1: Vector2 = world.map.mothership_pos[1]
	var d := (mp1 - mp0).normalized()
	var a := mp0 + d * 3800.0
	var p1 := _computer(mp0 + d * 2300.0, (-d).angle())
	if p1 == null:
		_expect(false, "P1 near a dock the computer does not boost by itself", "no computer ship")
	else:
		var r1 := _travel(p1, mp0, 400.0, 240)
		_expect(int(r1["own"]) == 0 and int(r1["key"]) == 0, "P1 near a dock the computer does not boost by itself", "own %d, key %d" % [r1["own"], r1["key"]])
		print("flightw_check: REACHED P dock approach: own %d, key %d, smallest W %.2f, %.0f from the dock at the end" % [r1["own"], r1["key"], r1["fwd"], p1.global_position.distance_to(mp0)])
	var p2 := _computer(a, d.angle())
	if p2 == null:
		_expect(false, "P2 under half the battery the computer does not boost by itself", "no computer ship")
	else:
		var r2 := _travel(p2, mp1, 400.0, 240, 0.45)
		_expect(int(r2["own"]) == 0 and int(r2["key"]) == 0, "P2 under half the battery the computer does not boost by itself", "own %d, key %d" % [r2["own"], r2["key"]])
		print("flightw_check: REACHED P battery 45 percent: own %d, key %d, smallest W %.2f, flew %.0f" % [r2["own"], r2["key"], r2["fwd"], p2.global_position.distance_to(a)])
	var rock := -1
	for i in world.asteroids.pos.size():
		if world.asteroids.alive[i] != 0 and world.asteroids.rad[i] >= 100.0:
			rock = i
			break
	if rock < 0:
		_expect(false, "P3 with a rock ahead the computer does not boost by itself", "no rock of radius 100 or more")
		return
	var at: Vector2 = world.asteroids.pos[rock]
	var size: float = world.asteroids.rad[rock]
	var start := at - Vector2(size + 700.0, 0.0)
	var p3 := _computer(start, 0.0)
	if p3 == null:
		_expect(false, "P3 with a rock ahead the computer does not boost by itself", "no computer ship")
		return
	var r3 := _travel(p3, at + Vector2(8000.0, 0.0), 400.0, 120)
	_expect(int(r3["own"]) == 0, "P3 with a rock ahead the computer does not boost by itself", "own %d, key %d" % [r3["own"], r3["key"]])
	print("flightw_check: REACHED P rock of radius %.0f at %d,%d: own %d, key %d, smallest W %.2f" % [size, roundi(at.x), roundi(at.y), r3["own"], r3["key"], r3["fwd"]])


## Group (W): 2 checks, a wingman and a bought ship keeping their places (cases W1 and W2).
func _check_wingmen() -> void:
	var names: Array[String] = ["W1 a wingman holding its place never boosts by itself", "W2 a bought ship holding its place never boosts by itself"]
	for i in 2:
		var r := _wing_case(i == 1)
		if r.is_empty():
			_expect(false, names[i], "a ship did not launch")
			continue
		_expect(int(r["own"]) == 0, names[i], "own %d, key %d" % [r["own"], r["key"]])
		print("flightw_check: REACHED W %d: own %d, key %d, largest W %.2f in its place and %.2f from 900 behind" % [i + 1, r["own"], r["key"], r["first"], r["second"]])


## Group (E): 2 checks, the floor of energy and a hit in the same second (cases E1 and E2), a Fighter with no controller.
func _check_floor() -> void:
	var s := _ship_of("fighter")
	s.controller = null
	_reset(s, 1.0, 1.0, false)
	_run_up_done(s)
	s.energy.value = 0.37 * s.energy.max_value
	var n := 0
	var low := s.energy.max_value
	for _i in 200:
		ShipFlight.fly(s, DT)
		s.energy.tick(DT)
		s.global_position += s.velocity * DT
		if s.boosting:
			n += 1
			low = minf(low, s.energy.value)
		s.controls.clear_edges()
	# The torpedo turret's 110, the hardest single blocked hit of the weapons table, on the step the battery was lowest.
	var hit := float(Weapons.get_def("turret_torp")["dmg"])
	s.energy.value = low
	s.shields.last_blocked = minf(hit, s.shields.max_total)
	s._overload_step(DT)
	var down := s.systems_off()
	_expect(n >= 1 and low >= 0.35 * s.energy.max_value and not down, "E1 a ship that boosts by itself keeps enough for the hardest blocked hit", "%d boosting steps, lowest %.2f of %.1f, hit %.0f, systems off %s" % [n, low, s.energy.max_value, hit, str(down)])
	_reset(s, 1.0, 1.0, false)
	s.energy.value = 0.25 * s.energy.max_value
	var e2 := _fly(s, 150)
	s.controls.boost = true
	var e2k := _fly(s, 1)
	_expect(not e2.has(true) and bool(e2k[0]), "E2 under the floor only the key boosts", "first boosting step by itself %d, with the key %s" % [_first(e2), str(e2k[0])])
	print("flightw_check: REACHED E %d boosting steps, lowest %.2f, hit %.0f, systems off %s; at 25 percent first step by itself %d, key %s" % [n, low, hit, str(down), _first(e2), str(e2k[0])])


## The straight run of ship `s` counts as long enough already, along its present heading.
func _run_up_done(s: Ship) -> void:
	s.set("straight_t", 1.5)
	s.set("boost_rot", s.rotation)


## One match step of ship `s` (Ship.sim_update()), the tick count going on. True when it boosts without the key.
func _step(s: Ship) -> bool:
	world.tick_count += 1
	world.time += DT
	s.sim_update(DT)
	return s.boosting and not s.controls.boost


## A computer Fighter that flies to `goal` and never thinks up another; `ready`: its straight run is already long enough.
func _pinned(at: Vector2, heading: float, goal: Vector2, ready := true) -> Ship:
	var s := _computer(at, heading)
	var brain := s.controller as PilotAI
	brain.think_t = 1000000.0
	brain.state = "lane"
	brain.goal = goal
	if ready:
		_run_up_done(s)
	return s


## The live cases, through whole match steps: P4 to P8 (a computer pilot), W3 and W4 (a wingman and a bought ship).
func _check_live() -> void:
	var mp0: Vector2 = world.map.mothership_pos[0]
	var mp1: Vector2 = world.map.mothership_pos[1]
	var d := (mp1 - mp0).normalized()
	var a := mp0 + d * 3800.0
	var goal := a + d * 3000.0
	var s := _pinned(a, d.angle(), goal, false)
	var own := 0
	var last := 0.0
	for _i in 600:
		if _step(s):
			own += 1
			last = s.global_position.distance_to(goal)
	var end := s.global_position.distance_to(goal)
	_expect(own > 0 and last > 2100.0 and end < 700.0, "P4 3,000 from its goal the computer boosts by itself and stops before it arrives", "own %d, the last %.0f from the goal, %.0f at the end" % [own, last, end])
	var jungle := not world.map.in_open_lane(_home)
	var p5 := _step(_pinned(_home, 0.0, _home + Vector2(8000.0, 0.0)))
	_expect(jungle and not p5, "P5 in the jungle the computer does not boost by itself", "in the jungle %s, boosting %s" % [str(jungle), str(p5)])
	var far := _step(_pinned(a, d.angle(), a + d * 2360.0))
	var near := _step(_pinned(a, d.angle(), a + d * 2060.0))
	_expect(far and not near, "P6 with 2,200 to go the computer boosts by itself, with 1,900 not", "2,200 to go %s, 1,900 to go %s" % [str(far), str(near)])
	var off := _step(_pinned(a, d.angle(), a + d.rotated(0.3) * 2400.0))
	_expect(not off, "P7 with the nose 0.3 from the way the computer does not boost by itself", "boosting %s" % str(off))
	var q := _pinned(a, d.angle(), a + d * 8000.0)
	_step(q)
	var held := int(q.controls.get("auto_ok"))
	for _i in 15:
		q.controls.clear_edges()
	var gone := int(q.controls.get("auto_ok"))
	(q.controller as PilotAI).flight.travel(q, a + d * 8000.0, 160.0)
	q.controls.forward = 1.0
	var other := int(q.controls.get("auto_ok"))
	_expect(held > 0 and gone == 0 and other == 0, "P8 the permission outlasts its step, ends after 15 and with other steering", "after a step %d, after 15 more %d, after other steering %d" % [held, gone, other])
	print("flightw_check: REACHED P4 own %d steps, the last %.0f from the goal, %.0f at the end; P5 %s; P6 %s and %s; P7 %s; P8 %d %d %d" % [own, last, end, str(p5), str(far), str(near), str(off), held, gone, other])
	# W3: its leader is gone, so the wingman flies home, by travel().
	var ms := world.mothership(0)
	var home := ms.global_position + Vector2.from_angle(ms.rotation) * (ms.half_len + 200.0)
	var wing := _computer(home + d * 3600.0, (-d).angle())
	var wb := WingmanAI.new(world, wing.profile)
	wb.rec = Squad.new()
	wb.rec.wing_id = 987654
	wing.controller = wb
	var own3 := 0
	var last3 := 0.0
	for _i in 600:
		if wing.alive and wing.global_position.distance_to(home) >= 800.0 and _step(wing):
			own3 += 1
			last3 = wing.global_position.distance_to(home)
	var end3 := wing.global_position.distance_to(home)
	_expect(wb.mode == "home" and own3 > 0 and last3 > 1900.0 and end3 < 1200.0, "W3 a wingman flying home boosts by itself and stops before it arrives", "mode %s, own %d, the last %.0f from home, %.0f at the end" % [wb.mode, own3, last3, end3])
	# W4: a bought ship on a long Move flies by the velocity rule, which asks for little W at speed: its boost is its own key.
	var bought := _computer(a, d.angle())
	var sq := Squad.new()
	sq.id = bought.profile.squad_id
	sq.engine = {"mode": "move", "anchor": a + d * 6000.0, "guide": bought.uid, "uids": [bought.uid], "spacing": 110.0, "shape": 0}
	SquadronBrain.attach(world, bought, sq)
	var own4 := 0
	var key4 := 0
	for _i in 240:
		if _step(bought):
			own4 += 1
		elif bought.boosting:
			key4 += 1
	_expect(key4 > 0 and own4 == 0, "W4 a bought ship on a long Move boosts with its own key, not by itself", "own %d, key %d" % [own4, key4])
	print("flightw_check: REACHED W3 mode %s, own %d steps, the last %.0f from home, %.0f at the end; W4 own %d, key %d, %.0f flown" % [wb.mode, own3, last3, end3, own4, key4, bought.global_position.distance_to(a)])


## One match step of a leader that nothing flies (its sticks stay as set, the nose held along `dir`) and of the ships behind.
func _march(lead: Ship, others: Array[Ship], forward: float, dir: Vector2) -> void:
	lead.controls.forward = forward
	lead.controls.face_point = lead.global_position + dir * FAR
	lead.controls.aim_point = lead.controls.face_point
	_step(lead)
	for s: Ship in others:
		s.sim_update(DT)


## Put the leader at `at`, nose along `dir` at `speed`, and every wingman in its place with the same velocity.
func _form(lead: Ship, wing: Array[Ship], at: Vector2, speed: float, dir: Vector2) -> void:
	for s: Ship in [lead] + wing:
		s.fill_energy()
		s.rotation = dir.angle()
		s.velocity = dir * speed
	lead.global_position = at
	for s: Ship in wing:
		s.global_position = (s.controller as WingmanAI)._slot(s)


## The first open straight run `length` long with no rock near it and no turret or repair bay within 2,000: [start, direction].
func _clear_run(length: float) -> Array:
	for y in range(2000, int(MapLayout.H), 1000):
		for x in range(2000, int(MapLayout.W), 1000):
			for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT]:
				var a := Vector2(x, y)
				var b := a + dir * length
				var clear := world.asteroids.segment_hit(a, b, 400.0).is_empty()
				for k in 41:
					clear = clear and world.map.in_open_lane(a.lerp(b, k / 40.0))
				for u: Turret in world.turrets:
					clear = clear and Util.closest_on_segment(u.global_position, a, b).distance_to(u.global_position) > 2000.0
				for u: RepairBay in world.bays:
					clear = clear and Util.closest_on_segment(u.global_position, a, b).distance_to(u.global_position) > 2000.0
				if clear:
					return [a, dir]
	return [_home, Vector2.RIGHT]


## Group (F): 6 checks (F1 to F6), a leader with a Scout, a Fighter and a Bomber behind it, then a bought squadron.
func _check_followers() -> void:
	var run := _clear_run(10000.0)
	var start: Vector2 = run[0]
	var dir: Vector2 = run[1]
	var pilot := PilotProfile.new("fw-lead", 0, 4, false)
	pilot.hull_id = "fighter"
	world.profiles.append(pilot)
	var recs := Squads.make_wing(world, pilot, PackedStringArray(["scout", "fighter", "bomber"]))
	var lead := world.launch(pilot)
	lead.controller = null
	lead.global_position = start
	var wing: Array[Ship] = []
	for rec: Squad in Squads.wing_records(world, recs[0].wing_id):
		wing.append(Squads.crew_of(world, rec).ship)
	_step(lead)
	for s: Ship in wing:
		s.sim_update(DT)
	_form(lead, wing, start, 0.0, dir)
	var worst := [0.0, 0.0, 0.0]
	var seconds: Array[String] = []
	for t in 720:
		_march(lead, wing, 1.0, dir)
		var off: Array[float] = []
		for i in 3:
			off.append(wing[i].global_position.distance_to((wing[i].controller as WingmanAI)._slot(wing[i])))
			if t >= 359:
				worst[i] = maxf(worst[i], off[i])
		if t % 60 == 59:
			seconds.append("%d:%.0f/%.0f/%.0f" % [(t + 1) / 60, off[0], off[1], off[2]])
	var fast := lead.velocity.length()
	_expect(fast > 1.1 * lead.f_max and worst[0] < 60.0, "F1 behind a boosting leader the Scout stays under 60 from 6 s on", "leader at %.0f, worst %.0f" % [fast, worst[0]])
	_expect(worst[1] < 150.0, "F2 behind a boosting leader the Fighter stays under 150 from 6 s on", "worst %.0f" % worst[1])
	var past := [-1.0e9, -1.0e9, -1.0e9]
	for t in 360:
		_march(lead, wing, 0.0, dir)
		for i in 3:
			past[i] = maxf(past[i], (wing[i].global_position - lead.global_position).dot(dir))
	var gap := SquadEngine.spacing(lead.radius)
	_expect(past.max() <= gap, "F3 when the leader lets go no wingman passes it by more than one spacing", "furthest ahead %.0f, spacing %.0f" % [past.max(), gap])
	print("flightw_check: REACHED F second:Scout/Fighter/Bomber %s; worst from 6 s %.0f/%.0f/%.0f; after letting go furthest ahead %.0f/%.0f/%.0f, spacing %.0f, leader %.0f to %.0f; run from %d,%d" % [" ".join(seconds), worst[0], worst[1], worst[2], past[0], past[1], past[2], gap, fast, lead.velocity.length(), roundi(start.x), roundi(start.y)])
	_form(lead, wing, start, 420.0, dir)
	var pressed := 0
	for t in 360:
		_march(lead, wing, clampf((420.0 - lead.velocity.length()) / 80.0, -1.0, 1.0), dir)
		for s: Ship in wing:
			pressed += 1 if s.controls.boost else 0
	_expect(pressed == 0, "F5 in formation at a cruise no wingman presses the boost key", "pressed on %d ship steps" % pressed)
	# F6: the same start; once all boost, the followers' batteries are set just over the key's floor.
	_form(lead, wing, start, 0.0, dir)
	var low := [1.0, 1.0]
	var boosted := [0, 0]
	for t in 600:
		if t == 210:
			for s: Ship in wing:
				s.energy.value = 0.55 * s.energy.max_value
		_march(lead, wing, 1.0, dir)
		for i in (2 if t >= 210 else 0):
			low[i] = minf(low[i], wing[i].energy.fraction())
			boosted[i] += 1 if wing[i].boosting else 0
	_expect(low.min() > WingmanAI.BOOST_ENERGY - 0.02 and boosted.min() > 0, "F6 a follower that closes up stops boosting at the key's battery floor", "lowest %.2f and %.2f, boosting steps %d and %d" % [low[0], low[1], boosted[0], boosted[1]])
	# F4: three bought Fighters under one Move of 8,000.
	var sq := Squad.new()
	var ships: Array[Ship] = []
	for i in 3:
		ships.append(_computer(start + dir.orthogonal() * 150.0 * i, dir.angle()))
	sq.engine = {"mode": "move", "anchor": start + dir * 8000.0, "guide": ships[0].uid, "uids": [ships[0].uid, ships[1].uid, ships[2].uid], "spacing": 110.0, "shape": 0}
	sq.id = ships[0].profile.squad_id
	for s: Ship in ships:
		SquadronBrain.attach(world, s, sq)
		if s != ships[0]:
			s.global_position = SquadronThink.slot_of(world, sq, s)
	var over := [0, 0, 0]
	var trail := 0.0
	for t in 480:
		_step(ships[0])
		ships[1].sim_update(DT)
		ships[2].sim_update(DT)
		for i in 3:
			over[i] += 1 if ships[i].boosting and ships[i].velocity.length() > 1.1 * ships[i].f_max else 0
			if i > 0 and t >= 359:
				trail = maxf(trail, ships[i].global_position.distance_to(SquadronThink.slot_of(world, sq, ships[i])))
	_expect(over[0] > 60 and over[1] > 60 and over[2] > 60, "F4 a bought squadron on a Move of 8,000 boosts past its top speed", "steps %d, %d and %d" % [over[0], over[1], over[2]])
	print("flightw_check: REACHED F cruise: key pressed %d; bought squadron boosting past top speed %d/%d/%d steps of 480, followers' worst from 6 s %.0f, guide %.0f from its anchor" % [pressed, over[0], over[1], over[2], trail, ships[0].global_position.distance_to(sq.engine["anchor"])])

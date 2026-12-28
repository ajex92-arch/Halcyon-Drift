extends Node
## WHAT THIS IS: the check that the flight and the followers' steering, made cheaper, still answer as before. It keeps a PLAIN COPY
## of the old lines and compares: (1) "is a boost asked for" tick by tick, (2) what both followers' _fly_to() write to the sticks,
## (3) that a write of `forward` still ends the computer's boost permission and that a ship knows who flies it.
##
## HOW IT WORKS: the match first plays with full fleets (the speed probe's load); then the World stands still (every fourth
## follower is also asked with a wingman's brain, as the field has none). The check deals states to every ship (W held, a straight run, a barred computer, no booster, a lockout, a torpedo run,
## the wait after a drift) and orders to every follower (move, escort, hold, attack, regroup, the jungle, the lane road), with the
## rock steering switched off for (2). A change of these RULES (not of their speed) has to change the copy here too.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --test=flightcost_check
##
## HOW TO READ THE OUTPUT: a "flightcost_check: FAIL <what>" line for each failed check, lines of what the run covered, then
## "flightcost_check: N checks, K failures" (and, only when K is 0, "flightcost_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=flightcost_check.

## One physics step, in seconds.
const DT := 1.0 / 60.0
## Ticks of play before the World stands still.
const WARM_TICKS := 900
## Ticks of the boost comparison.
const BOOST_TICKS := 900
## Orders dealt to each follower.
const TRIALS := 40
## The orders dealt to a squadron's ship and to a wingman.
const SQUAD_MODES := ["move", "escort", "hold", "attack", "defend", "push", "stop", "retreat", "idle"]
const WING_MODES := ["follow", "cover", "guard", "hold", "regroup", "attack"]

## The running match (set by setup()).
var world: World
## The check's own dice, seeded, so a run can be repeated.
var _rng := RandomNumberGenerator.new()
## How many checks were made.
var _checks := 0
## How many checks failed.
var _failures := 0
## Ticks until the fleets are filled again.
var _fleet_in := 0


## A pilot's flight whose rock steering does nothing, so that what _fly_to() itself writes can be read.
class NoRocks:
	extends PilotFlight

	func _init(owner: PilotAI) -> void:
		super(owner)

	func avoid_rocks(_ship: Ship, _may_replan := false) -> void:
		pass


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_rng.seed = 1222
	Game.tunables["respawn_base"] = 0.0
	Game.tunables["respawn_per_minute"] = 0.0
	_run.call_deferred()


## Play on until the field is crowded, stand the World still, run the three comparisons, print the verdict and quit.
func _run() -> void:
	await _play(WARM_TICKS)
	world.set_physics_process(false)
	_compare_boost()
	_compare_fly_to()
	_compare_writers()
	print("flightcost_check: %d checks, %d failures" % [_checks, _failures])
	if _failures == 0:
		print("flightcost_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("flightcost_check: FAIL %s" % what)


## Let the match play `ticks` physics ticks with the speed probe's heaviest load.
func _play(ticks: int) -> void:
	for i in ticks:
		for p: PilotProfile in world.pilot_ai:
			(world.pilot_ai[p] as PilotAI).launched_at = world.time
		_fleet_in -= 1
		if _fleet_in <= 0:
			_fleet_in = 60
			FleetFill.apply(world)
		await get_tree().physics_frame


## The old boost_asked(), word for word, with the run's timer and starting heading kept in `run` ([straight_t, boost_rot]).
func _plain_boost(ship: Ship, c: ShipControls, dt: float, run: Array) -> bool:
	if run[0] <= 0.0:
		run[1] = ship.rotation
	var barred: bool = c.auto_ok <= 0 and ship.controller != null and ship.controller.has_method("flies_by_computer")
	var straight := not barred and c.forward >= ShipFlight.AUTO_BOOST_W and ship.can_boost and not ship.systems_off() and not ship.run_locked() and ship.drift_wait_t <= 0.0005 \
		and ship.energy.value - ship.f_boost_drain * dt >= ShipFlight.AUTO_BOOST_ENERGY * ship.energy.max_value \
		and ship.velocity.dot(Vector2.from_angle(ship.rotation)) >= ShipFlight.AUTO_BOOST_SPEED * ship.f_max \
		and absf(Util.ang_diff(run[1], ship.rotation)) <= ShipFlight.AUTO_BOOST_TURN
	run[0] = run[0] + dt if straight else 0.0
	return c.boost or run[0] >= ShipFlight.AUTO_BOOST_SECS - 0.0005


## Every ship, BOOST_TICKS ticks: a state is dealt and held for a while (with small changes each tick), and the old and the new
## answer and timer are compared.
func _compare_boost() -> void:
	var states := {}
	var seen := {"by run": 0, "by key": 0, "barred": 0, "no booster": 0, "lockout": 0, "torpedo": 0, "drift wait": 0, "line ship": 0}
	var bad := 0
	var first := ""
	var asked := 0
	for s: Ship in world.ships:
		if s.alive:
			states[s] = {"left": 0, "kind": "", "run": [0.0, s.rotation], "was": _keep(s)}
			s.straight_t = 0.0
	for tick in BOOST_TICKS:
		for s: Ship in states:
			var st: Dictionary = states[s]
			var c := s.controls
			if int(st["left"]) <= 0:
				_restore(s, st["was"])
				st["left"] = _rng.randi_range(60, 240)
				st["kind"] = ["run", "run", "run", "key", "barred", "nobooster", "lockout", "torpedo", "driftwait", "slow", "turning", "lowenergy"][_rng.randi() % 12]
				s.rotation = _rng.randf_range(-3.0, 3.0)
				s.can_boost = st["kind"] != "nobooster"
				c.boost = st["kind"] == "key"
			st["left"] = int(st["left"]) - 1
			var kind: String = st["kind"]
			c.forward = 1.0
			if _rng.randf() < 0.003 or kind == "slow":
				c.forward = [0.0, 0.5, 0.89, 0.9, -1.0, 0.95][_rng.randi() % 6]
			c.auto_ok = 0 if kind == "barred" or _rng.randf() < 0.003 else 15
			if kind == "turning":
				s.rotation = wrapf(s.rotation + _rng.randf_range(-0.05, 0.08), -PI, PI)
			elif _rng.randf() < 0.2:
				s.rotation = wrapf(s.rotation + _rng.randf_range(-0.004, 0.004), -PI, PI)
			s.velocity = Vector2.from_angle(s.rotation) * s.f_max * (0.9 if _rng.randf() < 0.003 else 1.0)
			s.energy.value = s.energy.max_value * (0.34 if kind == "lowenergy" and _rng.randf() < 0.5 else 0.9)
			s.venting = kind == "lockout" and st["left"] < 100
			s.drift_wait_t = 0.5 if kind == "driftwait" and st["left"] < 100 else 0.0
			if s.run_mount != null:
				s.run_mount.run.on = kind == "torpedo" and st["left"] < 100
			var run: Array = st["run"]
			var old := _plain_boost(s, c, DT, run)
			var new := ShipFlight.boost_asked(s, c, DT)
			asked += 1
			if old != new or float(run[0]) != s.straight_t:
				bad += 1
				if first == "":
					first = "tick %d, %s (%s): asked %s timer %.3f, the old lines say %s %.3f" % [tick, s.hull_id, kind, str(new), s.straight_t, str(old), run[0]]
			if old and not c.boost:
				seen["by run"] += 1
			if c.boost:
				seen["by key"] += 1
			if c.auto_ok <= 0 and s.controller != null and s.controller.has_method("flies_by_computer"):
				seen["barred"] += 1
			if not s.can_boost:
				seen["no booster"] += 1
			if s.systems_off():
				seen["lockout"] += 1
			if s.run_locked():
				seen["torpedo"] += 1
			if s.drift_wait_t > 0.0005:
				seen["drift wait"] += 1
			if s.f_line:
				seen["line ship"] += 1
	for s: Ship in states:
		_restore(s, (states[s] as Dictionary)["was"])
	print("flightcost_check: boost covered: ships %d, answers %d, %s" % [states.size(), asked, str(seen)])
	_expect(bad == 0, "b1 %d of %d boost answers differ; first, %s" % [bad, asked, first])
	_expect(states.size() >= 100 and seen.values().all(func(n: int) -> bool: return n >= 100), "b2 the field did not cover the boost rule (see the covered line)")


## What the comparisons change on a ship, to put back.
func _keep(s: Ship) -> Array:
	var c := s.controls
	return [s.global_position, s.velocity, s.rotation, s.energy.value, s.can_boost, s.venting, s.drift_wait_t, s.slip, s.boosting, c.forward, c.strafe, c.boost, c.auto_ok, c.face_point, c.aim_point, s.run_mount != null and s.run_mount.run.on]


func _restore(s: Ship, w: Array) -> void:
	var c := s.controls
	s.global_position = w[0]
	s.velocity = w[1]
	s.rotation = w[2]
	s.energy.value = w[3]
	s.can_boost = w[4]
	s.venting = w[5]
	s.drift_wait_t = w[6]
	s.slip = w[7]
	s.boosting = w[8]
	c.forward = w[9]
	c.strafe = w[10]
	c.boost = w[11]
	c.auto_ok = w[12]
	c.face_point = w[13]
	c.aim_point = w[14]
	if s.run_mount != null:
		s.run_mount.run.on = w[15]


## Every follower, TRIALS orders each: the new _fly_to() against the old lines.
func _compare_fly_to() -> void:
	var all := world.ships.filter(func(s: Ship) -> bool: return s.alive and s.controller is WingmanAI)
	var lines: Array = []
	for lane: String in MapLayout.LANE_ORDER:
		lines.append(MapLayout.lane_points(lane, 0))
	var seen := {"squadron": 0, "wingman": 0, "closing": 0, "pushed": 0, "key": 0, "jungle": 0, "road": 0, "no booster": 0, "regroup": 0, "escort": 0, "move": 0, "hold": 0, "attack": 0}
	var bad := 0
	var first := ""
	var pairs: Array = []
	for i in all.size():
		var ship: Ship = all[i]
		pairs.append([ship, ship.controller])
		if i % 4 == 0:
			pairs.append([ship, WingmanAI.new(world, ship.profile)])
	for pair: Array in pairs:
		var s: Ship = pair[0]
		var ai := pair[1] as WingmanAI
		var squad := ai as SquadronBrain
		var was := _keep(s)
		var brain := [ai.flight, ai.jungle, ai.spacing_s, ai.rock_between, ai.route_goal, ai.path, ai.path_goal, ai.mode, ai.leader, ai.ward]
		var engine: Dictionary = squad.sq.engine.duplicate() if squad != null else {}
		ai.flight = NoRocks.new(ai)
		for n in TRIALS:
			var c := s.controls
			var line: PackedVector2Array = lines[_rng.randi() % lines.size()]
			var on_line := Util.polyline_at(line, _rng.randf_range(0.0, Util.polyline_length(line)))
			s.global_position = on_line + Vector2.from_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 700.0 if n % 4 != 0 else 4000.0)
			s.rotation = _rng.randf_range(-3.0, 3.0)
			s.velocity = Vector2.from_angle(s.rotation + _rng.randf_range(-0.3, 0.3)) * s.f_max * _rng.randf_range(0.0, 1.4)
			s.energy.value = s.energy.max_value * _rng.randf()
			s.can_boost = _rng.randf() < 0.85
			s.slip = _rng.randf() < 0.15
			c.forward = _rng.randf_range(-1.0, 1.0)
			c.boost = _rng.randf() < 0.5
			c.auto_ok = 15
			ai.jungle = _rng.randf() < 0.2
			ai.spacing_s = _rng.randf_range(80.0, 260.0)
			ai.rock_between = false
			var far: float = [150.0, 900.0, 3000.0, 8000.0][_rng.randi() % 4]
			var slot := s.global_position + Vector2.from_angle(s.rotation + _rng.randf_range(-0.6, 0.6)) * _rng.randf_range(0.0, far)
			var other: Ship = all[_rng.randi() % all.size()]
			var other_was := other.boosting
			other.boosting = _rng.randf() < 0.4
			var order := ""
			if squad != null:
				order = SQUAD_MODES[_rng.randi() % SQUAD_MODES.size()]
				var e: Dictionary = squad.sq.engine
				e["mode"] = order
				e["guide"] = [s.uid, other.uid, 0][_rng.randi() % 3]
				e["charge"] = other.uid
				e["anchored"] = _rng.randf() < 0.3
			else:
				order = WING_MODES[_rng.randi() % WING_MODES.size()]
				ai.mode = order
				ai.leader = null if _rng.randf() < 0.1 else other
				ai.ward = other
			var want := _plain_fly_squad(squad, s, slot) if squad != null else _plain_fly_wing(ai, s, slot)
			var expected: Array = [c.forward, c.strafe, c.face_point, c.aim_point, c.boost, c.auto_ok]
			c.forward = was[9]
			c.strafe = was[10]
			c.boost = not bool(expected[4])
			c.face_point = Vector2.ZERO
			c.aim_point = Vector2.ZERO
			c.auto_ok = 15
			ai.route_goal = Vector2.ONE
			ai.path_goal = Vector2.INF
			ai._fly_to(s, slot)
			var got: Array = [c.forward, c.strafe, c.face_point, c.aim_point, c.boost, c.auto_ok]
			if got != expected:
				bad += 1
				if first == "":
					first = "%s order %s: sticks %s, the old lines say %s" % ["squadron" if squad != null else "wingman", order, str(got), str(expected)]
			seen["squadron" if squad != null else "wingman"] += 1
			seen["closing"] += 1 if want[0] else 0
			seen["pushed"] += 1 if want[1] else 0
			seen["key"] += 1 if c.boost else 0
			seen["jungle"] += 1 if ai.jungle else 0
			seen["road"] += 1 if s.slip else 0
			seen["no booster"] += 0 if s.can_boost else 1
			if seen.has(order):
				seen[order] += 1
			other.boosting = other_was
		ai.flight = brain[0]
		ai.jungle = brain[1]
		ai.spacing_s = brain[2]
		ai.rock_between = brain[3]
		ai.route_goal = brain[4]
		ai.path = brain[5]
		ai.path_goal = brain[6]
		ai.mode = brain[7]
		ai.leader = brain[8]
		ai.ward = brain[9]
		if squad != null:
			squad.sq.engine.clear()
			squad.sq.engine.merge(engine)
		_restore(s, was)
	print("flightcost_check: steering covered: %s" % str(seen))
	_expect(bad == 0, "f1 %d follower decisions differ; first, %s" % [bad, first])
	_expect(seen.values().all(func(n: int) -> bool: return n >= 20), "f2 the followers did not cover the orders (see the covered line)")


## The old lines of SquadronBrain._fly_to() by the velocity rule. Writes the sticks; returns [closing, pushed to full W].
func _plain_fly_squad(ai: SquadronBrain, ship: Ship, slot: Vector2) -> Array:
	var c := ship.controls
	var p := ship.global_position
	var d := p.distance_to(slot)
	var vel := ai._place_velocity()
	var brake := minf(ship.f_reverse, ship.f_strafe)
	if brake <= 0.0:
		brake = ship.f_accel
	var close := (slot - p) * SquadEngine.SLOT_PULL
	close = close.limit_length(sqrt(2.0 * SquadronBrain.BRAKE_SHARE * brake * d))
	var e := ai.sq.engine
	var mode := str(e.get("mode", "idle"))
	var first := ai._me_uid == int(e.get("guide", -1))
	var follows := mode == "escort" or not (first or bool(e.get("anchored", false)) or mode == "stop" or mode == "attack")
	var led: Variant = world.by_uid.get(int(e.get("charge" if mode == "escort" else "guide", -1))) if follows else null
	var open := not ai.jungle and world.map.in_open_lane(p) and world.map.in_open_lane(slot)
	var closing := SquadEngine.closes_up(ship, led, d, ai.spacing_s, open, mode == "move" and first and d > SquadEngine.MOVE_BOOST_DIST)
	var wanted := (vel + close).limit_length(ship.f_max * (ship.f_boost_cap if closing else 1.0))
	var pushed := _plain_drive(ship, wanted, closing)
	if wanted.length() > 20.0:
		c.face_point = p + wanted.normalized() * 400.0
	else:
		c.face_point = p + Vector2.from_angle(ai._place_heading()) * 400.0
	c.aim_point = c.face_point
	var open_here := world.map.in_open_lane(p)
	var open_slot := world.map.in_open_lane(slot)
	c.boost = (closing or (SquadEngine.may_boost(d, ai.spacing_s, open_here, open_slot) and not ai.jungle and ship.can_boost)) and ship.energy.fraction() > WingmanAI.BOOST_ENERGY
	return [closing, pushed]


## The old lines of WingmanAI._fly_to() by the velocity rule, as above.
func _plain_fly_wing(ai: WingmanAI, ship: Ship, slot: Vector2) -> Array:
	var c := ship.controls
	var p := ship.global_position
	var d := p.distance_to(slot)
	var vel := ai._place_velocity()
	var open := not ai.jungle and world.map.in_open_lane(p) and world.map.in_open_lane(slot)
	var led: Variant = null if ai.mode == "hold" else (ai.ward if ai.mode == "guard" else ai.leader)
	var closing := SquadEngine.closes_up(ship, led, d, ai.spacing_s, open)
	var wanted := SquadEngine.wanted_velocity(vel, slot, p, ship.f_max * (ship.f_boost_cap if closing else 1.0), ai.jungle)
	var pushed := _plain_drive(ship, wanted, closing)
	if wanted.length() > 20.0:
		c.face_point = p + wanted.normalized() * 400.0
	else:
		c.face_point = p + Vector2.from_angle(ai._place_heading()) * 400.0
	c.aim_point = c.face_point
	var open_here := world.map.in_open_lane(p)
	var open_slot := world.map.in_open_lane(slot)
	var boost_ok := SquadEngine.may_boost(d, ai.spacing_s, open_here, open_slot)
	if ai.mode == "regroup":
		boost_ok = d > 2.0 * SquadEngine.IN_SLOT and open_here and open_slot
	c.boost = (closing or (boost_ok and not ai.jungle and ship.can_boost)) and ship.energy.fraction() > WingmanAI.BOOST_ENERGY
	return [closing, pushed]


## The old SquadEngine.drive(). Returns whether W was pushed to full over what the sticks alone say.
func _plain_drive(ship: Ship, wanted: Vector2, closing: bool) -> bool:
	var sticks := SquadEngine.stick_values(wanted, ship.velocity, ship.rotation)
	var nose := Vector2.from_angle(ship.rotation)
	var along := wanted.dot(nose)
	var push := closing and along > ship.f_max and ship.velocity.dot(nose) <= along * SquadEngine.PUSH_SLACK
	ship.controls.forward = 1.0 if push else sticks.x
	ship.controls.strafe = sticks.y
	return push


## A write of `forward`, direct or by drive(), ends the boost permission; a ship knows whether a computer flies it, through every
## change of its controller.
func _compare_writers() -> void:
	var bad := 0
	var wrong_flag := 0
	var hands := 0
	for s: Ship in world.ships:
		if not s.alive:
			continue
		var c := s.controls
		for writer: Callable in [func() -> void: c.forward = c.forward, func() -> void: SquadEngine.drive(s, Vector2(2000.0, 0.0), true),
				func() -> void: SquadEngine.drive(s, Vector2(10.0, 5.0), false)]:
			c.auto_ok = 15
			writer.call()
			if c.auto_ok != 0:
				bad += 1
		var own: Variant = s.controller
		for next: Variant in [own, null, PlayerController.new(world), own, world.pilot_ai.values()[0], own]:
			s.controller = next
			hands += 1
			if (s.get("flown_by_computer") == true) != (s.controller != null and s.controller.has_method("flies_by_computer")):
				wrong_flag += 1
	_expect(bad == 0, "w1 %d writes of forward left the boost permission standing" % bad)
	_expect(wrong_flag == 0 and hands > 500, "w2 the computer flag is wrong after %d of %d changes of controller" % [wrong_flag, hands])

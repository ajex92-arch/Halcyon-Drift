extends Node
## WHAT THIS IS: the check that a pilot ship's cheaper turn answers to the last bit as before. It prints "PASS name" or
## "FAIL name: what" for each case of EXPECTED, then "speed3_check: N checks, K failures".
## HOW IT WORKS: the match first plays with full fleets (the bought squadrons are needed), then stands still. Each case deals
## drawn states to a ship, asks a word-for-word copy of the old function (kept here as the judge), puts everything back and
## asks the game's function. "Equal" is equal bytes (var_to_bytes()), so that -0.0 and 0.0 differ. A change of these RULES
## (not of their speed) has to change the copies here too. Some of travel()'s states slide tail first, and some start in
## a stalled ship's back-off: there travel() asks for no reverse that would drive the ship on.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --test=speed3_check
##   and again with --variant=damage_model:on
## WHO USES IT: main.gd loads it for --test=speed3_check.

## One tick in seconds.
const DT := 1.0 / 60.0
## What a case returns when it reached its end with nothing wrong.
const OK_END := "ok"
## Ticks of play before the World stands still.
const WARM_TICKS := 900
## Drawn states per hull in the flight cases.
const FLY_DRAWS := 3000
## Drawn trips of the travel case, and calls per trip.
const TRIPS := 600
const CALLS := 6
## Ticks of the parts case and draws of the drift case.
const PART_TICKS := 2000
const DRIFT_DRAWS := 4000
## Every case, each run exactly once: a missing or a second run is a failure of the check itself.
const EXPECTED: Array[String] = ["a1_fly", "a2_fly_run", "a3_pods", "b1_travel", "b2_gate", "b3_stall", "c1_notes",
	"d1_parts", "e1_drift", "e2_nose"]

## The running match (set by setup()).
var world: World
## The check's own dice, so that the match's dice are not touched.
var rng := RandomNumberGenerator.new()
## The names of the cases that ran.
var ran: Array[String] = []
## How many went wrong.
var failures := 0
## Ticks until the fleets are filled again.
var _fleet_in := 0
## The lane lines of the map.
var _lines: Array = []


## A pilot's flight with the old travel(), word for word.
class OldFlight:
	extends PilotFlight

	func _init(owner: PilotAI) -> void:
		super(owner)

	func travel(ship: Ship, to: Vector2, arrive: float, may_replan := true) -> void:
		var brain := ai
		var world := brain.world
		var c := ship.controls
		var p := ship.global_position
		var waypoint := to
		c.auto_ok = 0
		if escape.is_active() and escape.follow(ship):
			return
		var use_route := p.distance_to(to) > 2500.0 or not world.map.in_open_lane(p)
		if not use_route:
			_line_t -= 1
			if _line_t <= 0 or to.distance_to(_line_goal) > 150.0:
				_line_t = 15
				_line_goal = to
				_line_blocked = not world.asteroids.segment_hit(p, to, ship.radius + 8.0).is_empty()
			use_route = _line_blocked
		if use_route:
			_replan_t = maxf(0.0, _replan_t - 1.0 / 60.0)
			if brain.path_goal == Vector2.INF or brain.path_goal.distance_to(to) > 600.0 or (brain.path.is_empty() and _replan_t <= 0.0):
				var banned := _banned_dots()
				brain.path = JungleBigFeature.plan_route(world.map.route, ship, p, to, true, banned, brain.route_level(ship))
				if brain.path.is_empty() and not banned.is_empty():
					brain.path = JungleBigFeature.plan_route(world.map.route, ship, p, to, true, PackedInt32Array(), brain.route_level(ship))
				brain.path_i = 0
				brain.path_goal = to
				if brain.path.is_empty() and world.map.route.no_entry:
					_replan_t = REPLAN_WAIT
					if escape.plan_now(ship, to) and escape.follow(ship):
						return
					brain.path = JungleBigFeature.plan_route(world.map.route, ship, p, to, false, PackedInt32Array(), brain.route_level(ship))
			if not brain.path.is_empty():
				var reach := 350.0
				var nxt := mini(brain.path_i + 1, brain.path.size() - 1)
				if not world.map.in_open_lane(p) or not world.map.in_open_lane(brain.path[nxt]):
					reach = 110.0
					if ship.f_turn < 2.0:
						reach = clampf(ship.f_max * 0.65 / ship.f_turn, 110.0, 300.0)
				if ship.f_brake_lag > 0.0:
					reach = maxf(reach, minf(LINE_REACH_MAX, LINE_REACH_SHARE * ship.f_max / (ship.f_turn * (1.0 - ship.f_bleed))))
				brain.path_i = Steer.advance(brain.path, brain.path_i, p, reach)
				if brain.path_i < brain.path.size() - 1:
					waypoint = brain.path[brain.path_i]
		if ship.size_class >= Rules.SIZE_LARGE and FeatureRegistry.is_on_for(brain.profile.team, "ail_c4_flak"):
			waypoint = _round_narrow_gaps(ship, p, waypoint)
		if _unstick_t > 0.0:
			_unstick_t -= 1.0 / 60.0
			c.face_point = p + Vector2.from_angle(ship.rotation) * 400.0
			c.forward = (1.0 if tail_first(ship) else 0.0) if _unstick_brakes else -1.0
			c.strafe = brain.orbit
			c.boost = false
			return
		var wd := p.distance_to(waypoint)
		if waypoint.distance_to(_prog_wp) > 1.0:
			_prog_wp = waypoint
			_prog_best = wd
			_stuck_t = 0.0
		elif wd < _prog_best - 150.0:
			_prog_best = wd
			_stuck_t = 0.0
		elif p.distance_to(to) > arrive + 600.0:
			_stuck_t += 1.0 / 60.0
			if ship.f_brake_lag > 0.0 and ship.velocity.length() > LINE_STUCK_SPEED:
				_stuck_t = 0.0
			if _stuck_t > 4.0:
				_stuck_t = 0.0
				stall(ship, to)
		var dvec := waypoint - p
		var dist := dvec.length()
		if dist < 1.0:
			dist = 1.0
		var aim := dvec.angle()
		var err := absf(Util.ang_diff(ship.rotation, aim))
		var closing := ship.velocity.dot(dvec) / dist
		var rev := maxf(_least(ship, 40.0), ship.f_brake)
		var stop := closing * closing / (2.0 * rev) + maxf(closing, 0.0) * ship.f_brake_lag
		var left := p.distance_to(to) - arrive
		var fwd := 1.0 if err < 0.6 else (0.25 if err < 1.4 else 0.0)
		if waypoint == to:
			var way := -1.0 if ship.velocity.dot(Vector2.from_angle(ship.rotation)) < 0.0 else 1.0
			if left < stop * 1.15 and closing > 50.0:
				fwd = -1.0 * way
			elif left < 0.0:
				fwd = -0.6 * way if closing > 30.0 else 0.0
		var lat := ship.velocity.dot(Util.starboard_of(ship.rotation))
		c.face_point = waypoint if dist > 60.0 else p + Vector2.from_angle(ship.rotation) * 400.0
		c.forward = fwd
		c.strafe = clampf(lat / 120.0, -1.0, 1.0) if err < 0.5 else 0.0
		if ship.f_brake_lag > 0.0 and waypoint == to:
			last_fwd_tick = world.tick_count
			_guide_line(ship, dvec, dist, left, rev)
		elif ship.f_brake_lag > 0.0:
			last_fwd_tick = world.tick_count
			last_fwd_why = 6 if err >= 1.4 else 7
		var in_jungle := not world.map.in_open_lane(p)
		var by_itself := err < 0.2 and boost_room(ship, left, in_jungle, 2000.0)
		c.boost = by_itself and left > 3500.0
		if in_jungle and not tail_first(ship) and ship.velocity.length() > allowed(ship, 0.55 + 0.15 * brain.skill):
			c.forward = minf(c.forward, 0.0 if err < 0.4 else -0.4)
		if use_route and brain.path_i < brain.path.size() - 1:
			var after: Vector2 = brain.path[brain.path_i + 1]
			var v_in := (waypoint - p).normalized()
			var v_out := (after - waypoint).normalized()
			var turn := acos(clampf(v_in.dot(v_out), -1.0, 1.0))
			var to_jungle := not world.map.in_open_lane(after) and world.map.in_open_lane(waypoint)
			var to_lane := world.map.in_open_lane(after) and not world.map.in_open_lane(waypoint) and not world.map.in_open_lane(p)
			var gate_d := INF
			if world.map.in_open_lane(p):
				var acc := dist
				for k in range(brain.path_i, brain.path.size()):
					if k > brain.path_i:
						acc += brain.path[k - 1].distance_to(brain.path[k])
					if not world.map.in_open_lane(brain.path[k]):
						gate_d = acc
						break
			var v_cap := INF
			if turn > 0.7 or to_jungle or to_lane:
				v_cap = maxf(120.0, allowed(ship, 0.28 if (turn > 1.2 or to_jungle or to_lane) else 0.45))
				if _line_rules(ship) and not (to_jungle or to_lane):
					v_cap = line_corner_cap(ship, dist, (after - waypoint).length())
			if gate_d < 1000.0:
				v_cap = minf(v_cap, allowed(ship, 0.38))
			var v_now := ship.velocity.length()
			if v_now > v_cap:
				var cap_d := dist if (turn > 0.7 or to_jungle or to_lane) else maxf(0.0, gate_d - 800.0)
				var need := (v_now * v_now - v_cap * v_cap) / (2.0 * rev * 0.8) + v_now * ship.f_brake_lag
				if cap_d < need + 120.0 or gate_d < 800.0:
					if not tail_first(ship):
						c.forward = minf(c.forward, -0.8 if v_now > v_cap * 1.3 else 0.0)
					c.boost = false
					by_itself = false
		avoid_rocks(ship, may_replan)
		if _line_rules(ship):
			if p.distance_to(to) > LINE_GROUP_LONG:
				_hold_for_group(ship, p)
			else:
				_group_cap = INF
		if FeatureRegistry.active_for(world, ship.team, "siege_fix"):
			(world.features["siege_fix"] as SiegeFixFeature).throttle(ship)
		c.auto_ok = 15 if by_itself else 0


## A pilot's flight whose rock steering does nothing, so that what _fly_to() itself writes can be read.
class NoRocks:
	extends PilotFlight

	func _init(owner: PilotAI) -> void:
		super(owner)

	func avoid_rocks(_ship: Ship, _may_replan := false) -> void:
		pass


## The old _drift_wanted(), word for word.
class OldDrift:
	extends PilotCombat

	func _init(owner: PilotAI) -> void:
		super(owner)

	func _drift_wanted(ship: Ship, err: float, why: bool) -> bool:
		var brain := ai
		var now := brain.world.time
		var row: Dictionary = Handling.row(ship.hull_id)
		if float(row.get("drift_turn", 0.0)) <= 0.0:
			return false
		var seen := brain.target != null and brain.target.visible_to(ship.team)
		var able := seen and ship.can_boost and not ship.systems_off() and not ship.run_locked() and ship.energy.value > ShipFlight.DRIFT_MIN_ENERGY and ship.velocity.length() >= ShipFlight.drift_floor(ship)
		if _drift_from >= 0.0:
			var held := now - _drift_from
			return able and brain.target.get_instance_id() == _drift_for and held < drift_max_secs and (held < drift_min_secs or err >= drift_stop_err)
		if Squads.is_crew(brain.profile) or now < _drift_free or now < _drift_ask:
			return false
		if brain.skill < drift_mid_skill:
			_drift_ask = now + drift_slow_gap
		if not why or not able or ship.energy.value < float(row.get("drift_drain", 0.0)) + drift_reserve or _path_hot(ship):
			return false
		_drift_for = brain.target.get_instance_id()
		_drift_from = now
		return true


## A fight's hands that write down, at the drift question, whether the "how far off the nose" handed over is the old one.
class NosePeek:
	extends PilotCombat

	var asked := 0
	var in_break := 0
	var wrong := 0
	var first := ""

	func _init(owner: PilotAI) -> void:
		super(owner)

	func _drift_wanted(ship: Ship, err: float, why: bool) -> bool:
		var want := absf(Util.ang_diff(ship.rotation, (ship.controls.face_point - ship.global_position).angle()))
		asked += 1
		if ai.world.time < _break_until:
			in_break += 1
		if var_to_bytes(want) != var_to_bytes(err):
			wrong += 1
			if first == "":
				first = "handed %.9f, the old line says %.9f" % [err, want]
		return super(ship, err, why)


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	rng.seed = 1223
	Game.tunables["respawn_base"] = 0.0
	Game.tunables["respawn_per_minute"] = 0.0
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is OK, else "FAIL name: what". A script error ends a case early with "",
## which fails too.
func _case(case_name: String, what: String) -> void:
	ran.append(case_name)
	if what == OK_END:
		print("speed3_check: PASS %s" % case_name)
	else:
		failures += 1
		print("speed3_check: FAIL %s: %s" % [case_name, what if what != "" else "the case stopped before its end"])


## Play, stand the World still, run the cases, print the verdict and quit.
func _run() -> void:
	for i in WARM_TICKS:
		for p: PilotProfile in world.pilot_ai:
			(world.pilot_ai[p] as PilotAI).launched_at = world.time
		_fleet_in -= 1
		if _fleet_in <= 0:
			_fleet_in = 60
			FleetFill.apply(world)
		await get_tree().physics_frame
	world.set_physics_process(false)
	for lane: String in MapLayout.LANE_ORDER:
		_lines.append(MapLayout.lane_points(lane, 0))
	_case("c1_notes", _c1())
	var small := _launch_all(true)
	_case("a1_fly", _a1(small))
	_case("a2_fly_run", _a2(small))
	_case("a3_pods", _a3())
	_case("b1_travel", _b1())
	var rays := _rays()
	_case("b2_gate", _b2(rays))
	_case("b3_stall", _b3(rays))
	_case("d1_parts", _d1())
	_case("e1_drift", _e1())
	_case("e2_nose", _e2())
	for name_wanted in EXPECTED:
		if ran.count(name_wanted) != 1:
			failures += 1
			print("speed3_check: FAIL count: case %s ran %d times" % [name_wanted, ran.count(name_wanted)])
	print("speed3_check: %d checks, %d failures" % [ran.size(), failures])
	if failures == 0:
		print("speed3_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Launch a pilot ship of hull `hid` for `team` with no driver, at `at`.
func _launch(hid: String, at: Vector2, team := 1) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	if s != null:
		s.controller = null
		s.global_position = at
		s.velocity = Vector2.ZERO
	return s


## One ship of every small hull (`small`), else of every other hull.
func _launch_all(small: bool) -> Array:
	var out: Array = []
	var spot := _on_lane(0.5)
	for hid: String in Ships.HULLS:
		var s := _launch(hid, spot)
		if s != null and (s.is_small() and not s.f_line) == small:
			out.append(s)
	return out


## A point on a lane, `at` (0..1) of the way along it.
func _on_lane(at: float, lane := 0) -> Vector2:
	var line: PackedVector2Array = _lines[lane % _lines.size()]
	return Util.polyline_at(line, Util.polyline_length(line) * at)


## A vector of length `len_u` at angle `a`.
func _polar(len_u: float, a: float) -> Vector2:
	return Vector2(cos(a), sin(a)) * len_u


# --- a: the flight -----------------------------------------------------------------

## The old ShipFlight.fly(), word for word (a ship of the line never gets here).
func _old_fly(ship: Ship, dt: float) -> void:
	var c := ship.controls
	var run := ship.run_locked()
	var strafe := 0.0 if run else c.strafe
	var sp0 := ship.velocity.length()
	var speed_frac := minf(1.0, sp0 / ship.f_max) if ship.f_max > 0.0 else 0.0
	var drift := ShipFlight._drift_mul(ship, c, dt, run, sp0)
	ship.drifting = drift > 0.0
	if drift > 0.0:
		ship.drift_wait_t = ShipFlight.DRIFT_NO_BOOST
	var snap := Ship.SPECIAL_SNAP_TURN if (ship.special_t > 0.0 and String(ship.def.get("special", "")) == "snap") else 1.0
	var turn := ship.f_turn * snap * (drift if drift > 0.0 else 1.0) * (1.0 - ship.f_bleed * speed_frac)
	var to_face := c.face_point - ship.global_position
	var rot0 := ship.rotation
	var steer := 0.0
	if not run and to_face.length_squared() > 4.0:
		var diff := Util.ang_diff(ship.rotation, to_face.angle())
		steer = clampf(diff, -turn * dt, turn * dt)
		ship.rotation = Util.wrap_angle(ship.rotation + steer)
	if not run and ship.parts != null:
		var pull := ship.parts.pull_aside(ship.f_turn, maxf(c.forward, 0.0))
		if pull != 0.0:
			ship.rotation = Util.wrap_angle(ship.rotation + pull * dt)
	if ship.run_mount != null:
		ship.turned = absf(Util.wrap_angle(ship.rotation - rot0)) > RunFan.TURN_EPS
	var f := Vector2.from_angle(ship.rotation)
	var port := Util.port_of(ship.rotation)
	var asked := ShipFlight.boost_asked(ship, c, dt)
	ship.boosting = asked and ship.drift_wait_t <= 0.0005 and ship.can_boost and c.forward > 0.2 and ship.energy.value > 2.0 and not ship.systems_off()
	if ship.boosting and not ship.energy.spend(ship.f_boost_drain * dt):
		ship.boosting = false
	if asked and not ship.boosting:
		ship.straight_t = 0.0
	if drift <= 0.0:
		ship.drift_wait_t = maxf(0.0, ship.drift_wait_t - dt)
	var main := ship.f_accel * (ship.f_boost_mul if ship.boosting else 1.0)
	var cap := ship.f_max * (ship.f_boost_cap if ship.boosting else 1.0)
	var push := c.forward
	if ship.f_spool > 0.0:
		ship.throttle = minf(maxf(c.forward, 0.0), ship.throttle + dt / ship.f_spool)
		push = ship.throttle if c.forward > 0.0 else c.forward
	if drift > 0.0:
		push = 0.0
	var acc := Vector2.ZERO
	if push > 0.0:
		acc += f * main * push
	elif push < 0.0:
		acc += f * ship.f_reverse * push
	if sp0 >= cap and sp0 > 0.0:
		var along := acc.dot(ship.velocity) / sp0
		if along > 0.0:
			acc -= ship.velocity / sp0 * along
	acc += port * ship.f_strafe * strafe
	ship.velocity += acc * dt
	var sp := ship.velocity.length()
	if sp > cap and sp > 0.0:
		var pull := 1.0 - exp(-ship.f_cap_rate * dt)
		ship.velocity *= 1.0 + (cap / sp - 1.0) * pull
	if (c.assist or run) and absf(strafe) < 0.12 and not ship.boosting and drift == 0.0:
		var fspd := ship.velocity.dot(f)
		var lat := ship.velocity - f * fspd
		ship.velocity = f * fspd + lat * exp(-ship.f_assist * dt)
	ship.velocity *= exp(-0.018 * dt)
	if ship.f_turn_cost > 0.0 and drift == 0.0:
		var excess := maxf(0.0, absf(steer) / dt - ship.f_turn_free * ship.f_turn)
		if excess > 0.0:
			ship.velocity *= exp(-ship.f_turn_cost * excess * dt)
	ship.thrust_main = c.forward if c.forward > 0.05 else 0.0
	ship.thrust_port = strafe if strafe > 0.05 else 0.0
	ship.thrust_star = -strafe if strafe < -0.05 else 0.0


## Everything the flight reads that it also writes, and what a draw sets.
func _fly_state(s: Ship) -> Array:
	return [s.transform, s.velocity, s.boosting, s.straight_t, s.boost_rot, s.drift_wait_t, s.drifting, s.throttle, s.turned,
		s.thrust_main, s.thrust_port, s.thrust_star, s.energy.value, s.energy.spent]


func _fly_put(s: Ship, w: Array) -> void:
	s.transform = w[0]
	s.velocity = w[1]
	s.boosting = w[2]
	s.straight_t = w[3]
	s.boost_rot = w[4]
	s.drift_wait_t = w[5]
	s.drifting = w[6]
	s.throttle = w[7]
	s.turned = w[8]
	s.thrust_main = w[9]
	s.thrust_port = w[10]
	s.thrust_star = w[11]
	s.energy.value = w[12]
	s.energy.spent = w[13]


## Deal one state to `s`.
func _draw_fly(s: Ship) -> void:
	var c := s.controls
	var rot := rng.randf_range(-PI, PI)
	var at := _on_lane(rng.randf_range(0.1, 0.9), rng.randi() % 3)
	s.transform = Transform2D(rot, at)
	var kind := rng.randi() % 6
	var speed := s.f_max * rng.randf_range(0.0, 1.6) if kind != 1 else 0.0
	var off := rng.randf_range(-0.4, 0.4) if kind != 0 else rng.randf_range(-PI, PI)
	s.velocity = _polar(speed, rot + off)
	s.can_boost = rng.randf() < 0.85
	s.venting = rng.randf() < 0.08
	s.special_t = 1.0 if rng.randf() < 0.3 else 0.0
	s.drift_wait_t = [0.0, 0.0, 0.0, 0.3, 0.0004][rng.randi() % 5]
	s.straight_t = [0.0, 0.5, 1.49, 1.6][rng.randi() % 4]
	s.boost_rot = rot + rng.randf_range(-0.3, 0.3)
	s.throttle = rng.randf()
	s.turned = false
	s.boosting = rng.randf() < 0.3
	s.energy.value = [0.0, 1.0, 2.5, 0.34 * s.energy.max_value, s.energy.max_value, s.energy.max_value][rng.randi() % 6]
	c.forward = [1.0, 0.9, 0.5, 0.0, -1.0, 0.15, -0.15, rng.randf_range(-1.0, 1.0)][rng.randi() % 8]
	c.strafe = [0.0, 0.0, -0.0, 1.0, -1.0, rng.randf_range(-1.0, 1.0)][rng.randi() % 6]
	c.boost = rng.randf() < 0.25
	c.drift = rng.randf() < 0.3
	c.assist = rng.randf() < 0.8
	c.auto_ok = 15 if rng.randf() < 0.8 else 0
	var far := rng.randi() % 5
	c.face_point = s.global_position + _polar(0.7 if far == 0 else rng.randf_range(3.0, 900.0), rot + rng.randf_range(-PI, PI) * (1.0 if far < 3 else 0.02))
	# A straight run at top speed, so that the boost that starts by itself is asked for.
	if kind == 5:
		s.velocity = _polar(s.f_max, rot)
		s.boost_rot = rot
		c.forward = 1.0
		c.drift = false
		s.energy.value = s.energy.max_value
		s.drift_wait_t = 0.0
		s.venting = false
	if s.run_mount != null:
		s.run_mount.run.on = rng.randf() < 0.25


## "" when the old and the new flight give the same bytes for the state `s` holds now.
func _fly_both(s: Ship, seen: Dictionary) -> String:
	var was := _fly_state(s)
	_old_fly(s, DT)
	var old := _fly_state(s)
	_count_fly(s, seen)
	_fly_put(s, was)
	ShipFlight.fly(s, DT)
	var got := _fly_state(s)
	if var_to_bytes(got) != var_to_bytes(old):
		return "%s: new %s, old %s, from %s" % [s.hull_id, str(got), str(old), str(was)]
	return ""


## Count what a draw reached (read after the old flight).
func _count_fly(s: Ship, seen: Dictionary) -> void:
	var c := s.controls
	seen["drifted"] += 1 if s.drifting else 0
	seen["boosted"] += 1 if s.boosting else 0
	seen["by itself"] += 1 if s.boosting and not c.boost else 0
	seen["over cap"] += 1 if s.velocity.length() > s.f_max else 0
	seen["locked run"] += 1 if s.run_locked() else 0
	seen["lockout"] += 1 if s.systems_off() else 0
	seen["no strafe"] += 1 if c.strafe == 0.0 else 0
	seen["strafed"] += 1 if c.strafe != 0.0 else 0


func _fly_seen() -> Dictionary:
	return {"drifted": 0, "boosted": 0, "by itself": 0, "over cap": 0, "locked run": 0, "lockout": 0, "no strafe": 0, "strafed": 0}


func _a1(small: Array) -> String:
	var seen := _fly_seen()
	for s: Ship in small:
		for n in FLY_DRAWS:
			_draw_fly(s)
			var bad := _fly_both(s, seen)
			if bad != "":
				return "draw %d, %s" % [n, bad]
	print("speed3_check: INFO a1 hulls %d, %s" % [small.size(), str(seen)])
	if small.size() < 5 or not seen.values().all(func(n: int) -> bool: return n >= 20):
		return "the draws did not reach every arm: %s" % str(seen)
	return OK_END


## 300 ticks in a row with move(), for the old and the new flight each on its own fresh ship (a bump hurts, and the hurt is not
## put back).
func _a2(small: Array) -> String:
	var bumps := 0
	var k := 0
	for like: Ship in small:
		var at := _on_lane(0.2 + 0.07 * float(k), k % 3)
		k += 1
		var runs: Array = []
		for use_old in [true, false]:
			var s := _launch(like.hull_id, at)
			var dice := RandomNumberGenerator.new()
			dice.seed = 77 + k
			s.transform = Transform2D(dice.randf_range(-PI, PI), at)
			s.velocity = _polar(s.f_max * 0.8, s.rotation)
			var rows: Array = []
			var c := s.controls
			for tick in 300:
				if tick % 20 == 0:
					c.forward = [1.0, 1.0, 0.0, -1.0, 0.95][dice.randi() % 5]
					c.strafe = [0.0, 0.0, 1.0, -0.6][dice.randi() % 4]
					c.boost = dice.randf() < 0.3
					c.drift = dice.randf() < 0.25
					c.face_point = s.global_position + _polar(600.0, dice.randf_range(-PI, PI) if dice.randf() < 0.5 else s.rotation)
				c.auto_ok = 15
				s.energy.value = minf(s.energy.max_value, s.energy.value + 0.5)
				if use_old:
					_old_fly(s, DT)
				else:
					ShipFlight.fly(s, DT)
				ShipFlight.move(s)
				bumps += s.get_slide_collision_count()
				rows.append(var_to_bytes([_fly_state(s), s.hull, s.collide_cd]))
				if not s.alive:
					break
			runs.append(rows)
			s.collision_layer = 0
			s.visible = false
		if runs[0] != runs[1]:
			var first := 0
			while first < mini(runs[0].size(), runs[1].size()) and runs[0][first] == runs[1][first]:
				first += 1
			return "%s: the runs part at tick %d" % [like.hull_id, first]
	print("speed3_check: INFO a2 hulls %d, bumps %d" % [small.size(), bumps])
	return OK_END


## Big hulls flown by the small craft's flight (as with --big-hull-flight=0), with a pod broken: the pull aside.
func _a3() -> String:
	var seen := _fly_seen()
	var pulled := 0
	var hulls := 0
	for s: Ship in _launch_all(false):
		if s.parts == null or s.parts.pod_l < 0 or s.parts.pod_r < 0:
			continue
		hulls += 1
		s.f_line = false
		for n in 600:
			_draw_fly(s)
			var which := n % 3
			for side in [s.parts.pod_l, s.parts.pod_r]:
				s.parts.offline[side] = 0
				s.parts.hp[side] = int((s.parts.rows[side] as Dictionary)["hp_max"])
			if which < 2:
				var broken: int = s.parts.pod_l if which == 0 else s.parts.pod_r
				s.parts.offline[broken] = 1
				s.parts.hp[broken] = 0
			if s.parts.pull_aside(s.f_turn, maxf(s.controls.forward, 0.0)) != 0.0:
				pulled += 1
			var bad := _fly_both(s, seen)
			if bad != "":
				return "draw %d, %s" % [n, bad]
	print("speed3_check: INFO a3 hulls %d, pulled %d" % [hulls, pulled])
	if pulled < 50:
		return "only %d draws pulled aside (hulls with two pods %d)" % [pulled, hulls]
	return OK_END


# --- b: travel ---------------------------------------------------------------------

## What travel() leaves behind.
func _travel_state(ship: Ship, brain: PilotAI, flight: PilotFlight) -> Array:
	var c := ship.controls
	return [c.forward, c.strafe, c.face_point, c.aim_point, c.boost, c.auto_ok, brain.path, brain.path_i, brain.path_goal,
		flight._stuck_t, flight._prog_best, flight._prog_wp, flight._unstick_t, flight.last_fwd_why, flight._replan_t, flight._line_t]


## A brain for `ship` with no controller of its own.
func _brain_for(ship: Ship) -> PilotAI:
	var brain := PilotAI.new(world, ship.profile)
	brain.skill = 0.7
	return brain


## Play one drawn trip with `flight` and return what each call left.
func _trip(ship: Ship, brain: PilotAI, flight: PilotFlight, d: Dictionary) -> Array:
	var c := ship.controls
	brain.path = PackedVector2Array()
	brain.path_i = 0
	brain.path_goal = Vector2.INF
	brain.orbit = d["orbit"]
	brain.flight = flight
	c.forward = 0.0
	c.strafe = 0.0
	c.boost = false
	c.face_point = Vector2.ZERO
	c.aim_point = Vector2.ZERO
	ship.energy.value = ship.energy.max_value * float(d["energy"])
	ship.global_position = d["p"]
	ship.rotation = d["rot"]
	ship.velocity = d["vel"]
	var to: Vector2 = d["to"]
	flight._unstick_t = d["unstick"]
	flight._unstick_brakes = d["brakes"]
	var rows: Array = []
	for k in CALLS:
		seed(int(d["seed"]) + k)
		flight.travel(ship, to, d["arrive"])
		rows.append(var_to_bytes(_travel_state(ship, brain, flight)))
		# The ship is set on toward where it was told to look.
		var step: Vector2 = c.face_point - ship.global_position
		ship.global_position += step.limit_length(float((d["steps"] as Array)[k]))
		ship.rotation = step.angle() + float((d["turns"] as Array)[k])
		ship.velocity = _polar(float(d["speed"]), ship.rotation + float(d["back"]))
	return rows


func _b1() -> String:
	var ships: Array = []
	for hid: String in ["fighter", "bomber", "scout", "corvette", "destroyer"]:
		if Ships.HULLS.has(hid):
			var s := _launch(hid, _on_lane(0.3))
			if s != null:
				ships.append(s)
	var seen := {"routes": 0, "straight": 0, "from jungle": 0, "braked": 0, "line": 0, "tail first": 0, "backing off": 0}
	for n in TRIPS:
		var ship: Ship = ships[n % ships.size()]
		var brain := _brain_for(ship)
		var p := _on_lane(rng.randf_range(0.05, 0.95), rng.randi() % 3) + _polar(rng.randf_range(0.0, 250.0), rng.randf_range(-PI, PI))
		# Every fourth trip starts off the open lanes, anywhere on the map.
		if n % 4 == 3:
			for attempt in 200:
				p = Vector2(rng.randf_range(0.0, MapLayout.W), rng.randf_range(0.0, MapLayout.H))
				if not world.map.in_open_lane(p):
					break
		var to := p + _polar(rng.randf_range(100.0, 2000.0), rng.randf_range(-PI, PI))
		if n % 3 != 0:
			to = _on_lane(rng.randf_range(0.05, 0.95), rng.randi() % 3) + _polar(rng.randf_range(0.0, 1200.0), rng.randf_range(-PI, PI))
		var rot := (to - p).angle() + rng.randf_range(-1.0, 1.0)
		var speed := ship.f_max * rng.randf_range(0.0, 1.8)
		var steps: Array = []
		var turns: Array = []
		for k in CALLS:
			steps.append(rng.randf_range(0.0, 500.0))
			turns.append(rng.randf_range(-0.5, 0.5))
		# Some trips slide tail first all along, and some are a stalled ship's back-off, braking or reversing. No draw of
		# the dice: 7 and 11 are prime to the other rules of the trips.
		var back := PI if n % 7 >= 4 else 0.0
		var stalled := n % 11 < 2
		var d := {"p": p, "to": to, "rot": rot, "speed": speed, "vel": _polar(speed, rot + back + rng.randf_range(-0.3, 0.3)),
			"arrive": rng.randf_range(80.0, 400.0), "steps": steps, "turns": turns, "orbit": 1.0 if rng.randf() < 0.5 else -1.0,
			"energy": rng.randf(), "seed": 5000 + n * 10, "back": back, "unstick": 1.0 if stalled else 0.0, "brakes": n % 11 == 0}
		seen["tail first"] += 1 if back != 0.0 else 0
		seen["backing off"] += 1 if stalled else 0
		var old := _trip(ship, brain, OldFlight.new(brain), d)
		if not brain.path.is_empty():
			seen["routes"] += 1
		else:
			seen["straight"] += 1
		seen["from jungle"] += 0 if world.map.in_open_lane(p) else 1
		seen["braked"] += 1 if ship.controls.forward <= 0.0 else 0
		seen["line"] += 1 if ship.f_brake_lag > 0.0 else 0
		var got := _trip(ship, brain, PilotFlight.new(brain), d)
		for k in CALLS:
			if got[k] != old[k]:
				return "trip %d call %d (%s): new %s, old %s" % [n, k, ship.hull_id, str(bytes_to_var(got[k])), str(bytes_to_var(old[k]))]
	print("speed3_check: INFO b1 trips %d, %s" % [TRIPS, str(seen)])
	if not seen.values().all(func(v: int) -> bool: return v >= 20):
		return "the trips did not reach every arm: %s" % str(seen)
	return OK_END


## Straight runs that stay on an open lane for at least 1,150 and then enter the jungle: {"dir", "j"} with j the first
## jungle point.
func _rays() -> Array:
	var out: Array = []
	var dice := RandomNumberGenerator.new()
	dice.seed = 9
	for attempt in 4000:
		if out.size() >= 8:
			break
		var p := _on_lane(dice.randf_range(0.1, 0.9), dice.randi() % 3)
		var dir := _polar(1.0, dice.randf_range(-PI, PI))
		if not world.map.in_open_lane(p):
			continue
		var far := 0.0
		while far < 4000.0 and world.map.in_open_lane(p + dir * far):
			far += 10.0
		if far < 1160.0 or far >= 4000.0:
			continue
		var lo := far - 10.0
		var hi := far
		for i in 24:
			var mid := (lo + hi) * 0.5
			if world.map.in_open_lane(p + dir * mid):
				lo = mid
			else:
				hi = mid
		var j := p + dir * (hi + 0.02)
		if not world.map.in_open_lane(j):
			out.append({"dir": dir, "j": j})
	print("speed3_check: INFO rays %d" % out.size())
	return out


## One call on a hand-made route whose first jungle point lies `far` from the ship; `prime` sets the flight up first, and
## `tail` turns the ship round, so that it slides tail first.
func _route_call(ship: Ship, brain: PilotAI, flight: PilotFlight, ray: Dictionary, far: float, share: float, prime: bool, tail := false) -> PackedByteArray:
	var dir: Vector2 = ray["dir"]
	var j: Vector2 = ray["j"]
	var p := j - dir * far
	var to := p + dir * 3000.0
	var c := ship.controls
	c.forward = 0.0
	c.strafe = 0.0
	c.boost = false
	c.face_point = Vector2.ZERO
	c.aim_point = Vector2.ZERO
	brain.flight = flight
	brain.path = PackedVector2Array([p + dir * 400.0, p + dir * 600.0, j])
	brain.path_i = 0
	brain.path_goal = to
	ship.global_position = p
	ship.rotation = dir.angle() + (PI if tail else 0.0)
	ship.velocity = dir * ship.f_max * share
	ship.energy.value = ship.energy.max_value
	if prime:
		flight._prog_wp = brain.path[0]
		flight._prog_best = 400.0
		flight._stuck_t = 3.999
	seed(31)
	flight.travel(ship, to, 200.0)
	return var_to_bytes(_travel_state(ship, brain, flight))


## Jungle points just inside and outside the two distances that matter to the walk (800 and 1,000).
func _b2(rays: Array) -> String:
	if rays.is_empty():
		return "no straight lane run into the jungle was found"
	var calls := 0
	var braked := 0
	for hid: String in ["fighter", "bomber", "destroyer"]:
		var ship := _launch(hid, _on_lane(0.3))
		var brain := _brain_for(ship)
		for ray: Dictionary in rays:
			for far: float in [700.0, 799.9, 800.0, 999.9, 1000.0, 1000.1]:
				for share: float in [0.3, 0.6, 0.9, 1.2, 1.5]:
					for tail: bool in [false, true]:
						var old := _route_call(ship, brain, OldFlight.new(brain), ray, far, share, false, tail)
						braked += 1 if ship.controls.forward <= 0.0 else 0
						var got := _route_call(ship, brain, PilotFlight.new(brain), ray, far, share, false, tail)
						calls += 1
						if got != old:
							return "%s, jungle at %.1f, speed %.1f, tail first %s: new %s, old %s" % [hid, far, share, tail, str(bytes_to_var(got)), str(bytes_to_var(old))]
	print("speed3_check: INFO b2 calls %d, braked %d" % [calls, braked])
	if braked < 50:
		return "only %d of %d calls braked" % [braked, calls]
	return OK_END


## A route that the stuck timer empties in this very call.
func _b3(rays: Array) -> String:
	if rays.is_empty():
		return "no straight lane run into the jungle was found"
	var emptied := 0
	var calls := 0
	for hid: String in ["fighter", "bomber"]:
		var ship := _launch(hid, _on_lane(0.3))
		var brain := _brain_for(ship)
		for ray: Dictionary in rays:
			for share: float in [0.6, 1.2, 1.5]:
				var old := _route_call(ship, brain, OldFlight.new(brain), ray, 900.0, share, true)
				emptied += 1 if brain.path.is_empty() else 0
				var got := _route_call(ship, brain, PilotFlight.new(brain), ray, 900.0, share, true)
				calls += 1
				if got != old:
					return "%s, speed %.1f: new %s, old %s" % [hid, share, str(bytes_to_var(got)), str(bytes_to_var(old))]
	print("speed3_check: INFO b3 calls %d, route emptied %d" % [calls, emptied])
	if emptied < 10:
		return "only %d of %d calls emptied the route" % [emptied, calls]
	return OK_END


# --- c: the squadron's notes ---------------------------------------------------------

## The old SquadEngine.drive(), word for word.
func _old_drive(ship: Ship, wanted: Vector2, closing: bool) -> void:
	var sticks := SquadEngine.stick_values(wanted, ship.velocity, ship.rotation)
	var forward := sticks.x
	if closing:
		var nose := Vector2.from_angle(ship.rotation)
		var along := wanted.dot(nose)
		if along > ship.f_max and ship.velocity.dot(nose) <= along * SquadEngine.PUSH_SLACK:
			forward = 1.0
	ship.controls.forward = forward
	ship.controls.strafe = sticks.y


## The old SquadronBrain._fly_to() by the velocity rule, word for word. Returns [closing, the led unit is dead].
func _old_fly_to(ai: SquadronBrain, ship: Ship, slot: Vector2) -> Array:
	var c := ship.controls
	var p := ship.global_position
	var d := p.distance_to(slot)
	ai.route_goal = Vector2.INF
	if ai.path_goal != Vector2.INF:
		ai.path = PackedVector2Array()
		ai.path_goal = Vector2.INF
	var vel := ai._place_velocity()
	var brake := minf(ship.f_reverse, ship.f_strafe)
	if brake <= 0.0:
		brake = ship.f_accel
	var close := (slot - p) * SquadEngine.SLOT_PULL
	close = close.limit_length(sqrt(2.0 * SquadronBrain.BRAKE_SHARE * brake * d))
	var closing := false
	var dead_led := false
	if ship.can_boost and not ship.slip and not ai.jungle:
		var e := ai.sq.engine
		var mode := str(e.get("mode", "idle"))
		var first := ai._me_uid == int(e.get("guide", -1))
		var follows := mode == "escort" or not (first or bool(e.get("anchored", false)) or mode == "stop" or mode == "attack")
		var led: Variant = world.by_uid.get(int(e.get("charge" if mode == "escort" else "guide", -1))) if follows else null
		var far := mode == "move" and first and d > SquadEngine.MOVE_BOOST_DIST
		dead_led = is_instance_valid(led) and not (led as Unit).alive
		closing = SquadEngine.closes_up(ship, led, d, ai.spacing_s, true, far) and world.map.in_open_lane(p) and world.map.in_open_lane(slot)
	var wanted := (vel + close).limit_length(ship.f_max * (ship.f_boost_cap if closing else 1.0))
	_old_drive(ship, wanted, closing)
	if wanted.length() > 20.0:
		c.face_point = p + wanted.normalized() * 400.0
	else:
		c.face_point = p + Vector2.from_angle(ai._place_heading()) * 400.0
	c.aim_point = c.face_point
	c.boost = (closing or (SquadEngine.may_boost(d, ai.spacing_s, true, true) and not ai.jungle and ship.can_boost and world.map.in_open_lane(p) and world.map.in_open_lane(slot))) and ship.energy.fraction() > WingmanAI.BOOST_ENERGY
	ai.flight.avoid_rocks(ship)
	return [closing, closing and dead_led]


func _sticks(ai: SquadronBrain, c: ShipControls) -> PackedByteArray:
	return var_to_bytes([c.forward, c.strafe, c.face_point, c.aim_point, c.boost, c.auto_ok, ai.route_goal, ai.path, ai.path_goal])


func _c1() -> String:
	var all: Array = world.ships.filter(func(s: Ship) -> bool: return s.alive and s.controller is SquadronBrain)
	var seen := {"asked": 0, "closing": 0, "dead led closing": 0, "key": 0, "escort": 0, "freed": 0, "freed charge": 0}
	var bad := ""
	var gone := Node2D.new()
	var freed: Variant = gone
	gone.free()
	for i in mini(all.size(), 24):
		var s: Ship = all[i]
		var ai := s.controller as SquadronBrain
		var other: Ship = all[(i + 1) % all.size()]
		var keep_engine: Dictionary = ai.sq.engine.duplicate()
		var keep := [ai.flight, ai.jungle, ai.spacing_s, ai.rock_between, ai.route_goal, ai.path, ai.path_goal]
		var other_keep := [other.alive, other.boosting]
		ai.flight = NoRocks.new(ai)
		ai.jungle = false
		ai.rock_between = false
		for mode: String in ["move", "escort", "hold", "attack", "defend", "push", "stop", "retreat", "idle"]:
			for guide: String in ["other", "self", "dead", "freed", "missing", "freed charge"]:
				for n in 4:
					var line: PackedVector2Array = _lines[n % 3]
					var run := Util.polyline_length(line)
					var at := rng.randf_range(0.2, 0.7) * run
					var p := Util.polyline_at(line, at)
					ai.spacing_s = rng.randf_range(80.0, 200.0)
					var slot := Util.polyline_at(line, at + 3.0 * ai.spacing_s)
					s.global_position = p
					s.rotation = (slot - p).angle() + rng.randf_range(-1.0, 1.0)
					s.velocity = _polar(s.f_max * rng.randf_range(0.0, 1.4), rng.randf_range(-PI, PI))
					other.velocity = _polar(other.f_max * rng.randf(), rng.randf_range(-PI, PI))
					other.alive = guide != "dead"
					other.boosting = rng.randf() < 0.5
					s.can_boost = n != 3
					s.slip = false
					s.energy.value = s.energy.max_value
					var e: Dictionary = ai.sq.engine
					e["mode"] = mode
					e["guide"] = {"other": other.uid, "self": s.uid, "dead": other.uid, "freed": 999998, "missing": 999999, "freed charge": other.uid}[guide]
					e["anchored"] = n == 2
					if n == 1:
						e.erase("charge")
					else:
						e["charge"] = other.uid
					if guide == "freed":
						world.by_uid[999998] = freed
						if mode == "escort":
							e["charge"] = other.uid
					# An escort's charge that was freed and is still listed.
					if guide == "freed charge":
						world.by_uid[999998] = freed
						e["charge"] = 999998
					var c := s.controls
					c.forward = 0.0
					c.strafe = 0.0
					c.face_point = Vector2.ZERO
					c.aim_point = Vector2.ZERO
					c.auto_ok = 15
					ai.route_goal = Vector2.ONE
					ai.path = PackedVector2Array([p])
					ai.path_goal = p
					var want := _old_fly_to(ai, s, slot)
					var old := _sticks(ai, c)
					c.forward = 0.3
					c.strafe = 0.3
					c.boost = not c.boost
					c.face_point = Vector2.ZERO
					c.aim_point = Vector2.ZERO
					c.auto_ok = 15
					ai.route_goal = Vector2.ONE
					ai.path = PackedVector2Array([p])
					ai.path_goal = p
					ai._fly_to(s, slot)
					var got := _sticks(ai, c)
					seen["asked"] += 1
					seen["closing"] += 1 if want[0] else 0
					seen["dead led closing"] += 1 if want[1] else 0
					seen["key"] += 1 if c.boost else 0
					seen["escort"] += 1 if mode == "escort" else 0
					seen["freed"] += 1 if guide == "freed" else 0
					seen["freed charge"] += 1 if guide == "freed charge" and mode == "escort" else 0
					world.by_uid.erase(999998)
					if got != old and bad == "":
						bad = "%s, mode %s, guide %s, n %d: new %s, old %s" % [s.hull_id, mode, guide, n, str(bytes_to_var(got)), str(bytes_to_var(old))]
		ai.flight = keep[0]
		ai.jungle = keep[1]
		ai.spacing_s = keep[2]
		ai.rock_between = keep[3]
		ai.route_goal = keep[4]
		ai.path = keep[5]
		ai.path_goal = keep[6]
		other.alive = other_keep[0]
		other.boosting = other_keep[1]
		ai.sq.engine.clear()
		ai.sq.engine.merge(keep_engine)
	print("speed3_check: INFO c1 ships %d, %s" % [mini(all.size(), 24), str(seen)])
	if bad != "":
		return bad
	if not seen.values().all(func(n: int) -> bool: return n >= 20):
		return "the notes did not reach every arm: %s" % str(seen)
	return OK_END


# --- d: the parts --------------------------------------------------------------------

## The old ShipSystems.tick(), word for word.
func _old_parts_tick(s: ShipSystems, own_hands: bool) -> bool:
	s.tick_n += 1
	var back := false
	for i in s.rows.size():
		if s.offline[i] == 0:
			continue
		if not own_hands:
			if s.climb_held.is_empty():
				s.climb_held.resize(s.rows.size())
				s.climb_held.fill(0)
			s.climb_held[i] += 1
			continue
		var k := s.tick_n - s.since[i] - (0 if s.climb_held.is_empty() else s.climb_held[i]) - ShipParts.DELAY_TICKS
		if k <= 0:
			continue
		var row: Dictionary = s.rows[i]
		var climb := int(row["climb"])
		var top := int(row["hp_max"]) * ShipParts.CLIMB_PCT / 100
		if k >= climb:
			s.hp[i] = maxi(s.hp[i], top)
			s.offline[i] = 0
			back = true
			if int(row["cls"]) != ShipParts.CLASS_COCKPIT:
				s.dirty = true
		else:
			s.hp[i] = maxi(s.hp[i], int(row["hp_max"]) * ShipParts.CLIMB_PCT * k / (100 * climb))
	return back


func _parts_state(s: ShipSystems, back: bool) -> PackedByteArray:
	return var_to_bytes([s.hp, s.offline, s.since, s.climb_held, s.tick_n, s.dirty, back])


## Knock part `i` out as if it had gone `ago` ticks ago (so that some come back within the case).
func _knock(s: ShipSystems, i: int, ago: int) -> void:
	s.hp[i] = 0
	s.offline[i] = 1
	s.since[i] = s.tick_n - ago
	if not s.climb_held.is_empty():
		s.climb_held[i] = 0


func _d1() -> String:
	var seen := {"ticks": 0, "all online": 0, "all offline, no hands": 0, "came back": 0}
	var hulls := 0
	for hid: String in Ships.HULLS:
		var ship := _launch(hid, _on_lane(0.3))
		if ship == null or ship.armour == null:
			continue
		var rows: Array = ShipParts.build(hid, ship.armour, ShipParts.PART_R_LIGHT, true, [])
		if rows.is_empty():
			continue
		hulls += 1
		var a := ShipSystems.make(rows)
		var b := ShipSystems.make(rows)
		var hands := true
		for tick in PART_TICKS:
			var all_off := tick % 500 == 250
			if all_off:
				for i in rows.size():
					var ago := rng.randi_range(0, 2500)
					_knock(a, i, ago)
					_knock(b, i, ago)
			elif rng.randf() < 0.004:
				var i := rng.randi() % rows.size()
				var ago := rng.randi_range(0, 2500)
				_knock(a, i, ago)
				_knock(b, i, ago)
			if rng.randf() < 0.01:
				hands = not hands
			var own := hands and not all_off
			if a.offline.count(0) == a.offline.size():
				seen["all online"] += 1
			if a.offline.count(1) == a.offline.size() and not own:
				seen["all offline, no hands"] += 1
			var old := _old_parts_tick(a, own)
			var got := b.tick(own)
			seen["ticks"] += 1
			seen["came back"] += 1 if old else 0
			if _parts_state(a, old) != _parts_state(b, got):
				return "%s tick %d (hands %s): new %s, old %s" % [hid, tick, str(own), str(bytes_to_var(_parts_state(b, got))), str(bytes_to_var(_parts_state(a, old)))]
	print("speed3_check: INFO d1 hulls %d, %s" % [hulls, str(seen)])
	if hulls < 2 or not seen.values().all(func(n: int) -> bool: return n >= 8):
		return "the parts did not reach every arm: hulls %d, %s" % [hulls, str(seen)]
	return OK_END


# --- e: the drift question -----------------------------------------------------------

func _e1() -> String:
	var ship := _launch("fighter", _on_lane(0.4))
	var foe := _launch("fighter", _on_lane(0.45), 0)
	var brain := _brain_for(ship)
	brain.flight = PilotFlight.new(brain)
	var seen := {"yes": 0, "no": 0, "running": 0, "out of sight": 0, "crew": 0, "booked": 0}
	var slot := ship.profile.slot
	var bad := ""
	for n in DRIFT_DRAWS:
		var now := world.time
		var crew := rng.randf() < 0.2
		# (Squads.is_crew() reads the slot; a late launch of this check can have one in the crews' range.)
		ship.profile.slot = Squads.CREW_SLOT_YARD if crew else 1
		brain.skill = rng.randf()
		brain.target = foe if rng.randf() < 0.95 else null
		var running := rng.randf() < 0.3 and brain.target != null
		foe.visible_mask = (1 << ship.team) if rng.randf() < 0.75 else 0
		ship.can_boost = rng.randf() < 0.9
		ship.venting = rng.randf() < 0.1
		ship.energy.value = ship.energy.max_value * ([1.0, 1.0, 0.005, rng.randf()][rng.randi() % 4] as float)
		ship.velocity = _polar(ShipFlight.drift_floor(ship) * rng.randf_range(0.6, 1.6), rng.randf_range(-PI, PI))
		var err := rng.randf_range(0.0, PI)
		var why := rng.randf() < 0.7
		var from := now - rng.randf_range(0.0, 3.0) if running else -1.0
		var ask := now + (rng.randf_range(0.0, 2.0) if rng.randf() < 0.15 else -1.0)
		var held_off := now + (rng.randf_range(0.0, 2.0) if rng.randf() < 0.15 else -1.0)
		var of := foe.get_instance_id() if rng.randf() < 0.9 else ship.get_instance_id()
		var results: Array = []
		for hands: PilotCombat in [OldDrift.new(brain), PilotCombat.new(brain)]:
			hands._drift_from = from
			hands._drift_ask = ask
			hands._drift_free = held_off
			hands._drift_for = of
			var said := hands._drift_wanted(ship, err, why)
			results.append(var_to_bytes([said, hands._drift_from, hands._drift_ask, hands._drift_for]))
		var first: Array = bytes_to_var(results[0])
		seen["yes" if first[0] else "no"] += 1
		seen["running"] += 1 if running else 0
		seen["out of sight"] += 1 if foe.visible_mask == 0 else 0
		seen["crew"] += 1 if crew else 0
		seen["booked"] += 1 if first[2] != ask else 0
		if results[0] != results[1]:
			bad = "draw %d: new %s, old %s" % [n, str(bytes_to_var(results[1])), str(first)]
			break
	ship.profile.slot = slot
	print("speed3_check: INFO e1 %s" % str(seen))
	if bad != "":
		return bad
	if not seen.values().all(func(n: int) -> bool: return n >= 50):
		return "the draws did not reach every arm: %s" % str(seen)
	return OK_END


## The dogfight arm's "how far off the nose" at the drift question, outside a break and inside one, and, outside a break,
## what the arm asks of the ship by the old lines: the sticks (a beam keeps farther off), the trigger (a beam fires
## farther off the nose) and the special (the snap and the ping). A Fighter, a Lance (the beam) and a Scout (the ping); a
## ship of medium size or more leaves fight() before these lines.
func _e2() -> String:
	# "beam keeps off": draws so near that a beam backs off and no other gun would.
	var seen := {"sticks": 0, "beam keeps off": 0, "fire": 0, "snap": 0, "ping": 0}
	var wrong := ""
	var asked := 0
	var in_break := 0
	for hid: String in ["fighter", "lance", "scout"]:
		var ship := _launch(hid, _on_lane(0.4))
		var foe := _launch("fighter", _on_lane(0.45), 0)
		var brain := _brain_for(ship)
		brain.flight = NoRocks.new(brain)
		var peek := NosePeek.new(brain)
		brain.combat = peek
		var beam := Ships.has_role(hid, "beam")
		var special_name := String(ship.def.get("special", ""))
		for n in 1500:
			var p := _on_lane(rng.randf_range(0.1, 0.9), rng.randi() % 3)
			ship.global_position = p
			var to_foe := rng.randf_range(-PI, PI)
			ship.rotation = to_foe + rng.randf_range(-0.3, 0.3) if n % 2 == 0 else rng.randf_range(-PI, PI)
			ship.velocity = _polar(ship.f_max * rng.randf(), ship.rotation)
			foe.global_position = p + _polar(rng.randf_range(60.0, 1200.0 if n % 4 == 1 else 500.0), to_foe)
			foe.rotation = rng.randf_range(-PI, PI)
			foe.velocity = Vector2.ZERO
			foe.visible_mask = 1 << ship.team
			brain.target = foe
			brain.flight.hidden_t = 0.0
			var breaking := n % 3 == 0
			peek._break_until = world.time + (1.0 if breaking else -1.0)
			peek._break_cool_until = world.time + 100.0
			peek._break_side = 1.0 if n % 2 == 0 else -1.0
			peek._drift_from = -1.0
			# No drift starts, so the sticks stay as the arm set them.
			peek._drift_free = world.time + 100.0
			var c := ship.controls
			c.drift = false
			c.fire = false
			c.special = false
			c.boost = false
			var before := peek.asked
			peek.fight(ship)
			if breaking or peek.asked == before or wrong != "":
				continue
			var reach: float = ship.mounts[0].reach * ship.range_mult
			var d := ship.global_position.distance_to(foe.global_position)
			var ang_err := absf(Util.ang_diff(ship.rotation, (c.face_point - ship.global_position).angle()))
			var forward := 0.3
			var strafe := brain.orbit * 0.8
			if d > reach * 0.9:
				forward = 1.0
				strafe = 0.0
			elif d < reach * (0.6 if beam else 0.55) * 0.6:
				forward = -0.5
				strafe = brain.orbit
			var want: Array = [forward, strafe]
			var got: Array = [c.forward, c.strafe]
			seen["sticks"] += 1
			seen["beam keeps off"] += 1 if beam and d >= reach * 0.55 * 0.6 and d < reach * 0.6 * 0.6 else 0
			# (A bolt gun presses by its own rule, which this change does not touch; the Lance's gun is one.)
			if PilotCombat.bolt_main(ship) == null and brain.flight.hidden_t <= 0.0:
				var line := 0.2 if beam else 0.16
				want.append(d < reach + foe.hit_radius() and ang_err < line)
				got.append(c.fire)
				seen["fire"] += 1 if c.fire else 0
			if special_name == "snap" and ang_err > peek.snap_off_nose and d < 600.0:
				want.append(ship.special_ready())
				got.append(c.special)
				seen["snap"] += 1
			if special_name == "ping":
				want.append(ship.special_ready() and d < 1500.0)
				got.append(c.special)
				seen["ping"] += 1
			if var_to_bytes(want) != var_to_bytes(got):
				wrong = "%s draw %d (off the nose %.3f, %.0f away): got %s, the old lines say %s" % [hid, n, ang_err, d, str(got), str(want)]
		if peek.wrong > 0 and wrong == "":
			wrong = "%s, %d of %d: %s" % [hid, peek.wrong, peek.asked, peek.first]
		asked += peek.asked
		in_break += peek.in_break
	print("speed3_check: INFO e2 asked %d, in a break %d, %s" % [asked, in_break, str(seen)])
	if wrong != "":
		return wrong
	if asked < 900 or in_break < 150 or not seen.values().all(func(n: int) -> bool: return n >= 8):
		return "the fights did not reach every arm: asked %d, in a break %d, %s" % [asked, in_break, str(seen)]
	return OK_END

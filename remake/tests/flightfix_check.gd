extends Node
## WHAT THIS IS: the check of the flight fix: the ships grip in the right order (a small ship lines its movement up with its nose
## sooner than a heavy one) and a computer's ship of the line asks no sideways push while it is not braking (the push turned the
## nose at the stern and switched the ship's grip off, so captains flew their trips slower and circled their places).
##
## HOW IT WORKS: setup() stops the world's own physics step and then steps the whole world by hand, one fixed tick at a time, on
## an open straight run from the home mothership toward the enemy's, with every rock, turret and bay taken out. Each case launches
## its own ship and takes it away when it is done. The trips (r1, r2a, r2b) keep a computer's controller on the ship (so
## Ship.flown_by_computer is true) and run world ticks; the cases by hand (g1 to p4) set the sticks and step the ship with
## ShipFlight.fly(); t1 is a measure of the three Bombers' torpedo runs. Each
## case prints "flightfix_check: PASS <label>" or "flightfix_check: FAIL <label>: <what>", the measured seconds on lines that
## start "flightfix_check: TIME", then "flightfix_check: <n> checks, <k> failures" and, only when k is 0,
## "flightfix_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=flightfix_check
##
## WHO USES IT: main.gd loads it for --test=flightfix_check. It changes only a match that is thrown away.

## One world tick (seconds).
const DT := 1.0 / 60.0
## How far from the home mothership's centre the run starts (world units): inside the base clearing.
const SPOT_OFFSET := 3800.0
## Every hull's grip ("assist" in Handling.TABLE), written out: the lighter hull the grippier one, in each of the two groups.
const GRIPS := {
	"scout": 2.0, "fighter": 1.7, "lance": 1.5, "bomber_light": 1.4, "bomber": 1.2, "bomber_heavy": 1.0,
	"support": 3.0, "logistics": 2.6, "flak": 2.2, "ion": 2.2, "destroyer": 2.0, "battlecruiser": 1.8,
}
## The hulls of each group, lightest first: each slides longer than the one before it (Flak and Ion alike).
const SMALL_ORDER := ["scout", "fighter", "lance", "bomber_light", "bomber", "bomber_heavy"]
## The ships of the line, lightest first.
const LINE_ORDER := ["support", "logistics", "flak", "ion", "destroyer", "battlecruiser"]
## The turn cost of the small ships and the share of the turning speed that turns for free, written out.
const TURN_COST := 0.15
## The share of the turning speed that turns for free.
const TURN_FREE := 0.5
## The drag every ship has: a share of its speed a second.
const DRAG := 0.018
## Case p3: a human's Destroyer after 1 s of A, without and with W, as the game gave it before the flight fix: the
## rotation, the spin, the velocity and the way flown.
const KICK_BEFORE := {
	"A": "-0.866480470 -0.159506173 58.801701 -25.472675 50.663086 -33.671875",
	"A and W": "-0.842095673 -0.089326997 99.763985 -80.926781 73.010254 -60.906250",
}

## The running match (set by setup()).
var world: World
## How many cases ran.
var checks := 0
## How many of them failed.
var fails := 0
## Where every run starts.
var _spot := Vector2.ZERO
## The run's heading (a unit vector): from the home mothership toward the enemy's.
var _dir := Vector2.RIGHT


## The controller of case r1: a computer pilot that flies one trip and does nothing else (travel() on a path of one leg).
class Trip extends PilotAI:
	## Where the trip ends.
	var to := Vector2.ZERO
	## How close counts as arrived (world units).
	var arrive := 200.0

	## A pilot brain for profile `p`, as PilotAI makes one.
	func _init(w: World, p: PilotProfile) -> void:
		super(w, p)

	## One tick: the path pinned to the one last leg, then the pilots' own flying.
	func update(ship: Ship, _dt: float) -> void:
		path = PackedVector2Array([to])
		path_i = 0
		path_goal = to
		goal = to
		flight.travel(ship, to, arrive)


## A computer's controller that writes nothing: the case sets the sticks, the ship still counts as flown by a computer.
class Hand extends RefCounted:
	## A computer flies this ship (Ship.flown_by_computer asks for this method).
	func flies_by_computer() -> bool:
		return true

	## The sticks stay as the case set them.
	func update(_ship: Ship, _dt: float) -> void:
		pass


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_prepare()
	_case_r1()
	_case_r2a()
	_case_r2b()
	_case_g1()
	_case_g2()
	_case_g3()
	_case_g4()
	_case_p1_p2()
	_case_p2b()
	_case_p3()
	_case_p4()
	_case_t1()
	print("flightfix_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("flightfix_check: 0 failures")
	get_tree().quit()


## Count one case and print its line.
func _case(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("flightfix_check: PASS %s%s" % [label, (" | " + detail) if detail != "" else ""])
	else:
		fails += 1
		print("flightfix_check: FAIL %s: %s" % [label, detail])


## Work out the run, and take out everything that could push, block or shoot a ship on it.
func _prepare() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	world.minion_director.next_wave = INF
	for u: Unit in world.units.duplicate():
		if u.alive and u.is_structure() and not (u is Mothership):
			world.combat.kill_silently(u)
	var mp0: Vector2 = world.map.mothership_pos[0]
	var mp1: Vector2 = world.map.mothership_pos[1]
	_dir = (mp1 - mp0).normalized()
	_spot = mp0 + _dir * SPOT_OFFSET
	var open := true
	for k in 31:
		open = open and world.map.in_open_lane(_spot + _dir * (100.0 * k))
	_case("setup: the run of 3,000 lies on the open lane", open, "from %s, heading %.3f" % [str(_spot), _dir.angle()])


## Launch a ship of hull `hid` for team 0 with a computer pilot's brain, at rest at the start of the run, its nose `off`
## degrees from the run's heading, shields and energy full.
func _make(hid: String, off: float) -> Ship:
	var p := PilotProfile.new("fix-" + hid, 0, 20 + world.profiles.size() % 60, false)
	p.hull_id = hid
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.global_position = _spot
	s.rotation = _dir.angle() + deg_to_rad(off)
	s.velocity = Vector2.ZERO
	s.recompute_stats(true)
	if s.shields != null:
		s.shields.fill()
		s.shields.since_hit = 999.0
	s.fill_energy()
	return s


## Take ship `s` and its pilot out of the match.
func _drop(s: Ship) -> void:
	var p := s.profile
	if s.alive:
		world.combat.kill_silently(s)
	world.profiles.erase(p)
	world.pilot_ai.erase(p)


## The setup every flying case stands on: a computer flies the ship, and no stern kick is on.
func _flies_itself(label: String, s: Ship) -> void:
	_case("%s setup: a computer flies the ship, no stern kick, a ship of the line with assist on" % label,
		s.flown_by_computer and not s.kick_keys and s.f_line and s.controls.assist,
		"flown_by_computer %s, kick_keys %s, f_line %s, assist %s" % [s.flown_by_computer, s.kick_keys, s.f_line, s.controls.assist])


## One line of a run's course, every ten seconds.
func _course(label: String, tick: int, s: Ship, at: Vector2) -> void:
	if tick % 600 == 0:
		print("flightfix_check: COURSE %s %3d s: %6.0f from the place, speed %5.1f" % [label, tick / 60, s.global_position.distance_to(at), s.velocity.length()])


## r1: a computer captain's Destroyer flies 3,000 with its nose 90 degrees off; the first moment within 300 of the goal.
func _case_r1() -> void:
	var s := _make("destroyer", 90.0)
	var trip := Trip.new(world, s.profile)
	trip.to = _spot + _dir * 3000.0
	s.controller = trip
	_flies_itself("r1", s)
	var at := -1.0
	for tick in range(1, 60 * 120 + 1):
		world._physics_process(DT)
		_course("r1", tick, s, trip.to)
		if s.global_position.distance_to(trip.to) <= 300.0:
			at = tick * DT
			break
	print("flightfix_check: TIME r1 %.2f s (-1: not in 120 s)" % at)
	_case("r1 a captain's Destroyer is within 300 of its goal within 35 s", at >= 0.0 and at <= 35.0, "%.2f s" % at)
	_drop(s)


## r2a: a bought Flak Frigate flies, by the squadron brain's own flying, to a fixed place 1,500 away with its nose 60 degrees
## off; the first moment within 150 of the place at 40 or slower.
func _case_r2a() -> void:
	var s := _make("flak", 60.0)
	var place := _spot + _dir * 1500.0
	var sq := Squad.new()
	sq.id = s.profile.squad_id
	sq.engine = {"mode": "move", "anchor": place, "guide": s.uid, "uids": [s.uid], "spacing": 110.0, "shape": 0}
	SquadronBrain.attach(world, s, sq)
	_flies_itself("r2a", s)
	var at := -1.0
	for tick in range(1, 60 * 100 + 1):
		world._physics_process(DT)
		_course("r2a", tick, s, place)
		if s.global_position.distance_to(place) <= 150.0 and s.velocity.length() <= 40.0:
			at = tick * DT
			break
	print("flightfix_check: TIME r2a %.2f s (-1: not in 100 s)" % at)
	_case("r2a a bought Flak Frigate stands at its place within 30 s", at >= 0.0 and at <= 30.0, "%.2f s" % at)
	_drop(s)


## r2b: the same ship alone in a real squadron with a Move order to that place; within 45 s it stays within 150 of its live
## slot at 40 or slower for 2 s in a row.
func _case_r2b() -> void:
	var team := world.teams[0] as TeamState
	var made: Dictionary = team.production.spawn_now("flak", 1)
	var sq: Squad = world.squads.get(int(made.get("squad", -1))) as Squad
	var ships: Array[Ship] = []
	if sq != null:
		for u: Unit in world.units:
			if u is Ship and u.alive and (u as Ship).profile.squad_id == sq.id:
				ships.append(u as Ship)
	if sq == null or ships.size() != 1:
		_case("r2b setup: a squadron of one Flak Frigate", false, "%d ships" % ships.size())
		return
	var s := ships[0]
	s.global_position = _spot
	s.rotation = _dir.angle() + deg_to_rad(60.0)
	s.velocity = Vector2.ZERO
	var place := _spot + _dir * 1500.0
	var refused := world.orders.apply_now(Order.make(OrderKinds.MOVE, 0, Rules.ADMIRAL_SEAT, false, {}, [sq.id], "point", Order.point(place)))
	_case("r2b setup: the Move order is taken by a squadron flown by the squadron brain", refused == "" and s.controller is SquadronBrain,
		"refused '%s'" % refused)
	_flies_itself("r2b", s)
	var held := 0
	var at := -1.0
	for tick in range(1, 60 * 100 + 1):
		world._physics_process(DT)
		var slot := SquadronThink.slot_of(world, sq, s)
		_course("r2b", tick, s, slot)
		held = held + 1 if s.global_position.distance_to(slot) <= 150.0 and s.velocity.length() <= 40.0 else 0
		if held >= 120:
			at = tick * DT
			break
	print("flightfix_check: TIME r2b %.2f s, the end of the first 2 s held (-1: not in 100 s)" % at)
	_case("r2b in a real squadron it stays at its live slot within 45 s", at >= 0.0 and at <= 45.0, "%.2f s" % at)
	_drop(s)


# --- the flight by hand: a ship at the start of the run, its sticks set, stepped by ShipFlight.fly() -----------

## A ship of hull `hid` for the cases by hand: nobody at the controls (`computer` false) or a computer's controller that
## writes nothing.
func _hand_ship(hid: String, computer: bool = false) -> Ship:
	var s := _make(hid, 0.0)
	s.controller = Hand.new() if computer else null
	return s


## Put `s` at the start of the run, nose along it, moving `ahead` along the nose and `side` to starboard, everything the
## flight keeps cleared and the sticks empty with flight assist on.
func _reset(s: Ship, ahead: float, side: float) -> void:
	s.global_position = _spot
	s.rotation = _dir.angle()
	s.velocity = _dir * ahead + Util.starboard_of(s.rotation) * side
	s.recompute_stats(true)
	s.energy.value = s.energy.max_value
	s.emp_t = 0.0
	s.throttle = 0.0
	s.swivel = 0.0
	s.ang_vel = 0.0
	s.toe = 0.0
	s.brake_t = 0.0
	s.engine_help = false
	s.swivel_hold_t = 0.0
	s.straight_t = 0.0
	s.drift_wait_t = 0.0
	s.kick_keys = false
	var c := s.controls
	c.forward = 0.0
	c.strafe = 0.0
	c.boost = false
	c.drift = false
	c.fire = false
	c.auto_ok = 0
	c.assist = true
	c.face_point = _spot + _dir * 1.0e6
	c.aim_point = c.face_point


## `secs` seconds of the real flight with the sticks as they are.
func _flown(s: Ship, secs: float) -> void:
	for _i in roundi(secs / DT):
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT


## Everything a flight changes, to compare two runs.
func _state(s: Ship) -> Array:
	return [s.global_position, s.rotation, s.velocity, s.ang_vel, s.swivel, s.toe]


## The speed of `s` to its starboard side.
func _side(s: Ship) -> float:
	return s.velocity.dot(Util.starboard_of(s.rotation))


## g1: the twelve grips are the numbers written out, the six small ships all pay for a hard turn, and the measured seconds
## until half of a sideways slide is gone stand in the order of the hulls' weight.
func _case_g1() -> void:
	var off: Array[String] = []
	for hid: String in GRIPS:
		var row: Dictionary = Handling.row(hid)
		if absf(float(row["assist"]) - float(GRIPS[hid])) > 1.0e-6:
			off.append("%s %s" % [hid, row["assist"]])
		if row.has("line") and absf(float(row["line"]["trim"]) - 0.2) > 1.0e-6:
			off.append("%s trim %s" % [hid, row["line"]["trim"]])
	_case("g1 the twelve grips are the numbers, trim 0.2", off.is_empty(), ", ".join(off))
	off = []
	for hid: String in SMALL_ORDER:
		var row: Dictionary = Handling.row(hid)
		if absf(float(row.get("turn_cost", 0.0)) - TURN_COST) > 1.0e-6 or absf(float(row.get("turn_free", 1.0)) - TURN_FREE) > 1.0e-6:
			off.append("%s %s/%s" % [hid, row.get("turn_cost", 0.0), row.get("turn_free", 1.0)])
	_case("g1 all six small ships pay for a hard turn alike", off.is_empty(), ", ".join(off))
	var half := {}
	var shown: Array[String] = []
	for hid: String in SMALL_ORDER + LINE_ORDER:
		var s := _hand_ship(hid)
		_reset(s, 0.0, 100.0)
		var t := -1.0
		for i in 1200:
			_flown(s, DT)
			if absf(_side(s)) <= 50.0:
				t = (i + 1) * DT
				break
		half[hid] = t
		shown.append("%s %.3f" % [hid, t])
		_drop(s)
	print("flightfix_check: SLIDE half gone after (s): %s" % ", ".join(shown))
	for group: Array in [SMALL_ORDER, LINE_ORDER]:
		var bad: Array[String] = []
		for i in range(1, group.size()):
			var a := float(half[group[i - 1]])
			var b := float(half[group[i]])
			var ok: bool = is_equal_approx(a, b) if group[i] == "ion" else b > a
			if a < 0.0 or b < 0.0 or not ok:
				bad.append("%s %.3f then %s %.3f" % [group[i - 1], a, group[i], b])
		_case("g1 the slide of the %s lasts longer the heavier the hull" % ("small ships" if group == SMALL_ORDER else "ships of the line"), bad.is_empty(), ", ".join(bad))


## g2: flight assist off, W let go, a completed turn of 180 degrees from top speed: each hull keeps what the cost rule says.
func _case_g2() -> void:
	for row: Array in [["bomber", 0.76, 0.82], ["bomber_heavy", 0.74, 0.80], ["fighter", 0.74, 0.84]]:
		var s := _hand_ship(row[0])
		_reset(s, 0.0, 0.0)
		var v0 := s.f_max
		s.velocity = _dir * v0
		var c := s.controls
		c.assist = false
		var bearing := Util.wrap_angle(_dir.angle() + PI)
		var want := v0
		var done := false
		for _i in 600:
			c.face_point = s.global_position + Vector2.from_angle(bearing) * 1000.0
			var rot0 := s.rotation
			_flown(s, DT)
			var excess := maxf(0.0, absf(Util.ang_diff(rot0, s.rotation)) / DT - TURN_FREE * s.f_turn)
			want *= exp(-DRAG * DT) * exp(-TURN_COST * excess * DT)
			if absf(Util.ang_diff(s.rotation, bearing)) < deg_to_rad(2.0):
				done = true
				break
		var kept := s.velocity.length() / v0
		print("flightfix_check: TURN %s keeps %.4f of its speed over a 180 degree turn (the rule says %.4f)" % [row[0], kept, want / v0])
		_case("g2 the %s keeps what the cost rule says after a turn of 180 degrees" % row[0], done and absf(s.velocity.length() - want) < 0.001 * v0 and kept >= float(row[1]) and kept <= float(row[2]),
			"kept %.4f, the rule %.4f, band %.2f to %.2f, turn done %s" % [kept, want / v0, row[1], row[2], done])
		_drop(s)


## One run of g3: hull `hid`, started at `ahead` and `side`, the sticks of `keys`, 1 s, with flight assist `assist`.
func _assist_run(hid: String, ahead: float, side: float, keys: Dictionary, assist: bool) -> Array:
	var s := _hand_ship(hid)
	_reset(s, ahead, side)
	var c := s.controls
	for k: String in keys:
		c.set(k, keys[k])
	c.assist = assist
	var boosted := false
	var drifted := false
	for _i in 60:
		_flown(s, DT)
		boosted = boosted or s.boosting
		drifted = drifted or s.drifting
	var out := [_state(s), boosted, drifted, s.velocity.length()]
	_drop(s)
	return out


## g3: with A held, with flight assist off, in a boost and in a drift the grip does nothing.
func _case_g3() -> void:
	var fmax := 0.0
	var probe := _hand_ship("fighter")
	fmax = probe.f_max
	_drop(probe)
	for row: Array in [["fighter", 0.0, {"strafe": 1.0}, "A held"], ["destroyer", 0.0, {"strafe": 1.0}, "A held"],
			["fighter", fmax, {"forward": 1.0, "boost": true}, "a boost"], ["fighter", fmax, {"drift": true}, "a drift"]]:
		var on := _assist_run(row[0], row[1], 100.0, row[2], true)
		var off := _assist_run(row[0], row[1], 100.0, row[2], false)
		var happened: bool = (row[3] != "a boost" or bool(on[1])) and (row[3] != "a drift" or bool(on[2]))
		_case("g3 the grip does nothing for the %s in %s" % [row[0], row[3]], on[0] == off[0] and happened, "assist on %s, off %s, the case happened %s" % [on[0], off[0], happened])
	for hid: String in ["fighter", "destroyer"]:
		var off := _assist_run(hid, 0.0, 100.0, {}, false)
		_case("g3 the grip does nothing for the %s with flight assist off" % hid, absf(float(off[3]) - 100.0 * exp(-DRAG)) < 0.1, "speed %.3f after 1 s, the drag alone %.3f" % [off[3], 100.0 * exp(-DRAG)])


## g4: the exception: on a locked torpedo run the slide dies away even with flight assist off.
func _case_g4() -> void:
	var s := _hand_ship("bomber")
	var got: Array[float] = []
	for locked: bool in [true, false]:
		_reset(s, 0.0, 100.0)
		s.controls.assist = false
		s.run_mount.run.on = locked
		_flown(s, 1.0)
		got.append(_side(s))
		s.run_mount.run.on = false
	_case("g4 on a locked torpedo run the slide dies away with flight assist off", got[0] < 40.0 and absf(got[1] - 100.0 * exp(-DRAG)) < 0.01, "sideways after 1 s: locked %.2f, not locked %.2f" % [got[0], got[1]])
	_drop(s)


## One run of p1 and p2: a Destroyer with 40 of sideways speed, W or S as `forward`, A as `strafe`, 3 s.
func _push_run(computer: bool, forward: float, strafe: float) -> Array:
	var s := _hand_ship("destroyer", computer)
	_reset(s, 60.0, 40.0)
	s.controls.forward = forward
	s.controls.strafe = strafe
	_flown(s, 3.0)
	var out := [_state(s), _side(s)]
	_drop(s)
	return out


## p1: a computer's Destroyer asked to strafe while it flies forward has no sideways push and keeps its grip. p2: with S held
## the push stays, as for a human.
func _case_p1_p2() -> void:
	var asked := _push_run(true, 1.0, 1.0)
	var none := _push_run(true, 1.0, 0.0)
	_case("p1 a computer's Destroyer asked to strafe with W held flies as with no strafe, its grip on", asked[0] == none[0] and absf(float(asked[1])) < 40.0,
		"sideways after 3 s: asked %.3f, not asked %.3f" % [asked[1], none[1]])
	var braking := _push_run(true, -1.0, 1.0)
	var human := _push_run(false, -1.0, 1.0)
	var quiet := _push_run(true, -1.0, 0.0)
	_case("p2 with S held a computer's Destroyer strafes as a human's does", braking[0] == human[0] and braking[0] != quiet[0],
		"sideways after 3 s: computer %.3f, human %.3f, not asked %.3f" % [braking[1], human[1], quiet[1]])


## p2b: travel() on the last leg, the goal on the starboard beam 201 away, arrival 200, moving 40 ahead and 40 toward the
## goal: the ship brakes, and asks no sideways push.
func _case_p2b() -> void:
	var s := _make("destroyer", 0.0)
	_reset(s, 40.0, 40.0)
	var to := _spot + Util.starboard_of(s.rotation) * 201.0
	var brain := world.pilot_ai[s.profile] as PilotAI
	brain.path = PackedVector2Array()
	brain.path_goal = Vector2.INF
	brain.flight.travel(s, to, 200.0)
	_case("p2b on the last leg with the goal on its beam a braking captain asks no sideways push", s.controls.forward == -1.0 and s.controls.strafe == 0.0,
		"forward %.2f, strafe %.2f" % [s.controls.forward, s.controls.strafe])
	_drop(s)


## p3: a human's Destroyer with A held: the stern kick, the same to the last digit as before the flight fix.
func _case_p3() -> void:
	for key: String in ["A", "A and W"]:
		var s := _hand_ship("destroyer")
		_reset(s, 60.0, 0.0)
		s.kick_keys = true
		s.controls.strafe = 1.0
		s.controls.forward = 1.0 if key == "A and W" else 0.0
		_flown(s, 1.0)
		var way := s.global_position - _spot
		var now := "%.9f %.9f %.6f %.6f %.6f %.6f" % [s.rotation, s.ang_vel, s.velocity.x, s.velocity.y, way.x, way.y]
		print("flightfix_check: KICK %s: %s" % [key, now])
		_case("p3 a human's Destroyer with %s held kicks as before" % key, now == String(KICK_BEFORE.get(key, "")), "now %s, before %s" % [now, KICK_BEFORE.get(key, "(not written)")])
		_drop(s)


## p4: a computer's small ship (a Fighter) strafes as asked.
func _case_p4() -> void:
	var got: Array = []
	for computer: bool in [true, false]:
		var s := _hand_ship("fighter", computer)
		_reset(s, 0.0, 0.0)
		s.controls.strafe = 1.0
		_flown(s, 1.0)
		got.append([_state(s), _side(s)])
		_drop(s)
	_case("p4 a computer's Fighter strafes as before", got[0][0] == got[1][0] and absf(float(got[0][1])) > 50.0, "sideways after 1 s: computer %.2f, nobody at the controls %.2f" % [got[0][1], got[1][1]])


## The usage counter `key` (0 when it has not been counted yet).
func _count(key: String) -> int:
	return int(Game.usage.get(key, 0))


## The torpedoes of Bomber runs that have landed so far.
func _torpedo_hits() -> int:
	var n := 0
	for word: String in RunFan.LANE_WORDS:
		n += _count("torpedo_lane_hit_" + word)
	return n


## t1, a measure: each of the three Bombers, flown by a computer pilot's fighting against an enemy Destroyer that stands
## still with no guns, is given 30 of sideways speed on the tick its torpedo run starts: does the pilot let the torpedoes
## go, is the run cancelled, and how many hit. Printed, not judged: only that every run starts is a case.
func _case_t1() -> void:
	for hid: String in ["bomber_light", "bomber", "bomber_heavy"]:
		seed(7)
		var ep := PilotProfile.new("fix-target", 1, 20 + world.profiles.size() % 60, false)
		ep.hull_id = "destroyer"
		world.profiles.append(ep)
		var target := world.launch(ep)
		target.controller = null
		target.mounts.clear()
		target.velocity = Vector2.ZERO
		target.global_position = _spot + _dir * 2400.0
		target.rotation = _dir.angle() + PI * 0.5
		var b := _hand_ship(hid)
		_reset(b, 0.0, 0.0)
		var brain := PilotAI.new(world, b.profile)
		brain.skill = 1.0
		brain._reset_after_launch()
		brain.target = target
		brain.run._pick_launch(target)
		brain.run._launch_frac = 0.7
		var reach := b.run_mount.reach * b.range_mult
		b.global_position = target.global_position - _dir * (target.hit_radius() + reach * brain.run._launch_frac)
		world.registry.rebuild_hashes()
		var launched0 := _count("torpedo_runs_launched")
		var cancelled0 := _count("torpedo_runs_ai_cancelled")
		var hits0 := _torpedo_hits()
		var started := -1.0
		var launched := -1.0
		var cancelled := 0
		for i in 60 * 30:
			world.time += DT
			brain.combat.steer(b)
			b.sim_update(DT)
			world.projectiles.tick(DT)
			if started < 0.0 and b.run_on():
				started = (i + 1) * DT
				b.velocity = Util.starboard_of(b.rotation) * 30.0
			if launched < 0.0 and _count("torpedo_runs_launched") > launched0:
				launched = (i + 1) * DT
				b.controls.fire = false
				break
			cancelled = _count("torpedo_runs_ai_cancelled") - cancelled0
			if cancelled > 0:
				break
		for _i in 60 * 20:
			world.time += DT
			world.projectiles.tick(DT)
		var hits := _torpedo_hits() - hits0
		print("flightfix_check: TORPEDO %s: run started %.2f s, launched %.2f s (-1: never), cancelled %d, torpedoes that hit %d" % [hid, started, launched, cancelled, hits])
		_case("t1 setup: the %s starts its run" % hid, started >= 0.0, "started %.2f s" % started)
		_drop(b)
		_drop(target)

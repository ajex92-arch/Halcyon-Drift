extends Node
## WHAT THIS IS: the check of the FREEZE faults: a computer's ship that slid tail first was asked for reverse thrust as a
## brake, which sped it up. One ship left the map that way and never came back, and every new way home it planned from out
## there cost more computing than the last, up to seconds in one simulation step. It also checks that no way out of the
## rocks is planned from far off the map, where there is nothing to search and every rock test is very long.
##
## HOW IT WORKS: setup() stops the world's own physics step and steps the whole world by hand, one fixed tick at a time.
## The first two cases keep every rock and fly travel() for real: r1 starts where the ship of the match seen was when its
## fight ended, far off the left edge of the map and sliding further out tail first, and must stop and head back within 20
## seconds; r2 starts 30,000 off and must be back on the map in the end. In both, a think taken farther off the map than
## the escape's search square reaches may plan no way out and may ask the rocks only a few times (the count of rock
## searches is judged, never the time, which is only printed). Before them, 20,000 long rock lines in the real rock field
## must answer as they did when every step of a line searched its squares again. The other cases take the rocks away. They
## ask one decision each of the places that asked for reverse (the jungle's speed limit, the corner of a route, the flight
## of an escape path, a captain holding its side to the target, a Bomber waiting at its launch distance), once tail first
## and once nose first (as before), and fly the second in which a stalled ship backs off: one pinned at rest goes back,
## one sliding tail first brakes. A captain is also asked with its nose 65 and 115 degrees off the target, drifting
## sideways at it, a little astern or a little ahead: it reverses only while its nose leans toward the target. Each case
## prints
## "freeze1_check: PASS <label>" or "freeze1_check: FAIL <label>: <what>", then "freeze1_check: <n> checks, <k> failures"
## and, only when k is 0, "freeze1_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=1 --no-pilots --no-jungle --no-admiral-ai --test=freeze1_check
##
## WHO USES IT: main.gd loads it for --test=freeze1_check. It changes only a match that is thrown away.

## One world tick (seconds).
const DT := 1.0 / 60.0
## How many checks one run must make.
const EXPECTED_CHECKS := 20
## The captain drifting sideways: how fast, and how far off square to its nose (astern or ahead, radians).
const DRIFT := 160.0
const SKEW := 0.09
## How many long rock lines are asked both ways.
const LINES := 20000
## Where case r1 starts: far off the left edge of the map.
const SPOT := Vector2(-5531.0, 40795.0)
## Where case r2 starts: much farther off it.
const SPOT_FAR := Vector2(-30000.0, 40000.0)
## How the ship of r1 and r2 moves at the start: further out.
const SLIDE := Vector2(-480.0, -100.0)
## Where r1 and r2 want to go.
const HOME := Vector2(3338.0, 41803.0)
## How long case r1 flies, and the longest r2 may take to get back (seconds).
const RUN_SECS := 20
const FAR_SECS := 180
## The farthest off the map case r1 may get, and the farthest off it may still be at the end (world units).
const OFF_MOST := 7500.0
const OFF_END := 5000.0
## The most rock searches one think may make while the ship is beyond the escape's reach: a few milliseconds of them.
## A plan makes hundreds.
const TESTS_MOST := 50
## The speed of the cases by hand: above every limit they meet.
const FAST := 500.0

## The running match (set by setup()).
var world: World
## How many cases ran.
var checks := 0
## How many of them failed.
var fails := 0
## Where the cases by hand stand: between the lanes.
var _jungle := Vector2.ZERO


## A computer pilot that does nothing but fly to one place, planning its own way, and notes what its thinks cost while it
## is beyond the escape's reach.
class Trip extends PilotAI:
	## Where the trip ends.
	var to := Vector2.ZERO
	## The most rock searches of one such think.
	var far_tests := 0
	## How many ways out were planned in such thinks.
	var far_plans := 0

	## A pilot brain for profile `p`, as PilotAI makes one.
	func _init(w: World, p: PilotProfile) -> void:
		super(w, p)

	## One tick: the pilots' own flying.
	func update(ship: Ship, _dt: float) -> void:
		goal = to
		var far := not Rect2(0.0, 0.0, MapLayout.W, MapLayout.H).grow(PilotEscape.COARSE_HALF).has_point(ship.global_position)
		var escaping := flight.escape.is_active()
		var before := world.asteroids.queries.stamp_id
		flight.travel(ship, to, 200.0)
		if not far:
			return
		far_tests = maxi(far_tests, world.asteroids.queries.stamp_id - before)
		if not escaping and flight.escape.is_active() and not flight.escape._retrace:
			far_plans += 1


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	world.minion_director.next_wave = INF
	for u: Unit in world.units.duplicate():
		if u.alive and u.is_structure() and not (u is Mothership):
			world.combat.kill_silently(u)
	_case_lines()
	_case_r1()
	_case_r2()
	# The cases by hand: no rocks, so no way is planned round one.
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	_jungle = Vector2(MapLayout.CX, MapLayout.H * 0.3)
	for tail: bool in [true, false]:
		_case_jungle(tail)
		_case_corner(tail)
		_case_escape(tail)
		_case_captain(tail)
		_case_bomber(tail)
	for off: float in [65.0, 115.0]:
		for astern: bool in [true, false]:
			_case_captain_drifting(off, astern)
	_case_unstick_at_rest()
	_case_unstick_sliding()
	_case("the number of checks", checks + 1 == EXPECTED_CHECKS, "made %d, expected %d" % [checks + 1, EXPECTED_CHECKS])
	print("freeze1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("freeze1_check: 0 failures")
	get_tree().quit()


## Count one case and print its line.
func _case(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("freeze1_check: PASS %s%s" % [label, (" | " + detail) if detail != "" else ""])
	else:
		fails += 1
		print("freeze1_check: FAIL %s: %s" % [label, detail])


## A computer pilot's ship of hull `hid` for team `team`.
func _make(hid: String = "lance", team: int = 0) -> Ship:
	var p := PilotProfile.new("freeze-" + hid, team, 20 + world.profiles.size() % 60, false)
	p.hull_id = hid
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.recompute_stats(true)
	s.fill_energy()
	return s


## Take ship `s` and its pilot out of the match.
func _drop(s: Ship) -> void:
	var p := s.profile
	if s.alive:
		world.combat.kill_silently(s)
	world.profiles.erase(p)
	world.pilot_ai.erase(p)


## How far `p` lies off the map (0 on it).
func _off(p: Vector2) -> float:
	return maxf(0.0, maxf(maxf(-p.x, p.x - MapLayout.W), maxf(-p.y, p.y - MapLayout.H)))


## A ship at `at`, sliding outward tail first, flown home for real by a Trip.
func _start_trip(at: Vector2) -> Ship:
	var s := _make()
	var trip := Trip.new(world, s.profile)
	trip.to = HOME
	s.controller = trip
	s.global_position = at
	s.rotation = (-SLIDE).angle()
	s.velocity = SLIDE
	return s


## r1: the slide off the map's edge, flown for real.
func _case_r1() -> void:
	var s := _start_trip(SPOT)
	var trip := s.controller as Trip
	var most := 0.0
	var longest := 0
	for tick in range(1, RUN_SECS * 60 + 1):
		var t0 := Time.get_ticks_usec()
		world._physics_process(DT)
		longest = maxi(longest, int(Time.get_ticks_usec() - t0))
		most = maxf(most, _off(s.global_position))
		if tick % 240 == 0:
			print("freeze1_check: COURSE %2d s: %6.0f off the map, speed %5.1f, longest tick %.1f ms" % [tick / 60, _off(s.global_position), s.velocity.length(), longest / 1000.0])
			longest = 0
	var end := _off(s.global_position)
	_case("r1 a ship sliding away off the map tail first stops and heads back", s.alive and most <= OFF_MOST and end <= OFF_END and trip.far_tests <= TESTS_MOST,
		"alive %s, at most %.0f off the map, %.0f at the end, at most %d rock searches in one think far out" % [s.alive, most, end, trip.far_tests])
	_drop(s)


## r2: from 30,000 off: no way out is planned out there, and the ship still comes back.
func _case_r2() -> void:
	var s := _start_trip(SPOT_FAR)
	var trip := s.controller as Trip
	var secs := -1.0
	for tick in range(1, FAR_SECS * 60 + 1):
		world._physics_process(DT)
		if _off(s.global_position) <= 0.0:
			secs = tick * DT
			break
		if tick % 1200 == 0:
			print("freeze1_check: FAR %3d s: %6.0f off the map, speed %5.1f" % [tick / 60, _off(s.global_position), s.velocity.length()])
	_case("r2 from 30,000 off the map no way out is planned and the ship comes back", s.alive and secs > 0.0 and trip.far_plans == 0 and trip.far_tests <= TESTS_MOST,
		"alive %s, back on the map after %.0f s (-1 = never), %d plans and at most %d rock searches in one think far out" % [s.alive, secs, trip.far_plans, trip.far_tests])
	_drop(s)


## A ship between the lanes with its nose `err` radians from the way to `to`, moving fast tail first or nose first.
func _place(to: Vector2, err: float, tail: bool) -> Ship:
	var s := _make()
	s.global_position = _jungle
	s.rotation = (to - _jungle).angle() + err
	s.velocity = Vector2.from_angle(s.rotation) * (-FAST if tail else FAST)
	return s


## One decision of travel() with the route pinned to `path`.
func _travel(s: Ship, path: PackedVector2Array, to: Vector2) -> void:
	var brain := world.pilot_ai[s.profile] as PilotAI
	brain.path = path
	brain.path_i = 0
	brain.path_goal = to
	brain.flight.travel(s, to, 200.0)


## The speed limit of the jungle, on the last leg.
func _case_jungle(tail: bool) -> void:
	var to := _jungle + Vector2(0.0, -5000.0)
	var s := _place(to, 0.5, tail)
	_travel(s, PackedVector2Array([to]), to)
	var want := 1.0 if tail else -0.4
	_case("jungle limit, %s first" % ("tail" if tail else "nose"), not world.map.in_open_lane(_jungle) and is_equal_approx(s.controls.forward, want),
		"forward %.2f, expected %.2f" % [s.controls.forward, want])
	_drop(s)


## The brake before a sharp corner of the route.
func _case_corner(tail: bool) -> void:
	var corner := _jungle + Vector2(0.0, -600.0)
	var after := corner + Vector2(600.0, 0.0)
	var to := after + Vector2(3000.0, 0.0)
	var s := _place(corner, 0.5, tail)
	_travel(s, PackedVector2Array([corner, after, to]), to)
	var want := 1.0 if tail else -0.8
	_case("corner of the route, %s first" % ("tail" if tail else "nose"), is_equal_approx(s.controls.forward, want),
		"forward %.2f, expected %.2f" % [s.controls.forward, want])
	_drop(s)


## The speed limit of an escape path.
func _case_escape(tail: bool) -> void:
	var to := _jungle + Vector2(0.0, -600.0)
	var s := _place(to, 0.3, tail)
	var escape: PilotEscape = (world.pilot_ai[s.profile] as PilotAI).flight.escape
	escape._path = PackedVector2Array([to])
	escape._path_i = 0
	escape._time_left = 10.0
	escape._goal = to
	escape._dot = Vector2.INF
	escape._best = INF
	var flying := escape.follow(s)
	var want := 0.45 if tail else -0.4
	_case("escape path, %s first" % ("tail" if tail else "nose"), flying and is_equal_approx(s.controls.forward, want),
		"following %s, forward %.2f, expected %.2f" % [flying, s.controls.forward, want])
	_drop(s)


## A ship of hull `hid` between the lanes, nose up, moving tail first at `speed`, stalls and flies the second that
## follows.
func _stalled(hid: String, speed: float) -> Ship:
	var s := _make(hid)
	s.global_position = _jungle
	s.rotation = -PI / 2.0
	s.velocity = Vector2.from_angle(s.rotation) * -speed
	var trip := Trip.new(world, s.profile)
	trip.to = _jungle + Vector2(0.0, -5000.0)
	s.controller = trip
	trip.flight.stall(s, trip.to, false)
	for tick in 60:
		world._physics_process(DT)
	return s


## A ship pinned at rest backs off: it must end up behind where it was.
func _case_unstick_at_rest() -> void:
	var s := _stalled("fighter", 0.0)
	var back := (_jungle - s.global_position).dot(Vector2.from_angle(-PI / 2.0))
	_case("a stalled ship at rest backs off", s.alive and back >= 100.0, "%.0f back after the second, at least 100 expected" % back)
	_drop(s)


## A ship stalled while it slides tail first: backing off must not drive it on. The slide tail first is what is judged:
## the back-off also pushes sideways, as it always has, so the whole speed stays higher.
func _case_unstick_sliding() -> void:
	var s := _stalled("lance", 480.0)
	var back := -s.velocity.dot(Vector2.from_angle(s.rotation))
	_case("a stalled ship sliding tail first is braked", s.alive and back < 150.0,
		"still %.0f tail first after the second, under 150 expected (whole speed %.0f)" % [back, s.velocity.length()])
	_drop(s)


## The long rock line as it was before FREEZE2: every step searches its 3 by 3 squares. `seen` holds one mark a rock,
## `mark` is this line's.
func _old_long(a: Vector2, b: Vector2, pad: float, seen: PackedInt32Array, mark: int) -> Dictionary:
	var q := world.asteroids.queries
	var field := q.field
	var steps := int(ceil(a.distance_to(b) / (AsteroidFieldQueries.GRID * 0.5))) + 1
	var best_t := 2.0
	var best := -1
	for s in steps + 1:
		var p := a.lerp(b, float(s) / float(steps))
		var cx := clampi(int(p.x / AsteroidFieldQueries.GRID), 0, q.cols - 1)
		var cy := clampi(int(p.y / AsteroidFieldQueries.GRID), 0, q.rows - 1)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var gx := cx + dx
				var gy := cy + dy
				if gx < 0 or gy < 0 or gx >= q.cols or gy >= q.rows:
					continue
				for i in (q.grid[gx + gy * q.cols] as PackedInt32Array):
					if field.alive[i] == 0 or seen[i] == mark:
						continue
					seen[i] = mark
					var t := Util.seg_circle_t(a, b, field.pos[i], field.rad[i] * 0.95 + pad)
					if t >= 0.0 and t < best_t:
						best_t = t
						best = i
		if best >= 0 and best_t <= float(s) / float(steps):
			break
	if best < 0:
		return {}
	return {"index": best, "t": best_t}


## Long lines in the real rock field, half of them from inside the map and half from up to 30,000 off it.
func _case_lines() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1223
	var seen := PackedInt32Array()
	seen.resize(world.asteroids.pos.size())
	var differ := 0
	var hits := 0
	for n in LINES:
		var inside := Vector2(rng.randf_range(0.0, MapLayout.W), rng.randf_range(0.0, MapLayout.H))
		var a := inside
		var b := inside + Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(1300.0, 14000.0)
		if n % 2 == 1:
			a = Vector2(rng.randf_range(-30000.0, MapLayout.W + 30000.0), rng.randf_range(-30000.0, MapLayout.H + 30000.0))
			b = inside
		var pad := rng.randf_range(0.0, 60.0)
		var old := _old_long(a, b, pad, seen, n + 1)
		if old != world.asteroids.queries._segment_hit_long(a, b, pad):
			differ += 1
		if not old.is_empty():
			hits += 1
	_case("long rock lines answer as before", differ == 0 and hits > LINES / 10, "%d of %d differ, %d hit a rock" % [differ, LINES, hits])


## A captain well inside its reach holds its side to the target while it still closes on it.
func _case_captain(tail: bool) -> void:
	var s := _make("destroyer", 0)
	var foe := _make("destroyer", 1)
	var d := foe.hit_radius() + PilotCombat.battery_reach(s) * 0.5
	s.global_position = _jungle
	foe.global_position = _jungle + Vector2(d, 0.0)
	foe.velocity = Vector2.ZERO
	s.rotation = PI if tail else 0.0
	s.velocity = Vector2(200.0, 0.0)
	(world.pilot_ai[s.profile] as PilotAI).combat._steer_line(s, foe, foe.global_position, d, foe.global_position)
	var want := 0.0 if tail else -0.6
	_case("captain holding its side, %s first" % ("tail" if tail else "nose"), is_equal_approx(s.controls.forward, want),
		"forward %.2f, expected %.2f" % [s.controls.forward, want])
	_drop(s)
	_drop(foe)


## A captain holding its side with its nose `off` degrees from the target, drifting sideways at it and a little astern
## or ahead. Reverse pushes away from the target only while the nose leans toward it (less than 90 degrees off).
func _case_captain_drifting(off: float, astern: bool) -> void:
	var s := _make("destroyer", 0)
	var foe := _make("destroyer", 1)
	var d := foe.hit_radius() + PilotCombat.battery_reach(s) * 0.5
	s.global_position = _jungle
	foe.global_position = _jungle + Vector2(d, 0.0)
	foe.velocity = Vector2.ZERO
	s.rotation = deg_to_rad(off)
	s.velocity = Vector2.from_angle(s.rotation - PI / 2.0 + (-SKEW if astern else SKEW)) * DRIFT
	var closing := s.velocity.x
	(world.pilot_ai[s.profile] as PilotAI).combat._steer_line(s, foe, foe.global_position, d, foe.global_position)
	var want := -0.6 if off < 90.0 else 0.0
	_case("captain nose %.0f off the target, drifting sideways and a little %s" % [off, "astern" if astern else "ahead"],
		closing > 60.0 and is_equal_approx(s.controls.forward, want),
		"forward %.2f, expected %.2f, closing %.0f" % [s.controls.forward, want, closing])
	_drop(s)
	_drop(foe)


## A Bomber at its launch distance, still closing on the target.
func _case_bomber(tail: bool) -> void:
	var s := _make("bomber", 0)
	var foe := _make("destroyer", 1)
	var run := (world.pilot_ai[s.profile] as PilotAI).run
	run._pick_launch(foe)
	var reach: float = s.mounts[0].reach * s.range_mult
	var d := run._hit_size(foe) + reach * (run._launch_frac + PilotRun.WINDOW) - 5.0
	s.global_position = _jungle
	foe.global_position = _jungle + Vector2(d, 0.0)
	foe.velocity = Vector2.ZERO
	s.rotation = PI if tail else 0.0
	s.velocity = Vector2(200.0, 0.0)
	run._get_ready(s, foe, foe.global_position, d, reach)
	var want := 0.0 if tail else -0.6
	_case("bomber at its launch distance, %s first" % ("tail" if tail else "nose"), is_equal_approx(s.controls.forward, want),
		"forward %.2f, expected %.2f, distance %.0f" % [s.controls.forward, want, d])
	_drop(s)
	_drop(foe)

extends Node
## WHAT THIS IS: the check of the trigger spray of the Scout's pulse gun and the Fighter's twin
## autocannon: the first shots of a held burst leave along the nose, later shots follow one fixed
## table and open to the gun's full spread, and the spray settles back to tight after the trigger
## has been up for a while. It also checks that a held trigger with an empty battery does not open
## the spray, that a released trigger with an empty battery still settles, and that a gun without
## the spray (the Logistics corvette's turret) keeps its random spread.
## It also checks that two taps of two shots with a short pause do not reset the spray (the settle wait),
## and that the turret's angles do not repeat from one burst to the next (a leaked spray would repeat).
##
## HOW IT WORKS: setup() freezes the match, launches real ships (a Fighter, a Scout, a Logistics
## corvette) with their own controller off, and steps them by hand with Ship.sim_update(). A shot
## is seen when the gun's cooldown (`cd`, seconds until it may fire again) jumps up; its angle is
## the direction of the newest round, measured from the nose of the ship (which stands still and
## faces east, so the ship's own speed adds nothing). Each case prints "trigger_spray_check: PASS
## <name>" or "trigger_spray_check: FAIL <name>: <what>". After the cases come PROBE lines (angles of
## a 12-shot burst and how many rounds of a burst pass through a Fighter-sized circle 300 and 600
## units ahead), which only report numbers and never fail. The last lines are
## "trigger_spray_check: <n> checks, <k> failures" and, only when k is 0,
## "trigger_spray_check: 0 failures".
## The check names a member of the new build only through get() (_f()), so on the base build,
## which has none of them, it prints FAIL lines and never fails to parse.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds
## remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --no-pilots --no-admiral-ai --test=trigger_spray_check
##
## WHO USES IT: main.gd loads it for --test=trigger_spray_check. It launches extra ships into the
## match it builds and changes only that match.

## One physics tick, in seconds.
const DT := 1.0 / 60.0
## Ticks of trigger-up time that settle a burst completely: the wait (0.3 s) and the settle
## (0.4 s) of the starting values, plus 2 ticks.
const SETTLE_TICKS := 44
## Ticks of trigger-up time between the taps of the tap case: close to the wait (0.3 s is 18 ticks).
## A gun that waits the full 0.3 s lets the burst level fall only a little per pause, so after two
## taps the next shot is still open; a gun with no wait lets it fall to tight.
const TAP_UP_TICKS := 19
## How close to zero an angle must be to count as "along the nose", in radians.
const NOSE_TOL := 1e-6
## The Fighter's half cone: half of its weapon row's spread (0.035 rad), the width a fully open
## spray reaches on each side.
const FIGHTER_HALF := 0.0175
## The Scout's half cone: half of its weapon row's spread (0.05 rad).
const SCOUT_HALF := 0.025
## The Fighter's 12 angles of a held burst, as fractions of half the spread (rules: 2 tight shots,
## the fixed table, full width at shot 8). It changes with the row's starting values.
const FIGHTER_FRACS := [0.0, 0.0, 0.15, -0.2, 0.15, -0.6667, 0.5833, -0.6, 1.0, -0.4, 0.5, -0.8]
## The Scout's 12 angles of a held burst, as fractions of half the spread (2 tight shots, full width
## at shot 6). It changes with the row's starting values.
const SCOUT_FRACS := [0.0, 0.0, 0.225, -0.3, 0.225, -1.0, 0.7, -0.6, 1.0, -0.4, 0.5, -0.8]

## The running match (set by setup()).
var world: World
## How many cases ran.
var checks := 0
## How many of them failed.
var fails := 0
## The ground the ships stand on: open ground in the middle of the mid lane.
var _home := Vector2.ZERO
## Where each pinned ship stands: instance id -> [position, rotation]. _step() puts a pinned ship
## back there after its tick, so the geometry of a case never drifts.
var _pins := {}
## The hit radius of a Fighter, read from the first Fighter launched (the probe circle).
var _fighter_r := 0.0


## main.gd calls this once, right after the World is built. Freeze the match and run on the
## next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Every group of cases, the probe, then the verdict.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_cases_angles()
	_cases_settle()
	_case_taps()
	_cases_empty_battery()
	_case_control()
	_case_control_repeat()
	_probe()
	print("trigger_spray_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("trigger_spray_check: 0 failures")
	get_tree().quit()


## Count one case and print its line; `note` is added to the end of a PASS line.
func _case(what: String, ok: bool, detail: String = "", note: String = "") -> void:
	checks += 1
	if ok:
		print("trigger_spray_check: PASS %s%s" % [what, (" (%s)" % note) if note != "" else ""])
	else:
		fails += 1
		print("trigger_spray_check: FAIL %s: %s" % [what, detail])


## Launch a ship of hull `hid` for `team`, controller off, standing still at `at` facing east,
## shields and battery full.
func _ship(hid: String, team: int, at: Vector2) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 60 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.shields.fill()
	s.shields.since_hit = 999.0
	s.fill_energy()
	s.controls.aim_point = at + Vector2(2000.0, 0.0)
	s.controls.face_point = s.controls.aim_point
	s.controls.fire = false
	return s


## Pin ship `s` where it is now, facing east.
func _pin(s: Ship) -> void:
	s.rotation = 0.0
	_pins[s.get_instance_id()] = [s.global_position, 0.0]


## Step every ship of `ships` one tick (the match clock, the spatial hashes, the ship's own tick) and
## put the pinned ones back where they stood.
func _step(ships: Array) -> void:
	world.time += DT
	world.registry.rebuild_hashes()
	for s: Ship in ships:
		s.sim_update(DT)
		if _pins.has(s.get_instance_id()):
			var pr: Array = _pins[s.get_instance_id()]
			s.global_position = pr[0]
			s.rotation = float(pr[1])
			s.velocity = Vector2.ZERO


## Member `prop` of `o` as a number; `missing` when the member does not exist (the base build).
func _f(o: Object, prop: String, missing: float = -1.0) -> float:
	var v: Variant = o.get(prop)
	return float(v) if v != null else missing


## Take the ships of one scene out of the match (dead, far away) so they never meet another case.
func _clear(list: Array) -> void:
	var k := 0
	for u: Unit in list:
		k += 1
		u.global_position = Vector2(-9000.0 - 400.0 * k, -9000.0)
		u.alive = false
	world.registry.rebuild_hashes()


## A pinned ship of hull `hid` at the home ground, trigger up, with no other ship near. Returns
## [ship, its first gun].
func _scene(hid: String) -> Array:
	var s := _ship(hid, Rules.HALCYON, _home)
	_pin(s)
	s.controls.aim_point = _home + Vector2(2000.0, 0.0)
	s.controls.fire = false
	return [s, s.mounts[0]]


## Hold the trigger on `s` and read the next `n` shots of `gun`, one entry each: a dictionary with
## "ang" (radians from the nose), "pos" (where the round started) and "dir" (its direction). Stops
## when `n` shots were read or after `max_ticks` ticks, so it can return fewer. The battery is topped
## up every tick, so the pool never limits the burst. The trigger is released afterwards.
func _burst(s: Ship, gun: WeaponMount, n: int, max_ticks: int = 900) -> Array:
	s.controls.fire = true
	var pr := world.projectiles
	var out: Array = []
	for _i in max_ticks:
		var c0 := gun.cd
		s.fill_energy()
		_step([s])
		if gun.cd > c0 + 0.0001 and pr.active.size() > 0:
			var slot: int = pr.active[pr.active.size() - 1]
			var v: Vector2 = pr.vel[slot]
			out.append({"ang": Util.wrap_angle(v.angle() - s.rotation), "pos": pr.pos[slot], "dir": v.normalized()})
			if out.size() >= n:
				break
	s.controls.fire = false
	return out


## The "ang" of every entry of `rounds` (see _burst()).
func _angs(rounds: Array) -> Array:
	var out: Array = []
	for r: Dictionary in rounds:
		out.append(float(r["ang"]))
	return out


## Trigger up for `ticks` ticks on `s`. With `drain`, the battery is emptied before every tick.
func _up(s: Ship, ticks: int, drain: bool = false) -> void:
	s.controls.fire = false
	for _i in ticks:
		if drain:
			s.energy.value = 0.0
		_step([s])


## "" when the `angs` read hold exactly `want_n` shots and every one is within `tol` radians of
## the nose (an angle of zero); otherwise the reason.
func _why_not_nose(angs: Array, want_n: int, tol: float) -> String:
	if angs.size() != want_n:
		return "read %d shots, wanted %d" % [angs.size(), want_n]
	for i in angs.size():
		if absf(float(angs[i])) > tol:
			return "shot %d left %.6f rad off the nose" % [i + 1, float(angs[i])]
	return ""


## "" when `angs` holds `want_n` shots equal to `fracs` times `half` (the gun's half cone), each
## within 1e-4 of `half`; otherwise the reason.
func _why_not_list(angs: Array, want_n: int, fracs: Array, half: float) -> String:
	if angs.size() != want_n:
		return "read %d shots, wanted %d" % [angs.size(), want_n]
	for i in angs.size():
		var want: float = float(fracs[i]) * half
		if absf(float(angs[i]) - want) > 1e-4 * half:
			return "shot %d left at %.6f rad, wanted %.6f" % [i + 1, float(angs[i]), want]
	return ""


## "" when two lists of angles hold `want_n` shots each and agree within `tol` shot for shot;
## otherwise the reason.
func _why_not_same(a: Array, b: Array, want_n: int, tol: float) -> String:
	if a.size() != want_n or b.size() != want_n:
		return "read %d and %d shots, wanted %d each" % [a.size(), b.size(), want_n]
	for i in want_n:
		if absf(float(a[i]) - float(b[i])) > tol:
			return "shot %d left at %.6f rad then %.6f rad" % [i + 1, float(a[i]), float(b[i])]
	return ""


## The held-burst cases: the nose shots, the starting angles, the same angles again after a
## settle, the angles ignoring the seed, and the width limit.
func _cases_angles() -> void:
	# T1 and T2: the first 2 shots leave along the nose.
	var sc := _scene("fighter")
	var s: Ship = sc[0]
	var g: WeaponMount = sc[1]
	_fighter_r = s.hit_radius()
	var angs := _angs(_burst(s, g, 2))
	var why := _why_not_nose(angs, 2, NOSE_TOL)
	_case("fighter: the first 2 shots of a held burst leave along the nose", why == "", why)
	_clear([s])
	sc = _scene("scout")
	s = sc[0]
	g = sc[1]
	angs = _angs(_burst(s, g, 2))
	why = _why_not_nose(angs, 2, NOSE_TOL)
	_case("scout: the first 2 shots of a held burst leave along the nose", why == "", why)
	_clear([s])
	# T3 and T4: the 12 starting angles.
	sc = _scene("fighter")
	s = sc[0]
	g = sc[1]
	angs = _angs(_burst(s, g, 12))
	why = _why_not_list(angs, 12, FIGHTER_FRACS, FIGHTER_HALF)
	_case("fighter: a held burst of 12 shots leaves at the brief's starting angles", why == "", why)
	_clear([s])
	sc = _scene("scout")
	s = sc[0]
	g = sc[1]
	angs = _angs(_burst(s, g, 12))
	why = _why_not_list(angs, 12, SCOUT_FRACS, SCOUT_HALF)
	_case("scout: a held burst of 12 shots leaves at the brief's starting angles", why == "", why)
	_clear([s])
	# T5: two bursts after a full settle leave at the same 12 angles.
	sc = _scene("fighter")
	s = sc[0]
	g = sc[1]
	var first := _angs(_burst(s, g, 12))
	_up(s, 48)
	var second := _angs(_burst(s, g, 12))
	why = _why_not_same(first, second, 12, NOSE_TOL)
	_case("fighter: two held bursts after a full settle leave at the same 12 angles", why == "", why)
	_clear([s])
	# T6: the angles do not depend on the seed.
	sc = _scene("fighter")
	s = sc[0]
	g = sc[1]
	seed(1)
	first = _angs(_burst(s, g, 12))
	_up(s, 48)
	seed(2)
	second = _angs(_burst(s, g, 12))
	why = _why_not_same(first, second, 12, NOSE_TOL)
	_case("fighter: the angles do not depend on the seed", why == "", why)
	_clear([s])
	# T7: no shot of a 30-shot burst is wider than half the spread.
	sc = _scene("fighter")
	s = sc[0]
	g = sc[1]
	angs = _angs(_burst(s, g, 30))
	why = ""
	if angs.size() != 30:
		why = "read %d shots, wanted 30" % angs.size()
	else:
		for i in angs.size():
			if absf(float(angs[i])) > FIGHTER_HALF + NOSE_TOL:
				why = "shot %d left %.6f rad off the nose, more than %.6f" % [i + 1, float(angs[i]), FIGHTER_HALF]
				break
	_case("fighter: no shot of a 30-shot held burst leaves wider than half the spread", why == "", why, "30 shots read")
	_clear([s])


## The settle cases: after the wait and the settle the next shot is tight again; let go for less
## than the wait and the next shot is still open.
func _cases_settle() -> void:
	var sc := _scene("fighter")
	var s: Ship = sc[0]
	var g: WeaponMount = sc[1]
	var pre := _burst(s, g, 12).size()
	_up(s, SETTLE_TICKS)
	var angs := _angs(_burst(s, g, 1))
	var why := _why_not_nose(angs, 1, NOSE_TOL)
	if pre != 12:
		why = "the opening burst read %d shots, wanted 12" % pre
	_case("fighter: after the wait and the settle the next shot is tight again", why == "", why)
	_clear([s])
	sc = _scene("fighter")
	s = sc[0]
	g = sc[1]
	pre = _burst(s, g, 12).size()
	_up(s, 12)
	angs = _angs(_burst(s, g, 1))
	why = ""
	if pre != 12:
		why = "the opening burst read %d shots, wanted 12" % pre
	elif angs.size() != 1:
		why = "read %d shots, wanted 1" % angs.size()
	elif absf(float(angs[0])) <= 0.1 * FIGHTER_HALF:
		why = "the shot left %.6f rad off the nose, within %.6f" % [float(angs[0]), 0.1 * FIGHTER_HALF]
	_case("fighter: let go for less than the wait and the next shot is still open", why == "", why)
	_clear([s])


## The tap case (T13): two shots, a pause of TAP_UP_TICKS, two shots, the same pause; the next shot
## must still be open, because the pause is close to the wait.
func _case_taps() -> void:
	var sc := _scene("fighter")
	var s: Ship = sc[0]
	var g: WeaponMount = sc[1]
	var n1 := _burst(s, g, 2).size()
	_up(s, TAP_UP_TICKS)
	var n2 := _burst(s, g, 2).size()
	_up(s, TAP_UP_TICKS)
	var angs := _angs(_burst(s, g, 1))
	var why := ""
	if n1 != 2 or n2 != 2:
		why = "the two taps read %d and %d shots, wanted 2 each" % [n1, n2]
	elif angs.size() != 1:
		why = "read %d shots, wanted 1" % angs.size()
	elif absf(float(angs[0])) <= 0.1 * FIGHTER_HALF:
		why = "the shot after two taps left %.6f rad off the nose, within %.6f" % [float(angs[0]), 0.1 * FIGHTER_HALF]
	_case("fighter: two taps of 2 shots with a short pause leave the next shot open", why == "", why)
	_clear([s])


## The empty-battery cases: a held trigger does not open the spray, a released trigger still settles.
func _cases_empty_battery() -> void:
	# T11: from a settled state, hold the trigger with an empty battery.
	var sc := _scene("fighter")
	var s: Ship = sc[0]
	var g: WeaponMount = sc[1]
	var pre := _burst(s, g, 12).size()
	_up(s, SETTLE_TICKS)
	var before := _f(g, "spray_n")
	var name11 := "fighter: a held trigger with an empty battery does not open the spray"
	if pre != 12:
		_case(name11, false, "the opening burst read %d shots, wanted 12" % pre)
	elif before != 0.0:
		_case(name11, false, "spray_n is %s after the settle, wanted 0.0 (missing reads -1)" % str(before))
	else:
		s.controls.fire = true
		var jumps := 0
		for _i in 60:
			s.energy.value = 0.0
			var c0 := g.cd
			_step([s])
			if g.cd > c0 + 0.0001:
				jumps += 1
		s.controls.fire = false
		var after := _f(g, "spray_n")
		var why11 := ""
		if jumps != 0:
			why11 = "%d rounds left with an empty battery, wanted 0" % jumps
		elif after != 0.0:
			why11 = "spray_n is %s after 60 held ticks with an empty battery, wanted 0.0" % str(after)
		_case(name11, why11 == "", why11)
	_clear([s])
	# T12: release the trigger with an empty battery, then fire once with a full one.
	sc = _scene("fighter")
	s = sc[0]
	g = sc[1]
	pre = _burst(s, g, 12).size()
	_up(s, SETTLE_TICKS, true)
	s.fill_energy()
	var angs := _angs(_burst(s, g, 1))
	var why := _why_not_nose(angs, 1, NOSE_TOL)
	if pre != 12:
		why = "the opening burst read %d shots, wanted 12" % pre
	_case("fighter: a released trigger with an empty battery still settles", why == "", why)
	_clear([s])


## The control: the Logistics corvette's turret still has its random spread.
func _case_control() -> void:
	var sc := _scene("logistics")
	var ls: Ship = sc[0]
	ls.controls.aim_point = _home + Vector2(1500.0, 0.0)
	_case("control: the Logistics corvette's light turret still has its random spread", _varies(ls, ls.mounts[0] as WeaponMount), "all shots left in one direction")
	_clear([ls])


## The leak control (T14): the Logistics corvette's light turret has no spray. After a warm-up burst and
## a full settle, two bursts of 10 shots must not repeat one another shot for shot; a spray would
## repeat (the same table every burst), random spread does not.
func _case_control_repeat() -> void:
	var sc := _scene("logistics")
	var ls: Ship = sc[0]
	var g: WeaponMount = sc[1]
	ls.controls.aim_point = _home + Vector2(1500.0, 0.0)
	_burst(ls, g, 4)
	_up(ls, 48)
	var first := _angs(_burst(ls, g, 10))
	_up(ls, 48)
	var second := _angs(_burst(ls, g, 10))
	var why := ""
	if first.size() != 10 or second.size() != 10:
		why = "read %d and %d shots, wanted 10 each" % [first.size(), second.size()]
	elif _why_not_same(first, second, 10, 1e-4) == "":
		why = "the two bursts left at the same angles within 1e-4 rad, shot for shot"
	_case("control: the Logistics corvette's light turret does not repeat its angles after a settle", why == "", why)
	_clear([ls])


## Hold the trigger on `s` and read the direction of the newest round after each shot of `gun`: true
## when the rounds do not all leave the same way.
func _varies(s: Ship, gun: WeaponMount) -> bool:
	s.controls.fire = true
	var pr := world.projectiles
	var dirs: Array = []
	for _i in 400:
		var c0 := gun.cd
		_step([s])
		if gun.cd > c0 + 0.0001 and pr.active.size() > 0:
			dirs.append((pr.vel[pr.active[pr.active.size() - 1]] as Vector2).angle())
		if dirs.size() >= 8:
			break
	s.controls.fire = false
	if dirs.size() < 3:
		return false
	var lo: float = dirs.min()
	var hi: float = dirs.max()
	return hi - lo > 0.0001


## The PROBE lines: the 12 angles of a held burst and the hits of a 20-shot burst at 300 and 600
## units, for the Fighter and then the Scout. They report numbers only.
func _probe() -> void:
	for hid: String in ["fighter", "scout"]:
		var sc := _scene(hid)
		var s: Ship = sc[0]
		var g: WeaponMount = sc[1]
		var rounds := _burst(s, g, 20)
		var parts: PackedStringArray = []
		for i in mini(12, rounds.size()):
			parts.append("%.5f" % float(rounds[i]["ang"]))
		print("trigger_spray_check: PROBE %s angles %s" % [hid, " ".join(parts)])
		var wr := float(g.def.get("radius", 3.0))
		var r := _fighter_r + wr
		for d in [300, 600]:
			var target := s.global_position + Vector2(float(d), 0.0)
			var hits2 := _hits(rounds, 2, target, r)
			var hits5 := _hits(rounds, 5, target, r)
			var hits20 := _hits(rounds, 20, target, r)
			print("trigger_spray_check: PROBE %s at %d: first 2 hit %d/2, first 5 hit %d/5, 20 held hit %d/20 (circle %.2f)" % [hid, d, hits2, hits5, hits20, r])
		_clear([s])


## How many of the first `n` of `rounds` pass within `r` of `target` (the round's line, going
## forward from where it started).
func _hits(rounds: Array, n: int, target: Vector2, r: float) -> int:
	var hit := 0
	for i in mini(n, rounds.size()):
		var o: Vector2 = rounds[i]["pos"]
		var dir: Vector2 = rounds[i]["dir"]
		var to_t := target - o
		if dir.dot(to_t) > 0.0 and absf(dir.cross(to_t)) <= r:
			hit += 1
	return hit

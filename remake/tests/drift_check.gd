extends Node
## WHAT THIS IS: the check for the Fighter's drift (flight stage S3, steps M1 and M1B): a drift cuts the main engine,
## keeps the velocity and turns the nose faster, at an energy price. A human drifts with Shift held and W and S let go;
## the computer's Fighter drifts too, by its own rule; no other hull and no ship with no controller ever does; and a
## drift works only at or above a share of the hull's normal top speed. It prints one REACHED line per flown case, then
## "drift_check: N checks, K failures" (and, only when K is 0, "drift_check: 0 failures").
##
## HOW IT WORKS: it freezes the match, launches pilot ships and flies them through the real flight function
## (ShipFlight.fly, one 1/60 s step at a time), as tests/stern_kick_check.gd does. A "human" ship gets a
## PlayerController as its controller, which is run once with the keys pressed (it writes the controls), a "none" ship
## has no controller, and a computer pilot's ship has its live PilotAI, whose steer() a case calls itself. The groups:
## (data) the Fighter's handling row has the three drift keys and no other hull has one (10 checks); (human) the move and
## its limits on a human Fighter: 0.9 of top speed, the nose told to point 170 degrees away, 15 ticks (11 checks);
## (part) the Vector drive (1 check); (trigger) the speed a drift needs, the drift intent and a replay (5 checks);
## (inert) a ship with no controller never drifts (1 check); (computer) when the computer's Fighter starts, holds and ends
## a drift, and who never does (16 checks); (escape) its break turn (3 checks); (repairs) the rock look-ahead, a changed
## target, the wait and a new launch, braking tail first, structures ahead, and boost against drift (h1 to h11, 11
## checks). EXPECTED_CHECKS is the number of checks the run must make (10 + 11 + 1 + 5 + 1 + 16 + 3 + 11 = 58): a
## different count is itself a failure, so a check that quietly stops running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --seed=1 --no-pilots --no-jungle --no-admiral-ai --test=drift_check
##
## WHO USES IT: main.gd loads it for --test=drift_check; a check list may run it. It changes only units of a frozen
## match that is thrown away.

## The step of the flight, in seconds (the probe's: 60 steps a second).
const DT := 1.0 / 60.0
## How far away (world units) the spot the nose is told to point at is put.
const FAR := 1000000.0
## How many checks one run must make.
const EXPECTED_CHECKS := 58
## The length of a short run, in ticks (a quarter of a second).
const TICKS := 15
## The start speed of a run, as a share of the ship's top speed (above the drift's 0.8).
const SPEED_FRAC := 0.9
## How far round (degrees) the nose is told to point: far enough that no run reaches it.
const FACE_DEG := 170.0
## A target 500 units behind the nose a computer case starts with (it points right).
const BEHIND := Vector2(-500.0, 0.0)
## A target 500 units ahead of that nose.
const AHEAD := Vector2(500.0, 0.0)

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## Where the ships are flown: open ground between the lanes.
var _home := Vector2.ZERO
## One launched ship per hull, flown again and again (a run puts it back at the start).
var _ships := {}
## The two ships of the computer case that is on (taken out of the match by the next).
var _out: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	_home = Vector2(MapLayout.CX, MapLayout.H * 0.3)
	world.set_physics_process(false)
	_run.call_deferred()


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_check_data()
	_check_human()
	_check_part()
	_check_trigger()
	_check_inert()
	_check_computer()
	_check_escape()
	_check_repairs()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("drift_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("drift_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("drift_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("drift_check: FAIL %s" % what)


## Launch a pilot ship of hull `hid` for team 0 with nobody at the controls.
func _launch(hid: String) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), 0, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	return s


## Launch a pilot ship of hull `hid` flown by a live computer pilot's brain (the controller World.launch gives it).
func _launch_ai(hid: String) -> Ship:
	var p := PilotProfile.new("ai-" + hid, 0, 20 + world.profiles.size(), false)
	p.hull_id = hid
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	return world.launch(p)


## The one launched ship of hull `hid` (made the first time it is asked for).
func _ship_of(hid: String) -> Ship:
	if not _ships.has(hid):
		_ships[hid] = _launch(hid)
	return _ships[hid] as Ship


## Put ship `s` at its start: at home, nose to the right, going `speed_frac` of its top speed along the nose, the parts `mods` (none by default),
## the stats worked out again, every engine and spin state cleared (a ship of the line keeps its swivel and spin from the run
## before, which would make two runs of one hull differ for no reason), the battery full (or `energy` when it is not
## negative) and the controls set: `forward`, `boost`, flight assist on, the face point far away at FACE_DEG.
func _reset(s: Ship, speed_frac: float, boost: bool, forward: float, energy: float, mods: Array = []) -> void:
	s.modules.assign(mods)
	s.global_position = _home
	s.rotation = 0.0
	s.emp_t = 0.0
	s.special_t = 0.0
	s.recompute_stats(true)
	s.throttle = 0.0
	s.swivel = 0.0
	s.ang_vel = 0.0
	s.toe = 0.0
	s.brake_t = 0.0
	s.engine_help = false
	s.swivel_hold_t = 0.0
	s.kick_keys = false
	# The straight run and the wait after a drift are cleared too: a run would otherwise inherit them from the one before.
	s.straight_t = 0.0
	s.drift_wait_t = 0.0
	s.drifting = false
	s.velocity = Vector2(speed_frac * s.f_max, 0.0)
	s.energy.value = s.energy.max_value if energy < 0.0 else energy
	var c := s.controls
	c.clear_edges()
	c.forward = forward
	c.strafe = 0.0
	c.boost = boost
	c.fire = false
	c.assist = true
	c.face_point = _home + Vector2.from_angle(deg_to_rad(FACE_DEG)) * FAR
	c.aim_point = c.face_point


## Fly ship `s` for `ticks` steps (the real ShipFlight.fly, then the move a match does when nothing is in the way) and
## answer what is left: the nose angle "rot" (radians), the velocity "vel", the start speed "v0" and the energy spent.
func _fly(s: Ship, ticks: int) -> Dictionary:
	var v0 := s.velocity.length()
	var e0 := s.energy.value
	for _i in ticks:
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT
	return {"rot": Util.wrap_angle(s.rotation), "vel": s.velocity, "v0": v0, "spent": e0 - s.energy.value}


## One run of hull `hid`: `who` is "human" (a PlayerController is the controller) or "none" (no controller); the start
## speed, the buttons, the battery (negative = full), the length in ticks and the stat "drift_pct" (0.0 = not added).
func _run_one(hid: String, who: String, speed_frac: float, boost: bool, forward: float, energy: float, ticks: int, drift_pct: float = 0.0, mods: Array = []) -> Dictionary:
	var s := _ship_of(hid)
	_reset(s, speed_frac, boost, forward, energy, mods)
	if drift_pct != 0.0:
		s.stats.add_dict({"drift_pct": drift_pct})
	s.controller = PlayerController.new(world) if who == "human" else null
	if who == "human":
		_keys(s, boost, forward)
	return _fly(s, ticks)


## True when runs `a` and `b` ended in the same state: the nose, the velocity and the energy spent.
func _same(a: Dictionary, b: Dictionary) -> bool:
	var va: Vector2 = a["vel"]
	var vb: Vector2 = b["vel"]
	return absf(Util.wrap_angle(float(a["rot"]) - float(b["rot"]))) < 1.0e-6 and (va - vb).length() < 1.0e-3 and absf(float(a["spent"]) - float(b["spent"])) < 1.0e-6


## How far round the nose of run `r` turned, in degrees (always positive).
func _turn_deg(r: Dictionary) -> float:
	return absf(rad_to_deg(float(r["rot"])))


## Do the controls of `s` ask for a drift? (get(): the field is not there before this build.)
func _asks(s: Ship) -> bool:
	var v: Variant = s.controls.get("drift")
	return v != null and bool(v)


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


## Take ship `u` out of the match.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## A computer pilot's ship of hull `hid` alone at home with its Fighter target (nobody flies it): nose to the right at SPEED_FRAC of
## its top speed, the battery full, the Snap on cooldown, the skill `skill`. {} when a ship did not launch.
func _rig(skill: float = 0.95, hid: String = "fighter") -> Dictionary:
	for u: Unit in _out:
		_put(u)
	_out.clear()
	var s := _launch_ai(hid)
	if s == null:
		return {}
	var brain := s.controller as PilotAI
	var p := PilotProfile.new("foe", 1, 20 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	var foe := world.launch(p)
	if foe == null:
		_put(s)
		return {}
	foe.controller = null
	_out = [s, foe]
	brain._reset_after_launch()
	brain.skill = skill
	brain.orbit = 1.0
	_reset(s, SPEED_FRAC, false, 0.0, -1.0)
	s.special_cd = 30.0
	return {"ship": s, "foe": foe, "brain": brain}


## One tick of rig `b`: the clock, the target put at `off` from the ship (Vector2.ZERO: 500 behind its nose as it is now), the brain
## steers, the ship flies. `pin`: the place (home), the speed and the battery are put back first. `seen`: the ship's team sees the
## target (the frozen match never works sight out, so the case sets it). Returns what the brain asked for.
func _tick(b: Dictionary, off: Vector2, pin: bool, seen: bool = true) -> Dictionary:
	var s: Ship = b["ship"]
	var foe: Ship = b["foe"]
	var brain: PilotAI = b["brain"]
	world.time += DT
	if pin:
		s.global_position = _home
		s.velocity = Vector2(SPEED_FRAC * s.f_max, 0.0)
		s.energy.value = s.energy.max_value
	foe.global_position = s.global_position + (off if off != Vector2.ZERO else -Vector2.from_angle(s.rotation) * 500.0)
	foe.velocity = Vector2.ZERO
	foe.visible_mask = (1 << s.team) if seen else 0
	brain.target = foe
	brain.combat.steer(s)
	var c := s.controls
	var out := {"drift": _asks(s), "forward": c.forward, "strafe": c.strafe, "boost": c.boost, "special": c.special}
	ShipFlight.fly(s, DT)
	s.global_position += s.velocity * DT
	c.clear_edges()
	return out


## The first place of a grid round the middle of the map that has no rock near: the search of tests/bot_tactics_check.gd
## _find_open(), copied.
func _open_ground() -> Vector2:
	var cands: Array[Vector2] = []
	for iy in 51:
		for ix in 51:
			cands.append(Vector2(MapLayout.CX + float(ix - 25) * 400.0, MapLayout.CY + float(iy - 25) * 400.0))
	for need: float in [1800.0, 1500.0, 1200.0, 1000.0, 800.0, 600.0, 450.0]:
		for p: Vector2 in cands:
			if not world.asteroids.blocked(p, need):
				print("drift_check: REACHED open ground at %d,%d, no rock within %d" % [roundi(p.x), roundi(p.y), roundi(need)])
				return p
	return cands[1300]


## Fly ship `s` for `ticks` steps as a match steps it: `ask` works the controls, the flight flies, the ship moves, the edges are
## cleared. Returns the nose angle "rot" (radians) and the energy spent.
func _stepped(s: Ship, ticks: int, ask: Callable) -> Dictionary:
	var e0 := s.energy.value
	for _i in ticks:
		ask.call()
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT
		s.controls.clear_edges()
	return {"rot": Util.wrap_angle(s.rotation), "spent": e0 - s.energy.value}


## Group (data): 10 checks, one per hull of Ships.ORDER.
func _check_data() -> void:
	for hid: String in Ships.ORDER:
		var row: Dictionary = Handling.row(hid)
		var ok := false
		if hid == "fighter":
			ok = absf(float(row.get("drift_turn", 0.0)) - 2.5) < 1.0e-9 and absf(float(row.get("drift_drain", 0.0)) - 6.0) < 1.0e-9 and absf(float(row.get("drift_min", 0.0)) - 0.8) < 1.0e-9
		else:
			ok = not row.has("drift_turn") and not row.has("drift_drain") and not row.has("drift_min")
		_expect(ok, "drift row of %s: turn %s, drain %s, min %s" % [hid, str(row.get("drift_turn", "none")), str(row.get("drift_drain", "none")), str(row.get("drift_min", "none"))])


## Group (human): 11 checks on a human Fighter (checks 11 to 21).
func _check_human() -> void:
	var plain := _run_one("fighter", "human", SPEED_FRAC, false, 0.0, -1.0, TICKS)
	var drift := _run_one("fighter", "human", SPEED_FRAC, true, 0.0, -1.0, TICKS)
	var dv: Vector2 = drift["vel"]
	var pv: Vector2 = plain["vel"]
	var v0 := float(drift["v0"])
	var ratio := _turn_deg(drift) / maxf(_turn_deg(plain), 0.0001)
	print("drift_check: REACHED human Fighter drift: nose turned %.1f degrees against the plain turn's %.1f (x%.2f), speed %.1f of %.1f (plain turn %.1f), travel direction %.2f degrees" % [_turn_deg(drift), _turn_deg(plain), ratio, dv.length(), v0, pv.length(), rad_to_deg(dv.angle())])
	_expect(ratio >= 2.3 and ratio <= 2.7, "human Fighter drift turns the nose 2.3 to 2.7 times as far as the plain turn: x%.2f" % ratio)
	_expect(dv.length() >= 0.99 * v0 and pv.length() < 0.97 * v0, "human Fighter drift keeps the speed: %.1f of %.1f (the plain turn keeps %.1f)" % [dv.length(), v0, pv.length()])
	_expect(absf(rad_to_deg(dv.angle())) < 1.0, "human Fighter drift keeps the direction of travel: %.2f degrees" % rad_to_deg(dv.angle()))
	var long_run := _run_one("fighter", "human", SPEED_FRAC, true, 0.0, -1.0, 30)
	var spent := float(long_run["spent"])
	print("drift_check: REACHED human Fighter drift energy: %.3f spent in 30 ticks" % spent)
	_expect(spent >= 2.95 and spent <= 3.05, "human Fighter drift costs 6 energy a second: %.3f in 30 ticks" % spent)
	var boosted := _run_one("fighter", "human", SPEED_FRAC, true, 0.0, -1.0, TICKS, 0.2)
	var ratio2 := _turn_deg(boosted) / maxf(_turn_deg(plain), 0.0001)
	print("drift_check: REACHED drift_pct 0.2: the drift turn is x%.2f the plain turn" % ratio2)
	_expect(ratio2 >= 2.8 and ratio2 <= 3.2, "drift_pct 0.2 makes the drift turn 2.8 to 3.2 times the plain turn: x%.2f" % ratio2)
	var w_human := _run_one("fighter", "human", SPEED_FRAC, true, 1.0, -1.0, TICKS)
	var w_none := _run_one("fighter", "none", SPEED_FRAC, true, 1.0, -1.0, TICKS)
	_expect(_same(w_human, w_none), "W with Shift is the boost, not a drift: the human and the ship with no controller differ")
	var s_human := _run_one("fighter", "human", SPEED_FRAC, true, -1.0, -1.0, TICKS)
	var s_none := _run_one("fighter", "none", SPEED_FRAC, true, -1.0, -1.0, TICKS)
	_expect(_same(s_human, s_none), "S with Shift is no drift: the human and the ship with no controller differ")
	var slow_on := _run_one("fighter", "human", 0.5, true, 0.0, -1.0, TICKS)
	var slow_off := _run_one("fighter", "human", 0.5, false, 0.0, -1.0, TICKS)
	_expect(_same(slow_on, slow_off), "below 0.8 of top speed there is no drift: Shift changed the flight at half speed")
	var low_on := _run_one("fighter", "human", SPEED_FRAC, true, 0.0, 1.0, TICKS)
	var low_off := _run_one("fighter", "human", SPEED_FRAC, false, 0.0, 1.0, TICKS)
	_expect(_same(low_on, low_off) and float(low_on["spent"]) == 0.0, "with 1 energy there is no drift: Shift changed the flight or spent %.3f" % float(low_on["spent"]))
	var bad: Array[String] = []
	for hid: String in Ships.ORDER:
		if hid == "fighter":
			continue
		var on := _run_one(hid, "human", SPEED_FRAC, true, 0.0, -1.0, TICKS)
		var off := _run_one(hid, "human", SPEED_FRAC, false, 0.0, -1.0, TICKS)
		if not _same(on, off):
			bad.append(hid)
	_expect(bad.is_empty(), "no other hull drifts with a human at the controls: %s" % str(bad))
	var soft := _run_one("fighter", "human", SPEED_FRAC, true, 0.15, -1.0, TICKS)
	var sv: Vector2 = soft["vel"]
	var ratio3 := _turn_deg(soft) / maxf(_turn_deg(plain), 0.0001)
	_expect(ratio3 >= 2.3 and ratio3 <= 2.7 and sv.length() <= float(soft["v0"]), "a W under 0.2 with Shift is still a drift: turn x%.2f, speed %.1f of %.1f" % [ratio3, sv.length(), float(soft["v0"])])


## Check 24 (CS4a slice 1): the Vector drive's stat "drift_pct" reaches the drift. A human Fighter with the part fitted drifts 2.35
## to 2.65 times as far as its own plain turn with the part fitted (2.5 from the row, the part's turning bonus counted once; the
## part's turn and top speed change both runs alike). The part takes a tenth off the top speed (512 becomes 460.8), so the run starts
## at 0.9 x 460.8 = 414.7, only 5.1 above the drift's gate of 409.6. The part is set as the ship's list of parts: no shop and no sale
## is involved.
func _check_part() -> void:
	var plain := _run_one("fighter", "human", SPEED_FRAC, false, 0.0, -1.0, TICKS, 0.0, ["vector_drive"])
	var drift := _run_one("fighter", "human", SPEED_FRAC, true, 0.0, -1.0, TICKS, 0.0, ["vector_drive"])
	var ratio := _turn_deg(drift) / maxf(_turn_deg(plain), 0.0001)
	print("drift_check: REACHED Vector drive fitted: the drift turn is x%.2f the plain turn (parts %s)" % [ratio, str(_ship_of("fighter").modules)])
	_expect(ratio >= 2.35 and ratio <= 2.65, "the Vector drive's drift_pct reaches the drift: the drift turn is x%.2f the plain turn, wanted 2.35 to 2.65 (start speed %.1f, gate %.1f)" % [ratio, float(drift["v0"]), ShipFlight.drift_floor(_ship_of("fighter"))])


## Group (trigger): 5 checks (38 to 42): the speed a drift needs is a fixed share of the hull's normal top speed (whatever the ship's
## parts and energy routing), the drift is an intent on the controls that a ship with no controller flies too, and a replay works it out
## from the recorded keys.
func _check_trigger() -> void:
	var s := _ship_of("fighter")
	# 38: the Vector drive fitted raises the top speed, not the speed a drift needs.
	_reset(s, SPEED_FRAC, false, 0.0, -1.0, ["vector_drive"])
	var top := s.f_max
	var share := 390.0 / s.f_max
	var up := _run_one("fighter", "human", share, false, 0.0, -1.0, TICKS, 0.0, ["vector_drive"])
	var held := _run_one("fighter", "human", share, true, 0.0, -1.0, TICKS, 0.0, ["vector_drive"])
	print("drift_check: REACHED 38 the Vector drive at 390: top speed %.2f, turn %.1f degrees with Shift against %.1f without" % [top, _turn_deg(held), _turn_deg(up)])
	_expect(top < 487.5 and _same(held, up), "38: at 390 with the Vector drive fitted there is no drift: top speed %.2f, turn %.1f degrees with Shift against %.1f without, spent %.3f" % [top, _turn_deg(held), _turn_deg(up), float(held["spent"])])
	# 39: the intent alone, with no controller, and its release.
	var plain := _run_one("fighter", "none", SPEED_FRAC, false, 0.0, -1.0, TICKS)
	_reset(s, SPEED_FRAC, false, 0.0, -1.0)
	s.controller = null
	var r := _stepped(s, TICKS, func() -> void: s.controls.set("drift", true))
	var asked := _asks(s)
	var q := _stepped(s, 1, func() -> void: pass)
	var ratio := _turn_deg(r) / maxf(_turn_deg(plain), 0.0001)
	print("drift_check: REACHED 39 the intent with no controller: turn x%.2f the plain turn, still asked %s, spent after %.3f" % [ratio, str(asked), float(q["spent"])])
	_expect(ratio >= 2.3 and ratio <= 2.7 and not asked and float(q["spent"]) == 0.0, "39: the intent drifts a ship with no controller and ends when let go: turn x%.2f, still asked %s, spent after %.3f" % [ratio, str(asked), float(q["spent"])])
	# 40: a replay of recorded keys, and the recorded release.
	_reset(s, SPEED_FRAC, true, 0.0, -1.0)
	var rec := ReplayPlayer.new()
	rec.data = {"controls": [[0, s.profile.slot, HumanLines.controls_body(s.controls)]], "commands": []}
	s.controller = PlayerController.new(world)
	world.orders.replaying = true
	world.orders.replay = rec
	s.controls.boost = false
	var rp := _stepped(s, TICKS, func() -> void: s.controller.update(s, DT))
	s.controls.boost = false
	(rec.data["controls"] as Array).append([0, s.profile.slot, HumanLines.controls_body(s.controls)])
	s.controller.update(s, DT)
	var asked_rp := _asks(s)
	var q_rp := _stepped(s, 1, func() -> void: pass)
	world.orders.replaying = false
	world.orders.replay = null
	var ratio_rp := _turn_deg(rp) / maxf(_turn_deg(plain), 0.0001)
	print("drift_check: REACHED 40 a replay: turn x%.2f the plain turn, still asked %s, spent after %.3f" % [ratio_rp, str(asked_rp), float(q_rp["spent"])])
	_expect(ratio_rp >= 2.3 and ratio_rp <= 2.7 and not asked_rp and float(q_rp["spent"]) == 0.0, "40: a replay drifts from the recorded keys and ends when they do: turn x%.2f, still asked %s, spent after %.3f" % [ratio_rp, str(asked_rp), float(q_rp["spent"])])
	# 41: energy to weapons lowers the top speed, not the speed a drift needs.
	s.energy.mode = Rules.ENERGY_WEAPONS
	_reset(s, 0.0, false, 0.0, -1.0)
	top = s.f_max
	share = 390.0 / s.f_max
	up = _run_one("fighter", "human", share, false, 0.0, -1.0, TICKS)
	held = _run_one("fighter", "human", share, true, 0.0, -1.0, TICKS)
	s.energy.mode = Rules.ENERGY_BALANCED
	print("drift_check: REACHED 41 energy to weapons at 390: top speed %.2f, turn %.1f degrees with Shift against %.1f without" % [top, _turn_deg(held), _turn_deg(up)])
	_expect(top < 487.5 and _same(held, up), "41: at 390 with energy to weapons there is no drift: top speed %.2f, turn %.1f degrees with Shift against %.1f without, spent %.3f" % [top, _turn_deg(held), _turn_deg(up), float(held["spent"])])
	# 42: energy to thrusters raises the top speed, not the speed a drift needs.
	s.energy.mode = Rules.ENERGY_THRUSTERS
	_reset(s, 0.0, false, 0.0, -1.0)
	top = s.f_max
	share = 420.0 / s.f_max
	up = _run_one("fighter", "human", share, false, 0.0, -1.0, TICKS)
	held = _run_one("fighter", "human", share, true, 0.0, -1.0, TICKS)
	s.energy.mode = Rules.ENERGY_BALANCED
	var ratio_th := _turn_deg(held) / maxf(_turn_deg(up), 0.0001)
	print("drift_check: REACHED 42 energy to thrusters at 420: top speed %.2f, the drift turn is x%.2f the plain turn" % [top, ratio_th])
	_expect(top > 525.0 and ratio_th >= 2.3 and ratio_th <= 2.7, "42: at 420 with energy to thrusters the drift is there: top speed %.2f, turn x%.2f" % [top, ratio_th])


## Group (inert): 1 check (22): a ship with no controller never drifts by holding the boost.
func _check_inert() -> void:
	var on := _run_one("fighter", "none", SPEED_FRAC, true, 0.0, -1.0, TICKS)
	var off := _run_one("fighter", "none", SPEED_FRAC, false, 0.0, -1.0, TICKS)
	_expect(_same(on, off), "a ship with no controller never drifts (Shift held, no W): its flight differs from Shift up")


## Group (computer): 16 checks (23, 25 to 34 and 43 to 47) on a live computer pilot's Fighter on clear ground.
func _check_computer() -> void:
	_home = _open_ground()
	for u: Unit in _ships.values():
		_put(u)
	_case_start()
	_case_quiet(25, "a target ahead", _rig(), AHEAD)
	_case_hold()
	var slow := _rig()
	if not slow.is_empty():
		(slow["ship"] as Ship).velocity = Vector2(390.0, 0.0)
	_case_quiet(27, "at 390, under the drift's speed", slow, BEHIND)
	var low := _rig()
	if not low.is_empty():
		(low["ship"] as Ship).energy.value = 7.9
	_case_quiet(28, "with 7.9 energy", low, BEHIND)
	var snap := _rig()
	if not snap.is_empty():
		(snap["ship"] as Ship).special_cd = 0.0
	_case_quiet(29, "the Snap ready (it is used)", snap, BEHIND, true, true)
	_case_quiet(30, "a target 1000 behind", _rig(), Vector2(-1000.0, 0.0))
	_case_stops()
	_case_wait()
	_case_longest()
	_case_slow_energy()
	var wingman := _rig()
	if not wingman.is_empty():
		(wingman["brain"] as PilotAI).profile.slot = Squads.CREW_SLOT_BASE
	_case_quiet(43, "a wingman", wingman, BEHIND)
	var squadron := _rig()
	if not squadron.is_empty():
		(squadron["brain"] as PilotAI).profile.slot = Squads.CREW_SLOT_YARD
	_case_quiet(44, "a squadron ship", squadron, BEHIND)
	_case_quiet(45, "a target its team does not see", _rig(), BEHIND, false)
	_case_sight_lost()
	_case_slow_ask()


## Check `n`: one tick of rig `b` with the target at `off` asks for no drift (and, with `special`, asks for the special).
func _case_quiet(n: int, what: String, b: Dictionary, off: Vector2, seen: bool = true, special: bool = false) -> void:
	if b.is_empty():
		_expect(false, "%d: a ship did not launch" % n)
		return
	var r := _tick(b, off, false, seen)
	print("drift_check: REACHED %d %s: drift %s, special %s" % [n, what, str(r["drift"]), str(r["special"])])
	_expect(not bool(r["drift"]) and (not special or bool(r["special"])), "%d: %s: no drift wanted: drift %s, special %s" % [n, what, str(r["drift"]), str(r["special"])])


## Check 23: a target behind starts a drift, with W let go and no boost and no slide.
func _case_start() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "23: a ship did not launch")
		return
	var r := _tick(b, BEHIND, false)
	print("drift_check: REACHED 23 a target behind: %s" % str(r))
	_expect(bool(r["drift"]) and float(r["forward"]) == 0.0 and float(r["strafe"]) == 0.0 and not bool(r["boost"]), "23: a target behind starts a drift with W let go: %s" % str(r))


## Check 26: the drift holds for a quarter of a second, keeps the speed and costs the drift's energy.
func _case_hold() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "26: a ship did not launch")
		return
	var s: Ship = b["ship"]
	var v0 := s.velocity.length()
	var e0 := s.energy.value
	var drifted := 0
	for _i in TICKS:
		if bool(_tick(b, BEHIND, false)["drift"]):
			drifted += 1
	var spent := e0 - s.energy.value
	var speed := s.velocity.length()
	print("drift_check: REACHED 26 held: %d of %d ticks drifted, speed %.1f of %.1f, spent %.3f" % [drifted, TICKS, speed, v0, spent])
	_expect(drifted == TICKS and speed >= 0.98 * v0 and spent >= 1.3 and spent <= 1.7, "26: the drift holds and keeps the speed: %d of %d ticks, speed %.1f of %.1f, spent %.3f" % [drifted, TICKS, speed, v0, spent])


## Where the target of checks 31 and 32 is on tick `i`: behind for the first 5 ticks, then ahead of the nose as it is.
func _behind_then_ahead(s: Ship, i: int) -> Vector2:
	return BEHIND if i <= 5 else Vector2.from_angle(s.rotation) * 500.0


## Check 31: the drift is held a moment after the nose has arrived, then it stops.
func _case_stops() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "31: a ship did not launch")
		return
	var at_12 := false
	var at_30 := false
	for i in range(1, 31):
		var on := bool(_tick(b, _behind_then_ahead(b["ship"], i), true)["drift"])
		if i == 12:
			at_12 = on
		elif i == 30:
			at_30 = on
	print("drift_check: REACHED 31 the nose arrives: drift on tick 12 %s, on tick 30 %s" % [str(at_12), str(at_30)])
	_expect(at_12 and not at_30, "31: a drift stops once the nose is on the target: drift on tick 12 %s, on tick 30 %s" % [str(at_12), str(at_30)])


## Check 32: after a drift ends a second passes before the next.
func _case_wait() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "32: a ship did not launch")
		return
	var first := false
	var n := -1
	for i in range(1, 41):
		var on := bool(_tick(b, _behind_then_ahead(b["ship"], i), true)["drift"])
		if i == 1:
			first = on
		elif not on:
			n = i
			break
	var early := 0
	var late := 0
	if first and n > 0:
		for k in _behind_ticks(b, 1, 75):
			if k <= 54:
				early += 1
			else:
				late += 1
	print("drift_check: REACHED 32 the wait: first tick drifted %s, ended on tick %d, then %d drift ticks in the first 54 and %d in the next 21" % [str(first), n, early, late])
	_expect(first and n > 0 and early == 0 and late > 0, "32: a second passes between two drifts: first %s, ended on tick %d, %d early and %d late drift ticks" % [str(first), n, early, late])


## The pinned ticks `from` to `to` of rig `b` with the target behind the nose: the numbers of the ticks that drifted.
func _behind_ticks(b: Dictionary, from: int, to: int) -> Array[int]:
	var on: Array[int] = []
	for i in range(from, to + 1):
		if bool(_tick(b, Vector2.ZERO, true)["drift"]):
			on.append(i)
	return on


## Check 33: no drift lasts longer than 1.2 seconds.
func _case_longest() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "33: a ship did not launch")
		return
	var first := false
	var k := -1
	for i in range(1, 121):
		var on := bool(_tick(b, Vector2.ZERO, true)["drift"])
		if i == 1:
			first = on
		if not on:
			k = i
			break
	print("drift_check: REACHED 33 the longest drift: first tick drifted %s, first tick without %d" % [str(first), k])
	_expect(first and k >= 72 and k <= 75, "33: a drift lasts 1.2 seconds at most: first tick drifted %s, first tick without %d" % [str(first), k])


## One unpinned tick with the target behind, then pinned ticks 2 to 75 behind the nose: the first tick that drifted, or -1.
func _first_drift(b: Dictionary) -> int:
	if bool(_tick(b, BEHIND, false)["drift"]):
		return 1
	var on := _behind_ticks(b, 2, 75)
	return on[0] if not on.is_empty() else -1


## Check 34: a pilot under the middle skill decides once a second, a better one at once.
func _case_slow_energy() -> void:
	var b := _rig(0.6)
	if b.is_empty():
		_expect(false, "34: a ship did not launch")
		return
	(b["ship"] as Ship).energy.value = 7.0
	var slow_at := _first_drift(b)
	var quick := _rig(0.95)
	if quick.is_empty():
		_expect(false, "34: a ship did not launch")
		return
	(quick["ship"] as Ship).energy.value = 7.0
	var one := bool(_tick(quick, BEHIND, false)["drift"])
	var two := bool(_tick(quick, Vector2.ZERO, true)["drift"])
	print("drift_check: REACHED 34 the deciding: skill 0.6 first drifts on tick %d; skill 0.95 tick 1 %s, tick 2 %s" % [slow_at, str(one), str(two)])
	_expect(slow_at >= 55 and slow_at <= 75 and two, "34: a slow pilot decides once a second: skill 0.6 first drift on tick %d, skill 0.95 on tick 2 %s" % [slow_at, str(two)])


## Check 46: a drift ends when the target is lost from sight, and the wait follows.
func _case_sight_lost() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "46: a ship did not launch")
		return
	var before := _behind_ticks(b, 1, 5)
	var gone := bool(_tick(b, Vector2.ZERO, true, false)["drift"])
	var after := _behind_ticks(b, 7, 26)
	print("drift_check: REACHED 46 sight lost: drift ticks before %s, on tick 6 %s, after %s" % [str(before), str(gone), str(after)])
	_expect(before.size() == 5 and not gone and after.is_empty(), "46: a drift ends when the target is lost: ticks before %s, on tick 6 %s, after %s" % [str(before), str(gone), str(after)])


## Check 47: a slow pilot books its next asking time before it reads whether a drift may start.
func _case_slow_ask() -> void:
	var b := _rig(0.6)
	if b.is_empty():
		_expect(false, "47: a ship did not launch")
		return
	(b["ship"] as Ship).velocity = Vector2(390.0, 0.0)
	var at := _first_drift(b)
	print("drift_check: REACHED 47 the asking time: skill 0.6, under the speed on tick 1, first drifts on tick %d" % at)
	_expect(at >= 55 and at <= 75, "47: a slow pilot that could not start on tick 1 asks again a second later: first drift on tick %d" % at)


## One tick of rig `b` inside a break turn (1.2 s, to side +1), the target 1000 behind.
func _break_tick(b: Dictionary) -> Dictionary:
	var brain: PilotAI = b["brain"]
	brain.combat.set("_break_until", world.time + 1.2)
	brain.combat.set("_break_side", 1.0)
	return _tick(b, Vector2(-1000.0, 0.0), false)


## Check `n`: rig `b` in a break turn drifts with W let go (`drifts`), or keeps the break's full thrust and boost.
func _case_break(n: int, what: String, b: Dictionary, drifts: bool) -> void:
	if b.is_empty():
		_expect(false, "%d: a ship did not launch" % n)
		return
	var r := _break_tick(b)
	var ok := bool(r["drift"]) and float(r["forward"]) == 0.0 and not bool(r["boost"])
	if not drifts:
		ok = not bool(r["drift"]) and float(r["forward"]) == 1.0 and bool(r["boost"])
	print("drift_check: REACHED %d %s: %s" % [n, what, str(r)])
	_expect(ok, "%d: %s: %s" % [n, what, str(r)])


## Group (escape): 3 checks (35 to 37): the computer Fighter's break turn drifts; a slow Fighter and another small craft boost.
func _check_escape() -> void:
	_case_break(35, "a Fighter's break turn drifts", _rig(), true)
	var slow := _rig()
	if not slow.is_empty():
		(slow["ship"] as Ship).velocity = Vector2(300.0, 0.0)
	_case_break(36, "a slow Fighter's break turn boosts", slow, false)
	_case_break(37, "a Scout's break turn boosts", _rig(0.95, "scout"), false)


## Group (repairs): 11 checks (h1 to h11), on clear ground, on an open lane and at structures.
func _check_repairs() -> void:
	_case_rock()
	_case_new_target()
	_case_cancelled()
	_case_relaunch()
	_case_braking()
	_case_hull()
	_case_turret()
	_case_double_pay()


## No rock search and no rock push for rig `b`, so a case is about its own thing alone.
func _still_rocks(b: Dictionary) -> void:
	var flight := (b["brain"] as PilotAI).flight
	flight.set("_rock_push", Vector2.ZERO)
	flight.set("_rock_t", 1000)


## Checks h1 and h2: the look-ahead at a rock of radius 150 whose middle is 380 ahead of a ship at 450, in a rock field of its
## own. Drifting, the push points away from the rock; not drifting, it is the push of the one spot 0.6 s ahead.
func _case_rock() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "h1: a ship did not launch")
		_expect(false, "h2: a ship did not launch")
		return
	var s: Ship = b["ship"]
	var brain: PilotAI = b["brain"]
	var real := world.asteroids
	var field := AsteroidField.new()
	add_child(field)
	field._add(_home + Vector2(380.0, 0.0), 150.0, false, Mulberry.new(1))
	field.queries.make_room(field.pos.size())
	world.asteroids = field
	var pushes: Array[Vector2] = []
	for drifts: bool in [true, false]:
		s.global_position = _home
		s.rotation = 0.0
		s.velocity = Vector2(450.0, 0.0)
		s.controls.set("drift", drifts)
		brain.flight.set("_rock_t", 0)
		brain.flight.avoid_rocks(s)
		pushes.append(brain.flight.get("_rock_push"))
		s.controls.clear_edges()
	world.asteroids = real
	field.queue_free()
	var one := -(150.0 + s.radius + 30.0 - 110.0)
	print("drift_check: REACHED h1 the rock while drifting: push %s" % str(pushes[0]))
	_expect(pushes[0].x < 0.0, "h1: while drifting the push points away from the rock: %s" % str(pushes[0]))
	print("drift_check: REACHED h2 the rock without a drift: push %s, wanted (%.1f, 0)" % [str(pushes[1]), one])
	_expect(absf(pushes[1].x - one) < 0.5 and absf(pushes[1].y) < 0.5, "h2: without a drift the push is the 0.6 s spot's: %s, wanted (%.1f, 0)" % [str(pushes[1]), one])


## Check h3: the target changes during a drift: the drift ends.
func _case_new_target() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "h3: a ship did not launch")
		return
	var first := bool(_tick(b, BEHIND, false)["drift"])
	var p := PilotProfile.new("foe2", 1, 20 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	var other := world.launch(p)
	if other == null:
		_expect(false, "h3: the second target did not launch")
		return
	other.controller = null
	_out.append(other)
	b["foe"] = other
	var second := bool(_tick(b, Vector2.ZERO, true)["drift"])
	print("drift_check: REACHED h3 a new target: drift before %s, on the new target %s" % [str(first), str(second)])
	_expect(first and not second, "h3: a new target ends the drift: before %s, on the new target %s" % [str(first), str(second)])


## Check h4: a drift that rock braking cancels before the flight takes it starts no waiting time.
func _case_cancelled() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "h4: a ship did not launch")
		return
	var flight := (b["brain"] as PilotAI).flight
	flight.set("_rock_push", Vector2(-100.0, 0.0))
	flight.set("_rock_t", 1000)
	var r := _tick(b, BEHIND, false)
	_still_rocks(b)
	var next := bool(_tick(b, Vector2.ZERO, true)["drift"])
	print("drift_check: REACHED h4 cancelled by rock braking: drift %s, forward %.2f, on the next tick %s" % [str(r["drift"]), float(r["forward"]), str(next)])
	_expect(not bool(r["drift"]) and float(r["forward"]) < -0.2 and next, "h4: a cancelled drift starts no wait: tick 1 drift %s forward %.2f, tick 2 drift %s" % [str(r["drift"]), float(r["forward"]), str(next)])


## Check h5: a pilot that died in a drift may drift again right after its launch.
func _case_relaunch() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "h5: a ship did not launch")
		return
	var first := bool(_tick(b, BEHIND, false)["drift"])
	world.time += 5.0
	(b["brain"] as PilotAI)._reset_after_launch()
	var again := bool(_tick(b, Vector2.ZERO, true)["drift"])
	print("drift_check: REACHED h5 a new launch: drift before the death %s, after the launch %s" % [str(first), str(again)])
	_expect(first and again, "h5: a new launch drifts at once: before %s, after %s" % [str(first), str(again)])


## A point on an open lane, far from both motherships, with no rock near and the lane going on 200 to its right; Vector2.ZERO when
## there is none.
func _lane_ground() -> Vector2:
	for need: float in [800.0, 500.0, 300.0]:
		for iy in 51:
			for ix in 51:
				var p := Vector2(MapLayout.CX + float(ix - 25) * 400.0, MapLayout.CY + float(iy - 25) * 400.0)
				if not world.map.in_open_lane(p) or not world.map.in_open_lane(p + Vector2(200.0, 0.0)) or world.asteroids.blocked(p, need):
					continue
				if world.mothership(0).hull_dist(p) > 2000.0 and world.mothership(1).hull_dist(p) > 2000.0:
					return p
	return Vector2.ZERO


## A computer Fighter on the open lane, its nose at `nose` (radians), going `speed` to the right toward a travel goal `ahead`
## units away, flown `ticks` steps by travel(). Returns the first "forward" and the speed toward the goal at the end "toward".
## {} when there is no ship or no lane.
func _brake_run(nose: float, speed: float, ahead: float, ticks: int) -> Dictionary:
	var b := _rig()
	var p := _lane_ground()
	if b.is_empty() or p == Vector2.ZERO:
		return {}
	var s: Ship = b["ship"]
	var brain: PilotAI = b["brain"]
	s.global_position = p
	s.rotation = nose
	s.velocity = Vector2(speed, 0.0)
	var first := 0.0
	for i in ticks:
		_still_rocks(b)
		world.time += DT
		brain.flight.travel(s, p + Vector2(ahead, 0.0), 160.0)
		if i == 0:
			first = s.controls.forward
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT
		s.controls.clear_edges()
	return {"forward": first, "toward": s.velocity.x}


## Checks h6 and h7: sliding tail first toward its goal a Fighter brakes (the speed toward the goal falls, fast and on arrival);
## nose first the braking is what it was (full reverse when fast, 0.6 reverse on arrival).
func _case_braking() -> void:
	var fast := _brake_run(PI, 300.0, 200.0, 10)
	var slow := _brake_run(PI, 40.0, 100.0, 10)
	var nose := _brake_run(0.0, 300.0, 200.0, 1)
	var arrive := _brake_run(0.0, 40.0, 100.0, 1)
	if fast.is_empty() or slow.is_empty() or nose.is_empty() or arrive.is_empty():
		_expect(false, "h6: no ship or no open lane")
		_expect(false, "h7: no ship or no open lane")
		return
	print("drift_check: REACHED h6 tail first: from 300 to %.1f (forward %.2f), from 40 to %.1f (forward %.2f)" % [float(fast["toward"]), float(fast["forward"]), float(slow["toward"]), float(slow["forward"])])
	_expect(float(fast["toward"]) < 300.0 and float(slow["toward"]) < 40.0, "h6: tail first the speed toward the goal falls: 300 to %.1f, 40 to %.1f" % [float(fast["toward"]), float(slow["toward"])])
	print("drift_check: REACHED h7 nose first: forward %.2f when fast, %.2f on arrival" % [float(nose["forward"]), float(arrive["forward"])])
	_expect(is_equal_approx(float(nose["forward"]), -1.0) and is_equal_approx(float(arrive["forward"]), -0.6), "h7: nose first the braking is unchanged: forward %.2f and %.2f" % [float(nose["forward"]), float(arrive["forward"])])


## Team `team` knows of no turret and no repair bay (the frozen match never works sight out).
func _forget_guns(team: int) -> void:
	var guns: Array = []
	guns.append_array(world.turrets)
	guns.append_array(world.bays)
	for u: Unit in guns:
		u.seen_mask &= ~(1 << team)
		u.visible_mask &= ~(1 << team)


## Check h8: a path into a mothership's hull within 0.4 seconds: no drift starts.
func _case_hull() -> void:
	var b := _rig()
	if b.is_empty():
		_expect(false, "h8: a ship did not launch")
		return
	var s: Ship = b["ship"]
	_forget_guns(s.team)
	var ms := world.mothership(s.team)
	var dir := (Vector2(MapLayout.CX, MapLayout.CY) - ms.global_position).normalized()
	var far := 3000.0
	while far > 0.0 and ms.hull_dist(ms.global_position + dir * far) > 100.0:
		far -= 10.0
	s.global_position = ms.global_position + dir * far
	s.rotation = (-dir).angle()
	s.velocity = -dir * 460.0
	_still_rocks(b)
	var gap := ms.hull_dist(s.global_position)
	var on := bool(_tick(b, Vector2.ZERO, false)["drift"])
	print("drift_check: REACHED h8 toward a hull %.0f away: drift %s" % [gap, str(on)])
	_expect(gap > s.radius and gap <= 100.0 and not on, "h8: no drift starts toward a hull: %.0f away, drift %s" % [gap, str(on)])


## A fresh rig flying at 460, nose first, at turret `t` from 100 outside its range (from the first side whose way is free of
## rocks), the target behind it: did it drift? "" when there is no ship or no free way, else "true" or "false".
func _drift_at(t: Turret) -> String:
	var b := _rig()
	if b.is_empty():
		return ""
	var s: Ship = b["ship"]
	for k in 16:
		var dir := Vector2.from_angle(TAU * float(k) / 16.0)
		var p := t.global_position + dir * (t.range_r + 100.0)
		if world.asteroids.segment_blocked(p, p + dir * 500.0):
			continue
		s.global_position = p
		s.rotation = (-dir).angle()
		s.velocity = -dir * 460.0
		_still_rocks(b)
		return str(bool(_tick(b, Vector2.ZERO, false)["drift"]))
	return ""


## Checks h9 and h10: toward a turret the team knows no drift starts; with the turret gone, or unknown, one does.
func _case_turret() -> void:
	var t: Turret = null
	for u: Turret in world.turrets:
		if u.alive and u.team == 1 and u.is_built() and world.mothership(0).hull_dist(u.global_position) > 2000.0 and world.mothership(1).hull_dist(u.global_position) > 2000.0:
			t = u
	if t == null:
		_expect(false, "h9: there is no enemy turret")
		_expect(false, "h10: there is no enemy turret")
		return
	_forget_guns(0)
	t.seen_mask |= 1
	t.visible_mask |= 1
	var known := _drift_at(t)
	t.alive = false
	var gone := _drift_at(t)
	t.alive = true
	_forget_guns(0)
	var unknown := _drift_at(t)
	print("drift_check: REACHED h9 toward a known turret of range %.0f: drift %s" % [t.range_r, known])
	_expect(known == "false", "h9: no drift starts toward a known turret: drift %s" % known)
	print("drift_check: REACHED h10 the same way with the turret gone: drift %s, unknown: drift %s" % [gone, unknown])
	_expect(gone == "true" and unknown == "true", "h10: with nothing known there a drift starts: turret gone %s, unknown %s" % [gone, unknown])


## Check h11: drift, boost and full forward together: only the boost is paid and flown.
func _case_double_pay() -> void:
	var s := _ship_of("fighter")
	_reset(s, SPEED_FRAC, true, 1.0, -1.0)
	s.controller = null
	s.controls.set("drift", true)
	var both := _fly(s, TICKS)
	var boost_only := _run_one("fighter", "none", SPEED_FRAC, true, 1.0, -1.0, TICKS)
	print("drift_check: REACHED h11 drift with boost and W: turn %.1f degrees and %.3f spent, the boost alone %.1f and %.3f" % [_turn_deg(both), float(both["spent"]), _turn_deg(boost_only), float(boost_only["spent"])])
	_expect(_same(both, boost_only), "h11: with boost and full forward only the boost is flown: turn %.1f and %.3f spent against %.1f and %.3f" % [_turn_deg(both), float(both["spent"]), _turn_deg(boost_only), float(boost_only["spent"])])

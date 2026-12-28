extends Node
## WHAT THIS IS: the check of the weak back and the turn cost: the Scout, Fighter and Lance Fighter
## carry their own shield-share table (a thin rear) and a hard turn costs them, and the Bomber, speed. It prints one
## "dogfight_tail_check: PASS <name>" or "dogfight_tail_check: FAIL <name>: <what>" line per case,
## PROBE lines (the speed kept by turns, never a failure), then "dogfight_tail_check: N checks, K
## failures" and, only when K is 0, "dogfight_tail_check: 0 failures".
##
## HOW IT WORKS: it freezes the match, launches real ships with no controller, and steps by hand:
## ShieldZones.tick() and Unit.take_hit() for the shields, ShipFlight.fly() tick by tick for the
## turns (controls forward 0, strafe 0, no boost, no flight assist, the nose told to face a point
## 1,000 units away). Every number it compares with is written out here as a literal, never read from
## the game. It names no new member of the game except through get(), so on a build without the turn
## cost it prints FAIL lines and never fails to parse. The cases:
##   - (a) the table of the three hulls at every focus: caps over the total equal TABLE_SMALL;
##   - (b) the control: the Bomber keeps Rules.FOCUS_WEIGHTS at every focus;
##   - (c) a Fighter at Balanced: 40 raw from behind breaks the thin rear (and gates it), 40 raw from
##     the front leaves the front at 16;
##   - (d) a U-turn from top speed costs speed by the rule, and the share kept is 0.74 to 0.84;
##   - (e) a gentle turn (0.4 of the turning speed) is free and really turns the nose;
##   - (f) the Bomber's U-turn costs speed by the same rule (0.74 to 0.84 kept), and a Fighter at rest pays nothing;
##   - (g) a Snap turn costs more than a plain one;
##   - (h) the hull stats: f_turn_cost is 0.15 on the three and on the Bomber.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=dogfight_tail_check
##
## WHO USES IT: main.gd loads it for --test=dogfight_tail_check; run_checks runs it. It changes only
## units of a frozen match that is thrown away.

## One physics tick, in seconds.
const DT := 1.0 / 60.0
## The three small hulls that carry the thin rear (the turn cost is on the Bomber too).
const SMALL := ["scout", "fighter", "lance"]
## The shield table of the three, written out (never read from the hull rows): rows Balanced,
## Front, Rear, Left, Right, each [front, rear, left, right].
const TABLE_SMALL := [
	[0.28, 0.16, 0.28, 0.28],
	[0.50, 0.10, 0.20, 0.20],
	[0.20, 0.30, 0.25, 0.25],
	[0.25, 0.10, 0.50, 0.15],
	[0.25, 0.10, 0.15, 0.50],
]
## How much speed a hard turn costs, per radian a second of turning above the free share.
const TURN_COST := 0.15
## The share of the hull's turning speed that turns for free.
const TURN_FREE := 0.5
## The drag every ship has: a share of its speed a second (exp(-DRAG x dt) a tick).
const DRAG := 0.018
## The running match (set by setup()).
var world: World
## Where the ships stand: open ground in the middle of the mid lane.
var _home := Vector2.ZERO
## How many checks have run.
var checks := 0
## How many of them went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run
## on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_case_table()
	_case_control()
	_case_hits()
	_case_uturn()
	_case_gentle()
	_case_free()
	_case_snap()
	_case_stats()
	_case_probe()
	print("dogfight_tail_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("dogfight_tail_check: 0 failures")
	get_tree().quit()


## Count one check and print its line: PASS with `what`, or FAIL with `what` and the reason.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("dogfight_tail_check: PASS %s%s" % [label, (" (" + detail + ")") if detail != "" else ""])
	else:
		failures += 1
		print("dogfight_tail_check: FAIL %s: %s" % [label, detail])


## Launch a pilot ship of hull `hid` (team 1) and stand it still at home, facing east, with its
## shields full and not just hit.
func _ship(hid: String) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), 1, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.shields.fill()
	s.shields.since_hit = 999.0
	return s


## Take a ship out of the match.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## A hit note for a shot from `local` (the ship's own frame, ship at home facing east).
func _note(local: Vector2) -> DamageInfo:
	var d := DamageInfo.new()
	d.kind = Rules.W_BOLT
	d.from_pos = _home + local
	d.pierce = 0.0
	return d


## The point the shots come from at the ship's front.
func _front() -> Vector2:
	return Vector2(300.0, 0.0)


## The point the shots come from behind the ship.
func _rear() -> Vector2:
	return Vector2(-300.0, 0.0)


## The share of a raw hit a shield of ship `s` lets drain its zone (its resistance).
func _keep(s: Unit) -> float:
	return 1.0 - clampf(s.shields.resist + s.shield_resist_bonus(), 0.0, 0.9)


## The four caps of `sh` as shares of its total.
func _ratios(sh: ShieldZones) -> Array:
	var out: Array = []
	for z in 4:
		out.append(sh.cap(z) / sh.max_total)
	return out


## True when the four numbers of `a` are within `tol` of those of `b`.
func _close(a: Array, b: Array, tol: float) -> bool:
	for z in 4:
		if absf(float(a[z]) - float(b[z])) > tol:
			return false
	return true


## Put `sh` at Balanced, full, then ask for focus `f` (a no-op for Balanced).
func _reset_to(sh: ShieldZones, f: int) -> void:
	sh.focus = Rules.FOCUS_BALANCED
	sh.fill()
	sh.set_focus(f)


## Fly ship `s` through a turn: it starts at rotation 0 with speed `v0` along its nose, the
## controls at rest (no thrust, no boost, no flight assist) and the nose told to face the bearing
## `deg` (a point 1,000 units away). Each tick it runs ShipFlight.fly() and reads the nose's turn and
## the speed. It stops when the nose is within 2 degrees of the bearing, or after `max_ticks`. With
## `snap` the Fighter's Snap special is on. With `held` the throttle is held (forward 1.0) and
## flight assist is on, as a pilot flies a hard turn in play (the probe lines use it; no case
## does). Returns "ticks", "start" and "final" speed, "kept"
## (final over start), "want" (the final speed the rule asks for, worked out tick by tick from the
## literals above and the measured turns), "turned" (the nose's total turn in radians), "done"
## (the bearing was reached) and "nan" (a speed or a rotation was not a number).
func _turn_run(s: Ship, v0: float, deg: float, max_ticks: int, snap: bool, held: bool = false) -> Dictionary:
	var c := s.controls
	c.forward = 1.0 if held else 0.0
	c.strafe = 0.0
	c.boost = false
	c.assist = held
	s.rotation = 0.0
	s.velocity = Vector2(v0, 0.0)
	s.special_t = 5.0 if snap else 0.0
	var bearing := deg_to_rad(deg)
	c.face_point = s.global_position + Vector2.from_angle(bearing) * 1000.0
	var want := v0
	var turned := 0.0
	var ticks := 0
	var done := false
	var bad := false
	while ticks < max_ticks:
		var rot0 := s.rotation
		ShipFlight.fly(s, DT)
		ticks += 1
		var d := absf(Util.ang_diff(rot0, s.rotation))
		turned += d
		var excess := maxf(0.0, d / DT - TURN_FREE * s.f_turn)
		want *= exp(-DRAG * DT) * exp(-TURN_COST * excess * DT)
		if is_nan(s.velocity.length()) or is_nan(s.rotation):
			bad = true
			break
		if absf(Util.ang_diff(s.rotation, bearing)) < deg_to_rad(2.0):
			done = true
			break
	s.special_t = 0.0
	var fin := s.velocity.length()
	return {"ticks": ticks, "start": v0, "final": fin, "kept": fin / v0 if v0 > 0.0 else 0.0, "want": want, "turned": turned, "done": done, "nan": bad}


## (a) The table: each of the three hulls at every focus, after 200 ticks (a focus change needs no
## swing on these hulls, so the caps are there at once; the ticks make it sure).
func _case_table() -> void:
	for hid: String in SMALL:
		var s := _ship(hid)
		var sh := s.shields
		for f in 5:
			_reset_to(sh, f)
			for _i in 200:
				sh.tick(DT, 1.0)
			var r := _ratios(sh)
			var sum := sh.cap(0) + sh.cap(1) + sh.cap(2) + sh.cap(3)
			_check("a table %s focus %d" % [hid, f], _close(r, TABLE_SMALL[f], 1.0e-6) and absf(sum - sh.max_total) < 1.0e-3, "caps %s, wanted %s, sum %.3f of %.3f" % [r, TABLE_SMALL[f], sum, sh.max_total])
		_put(s)


## (b) The control: the Bomber keeps the global table at every focus.
func _case_control() -> void:
	var s := _ship("bomber")
	var sh := s.shields
	var ok := true
	var last: Array = []
	for f in 5:
		_reset_to(sh, f)
		last = _ratios(sh)
		if not _close(last, Rules.FOCUS_WEIGHTS[f], 1.0e-6):
			ok = false
	_check("b control bomber table", ok, "Right row caps %s, Rules.FOCUS_WEIGHTS Right %s" % [last, Rules.FOCUS_WEIGHTS[Rules.FOCUS_RIGHT]])
	_put(s)


## (c) Two real hits on a Fighter at Balanced: 40 from behind breaks the rear (32), 40 from the
## front leaves the front at 56 - 40 = 16.
func _case_hits() -> void:
	var s := _ship("fighter")
	var h0 := s.hull
	var hp0 := Array(s.armour.a_hp)
	var took := s.take_hit(_note(_rear()), 40.0 / _keep(s))
	var rear: float = s.shields.values[Rules.ZONE_REAR]
	var gate: float = s.shields.gate_left[Rules.ZONE_REAR]
	var plain: bool = s.hull == h0 and Array(s.armour.a_hp) == hp0
	_check("c fighter rear hit breaks the thin rear", rear == 0.0 and gate > 0.0 and plain, "rear holds %s (wanted 0.0), gate %.4f (wanted above 0), hull unchanged: %s, hull took %.3f" % [rear, gate, plain, took])
	_put(s)
	var t := _ship("fighter")
	t.take_hit(_note(_front()), 40.0 / _keep(t))
	var front: float = t.shields.values[Rules.ZONE_FRONT]
	_check("c fighter front hit", absf(front - 16.0) < 1.0e-3, "front holds %s after 40 (wanted 16.0)" % front)
	_put(t)


## (d) A U-turn from top speed: the speed left is the rule's (drag times the cost of each tick's
## turn), and the share kept is 0.74 to 0.84.
func _case_uturn() -> void:
	for hid: String in SMALL:
		var s := _ship(hid)
		var r := _turn_run(s, s.f_max, 180.0, 180, false)
		var start: float = r["start"]
		var ok_speed: bool = absf(float(r["final"]) - float(r["want"])) < 0.001 * start
		var kept: float = r["kept"]
		var ok_kept: bool = kept >= 0.74 and kept <= 0.84
		_check("d %s u-turn costs speed" % hid, ok_speed and ok_kept and bool(r["done"]), "speed %.2f of %.2f (the rule says %.2f), kept %.4f (wanted 0.74 to 0.84), %d ticks, nose reached the bearing: %s" % [r["final"], start, r["want"], kept, r["ticks"], r["done"]])
		_put(s)


## (e) A gentle turn (0.4 of the turning speed for 60 ticks) at top speed is free: the speed kept is
## the drag alone, and the nose really turned (at least 90% of 0.4 x the turning speed).
func _case_gentle() -> void:
	for hid: String in SMALL:
		var s := _ship(hid)
		var c := s.controls
		c.forward = 0.0
		c.strafe = 0.0
		c.boost = false
		c.assist = false
		s.rotation = 0.0
		s.special_t = 0.0
		s.velocity = Vector2(s.f_max, 0.0)
		var step := 0.4 * s.f_turn * DT
		var turned := 0.0
		for _i in 60:
			var rot0 := s.rotation
			c.face_point = s.global_position + Vector2.from_angle(s.rotation + step) * 1000.0
			ShipFlight.fly(s, DT)
			turned += absf(Util.ang_diff(rot0, s.rotation))
		var kept := s.velocity.length() / s.f_max
		var want := exp(-DRAG * 1.0)
		var floor_turn := 0.9 * 0.4 * s.f_turn
		_check("e %s gentle turn is free" % hid, absf(kept - want) < 1.0e-4 and turned >= floor_turn, "kept %.5f (wanted %.5f), the nose turned %.3f rad (wanted at least %.3f)" % [kept, want, turned, floor_turn])
		_put(s)


## (f) The Bomber's U-turn costs speed by the rule (240 ticks, its turn is slow), and a Fighter at rest pays nothing.
func _case_free() -> void:
	var b := _ship("bomber")
	var r := _turn_run(b, b.f_max, 180.0, 240, false)
	var ok_speed: bool = absf(float(r["final"]) - float(r["want"])) < 0.001 * float(r["start"])
	var kept: float = r["kept"]
	_check("f bomber u-turn costs speed", float(r["turned"]) >= 2.5 and ok_speed and kept >= 0.74 and kept <= 0.84, "the nose turned %.3f rad (wanted at least 2.5), speed %.2f of %.2f (the rule says %.2f), kept %.4f (wanted 0.74 to 0.84), %d ticks" % [r["turned"], r["final"], r["start"], r["want"], kept, r["ticks"]])
	_put(b)
	var s := _ship("fighter")
	var z := _turn_run(s, 0.0, 180.0, 180, false)
	_check("f fighter at rest pays nothing", float(z["final"]) == 0.0 and not bool(z["nan"]), "final speed %s, a number: %s" % [z["final"], not bool(z["nan"])])
	_put(s)


## (g) Snap turns the nose faster, so it costs more speed than a plain turn: at least 0.03 less kept.
func _case_snap() -> void:
	var s := _ship("fighter")
	var plain := _turn_run(s, s.f_max, 180.0, 180, false)
	var snap := _turn_run(s, s.f_max, 180.0, 180, true)
	_check("g fighter snap turn pays more", float(snap["kept"]) <= float(plain["kept"]) - 0.03, "snap kept %.4f in %d ticks, plain kept %.4f in %d ticks (wanted snap at least 0.03 lower)" % [snap["kept"], snap["ticks"], plain["kept"], plain["ticks"]])
	_put(s)


## (h) The hull stats: the turn cost is 0.15 on the three and on the Bomber. The value is
## tested for null first, so a build without the member prints FAIL and goes on.
func _case_stats() -> void:
	for hid: String in ["scout", "fighter", "lance", "bomber"]:
		var s := _ship(hid)
		var v: Variant = s.get("f_turn_cost")
		var want := TURN_COST
		if v == null:
			_check("h stats %s" % hid, false, "Ship has no f_turn_cost (wanted %s)" % want)
		else:
			_check("h stats %s" % hid, absf(float(v) - want) < 1.0e-6, "f_turn_cost %s, wanted %s" % [v, want])
		_put(s)


## The probe lines (never a failure): each of the three hulls turned 180 degrees from top speed
## and from 60% of it, and 90 degrees from top speed: the seconds it took and the share kept; and
## 180 degrees from top speed with the throttle held and flight assist on.
func _case_probe() -> void:
	for hid: String in SMALL:
		var s := _ship(hid)
		for share: float in [1.0, 0.6]:
			var v0: float = s.f_max * share
			var r := _turn_run(s, v0, 180.0, 180, false)
			print("dogfight_tail_check: PROBE %s from %.0f u/s: %.2f s, keeps %.3f" % [hid, v0, float(r["ticks"]) * DT, r["kept"]])
		var q := _turn_run(s, s.f_max, 90.0, 180, false)
		print("dogfight_tail_check: PROBE %s 90 deg from %.0f u/s: %.2f s, keeps %.3f" % [hid, s.f_max, float(q["ticks"]) * DT, q["kept"]])
		var h := _turn_run(s, s.f_max, 180.0, 180, false, true)
		print("dogfight_tail_check: PROBE %s 180 deg held throttle: %.2f s, keeps %.3f" % [hid, float(h["ticks"]) * DT, h["kept"]])
		_put(s)

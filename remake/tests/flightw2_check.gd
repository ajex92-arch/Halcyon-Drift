extends Node
## WHAT THIS IS: the check of the second half of the flight picks. The stop marker shows the shortest stop and the key that does it;
## the reticle mark and the Broadside's charge lines count only guns that work and can bear; the computer captain never turns a dead
## side to the enemy and starts no Broadside from one.
##
## HOW IT WORKS: it waits until the human pilot's ship is flying, then freezes the match (no world tick), takes every rock out of the
## field and works out a test place. The cases run in four groups: the stop plan against the flight itself (a ship flown step by step
## with the key held only while its push works); the marker drawn on the HUD with its key letter and its ten plans a second; the mark,
## a real volley and the charge lines with guns knocked out; and the captain's side choice with fight() and _face_side() called by
## hand. Each case prints "flightw2_check: PASS <label>" or "flightw2_check: FAIL <label>: <what>", each group one "flightw2_check:
## REACHED <numbers>" line, then "flightw2_check: <n> checks, <k> failures" and, only when k is 0, "flightw2_check: 0 failures".
## The members the build adds are reached through has_method, call(), get() and Dictionary reads, never by name in code, so the file
## runs on a tree that lacks the build and prints FAIL lines there instead of failing to parse.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=flightw2_check
##
## WHO USES IT: main.gd loads it for --test=flightw2_check. It changes only units of a frozen match that is thrown away; it reads and
## sets Game's ring fields in memory only and puts them back.

## How far from the home mothership's centre the test place is (world units): inside the base clearing.
const SPOT_OFFSET := 3800.0
## The step the flight is flown with (seconds).
const DT := 1.0 / 60.0
## A point so far away that it names a direction.
const FAR := 1000000.0
## How many checks a full run makes.
const WANT_CHECKS := 29
## The starboard main guns of a battlecruiser.
const BC_STBD: Array[String] = ["heavy_fore_stbd", "heavy_aft_stbd", "ion_stbd"]
## The starboard main guns of a destroyer.
const DD_STBD: Array[String] = ["heavy_fore_stbd", "heavy_aft_stbd"]

## The running match (set by setup()).
var world: World
## How many cases ran.
var checks := 0
## How many of them failed.
var failures := 0
## True once the check has started (it runs once).
var _started := false
## The test place: open ground in the home base clearing.
var _spot := Vector2.ZERO
## The test heading (a unit vector): from the home mothership toward the enemy's.
var _dir := Vector2.RIGHT
## The ships made so far (so that a case can take them out of the way).
var _made: Array[Ship] = []
## The numbers seen by the group of cases that runs now (printed on its REACHED line).
var _seen: Array[String] = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS


## Every frame: time out after 120 s of real time; start once the HUD exists and the human's ship flies.
func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() > 120000:
		print("flightw2_check: timeout")
		get_tree().quit()
		return
	if _started or get_tree().root.find_child("Hud", true, false) == null or world.human == null or world.human.ship == null or not is_instance_valid(world.human.ship):
		return
	_started = true
	_run()


## Freeze the match, set up the test place, run every group of cases, print the verdict and quit.
func _run() -> void:
	world.set_physics_process(false)
	_prepare()
	for _i in 3:
		await get_tree().process_frame
	await _stop_cases()
	_reached("stop keys and marker")
	_gun_cases()
	_reached("mark, volley and charge lines")
	_captain_cases()
	_reached("captain")
	if checks != WANT_CHECKS:
		failures += 1
		print("flightw2_check: FAIL count: %d checks ran, not %d" % [checks, WANT_CHECKS])
	print("flightw2_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("flightw2_check: 0 failures")
	get_tree().quit()


## Count one case and print its line.
func _expect(ok: bool, label: String, detail: String) -> void:
	checks += 1
	if ok:
		print("flightw2_check: PASS %s" % label)
	else:
		failures += 1
		print("flightw2_check: FAIL %s: %s" % [label, detail])


## Print the numbers the group of cases saw and start a new list.
func _reached(group: String) -> void:
	print("flightw2_check: REACHED %s | %s" % [group, "; ".join(_seen)])
	_seen.clear()


## Work out the test place and heading, and take every rock out of the field.
func _prepare() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	var mp0: Vector2 = world.map.mothership_pos[0]
	var mp1: Vector2 = world.map.mothership_pos[1]
	_dir = (mp1 - mp0).normalized()
	_spot = mp0 + _dir * SPOT_OFFSET


## Does script `sc` have a method named `fname` (a static one included)?
func _has(sc: Script, fname: String) -> bool:
	for m: Dictionary in sc.get_script_method_list():
		if m["name"] == fname:
			return true
	return false


## Launch a ship of hull `hid` for `team` with a computer pilot's brain (controller off), shields and
## energy full and every gun ready. `slot` is its pilot's seat number (-1: any, kept below the seat numbers of a yard crew's ships).
func _make(hid: String, team: int, slot: int = -1) -> Ship:
	var seat := 20 + world.profiles.size() % 60 if slot < 0 else slot
	var p := PilotProfile.new("cap-" + hid, team, seat, false)
	p.hull_id = hid
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.controller = null
	if s.shields != null:
		s.shields.fill()
		s.shields.since_hit = 999.0
	s.fill_energy()
	_made.append(s)
	return s


## The brain that flies ship `s`.
func _brain(s: Ship) -> PilotAI:
	return world.pilot_ai[s.profile] as PilotAI


## Put ship `s` at `at`, nose `rot`, moving `vel`, and clear its brain's flying state.
func _put(s: Ship, at: Vector2, rot: float, vel: Vector2) -> void:
	s.global_position = at
	s.rotation = rot
	s.velocity = vel
	s.recompute_stats(true)
	var b := _brain(s)
	b.path = PackedVector2Array()
	b.path_i = 0
	b.path_goal = Vector2.INF
	var f := b.flight
	f.reset_progress()
	f._unstick_t = 0.0
	f._line_t = 0
	f._group_t = 0
	f._group_cap = INF
	for m: WeaponMount in s.mounts:
		m.cd = 0.0
		m.hold = false
	if s.shields != null:
		s.shields.fill()


## Make an enemy of hull `hid` that our team sees, at `at`, nose `rot`, at rest.
func _enemy(hid: String, at: Vector2, rot: float) -> Ship:
	var e := _make(hid, Rules.CINDER)
	_put(e, at, rot, Vector2.ZERO)
	e.visible_mask |= 1 << Rules.HALCYON
	return e


## Take the ships of `list` out of the match (dead, far away) so they never meet another case.
func _retire(list: Array) -> void:
	var k := 0
	for u: Unit in list:
		k += 1
		u.global_position = Vector2(-9000.0 - 400.0 * float(k), -9000.0)
		u.alive = false
	_made.clear()
	world.registry.rebuild_hashes()


## A duel: our `hid` ship at the test place, nose `rot`, moving `frac` of its top speed along the test
## heading, and a visible enemy `thid` `d` ahead of it with the brain aimed at it (its goal on the
## enemy, so that the plain rule's hold spot is the one at three quarters of the first gun's reach).
## Returns {"s": our ship, "t": the enemy, "b": its brain}.
func _duel(hid: String, rot: float, frac: float, thid: String, d: float) -> Dictionary:
	var s := _make(hid, Rules.HALCYON)
	_put(s, _spot, rot, _dir * frac * s.f_max)
	var t := _enemy(thid, _spot + _dir * d, (-_dir).angle())
	var b := _brain(s)
	b.target = t
	b.goal = t.global_position
	b.intent = ""
	b.state = "lane"
	world.registry.rebuild_hashes()
	return {"s": s, "t": t, "b": b}


## How far the shortest-reaching battery gun of `s` reaches (world units, with its range bonus): the
## distance inside which every battery gun can hit. The main reach when `s` has no battery gun.
func _battery_reach(s: Ship) -> float:
	var r := INF
	for m: WeaponMount in s.mounts:
		if m.battery:
			r = minf(r, m.reach * s.range_mult)
	return r if r < INF else PilotTargeting.main_reach(s)


## The side (+1 starboard, -1 port) whose beam the face point of `s` is turned to, read from the
## face point: the sign of the cross product of the line to `tp` and the direction of the face point.
func _side_read(s: Ship, tp: Vector2) -> float:
	var to_t := (tp - s.global_position).normalized()
	var fd := (s.controls.face_point - s.global_position).normalized()
	return -signf(to_t.cross(fd))


## Knock out (or bring back) the part of the gun with mount id `id`; false when the ship has no such gun part.
func _knock(s: Ship, id: String, off: int = 1) -> bool:
	for i in s.mounts.size():
		if s.mounts[i].id == id and s.parts != null and s.parts.mount_part[i] >= 0:
			var sys := s.parts
			sys.offline[sys.mount_part[i]] = off
			return true
	return false


## The ids of the main guns of `s` that are knocked out, sorted.
func _out_ids(s: Ship) -> Array[String]:
	var out: Array[String] = []
	for m: WeaponMount in s.mounts:
		if m.battery and s.gun_is_out(m):
			out.append(String(m.id))
	out.sort()
	return out


## Knock out the guns `ids` of `s`; true when each was there and exactly those main guns are out after it.
func _knock_only(s: Ship, ids: Array[String]) -> bool:
	var all_there := true
	for id: String in ids:
		all_there = _knock(s, id) and all_there
	var want: Array[String] = ids.duplicate()
	want.sort()
	return all_there and _out_ids(s) == want


## Every gun id of `s`, for the message of a case whose knock went wrong.
func _all_ids(s: Ship) -> String:
	var out: Array[String] = []
	for m: WeaponMount in s.mounts:
		out.append(String(m.id))
	return "out %s of %s" % [str(_out_ids(s)), ", ".join(out)]


## Put ship `s` at the test place, nose `rot`, moving `vel`, every flight state at rest, the keys let go.
func _rest(s: Ship, rot: float, vel: Vector2) -> void:
	_put(s, _spot, rot, vel)
	s.fill_energy()
	s.throttle = 0.0
	s.swivel = 0.0
	s.ang_vel = 0.0
	s.toe = 0.0
	s.brake_t = 0.0
	s.straight_t = 0.0
	s.drift_wait_t = 0.0
	s.engine_help = false
	s.kick_keys = false
	var c := s.controls
	c.clear_edges()
	c.forward = 0.0
	c.strafe = 0.0
	c.boost = false
	c.drift = false
	c.fire = false
	c.assist = true
	c.face_point = _spot + Vector2.from_angle(rot) * FAR
	c.aim_point = c.face_point


## Fly from the ship's present state until it has stopped (speed 4 or less), holding the key of `action` ("" for none) by
## stop_plan()'s own rule: only while its push works against the motion. The way it went, or Vector2.INF when it has not stopped after
## 720 steps. This is the flight itself: the marker's number is measured against it.
func _flown(s: Ship, action: String) -> Vector2:
	var from := s.global_position
	var c := s.controls
	var f := Vector2.from_angle(s.rotation)
	var port := Util.port_of(s.rotation)
	var dirs := {"thrust_forward": f, "thrust_back": -f, "strafe_left": port, "strafe_right": -port}
	var dir: Vector2 = dirs.get(action, Vector2.ZERO)
	var n := 0
	while s.velocity.length() > 4.0 and n < 720:
		var held := dir.dot(s.velocity) < -0.01
		c.forward = (1.0 if action == "thrust_forward" else -1.0) if held and action.begins_with("thrust") else 0.0
		c.strafe = (1.0 if action == "strafe_left" else -1.0) if held and action.begins_with("strafe") else 0.0
		ShipFlight.fly(s, DT)
		s.global_position += s.velocity * DT
		n += 1
	return s.global_position - from if s.velocity.length() <= 4.0 else Vector2.INF


## True when the stop marker's script has stop_plan().
func _has_plan() -> bool:
	return _has(load("res://scripts/ui/turn_cues.gd"), "stop_plan")


## The stop plan of `s`, or an empty Dictionary when there is none to read.
func _plan_of(s: Ship) -> Dictionary:
	if not _has_plan():
		return {}
	var sc: Script = load("res://scripts/ui/turn_cues.gd")
	var got: Variant = sc.call("stop_plan", s)
	return got if got is Dictionary else {}


## The case "the plan agrees on `action`": the plan names that key and its stop is where the flight, flying that key, ends up.
func _agrees(s: Ship, action: String, label: String) -> void:
	var plan := _plan_of(s)
	var flown := _flown(s, action)
	var ok := not plan.is_empty() and str(plan.get("action")) == action and flown != Vector2.INF
	if ok:
		var off: Variant = plan.get("offset")
		ok = off is Vector2 and (flown - (off as Vector2)).length() <= 0.1 * flown.length() + 1.0
	_seen.append("%s flown %s plan %s %s" % [label.get_slice(" ", 0), str(flown), str(plan.get("action")), str(plan.get("offset"))])
	_expect(ok, label, "want key '%s', plan %s, flown %s" % [action, str(plan), str(flown)])


## One ship of hull `hid` at rest with nose `rot` and velocity `vel`, for one stop case.
func _stop_ship(hid: String, rot: float, vel: Vector2) -> Ship:
	var s := _make(hid, Rules.HALCYON)
	_rest(s, rot, vel)
	return s


## The stop cases H1 to H13.
func _stop_cases() -> void:
	var s := _stop_ship("fighter", 0.0, Vector2(240, 0))
	_agrees(s, "thrust_back", "H1 nose with the travel: the brake key")
	_retire([s])
	s = _stop_ship("fighter", PI, Vector2(240, 0))
	_agrees(s, "thrust_forward", "H2 nose against the travel: the forward key")
	_retire([s])
	s = _stop_ship("fighter", -PI / 2.0, Vector2(240, 0))
	_agrees(s, "strafe_left", "H3 sideways: the side key")
	_retire([s])
	s = _stop_ship("battlecruiser", 0.0, Vector2(15, 0))
	_agrees(s, "thrust_back", "H4 a ship of the line at low speed: the brake key")
	_rest(s, 0.0, Vector2(s.f_max, 0))
	_agrees(s, "thrust_back", "H5 a ship of the line at top speed: the brake key")
	_retire([s])

	var was_preset := Game.ring_preset
	var was_off := Game.ring_parts_off
	Game.ring_preset = ShipRingParts.PRESET_FULL
	Game.ring_parts_off = PackedStringArray()
	var human: Ship = world.human.ship
	var hud := get_tree().root.find_child("Hud", true, false)
	var cues: TurnCues = null
	for child in hud.get_children():
		if child is TurnCues:
			cues = child
	var tick0 := world.tick_count
	human.rotation = 0.0
	var z := world.camera.zoom.x
	var speed := 0.0
	var tried: Array[String] = []
	for v: float in [60.0, 120.0, 240.0, 480.0]:
		human.velocity = Vector2(v, 0.0)
		var plan := _plan_of(human)
		if plan.is_empty():
			tried.append("%.0f no plan" % v)
			continue
		var px := float(plan.get("dist", 0.0)) * z
		tried.append("%.0f %.0f px" % [v, px])
		if px > 40.0 and px < 450.0:
			speed = v
			break
	for pair: Array in [["H6 the letter of the brake key", Vector2(speed, 0.0), "thrust_back"], ["H7 the letter of the forward key", Vector2(-speed, 0.0), "thrust_forward"]]:
		var label: String = pair[0]
		var vel: Vector2 = pair[1]
		var want := KeyMapText.key_of(String(pair[2]))
		var hint := "no cues or no speed"
		if cues != null and speed > 0.0:
			world.tick_count += 6
			for _i in 3:
				human.velocity = vel
				await get_tree().process_frame
			hint = str(cues.get("hint"))
		_seen.append("%s hint %s want %s speed %.0f" % [label.get_slice(" ", 0), hint, want, speed])
		_expect(hint == want, label, "hint %s, want %s, speeds tried %s, zoom %.3f" % [hint, want, ", ".join(tried), z])

	var f := _make("fighter", Rules.HALCYON)
	f.slip = true
	f.recompute_stats()
	var top := f.f_max
	_seen.append("H8 road top %.0f plain %.0f" % [top, f.f_max_plain])
	if top > f.f_max_plain + 1.0:
		_rest(f, 0.0, Vector2(top, 0.0))
		_agrees(f, "thrust_back", "H8 on a road: the brake key")
	else:
		_expect(false, "H8 on a road: the brake key", "no road speed: top %.0f, plain %.0f" % [top, f.f_max_plain])
	f.slip = false
	_retire([f])
	s = _stop_ship("battlecruiser", 0.0, Vector2(15, 0))
	s.toe = ShipLineFlight.toe_target(s)
	_agrees(s, "thrust_back", "H9 the engines already out: the brake key")
	_retire([s])
	s = _stop_ship("fighter", 0.0, Vector2(120, 120))
	_agrees(s, "thrust_back", "H10 the key is let go before the drift dies")
	_retire([s])
	s = _stop_ship("battlecruiser", PI / 2.0, Vector2(40, 0))
	_agrees(s, "", "H11 a ship of the line sliding sideways: no key")
	_rest(s, PI / 2.0, Vector2(20, 0))
	s.controls.assist = false
	var has_plan := _has_plan()
	var got := _plan_of(s)
	s.controls.assist = true
	_seen.append("H12 has stop_plan %s answer %s" % [str(has_plan), str(got)])
	_expect(has_plan and got.is_empty(), "H12 no stop without flight assist: an empty answer", "stop_plan there %s, answer %s" % [str(has_plan), str(got)])
	_retire([s])

	var p0: Variant = null if cues == null else cues.get("plans")
	var made := -1
	if p0 is int and speed > 0.0:
		var before := world.tick_count
		for _i in 60:
			human.velocity = Vector2(speed, 0.0)
			world.tick_count += 1
			await get_tree().process_frame
		made = int(cues.get("plans")) - int(p0)
		world.tick_count = before
	_seen.append("H13 plans %s in 60 ticks" % str(made))
	_expect(made >= 9 and made <= 11, "H13 the plan is worked out at most ten times a second", "plans made %d in 60 ticks (before %s)" % [made, str(p0)])
	world.tick_count = tick0
	Game.ring_preset = was_preset
	Game.ring_parts_off = was_off


## The mark of `s` for a reticle at `at`.
func _mark_of(s: Ship, at: Vector2) -> Dictionary:
	var sc: Script = load("res://scripts/ui/arc_view.gd")
	var got: Variant = sc.call("mark", s, at)
	return got if got is Dictionary else {}


## The mark, a real volley and the charge lines: M1 to M4, V1, L1 and L2.
func _gun_cases() -> void:
	var below := _spot + Vector2(0, 1000)
	var above := _spot + Vector2(0, -1000)
	var s := _make("battlecruiser", Rules.HALCYON)
	_rest(s, 0.0, Vector2.ZERO)
	var before := int(_mark_of(s, below).get("bearing", -1))
	var ok := _knock_only(s, ["heavy_fore_stbd"])
	var mk := _mark_of(s, below)
	_seen.append("M1 bearing %d then %s" % [before, str(mk.get("bearing"))])
	_expect(ok and before == 3 and int(mk.get("bearing", -1)) == 2, "M1 a knocked-out gun is not counted", "bearing before %d, after %s; %s" % [before, str(mk), _all_ids(s)])
	ok = _knock_only(s, BC_STBD)
	mk = _mark_of(s, below)
	_seen.append("M2 %s" % str(mk))
	_expect(ok and int(mk.get("bearing", -1)) == 0 and bool(mk.get("dim", false)), "M2 no working gun: the mark is dim", "mark %s; %s" % [str(mk), _all_ids(s)])
	for id: String in BC_STBD:
		_knock(s, id, 0)
	s.overload_left = 1.0
	var off_mk := _mark_of(s, below)
	s.overload_left = 0.0
	var on_mk := _mark_of(s, below)
	_seen.append("M3 systems off %s on %s" % [str(off_mk.get("bearing")), str(on_mk.get("bearing"))])
	_expect(_out_ids(s).is_empty() and int(off_mk.get("bearing", -1)) == 0 and bool(off_mk.get("dim", false)) and int(on_mk.get("bearing", -1)) == 3, "M3 systems off: no gun counts, then all count again", "off %s, on %s; %s" % [str(off_mk), str(on_mk), _all_ids(s)])
	ok = _knock_only(s, BC_STBD)
	mk = _mark_of(s, above)
	_seen.append("M4 %s" % str(mk))
	_expect(ok and int(mk.get("side", 0)) == -1 and int(mk.get("bearing", -1)) == 3, "M4 the other side is not touched", "mark %s; %s" % [str(mk), _all_ids(s)])
	for id: String in BC_STBD:
		_knock(s, id, 0)
	_retire([s])

	var d := _make("destroyer", Rules.HALCYON)
	_rest(d, 0.0, Vector2.ZERO)
	ok = _knock_only(d, ["heavy_fore_stbd"])
	var bearing := int(_mark_of(d, below).get("bearing", -1))
	d.controls.aim_point = below
	d.controls.fire = true
	var fired := {}
	for _i in 90:
		d._weapons(DT)
		for m: WeaponMount in d.mounts:
			if m.battery and m.offset.y > 0.0 and m.cd > 0.0:
				fired[m.id] = true
	_seen.append("V1 mark %d fired %s" % [bearing, str(fired.keys())])
	_expect(ok and bearing == fired.size() and bearing == 1, "V1 the mark is what a real volley fires", "mark %d, fired %s; %s" % [bearing, str(fired.keys()), _all_ids(d)])
	_retire([d])

	var b := _make("battlecruiser", Rules.HALCYON)
	_rest(b, 0.0, Vector2.ZERO)
	b.charge_side = 1
	b.controls.aim_point = below
	var vis := b.get_node_or_null("Visual")
	ok = _knock_only(b, ["heavy_fore_stbd"])
	for pair: Array in [["L1 the charge lines leave out the knocked-out gun", below, 2], ["L2 no charge line from a gun that cannot turn there", _spot + Vector2(1000, 0), 0]]:
		var label: String = pair[0]
		var at: Vector2 = pair[1]
		var want: int = pair[2]
		b.controls.aim_point = at
		var size := -1
		if vis != null and vis.has_method("charge_guns"):
			size = (vis.call("charge_guns") as Array).size()
		_seen.append("%s guns %d" % [label.get_slice(" ", 0), size])
		_expect(ok and size == want, label, "charge_guns() size %d, want %d (-1: no method or no Visual); %s" % [size, want, _all_ids(b)])
	b.charge_side = 0
	_retire([b])


## A duel at close range: our `hid` ship with nose `rot` at rest, the enemy destroyer at half the shortest battery reach plus its
## radius, the brain's goal on it.
func _close_duel(hid: String, rot: float) -> Dictionary:
	var d := _duel(hid, rot, 0.0, "destroyer", 800.0)
	var s: Ship = d["s"]
	var t: Ship = d["t"]
	var b: PilotAI = d["b"]
	t.global_position = _spot + _dir * (0.5 * _battery_reach(s) + t.hit_radius())
	b.goal = t.global_position
	world.registry.rebuild_hashes()
	return d


## One fight() of the duel `d` and the side its ship turned to (+1 starboard, -1 port).
func _fight_side(d: Dictionary) -> float:
	var s: Ship = d["s"]
	var t: Ship = d["t"]
	var b: PilotAI = d["b"]
	b.combat.fight(s)
	return _side_read(s, t.global_position)


## The captain's cases C1 to C7, S1 and S2.
func _captain_cases() -> void:
	var th := _dir.angle()
	var quarter := PI / 2.0

	var d := _close_duel("destroyer", th - quarter + 0.3)
	var ok := _knock_only(d["s"], DD_STBD)
	var side := _fight_side(d)
	_seen.append("C1 side %.0f" % side)
	_expect(ok and side == -1.0, "C1 a dead starboard: the port side", "side %.0f; %s" % [side, _all_ids(d["s"])])
	_retire([d["s"], d["t"]])

	d = _close_duel("destroyer", th - quarter + 0.9)
	side = _fight_side(d)
	_seen.append("C2 side %.0f" % side)
	_expect(side == 1.0, "C2 equal guns: the smaller turn", "side %.0f, want 1" % side)
	_retire([d["s"], d["t"]])

	d = _close_duel("destroyer", th - quarter + 0.3)
	ok = _knock_only(d["s"], ["heavy_fore_stbd"])
	side = _fight_side(d)
	_seen.append("C3 side %.0f" % side)
	_expect(ok and side == 1.0, "C3 one gun less but the other side is far: the nearer side", "side %.0f; %s" % [side, _all_ids(d["s"])])
	_retire([d["s"], d["t"]])

	d = _close_duel("destroyer", th - quarter + 1.4)
	ok = _knock_only(d["s"], ["heavy_fore_stbd"])
	side = _fight_side(d)
	_seen.append("C4 side %.0f" % side)
	_expect(ok and side == -1.0, "C4 one gun less and the turns close: the side with more working guns", "side %.0f; %s" % [side, _all_ids(d["s"])])
	_retire([d["s"], d["t"]])

	d = _close_duel("destroyer", th - quarter + 0.3)
	var first := _fight_side(d)
	ok = _knock_only(d["s"], DD_STBD)
	side = _fight_side(d)
	_seen.append("C5 side %.0f then %.0f" % [first, side])
	_expect(ok and first == 1.0 and side == -1.0, "C5 the last gun of the held side is lost: turn to the other", "side %.0f then %.0f; %s" % [first, side, _all_ids(d["s"])])
	_retire([d["s"], d["t"]])

	d = _close_duel("destroyer", th - quarter + 0.9)
	var s: Ship = d["s"]
	var b: PilotAI = d["b"]
	b.combat.set("_side", 1.0)
	var held := true
	var sides: Array[float] = []
	for i in 6:
		var off := -0.02 if i % 2 == 0 else 0.02
		b.combat._face_side(s, s.global_position + Vector2.from_angle(s.rotation + off) * 800.0)
		var now := float(b.combat.get("_side"))
		sides.append(now)
		held = held and now == 1.0
	_seen.append("C6 sides %s" % str(sides))
	_expect(held, "C6 a target crossing the bow does not swing the side", "sides %s, want all 1" % str(sides))
	_retire([d["s"], d["t"]])

	d = _duel("destroyer", th - quarter + 0.3, 0.0, "destroyer", 800.0)
	s = d["s"]
	var t: Ship = d["t"]
	b = d["b"]
	t.global_position = _spot + _dir * (4.0 * _battery_reach(s))
	b.goal = t.global_position
	world.registry.rebuild_hashes()
	b.combat.fight(s)
	first = float(b.combat.get("_side"))
	ok = _knock_only(s, DD_STBD)
	b.combat.fight(s)
	side = float(b.combat.get("_side"))
	var phase := int(b.combat.get("_phase"))
	_seen.append("C7 side %.0f then %.0f phase %d" % [first, side, phase])
	_expect(ok and first == 1.0 and side == -1.0 and phase == PilotCombat.PHASE_APPROACH, "C7 approaching, the last gun of the side is lost: the other side", "side %.0f then %.0f, phase %d; %s" % [first, side, phase, _all_ids(s)])
	_retire([d["s"], d["t"]])

	for pair: Array in [["S1 no Broadside from a side with no working gun", true], ["S2 a Broadside from a working side", false]]:
		var label: String = pair[0]
		var knocked: bool = pair[1]
		d = _close_duel("battlecruiser", th - quarter)
		s = d["s"]
		b = d["b"]
		ok = true
		if knocked:
			ok = _knock_only(s, BC_STBD)
		b.combat.fight(s)
		var ready := s.special_ready()
		var aim_side := s.side_of(s.controls.aim_point)
		var special := s.controls.special
		_seen.append("%s ready %s side %d special %s" % [label.get_slice(" ", 0), str(ready), aim_side, str(special)])
		var good := ready and aim_side == 1 and not special if knocked else special
		_expect(ok and good, label, "ready %s, aim side %d, special %s; %s" % [str(ready), aim_side, str(special), _all_ids(s)])
		_retire([d["s"], d["t"]])

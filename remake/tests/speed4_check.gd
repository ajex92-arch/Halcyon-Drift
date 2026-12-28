extends Node
## WHAT THIS IS: the check that the cheaper rules of a match (a gun at rest, the minion's walk, a ship's quiet turn, a
## squadron's notes, the lists and the shove) answer to the last bit as before. It prints "speed4_check: PASS name" or
## "speed4_check: FAIL name: what" for each case of EXPECTED, then "speed4_check: N checks, K failures".
## HOW IT WORKS: the match first plays with full fleets (the bought squadrons are needed), then stands still. Each case
## deals drawn states, asks a word-for-word copy of the old function (kept here as the judge) and the game's function,
## each from the same state and the same dice. "Equal" is equal bytes (var_to_bytes()), so that -0.0 and 0.0 differ. A
## change of these RULES (not of their speed) has to change the copies here too.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --test=speed4_check
##   and again with --variant=damage_model:on and with --variant=damage_model:on,abandon_ship:on
##   (--s4only=w1 runs the one case whose name starts with w1.)
## WHO USES IT: main.gd loads it for --test=speed4_check.

## One tick in seconds.
const DT := 1.0 / 60.0
## What a case returns when it reached its end with nothing wrong.
const OK_END := "ok"
## Ticks of play before the World stands still.
const WARM_TICKS := 900
## Ticks of the gun case.
const GUN_TICKS := 200
## Steps in a row of the walk case.
const WALK_STEPS := 1500
## How many minions walk.
const WALKERS := 30
## Places of the memory case.
const EDGE_PLACES := 200
## Heaps of the shove case.
const HEAPS := 200
## Where a ship's row holds the hard part of the battery, the lockout's time and the Vent (_ship_row()).
const ROW_HARD := 6
## See ROW_HARD.
const ROW_LOCKOUT := 16
## See ROW_HARD.
const ROW_VENTING := 17
## Every case, each run exactly once: a missing or a second run is a failure of the check itself.
const EXPECTED: Array[String] = ["g1_guns", "r1_mend", "w1_walk", "w2_memory", "q1_requests", "q2_battery", "q3_hard",
	"n1_notes", "n2_order", "l2_shove"]

## The running match (set by setup()).
var world: World
## The check's own dice, so that the match's dice are not touched.
var rng := RandomNumberGenerator.new()
## The names of the cases that ran.
var ran: Array[String] = []
## How many went wrong.
var failures := 0
## The one case asked for ("" = all).
var _only := ""
## Ticks until the fleets are filled again.
var _fleet_in := 0
## The lane lines of the map.
var _lines: Array = []
## A spot far from everything, with no rock near.
var _empty := Vector2.ZERO
## The old run's rows of the last _both_turns().
var _old_rows: Array = []
## Where the control sheet stands in a ship's row (set by _ship_row()).
var _ctl_at := 0
## Turns of the old run in which the overload step found a blocked hit.
var _old_blocked := 0


## A pilot's flight whose rock steering does nothing, so that what a steer itself writes can be read.
class NoRocks:
	extends PilotFlight

	## The same flight as the game's.
	func _init(owner: PilotAI) -> void:
		super(owner)

	## Nothing.
	func avoid_rocks(_ship: Ship, _may_replan := false) -> void:
		pass


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	rng.seed = 1224
	_only = str(Game.opt("s4only", ""))
	Game.tunables["respawn_base"] = 0.0
	Game.tunables["respawn_per_minute"] = 0.0
	_run.call_deferred()


## Run one case when it is asked for, and count it: "PASS name" when it returns OK_END, else "FAIL name: what". A script
## error ends a case early with "", which fails too.
func _case(case_name: String, call: Callable) -> void:
	if _only != "" and not case_name.begins_with(_only):
		return
	var what: String = str(call.call())
	ran.append(case_name)
	if what == OK_END:
		print("speed4_check: PASS %s" % case_name)
	else:
		failures += 1
		print("speed4_check: FAIL %s: %s" % [case_name, what if what != "" else "the case stopped before its end"])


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
	# The squadrons are asked first: they need the fleets as the match left them.
	_case("n1_notes", _n1)
	_case("n2_order", _n2)
	_empty = _find_empty()
	# From here nothing is near anything: no gun finds a target and no beam hits a unit.
	world.unit_hash.clear()
	world.big_hash.clear()
	world.ship_hash.clear()
	world.projectiles.torps.clear()
	_case("g1_guns", _g1)
	_case("r1_mend", _r1)
	_case("w1_walk", _w1)
	_case("w2_memory", _w2)
	_case("q1_requests", _q1)
	_case("q2_battery", _q2)
	_case("q3_hard", _q3)
	# Last: it files the hashes again.
	_case("l2_shove", _l2)
	if _only == "":
		for name_wanted in EXPECTED:
			if ran.count(name_wanted) != 1:
				failures += 1
				print("speed4_check: FAIL count: case %s ran %d times" % [name_wanted, ran.count(name_wanted)])
	print("speed4_check: %d checks, %d failures" % [ran.size(), failures])
	if failures == 0 and ran.size() > 0:
		print("speed4_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## A vector of length `len_u` at angle `a`.
func _polar(len_u: float, a: float) -> Vector2:
	return Vector2(cos(a), sin(a)) * len_u


## A spot with no rock within 3,000 in sixteen directions (else the most open one found), far from both motherships.
func _find_empty() -> Vector2:
	var best := Vector2(MapLayout.CX, MapLayout.CY)
	var best_open := -1
	for attempt in 600:
		var p := Vector2(rng.randf_range(4000.0, MapLayout.W - 4000.0), rng.randf_range(4000.0, MapLayout.H - 4000.0))
		if p.distance_to(world.mothership(0).global_position) < 7000.0 or p.distance_to(world.mothership(1).global_position) < 7000.0:
			continue
		var open := 0
		for k in 16:
			if world.asteroids.segment_hit(p, p + _polar(3000.0, TAU * float(k) / 16.0), 20.0).is_empty():
				open += 1
		if open > best_open:
			best_open = open
			best = p
		if open == 16:
			break
	print("speed4_check: INFO the empty spot %s has %d of 16 directions clear" % [str(best), best_open])
	return best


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


## Take a ship of a case out of the way of the next one.
func _park(s: Ship) -> void:
	if not is_instance_valid(s):
		return
	s.collision_layer = 0
	s.collision_mask = 0
	s.visible = false
	s.global_position = Vector2(500.0, 500.0)


## The hull with a Broadside.
func _broadside_hull() -> String:
	for hid: String in Ships.HULLS:
		if str(Ships.HULLS[hid].get("special", "")) == "broadside":
			return hid
	return "destroyer"


## Every script variable of `o` as [name, value], objects but the gun's run and target left out.
func _vars(o: Object, skip: Array) -> Array:
	var out: Array = []
	for p: Dictionary in o.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		var n := str(p["name"])
		if n in skip:
			continue
		var v: Variant = o.get(n)
		if typeof(v) == TYPE_OBJECT:
			v = "object" if v != null else "null"
		out.append([n, v])
	return out


## Everything a gun holds: all its fields, its target's uid and its run's fields.
func _gun_state(m: WeaponMount) -> Array:
	var out := _vars(m, ["owner", "def", "run", "target"])
	out.append(m.target.uid if m.target != null and is_instance_valid(m.target) else 0)
	if m.run != null:
		out.append(_vars(m.run, ["def", "_def"]))
	return out


## The rounds spawned since the list of rounds was `base` long: place, velocity, life, damage, kind and team.
func _rounds(base: int) -> Array:
	var pr := world.projectiles
	var out: Array = []
	for k in range(base, pr.active.size()):
		var i := pr.active[k]
		out.append([pr.pos[i], pr.vel[i], pr.life[i], pr.dmg[i], pr.kind[i], pr.team[i]])
	return out


## Take back every round spawned since the list was `base` long.
func _drop_rounds(base: int) -> void:
	var pr := world.projectiles
	for k in range(base, pr.active.size()):
		pr._kill(pr.active[k])
	pr.active.resize(base)


## "" when the two lists of per-tick rows are equal bytes, else the first tick that differs.
func _first_diff(old: Array, got: Array) -> String:
	for i in mini(old.size(), got.size()):
		if var_to_bytes(old[i]) != var_to_bytes(got[i]):
			return "at step %d: new %s, old %s" % [i, str(got[i]).left(600), str(old[i]).left(600)]
	if old.size() != got.size():
		return "the old made %d steps, the new %d" % [old.size(), got.size()]
	return ""


# --- g: the guns -------------------------------------------------------------------

## The judge: the old Ship._weapons(), word for word.
func _old_weapons(s: Ship, dt: float) -> void:
	var c := s.controls
	var t: TeamState = world.teams[s.team]
	if s.run_mount != null:
		RunFan.tick(s)
	var off := s.systems_off()
	var held := s.charge_t > 0.0 and s.charge_side != 0
	var volley := s.volley_now
	s.volley_now = false
	var window := s.special_t > 0.0 and s.charge_side != 0 and String(s.def.get("special", "")) == "broadside"
	if s.parts == null and not off and not (held or volley or window):
		for m: WeaponMount in s.mounts:
			if m.kind == Rules.W_TORP:
				m.torp_hp_mult = 1.0 + t.torp_hp_bonus
			m.out_latch = m.out_latch and c.fire
			m.hold = false
			m.update(dt, c.aim_point, c.fire and not m.out_latch, s.fire_mult, s.dmg_mult, s.range_mult, s.energy)
		return
	var slew := s.parts.sensor_slew() if s.parts != null else 1.0
	for mi in s.mounts.size():
		var m: WeaponMount = s.mounts[mi]
		if m.kind == Rules.W_TORP:
			m.torp_hp_mult = 1.0 + t.torp_hp_bonus
		var mult := s.fire_mult
		if s.parts != null:
			m.slew_mult = slew
			m.mend_work = s.repair.mount_factor(s.parts, mi) if s.repair != null and mi < s.base_mounts else 1.0
			var ps := s.parts.mount_state(mi) if mi < s.base_mounts else ShipSystems.WORKING
			if ps == ShipSystems.OFF:
				m.beam_firing = false
				m.beam_on = 0.0
				m.cancel_bolt()
				m.engaged = false
				if s.parts.model and (m.is_bolt or m.run != null):
					m.out_latch = c.fire
				if s.parts.model:
					m.out_tick(dt, c.fire, c.fire and not off)
				continue
			if ps == ShipSystems.DEGRADED:
				mult *= 0.5
		if off and (m.mount_type == WeaponMount.AUTO or m.battery):
			m.beam_firing = false
			continue
		m.out_latch = m.out_latch and c.fire
		var trigger: bool = c.fire and not off and not m.out_latch
		m.hold = false
		if (held or volley or window) and m.mount_type != WeaponMount.FIXED and int(signf(m.offset.y)) == s.charge_side:
			if window:
				mult *= 1.5
			if m.battery and (held or volley):
				m.hold = true
				trigger = false
				if volley:
					m.cd = 0.0
					m.beam_off = 0.0
					trigger = true
		m.update(dt, c.aim_point, trigger, mult, s.dmg_mult, s.range_mult, s.energy)


## Every weapon on every mount type for `owner`, several guns of every kind with the idle swing and the battery.
func _all_guns(owner: Unit) -> Array[WeaponMount]:
	var out: Array[WeaponMount] = []
	var i := 0
	for wid: String in Weapons.WEAPONS:
		for type_name: String in ["fixed", "turret", "auto"]:
			var m := WeaponMount.new(owner, wid, type_name, Vector2(20.0, 30.0 if i % 2 == 0 else -30.0), 150.0, 180.0 if i % 11 == 7 else 0.0)
			m.idle_boost = i % 5 == 0
			m.battery = type_name == "turret" and i % 7 == 1
			out.append(m)
			i += 1
	return out


## The drawn inputs of GUN_TICKS ticks: the trigger holds for stretches, so that there are rests and first presses.
func _gun_draws() -> Array:
	var out: Array = []
	var fire := false
	for tick in GUN_TICKS:
		if rng.randf() < 0.12:
			fire = not fire
		out.append({"fire": fire, "aim": _polar(rng.randf_range(100.0, 900.0), rng.randf_range(-PI, PI)), "rot": rng.randf_range(-PI, PI),
			"vel": _polar(rng.randf_range(0.0, 500.0), rng.randf_range(-PI, PI)), "fire_mult": [1.0, 1.25, 0.8, 2.0][rng.randi() % 4],
			"dmg": [1.0, 1.2][rng.randi() % 2], "range": [1.0, 1.0, 1.08, 1.3][rng.randi() % 4], "energy": [1.0, 1.0, 1.0, 0.01, 0.0][rng.randi() % 5],
			"vent": rng.randf() < 0.03, "lock": rng.randf() < 0.03, "charge": rng.randi() % 24, "part": rng.randi() % 400,
			"part_hp": rng.randi() % 3})
	return out


## One run of the gun loop over the drawn ticks: the old one (`old`) or the game's. Returns a row for every tick and one
## die drawn after.
func _gun_run(s: Ship, draws: Array, old: bool, seen: Dictionary) -> Array:
	var guns := _all_guns(s)
	s.mounts = guns
	s.run_mount = null
	s.volley_now = false
	var kept: Array = []
	if s.parts != null:
		kept = [s.parts.offline.duplicate(), s.parts.hp.duplicate()]
	s.energy.fill()
	s.energy.spent = 0.0
	var base := world.projectiles.active.size()
	var rows: Array = []
	var was_fire := false
	seed(4411)
	for d: Dictionary in draws:
		var c := s.controls
		s.global_position = _empty
		s.rotation = d["rot"]
		s.velocity = d["vel"]
		s.fire_mult = d["fire_mult"]
		s.dmg_mult = d["dmg"]
		s.range_mult = d["range"]
		s.energy.value = s.energy.max_value * float(d["energy"])
		s.venting = d["vent"]
		s.overload_left = 1.0 if d["lock"] else 0.0
		var charge: int = d["charge"]
		s.charge_t = 1.0 if charge == 1 else 0.0
		s.charge_side = 1 if charge >= 1 and charge <= 3 else 0
		s.volley_now = charge == 2
		s.special_t = 2.0 if charge == 3 else 0.0
		c.fire = d["fire"]
		c.aim_point = _empty + (d["aim"] as Vector2)
		# A part knocked out or hurt, or all put back.
		if s.parts != null:
			var roll: int = d["part"]
			if roll < s.parts.hp.size():
				var most: int = int((s.parts.rows[roll] as Dictionary)["hp_max"])
				s.parts.offline[roll] = 1 if d["part_hp"] == 0 else 0
				s.parts.hp[roll] = 0 if d["part_hp"] == 0 else (most / 4 if d["part_hp"] == 1 else most)
			elif roll > 380:
				for i in s.parts.hp.size():
					s.parts.offline[i] = 0
					s.parts.hp[i] = int((s.parts.rows[i] as Dictionary)["hp_max"])
		var before := world.projectiles.active.size()
		if old:
			_old_weapons(s, DT)
			if not c.fire:
				for m: WeaponMount in guns:
					if m.mount_type == WeaponMount.FIXED and m.run == null and not m.is_beam:
						seen["resting"] += 1
			elif not was_fire and world.projectiles.active.size() > before:
				seen["first press fired"] += 1
		else:
			s._weapons(DT)
		was_fire = c.fire
		var row: Array = [_rounds(before), s.energy.value, s.energy.spent, s.volley_now]
		for m: WeaponMount in guns:
			row.append(_gun_state(m))
		rows.append(row)
	rows.append(randi())
	seen["rounds"] += world.projectiles.active.size() - base
	_drop_rounds(base)
	if s.parts != null:
		s.parts.offline = kept[0]
		s.parts.hp = kept[1]
	return rows


## The judge: the old Minion.sim_update(), word for word, with the old walk and the old gun loop.
func _old_minion_update(m: Minion, tick_dt: float) -> void:
	if not m.alive:
		return
	m.position += m.velocity * tick_dt
	m._skip = not m._skip
	if m._skip:
		return
	var dt := tick_dt * 2.0
	if m.flash > 0.0:
		m.flash = maxf(0.0, m.flash - dt)
	m.shields.tick(dt, 1.0)
	m.think_t -= dt
	if m.think_t <= 0.0:
		m.think_t = 0.25
		m._think()
	var aim := m.position + Vector2.from_angle(m.rotation) * 500.0
	var firing := false
	if m.target != null and is_instance_valid(m.target) and m.target.alive:
		var tp := MinionTargeting.target_point(m)
		var d := m.position.distance_to(tp)
		var m0 := m.mounts[0]
		var reach := m0.reach
		var lead := Util.lead_point(m.position, m.velocity * 0.35, tp, m.target.velocity, m._round_speed)
		aim = lead + m._aim_offset * d
		m.aim_pt = aim
		MinionFlight.combat_move(m, tp, d, reach, dt)
		firing = d < reach + (0.0 if m.target is Mothership else m.target.hit_radius())
		if m0.mount_type == WeaponMount.FIXED and firing:
			var trad := 170.0 if m.target is Mothership else m.target.hit_radius()
			var ad := aim.distance_to(m.position)
			var tol := clampf(atan2(trad + 15.0, maxf(1.0, ad)), 0.08, 0.3)
			firing = absf(Util.ang_diff(m.rotation, (aim - m.position).angle())) < tol
	else:
		m.target = null
		_old_lane_move(m, dt)
	for g in m.mounts:
		g.update(dt, aim, firing, 1.0, m.stat_scale, 1.0, null)


## The minions' half of g1: the whole sim_update() with every gun, a foe at a drawn place or none.
func _gun_minion(seen: Dictionary) -> String:
	var foe := world.spawn_minion(0, "corvette", "mid", _empty + Vector2(600.0, 0.0))
	var draws: Array = []
	var has := false
	for tick in GUN_TICKS * 2:
		if rng.randf() < 0.05:
			has = not has
		draws.append({"has": has, "at": _polar(rng.randf_range(60.0, 900.0), rng.randf_range(-0.2, 0.2)), "turn": rng.randf_range(-0.05, 0.05),
			"scale": [1.0, 1.3][rng.randi() % 2]})
	var runs: Array = []
	for old in [true, false]:
		var m := world.spawn_minion(1, "fighter", "mid", _empty)
		m.mounts = _all_guns(m)
		m.think_t = 1.0e9
		m._skip = false
		m.orbit = 1.0
		m.rotation = 0.0
		m.velocity = Vector2.ZERO
		var base := world.projectiles.active.size()
		var rows: Array = []
		seed(5522)
		for d: Dictionary in draws:
			m.stat_scale = d["scale"]
			m.rotation += float(d["turn"])
			foe.global_position = m.position + (d["at"] as Vector2).rotated(m.rotation)
			m.target = foe if d["has"] else null
			var before := world.projectiles.active.size()
			if old:
				_old_minion_update(m, DT)
				if world.projectiles.active.size() > before:
					seen["minion fired"] += 1
				elif not d["has"]:
					seen["minion walked"] += 1
			else:
				m.sim_update(DT)
			var row: Array = [_rounds(before), m.position, m.velocity, m.rotation]
			for g: WeaponMount in m.mounts:
				row.append(_gun_state(g))
			rows.append(row)
		rows.append(randi())
		_drop_rounds(base)
		runs.append(rows)
		m.global_position = Vector2(700.0, 700.0)
		m.alive = false
	foe.alive = false
	return _first_diff(runs[0], runs[1])

## Every gun on two ships (one with a Broadside) and on a minion.
func _g1() -> String:
	var seen := {"resting": 0, "first press fired": 0, "rounds": 0, "minion fired": 0, "minion walked": 0}
	for hid: String in ["fighter", _broadside_hull()]:
		var s := _launch(hid, _empty)
		var draws := _gun_draws()
		var old := _gun_run(s, draws, true, seen)
		var got := _gun_run(s, draws, false, seen)
		var bad := _first_diff(old, got)
		_park(s)
		if bad != "":
			return "%s, %s" % [hid, bad]
	var mbad := _gun_minion(seen)
	print("speed4_check: INFO g1 %s" % str(seen))
	if mbad != "":
		return "minion, %s" % mbad
	if not seen.values().all(func(n: int) -> bool: return n >= 5):
		return "the guns did not reach every arm: %s" % str(seen)
	return OK_END


# --- r: the repair's pace ----------------------------------------------------------

## A drone mends a gun, then an engine, then nothing (and again): old and new gun loop on a ship of their own each.
func _r1() -> String:
	var hid := _broadside_hull()
	var runs: Array = []
	var seen := {"slowed gun ticks": 0, "engine ticks": 0, "idle ticks": 0, "rounds": 0}
	for old in [true, false]:
		var s := _launch(hid, _empty)
		if s.parts == null:
			return "the %s has no parts" % hid
		if s.repair == null:
			s.repair = ShipRepair.new()
		s.run_mount = null
		var gun_part := -1
		for mi in mini(s.base_mounts, s.parts.mount_part.size()):
			if s.parts.mount_part[mi] >= 0:
				gun_part = s.parts.mount_part[mi]
				break
		var engine_part := s.parts.engine if s.parts.engine >= 0 else s.parts.pod_l
		if gun_part < 0 or engine_part < 0:
			return "no gun part (%d) or engine part (%d) on the %s" % [gun_part, engine_part, hid]
		var rows: Array = []
		var base := world.projectiles.active.size()
		seed(6633)
		for tick in 1200:
			# A gun, an engine, nothing, a gun, nothing: a gun left unmended must work at full pace again.
			var mended: int = [gun_part, engine_part, -1, gun_part, -1][(tick / 100) % 5]
			s.repair.part = mended
			s.global_position = _empty
			s.rotation = 0.0
			s.velocity = Vector2.ZERO
			s.controls.fire = true
			s.controls.aim_point = _empty + Vector2(0.0, 700.0 if (tick / 150) % 2 == 0 else -700.0)
			s.energy.value = s.energy.max_value
			var before := world.projectiles.active.size()
			if old:
				_old_weapons(s, DT)
			else:
				s._weapons(DT)
			var row: Array = [_rounds(before)]
			for m: WeaponMount in s.mounts:
				row.append([m.mend_work, m.cd, m.beam_off])
				if old and m.mend_work < 1.0:
					seen["slowed gun ticks"] += 1
			if old:
				seen["engine ticks"] += 1 if mended == engine_part else 0
				seen["idle ticks"] += 1 if mended == -1 else 0
			rows.append(row)
		if old:
			seen["rounds"] = world.projectiles.active.size() - base
		_drop_rounds(base)
		runs.append(rows)
		_park(s)
	print("speed4_check: INFO r1 %s" % str(seen))
	var bad := _first_diff(runs[0], runs[1])
	if bad != "":
		return bad
	if not seen.values().all(func(n: int) -> bool: return n >= 20):
		return "the mending did not reach every arm: %s" % str(seen)
	return OK_END


# --- w: the walk -------------------------------------------------------------------

## The judge: the old MinionFlight.lane_move(), word for word.
func _old_lane_move(m: Minion, dt: float) -> void:
	var goal: Vector2
	match str(m.order.get("type", "lane")):
		"move", "hold":
			goal = m.order.get("pos", m.position)
		_:
			if m.path.is_empty():
				goal = m.world.mothership(1 - m.team).position
			else:
				m.path_i = Steer.advance(m.path, m.path_i, m.position, 700.0)
				goal = m.path[m.path_i]
				if m.path_i >= m.path.size() - 1:
					var ems := m.world.mothership(1 - m.team)
					if ems != null and ems.alive:
						goal = ems.position
				elif not MinionFlight._in_corridor(m):
					var line := Util.project_on_polyline(m.position, m.lane_line)
					if float(line["dist"]) > m.lane_half:
						goal = Util.polyline_at(m.lane_line, float(line["s"]) + MinionFlight.REJOIN_AHEAD)
	var max_s := minf(m.speed, Minions.FORMATION_SPEED)
	var to := goal - m.position
	var d := to.length()
	var want := Vector2.ZERO
	if d >= 1.0:
		want = to / d * (max_s if d > 300.0 else max_s * d / 300.0)
	MinionFlight.steer(m, want, dt)
	MinionFlight.rock_push(m, d > 300.0, dt)
	if m.velocity.length_squared() > Minions.MIN_HEADING_SPEED * Minions.MIN_HEADING_SPEED:
		MinionFlight.face(m, m.velocity.angle(), dt)

## Everything a step of the walk writes.
func _walk_row(m: Minion) -> Array:
	return [m.position, m.velocity, m.rotation, m.path_i, m._pin_t, m._unpin_t]


## The same minion twice: one for the old walk, one for the new.
func _twins(team: int, type_id: String, lane: String, at: Vector2) -> Array:
	var a := world.spawn_minion(team, type_id, lane, at)
	var b := world.spawn_minion(team, type_id, lane, at)
	b.orbit = a.orbit
	a.rotation = 0.0
	b.rotation = 0.0
	return [a, b]

## Long walks: pushed, pinned, shoved off the lane, sent to another lane.
func _w1() -> String:
	var types: Array = Minions.TYPES.keys()
	var pairs: Array = []
	var rocks := world.asteroids
	var beside := 0
	for i in WALKERS:
		var lane: String = MapLayout.LANE_ORDER[i % MapLayout.LANE_ORDER.size()]
		var line := MapLayout.lane_points(lane, i % 2)
		var at := Util.polyline_at(line, Util.polyline_length(line) * rng.randf_range(0.1, 0.8))
		var type_id: String = types[i % types.size()]
		# Every third starts from rest beside a rock.
		var rest := i % 3 == 0 and rocks.pos.size() > 0
		if rest:
			var k := rng.randi() % rocks.pos.size()
			at = rocks.pos[k] + _polar(rocks.rad[k] + 30.0, rng.randf_range(-PI, PI))
			beside += 1
		var two := _twins(i % 2, type_id, lane, at)
		for m: Minion in two:
			m.velocity = Vector2.ZERO if rest else _polar(200.0, float(i))
		pairs.append(two)
	var seen := {"beside a rock": beside, "slow starts": 0, "unpinned": 0, "kept yes used": 0, "outside": 0, "shoved": 0, "new lanes": 0, "last leg": 0}
	var scratch := PackedInt32Array()
	for step in WALK_STEPS:
		for i in pairs.size():
			var a: Minion = pairs[i][0]
			var b: Minion = pairs[i][1]
			if rng.randf() < 0.05:
				var shove := _polar(rng.randf_range(0.0, 60.0), rng.randf_range(-PI, PI))
				a.position += shove
				b.position += shove
				seen["shoved"] += 1
			if rng.randf() < 0.002:
				var lane: String = MapLayout.LANE_ORDER[rng.randi() % MapLayout.LANE_ORDER.size()]
				a.set_lane(lane)
				b.set_lane(lane)
				seen["new lanes"] += 1
			if step % 15 == i % 15:
				var push := Steer.avoid_rocks(rocks, a.position, a.radius, a.velocity * 0.5, scratch)
				a._rock_push = push
				b._rock_push = push
			# Some are held still by a push against all they do, so that they are pinned and then fly on through it.
			if i % 5 == 1 and not a.path.is_empty() and (step / 250) % 2 == 0:
				var hold := -a.velocity / (DT * 2.0) - (a.path[a.path_i] - a.position).normalized() * a.accel
				a._rock_push = hold
				b._rock_push = hold
			if a.velocity.length_squared() <= Minions.MIN_HEADING_SPEED * Minions.MIN_HEADING_SPEED:
				seen["slow starts"] += 1
			if a._unpin_t > 0.0:
				seen["unpinned"] += 1
			if b.position.distance_to(b._in_at) < b._in_r:
				seen["kept yes used"] += 1
			if a.path_i >= a.path.size() - 1:
				seen["last leg"] += 1
			_old_lane_move(a, DT * 2.0)
			b.walk(DT * 2.0)
			if var_to_bytes(_walk_row(a)) != var_to_bytes(_walk_row(b)):
				return "minion %d (%s) step %d: new %s, old %s" % [i, a.mtype, step, str(_walk_row(b)), str(_walk_row(a))]
			if Util.dist_to_polyline(a.position, a.lane_line) > a.lane_half:
				seen["outside"] += 1
			a.position += a.velocity * DT * 2.0
			b.position += b.velocity * DT * 2.0
	for two: Array in pairs:
		for m: Minion in two:
			m.alive = false
	print("speed4_check: INFO w1 %s" % str(seen))
	if not seen.values().all(func(n: int) -> bool: return n >= 5):
		return "the walk did not reach every arm: %s" % str(seen)
	return OK_END


## A minion 1.5 inside the edge takes a step (the yes is kept), is shoved 2 outward and takes the next.
func _w2() -> String:
	var seen := {"places": 0, "outside after the shove": 0, "turned back": 0}
	var twins := {}
	for n in EDGE_PLACES:
		var lane_i := n % MapLayout.LANE_ORDER.size()
		var team := (n / MapLayout.LANE_ORDER.size()) % 2
		var lane: String = MapLayout.LANE_ORDER[lane_i]
		var key := "%s %d" % [lane, team]
		if not twins.has(key):
			twins[key] = _twins(team, "fighter", lane, MapLayout.lane_points(lane, team)[1])
		var a: Minion = twins[key][0]
		var b: Minion = twins[key][1]
		var line := a.lane_line
		var leg := rng.randi_range(0, maxi(line.size() - 3, 0))
		var side := 1.0 if (n / 6) % 2 == 0 else -1.0
		var normal := (line[leg + 1] - line[leg]).orthogonal().normalized() * side
		var p := line[leg].lerp(line[leg + 1], rng.randf_range(0.25, 0.75)) + normal * (a.lane_half - 1.5)
		# A goal that is not the last one and lies far along the leg.
		var far := p + (line[leg + 1] - line[leg]).normalized() * 6000.0
		var path := PackedVector2Array([far, far + Vector2(5000.0, 0.0)])
		for m: Minion in [a, b]:
			m.lane_line = line
			m.path = path
			m.path_i = 0
			m.position = p
			m.velocity = Vector2.ZERO
			m.rotation = 0.0
			m._rock_push = Vector2.ZERO
			m._pin_t = 0.0
			m._unpin_t = 0.0
			m.lane_leg = leg
		_old_lane_move(a, DT * 2.0)
		b.walk(DT * 2.0)
		if var_to_bytes(_walk_row(a)) != var_to_bytes(_walk_row(b)):
			return "place %d, first step: new %s, old %s" % [n, str(_walk_row(b)), str(_walk_row(a))]
		var shove := normal * 2.0
		a.position += shove
		b.position += shove
		a.velocity = Vector2.ZERO
		b.velocity = Vector2.ZERO
		seen["places"] += 1
		var outside := float(Util.project_on_polyline(a.position, line)["dist"]) > a.lane_half
		_old_lane_move(a, DT * 2.0)
		b.walk(DT * 2.0)
		if outside:
			seen["outside after the shove"] += 1
			if a.velocity.normalized().dot((far - a.position).normalized()) < 0.999:
				seen["turned back"] += 1
		if var_to_bytes(_walk_row(a)) != var_to_bytes(_walk_row(b)):
			return "%s place %d (leg %d, side %d), after the shove: new %s, old %s" % [lane, n, leg, int(side), str(_walk_row(b)), str(_walk_row(a))]
	for two: Array in twins.values():
		for m: Minion in two:
			m.alive = false
	print("speed4_check: INFO w2 %s" % str(seen))
	if seen["outside after the shove"] < 100 or seen["turned back"] < 100:
		return "the places did not reach the edge: %s" % str(seen)
	return OK_END


# --- q: the quiet turn -------------------------------------------------------------

## The judge: the old Ship.sim_update(), word for word (less its profiling lines).
func _old_ship_update(s: Ship, dt: float) -> void:
	if not s.alive:
		return
	if s.controller != null:
		s.controller.update(s, dt)
	s._timers(dt)
	if not s.alive:
		s.controls.clear_edges()
		return
	s._requests()
	if not s.alive:
		s.controls.clear_edges()
		return
	s.stats_t -= dt
	if s.stats_dirty or s.stats_t <= 0.0:
		s.recompute_stats()
	ShipFlight.fly(s, dt)
	ShipFlight.move(s)
	if not s.alive:
		return
	s.energy.tick(dt, OverloadRules.VENT_REFILL_MULT if s.venting else 1.0)
	s.shields.tick(dt, s.regen_mult, s.shield_delay_bonus)
	# A count for q2, nothing of the old body: the overload step clears the number again.
	_old_blocked += 1 if s.shields.last_blocked > 0.0 else 0
	s._overload_step(dt)
	s._weapons(dt)
	if s.has_escorts:
		ShipAbilities.manage_escort_drones(s)
	s.controls.clear_edges()


## Everything a ship's turn can write.
func _ship_row(s: Ship) -> Array:
	var c := s.controls
	var sh := s.shields
	var e := s.energy
	var row: Array = [s.alive, s.position, s.velocity, s.rotation, s.hull, e.value, e.hard, e.spent, e.max_value, e.regen, e.mode,
		sh.values, sh.last_blocked, sh.dark, sh.focus, sh.since_hit, s.overload_left, s.venting, s.special_cd, s.special_t, s.focus_cd,
		s.energy_cd, s.abandon_at - world.tick_count if s.abandon_at > 0 else s.abandon_at, s.stats_dirty,s.stats_t, s.charge_t, s.charge_side, s.boosting, s.drifting, s.thrust_main,
		s.thrust_port, s.thrust_star, s.throttle, s.straight_t, s.profile.state, s.profile.kit_count(), s.kit_drones.size(),
		world.leaving.has(s.uid)]
	_ctl_at = row.size()
	row.append([c.forward, c.strafe, c.boost, c.fire, c.special, c.cancel_run, c.focus_request, c.energy_request, c.use_kit,
		c.vent, c.dock, c.abandon, c.drift, c.auto_ok])
	for m: WeaponMount in s.mounts:
		row.append([m.cd, m.angle, m.engaged, m.range_now, m.spray_n, m.spray_up, m.idle_t, m.mend_work, m.out_latch, m.beam_on,
			m.run.on if m.run != null else false])
	return row


## A fresh pilot's ship beside its own mothership, hurt, half charged and with repair kits, at rest.
func _quiet_ship(hid: String) -> Ship:
	var ms := world.mothership(1)
	var s := _launch(hid, ms.global_position + Vector2(0.0, -(ms.dock_radius() * 0.5 + 200.0)), 1)
	s.rotation = 0.3
	s.hull = s.hull_max * 0.6
	s.energy.value = s.energy.max_value * 0.5
	s.profile.inventory[0] = {"id": Items.KIT["id"], "count": 3}
	s.focus_cd = 0.0
	s.energy_cd = 0.0
	s.special_cd = 0.0
	s.stats_t = 0.2
	s.stats_dirty = false
	s.controls.face_point = s.global_position + Vector2(900.0, 0.0)
	s.controls.aim_point = s.controls.face_point
	return s


## Old and new turn of the same state, `ticks` in a row, each on a fresh ship of hull `hid` that `prepare` sets up.
## Returns "" or what differs; `after` is asked of the new ship when its ticks are done.
func _both_turns(hid: String, ticks: int, prepare: Callable, after := Callable()) -> String:
	var runs: Array = []
	for old in [true, false]:
		world.leaving.clear()
		var s := _quiet_ship(hid)
		prepare.call(s)
		# The two ships have their own uids: the tick is set so that tick and uid add up to the same for both, and what a
		# ship does every so many ticks (the hull following its parts) falls alike in both runs.
		var tick_kept := world.tick_count
		world.tick_count = LifeData.FOLLOW_TICKS * 1000 + 1 - s.uid
		var base := world.projectiles.active.size()
		var rows: Array = []
		seed(7744)
		for tick in ticks:
			if old:
				_old_ship_update(s, DT)
			else:
				s.sim_update(DT)
			rows.append(_ship_row(s))
		rows.append(randi())
		_drop_rounds(base)
		runs.append(rows)
		if not old and after.is_valid():
			after.call(s)
		for d: Variant in s.kit_drones:
			if is_instance_valid(d):
				world.combat.kill_silently(d)
		s.kit_drones.clear()
		_park(s)
		world.leaving.clear()
		world.tick_count = tick_kept
	_old_rows = runs[0]
	return _first_diff(runs[0], runs[1])


## The old run's rows without the control sheet (a press stands on the sheet whether or not the ship takes it).
func _states() -> Array:
	var out: Array = []
	for row: Variant in _old_rows:
		if row is Array:
			var copy: Array = (row as Array).duplicate()
			copy.remove_at(_ctl_at)
			out.append(copy)
		else:
			out.append(row)
	return out


## Put ship `s` where the press of request `n` is taken.
func _stage_for(s: Ship, n: String) -> void:
	match n:
		"use_kit":
			# With damage_model on a kit is spent only when something is broken: knock one part out.
			if s.parts != null:
				var last := s.parts.hp.size() - 1
				s.parts.hp[last] = 0
				s.parts.offline[last] = 1
		"drift":
			s.velocity = Vector2.from_angle(s.rotation) * s.f_max
			s.energy.value = s.energy.max_value
		"auto_ok":
			# A computer's ship on a straight run that is long enough: it boosts by itself only when allowed.
			s.flown_by_computer = true
			s.controls.forward = 1.0
			s.velocity = Vector2.from_angle(s.rotation) * s.f_max
			s.controls.face_point = s.global_position + Vector2.from_angle(s.rotation) * 900.0
			s.straight_t = ShipFlight.AUTO_BOOST_SECS
			s.boost_rot = s.rotation
			s.energy.value = s.energy.max_value
		"cancel_run":
			# A torpedo run in progress, the trigger still held.
			s.energy.value = s.energy.max_value
			s.run_mount.run.pre(s.run_mount, true, false, s.energy)
			s.controls.fire = true
		"abandon":
			# With abandon ship off no ship has escape craft: give this one the leave a captain's ship has.
			s.can_abandon = true


## Every request is taken: the old turn with the press ends otherwise than the same turn without it (a press the ship
## refuses would be answered alike by the old and the new and pass unseen). Returns "" or what is wrong.
func _presses_taken(fields: Array) -> String:
	var names: Array = fields.map(func(f: Array) -> String: return f[0])
	var wanted: Array = ["special", "cancel_run", "focus_request", "energy_request", "use_kit", "vent", "dock", "abandon", "drift", "auto_ok"]
	for n: String in names:
		if not n in wanted:
			wanted.append(n)
	var taken: Array = []
	for n: String in wanted:
		if not n in names:
			return "the field %s was not found: %s" % [n, str(names)]
		var hid := "fighter"
		if n == "cancel_run":
			hid = "bomber"
		elif n == "special":
			hid = _broadside_hull()
		elif n == "abandon":
			hid = "destroyer"
		var value: Variant = fields[names.find(n)][1]
		var stage := func(s: Ship) -> void:
			_stage_for(s, n)
		var press := func(s: Ship) -> void:
			_stage_for(s, n)
			s.controls.set(n, value)
		var bad := _both_turns(hid, 2, stage)
		if bad != "":
			return "%s staged for %s, %s" % [hid, n, bad]
		var without := _states()
		bad = _both_turns(hid, 2, press)
		if bad != "":
			return "%s pressing %s, %s" % [hid, n, bad]
		if var_to_bytes(_states()) == var_to_bytes(without):
			return "the press of %s changed nothing on a %s" % [n, hid]
		taken.append(n)
	print("speed4_check: INFO q1 presses that changed the ship %s" % str(taken))
	return ""


## The fields of ShipControls that clear_edges() puts back, found by setting each and calling it: [name, the value set].
func _edge_fields() -> Array:
	var out: Array = []
	for p: Dictionary in ShipControls.new().get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		var n := str(p["name"])
		var c := ShipControls.new()
		var v: Variant = null
		match typeof(c.get(n)):
			TYPE_BOOL:
				v = not bool(c.get(n))
			TYPE_INT:
				v = 15 if n == "auto_ok" else 1
		if v == null:
			continue
		c.set(n, v)
		c.clear_edges()
		if c.get(n) != v:
			out.append([n, v])
	return out

## Every press a turn can carry, alone and in pairs, with and without a run mount, and the captain's J.
func _q1() -> String:
	var fields := _edge_fields()
	var names: Array = fields.map(func(f: Array) -> String: return f[0])
	var sets: Array = [[]]
	for i in fields.size():
		sets.append([fields[i]])
		for j in range(i + 1, fields.size()):
			sets.append([fields[i], fields[j]])
	var turns := 0
	for hid: String in ["fighter", "bomber"]:
		for want: Array in sets:
			var press := func(s: Ship) -> void:
				for f: Array in want:
					s.controls.set(f[0], f[1])
			var bad := _both_turns(hid, 2, press)
			turns += 1
			if bad != "":
				return "%s with %s, %s" % [hid, str(want), bad]
	# A captain's J alone, on a ship that can be left (only with both variants on).
	var left := {"able": false, "asked": false}
	if Game.variant_for(1, "abandon_ship") == "on" and Game.variant_for(1, "damage_model") == "on":
		var leave := func(s: Ship) -> void:
			left["able"] = s.can_abandon
			s.controls.abandon = true
		var look := func(s: Ship) -> void:
			left["asked"] = s.abandon_at > 0 and world.leaving.has(s.uid)
		var bad := _both_turns("destroyer", 1, leave, look)
		if bad != "":
			return "destroyer, c.abandon alone, %s" % bad
		if not left["able"] or not left["asked"]:
			return "the pilot's Destroyer: can abandon %s, the countdown began %s" % [left["able"], left["asked"]]
	print("speed4_check: INFO q1 fields %s, sets %d, turns %d, abandon %s" % [str(names), sets.size(), turns, str(left)])
	var unseen := _presses_taken(fields)
	return OK_END if unseen == "" else unseen

## The quiet turn's states round a full battery.
func _q2() -> String:
	var seen := {"hard above 0": 0, "lockout": 0, "venting": 0, "blocked": 0}
	for hid: String in ["fighter", _broadside_hull()]:
		for state: String in ["full", "a hair under", "blocked", "lockout", "vent"]:
			var put := func(s: Ship) -> void:
				s.energy.value = s.energy.max_value
				match state:
					"a hair under":
						s.energy.value = s.energy.max_value - 0.001
					"blocked":
						s.shields.last_blocked = 25.0
						s.shields.since_hit = 0.0
					"lockout":
						s.overload_left = 0.2
						s.energy.value = 10.0
					"vent":
						s.venting = true
						s.energy.value = s.energy.max_value * 0.4
			var blocked_before := _old_blocked
			var bad := _both_turns(hid, 30, put)
			if bad != "":
				return "%s, %s, %s" % [hid, state, bad]
			# What the old run really went through, read from its own rows (the last entry is the die).
			for i in _old_rows.size() - 1:
				var row: Array = _old_rows[i]
				seen["hard above 0"] += 1 if float(row[ROW_HARD]) > 0.0 else 0
				seen["lockout"] += 1 if float(row[ROW_LOCKOUT]) > 0.0 else 0
				seen["venting"] += 1 if bool(row[ROW_VENTING]) else 0
			seen["blocked"] += _old_blocked - blocked_before
	print("speed4_check: INFO q2 %s" % str(seen))
	if not seen.values().all(func(v: int) -> bool: return v >= 2):
		return "the old run did not reach every state: %s" % str(seen)
	return OK_END


## Hard energy alone: the shield rested, nothing blocked, no lockout and no Vent.
func _q3() -> String:
	var drained := {"ships": 0}
	for hid: String in ["fighter", _broadside_hull()]:
		var put := func(s: Ship) -> void:
			s.energy.value = s.energy.max_value - 30.0
			s.energy.hard = 30.0
			s.shields.since_hit = 100.0
			s.shields.last_blocked = 0.0
		var look := func(s: Ship) -> void:
			drained["ships"] += 1 if s.energy.hard < 30.0 else 0
		var bad := _both_turns(hid, 60, put, look)
		if bad != "":
			return "%s, %s" % [hid, bad]
	print("speed4_check: INFO q3 ships whose hard energy drained %d" % drained["ships"])
	if drained["ships"] < 2:
		return "the hard energy did not drain: %s" % str(drained)
	return OK_END


# --- n: the squadron's notes -------------------------------------------------------

## The judge: the old SquadronThink.slot_of(), word for word.
func _old_slot_of(w: World, rec: Squad, ship: Ship) -> Vector2:
	var e := rec.engine
	var mode := str(e.get("mode", "idle"))
	if mode == "stop":
		var pts: Dictionary = e.get("stop_pts", {})
		var p: Variant = pts.get(ship.uid)
		return p as Vector2 if p is Vector2 else ship.global_position
	if mode == "attack":
		return ship.global_position
	var anchor: Vector2 = e.get("anchor", ship.global_position)
	if mode == "escort":
		var charge := w.orders.unit_by_uid(int(e.get("charge", 0)))
		if charge == null:
			return anchor
		var idx := SquadronThink._index_of(e, ship)
		if bool(e.get("pocket", false)):
			if charge is Mothership:
				var ms := charge as Mothership
				return SquadEngine.mothership_slot(ms.global_position, ms.rotation, ms.half_len, ms.beam, idx)
			return SquadEngine.guard_slot(charge.global_position, charge.rotation, charge.radius, float(e.get("cone", 70.0)), idx)
		var hc := SquadEngine.frame_heading(e, w.tick_count, charge.velocity, charge.rotation)
		return SquadronThink._lead_slot(e, charge, hc, idx)
	if bool(e.get("anchored", false)):
		var heading := float(e.get("heading", 0.0))
		return anchor + SquadEngine.frame_to_world(deg_to_rad(heading), SquadronThink._offset(e, SquadronThink._index_of(e, ship)))
	var guide_uid := int(e.get("guide", -1))
	if ship.uid == guide_uid:
		return anchor
	var gu: Variant = w.by_uid.get(guide_uid)
	if gu == null or not is_instance_valid(gu) or not (gu as Unit).alive:
		return anchor
	var g := gu as Ship
	var hg := SquadEngine.frame_heading(e, w.tick_count, g.velocity, g.rotation)
	return SquadronThink._lead_slot(e, g, hg, maxi(SquadronThink._index_of(e, ship) - 1, 0))


## The judge: the old SquadronBrain._steer(), word for word.
func _old_steer(ai: SquadronBrain, ship: Ship) -> void:
	var e := ai.sq.engine
	if not e.has("mode"):
		return
	ai._me_uid = ship.uid
	var c := ship.controls
	var tick := world.tick_count
	var mode := str(e["mode"])
	ai.evade_t = maxf(0.0, float(ai.evade_until - tick) / 60.0)
	if tick < ai.evade_until:
		var away := (ship.global_position - ai.evade_from).normalized()
		ai.goal = ai.evade_from + away * 2600.0
		ai.target = null
		ai.lock_target = null
		ai.intent = ""
		ai.state = "lane"
		ai.combat.steer(ship)
		return
	var t: Unit = null
	var tu := int(e.get("target", 0))
	if tu != 0:
		t = world.orders.unit_by_uid(tu)
		if t != null and (not is_instance_valid(t) or not t.alive):
			t = null
	if t is Mothership and not world.teams[ship.team].ms_in_sight(t):
		t = null
	if t == null and PilotCombat.has_broadside(ship):
		ai.combat.forget_exposure()
	if mode == "attack" and t != null:
		ai.target = t
		ai.lock_target = t
		ai.intent = "push"
		ai.state = "lane"
		ai.goal = PilotTargeting.standoff(ship, t, ship.global_position)
		ai.combat.steer(ship)
		return
	ai.spacing_s = float(e.get("spacing", 110.0))
	ai.jungle = bool(e.get("jungle", false))
	var slot := _old_slot_of(world, ai.sq, ship)
	ai.goal = slot
	ai.intent = ""
	if mode == "retreat":
		_old_retreat_steer(ai, ship, t, slot)
		return
	var fighting := false
	if t != null:
		ai.target = t
		ai.lock_target = t
		fighting = not ai.combat.target_far(ship)
		if fighting:
			var lp: Vector2 = slot if str(e.get("leash", "slot")) == "slot" else (e.get("leash_at", slot) as Vector2)
			if ship.global_position.distance_to(lp) > float(e.get("chase", SquadronRules.HOLD_CHASE)):
				fighting = false
		if not fighting:
			ai.target = null
			ai.lock_target = null
	else:
		ai.target = null
		ai.lock_target = null
	c.fire = false
	c.boost = false
	c.special = false
	if fighting:
		ai.combat.fight(ship)
	else:
		if ai.run.phase != PilotRun.IDLE:
			ai.run.abandon()
		if t == null and int(e.get("idle_t", SquadronRules.RESUME_TICKS)) < SquadronRules.RESUME_TICKS and bool(e.get("anchored", false)):
			var sticks := SquadEngine.stick_values(Vector2.ZERO, ship.velocity, ship.rotation)
			c.forward = sticks.x
			c.strafe = sticks.y
			c.aim_point = c.face_point
		else:
			_old_fly_to(ai, ship, slot)
			if ship.uid == int(e.get("guide", -1)) and bool(e.get("catching", false)) and mode != "escort":
				c.forward = minf(c.forward, SquadronRules.CATCH_THROTTLE)
				c.boost = false
			if mode == "move" and t != null and ship.uid == int(e.get("guide", -1)) and not bool(e.get("anchored", false)):
				ai._take_shot(ship, t)
	if ship.run_mount != null:
		ai.run.settle(ship)


## The judge: the old SquadronBrain._retreat_steer(), word for word.
func _old_retreat_steer(ai: SquadronBrain, ship: Ship, t: Unit, slot: Vector2) -> void:
	var c := ship.controls
	ai.target = t
	ai.lock_target = t
	c.fire = false
	c.boost = false
	c.special = false
	if ai.run.phase != PilotRun.IDLE:
		ai.run.abandon()
	if RtsHulls.is_capital(ai.sq.hull_id):
		ai.flight.travel(ship, slot, 160.0)
	else:
		_old_fly_to(ai, ship, slot)
	c.aim_point = c.face_point
	if t != null and ship.run_mount == null:
		ai._take_shot(ship, t)
	if ship.run_mount != null:
		ai.run.settle(ship)


## The judge: the old SquadronBrain._fly_to(), word for word (with no rock between, as the case keeps it).
func _old_fly_to(ai: SquadronBrain, ship: Ship, slot: Vector2) -> void:
	var c := ship.controls
	var p := ship.global_position
	var d := p.distance_to(slot)
	ai.route_goal = Vector2.INF
	if ai.path_goal != Vector2.INF:
		ai.path = PackedVector2Array()
		ai.path_goal = Vector2.INF
	var e := ai.sq.engine
	var mode := str(e.get("mode", "idle"))
	var guide := int(e.get("guide", -1))
	var first := ai._me_uid == guide
	var own := first or bool(e.get("anchored", false)) or mode == "stop" or mode == "attack"
	var led: Variant = null
	var vel := Vector2.ZERO
	if mode == "escort":
		vel = ai._place_velocity()
	elif not own:
		led = world.by_uid.get(guide)
		if led != null and is_instance_valid(led) and (led as Unit).alive:
			vel = (led as Unit).velocity
	var brake := minf(ship.f_reverse, ship.f_strafe)
	if brake <= 0.0:
		brake = ship.f_accel
	var close := (slot - p) * SquadEngine.SLOT_PULL
	close = close.limit_length(sqrt(2.0 * SquadronBrain.BRAKE_SHARE * brake * d))
	var closing := false
	if ship.can_boost and not ship.slip and not ai.jungle:
		if mode == "escort":
			led = world.by_uid.get(int(e.get("charge", -1)))
		var far := mode == "move" and first and d > SquadEngine.MOVE_BOOST_DIST
		closing = SquadEngine.closes_up(ship, led, d, ai.spacing_s, true, far) and world.map.in_open_lane(p) and world.map.in_open_lane(slot)
	var wanted := (vel + close).limit_length(ship.f_max * (ship.f_boost_cap if closing else 1.0))
	SquadEngine.drive(ship, wanted, closing)
	if wanted.length() > 20.0:
		c.face_point = p + wanted.normalized() * 400.0
	else:
		c.face_point = p + Vector2.from_angle(ai._place_heading()) * 400.0
	c.aim_point = c.face_point
	c.boost = (closing or (SquadEngine.may_boost(d, ai.spacing_s, true, true) and not ai.jungle and ship.can_boost and world.map.in_open_lane(p) and world.map.in_open_lane(slot))) and ship.energy.fraction() > WingmanAI.BOOST_ENERGY
	ai.flight.avoid_rocks(ship)


## What a steer leaves: the slot (the brain's goal), the heading notes, the sticks and the brain's own notes.
func _steer_row(ai: SquadronBrain, s: Ship) -> Array:
	var c := s.controls
	var e := ai.sq.engine
	return [ai.goal, e.get("hs"), e.get("hs_tick"), c.forward, c.strafe, c.face_point, c.aim_point, c.boost, c.fire,
		c.special, c.auto_ok, ai.route_goal, ai.path, ai.path_goal, ai.state, ai.intent,
		ai.target.uid if ai.target != null and is_instance_valid(ai.target) else 0]


## Put ship `s` and its brain where a steer starts: the same state for the old one and for the new.
func _steer_start(ai: SquadronBrain, s: Ship, st: Dictionary) -> void:
	var c := s.controls
	s.global_position = st["p"]
	s.rotation = st["rot"]
	s.velocity = st["vel"]
	s.energy.value = s.energy.max_value
	c.forward = 0.0
	c.strafe = 0.0
	c.face_point = Vector2.ZERO
	c.aim_point = Vector2.ZERO
	c.boost = false
	c.fire = false
	c.special = false
	c.auto_ok = 15
	ai.goal = Vector2.ZERO
	ai.route_goal = Vector2.ONE
	ai.path = PackedVector2Array([st["p"]])
	ai.path_goal = st["p"]
	ai.state = "lane"
	ai.intent = ""
	ai.target = null
	ai.lock_target = null
	ai.evade_until = -1
	ai.rock_between = false


## The squadrons that fly, each with its ships that have a squadron brain.
func _squads() -> Array:
	var by := {}
	for s: Ship in world.ships:
		if s.alive and s.controller is SquadronBrain:
			var ai := s.controller as SquadronBrain
			if ai.sq == null:
				continue
			if not by.has(ai.sq):
				by[ai.sq] = []
			by[ai.sq].append(s)
	return by.values()

## Every mode and kind of guide: the slot, the heading notes and the sticks, then a call by hand.
func _n1() -> String:
	var all: Array = []
	for group: Array in _squads():
		all.append_array(group)
	if all.size() < 8:
		return "only %d squadron ships" % all.size()
	var seen := {"steers": 0, "by hand": 0, "no mode": 0, "retreat": 0, "escort": 0, "freed": 0, "dead": 0, "not listed": 0, "shot": 0}
	var gone := Node2D.new()
	var freed: Variant = gone
	gone.free()
	var modes: Array = ["move", "escort", "hold", "attack", "defend", "push", "stop", "retreat", "idle", ""]
	var bad := ""
	for i in 12:
		var s: Ship = all[(i * 5) % all.size()]
		var ai := s.controller as SquadronBrain
		var other: Ship = all[((i * 5) + 1) % all.size()]
		var keep_engine: Dictionary = ai.sq.engine.duplicate(true)
		var keep_flight := ai.flight
		var keep_alive := other.alive
		ai.flight = NoRocks.new(ai)
		for mode: String in modes:
			for guide: String in ["other", "self", "dead", "freed", "missing", "not listed"]:
				for n in 3:
					var line: PackedVector2Array = _lines[n % 3]
					var run := Util.polyline_length(line)
					var at := rng.randf_range(0.2, 0.7) * run
					var p := Util.polyline_at(line, at)
					var st := {"p": p, "rot": rng.randf_range(-PI, PI), "vel": _polar(s.f_max * rng.randf_range(0.0, 1.3), rng.randf_range(-PI, PI))}
					var e := {"uids": [other.uid, s.uid] if guide != "not listed" else [other.uid], "spacing": rng.randf_range(80.0, 200.0),
						"shape": rng.randi() % 5, "anchor": Util.polyline_at(line, at + rng.randf_range(100.0, 900.0)), "anchored": n == 2,
						"heading": rng.randf_range(-180.0, 180.0), "charge": other.uid, "catching": n == 1, "jungle": false, "target": 0,
						"hs": rng.randf_range(-PI, PI), "hs_tick": world.tick_count - rng.randi_range(0, 90),
						"idle_t": 0 if n == 2 and i % 2 == 0 else 9999}
					if mode != "":
						e["mode"] = mode
					e["guide"] = {"other": other.uid, "self": s.uid, "dead": other.uid, "freed": 999998, "missing": 999999, "not listed": other.uid}[guide]
					# A shot on the way: a target out of the leash, so that no fight starts.
					if mode == "move" and n == 0 and guide == "self":
						e["target"] = other.uid
						e["leash"] = "point"
						e["leash_at"] = p + Vector2(50000.0, 0.0)
						e["chase"] = 1.0
					other.alive = guide != "dead"
					other.velocity = _polar(other.f_max * rng.randf(), rng.randf_range(-PI, PI))
					if guide == "freed":
						world.by_uid[999998] = freed
					var rows: Array = []
					for old in [true, false]:
						ai.sq.engine.clear()
						ai.sq.engine.merge(e.duplicate(true))
						_steer_start(ai, s, st)
						if old:
							_old_steer(ai, s)
						else:
							ai._steer(s)
						var row := _steer_row(ai, s)
						# Then a call by hand, with other notes than the steer just read.
						var notes := ai.sq.engine
						notes["mode"] = "hold" if mode != "hold" else "move"
						notes["guide"] = s.uid if int(e["guide"]) != s.uid else other.uid
						notes["anchored"] = not bool(e["anchored"])
						_steer_start(ai, s, st)
						var slot := Util.polyline_at(line, at + 400.0)
						if old:
							_old_fly_to(ai, s, slot)
						else:
							ai._fly_to(s, slot)
						row.append_array(_steer_row(ai, s))
						rows.append(row)
					world.by_uid.erase(999998)
					seen["steers"] += 1
					seen["by hand"] += 1
					seen["no mode"] += 1 if mode == "" else 0
					seen["retreat"] += 1 if mode == "retreat" else 0
					seen["escort"] += 1 if mode == "escort" else 0
					seen["freed"] += 1 if guide == "freed" else 0
					seen["dead"] += 1 if guide == "dead" else 0
					seen["not listed"] += 1 if guide == "not listed" else 0
					seen["shot"] += 1 if int(e["target"]) != 0 else 0
					if var_to_bytes(rows[0]) != var_to_bytes(rows[1]) and bad == "":
						bad = "%s, mode '%s', guide %s, n %d: new %s, old %s" % [s.hull_id, mode, guide, n, str(rows[1]), str(rows[0])]
		ai.flight = keep_flight
		other.alive = keep_alive
		ai.sq.engine.clear()
		ai.sq.engine.merge(keep_engine)
	print("speed4_check: INFO n1 %s" % str(seen))
	if bad != "":
		return bad
	if not seen.values().all(func(v: int) -> bool: return v >= 10):
		return "the notes did not reach every arm: %s" % str(seen)
	return OK_END


## Three ships of one squadron ask in every order in one tick, the guide's place and velocity changed between them.
func _n2() -> String:
	var groups: Array = _squads().filter(func(g: Array) -> bool: return g.size() >= 3)
	if groups.is_empty():
		return "no squadron with three ships"
	var seen := {"squadrons": 0, "asks": 0, "heading turned": 0}
	for g in mini(groups.size(), 4):
		var ships: Array = (groups[g] as Array).slice(0, 3)
		var guide: Ship = ships[0]
		var keep_engine: Dictionary = (guide.controller as SquadronBrain).sq.engine.duplicate(true)
		var home := [guide.global_position, guide.velocity]
		seen["squadrons"] += 1
		for order: Array in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]:
			var e := {"mode": "move", "uids": [guide.uid, (ships[1] as Ship).uid, (ships[2] as Ship).uid], "spacing": 120.0, "shape": g % 5,
				"guide": guide.uid, "anchor": guide.global_position + Vector2(1500.0, 200.0), "anchored": false, "jungle": false, "target": 0,
				"hs": 0.3, "hs_tick": world.tick_count - 30, "idle_t": 9999}
			var rows: Array = []
			for old in [true, false]:
				var rec := (guide.controller as SquadronBrain).sq
				rec.engine.clear()
				rec.engine.merge(e.duplicate(true))
				var got: Array = []
				var k := 0
				for who: int in order:
					var s: Ship = ships[who]
					var ai := s.controller as SquadronBrain
					var keep_flight := ai.flight
					ai.flight = NoRocks.new(ai)
					guide.global_position = (home[0] as Vector2) + Vector2(40.0 * float(k), -15.0 * float(k))
					guide.velocity = _polar(150.0 + 90.0 * float(k), 0.9 * float(k))
					k += 1
					_steer_start(ai, s, {"p": (home[0] as Vector2) + Vector2(-200.0, 120.0 * float(who)), "rot": 0.2, "vel": Vector2(50.0, 10.0)}
						if s != guide else {"p": guide.global_position, "rot": 0.2, "vel": guide.velocity})
					if old:
						_old_steer(ai, s)
					else:
						ai._steer(s)
					got.append(_steer_row(ai, s))
					ai.flight = keep_flight
					seen["asks"] += 1 if old else 0
				if old and float(rec.engine.get("hs", 0.3)) != 0.3:
					seen["heading turned"] += 1
				rows.append(got)
			guide.global_position = home[0]
			guide.velocity = home[1]
			var bad := _first_diff(rows[0], rows[1])
			if bad != "":
				return "order %s, %s" % [str(order), bad]
		var sq := (guide.controller as SquadronBrain).sq
		sq.engine.clear()
		sq.engine.merge(keep_engine)
	print("speed4_check: INFO n2 %s" % str(seen))
	if seen["heading turned"] < 6:
		return "the heading did not turn: %s" % str(seen)
	return OK_END


# --- l: the shove ------------------------------------------------------------------

## The judge: the minions' part of the old WorldSeparation.separate(), word for word.
func _old_minion_shove(scratch: Array) -> void:
	for a in world.minions:
		if not a.alive:
			continue
		for mini_v: Variant in world.unit_hash.query(a.global_position, a.radius * 2.0 + 40.0, scratch):
			if mini_v == null or not is_instance_valid(mini_v):
				continue
			var b := mini_v as Unit
			if b == a or not b.alive or b.kind != Unit.K_MINION:
				continue
			var d := a.global_position.distance_to(b.global_position)
			var min_d := a.radius + b.radius + 10.0
			if d >= min_d or d < 0.001:
				continue
			a.global_position -= (b.global_position - a.global_position) / d * (min_d - d) * 0.5

## Heaps of minions with ships, dead and freed units: where one shove leaves every minion.
func _l2() -> String:
	var types: Array = Minions.TYPES.keys()
	var pool: Array = []
	for i in 40:
		pool.append(world.spawn_minion(i % 2, types[i % types.size()], "mid", Vector2(900.0 + 100.0 * float(i), 900.0)))
	var ships: Array = [_launch("fighter", _empty), _launch("bomber", _empty), _launch("destroyer", _empty)]
	var seen := {"heaps": 0, "moved": 0, "dead": 0, "freed": 0, "with ships": 0, "twice pushed": 0}
	for h in HEAPS:
		var n := rng.randi_range(2, 40)
		var wide := rng.randf_range(20.0, 40.0 + 6.0 * float(n))
		for i in pool.size():
			var m: Minion = pool[i]
			if i < n:
				m.alive = true
				m.global_position = _empty + _polar(wide * sqrt(rng.randf()), rng.randf_range(-PI, PI))
			else:
				m.alive = false
				m.global_position = Vector2(900.0 + 100.0 * float(i), 900.0)
		for k in ships.size():
			(ships[k] as Ship).global_position = _empty + _polar(rng.randf() * wide, rng.randf() * TAU) if h % 2 == 0 else Vector2(3000.0 + 300.0 * float(k), 500.0)
		seen["with ships"] += 1 if h % 2 == 0 else 0
		var extra: Array = []
		if h % 4 == 0:
			extra.append(world.spawn_minion(0, "fighter", "mid", _empty + _polar(rng.randf() * wide, rng.randf() * TAU)))
		world.registry.rebuild_hashes()
		# Freed after the filing: it still stands in the hash.
		for x: Minion in extra:
			world.units.erase(x)
			world.minions.erase(x)
			world.by_uid.erase(x.uid)
			x.free()
			seen["freed"] += 1
		# Some die after the filing.
		for i in n:
			if rng.randf() < 0.1:
				(pool[i] as Minion).alive = false
				seen["dead"] += 1
		var before: Array = world.minions.map(func(m: Minion) -> Vector2: return m.global_position)
		_old_minion_shove([])
		var want: Array = world.minions.map(func(m: Minion) -> Vector2: return m.global_position)
		for i in world.minions.size():
			world.minions[i].global_position = before[i]
		world.separation.minion_t = 0.0
		world.separation.separate(DT)
		var got: Array = world.minions.map(func(m: Minion) -> Vector2: return m.global_position)
		seen["heaps"] += 1
		for i in want.size():
			if want[i] != before[i]:
				seen["moved"] += 1
				if (want[i] as Vector2).distance_to(before[i]) > 8.0:
					seen["twice pushed"] += 1
		if var_to_bytes(got) != var_to_bytes(want):
			for i in want.size():
				if var_to_bytes(got[i]) != var_to_bytes(want[i]):
					return "heap %d of %d, minion %d: new %s, old %s" % [h, n, i, str(got[i]), str(want[i])]
	for m: Minion in pool:
		m.alive = false
	for s: Ship in ships:
		_park(s)
	print("speed4_check: INFO l2 %s" % str(seen))
	if not seen.values().all(func(v: int) -> bool: return v >= 10):
		return "the heaps did not reach every arm: %s" % str(seen)
	return OK_END

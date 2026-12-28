extends Node
## WHAT THIS IS: the check that the simulation, made cheaper (item costfix1), still answers as before. Each part keeps a PLAIN
## COPY of the old lines and compares the new form with it on the same state. A change of these RULES (not of their speed) has
## to change the copy here too.
##
## THE PARTS: C1 = PilotSystems' energy and shield requests (the search for a threat only when it counts), and the look for a hunting
## turret in PilotAI and SquadronBrain (the cheap questions first).
## C2 = the ship's sums of gear and parts and the Boost Cell in one walk, and the two waits of a button press.
## G = a quiet ship's work: the shield's tick (its timers and its gaps asked first), a gun's aim point with nothing to aim at,
## and "carries escort drones" worked out with the ship's numbers. (tests/costfix_trace.gd plays it in a match.)
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --test=costfix_check
##
## HOW TO READ THE OUTPUT: a "costfix_check: FAIL <what>" line for each failed check, lines of what the run covered, then
## "costfix_check: N checks, K failures" (and, only when K is 0, "costfix_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=costfix_check.

## Ticks of play before the World stands still.
const WARM_TICKS := 900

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


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_rng.seed = 1222
	Game.tunables["respawn_base"] = 0.0
	Game.tunables["respawn_per_minute"] = 0.0
	_run.call_deferred()


## Play on until the field is crowded, stand the World still, run the comparisons, print the verdict and quit.
func _run() -> void:
	await _play(WARM_TICKS)
	world.set_physics_process(false)
	_check_systems()
	_check_turrets()
	_check_numbers()
	_check_shields()
	_check_aim()
	print("costfix_check: %d checks, %d failures" % [_checks, _failures])
	if _failures == 0:
		print("costfix_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("costfix_check: FAIL %s" % what)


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


# ---------------------------------------------------------------------- C1

## The old PilotSystems.set_energy_and_shields(), word for word (the brain passed in; `seen` counts what was covered).
func _plain_systems(brain: PilotAI, ship: Ship, seen: Dictionary) -> void:
	var c := ship.controls
	var rules := PilotEnergyRules.row(brain.profile)
	var low_hull := float(rules["low_hull"])
	var far_goal := float(rules["far_goal"])
	var threat_range := float(rules["threat_range"])
	var hit_recently := world.time - ship.last_damage_time < 1.5
	var fighting := brain.target != null and is_instance_valid(brain.target)
	if fighting:
		fighting = brain.state != "home" and not brain.combat.target_far(ship)
	var want_energy := Rules.ENERGY_BALANCED
	if brain.state == "retreat" or ship.hull_frac() < low_hull:
		want_energy = Rules.ENERGY_SHIELDS if hit_recently else Rules.ENERGY_THRUSTERS
	elif fighting:
		want_energy = Rules.ENERGY_WEAPONS
	elif ship.global_position.distance_to(brain.goal) > far_goal:
		want_energy = Rules.ENERGY_THRUSTERS
	if brain.skill > float(rules["energy_skill"]):
		c.energy_request = want_energy
	var want_focus := Rules.FOCUS_BALANCED
	var threat := world.nearest_enemy(ship.global_position, threat_range, ship.team, func(u: Unit) -> bool: return (hit_recently or u.visible_to(ship.team)) and (u.kind == Unit.K_SHIP or u.kind == Unit.K_TURRET or u.kind == Unit.K_MINION))
	if threat == null and brain.target != null and is_instance_valid(brain.target) and brain.target.team == Rules.NEUTRAL and brain.target.global_position.distance_to(ship.global_position) < threat_range:
		threat = brain.target
		if hit_recently or ship.size_class >= Rules.SIZE_LARGE:
			seen["neutral used"] += 1
	if threat != null and (hit_recently or ship.size_class >= Rules.SIZE_LARGE):
		var local := ArmourSections.from_spine((threat.global_position - ship.global_position).rotated(-ship.rotation), ship.spine_len, ship.spine_off)
		var zone := ShieldZones.zone_for_local(local)
		want_focus = [Rules.FOCUS_FRONT, Rules.FOCUS_REAR, Rules.FOCUS_LEFT, Rules.FOCUS_RIGHT][zone]
	if brain.skill > float(rules["focus_skill"]) and want_focus != ship.shields.focus:
		c.focus_request = want_focus
		seen["focus asked"] += 1
		if ship.size_class < Rules.SIZE_LARGE and not hit_recently and want_focus == Rules.FOCUS_BALANCED:
			seen["small back to balanced"] += 1
		if ship.size_class >= Rules.SIZE_LARGE:
			seen["large"] += 1
	if threat == null and not hit_recently:
		seen["nothing seen, no hit"] += 1
	if brain.skill <= float(rules["focus_skill"]):
		seen["low skill"] += 1


## Every ship flown by a computer brain, `trials` states each: old and new ask for the same energy and shields.
func _check_systems() -> void:
	var neutrals: Array = world.units.filter(func(u: Unit) -> bool: return u.alive and u.team == Rules.NEUTRAL)
	var units := world.units.duplicate()
	var masks: Array = units.map(func(u: Unit) -> int: return u.visible_mask)
	var seen := {"neutral used": 0, "focus asked": 0, "small back to balanced": 0, "large": 0, "nothing seen, no hit": 0, "low skill": 0}
	var done := 0
	var bad := 0
	var first := ""
	for block in 40:
		var mask := 0 if block % 2 == 1 else 0xFF
		for i in units.size():
			units[i].visible_mask = mask if block > 1 else masks[i]
		for s: Ship in world.ships:
			if not s.alive or not (s.controller is PilotAI):
				continue
			var brain: PilotAI = s.controller
			var keep := [s.last_damage_time, s.shields.focus, s.hull, brain.skill, brain.state, brain.target, brain.goal, s.controls.energy_request, s.controls.focus_request]
			s.last_damage_time = world.time - [0.0, 1.499, 1.5, 1.501, 30.0][_rng.randi() % 5]
			s.shields.focus = _rng.randi() % 5
			s.hull = s.hull_max * [1.0, 0.39, 0.41][_rng.randi() % 3]
			brain.skill = [-1.0, 0.0, 0.01, 0.5, 1.0][_rng.randi() % 5]
			brain.state = ["lane", "retreat", "home", "jungle"][_rng.randi() % 4]
			brain.goal = s.global_position + Vector2(_rng.randf_range(0.0, 6000.0), 0.0)
			var moved: Unit = null
			var moved_from := Vector2.ZERO
			var pick := _rng.randi() % 3
			brain.target = null
			if pick == 1:
				var near := world.nearest_enemy(s.global_position, 3000.0, s.team)
				brain.target = near
			elif pick == 2 and not neutrals.is_empty():
				moved = neutrals[_rng.randi() % neutrals.size()]
				moved_from = moved.global_position
				moved.global_position = s.global_position + Vector2.from_angle(_rng.randf_range(-PI, PI)) * _rng.randf_range(20.0, 1500.0)
				brain.target = moved
			# A request that stood before the think.
			var stood_e := _rng.randi_range(-1, 2)
			var stood_f := _rng.randi_range(-1, 3)
			s.controls.energy_request = stood_e
			s.controls.focus_request = stood_f
			_plain_systems(brain, s, seen)
			var old := [s.controls.energy_request, s.controls.focus_request]
			s.controls.energy_request = stood_e
			s.controls.focus_request = stood_f
			brain.systems.set_energy_and_shields(s)
			var now := [s.controls.energy_request, s.controls.focus_request]
			done += 1
			if old != now:
				bad += 1
				if first == "":
					first = "%s skill %f hit %f old %s new %s" % [s.profile.callsign, brain.skill, world.time - s.last_damage_time, str(old), str(now)]
			if moved != null:
				moved.global_position = moved_from
			s.last_damage_time = keep[0]
			s.shields.focus = keep[1]
			s.hull = keep[2]
			brain.skill = keep[3]
			brain.state = keep[4]
			brain.target = keep[5] if is_instance_valid(keep[5]) else null
			brain.goal = keep[6]
			s.controls.energy_request = keep[7]
			s.controls.focus_request = keep[8]
	for i in units.size():
		units[i].visible_mask = masks[i]
	print("costfix_check: C1 %d thinks, covered %s" % [done, str(seen)])
	_expect(bad == 0, "C1 %d of %d energy and shield thinks differ; first: %s" % [bad, done, first])
	for what: String in seen:
		_expect(int(seen[what]) > 0, "C1 nothing covered '%s'" % what)


## The step away from a hunting turret, on every computer brain: it happens exactly when the old expression said so.
func _check_turrets() -> void:
	var seen := {"evaded": 0, "large hunted": 0, "home hunted": 0, "stands firm (squad)": 0, "stands firm (stand-in)": 0, "running evasion kept": 0, "squadron brain": 0, "pilot brain": 0}
	var bad := 0
	var first := ""
	var done := 0
	var turrets: Array = world.turrets.duplicate()
	var targets: Array = turrets.map(func(t: Turret) -> Variant: return t.target)
	for t: Turret in turrets:
		t.target = null
	for round_no in 12:
		for s: Ship in world.ships.duplicate():
			if not s.alive or not (s.controller is PilotAI):
				continue
			var brain: PilotAI = s.controller
			var squadron := brain is SquadronBrain
			if not squadron and brain.get_script() != PilotAI:
				continue
			if squadron and (brain as SquadronBrain).sq == null:
				(brain as SquadronBrain).sq = world.squads.get(brain.profile.squad_id) as Squad
				if (brain as SquadronBrain).sq == null:
					continue
			var hunter: Turret = null
			for t: Turret in turrets:
				if t.alive and t.team != s.team:
					hunter = t
					break
			if hunter == null:
				continue
			var hunted := _rng.randf() < 0.85
			hunter.target = s if hunted else null
			# (A pilot brain's ship is made a bought crew of a squadron for some thinks: the stand-in's way of standing firm.)
			var crew_was := [brain.profile.is_crew, brain.profile.squad_id]
			if not squadron and not world.squads.is_empty() and _rng.randf() < 0.6:
				brain.profile.is_crew = true
				brain.profile.squad_id = world.squads.keys()[_rng.randi() % world.squads.size()]
			var squad: Squad = world.squads.get(brain.profile.squad_id) as Squad if brain.profile.is_crew else null
			var squad_was: Array = []
			if squad != null:
				squad_was = [squad.brain, squad.order]
				if not squadron:
					squad.brain = SquadronRules.BRAIN_SQUAD if _rng.randf() < 0.5 else ""
				squad.order = squad.order.duplicate()
				# (An Attack order only for a squadron's own brain: the stand-in's think needs a real target with it.)
				squad.order["kind"] = [OrderKinds.MOVE, OrderKinds.HOLD, OrderKinds.STOP, "", OrderKinds.ATTACK][_rng.randi() % (5 if squadron else 4)]
			brain.state = ["lane", "home", "jungle"][_rng.randi() % 3]
			var running := _rng.randf() < 0.5
			brain.evade_t = 0.7 if running else 0.0
			brain.evade_from = Vector2(1.0, 2.0)
			if squadron:
				(brain as SquadronBrain).evade_until = world.tick_count + 40 if running else -1
			var holds := SquadronBrain.holds_position(world, brain.profile)
			var large := s.size_class >= Rules.SIZE_LARGE
			var was_state := brain.state
			if squadron:
				(brain as SquadronBrain)._think_ship(s)
			else:
				brain._think(s)
			# (A pilot brain's think may leave "home" before or after the step that is looked at here: not judged.)
			if not squadron and was_state == "home" and brain.state != "home":
				hunter.target = null
				if squad != null:
					squad.brain = squad_was[0]
					squad.order = squad_was[1]
				brain.profile.is_crew = crew_was[0]
				brain.profile.squad_id = crew_was[1]
				continue
			var want := hunted and not large and not holds and (squadron or brain.state != "home")
			var got := brain.evade_from == hunter.global_position
			done += 1
			if want != got or (want and brain.evade_t != 2.5) or (squadron and want != ((brain as SquadronBrain).evade_until == world.tick_count + 150)):
				bad += 1
				if first == "":
					first = "%s squadron %s hunted %s large %s holds %s state %s>%s evade_t %f" % [brain.profile.callsign, squadron, hunted, large, holds, was_state, brain.state, brain.evade_t]
			seen["squadron brain" if squadron else "pilot brain"] += 1
			if got:
				seen["evaded"] += 1
			if hunted and large:
				seen["large hunted"] += 1
			if hunted and not squadron and brain.state == "home":
				seen["home hunted"] += 1
			if hunted and holds and squad != null:
				seen["stands firm (squad)" if squad.brain == SquadronRules.BRAIN_SQUAD else "stands firm (stand-in)"] += 1
			if hunted and not want and running:
				seen["running evasion kept"] += 1
			hunter.target = null
			if squad != null:
				squad.brain = squad_was[0]
				squad.order = squad_was[1]
			brain.profile.is_crew = crew_was[0]
			brain.profile.squad_id = crew_was[1]
	for i in turrets.size():
		turrets[i].target = targets[i] if is_instance_valid(targets[i]) else null
	print("costfix_check: C1 %d turret thinks, covered %s" % [done, str(seen)])
	_expect(bad == 0, "C1 %d of %d turret thinks differ; first: %s" % [bad, done, first])
	for what: String in seen:
		_expect(int(seen[what]) > 0, "C1 nothing covered '%s'" % what)


# ---------------------------------------------------------------------- C2

## The ship's numbers: the sums of gear and parts and the Boost Cell, against the old two walks, on dealt module lists and
## gear; then the two waits a button press starts.
func _check_numbers() -> void:
	var fixed: Array = [[], ["shield_booster", "bulwark_shield"], ["boost_cell"], ["plating", "boost_cell", "engines"], ["shield_booster", "bulwark_shield", "boost_cell", "pd_module", "sensor_suite", "capacitor", "weapons"], ["no_such_part"], ["repair_drone_bay", "boost_cell"]]
	var ids: Array = Parts.ROWS.keys()
	var gear: Array = Items.ITEMS.keys()
	var seen := {"no modules": 0, "cell": 0, "cell in the middle": 0, "gear and parts": 0, "unplaced": 0, "emp": 0, "focus wait": 0, "energy wait": 0, "gear share not 1": 0, "escort drones": 0}
	var bad := 0
	var first := ""
	var done := 0
	var at := 0
	for s: Ship in world.ships.duplicate():
		if not s.alive or s.profile == null:
			continue
		var keep_mods := s.modules.duplicate()
		var keep_inv := s.profile.inventory.duplicate(true)
		var keep_emp := s.emp_t
		for trial in 8:
			var mods: Array = []
			if trial < 2:
				mods = fixed[at % fixed.size()]
				at += 1
			else:
				for n in _rng.randi_range(0, 6):
					mods.append(ids[_rng.randi() % ids.size()])
			s.modules.assign(mods)
			var with_gear := trial % 2 == 1
			for i in s.profile.inventory.size():
				s.profile.inventory[i] = {}
			if with_gear and s.profile.inventory.size() > 1:
				s.profile.inventory[0] = {"id": "cockpit_shield"}
				var other: String = gear[_rng.randi() % gear.size()]
				s.profile.inventory[1] = {"id": other}
			s.profile.set("_gear_dirty", true)
			s.emp_t = 1.0 if _rng.randf() < 0.1 else 0.0
			# The old lines.
			var sb := StatBlock.new()
			sb.add_dict(s.profile.gear_stats().v)
			var build := s.fit_build()
			for pid: String in Fit.parts_in_order(build):
				sb.add_dict(Parts.ROWS[pid]["stats"])
			var cell := Fit.grants_boost(build)
			var can := (bool(Handling.row(s.hull_id)["has_boost"]) or cell) and s.emp_t <= 0.0
			# (Engine pods and the slipstream may take the boost away afterwards: both are set aside, the sums are asked.)
			var parts_was: Variant = s.parts
			var slip_was := s.slip
			s.parts = null
			s.slip = false
			s.recompute_stats()
			s.parts = parts_was
			s.slip = slip_was
			done += 1
			if s.stats.v != sb.v or s.can_boost != can:
				bad += 1
				if first == "":
					first = "%s mods %s gear %s: stats %s wanted %s, boost %s wanted %s" % [s.hull_id, str(mods), with_gear, str(s.stats.v), str(sb.v), s.can_boost, can]
			if s.has_escorts != (s.def.has("repair_drones") or s.stats.g("repair_drones") > 0.0):
				bad += 1
			if s.has_escorts:
				seen["escort drones"] += 1
			if mods.is_empty():
				seen["no modules"] += 1
			if cell:
				seen["cell"] += 1
			if mods.size() > 2 and mods.find("boost_cell") > 0 and mods.find("boost_cell") < mods.size() - 1:
				seen["cell in the middle"] += 1
			if with_gear and not mods.is_empty():
				seen["gear and parts"] += 1
			if not (build["unplaced"] as Array).is_empty():
				seen["unplaced"] += 1
			if s.emp_t > 0.0:
				seen["emp"] += 1
			# The two waits.
			var c := s.controls
			c.vent = false
			c.fire = false
			c.special = false
			c.use_kit = false
			c.dock = false
			var cd_mul := maxf(0.2, s.stats.mul("redirect_cd_pct"))
			c.focus_request = (s.shields.focus + 1) % 5
			c.energy_request = (s.energy.mode + 1) % 3
			s.focus_cd = 0.0
			s.energy_cd = 0.0
			s._requests()
			if s.focus_cd != float(Rules.FOCUS_COOLDOWN[s.size_class]) * cd_mul or s.energy_cd != float(Rules.ENERGY_COOLDOWN[s.size_class]) * cd_mul:
				bad += 1
				if first == "":
					first = "%s waits %f %f, share %f" % [s.hull_id, s.focus_cd, s.energy_cd, cd_mul]
			seen["focus wait"] += 1
			seen["energy wait"] += 1
			if cd_mul != 1.0:
				seen["gear share not 1"] += 1
		s.modules.assign(keep_mods)
		s.profile.inventory.assign(keep_inv)
		s.profile.set("_gear_dirty", true)
		s.emp_t = keep_emp
		s.recompute_stats()
	print("costfix_check: C2 %d ships' numbers, covered %s" % [done, str(seen)])
	_expect(bad == 0, "C2 %d of %d differ; first: %s" % [bad, done, first])
	for what: String in seen:
		_expect(int(seen[what]) > 0, "C2 nothing covered '%s'" % what)


# ---------------------------------------------------------------------- G

## A shield that ticks as it did before (the old ShieldZones.tick(), word for word).
class PlainShield:
	extends ShieldZones

	## The old tick, without the two short cuts.
	func tick(dt: float, mult: float, delay_bonus: float = 0.0) -> void:
		since_hit += dt
		if single:
			if since_hit >= maxf(0.5, delay + delay_bonus) and values[0] < max_total and regen > 0.0:
				values[0] = minf(max_total, values[0] + regen * mult * dt)
			return
		for z in 4:
			if flash[z] > 0.0:
				flash[z] = maxf(0.0, flash[z] - dt)
			if gate_left[z] > 0.0:
				gate_left[z] = maxf(0.0, gate_left[z] - dt)
		if swing_left > 0.0:
			var step := minf(1.0, dt / swing_left)
			swing_left = maxf(0.0, swing_left - dt)
			caps_stamp += 1
			_flow(step)
			_reshare()
		_ready_if_full()
		if since_hit < maxf(0.5, delay + delay_bonus) or regen <= 0.0:
			return
		var amount := regen * mult * dt
		var missing := 0.0
		for z in 4:
			missing += maxf(0.0, cap(z) - values[z])
		if missing <= 0.0:
			return
		var k := minf(1.0, amount / missing)
		var before := 0.0 if gate_ready else total()
		for z in 4:
			values[z] += maxf(0.0, cap(z) - values[z]) * k
		if not gate_ready:
			gate_refilled += total() - before
			if gate_refilled >= max_total * GATE_REARM * GATE_SLACK:
				gate_ready = true
		_ready_if_full()


## Old and new shield, side by side: the same hits, focus changes, new sizes and hand writes for 1,900 ticks each, on the
## shields of every hull on the field and on a few odd sizes. Every zone, flash and gate equal at every tick.
func _check_shields() -> void:
	var makes: Array = []
	var hulls := {}
	for s: Ship in world.ships:
		if s.alive and not hulls.has(s.hull_id):
			hulls[s.hull_id] = true
			var sh := s.shields
			makes.append([s.hull_id, sh.max_total, sh.regen, sh.delay, sh.table, sh.swing_s])
	for odd: float in [120.0, 137.3, 333.33, 999.9]:
		makes.append(["odd %s" % odd, odd, odd * 0.08, 3.0, Rules.FOCUS_WEIGHTS, 0.0])
	var seen := {"ticks": 0, "passed over": 0, "passed over with a gap": 0, "gate": 0, "swing": 0, "hit": 0, "new size": 0, "hand write": 0, "new focus": 0}
	var bad := 0
	var first := ""
	var dt := 1.0 / 60.0
	for make: Array in makes:
		var pair: Array = [ShieldZones.new(), PlainShield.new()]
		for sh: ShieldZones in pair:
			sh.setup(make[1], make[2], make[3])
			if make[5] > 0.0 or make[4] != Rules.FOCUS_WEIGHTS:
				sh.use_table(make[4], make[5])
		var new_one: ShieldZones = pair[0]
		var old_one: ShieldZones = pair[1]
		for tick in 1900:
			var fight := (tick / 250) % 2 == 1
			var roll := _rng.randf()
			var z := _rng.randi() % 4
			var share := _rng.randf()
			var f := _rng.randi() % 5
			if fight and roll < 0.05:
				for sh: ShieldZones in pair:
					sh.absorb(z, share * float(make[1]) * 0.6)
				seen["hit"] += 1
			elif roll > 0.996:
				for sh: ShieldZones in pair:
					sh.set_focus(f)
				seen["new focus"] += 1
			elif roll > 0.994:
				for sh: ShieldZones in pair:
					sh.set_max(float(make[1]) * (0.7 + 0.6 * share))
				seen["new size"] += 1
			elif roll > 0.991:
				for sh: ShieldZones in pair:
					sh.values[z] = sh.cap(z) * share
				seen["hand write"] += 1
			elif roll > 0.990:
				for sh: ShieldZones in pair:
					sh.flash[z] = share
					sh.gate_left[(z + 1) % 4] = share * 0.5
			var mult: float = [1.0, 1.0, 0.5, 1.5, 0.0][(tick / 400) % 5]
			var held := new_one.gate_ready and new_one.caps_stamp == new_one._full_stamp and new_one.max_total == new_one._full_max and new_one.focus == new_one._full_focus and new_one.values == new_one._full_values
			new_one.tick(dt, mult, 0.0)
			old_one.tick(dt, mult, 0.0)
			seen["ticks"] += 1
			if held:
				seen["passed over"] += 1
				if new_one.total() < new_one.cap(0) + new_one.cap(1) + new_one.cap(2) + new_one.cap(3):
					seen["passed over with a gap"] += 1
			if new_one.gate_left != ShieldZones._no_timers:
				seen["gate"] += 1
			if new_one.swing_left > 0.0:
				seen["swing"] += 1
			if new_one.values != old_one.values or new_one.flash != old_one.flash or new_one.gate_left != old_one.gate_left or new_one.gate_ready != old_one.gate_ready or new_one.gate_refilled != old_one.gate_refilled or new_one.since_hit != old_one.since_hit or new_one.swing_left != old_one.swing_left:
				bad += 1
				if first == "":
					first = "%s tick %d old %s new %s" % [make[0], tick, str(old_one.values), str(new_one.values)]
	print("costfix_check: G %d shields, covered %s" % [makes.size(), str(seen)])
	_expect(bad == 0, "G %d shield ticks differ; first: %s" % [bad, first])
	for what: String in seen:
		_expect(int(seen[what]) > 0, "G nothing covered '%s'" % what)


## The old WeaponMountTargeting.target_point(), word for word.
func _plain_target_point(m: WeaponMount) -> Vector2:
	var w := m.owner.world
	var mp := m.world_pos()
	var speed: float = float(m.def.get("speed", 1000.0))
	if m.target_torp >= 0:
		if not w.projectiles.is_live_torp(m.target_torp, m.owner.team):
			m.target_torp = -1
			return Vector2(INF, INF)
		var tp: Vector2 = w.projectiles.pos[m.target_torp]
		var tv: Vector2 = w.projectiles.vel[m.target_torp]
		if m.is_beam:
			return tp
		return Util.lead_point(mp, m.owner.velocity * 0.35, tp, tv, speed)
	if m.target == null or not is_instance_valid(m.target) or not m.target.alive:
		m.target = null
		return Vector2(INF, INF)
	var reach_now := maxf(m.reach, m.range_now) * 1.1
	if mp.distance_to(m.target.global_position) > reach_now + m.target.hit_radius():
		m.target = null
		return Vector2(INF, INF)
	if m.is_beam:
		return m.target.global_position
	return Util.lead_point(mp, m.owner.velocity * 0.35, m.target.global_position, m.target.velocity, speed)


## Old and new aim of every gun on the field, with a target dealt to it: none, a dead one, a near one, a far one, a
## torpedo mark.
func _check_aim() -> void:
	var seen := {"none": 0, "dead": 0, "aimed": 0, "too far": 0, "torpedo mark": 0}
	var bad := 0
	var first := ""
	var done := 0
	var units: Array = world.units.filter(func(u: Unit) -> bool: return u.alive)
	for s: Ship in world.ships:
		if not s.alive:
			continue
		for m: WeaponMount in s.mounts:
			var keep_target: Variant = m.target
			var keep_torp := m.target_torp
			for pick in 5:
				var u: Unit = units[_rng.randi() % units.size()]
				var at := u.global_position
				var torp := -1
				var aim: Unit = null
				if pick == 1 or pick == 2 or pick == 3:
					aim = u
					u.global_position = m.world_pos() + Vector2.from_angle(_rng.randf_range(-PI, PI)) * (_rng.randf_range(10.0, 200.0) if pick != 3 else 20000.0)
					u.alive = pick != 1
				if pick == 4:
					torp = _rng.randi_range(0, 5)
					aim = u if _rng.randf() < 0.5 else null
				m.target = aim
				m.target_torp = torp
				var old := _plain_target_point(m)
				var old_after := [m.target, m.target_torp]
				m.target = aim
				m.target_torp = torp
				var now := WeaponMountTargeting.target_point(m)
				done += 1
				if old != now or old_after != [m.target, m.target_torp]:
					bad += 1
					if first == "":
						first = "%s pick %d old %s new %s" % [s.hull_id, pick, str(old), str(now)]
				seen[["none", "dead", "aimed", "too far", "torpedo mark"][pick]] += 1
				u.global_position = at
				u.alive = true
			m.target = keep_target if is_instance_valid(keep_target) else null
			m.target_torp = keep_torp
	print("costfix_check: G %d gun aims, covered %s" % [done, str(seen)])
	_expect(bad == 0, "G %d of %d gun aims differ; first: %s" % [bad, done, first])

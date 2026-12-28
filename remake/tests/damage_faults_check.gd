extends Node
## WHAT THIS IS: the check of the broken-gun rules of the damage model: a gun that is knocked out does nothing and shows nothing
## as ready, its clocks that only run down go on, after its repair a shot or a torpedo run needs a new press. It also checks the
## cockpit (no refresh of the ship's numbers), the place of a gun part in the fitted ship, the ship meter (crew share, job table,
## part lists and bounds) and the test match's damage report.
##
## HOW IT WORKS: setup() freezes the match, then forty-three cases each launch their own ships, drive them by hand or by their own
## ticks, and count one PASS or FAIL line. Every wait is counted in ticks. Run it with:
##   godot --headless --path . --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=damage_faults_check
## It prints "damage_faults_check: <n> checks, <k> failures" and, only with no failure, "damage_faults_check: 0 failures".
##
## WHO USES IT: the list of checks (the row damage_faults).

## One tick in seconds.
const DT := 1.0 / 60.0
## Each pilot hull's parts, typed by hand (never made by ShipParts): the ids in row order, their classes (0 light gun, 1 main gun,
## 2 pod or engine, 3 sensor, 4 booster, 5 cockpit), and the least and the most one part alone may take off the meter's "function".
const PARTS := {
	"scout": [["m0", "engine", "booster", "cockpit"], [1, 2, 4, 5], 0.11, 0.44],
	"fighter": [["m0", "engine", "booster", "cockpit"], [1, 2, 4, 5], 0.08, 0.35],
	"lance": [["m0", "engine", "booster", "cockpit"], [1, 2, 4, 5], 0.06, 0.45],
	"bomber_light": [["m0", "engine", "booster", "cockpit"], [1, 2, 4, 5], 0.08, 0.40],
	"bomber": [["m0", "m1", "engine", "cockpit"], [1, 1, 2, 5], 0.10, 0.40],
	"bomber_heavy": [["m0", "m1", "m2", "engine", "cockpit"], [1, 1, 1, 2, 5], 0.0833, 0.3333],
	"logistics": [["m0", "pod_l", "pod_r", "sensor"], [1, 2, 2, 3], 0.03, 0.15],
	"support": [["m0", "pod_l", "pod_r", "sensor"], [1, 2, 2, 3], 0.03, 0.20],
	"flak": [["m0", "m1", "m2", "pod_l", "pod_r", "sensor"], [0, 0, 0, 2, 2, 3], 0.0714, 0.1429],
	"ion": [["m0", "m1", "pod_l", "pod_r", "sensor"], [1, 0, 2, 2, 3], 0.0786, 0.3143],
	"destroyer": [["m0", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9", "m10", "pod_l", "pod_r", "sensor"], [1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 2, 2, 3], 0.0129, 0.10],
	"battlecruiser": [["m0", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9", "m10", "m11", "m12", "m13", "pod_l", "pod_r", "sensor"], [1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 2, 2, 3], 0.01, 0.075],
}

## The running match (set by setup()).
var world: World
## How many cases were run.
var checks := 0
## How many went wrong.
var failures := 0
## The ships' home spot (set by setup()).
var _home := Vector2.ZERO
## The way the ships face and the enemies stand from home: the first of eight directions with no rock on its first 1,000 units
## (set by _pick_direction()), as a direction.
var _dir := Vector2.RIGHT
## The angle of _dir.
var _rot := 0.0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Count one case: print "PASS name" for a good one and "FAIL name: what" for a bad one.
func _case(ok: bool, case_name: String, what: String) -> void:
	checks += 1
	if ok:
		print("damage_faults_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage_faults_check: FAIL %s: %s" % [case_name, what])


## Run the forty-three cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was = Game.variants.get("damage_model", null)
	_pick_direction()
	_case_cockpit_out()
	_case_cockpit_back()
	_case_engine_refreshes()
	_case_latch_vent()
	_case_latch_release()
	_case_bot_whole_commits()
	_case_bot_dead_gun()
	_case_bot_gun_lost()
	_case_lance_held_no_press()
	_case_lance_release_fires()
	_case_lance_held_through_vent()
	_case_spread_settles()
	_case_cooldown_runs()
	_case_recharge_runs()
	_case_burst_rest_runs()
	_case_off_clocks_frozen()
	_case_ready_beep()
	_case_aim_line()
	_case_recharge_bar()
	_case_torpedo_sight()
	_case_bot_lance_holds()
	_case_skipped_gun()
	_case_every_hull_job()
	_case_crew_clamped()
	_case_parts_by_hand()
	_case_meter_bounds()
	_case_meter_reads_only()
	_case_timed_run()
	_case_report_unmetered()
	_case_report_samples()
	_case_rack_warnings()
	_case_pd_forgets()
	_case_off_bolt()
	_case_bot_lost_hidden()
	_case_bot_vent()
	_case_bot_overload()
	_case_bot_dropped_count()
	_case_dock_latch()
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	print("damage_faults_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage_faults_check: 0 failures")
	get_tree().quit()


## Choose the way the cases face: the first of eight directions from home with no rock on the first 1,000 units, so that nothing
## stands on the line.
func _pick_direction() -> void:
	for k in 8:
		var a := float(k) * TAU / 8.0
		var d := Vector2.from_angle(a)
		if world.asteroids.segment_hit(_home, _home + d * 1000.0, 0.0).is_empty():
			_dir = d
			_rot = a
			return


## Launch a pilot ship of hull `hid` for `team` with the rule variant damage_model set to `mode` ("on" or "off") at the ship's
## making, standing at home facing _dir, with its battery full.
func _launch(hid: String, mode: String, team: int = 1) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home
	s.rotation = _rot
	s.velocity = Vector2.ZERO
	s.controls.aim_point = _home + _dir * 2000.0
	s.controls.face_point = s.controls.aim_point
	s.fill_energy()
	world.registry.rebuild_hashes()
	return s


## Put ship `s` away and make it dead so nothing looks at it again.
func _retire(s: Ship) -> void:
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false
	world.registry.rebuild_hashes()


## The full health of part `i` of the parts `p`.
func _full(p, i: int) -> int:
	return int((p.rows[i] as Dictionary)["hp_max"])


## Set part `i` of the parts `p` to state `st` (0 whole, 1 hurt, 2 out).
func _put(p, i: int, st: int) -> void:
	if st == 0:
		p.hp[i] = _full(p, i)
		p.offline[i] = 0
	elif st == 1:
		p.hp[i] = _full(p, i) / 4
		p.offline[i] = 0
	else:
		p.hp[i] = 0
		p.offline[i] = 1
		p.since[i] = int(p.tick_n)


## Set the part with id `id` of ship `s` to state `st`; false when the ship has no such part.
func _put_id(s: Ship, id: String, st: int) -> bool:
	var p = s.get("parts")
	if p == null:
		return false
	var i := int(p.index_of(id))
	if i < 0:
		return false
	_put(p, i, st)
	return true


## Set the first gun's part (m0) of ship `s` to state `st`.
func _gun(s: Ship, st: int) -> void:
	_put_id(s, "m0", st)


## One hand-driven tick of ship `s` with the trigger held or not: the buttons, then the guns.
func _tick(s: Ship, fire: bool) -> void:
	s.controls.fire = fire
	s._requests()
	s._weapons(DT)


## `n` hand-driven ticks of ship `s`. True when any tick left the first gun's beam firing (a bolt left).
func _ticks(s: Ship, fire: bool, n: int) -> bool:
	var fired := false
	for _t in n:
		_tick(s, fire)
		if s.mounts[0].beam_firing:
			fired = true
	return fired


## Press the buttons of ship `s` for `n` ticks with the trigger held or not.
func _press(s: Ship, fire: bool, n: int) -> void:
	s.controls.fire = fire
	for _t in n:
		s._requests()


## One tick of a computer-flown ship in the frozen match: the brain steers, then the ship and the rounds in flight step.
func _ai(s: Ship, brain: PilotAI) -> void:
	world.time += DT
	brain.combat.steer(s)
	s.sim_update(DT)
	world.projectiles.tick(DT)


## Let the rounds in flight run out.
func _settle() -> void:
	for _i in 200:
		world.projectiles.tick(DT)


## The number of times `key` has been counted so far in this match.
func _count(key: String) -> int:
	return int(Game.usage.get(key, 0))


## 1: a cockpit that goes out asks for no refresh of the ship's numbers.
func _case_cockpit_out() -> void:
	var s := _launch("fighter", "on")
	var p: ShipSystems = s.parts
	var i := p.index_of("cockpit")
	var what := ""
	s.stats_dirty = false
	p._wear(i, 1 << 30)
	s._timers(DT)
	if not p.is_offline(i):
		what += " the cockpit is not out;"
	if s.stats_dirty:
		what += " the numbers were asked to refresh;"
	_case(what == "", "cockpit-out-no-refresh", what)
	_retire(s)


## 2: a cockpit that comes back asks for no refresh either.
func _case_cockpit_back() -> void:
	var s := _launch("fighter", "on")
	var p: ShipSystems = s.parts
	var i := p.index_of("cockpit")
	var what := ""
	_put(p, i, 2)
	p.since[i] = p.tick_n - 1900
	s.stats_dirty = false
	s._timers(DT)
	if p.is_offline(i):
		what += " the cockpit is not back;"
	if s.stats_dirty:
		what += " the numbers were asked to refresh;"
	_case(what == "", "cockpit-back-no-refresh", what)
	_retire(s)


## 3: an engine or a booster that goes out or comes back does ask for a refresh.
func _case_engine_refreshes() -> void:
	var s := _launch("fighter", "on")
	var p: ShipSystems = s.parts
	var what := ""
	s.stats_dirty = false
	p._wear(p.index_of("engine"), 1 << 30)
	s._timers(DT)
	if not s.stats_dirty:
		what += " no refresh when the engine goes out;"
	for back: Array in [["engine", 2500], ["booster", 1900]]:
		var i := p.index_of(String(back[0]))
		_put(p, i, 2)
		p.since[i] = p.tick_n - int(back[1])
		s.stats_dirty = false
		s._timers(DT)
		if p.is_offline(i):
			what += " the %s is not back;" % back[0]
		if not s.stats_dirty:
			what += " no refresh when the %s comes back;" % back[0]
	_case(what == "", "engine-out-refreshes", what)
	_retire(s)


## 4: a torpedo gun that was out keeps its latch through a Vent, so held fire starts no run.
func _case_latch_vent() -> void:
	var s := _launch("bomber", "on")
	_gun(s, 2)
	s.fill_energy()
	_press(s, true, 3)
	_gun(s, 0)
	s.venting = true
	_press(s, true, 1)
	s.venting = false
	_press(s, true, 3)
	_case(not s.run_mount.run.on, "torpedo-latch-vent", "a run started with fire still held after the Vent")
	_retire(s)


## 5: letting go of fire clears the latch, and a new press starts a run.
func _case_latch_release() -> void:
	var s := _launch("bomber", "on")
	_gun(s, 2)
	s.fill_energy()
	_press(s, true, 3)
	_gun(s, 0)
	_press(s, false, 1)
	_press(s, true, 1)
	_case(s.run_mount.run.on, "torpedo-latch-release", "no run on a new press after the repair")
	_retire(s)


## A computer Bomber set up to run on a still enemy Destroyer 1,200 units off, standing in the launch window along _dir.
## Returns {b, target, brain}.
func _bomber_setup() -> Dictionary:
	_settle()
	var target := _launch("destroyer", "on", 1)
	target.global_position = _home + _dir * 1200.0
	var b := _launch("bomber", "on", 0)
	var brain := PilotAI.new(world, b.profile)
	brain.skill = 1.0
	brain._reset_after_launch()
	brain.target = target
	brain.run._pick_launch(target)
	var reach := b.run_mount.reach * b.range_mult
	b.global_position = target.global_position - _dir * (target.hit_radius() + reach * brain.run._launch_frac)
	b.rotation = _rot
	b.velocity = Vector2.ZERO
	b.controls.aim_point = target.global_position
	b.controls.face_point = target.global_position
	world.registry.rebuild_hashes()
	return {"b": b, "target": target, "brain": brain}


## Tick the computer Bomber up to `n` times until its commit count rises past `before`. True when it rose.
func _wait_commit(b: Ship, brain: PilotAI, before: int, n: int) -> bool:
	for _i in n:
		_ai(b, brain)
		if _count("torpedo_runs_ai_commit") > before:
			return true
	return false


## 6: a computer Bomber with a whole torpedo gun commits to a run.
func _case_bot_whole_commits() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var rose := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600)
	_case(rose, "bot-whole-commits", "no commit in 600 ticks")
	_retire(b)
	_retire(d["target"])


## 7: with its torpedo gun out a computer Bomber neither commits, nor starts, nor launches, nor spends the Focus shot; the
## repaired gun then shows that the pilot stood at the decision.
func _case_bot_dead_gun() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	_gun(b, 2)
	var commit0 := _count("torpedo_runs_ai_commit")
	var dropped0 := _count("torpedo_runs_ai_cancel_dropped")
	var started0 := _count("torpedo_runs_started")
	var launched0 := _count("torpedo_runs_launched")
	var special_ticks := 0
	for _i in 600:
		_ai(b, brain)
		if b.special_cd != 0.0:
			special_ticks += 1
	var commits := _count("torpedo_runs_ai_commit") - commit0
	var dropped := _count("torpedo_runs_ai_cancel_dropped") - dropped0
	var started := _count("torpedo_runs_started") - started0
	var launched := _count("torpedo_runs_launched") - launched0
	var what := ""
	if commits != 0 or dropped != 0 or started != 0 or launched != 0 or special_ticks != 0:
		what = "with the gun out: %d commits, %d dropped, %d started, %d launched, Focus cooldown on %d ticks" % [commits, dropped, started, launched, special_ticks]
	_gun(b, 0)
	b.fill_energy()
	if not _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600):
		what += " the pilot never committed once the gun was whole;"
	_case(what == "", "bot-dead-gun-no-commit", what)
	_retire(b)
	_retire(d["target"])


## 8: a gun knocked out in the middle of a run ends the run, and the pilot counts it as "part".
func _case_bot_gun_lost() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var what := ""
	if not _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600):
		what = "no commit in 600 ticks"
	else:
		for _i in 20:
			_ai(b, brain)
		var dropped0 := _count("torpedo_runs_ai_cancel_dropped")
		var part0 := _count("torpedo_runs_ai_cancel_part")
		var cancelled0 := _count("torpedo_runs_ai_cancelled")
		_gun(b, 2)
		for _i in 12:
			_ai(b, brain)
		var dropped := _count("torpedo_runs_ai_cancel_dropped") - dropped0
		var part := _count("torpedo_runs_ai_cancel_part") - part0
		var cancelled := _count("torpedo_runs_ai_cancelled") - cancelled0
		if b.run_mount.run.on or dropped != 0 or part != 1 or cancelled != 1:
			what = "run on %s, dropped %d, part %d, cancelled %d" % [b.run_mount.run.on, dropped, part, cancelled]
	_case(what == "", "bot-gun-lost-mid-run", what)
	_retire(b)
	_retire(d["target"])


## 9: fire held through the time the Lance's gun is out is no press after its return.
func _case_lance_held_no_press() -> void:
	var s := _launch("lance", "on")
	s.fill_energy()
	_tick(s, false)
	_gun(s, 2)
	_ticks(s, true, 3)
	_gun(s, 0)
	var fired := _ticks(s, true, 12)
	_case(not fired, "lance-held-is-no-press", "a bolt left with fire only held")
	_retire(s)


## 10: a release and a new press made while the gun is out count after its return.
func _case_lance_release_fires() -> void:
	var s := _launch("lance", "on")
	s.fill_energy()
	_tick(s, true)
	_gun(s, 2)
	_ticks(s, false, 3)
	_gun(s, 0)
	var fired := _ticks(s, true, 12)
	_case(fired, "lance-release-press-fires", "no bolt on a new press after the repair")
	_retire(s)


## 11: a Vent does not clear the latch; letting go of fire does, so a repaired gun does not stay silent for good.
func _case_lance_held_through_vent() -> void:
	var s := _launch("lance", "on")
	s.fill_energy()
	_tick(s, false)
	_gun(s, 2)
	_ticks(s, true, 3)
	s.venting = true
	_gun(s, 0)
	_ticks(s, true, 3)
	s.venting = false
	var held := _ticks(s, true, 12)
	_tick(s, false)
	s.fill_energy()
	var pressed := _ticks(s, true, 12)
	_case(not held and pressed, "lance-held-through-vent", "bolt with fire held %s, bolt on a new press %s" % [held, pressed])
	_retire(s)


## 12: the spray settles while the gun is out.
func _case_spread_settles() -> void:
	var s := _launch("fighter", "on")
	var m: WeaponMount = s.mounts[0]
	m.spray_n = 8.0
	m.spray_up = 0.0
	_gun(s, 2)
	_ticks(s, false, 120)
	_case(m.spray_n == 0.0, "spread-settles-while-out", "spray still %.2f" % m.spray_n)
	_retire(s)


## 13: the cooldown runs while the gun is out; a torpedo gun's reload runs once a tick, and no second step is taken off its
## cooldown.
func _case_cooldown_runs() -> void:
	var s := _launch("fighter", "on")
	var m: WeaponMount = s.mounts[0]
	m.cd = 0.5
	_gun(s, 2)
	_ticks(s, false, 60)
	var what := ""
	if m.cd > 0.0:
		what += " cooldown still %.3f;" % m.cd
	_retire(s)
	var b := _launch("bomber", "on")
	b.run_mount.run.reload = 120
	_gun(b, 2)
	_ticks(b, true, 10)
	if b.run_mount.run.reload != 110 or not is_equal_approx(b.run_mount.cd, 110.0 / 60.0):
		what += " torpedo reload %d, cooldown %.4f;" % [b.run_mount.run.reload, b.run_mount.cd]
	_case(what == "", "cooldown-runs-while-out", what)
	_retire(b)


## 14: the Lance's recharge runs while its gun is out.
func _case_recharge_runs() -> void:
	var s := _launch("lance", "on")
	var m: WeaponMount = s.mounts[0]
	s.fill_energy()
	_tick(s, true)
	_ticks(s, false, 8)
	var what := ""
	if m.recharge_frac() <= 0.5:
		what += " no bolt left (recharge %.2f);" % m.recharge_frac()
	_gun(s, 2)
	_ticks(s, false, 100)
	if m.recharge_frac() != 0.0:
		what += " recharge still %.3f;" % m.recharge_frac()
	_case(what == "", "recharge-runs-while-out", what)
	_retire(s)


## The rest of a burst beam (an Ion Frigate's cannon) after 300 ticks with its gun out, starting at 4 seconds, with the switch
## set to `mode`.
func _rest_after_out(mode: String) -> float:
	var s := _launch("ion", mode)
	var m: WeaponMount = s.mounts[0]
	m.beam_off = 4.0
	_gun(s, 2)
	_ticks(s, false, 300)
	var left := m.beam_off
	_retire(s)
	return left


## 15: a burst beam's rest runs while its gun is out.
func _case_burst_rest_runs() -> void:
	var left := _rest_after_out("on")
	_case(left <= 0.0, "burst-rest-runs-while-out", "rest still %.2f" % left)


## 16: with the switch off the rest stands still as before.
func _case_off_clocks_frozen() -> void:
	var left := _rest_after_out("off")
	_case(left == 4.0, "off-switch-clocks-frozen", "rest %.2f, wanted 4.00" % left)


## 17: the Lance's ready sound does not ask a gun that is out.
func _case_ready_beep() -> void:
	var s := _launch("lance", "on")
	var before := ShipRing._lance_ready_now(s)
	_gun(s, 2)
	var after := ShipRing._lance_ready_now(s)
	_case(before and not after, "ready-beep-quiet", "ready whole %s, ready out %s" % [before, after])
	_retire(s)


## 18: the Lance's aim line hides while its gun is out.
func _case_aim_line() -> void:
	var s := _launch("lance", "on", world.human_team)
	var foe := _launch("fighter", "on", Rules.CINDER if world.human_team == Rules.HALCYON else Rules.HALCYON)
	foe.global_position = _home + _dir * 400.0
	foe.visible_mask = 1 << world.human_team
	world.registry.rebuild_hashes()
	var before := ShipVisual.aim_shown(world, s, s.mounts[0], [foe])
	_gun(s, 2)
	var after := ShipVisual.aim_shown(world, s, s.mounts[0], [foe])
	_case(before and not after, "aim-line-hidden", "line whole %s, line out %s" % [before, after])
	_retire(s)
	_retire(foe)


## 19: the Lance's bar is still there but empty while its gun is out.
func _case_recharge_bar() -> void:
	var s := _launch("lance", "on")
	var whole := ShipStatus.recharge_row(s)
	_gun(s, 2)
	var out := ShipStatus.recharge_row(s)
	var ok := float(whole.get("frac", -1.0)) == 1.0 and float(out.get("frac", -1.0)) == 0.0
	_case(ok, "recharge-bar-empty", "row whole %s, row out %s" % [str(whole), str(out)])
	_retire(s)


## 20: the torpedo sight hides while the torpedo gun is out.
func _case_torpedo_sight() -> void:
	var old_fog := Game.fog_off
	Game.fog_off = true
	var b := _launch("bomber", "on", 0)
	var foe := _launch("fighter", "on", 1)
	foe.global_position = _home + _dir * 300.0
	b.fan_points = int(b.run_mount.def.get("fan_points", 360))
	world.registry.rebuild_hashes()
	var before := FanPaint.enemy_in_fan(b)
	_gun(b, 2)
	var after := FanPaint.enemy_in_fan(b)
	_case(before and not after, "torpedo-sight-hidden", "sight whole %s, sight out %s" % [before, after])
	_retire(b)
	_retire(foe)
	Game.fog_off = old_fog


## 21: a computer Lance holds its fire while its gun is out.
func _case_bot_lance_holds() -> void:
	var s := _launch("lance", "on", 1)
	var foe := _launch("fighter", "on", 0)
	foe.global_position = _home + _dir * 400.0
	world.registry.rebuild_hashes()
	var brain := PilotAI.new(world, s.profile)
	brain.skill = 1.0
	brain.target = foe
	var before := brain.combat.bolt_press_ok(s, s.mounts[0], foe, foe.global_position)
	_gun(s, 2)
	var after := brain.combat.bolt_press_ok(s, s.mounts[0], foe, foe.global_position)
	_case(before and not after, "bot-lance-holds-fire", "press whole %s, press out %s" % [before, after])
	_retire(s)
	_retire(foe)


## 22: a gun left out of a fit does not shift which part the next gun has.
func _case_skipped_gun() -> void:
	var b := _launch("bomber", "on")
	var sys := ShipSystems.make(ShipParts.build("bomber", b.armour, ShipParts.PART_R_LIGHT, true, ["torpedo"]))
	var i := sys.index_of("m1")
	_put(sys, i, 2)
	var ok := sys.mount_state(0) == ShipSystems.OFF and sys.mount_state(1) == ShipSystems.WORKING and int((sys.rows[i] as Dictionary)["mount"]) == 1
	_case(ok, "skipped-gun-right-part", "state of fitted gun 0 %d, gun 1 %d, hull place %d" % [sys.mount_state(0), sys.mount_state(1), int((sys.rows[i] as Dictionary)["mount"])])
	_retire(b)


## 23: every hull has a row of job weights that add up to 100.
func _case_every_hull_job() -> void:
	var what := ""
	for hid: String in Ships.HULLS:
		if not ShipMeter.JOB_WEIGHTS.has(hid):
			what += " %s has no job row;" % hid
			continue
		var job: Array = ShipMeter.JOB_WEIGHTS[hid]
		if job.size() != 3 or int(job[0]) + int(job[1]) + int(job[2]) != 100:
			what += " %s weights %s;" % [hid, str(job)]
	_case(what == "", "every-hull-has-job", what)


## 24: the crew share is held between 0 and 1.
func _case_crew_clamped() -> void:
	var s := _launch("fighter", "on")
	var whole := float(ShipMeter.read(s)["function"])
	var over := float(ShipMeter.read(s, 2.0)["function"])
	var under := float(ShipMeter.read(s, -1.0)["function"])
	_case(over == whole and under == 0.0, "crew-share-clamped", "share 1 %.3f, share 2 %.3f, share -1 %.3f" % [whole, over, under])
	_retire(s)


## 25: each hull has exactly the parts typed in PARTS.
func _case_parts_by_hand() -> void:
	var what := ""
	for hid: String in PARTS:
		var s := _launch(hid, "on")
		var p: ShipSystems = s.parts
		if p == null:
			what += " %s has no parts;" % hid
			_retire(s)
			continue
		var ids: Array = []
		var classes: Array = []
		for i in p.count():
			ids.append(String((p.rows[i] as Dictionary)["id"]))
			classes.append(int((p.rows[i] as Dictionary)["cls"]))
		if ids != PARTS[hid][0] or classes != PARTS[hid][1]:
			what += " %s parts %s %s;" % [hid, str(ids), str(classes)]
		_retire(s)
	_case(what == "", "parts-by-hand", what)


## 26: a whole ship reads 1, and each part alone takes between the two typed limits off the reading. (A small craft's
## cockpit out takes all of it: that ship is dead.)
func _case_meter_bounds() -> void:
	var what := ""
	for hid: String in PARTS:
		var s := _launch(hid, "on")
		var p: ShipSystems = s.parts
		var lo := float(PARTS[hid][2])
		var hi := float(PARTS[hid][3])
		var whole := float(ShipMeter.read(s).get("function", -1.0))
		if absf(whole - 1.0) > 0.001:
			what += " %s whole reads %.4f;" % [hid, whole]
		for i in p.count():
			_put(p, i, 2)
			var r := ShipMeter.read(s)
			_put(p, i, 0)
			if r.is_empty():
				what += " %s reads nothing;" % hid
				continue
			var drop := 1.0 - float(r["function"])
			var all := s.by_function and String((p.rows[i] as Dictionary)["id"]) == "cockpit"
			if drop < (1.0 if all else lo) - 0.001 or drop > (1.0 if all else hi) + 0.001:
				what += " %s %s drops %.4f;" % [hid, (p.rows[i] as Dictionary)["id"], drop]
		_retire(s)
	_case(what == "", "meter-bounds", what)


## Everything the meter must leave alone on ship `s`, as one list of copies.
func _state_of(s: Ship) -> Array:
	var p: ShipSystems = s.parts
	return [p.hp.duplicate(), p.offline.duplicate(), p.since.duplicate(), p.dirty, p.tick_n, s.stats_dirty, s.stats_t, s.hull, s.alive,
		s.armour.a_hp.duplicate(), s.shields.values.duplicate(), s.energy.value]


## 27: reading the meter changes nothing.
func _case_meter_reads_only() -> void:
	var s := _launch("fighter", "on")
	_put_id(s, "engine", 1)
	_put_id(s, "cockpit", 2)
	var before := _state_of(s)
	for _i in 3:
		ShipMeter.read(s)
	_case(before == _state_of(s), "meter-reads-only", "a read changed the ship")
	_retire(s)


## One tick of case 28's computer Lance: it fights `foe` and is then put back at home with a full battery.
func _lance_home_tick(s: Ship, brain: PilotAI, foe: Ship) -> void:
	brain.target = foe
	brain.flight.hidden_t = 0.0
	brain.flight._pin_t = 0.0
	_ai(s, brain)
	s.global_position = _home
	s.velocity = Vector2.ZERO
	s.rotation = _rot
	s.fill_energy()
	foe.hull = foe.hull_max


## 28: the gun, the engine and the booster of a computer Lance go out and come back by themselves on their own ticks.
func _case_timed_run() -> void:
	_settle()
	var s := _launch("lance", "on", 1)
	var foe := _launch("battlecruiser", "on", 0)
	foe.global_position = _home + _dir * 500.0
	foe.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	var brain := PilotAI.new(world, s.profile)
	brain.skill = 1.0
	brain._reset_after_launch()
	brain.target = foe
	for _i in 5:
		_lance_home_tick(s, brain, foe)
	var p: ShipSystems = s.parts
	var gun := p.index_of("m0")
	var engine := p.index_of("engine")
	var booster := p.index_of("booster")
	var whole_f := s.f_max
	p._wear(gun, 1 << 30)
	p._wear(engine, 1 << 30)
	p._wear(booster, 1 << 30)
	var out_f := 0.0
	var fired_out := false
	var fired_back := false
	var what := ""
	for n in range(1, 2431):
		_lance_home_tick(s, brain, foe)
		var firing: bool = s.mounts[0].beam_firing
		if n == 30:
			out_f = s.f_max
			if not out_f < whole_f or s.can_boost:
				what += " after 30 ticks f_max %.1f (whole %.1f), boost %s;" % [out_f, whole_f, s.can_boost]
		if n < 1800 and firing:
			fired_out = true
		if n >= 1800 and n <= 2100 and firing:
			fired_back = true
		if n == 1799 and not (p.is_offline(gun) and p.is_offline(booster)):
			what += " gun or booster back early;"
		if n == 1800 and (p.is_offline(gun) or p.is_offline(booster)):
			what += " gun or booster not back at tick 1800;"
		if n == 2399 and not p.is_offline(engine):
			what += " engine back early;"
		if n == 2400 and p.is_offline(engine):
			what += " engine not back at tick 2400;"
	if fired_out:
		what += " a bolt left with the gun out;"
	if not fired_back:
		what += " no bolt within 300 ticks of the gun's return;"
	if not s.can_boost or not s.f_max > out_f:
		what += " at tick 2430 boost %s, f_max %.1f (out %.1f);" % [s.can_boost, s.f_max, out_f]
	_case(what == "", "timed-run-breaks-and-returns", what)
	_retire(s)
	_retire(foe)


## A new damage meter of the test match's report, switched on.
func _new_meter():
	var h = load("res://tests/lib/fun_probe_meter.gd").new()
	h.on = true
	return h


## 29: the report counts, by team, the dead ships that had no meter.
func _case_report_unmetered() -> void:
	var h = _new_meter()
	var ships: Array = [_launch("fighter", "off", 0), _launch("fighter", "off", 1), _launch("fighter", "off", 1)]
	for s: Ship in ships:
		h.note_death(s)
	var rep: Dictionary = h.report()
	var deaths: Dictionary = rep.get("deaths", {})
	var ok := str(rep.get("deaths_without_meter")) == "[1, 2]" and deaths.is_empty()
	_case(ok, "report-counts-unmetered", "unmetered %s, deaths %s" % [str(rep.get("deaths_without_meter")), str(deaths)])
	for s: Ship in ships:
		_retire(s)


## 30: the report takes one sample for each match tick, however often it is asked in a tick (once, twice or three times).
func _case_report_samples() -> void:
	var h = _new_meter()
	var at := world.tick_count
	var each := true
	for i in 5:
		world.tick_count += 1
		for _j in i % 3 + 1:
			h.sample(world)
		each = each and int(h.samples) == i + 1
	world.tick_count = at
	var rep: Dictionary = h.report()
	var ok := each and str(rep.get("sampled")) == "every match tick" and int(rep.get("samples", -1)) == 5
	_case(ok, "report-samples-every-tick", "one more sample after each tick %s, sampled %s, samples %d" % [each, str(rep.get("sampled")), int(rep.get("samples", -1))])


## 31 to 33: a rack that breaks during a run gets no new alarm and no mark, loses the mark it had and its fan, and a whole Bomber
## beside it keeps its own.
func _case_rack_warnings() -> void:
	_settle()
	var target := _launch("fighter", "on", 1)
	var a := _launch("bomber", "on", 0)
	var b := _launch("bomber", "on", 0)
	a.visible_mask |= 1 << target.team
	b.visible_mask |= 1 << target.team
	target.global_position = _home + _dir * 300.0
	for s: Ship in [a, b]:
		s.fan_points = int(s.run_mount.def.get("fan_points", 360))
		_press(s, true, 1)
	world.registry.rebuild_hashes()
	var was: PilotProfile = world.human
	world.human = target.profile
	var alarm := HudAlarm.new()
	alarm.world = world
	var cues := [0]
	var hear := func(n: String, _at: Vector2) -> void:
		if n == "alarm":
			cues[0] += 1
	Events.cue.connect(hear)
	var on0 := a.run_on() and b.run_on()
	# A's rack is out before the first look: no alarm and no mark for A, one of each for the whole B.
	_gun(a, 2)
	alarm._look()
	var marks1: Array = alarm.get("_marks")
	var out_cues: int = cues[0]
	var only_b: bool = marks1.size() == 1 and marks1[0] == b
	# A repaired: its own alarm and its own mark now.
	_gun(a, 0)
	alarm._look()
	var both: int = (alarm.get("_marks") as Array).size()
	_case(on0 and out_cues == 1 and only_b and cues[0] == 2 and both == 2, "rack-out-no-alarm", "runs %s, A out: %d cues, B's mark alone %s; A whole: %d cues, %d marks" % [on0, out_cues, only_b, cues[0], both])
	# Both whole: a frame keeps both marks. Then A's rack out: a frame drops A's mark and keeps B's.
	alarm._process(DT)
	var kept: int = (alarm.get("_marks") as Array).size()
	_gun(a, 2)
	alarm._process(DT)
	var left: Array = alarm.get("_marks")
	_case(kept == 2 and left.size() == 1 and left[0] == b, "rack-out-mark-dropped", "marks after a frame with both whole %d, after A's rack went %d (B's kept %s)" % [kept, left.size(), left.size() == 1 and left[0] == b])
	# The fan: the drawing branch itself asks fan_on(), and fan_on() is true only for a whole rack on a run.
	var paint: GDScript = load("res://scripts/entities/run_paint.gd")
	var has := false
	for d: Dictionary in paint.get_script_method_list():
		if String(d["name"]) == "fan_on":
			has = true
	var branch: bool = paint.source_code.contains("\tif fan_on(ship):") and not paint.source_code.contains("\tif run.on:")
	_gun(a, 0)
	var whole: bool = has and bool(paint.call("fan_on", a))
	_gun(a, 2)
	var out: bool = has and bool(paint.call("fan_on", a))
	var rest := _launch("bomber", "on", 0)
	var idle: bool = has and bool(paint.call("fan_on", rest))
	_case(has and branch and whole and not out and not idle, "rack-out-no-fan", "fan_on there %s, the drawing asks it %s, whole on a run %s, out %s, whole with no run %s" % [has, branch, whole, out, idle])
	Events.cue.disconnect(hear)
	alarm.free()
	world.human = was
	_retire(rest)
	_retire(a)
	_retire(b)
	_retire(target)


## A Flak Frigate's first point-defence gun (fitted gun 1, part "m1"), tracking a slot that holds a LIVE torpedo of nobody's
## (a slot is used again, so the one it tracked may be another torpedo now), knocked out for one tick, with the switch at `mode`.
func _pd_after_out(mode: String) -> Dictionary:
	var s := _launch("flak", mode)
	var m: WeaponMount = s.mounts[1]
	var pd := str(m.def.get("prefer", "")) == "torp_small" and _put_id(s, "m1", 2)
	var slot := world.projectiles.spawn(_home - _dir * 4000.0, Vector2.ZERO, 0.5, 1.0, Rules.W_TORP, {"torp_hp": 10.0}, null, null)
	m.target_torp = slot
	m.retarget_t = 0.2
	_tick(s, false)
	var r := {"pd": pd, "live": world.projectiles.is_live_torp(slot, s.team), "slot": slot, "torp": m.target_torp, "wait": m.retarget_t}
	_retire(s)
	return r


## 34 and 35: a knocked-out point-defence gun forgets its torpedo, a live one too, and keeps its waiting time; with the switch off
## it keeps both.
func _case_pd_forgets() -> void:
	var on := _pd_after_out("on")
	_case(bool(on["pd"]) and bool(on["live"]) and int(on["torp"]) == -1 and is_equal_approx(float(on["wait"]), 0.2), "pd-forgets-torpedo", str(on))
	var off := _pd_after_out("off")
	_case(bool(off["pd"]) and bool(off["live"]) and int(off["torp"]) == int(off["slot"]) and is_equal_approx(float(off["wait"]), 0.2), "off-switch-pd-keeps-torpedo", str(off))
	# The two torpedoes made here run out (half a second of life).
	_settle()


## The tick (counted from 0), of `n` ticks with fire held, on which the first gun of `s` first sent a bolt; -1 for none.
func _first_bolt(s: Ship, n: int) -> int:
	for t in n:
		_tick(s, true)
		if s.mounts[0].beam_firing:
			return t
	return -1


## A Battlecruiser with the switch off whose first gun is a Lance bolt gun, after one tick with fire up.
func _off_bolt_ship() -> Ship:
	var s := _launch("battlecruiser", "off")
	s.mounts[0] = WeaponMount.new(s, "lance_beam", "fixed", s.mounts[0].offset, 0.0)
	_tick(s, false)
	return s


## 36: with the switch off a press held through a bolt gun's outage starts its delay at the repair, and the bolt leaves on the
## same tick as a healthy gun's does after a press (never at once, never not at all).
func _case_off_bolt() -> void:
	var plain := _off_bolt_ship()
	var want := _first_bolt(plain, 12)
	_retire(plain)
	var s := _off_bolt_ship()
	var on_part := int(s.parts.mount_part[0]) >= 0
	_gun(s, 2)
	_ticks(s, true, 3)
	_gun(s, 0)
	var got := _first_bolt(s, 12)
	_case(on_part and want > 0 and got == want, "off-switch-bolt-old-way", "gun on a part %s; a healthy press sends its bolt on tick %d, the press held through the outage on tick %d" % [on_part, want, got])
	_retire(s)


## 37: a rack that broke in a run is the reason, also when the pilot's own hidden-target rule lets go of the fire button in the
## same tick: one cancel, counted "part", the pilot idle and the run over.
func _case_bot_lost_hidden() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var target: Ship = d["target"]
	var on0 := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and b.run_on()
	var part0 := _count("torpedo_runs_ai_cancel_part")
	var hidden0 := _count("torpedo_runs_ai_cancel_hidden")
	var all0 := _count("torpedo_runs_ai_cancelled")
	_gun(b, 2)
	# The answer of the pilot's rock test is set by hand and kept for this tick: the fight then sees a hidden target and steers
	# round it without flying the run, and the steering's end finds the run on with the button up.
	brain.flight._hid = true
	brain.flight._hid_t = 100
	brain.flight._hid_goal = target.global_position
	_ai(b, brain)
	var part := _count("torpedo_runs_ai_cancel_part") - part0
	var hidden := _count("torpedo_runs_ai_cancel_hidden") - hidden0
	var all := _count("torpedo_runs_ai_cancelled") - all0
	var idle := brain.run.phase == PilotRun.IDLE
	_case(on0 and part == 1 and hidden == 0 and all == 1 and idle and not b.run_on(), "bot-rack-lost-hidden", "run %s, part %d, hidden %d, cancels %d, pilot idle %s, run still on %s" % [on0, part, hidden, all, idle, b.run_on()])
	_retire(b)
	_retire(target)


## 38: a computer Bomber whose pilot asks for a Vent on a tick does not commit on that tick: the ship would start the Vent
## before it reads the fire button, and no run would begin. Once no Vent is asked, it commits and the run starts.
func _case_bot_vent() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var c0 := _count("torpedo_runs_ai_commit")
	for _i in 600:
		world.time += DT
		b.controls.vent = true
		brain.combat.steer(b)
		if _count("torpedo_runs_ai_commit") > c0:
			# The pilot committed with its Vent asked: the battery gets something to clear, so the Vent starts in this tick.
			b.energy.value = b.energy.max_value * 0.5
		b.sim_update(DT)
		world.projectiles.tick(DT)
		if _count("torpedo_runs_ai_commit") > c0:
			break
	var during := _count("torpedo_runs_ai_commit") - c0
	b.fill_energy()
	var s0 := _count("torpedo_runs_started")
	var after := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and _count("torpedo_runs_started") == s0 + 1 and b.run_on()
	_case(during == 0 and after, "bot-vent-no-commit", "commits with a Vent asked %d; a commit with a run started afterwards %s" % [during, after])
	_retire(b)
	_retire(d["target"])


## 39: a computer Bomber in an overload does not commit; once it is over it commits and the run starts.
func _case_bot_overload() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	b.overload_left = 100.0
	var c0 := _count("torpedo_runs_ai_commit")
	for _i in 600:
		_ai(b, brain)
	var during := _count("torpedo_runs_ai_commit") - c0
	b.fill_energy()
	var s0 := _count("torpedo_runs_started")
	var after := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and _count("torpedo_runs_started") == s0 + 1 and b.run_on()
	_case(during == 0 and after, "bot-overload-no-commit", "commits in the overload %d; a commit with a run started afterwards %s" % [during, after])
	_retire(b)
	_retire(d["target"])


## Tick the computer Bomber until its pilot commits, and on that tick put the ship in an overload before the ship reads the
## fire button, so the ship itself refuses the start. True when the pilot committed and no run began (RunGun.serial unchanged).
func _commit_unstarted(b: Ship, brain: PilotAI) -> bool:
	var c0 := _count("torpedo_runs_ai_commit")
	var serial: int = b.run_mount.run.serial
	for _i in 600:
		world.time += DT
		brain.combat.steer(b)
		var rose := _count("torpedo_runs_ai_commit") > c0
		if rose:
			b.overload_left = 5.0
		b.sim_update(DT)
		world.projectiles.tick(DT)
		if rose:
			return not b.run_on() and int(b.run_mount.run.serial) == serial
	return false


## 40 to 42: a commitment whose run never started is counted as dropped when the pilot lets it go (40) and when its rack breaks
## (41, never "part"); one whose run did start and has ended since is not counted again (42).
func _case_bot_dropped_count() -> void:
	var d := _bomber_setup()
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var un := _commit_unstarted(b, brain)
	var d0 := _count("torpedo_runs_ai_cancel_dropped")
	brain.run.abandon()
	var let_go := _count("torpedo_runs_ai_cancel_dropped") - d0
	_case(un and let_go == 1, "bot-unstarted-counts-dropped", "a commit the ship refused %s, counted as dropped %d" % [un, let_go])
	_retire(b)
	_retire(d["target"])
	d = _bomber_setup()
	b = d["b"]
	brain = d["brain"]
	un = _commit_unstarted(b, brain)
	d0 = _count("torpedo_runs_ai_cancel_dropped")
	var part0 := _count("torpedo_runs_ai_cancel_part")
	_gun(b, 2)
	_ai(b, brain)
	var dropped := _count("torpedo_runs_ai_cancel_dropped") - d0
	var part := _count("torpedo_runs_ai_cancel_part") - part0
	_case(un and dropped == 1 and part == 0, "bot-unstarted-rack-out-is-dropped", "a commit the ship refused %s, then the rack out: dropped %d, part %d" % [un, dropped, part])
	_retire(b)
	_retire(d["target"])
	d = _bomber_setup()
	b = d["b"]
	brain = d["brain"]
	var started := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and b.run_on()
	b.run_mount.run.cancel(false)
	var ended := not b.run_on()
	d0 = _count("torpedo_runs_ai_cancel_dropped")
	brain.run.abandon()
	var late := _count("torpedo_runs_ai_cancel_dropped") - d0
	_case(started and ended and late == 0, "bot-started-run-not-dropped", "run started %s, ended %s, counted as dropped at the letting go %d" % [started, ended, late])
	_retire(b)
	_retire(d["target"])


## A ship of hull `hid` whose first gun is out, with fire held, docks at its mothership by its own dock button and launches again.
## Returns the new ship with nobody at the controls, or null when the dock or the launch did not happen (said in the case's text).
func _redock(hid: String) -> Ship:
	var s := _launch(hid, "on")
	var p: PilotProfile = s.profile
	_tick(s, false)
	_gun(s, 2)
	_press(s, true, 3)
	var ms := world.mothership(s.team)
	if ms == null:
		_retire(s)
		return null
	s.global_position = ms.global_position
	s.controls.fire = true
	s.controls.dock = true
	s._requests()
	if p.state != "docked":
		_retire(s)
		return null
	var s2 := world.launch(p)
	if s2 == null:
		return null
	s2.controller = null
	s2.fill_energy()
	return s2


## 43: a gun that was out when its pilot docked with fire held still waits for a new press on the next ship: a Lance's bolt gun
## and a Bomber's torpedo rack, through the ship's own dock button.
func _case_dock_latch() -> void:
	var lance := _redock("lance")
	var bomber := _redock("bomber")
	if lance == null or bomber == null:
		_case(false, "dock-keeps-latch", "the dock or the launch did not happen: Lance back %s, Bomber back %s" % [lance != null, bomber != null])
		for left: Ship in [lance, bomber]:
			if left != null:
				_retire(left)
		return
	var held := _ticks(lance, true, 12)
	_tick(lance, false)
	lance.fill_energy()
	var pressed := _ticks(lance, true, 12)
	_press(bomber, true, 3)
	var held_run: bool = bomber.run_mount.run.on
	_press(bomber, false, 1)
	_press(bomber, true, 1)
	var new_run: bool = bomber.run_mount.run.on
	_case(not held and pressed and not held_run and new_run, "dock-keeps-latch", "Lance: bolt with fire held %s, on a new press %s; Bomber: run with fire held %s, on a new press %s" % [held, pressed, held_run, new_run])
	_retire(lance)
	_retire(bomber)

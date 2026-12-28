extends Node
## WHAT THIS IS: the check that three utility part rows do what their cards say once a ship
## carries them: the Sensor mast's "vision_add" adds flat vision range, the Repair drone bay's
## "repair_drones" launches escort repair drones, and the Command array's "aura" gives nearby
## friends the Support buff and paints no enemy (the paint stays the Support hull's own). The
## rows are in Parts.UNSOLD, so no match today carries them; this check fits them by hand.
##
## HOW IT WORKS: it builds the normal match and freezes it (no physics), then launches ships the
## way WorldHangar.launch() makes them, up to the call that spawns the ship (the helper of
## ship_fit_check.gd, with a team and a place). Vision: it compares a ship's vision range with the
## same hull's bare range at the same spot. Drones: it steps each ship five times by hand
## (Ship.sim_update), moving the match clock on between the steps, and counts its escort drones. Aura: it refiles the spatial hashes and runs the
## aura pass once (World.support.support_pass()), then reads each neighbour's buff and paint
## timers. Each ship is moved away and made dead when its group is done. It uses no randomness
## and no timing. EXPECTED_CHECKS is the number of checks the run must make: 3 vision + 4 drones
## + 5 aura = 12. A different count is itself a failure, so a check that quietly stops running
## cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=part_wiring_check
##
## HOW TO READ THE OUTPUT: a "part_wiring_check: FAIL <what>" line for each difference, then
## "part_wiring_check: N checks, K failures" (and, only when K is 0, "part_wiring_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=part_wiring_check; a check list may run it. It
## launches extra ships into the match it builds, so it is only for this check.

## How many checks one run must make (3 vision + 4 drones + 5 aura).
const EXPECTED_CHECKS := 12
## One tick, in seconds (the drone steps).
const DT := 1.0 / 60.0

## The running match (set by setup()).
var world: World
## Where the ships stand (set by setup()).
var _home := Vector2.ZERO
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run
## on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("part_wiring_check: FAIL %s" % what)


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_group_vision()
	_group_drones()
	_group_aura()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("part_wiring_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("part_wiring_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("part_wiring_check: 0 failures")
	get_tree().quit()


## The Sensor mast adds its flat range to the hull's own before the percents: at one spot, a
## Fighter with the mast sees (hull + add) / hull times as far as a bare Fighter; with the Sensor
## Suite as well, the Suite's factor times that; the Suite alone, its factor (a control).
func _group_vision() -> void:
	var hv: float = float(Ships.HULLS["fighter"]["vision"])
	var add: float = float(Parts.ROWS["sensor_mast"]["stats"]["vision_add"])
	var pct: float = 1.0 + float(Parts.ROWS["sensor_suite"]["stats"]["vision_pct"])
	var bare := _ship("fighter", [], 1, _home)
	var mast := _ship("fighter", ["sensor_mast"], 1, _home)
	var suite := _ship("fighter", ["sensor_suite"], 1, _home)
	var both := _ship("fighter", ["sensor_mast", "sensor_suite"], 1, _home)
	var vb: float = bare.vision_radius
	var want_mast: float = vb * (hv + add) / hv
	var want_suite: float = vb * pct
	var want_both: float = vb * pct * (hv + add) / hv
	_expect(absf(mast.vision_radius - want_mast) < 0.01, "vision mast: %.2f, want %.2f" % [mast.vision_radius, want_mast])
	_expect(absf(suite.vision_radius - want_suite) < 0.01, "vision suite (control): %.2f, want %.2f" % [suite.vision_radius, want_suite])
	_expect(absf(both.vision_radius - want_both) < 0.01, "vision mast and suite: %.2f, want %.2f" % [both.vision_radius, want_both])
	for s: Ship in [bare, mast, suite, both]:
		_retire(s)


## The Repair drone bay launches escort repair drones as the Logistics hull does, one every 12
## seconds of match time: each ship is stepped by hand five times, with the match clock moved on
## 13 seconds after each step (the match is frozen, so the clock moves only here; it is set back
## after). Then a Fighter with the bay has 2 escort drones, a Logistics ship with the bay has 4
## (its hull's 2 and the part's 2), a bare Fighter has none and a bare Logistics ship has 2 (the
## last two are controls).
func _group_drones() -> void:
	var bay := _ship("fighter", ["repair_drone_bay"], 1, _home + Vector2(-600.0, 0.0))
	var bare := _ship("fighter", [], 1, _home)
	var logi := _ship("logistics", [], 1, _home + Vector2(600.0, 0.0))
	var logi_bay := _ship("logistics", ["repair_drone_bay"], 1, _home + Vector2(1200.0, 0.0))
	var clock: float = world.time
	for _k in 5:
		for s: Ship in [bay, bare, logi, logi_bay]:
			s.sim_update(DT)
		world.time += 13.0
	world.time = clock
	_expect(bay.escort_drones.size() == 2, "drones bay: %d escort drones, want 2" % bay.escort_drones.size())
	_expect(logi_bay.escort_drones.size() == 4, "drones logistics bay: %d escort drones, want 4" % logi_bay.escort_drones.size())
	_expect(bare.escort_drones.size() == 0, "drones bare (control): %d escort drones, want 0" % bare.escort_drones.size())
	_expect(logi.escort_drones.size() == 2, "drones logistics (control): %d escort drones, want 2" % logi.escort_drones.size())
	for s: Ship in [bay, bare, logi, logi_bay]:
		_retire(s)


## The Command array gives nearby friends the Support buff and paints no enemy; a bare Fighter
## gives nothing; the Support hull still buffs and paints (the controls). Three groups 3000 units
## apart, each a centre ship with a friend 300 units off and, for two of them, an enemy 600 units
## off; then the spatial hashes are refiled and the aura pass runs once.
func _group_aura() -> void:
	var arr := _ship("fighter", ["command_array"], 1, _home + Vector2(-3000.0, 0.0))
	var arr_friend := _ship("fighter", [], 1, _home + Vector2(-2700.0, 0.0))
	var arr_enemy := _ship("fighter", [], 0, _home + Vector2(-2400.0, 0.0))
	var bare := _ship("fighter", [], 1, _home)
	var bare_friend := _ship("fighter", [], 1, _home + Vector2(300.0, 0.0))
	var sup := _ship("support", [], 1, _home + Vector2(3000.0, 0.0))
	var sup_friend := _ship("fighter", [], 1, _home + Vector2(3300.0, 0.0))
	var sup_enemy := _ship("fighter", [], 0, _home + Vector2(3600.0, 0.0))
	world.registry.rebuild_hashes()
	world.support.support_pass()
	_expect(arr_friend.support_t > 0.0, "aura array friend: support_t %.2f, want above 0" % arr_friend.support_t)
	_expect(arr_enemy.paint_t == 0.0, "aura array enemy: paint_t %.2f, want 0 (the part paints no enemy)" % arr_enemy.paint_t)
	_expect(bare_friend.support_t == 0.0, "aura bare friend (control): support_t %.2f, want 0" % bare_friend.support_t)
	_expect(sup_friend.support_t > 0.0, "aura support friend (control): support_t %.2f, want above 0" % sup_friend.support_t)
	_expect(sup_enemy.paint_t > 0.0, "aura support enemy (control): paint_t %.2f, want above 0" % sup_enemy.paint_t)
	for s: Ship in [arr, arr_friend, arr_enemy, bare, bare_friend, sup, sup_friend, sup_enemy]:
		_retire(s)


# --- helpers ----------------------------------------------------------------------------

## Launch a ship of hull `hid` with the module list `mods` for team `team` at `at`, the way
## WorldHangar.launch() makes it up to the spawn call: a fresh docked pilot with no gear, the
## spawner's own ship making, no driver.
func _ship(hid: String, mods: Array, team: int, at: Vector2) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	p.modules.assign(mods)
	world.profiles.append(p)
	var s := world.spawner.spawn_pilot_ship(p, at, 0.0)
	s.controller = null
	return s


## Put ship `s` away and make it dead.
func _retire(s: Ship) -> void:
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false

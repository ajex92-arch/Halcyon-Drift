extends Node
## WHAT THIS IS: the check of how the Lance's bolt looks and sounds. It proves the pieces that decide what is drawn and heard:
## a Lance line lives BOLT_SHOW seconds in Projectiles.beam_fades (and never in beams), an ion beam does not, --sim-only keeps
## nothing, count() ignores the list; the aim line's decision (ShipVisual.aim_shown); the HUD row (ShipStatus.recharge_row); the
## recharge mark's fill (ShipVisual.mark_frac); the ready edge (ShipRing.ready_edge); the jagged bolt (ProjectilesDraw.jag_points
## and fork_points: the ends, the 10-unit limit, the same points every call, no draw from the shared random sequence); and the
## two sounds ("lance_ready" and "lance_fire" baked, each with a minimum gap, and one "lance_fire" cue per bolt).
##
## HOW IT WORKS: setup() freezes the match and starts the run on the next frame. Each case calls the real code on real ships
## launched like a player's. _expect() counts every check and prints a FAIL line for a failure. The run prints
## "lance_look_check: N checks, K failures". A count that is not EXPECTED_CHECKS is itself a failure.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=lance_look_check
##
## WHO USES IT: main.gd loads it for --test=lance_look_check; a check list may run it. It changes only a frozen match that is
## thrown away. ShipRing's wiring (the emit in _track and the _adopt seed) is not covered here; only ready_edge is.

## How many checks one run must make: L1 3, L2 1, L3 1, L4 1, L5 3, L6 2, L7 2, L8 3, L9 2, L10 4, L11 1, L12 2, L13 1.
const EXPECTED_CHECKS := 26
## One tick, in seconds (the game runs 60 a second).
const DT := 1.0 / 60.0
## The running match (set by setup()).
var world: World
## Where the ships stand: open ground in the middle of the mid lane.
var _home := Vector2.ZERO
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The "lance_fire" cues heard while L13 listened.
var _fire_cues := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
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
		print("lance_look_check: FAIL %s" % what)


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_case_fades()
	_case_aim()
	_case_hud_and_mark()
	_case_ready_edge()
	_case_jag()
	_case_fire_cue()
	_case_sounds()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("lance_look_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("lance_look_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("lance_look_check: 0 failures")
	get_tree().quit()


## Launch a ship of hull `hid` for `team`, stand it still at home facing east, with its shields and battery full.
func _ship(hid: String, team: int) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 40 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.shields.fill()
	s.shields.since_hit = 999.0
	s.fill_energy()
	return s


## An enemy (of the human team) Fighter `dist` east of home, visible to the human team.
func _foe(dist: float) -> Ship:
	var f := _ship("fighter", Rules.CINDER if world.human_team == Rules.HALCYON else Rules.HALCYON)
	f.global_position = _home + Vector2(dist, 0.0)
	f.visible_mask = 1 << world.human_team
	world.registry.rebuild_hashes()
	return f


## Take a ship out of the match so it cannot touch a later case.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## One tick of the Lance's mount `m` with the trigger `trigger`, paying from `energy`. True when its bolt left on this tick.
func _tick(m: WeaponMount, trigger: bool, energy: EnergyPool) -> bool:
	m.update(DT, m.world_pos() + Vector2(1000.0, 0.0), trigger, 1.0, 1.0, 1.0, energy)
	return m.beam_firing


## L1 to L4 (6 checks): the bolt's life in Projectiles.
func _case_fades() -> void:
	var proj := world.projectiles
	var was_sim := Game.sim_only
	Game.sim_only = false
	proj.beam_fades.clear()
	proj.beams.clear()
	var a := Vector2(100.0, 100.0)
	var b := Vector2(700.0, 100.0)
	# L1 (3): a Lance line lands in beam_fades and not in beams, and is gone after BOLT_SHOW seconds of ticks.
	var count0 := proj.count()
	proj.add_beam(a, b, Rules.HALCYON, 3.0, Rules.W_LANCE)
	_expect(proj.beam_fades.size() == 1, "L1 a Lance line is not in beam_fades (%d entries)" % proj.beam_fades.size())
	_expect(proj.beams.is_empty(), "L1 a Lance line went to beams too (%d entries)" % proj.beams.size())
	# L4 (1): count() is the same after the line was added.
	_expect(proj.count() == count0, "L4 count() changed from %d to %d when a Lance line was added" % [count0, proj.count()])
	for _t in int(ceil(Projectiles.BOLT_SHOW * 60.0)) + 1:
		proj.tick(DT)
	_expect(proj.beam_fades.is_empty(), "L1 the bolt is still in beam_fades after BOLT_SHOW seconds (%d entries)" % proj.beam_fades.size())
	# L3 (1): an ion beam still lives one tick in beams and never enters beam_fades.
	proj.add_beam(a, b, Rules.HALCYON, 3.0, Rules.W_ION)
	_expect(proj.beams.size() == 1 and proj.beam_fades.is_empty(), "L3 the ion beam: %d in beams, %d in beam_fades (1 and 0 wanted)" % [proj.beams.size(), proj.beam_fades.size()])
	proj.tick(DT)
	proj.tick(DT)
	# L2 (1): under --sim-only nothing is stored.
	Game.sim_only = true
	proj.add_beam(a, b, Rules.HALCYON, 3.0, Rules.W_LANCE)
	proj.add_beam(a, b, Rules.HALCYON, 3.0, Rules.W_ION)
	var stored := proj.beam_fades.size() + proj.beams.size()
	Game.sim_only = was_sim
	_expect(stored == 0, "L2 --sim-only stored %d lines" % stored)
	proj.beams.clear()
	proj.beam_fades.clear()


## L5 (3 checks): ShipVisual.aim_shown.
func _case_aim() -> void:
	var s := _ship("lance", world.human_team)
	var m := ShipVisual.bolt_mount(s)
	var foe := _foe(300.0)
	var ok_shown := m != null and ShipVisual.aim_shown(world, s, m, [foe])
	_expect(ok_shown, "L5 the aim line is not shown for a ready Lance with an enemy ship on the nose in reach")
	# Not ready: press, and tick through the delay until the bolt has left.
	for t in 8:
		_tick(m, t == 0, s.energy)
	_expect(not m.ready() and not ShipVisual.aim_shown(world, s, m, [foe]), "L5 the aim line is shown while the Lance recharges (ready %s)" % m.ready())
	_put(s)
	_put(foe)
	# A unit of no team (a Scum or jungle unit) is never taken.
	var s2 := _ship("lance", world.human_team)
	var m2 := ShipVisual.bolt_mount(s2)
	var scum := _foe(300.0)
	scum.team = Rules.NEUTRAL
	scum.visible_mask = 1 << world.human_team
	_expect(not ShipVisual.aim_shown(world, s2, m2, [scum]), "L5 the aim line is shown for a unit of no team")
	_put(s2)
	_put(scum)


## L6 and L7 (4 checks): ShipStatus.recharge_row and ShipVisual.mark_frac.
func _case_hud_and_mark() -> void:
	var s := _ship("lance", world.human_team)
	var m := ShipVisual.bolt_mount(s)
	var row := ShipStatus.recharge_row(s)
	var frac := float(row.get("frac", -1.0))
	_expect(String(row.get("label", "")) == String(m.def.get("label", "?")) and frac >= 0.0 and frac <= 1.0, "L6 the Lance row is %s" % str(row))
	var fighter := _ship("fighter", world.human_team)
	_expect(ShipStatus.recharge_row(fighter).is_empty(), "L6 the Fighter has a recharge row: %s" % str(ShipStatus.recharge_row(fighter)))
	_expect(ShipVisual.mark_frac(m) == 1.0, "L7 the mark's fill is %s when ready (1.0 wanted)" % ShipVisual.mark_frac(m))
	for t in 40:
		_tick(m, t == 0, s.energy)
	var mid := ShipVisual.mark_frac(m)
	_expect(not m.ready() and mid > 0.0 and mid < 1.0, "L7 the mark's fill is %s during the recharge (between 0 and 1 wanted)" % mid)
	_put(s)
	_put(fighter)


## L8 (3 checks): ShipRing.ready_edge.
func _case_ready_edge() -> void:
	_expect(ShipRing.ready_edge(false, true), "L8 (false, true) is not an edge")
	_expect(not ShipRing.ready_edge(true, true), "L8 (true, true) is an edge")
	_expect(not ShipRing.ready_edge(false, false), "L8 (false, false) is an edge")


## L10 and L11 (5 checks): the jagged bolt.
func _case_jag() -> void:
	var a := Vector2(120.0, 80.0)
	var b := a + Vector2(520.0, 300.0)
	var pts := ProjectilesDraw.jag_points(a, b, 10.0)
	var dir := (b - a).normalized()
	var worst := 0.0
	for p: Vector2 in pts:
		worst = maxf(worst, absf((p - a).cross(dir)))
	_expect(pts[0] == a, "L10 the first point is %s, not a" % pts[0])
	_expect(pts[pts.size() - 1] == b, "L10 the last point is %s, not b" % pts[pts.size() - 1])
	_expect(worst <= 10.01, "L10 a point strays %s from the line (10.01 allowed)" % worst)
	_expect(ProjectilesDraw.jag_points(a, b, 10.0) == pts, "L10 a second call gave other points")
	# L11: the shared random sequence is not touched.
	seed(12345)
	var x1 := randf()
	seed(12345)
	ProjectilesDraw.jag_points(a, b, 10.0)
	ProjectilesDraw.fork_points(a, b, 10.0)
	var x2 := randf()
	_expect(x1 == x2, "L11 the shared random sequence moved (%s then %s)" % [x1, x2])


## L13 (1 check): one "lance_fire" cue per bolt.
func _case_fire_cue() -> void:
	var s := _ship("lance", world.human_team)
	var m := ShipVisual.bolt_mount(s)
	_fire_cues = 0
	Events.cue.connect(_on_cue)
	for t in 20:
		_tick(m, t == 0, s.energy)
	Events.cue.disconnect(_on_cue)
	_expect(_fire_cues == 1, "L13 %d lance_fire cues for one bolt (1 wanted)" % _fire_cues)
	_put(s)


## Counts the "lance_fire" cues.
func _on_cue(cue_name: String, _pos: Vector2) -> void:
	if cue_name == "lance_fire":
		_fire_cues += 1


## L9 and L12 (4 checks): the two sounds are baked and have a minimum gap.
func _case_sounds() -> void:
	var sfx := Sfx.new()
	add_child(sfx)
	var streams: Variant = sfx.get("_streams")
	var table: Dictionary = {}
	if streams is Dictionary:
		table = streams as Dictionary
	_expect(table.has("lance_ready"), "L9 Sfx has no stream named lance_ready")
	_expect(Sfx.MIN_GAP.has("lance_ready"), "L9 MIN_GAP has no lance_ready key")
	_expect(table.has("lance_fire"), "L12 Sfx has no stream named lance_fire")
	_expect(Sfx.MIN_GAP.has("lance_fire"), "L12 MIN_GAP has no lance_fire key")
	sfx.free()

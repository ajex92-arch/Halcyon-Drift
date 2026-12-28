extends Node
## WHAT THIS IS: the check of five mends. A computer pilot's shields and Vent count only
## the enemies its team can see (a hit is still felt); the catch-up banner names no sum that counts hidden
## turrets; the lane speed and the catch-up pay have one name each; the captain's turn and the siege's
## arrival time are worked out with the ordinary top speed while a ship is on the road.
##
## HOW IT WORKS: setup() stops the world's ticks, then _run() runs the six groups on real ships, counts the
## checks and quits. Sight is set by hand on each enemy (Unit.visible_mask), since no tick works it out.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --variant=slipstream:on,bounties:on --test=evefix_check
##
## HOW TO READ THE OUTPUT: an "evefix_check: FAIL <what>" line for each failed check, then
## "evefix_check: N checks, K failures" (and, only when K is 0, "evefix_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=evefix_check.

## How many checks a run makes.
const CHECKS := 15

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var failures := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_shields()
	_vent()
	_banner()
	_captain()
	_siege()
	_texts()
	if checks != CHECKS:
		failures += 1
		print("evefix_check: FAIL check count %d, expected %d" % [checks, CHECKS])
	print("evefix_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("evefix_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("evefix_check: FAIL %s" % what)


## A new ship of hull `hid` for `team`, a computer pilot's, standing still at `at` with nobody at the controls.
func _ship(hid: String, team: int, at: Vector2) -> Ship:
	var p := PilotProfile.new("eve-" + hid, team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.last_damage_time = -999.0
	s.visible_mask = 0
	world.registry.rebuild_hashes()
	return s


## Take ship `s` out of the match's searches.
func _away(s: Ship) -> void:
	s.alive = false
	world.registry.rebuild_hashes()


## A point out in the map with no enemy ship, turret, minion or bay of team 0 within 3,500 of it.
func _quiet_spot() -> Vector2:
	var pred := func(u: Unit) -> bool: return u.kind != Unit.K_MOTHERSHIP
	for gy in range(-8, 9):
		for gx in range(-8, 9):
			var p := Vector2(MapLayout.CX + float(gx) * 1500.0, MapLayout.CY + float(gy) * 1500.0)
			if world.nearest_enemy(p, 3500.0, 0, pred) == null and world.mothership(1).hull_dist(p) > 5000.0:
				return p
	return Vector2(MapLayout.CX, MapLayout.CY)


## Does the computer pilot of `ship` ask for a shield side now?
func _turns(brain: PilotAI, ship: Ship) -> bool:
	ship.controls.focus_request = -1
	brain.systems.set_energy_and_shields(ship)
	return ship.controls.focus_request != -1 and ship.controls.focus_request != Rules.FOCUS_BALANCED


## e1: a computer Destroyer's shields and an enemy 800 off: hidden, seen, and hitting it from the dark.
func _shields() -> void:
	var at := _quiet_spot()
	var s := _ship("destroyer", 0, at)
	var foe := _ship("fighter", 1, at + Vector2(800.0, 0.0))
	var brain := PilotAI.new(world, s.profile)
	brain.skill = 1.0
	brain.goal = at
	_expect(not _turns(brain, s), "e1 the shields turn to a hidden enemy")
	foe.visible_mask = 1
	_expect(_turns(brain, s), "e1 the shields do not turn to a seen enemy")
	foe.visible_mask = 0
	s.last_damage_time = world.time
	_expect(_turns(brain, s), "e1 hit from the dark, the shields do not turn")
	_away(s)
	_away(foe)


## e2: a loaded computer pilot: a hidden enemy does not hold the Vent back, a seen one does, and a
## Mothership never seen does not.
func _vent() -> void:
	var at := _quiet_spot()
	var s := _ship("fighter", 0, at)
	s.fill_energy()
	s.energy.hard = s.energy.value
	s.energy.value = 0.0
	var foe := _ship("fighter", 1, at + Vector2(1200.0, 0.0))
	var row := PilotVentRules.row(s.profile)
	_expect(PilotVent.wants_vent(s, world, 1.0, row), "e2 a hidden enemy holds the Vent back")
	foe.visible_mask = 1
	_expect(not PilotVent.wants_vent(s, world, 1.0, row), "e2 a seen enemy does not hold the Vent back")
	_away(foe)
	var ms := world.mothership(1)
	ms.visible_mask = 0
	ms.seen_mask = 0
	s.global_position = ms.global_position + Vector2(ms.half_len + 500.0, 0.0)
	world.registry.rebuild_hashes()
	for u: Unit in world.units:
		if u.team == 1:
			u.visible_mask = 0
	_expect(PilotVent.wants_vent(s, world, 1.0, row), "e2 a Mothership never seen holds the Vent back")
	ms.seen_mask = 1
	_expect(not PilotVent.wants_vent(s, world, 1.0, row), "e2 a known Mothership does not hold the Vent back")
	_away(s)


## e3: the banner of a small and of a large turret gap reads the same: no figure counts the turrets.
func _banner() -> void:
	var d: Object = load("res://scripts/features/comeback_director.gd").new()
	d.set("world", world)
	var lines: Array[String] = []
	for gap: int in [1, 10]:
		d.set("gap", [gap, -gap])
		d.set("paid", [500.0, 0.0])
		lines.append(str(d.call("banner_text", 0)))
	_expect(lines[0] == lines[1] and lines[0].contains("pays up to 1,000 extra (3,500 left this match)."), "e3 gap 1 '%s', gap 10 '%s'" % lines)


## The gap at which the captain of `ship` starts to turn its side to `target`.
func _turn_gap(combat: PilotCombat, ship: Ship, target: Ship) -> float:
	var low := 1.0
	var high := 20000.0
	for _i in 30:
		var gap := (low + high) / 2.0
		var d := gap + target.hit_radius() + PilotCombat.battery_reach(ship)
		combat.set("_phase", PilotCombat.PHASE_APPROACH)
		combat.call("_steer_line", ship, target, target.global_position, d, target.global_position)
		if int(combat.get("_phase")) == PilotCombat.PHASE_TURN:
			low = gap
		else:
			high = gap
	return low


## e4: on the road at twice its speed a captain starts its turn at the same gap as off the road.
func _captain() -> void:
	var at := _quiet_spot()
	var s := _ship("battlecruiser", 0, at)
	var foe := _ship("fighter", 1, at + Vector2(3000.0, 0.0))
	var brain := PilotAI.new(world, s.profile)
	var plain := s.f_max
	s.velocity = Vector2(plain, 0.0)
	var off := _turn_gap(brain.combat, s, foe)
	s.slip = true
	s.f_max_plain = plain
	s.f_max = plain * 2.0
	s.velocity = Vector2(plain * 2.0, 0.0)
	var on := _turn_gap(brain.combat, s, foe)
	_expect(off > 300.0 and absf(on - off) < 1.0, "e4 the captain turns at %.0f off the road, %.0f on it" % [off, on])
	_away(s)
	_away(foe)


## e5: a big ship on the road that its ordinary speed cannot bring in time does not hold the assault.
func _siege() -> void:
	var siege := AdmiralSiege.new(world, 0, AdmiralLanes.new(world, 0))
	var ts := TeamState.new(0, world)
	ts.siege_lane = "mid"
	ts.siege_t = world.time
	var stage: Vector2 = (siege.get("view") as TeamView).stage_point("mid")
	var back := (world.mothership(0).global_position - stage).normalized()
	_ship("destroyer", 0, stage)
	_ship("destroyer", 0, stage + Vector2(100.0, 0.0))
	var far := _ship("destroyer", 0, stage)
	var plain := far.f_max
	var limit := float(Rules.tune("siege_gather_time", AdmiralProfile.for_team(0, Game.options).f("siege_gather_time_s")))
	for row: Array in [[0.75, false, "e5 the assault does not wait for a ship that can arrive"], [1.5, true, "e5 a ship on the road that cannot arrive holds the assault"]]:
		far.global_position = stage + back * (plain * limit * float(row[0]))
		far.slip = true
		far.f_max_plain = plain
		far.f_max = plain * 2.0
		ts.siege_phase = "gather"
		_expect(bool(siege.call("_run_siege", ts, 3)) == bool(row[1]), str(row[2]))


## e6: one name for the lane speed and one for the catch-up pay, and the help's words for what ends the road.
func _texts() -> void:
	var d: Object = load("res://scripts/features/comeback_director.gd").new()
	d.set("world", world)
	d.set("paid", [4000.0, 0.0])
	_expect(str(d.call("banner_text", 0)).begins_with("CATCH-UP PAY: ") and str(d.call("news_text", 0)).begins_with("Catch-up pay: "), "e6 the used-up banner '%s', news '%s'" % [d.call("banner_text", 0), d.call("news_text", 0)])
	var feed := FileAccess.get_file_as_string("res://scripts/features/comeback_bounties.gd")
	_expect(feed.contains("\"Catch-up pay: %s are paid") and feed.contains("\"Catch-up pay used up: ") and not feed.contains("\"Comeback bount"), "e6 the feed lines of the pay")
	var readout := FileAccess.get_file_as_string("res://scripts/ui/ship_status.gd")
	_expect(readout.contains("·  LANE SPEED\"") and not readout.contains("SLIPSTREAM\""), "e6 the readout on the road")
	var help := ""
	for e: Array in HelpPanel.page_entries("Flying"):
		if str(e[0]) == "Lane speed":
			help = str(e[1])
	_expect(help.contains("An enemy ship your team can see within 2,500 ends it"), "e6 the help: '%s'" % help)

extends Node
## WHAT THIS IS: the check of the lane speed rule (the slipstream variant). With the rule on, a pilot
## ship well behind its team's front on a lane flies faster along it; the road stops 1,500 short of the
## front and never passes the lane's middle. With the rule off nothing of it exists.
##
## HOW IT WORKS: setup() stops the world's ticks, then _run() runs one group, counts the checks and
## quits: the "off" group with the rule off, the "standard map" group (the lane edges alone) with the rule
## on and --map=standard, else the "on" group. The check sets the lane fronts itself and asks the
## slipstream part directly; the case of a hit starts the slipstream through the part's own tick. New
## names are reached by name and behind a guard, so the check also loads on a game without them and
## fails there on its own FAIL lines.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --seed=1 --no-pilots --no-jungle --no-admiral-ai --variant=slipstream:on --test=slipstream_check
## and the same with --variant=slipstream:off, and with --variant=slipstream:on --map=standard.
##
## HOW TO READ THE OUTPUT: a "slipstream_check: FAIL <what>" line for each failed check, then
## "slipstream_check: N checks, K failures" (and, only when K is 0, "slipstream_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=slipstream_check.

## How many checks a run with the rule on makes.
const CHECKS_ON := 49
## How many checks a run with the rule off makes.
const CHECKS_OFF := 3
## How many checks a run with the rule on on the standard map makes.
const CHECKS_STANDARD := 3
## One physics step, in seconds.
const DT := 1.0 / 60.0

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var failures := 0
## The slipstream part of the match, or null when the rule is off.
var _part: Node = null


## A captain that only notes the brake it would plan with (case s4).
class PlanProbe:
	## Ship.f_brake as the captain saw it, or -1 when it was never asked.
	var brake := -1.0

	## Note the brake; fly nothing.
	func update(ship: Ship, _dt: float) -> void:
		brake = ship.f_brake


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run the group of the rule's value, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	for c in world.get_children():
		if c is WorldSlipstream:
			_part = c
	var expected := CHECKS_ON
	if Game.variant("slipstream") != "on":
		expected = CHECKS_OFF
		_group_off()
	elif str(Game.opt("map")) == "standard":
		expected = CHECKS_STANDARD
		_group_standard()
	else:
		_group_on()
	if checks != expected:
		failures += 1
		print("slipstream_check: FAIL check count %d, expected %d" % [checks, expected])
	print("slipstream_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("slipstream_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("slipstream_check: FAIL %s" % what)


## Launch a pilot ship of hull `hid` for team 0 with nobody at the controls.
func _launch(hid: String) -> Ship:
	var p := PilotProfile.new("slip-" + hid, 0, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	return s


## Team 0's line of `lane`, as the slipstream walks it.
func _line(lane: String) -> PackedVector2Array:
	var lines: Array = _part.get("_lines")
	return lines[0][lane]


## Clear every front, then give team 0 the front `front` on `lane`.
func _front(lane: String, front: float) -> void:
	var fronts: Array = _part.get("fronts")
	for t in 2:
		for id: String in MapLayout.LANE_ORDER:
			fronts[t][id] = -1.0
	fronts[0][lane] = front


## Put ship `s` on team 0's `lane`, `along` units from its mothership and `off` units to the side.
func _place(s: Ship, lane: String, along: float, off: float) -> void:
	var line := _line(lane)
	var here := Util.polyline_at(line, along)
	var dir := (Util.polyline_at(line, along + 100.0) - here).normalized()
	s.global_position = here + dir.orthogonal() * off


## Would ship `s` slip right now?
func _slips(s: Ship) -> bool:
	return bool(_part.call("_qualifies", s))


## Where team 0's road on `lane` ends, or -2 when the game has no such reading.
func _road_end(lane: String) -> float:
	if not _part.has_method("road_end"):
		return -2.0
	return float(_part.call("road_end", 0, lane))


## The "Lane speed" text of How to play's Flying page, or "" when the page has none.
func _lane_help() -> String:
	var panel: Script = load("res://scripts/ui/help_panel.gd")
	var entries: Array = HelpPanel.PAGES["Flying"]
	for m in panel.get_script_method_list():
		if str(m["name"]) == "page_entries":
			entries = panel.call("page_entries", "Flying")
	for e: Array in entries:
		if str(e[0]) == "Lane speed":
			return str(e[1])
	return ""


## The checks with the rule off: nothing of it is there.
func _group_off() -> void:
	_expect(_part == null, "off part: the match has a slipstream part")
	var f := _launch("fighter")
	f.recompute_stats()
	_expect(not f.slip and f.can_boost, "off speed: a ship is slipping or has no boost")
	_expect(_lane_help() == "", "off help: How to play still names lane speed")


## The checks with the rule on on the standard map: both edges of its mid lane.
func _group_standard() -> void:
	_expect(_part != null, "std part: the match has no slipstream part")
	if _part == null:
		return
	_group_edges(_launch("fighter"))


## Both edges of the mid lane against the map's own open-lane test: a ship slips inside the lane and not
## past its edge, however far the reach goes. Two checks.
func _group_edges(f: Ship) -> void:
	var half := float(MapLayout.LANES["mid"]["half"])
	var length := Util.polyline_length(_line("mid"))
	# A spot where both edges are plain lane edges (no rock just inside, no clearing just outside).
	var at := length * 0.2
	while at < length * 0.45:
		var plain := true
		for side: float in [1.0, -1.0]:
			_place(f, "mid", at, side * (half - 150.0))
			plain = plain and world.map.in_open_lane(f.global_position)
			_place(f, "mid", at, side * (half + 250.0))
			plain = plain and not world.map.in_open_lane(f.global_position)
		if plain:
			break
		at += 500.0
	_front("mid", length)
	for k in 2:
		var side: float = [1.0, -1.0][k]
		_place(f, "mid", at, side * (half - 150.0))
		var inside := world.map.in_open_lane(f.global_position) and _slips(f)
		_place(f, "mid", at, side * (half + 250.0))
		var outside := not world.map.in_open_lane(f.global_position) and not _slips(f)
		_expect(inside and outside, "edge %s: inside the lane %s, outside it %s" % [["one", "two"][k], inside, outside])


## The road as a line, its end mark, who sees it and a mothership that has moved. Seven checks.
func _group_road(f: Ship) -> void:
	var line := _line("mid")
	var len_mid := Util.polyline_length(line)
	var has_road := _part.has_method("road_points")
	# A front of exactly 1,500 is no road: no glow and no speed, by the same comparison.
	_front("mid", 1500.0)
	_place(f, "mid", 0.0, 0.0)
	var empty := has_road
	if has_road:
		var at_zero: PackedVector2Array = _part.call("road_points", 0, "mid")
		empty = at_zero.is_empty()
	_expect(empty and not _slips(f), "glow zero: a front of 1500 has a road for the glow or for the speed")
	# The glow keeps the lane's bends: the lane's own points up to the stop, then the stop.
	_front("mid", len_mid)
	var bends := has_road
	if has_road:
		var road: PackedVector2Array = _part.call("road_points", 0, "mid")
		var walked := 0.0
		var kept := 0
		for i in line.size():
			if i > 0:
				walked += line[i - 1].distance_to(line[i])
			if walked >= len_mid * 0.5:
				break
			bends = bends and kept < road.size() and road[kept].distance_to(line[i]) < 1.0
			kept += 1
		bends = bends and road.size() == kept + 1 and road[kept].distance_to(Util.polyline_at(line, len_mid * 0.5)) < 1.0
	_expect(bends, "glow bends: the glow is not the lane's own points up to the stop")
	# The end mark keeps its size on the screen at any zoom.
	var sized := _part.has_method("mark_points")
	if sized:
		var far: PackedVector2Array = _part.call("mark_points", Vector2.ZERO, Vector2.RIGHT, 0.05)
		var near: PackedVector2Array = _part.call("mark_points", Vector2.ZERO, Vector2.RIGHT, 1.0)
		sized = far.size() == 3 and near.size() == 3 and is_equal_approx(far[0].length() * 0.05, near[0].length())
	_expect(sized, "mark size: the end mark does not keep its size on the screen")
	# Who sees which road: a player only their own team's, a spectator both.
	_front("mid", 6000.0)
	var fronts: Array = _part.get("fronts")
	fronts[1]["mid"] = 6000.0
	var was := world.viewer_team
	for k in 3:
		world.viewer_team = [0, 1, -1][k]
		var teams: Array = []
		if _part.has_method("drawn_roads"):
			for r: Array in _part.call("drawn_roads"):
				teams.append(int(r[0]))
		var want: Array = [[0], [1], [0, 1]][k]
		_expect(teams == want, "%s: the roads drawn are of teams %s" % [["road team 0", "road team 1", "road spectator"][k], teams])
	world.viewer_team = was
	# A pilot who launches from a mothership that has moved: the road stays where the lane was made,
	# and the ship is judged where it is (here past the lane's middle).
	var ms := world.mothership(0)
	var home := ms.global_position
	_front("mid", len_mid)
	ms.global_position = Util.polyline_at(line, len_mid * 0.7)
	var late := _launch("fighter")
	var stays := has_road
	if has_road:
		var kept_road: PackedVector2Array = _part.call("road_points", 0, "mid")
		stays = kept_road.size() > 1 and kept_road[0].distance_to(line[0]) < 1.0
	var moved_ok := stays and world.map.in_open_lane(late.global_position) and late.global_position.distance_to(home) > len_mid * 0.4
	_expect(moved_ok and not _slips(late), "moved mothership: the road moved with it, or a ship launched past the middle slips")
	ms.global_position = home


## Dock ship `s` and launch its pilot again at once, on the mid lane's road with nobody at the controls.
func _redock(s: Ship) -> Ship:
	var p := s.profile
	world.try_dock(s, true)
	var again := world.launch(p)
	again.controller = null
	_place(again, "mid", 1000.0, 0.0)
	return again


## A new fighter on team 0's mid lane road, 1,000 from its mothership.
func _on_road() -> Ship:
	var s := _launch("fighter")
	s.recompute_stats()
	_front("mid", 6000.0)
	_place(s, "mid", 1000.0, 0.0)
	return s


## The speed a computer pilot of ship `s` allows itself near a jungle gate (0.38 of a top speed), read
## from PilotFlight.allowed(); a game without it reads the live top speed, as its flight loop does.
func _jungle_cap(s: Ship) -> float:
	var flight: Script = load("res://scripts/ai/pilot_flight.gd")
	for m in flight.get_script_method_list():
		if str(m["name"]) == "allowed":
			return float(flight.call("allowed", s, 0.38))
	return s.f_max * 0.38


## The quiet seconds over a dock, the brake a captain plans with as the road ends, and a computer
## pilot's jungle speed on the road; then a slipping ship that is freed. Seven checks.
func _group_repairs() -> void:
	# s1: damage dealt, dock, launch at once. The wait ends four seconds after the hit.
	var a := _on_road()
	var ready := _slips(a)
	var p := a.profile
	var done := p.damage_done
	var hit_at := world.time
	world.combat.apply_damage(world.mothership(1), DamageInfo.from_unit(a, 40.0, Rules.W_BOLT, a.global_position))
	var b := _redock(a)
	world.time = hit_at + 3.9
	var early := _slips(b)
	world.time = hit_at + 4.1
	var late := _slips(b)
	_expect(ready and p.damage_done > done and not early and late, "s1 dealt then docked: ready %s, slips at 3.9 s %s, at 4.1 s %s" % [ready, early, late])
	# s2: damage taken, dock, launch at once. No speed before four seconds after the hit.
	var c := _on_road()
	var foe := world.mothership(1)
	hit_at = world.time
	world.combat.apply_damage(c, DamageInfo.from_unit(foe, 20.0, Rules.W_BOLT, foe.global_position))
	var hurt := c.last_damage_time >= hit_at
	var d := _redock(c)
	world.time = hit_at + 3.9
	early = _slips(d)
	world.time = hit_at + 4.1
	late = _slips(d)
	_expect(hurt and not early and late, "s2 taken then docked: hit %s, slips at 3.9 s %s, at 4.1 s %s" % [hurt, early, late])
	# s3 (control): no damage, so the new ship slips at once.
	var clean := _redock(_on_road())
	_expect(_slips(clean), "s3 control: a pilot with no damage docks, launches and does not slip")
	# s4: a Battlecruiser leaves the road; its captain plans that tick with the ordinary brake.
	var big := _launch("battlecruiser")
	big.recompute_stats()
	var ordinary := big.f_brake
	_place(big, "mid", 1000.0, 0.0)
	_part.call("_start", big)
	big.recompute_stats()
	var on_road := big.f_brake
	var probe := PlanProbe.new()
	big.controller = probe
	_part.call("_stop", big)
	big.sim_update(DT)
	big.controller = null
	_expect(on_road > ordinary + 1.0 and is_equal_approx(probe.brake, ordinary), "s4 brake off the road: planned with %.0f, ordinary %.0f, road %.0f" % [probe.brake, ordinary, on_road])
	# s6 (control) and s5: the jungle speed of a Fighter without the road, then on it.
	var g := _on_road()
	var plain := g.f_max
	var off_cap := _jungle_cap(g)
	_expect(is_equal_approx(off_cap, plain * 0.38), "s6 control: the jungle speed off the road is %.0f, not %.0f" % [off_cap, plain * 0.38])
	_part.call("_start", g)
	g.recompute_stats()
	var road_cap := _jungle_cap(g)
	_expect(g.slip and g.f_max > plain + 1.0 and is_equal_approx(road_cap, plain * 0.38), "s5 jungle speed on the road: %.0f, ordinary %.0f" % [road_cap, plain * 0.38])
	_part.call("_stop", g)
	# s7: a slipping ship is freed; two ticks take it off the road's lists without a call that names it.
	var gone := _on_road()
	_part.call("_start", gone)
	world.try_dock(gone, true)
	gone.free()
	_part.set("_eval_t", 100.0)
	_part.call("tick", DT)
	_part.call("tick", DT)
	var road: Array = _part.get("slipping")
	var stale := 0
	for i in road.size():
		if not is_instance_valid(road[i]):
			stale += 1
	# What is noted for each entry (the start time, the damage then) stands in two lists as long as the ships' list.
	stale += absi(len(_part.get("_since")) - road.size()) + absi(len(_part.get("_dealt_at_start")) - road.size())
	_expect(stale == 0, "s7 a freed ship stayed on the road's lists: %d entries" % stale)


## A new pilot of team 0 with a wing of one Scout, both launched: [leader, wingman], the leader with
## nobody at the controls.
func _wing() -> Array:
	var p := PilotProfile.new("slip-lead", 0, 20 + world.profiles.size(), false)
	p.hull_id = "scout"
	world.profiles.append(p)
	Squads.make_wing(world, p, PackedStringArray(["scout"]))
	var lead := world.launch(p)
	lead.controller = null
	var crew := Squads.crew_of(world, Squads.lead_record(world, p.team, p.slot))
	return [lead, crew.ship]


## Start or end ship `s`'s slipstream as evaluate() does, without working the fronts out again.
func _judge(s: Ship) -> void:
	var ok := _slips(s)
	if ok and not s.slip:
		_part.call("_start", s)
	elif not ok and s.slip:
		_part.call("_stop", s)


## Wingmen and a bought squadron's ship: who holds a place does not slip, a follower closes up.
## Five checks.
func _group_places() -> void:
	_front("mid", 14000.0)
	var line := _line("mid")
	var way := (Util.polyline_at(line, 1100.0) - Util.polyline_at(line, 1000.0)).normalized()
	# s8: a guard of the mothership, far along the road from its place, does not slip.
	var pair := _wing()
	var lead: Ship = pair[0]
	var mate: Ship = pair[1]
	var brain := mate.controller as WingmanAI
	brain.rec.order = {"kind": OrderKinds.GUARD, "target": world.mothership(0).uid, "settings": {}, "tick": world.tick_count}
	_place(lead, "mid", 1000.0, 0.0)
	_place(mate, "mid", 5000.0, 0.0)
	brain.call("_think", mate)
	var slips := _slips(mate)
	_expect(brain.mode == "guard" and not slips, "s8 a guard of the mothership: mode %s, slips %s" % [brain.mode, slips])
	# s9: behind a slipping leader a wingman closes up from 200 to under 60 within 6 seconds.
	pair = _wing()
	lead = pair[0]
	mate = pair[1]
	brain = mate.controller as WingmanAI
	_place(lead, "mid", 1000.0, 0.0)
	lead.rotation = way.angle()
	_judge(lead)
	var pace := way * lead.f_max
	lead.velocity = pace
	brain.call("_think", mate)
	var slot: Vector2 = brain.call("_slot", mate)
	mate.global_position = slot - way * 200.0
	mate.rotation = way.angle()
	mate.velocity = pace
	var off := 200.0
	for i in 360:
		world.time += DT
		world.tick_count += 1
		lead.global_position += pace * DT
		if i % 15 == 0:
			_judge(mate)
		mate.sim_update(DT)
		off = mate.global_position.distance_to(brain.call("_slot", mate))
		if off < 60.0:
			break
	_expect(lead.slip and mate.slip and lead.f_max <= 1000.0 and off < 60.0, "s9 behind a slipping leader: %.0f from its place, leader %.0f, wingman %.0f" % [off, lead.f_max, mate.f_max])
	# s10: a wingman of a leader that cannot slip (just hit) does not.
	_part.call("_stop", lead)
	_part.call("_stop", mate)
	lead.last_damage_time = world.time
	lead.velocity = Vector2.ZERO
	mate.velocity = Vector2.ZERO
	_place(lead, "mid", 1000.0, 0.0)
	_place(mate, "mid", 1400.0, 0.0)
	brain.call("_think", mate)
	slips = _slips(mate)
	_expect(brain.mode == "follow" and not slips, "s10 a leader that cannot slip: mode %s, slips %s" % [brain.mode, slips])
	# s11: 4,000 from its leader it does. At 2,700 from its place a slipping one goes on, another does not start.
	_place(mate, "mid", 5000.0, 0.0)
	brain.call("_think", mate)
	var far := _slips(mate)
	slot = brain.call("_slot", mate)
	mate.global_position = slot + way * 2700.0
	brain.call("_think", mate)
	var fresh := _slips(mate)
	_part.call("_start", mate)
	var kept := _slips(mate)
	_part.call("_stop", mate)
	_expect(far and kept and not fresh, "s11 a far wingman: at 4,000 %s, at 2,700 kept %s, started %s" % [far, kept, fresh])
	# s12: a bought squadron's ship on Hold does not slip; in an escort it does only while its charge does.
	var bought := _launch("fighter")
	var squad := Squad.new()
	squad.id = world.next_uid()
	squad.team = 0
	squad.brain = "squad"
	world.squads[squad.id] = squad
	bought.profile.is_crew = true
	bought.profile.squad_id = squad.id
	SquadronBrain.attach(world, bought, squad)
	_place(bought, "mid", 1500.0, 0.0)
	squad.engine = {"mode": "hold"}
	var held := _slips(bought)
	lead.last_damage_time = -999.0
	_part.call("_start", lead)
	squad.engine = {"mode": "escort", "charge": lead.uid}
	var escort := _slips(bought)
	_part.call("_stop", lead)
	lead.last_damage_time = world.time
	var left := _slips(bought)
	_expect(not held and escort and not left, "s12 a squadron: on hold %s, by a slipping charge %s, by one that cannot %s" % [held, escort, left])


## A new crew Scout of team 0 in a bought squadron of its own, with the squadron brain.
func _bought() -> Ship:
	var s := _launch("scout")
	var squad := Squad.new()
	squad.id = world.next_uid()
	squad.team = 0
	squad.brain = "squad"
	world.squads[squad.id] = squad
	s.profile.is_crew = true
	s.profile.squad_id = squad.id
	SquadronBrain.attach(world, s, squad)
	return s


## Send squadron brain `brain` to `at`: the slot its last steer set and its plan's anchor.
func _aim(brain: SquadronBrain, at: Vector2) -> void:
	brain.goal = at
	brain.sq.engine["anchor"] = at


## Does ship `s`, a guide, its place up the road, slip 4,000 off, go on at 2,700 and stop at 2,400?
func _travels(s: Ship, way: Vector2) -> Array:
	var brain := s.controller as SquadronBrain
	_aim(brain, s.global_position + way * 4000.0)
	var far := _slips(s)
	_part.call("_start", s)
	var top := s.f_max
	_aim(brain, s.global_position + way * 2700.0)
	var kept := _slips(s)
	_aim(brain, s.global_position + way * 2400.0)
	var near := _slips(s)
	_part.call("_stop", s)
	return [far and kept and not near and top <= 1000.0, far, kept, near, top]


## A bought squadron that travels, holds or follows, and a guard of a slipping leader. Five checks.
func _group_fleets() -> void:
	_front("mid", 14000.0)
	var home := world.mothership(0).global_position
	var way := (Util.polyline_at(_line("mid"), 3000.0) - home).normalized()
	# s13: on Move a ship slips toward a far place, and stops under 2,500.
	var s := _bought()
	var brain := s.controller as SquadronBrain
	s.global_position = home + way * 2000.0
	brain.sq.engine = {"mode": "move", "guide": s.uid}
	var got := _travels(s, way)
	_expect(got[0], "s13 a squadron on Move: at 4,000 %s, at 2,700 %s, at 2,400 %s, top %.0f" % [got[1], got[2], got[3], got[4]])
	# s14: on Retreat the same, measured to the mothership, whatever route point it flies to.
	brain.sq.engine = {"mode": "retreat", "guide": s.uid}
	brain.goal = s.global_position + way * 200.0
	s.global_position = home + way * 4000.0
	var far := _slips(s)
	_part.call("_start", s)
	s.global_position = home + way * 2700.0
	var kept := _slips(s)
	s.global_position = home + way * 2400.0
	var near := _slips(s)
	_part.call("_stop", s)
	_expect(far and kept and not near, "s14 a squadron on Retreat: at 4,000 %s, at 2,700 %s, at 2,400 %s" % [far, kept, near])
	# s15 (control): on Hold never, however far its place.
	brain.sq.engine = {"mode": "hold", "guide": s.uid}
	brain.goal = s.global_position + way * 4000.0
	_expect(not _slips(s), "s15 a squadron on Hold slips")
	# s16: the second ship of a moving squadron slips with its slipping guide, at its own place.
	s.global_position = home + way * 2000.0
	brain.sq.engine = {"mode": "move", "guide": s.uid}
	_aim(brain, s.global_position + way * 4000.0)
	var mate := _bought()
	mate.profile.squad_id = brain.sq.id
	SquadronBrain.attach(world, mate, brain.sq)
	mate.global_position = home + way * 1800.0
	(mate.controller as SquadronBrain).goal = mate.global_position
	_part.call("_start", s)
	var with := _slips(mate)
	_part.call("_stop", s)
	_aim(brain, s.global_position)
	var alone := _slips(mate)
	_expect(with and not alone, "s16 a second ship: with a slipping guide %s, with a standing one %s" % [with, alone])
	# s17: a guard of a corvette that slips goes with it, and stops when the corvette cannot.
	var pair := _wing()
	var lead: Ship = pair[0]
	var guard: Ship = pair[1]
	var ward := _launch("logistics")
	var wing := guard.controller as WingmanAI
	wing.rec.order = {"kind": OrderKinds.GUARD, "target": ward.uid, "settings": {}, "tick": world.tick_count}
	_place(lead, "mid", 2000.0, 0.0)
	_place(ward, "mid", 2300.0, 0.0)
	_place(guard, "mid", 1700.0, 0.0)
	wing.call("_think", guard)
	_judge(ward)
	var beside := _slips(guard)
	var leading := ward.slip
	_part.call("_stop", ward)
	ward.last_damage_time = world.time
	var after := _slips(guard)
	_expect(SquadOrders.is_ward(ward, 0) and wing.mode == "guard" and leading and beside and not after, "s17 a guard: mode %s, ward %s, with it %s, after %s" % [wing.mode, leading, beside, after])


## One evaluation's decisions on the fronts as they are: the rule's own (_decide), or, in a game
## without it, its loop.
func _decide_now() -> void:
	if _part.has_method("_decide"):
		_part.call("_decide")
		return
	for s: Ship in world.ships:
		if s.alive and s.profile != null:
			_judge(s)


## One evaluation over every ship: the order of the ships, a top that changes, a circle of
## escorts, travel to a rally and a leader that is gone. Five checks.
func _group_order() -> void:
	_front("mid", 14000.0)
	var home := world.mothership(0).global_position
	var way := (Util.polyline_at(_line("mid"), 3000.0) - home).normalized()
	# s18: the leader docks and launches again, so its wingman is listed first; one evaluation starts both.
	var pair := _wing()
	var first: Ship = pair[0]
	var mate: Ship = pair[1]
	var p := first.profile
	world.try_dock(first, true)
	var lead := world.launch(p)
	lead.controller = null
	_place(lead, "mid", 2000.0, 0.0)
	_place(mate, "mid", 1800.0, 0.0)
	(mate.controller as WingmanAI).call("_think", mate)
	var listed := world.ships.find(mate) < world.ships.find(lead)
	_decide_now()
	_expect(listed and lead.slip and mate.slip, "s18 wingman listed first %s: leader %s, wingman %s" % [listed, lead.slip, mate.slip])
	# s19: the leader stops and the far wingman goes on alone: its top is made again in that evaluation.
	_place(mate, "mid", 6000.0, 0.0)
	(mate.controller as WingmanAI).call("_think", mate)
	_decide_now()
	var closing := mate.f_max
	lead.last_damage_time = world.time
	_decide_now()
	var alone := minf(1000.0, mate.f_max_plain * 2.0)
	_expect(mate.slip and not lead.slip and closing > alone + 1.0 and is_equal_approx(mate.f_max, alone), "s19 the top without the leader: %.0f, then %.0f, want %.0f" % [closing, mate.f_max, alone])
	# s20: two squadrons that escort each other, at rest: the circle qualifies nobody.
	var one := _bought()
	var two := _bought()
	one.global_position = home + way * 2000.0
	two.global_position = home + way * 2100.0
	(one.controller as SquadronBrain).sq.engine = {"mode": "escort", "guide": one.uid, "charge": two.uid}
	(two.controller as SquadronBrain).sq.engine = {"mode": "escort", "guide": two.uid, "charge": one.uid}
	_part.call("_start", one)
	_part.call("_start", two)
	_decide_now()
	_expect(not one.slip and not two.slip, "s20 two squadrons escorting each other: %s and %s slip" % [one.slip, two.slip])
	# s21: two new Scouts sent 8,000 by a rally (idle travel) slip together; arrived they do not.
	var g := _bought()
	var brain := g.controller as SquadronBrain
	var f := _bought()
	f.profile.squad_id = brain.sq.id
	SquadronBrain.attach(world, f, brain.sq)
	g.global_position = home + way * 2000.0
	f.global_position = home + way * 1800.0
	brain.sq.engine = {"mode": "idle", "guide": g.uid, "anchored": false}
	_aim(brain, g.global_position + way * 8000.0)
	(f.controller as SquadronBrain).goal = f.global_position
	_decide_now()
	var guide_flies := g.slip
	var second_flies := f.slip
	brain.sq.engine["anchored"] = true
	_decide_now()
	_expect(guide_flies and second_flies and not g.slip and not f.slip, "s21 rally travel: slip %s and %s, arrived %s and %s" % [guide_flies, second_flies, g.slip, f.slip])
	# s22: a leader docked in the tick of the evaluation no longer holds its wingman's distant place.
	pair = _wing()
	lead = pair[0]
	mate = pair[1]
	_place(lead, "mid", 6000.0, 0.0)
	_place(mate, "mid", 1200.0, 0.0)
	(mate.controller as WingmanAI).call("_think", mate)
	var with := _slips(mate)
	world.try_dock(lead, true)
	var without := _slips(mate)
	_expect(with and not without, "s22 a docked leader: before %s, after %s" % [with, without])


## The checks with the rule on.
func _group_on() -> void:
	_expect(_part != null, "on part: the match has no slipstream part")
	if _part == null:
		return
	# The turrets first, on the match's own fronts: only a lane turret holds the front.
	_part.call("_update_fronts")
	var line := _line("mid")
	var want := -1.0
	for tu in world.turrets:
		if tu.team == 0 and tu.alive and tu.node != null and tu.node.lane == "mid" and MapLayout.is_lane_site_kind(tu.node.node_kind):
			want = maxf(want, float(Util.project_on_polyline(tu.global_position, line)["s"]) + 1500.0)
	var held := float(_part.get("fronts")[0]["mid"])
	_expect(want > 1500.0 and absf(held - want) < 1.0, "lane turret: front %.0f, the furthest lane turret plus 1500 is %.0f" % [held, want])
	# A turret on the jungle node that lies furthest up the mid lane (the node is filed under mid for this check).
	var far_node: ResourceNode = null
	var far_s := -1.0
	for n in world.nodes:
		if not MapLayout.is_lane_site_kind(n.node_kind) and n.free_slot() >= 0:
			var along := float(Util.project_on_polyline(n.global_position, line)["s"])
			if along > far_s:
				far_s = along
				far_node = n
	var placed := far_node != null and far_s + 1500.0 > held + 100.0
	if placed:
		far_node.lane = "mid"
		world.spawn_turret(0, far_node, far_node.free_slot(), "pd", true)
		_part.call("_update_fronts")
	var after := float(_part.get("fronts")[0]["mid"])
	_expect(placed and absf(after - held) < 1.0, "jungle turret: front %.0f became %.0f (node found %s)" % [held, after, placed])
	# The speeds.
	var f := _launch("fighter")
	_part.call("_start", f)
	f.recompute_stats()
	_expect(is_equal_approx(f.f_max, 1000.0) and not f.can_boost, "fighter speed: slipping top speed %.0f, boost %s" % [f.f_max, f.can_boost])
	var big := _launch("battlecruiser")
	big.recompute_stats()
	var plain_brake := big.f_brake
	_part.call("_start", big)
	big.recompute_stats()
	_expect(is_equal_approx(big.f_max, 300.0), "capital speed: slipping top speed %.0f" % big.f_max)
	# The brake the computer plans its stop from the road with is the one after the slip's push.
	_expect(big.f_line and big.f_brake > plain_brake + 1.0 and is_equal_approx(big.f_brake, ShipLineFlight.brake_accel(big)), "capital brake: braking %.0f on the road, %.0f off it" % [big.f_brake, plain_brake])
	_part.call("_stop", f)
	_part.call("_stop", big)
	f.recompute_stats()
	var base_top := f.f_max
	# The reach follows the lane's width.
	var half_mid := float(MapLayout.LANES["mid"]["half"])
	var half_top := float(MapLayout.LANES["top"]["half"])
	var reach_ok := _part.has_method("ship_reach") and _part.has_method("minion_reach")
	if reach_ok:
		reach_ok = is_equal_approx(float(_part.call("ship_reach", "mid")), half_mid + 700.0) \
				and is_equal_approx(float(_part.call("ship_reach", "top")), half_top + 700.0) \
				and is_equal_approx(float(_part.call("minion_reach", "mid")), half_mid + 1600.0)
	_expect(reach_ok, "reach numbers: the reach is not the lane's half width plus 700 (minions plus 1600)")
	var len_mid := Util.polyline_length(_line("mid"))
	var off := half_mid - 150.0
	_front("mid", len_mid * 0.45)
	_place(f, "mid", len_mid * 0.3, off)
	_expect(off > 1600.0 and _slips(f), "reach mid: a ship %.0f off the mid lane does not slip" % off)
	# Behind the front.
	_front("mid", 6000.0)
	_place(f, "mid", 4300.0, 0.0)
	_expect(_slips(f), "behind yes: a ship 1700 behind the front does not slip")
	_place(f, "mid", 4700.0, 0.0)
	_expect(not _slips(f), "behind no: a ship 1300 behind the front slips")
	# The lane's middle.
	_front("mid", len_mid)
	_place(f, "mid", len_mid * 0.45, 0.0)
	_expect(_slips(f), "middle on: a ship short of the middle does not slip")
	_place(f, "mid", len_mid * 0.6, 0.0)
	_expect(not _slips(f), "middle stop: a ship past the middle of the lane slips")
	_expect(absf(_road_end("mid") - len_mid * 0.5) < 1.0, "road end middle: with the front at the enemy base the road ends at %.0f" % _road_end("mid"))
	_front("mid", 6000.0)
	_expect(absf(_road_end("mid") - 4500.0) < 1.0, "road end front: with the front at 6000 the road ends at %.0f" % _road_end("mid"))
	# The glow is drawn from the same road.
	var pts := PackedVector2Array()
	if _part.has_method("road_points"):
		pts = _part.call("road_points", 0, "mid")
	_expect(pts.size() > 1 and pts[pts.size() - 1].distance_to(Util.polyline_at(_line("mid"), 4500.0)) < 1.0, "glow ends: the glow does not end where the speed ends")
	_front("mid", -1.0)
	var none := _part.has_method("road_points")
	if none:
		var bare: PackedVector2Array = _part.call("road_points", 0, "mid")
		none = bare.is_empty()
	_expect(none, "glow none: a lane with no front still has a glow")
	_group_edges(f)
	_group_road(f)
	# A hit ends it at once. The part's own tick starts it (an evaluation on the match's own fronts), and
	# the hit lands between two evaluations.
	_part.call("_stop", f)
	_place(f, "mid", 1000.0, 0.0)
	_part.set("_eval_t", 0.0)
	_part.call("tick", DT)
	var started := f.slip
	f.recompute_stats()
	f.last_damage_time = world.time
	_part.call("tick", DT)
	var between := float(_part.get("_eval_t")) > 0.0
	f.recompute_stats()
	_expect(started and between and not f.slip and is_equal_approx(f.f_max, base_top) and not _slips(f), "hit ends: started %s, between evaluations %s, top speed %.0f, was %.0f" % [started, between, f.f_max, base_top])
	# How to play says it.
	var words := _lane_help()
	_expect(words.contains("in the lane") and words.contains("twice as fast") and words.contains("2,500"), "help on: How to play has no lane speed paragraph, or it lacks a number or a sentence")
	_group_places()
	_group_fleets()
	_group_order()
	_group_repairs()

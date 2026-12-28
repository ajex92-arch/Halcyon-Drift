extends Node
## WHAT THIS IS: the check that the lane speed rule, made cheaper, still answers as before. On a crowded
## field (the speed probe's fleets) it keeps a PLAIN COPY of the rule (every ship asks every other) and
## compares it with the slipstream part: who slips and how fast after each of 200 evaluations, then who a
## tick stops and which seconds it counts.
##
## HOW IT WORKS: the match plays by itself with no respawn wait and full fleets. The part's own 0.25 s
## evaluation is switched off; every 15 ticks the check moves some enemy ships about the 2,500 mark of
## ships that could slip, asks its plain copy, calls evaluate() and compares. A change of the RULE (not of
## its speed) has to change the copy here too.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --variant=slipstream:on,bounties:on --test=slipcost_check
##
## HOW TO READ THE OUTPUT: a "slipcost_check: FAIL <what>" line for each failed check, a line of what the
## run covered, then "slipcost_check: N checks, K failures" (and, only when K is 0, "slipcost_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=slipcost_check.

## One physics step, in seconds.
const DT := 1.0 / 60.0
## Ticks of play before the first evaluation, and between two.
const WARM_TICKS := 1200
const EVAL_TICKS := 15
## The evaluations compared.
const EVALS := 200
## How far from a ship that could slip an enemy is put (world units); a random distance beside these.
const EDGES := [2300.0, 2499.0, 2501.0, 2700.0]

## The running match (set by setup()) and its slipstream part.
var world: World
var _part: Node = null
## The plain copy's own lane lines: team -> lane -> points.
var _lines: Array = [{}, {}]
## The furthest the road may run on each of those lines (arc length).
var _middle: Array = [{}, {}]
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
	for t in 2:
		for lane: String in MapLayout.LANE_ORDER:
			_lines[t][lane] = MapLayout.lane_points(lane, t)
			_middle[t][lane] = Util.polyline_length(_lines[t][lane]) * WorldSlipstream.ROAD_MAX_FRAC
	_run.call_deferred()


## Find the part, play on until the field is crowded, run both comparisons, print the verdict and quit.
func _run() -> void:
	for c in world.get_children():
		if c is WorldSlipstream:
			_part = c
	if _part == null:
		_expect(false, "no slipstream part (run with --variant=slipstream:on)")
	else:
		_part.set("_eval_t", 1.0e9)
		await _play(WARM_TICKS)
		await _compare_evaluations()
		await _compare_ticks()
	print("slipcost_check: %d checks, %d failures" % [_checks, _failures])
	if _failures == 0:
		print("slipcost_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("slipcost_check: FAIL %s" % what)


## Let the match play `ticks` physics ticks with the speed probe's heaviest load.
func _play(ticks: int) -> void:
	for i in ticks:
		for p: PilotProfile in world.pilot_ai:
			(world.pilot_ai[p] as PilotAI).launched_at = world.time
		_fleet_in -= 1
		if _fleet_in <= 0:
			_fleet_in = 60
			for t in 2:
				var ai := world.admiral_ai[t] as AdmiralAI
				if ai != null:
					ai.field.force_reason = "forced"
			FleetFill.apply(world)
		await get_tree().physics_frame


## EVALS evaluations of the part, each against the plain copy.
func _compare_evaluations() -> void:
	var bad := 0
	var first := ""
	var seen_ships := 0
	var slips := 0
	var switches := 0
	var follow_tops := 0
	var blocked := 0
	var before := {}
	for k in EVALS:
		await _play(EVAL_TICKS)
		var fronts := _plain_fronts()
		var moved := _move_enemies(fronts)
		var cache := {}
		var on := {}
		for s: Ship in world.ships:
			if s.alive and s.profile != null:
				seen_ships += 1
				if _plain_qualifies(s, cache, fronts):
					on[s] = true
				if _could_slip(s, fronts) and _enemy_near(s):
					blocked += 1
		_part.call("evaluate")
		var wrong := ""
		var road: Array = _part.get("slipping")
		for s: Ship in world.ships:
			if not s.alive or s.profile == null:
				continue
			if s.slip != on.has(s) or road.has(s) != on.has(s):
				wrong = "%s of team %d slips %s, the plain rule says %s" % [s.profile.callsign, s.team, str(s.slip), str(on.has(s))]
			elif s.slip and s.emp_t <= 0.0:
				var lead := _plain_leader(s)
				var cap := WorldSlipstream.FOLLOW_CAP if lead != null and on.has(lead) else WorldSlipstream.SPEED_CAP
				var top := minf(cap, s.f_max_plain * WorldSlipstream.SPEED_MULT)
				if top > WorldSlipstream.SPEED_CAP:
					follow_tops += 1
				if not is_equal_approx(s.f_max, top):
					wrong = "%s of team %d has top %.2f, the plain rule says %.2f" % [s.profile.callsign, s.team, s.f_max, top]
			if s.slip:
				slips += 1
			if s.slip != bool(before.get(s, false)):
				switches += 1
			before[s] = s.slip
		# The moved ships go back, so the match plays on undisturbed (the latest move first: a ship can be picked twice).
		for i in range(moved.size() - 1, -1, -1):
			var was: Array = moved[i]
			var e: Ship = was[0]
			e.global_position = was[1]
			e.visible_mask = was[2]
		if wrong != "":
			bad += 1
			if first == "":
				first = "evaluation %d: %s" % [k + 1, wrong]
	_expect(bad == 0, "c1 %d of %d evaluations differ; first, %s" % [bad, EVALS, first])
	print("slipcost_check: covered: ships %d and slipping %d an evaluation, switches %d, tops above %d: %d, held by an enemy near: %d" % [
		seen_ships / EVALS, slips / EVALS, switches, int(WorldSlipstream.SPEED_CAP), follow_tops, blocked])
	_expect(seen_ships / EVALS >= 100 and switches >= 100 and follow_tops >= 1 and blocked >= 200, "c2 the field did not cover the rule (see the covered line)")


## Which ships a tick stops and which pilot-seconds it counts, against the plain rule.
func _compare_ticks() -> void:
	var wrong_stops := 0
	var wrong_counts := 0
	var stops := 0
	var counted := 0
	for round_i in 8:
		await _play(120)
		for s: Ship in (_part.get("slipping") as Array).duplicate():
			_part.call("_stop", s)
		_part.call("evaluate")
		# What the plain rule notes when a ship starts.
		var since := {}
		var dealt := {}
		var road: Array = (_part.get("slipping") as Array).duplicate()
		for s: Ship in road:
			since[s] = world.time
			dealt[s] = s.profile.damage_done
		for i in road.size():
			var s: Ship = road[i]
			match (i + round_i) % 9:
				0:
					s.last_damage_time = world.time
				1:
					s.profile.damage_done += 1.0
				2:
					s.profile.damage_done += 0.0005
				3:
					s.last_damage_time = world.time - 0.5
		for n in 90:
			var pending: Dictionary = (_part.get("_pending") as Dictionary).duplicate()
			var usage := Game.usage.duplicate()
			var gone := {}
			for s: Ship in (_part.get("slipping") as Array):
				if not s.alive or s.last_damage_time >= float(since[s]) or s.profile.damage_done > float(dealt[s]) + 0.001:
					gone[s] = true
				else:
					var tier: String = Tech.TIERS[s.size_class]
					pending[tier] = float(pending[tier]) + DT
			var held: Array = (_part.get("slipping") as Array).duplicate()
			_part.call("tick", DT)
			for s: Ship in held:
				if s.slip == gone.has(s):
					wrong_stops += 1
			stops += gone.size()
			for tier: String in pending:
				var whole := int(floor(float(pending[tier])))
				pending[tier] = float(pending[tier]) - float(whole)
				counted += whole
				if int(Game.usage.get("slip_seconds_" + tier, 0)) - int(usage.get("slip_seconds_" + tier, 0)) != whole:
					wrong_counts += 1
				if float((_part.get("_pending") as Dictionary)[tier]) != float(pending[tier]):
					wrong_counts += 1
	print("slipcost_check: covered: stops by a tick %d, pilot-seconds counted %d" % [stops, counted])
	_expect(wrong_stops == 0 and stops >= 10, "c3 a tick's stops differ from the plain rule: %d wrong of %d" % [wrong_stops, stops])
	_expect(wrong_counts == 0 and counted >= 50, "c4 the counted slipping seconds differ: %d wrong, %d counted" % [wrong_counts, counted])


## Put enemy ships about the edge of the enemy rule, round ships that could slip; half of them seen.
## Returns what was moved, as [ship, its place, its seen mask].
func _move_enemies(fronts: Array) -> Array:
	var moved: Array = []
	var live := world.ships.filter(func(s: Ship) -> bool: return s.alive and s.profile != null)
	var open := live.filter(func(s: Ship) -> bool: return _could_slip(s, fronts))
	if open.is_empty():
		return moved
	for i in 8:
		var s: Ship = open[_rng.randi() % open.size()]
		var e: Ship = live[_rng.randi() % live.size()]
		if e.team == s.team or e == s:
			continue
		var far: float = EDGES[_rng.randi() % EDGES.size()] if i < 5 else _rng.randf_range(0.0, 4000.0)
		var way := Vector2.RIGHT.rotated(_rng.randf_range(0.0, TAU)) if i % 2 == 0 else Vector2.LEFT
		moved.append([e, e.global_position, e.visible_mask])
		e.global_position = s.global_position + way * far
		if _rng.randf() < 0.5:
			e.visible_mask |= 1 << s.team
		else:
			e.visible_mask &= ~(1 << s.team)
	return moved


# --- the plain copy of the rule ---------------------------------------------------------------

## The fronts, team -> lane, from the live minions and the finished lane turrets (-1 = none).
func _plain_fronts() -> Array:
	var f: Array = [{}, {}]
	for t in 2:
		for lane: String in MapLayout.LANE_ORDER:
			f[t][lane] = -1.0
	for m in world.minions:
		if not m.alive or m.team > 1 or not _lines[m.team].has(m.lane):
			continue
		var pr := Util.project_on_polyline(m.global_position, _lines[m.team][m.lane])
		if float(pr["dist"]) < float(MapLayout.LANES[m.lane]["half"]) + WorldSlipstream.MINION_PAST_HALF and float(pr["s"]) > float(f[m.team][m.lane]):
			f[m.team][m.lane] = float(pr["s"])
	for tu in world.turrets:
		if not tu.alive or not tu.is_built() or tu.team > 1 or tu.node == null or not _lines[tu.team].has(tu.node.lane):
			continue
		if not MapLayout.is_lane_site_kind(tu.node.node_kind):
			continue
		var pr2 := Util.project_on_polyline(tu.global_position, _lines[tu.team][tu.node.lane])
		f[tu.team][tu.node.lane] = maxf(float(f[tu.team][tu.node.lane]), float(pr2["s"]) + WorldSlipstream.TURRET_BONUS)
	return f


## Steps 1 to 4: quiet, no jungle job, open space, a road behind the front.
func _could_slip(s: Ship, fronts: Array) -> bool:
	var now := world.time
	var p := s.profile
	if now - s.last_damage_time < WorldSlipstream.QUIET_TIME or now - s.aggro_time < WorldSlipstream.QUIET_TIME \
			or now - p.dealt_at < WorldSlipstream.QUIET_TIME or now - p.taken_at < WorldSlipstream.QUIET_TIME:
		return false
	if s.controller is PilotAI and (s.controller as PilotAI).state == "jungle":
		return false
	if not world.map.in_open_lane(s.global_position):
		return false
	for lane: String in MapLayout.LANE_ORDER:
		var front := float(fronts[s.team][lane])
		var stop := -1.0 if front < WorldSlipstream.BEHIND_FRONT else minf(front - WorldSlipstream.BEHIND_FRONT, float(_middle[s.team][lane]))
		if stop <= 0.0:
			continue
		var pr := Util.project_on_polyline(s.global_position, _lines[s.team][lane])
		if float(pr["dist"]) <= float(MapLayout.LANES[lane]["half"]) + WorldSlipstream.REACH_PAST_HALF and float(pr["s"]) <= stop:
			return true
	return false


## Step 5, asked of every ship.
func _enemy_near(s: Ship) -> bool:
	for e: Ship in world.ships:
		if e.team != s.team and e.alive and e.visible_to(s.team) and e.global_position.distance_to(s.global_position) < WorldSlipstream.ENEMY_BLOCK:
			return true
	return false


## Does `s` slip: by itself, or behind a chain of leaders ending in one that does? `seen` keeps the answers.
func _plain_qualifies(s: Ship, seen: Dictionary, fronts: Array) -> bool:
	var at := s
	for step in WorldSlipstream.CHAIN_STEPS + 1:
		if at != null and not seen.has(at):
			var may := _could_slip(at, fronts) and not _enemy_near(at)
			var own := may and _plain_place(at)
			seen[at] = [own, _plain_leader(at) if may and not own else null]
		if at == null or seen[at][0]:
			return at != null
		at = seen[at][1]
	return false


## The ship that `s` goes with, or null.
func _plain_leader(s: Ship) -> Ship:
	var ai := s.controller as WingmanAI
	if ai == null or s.profile == null or not s.profile.is_crew:
		return null
	var lead: Variant = null
	if ai is SquadronBrain:
		var squad := (ai as SquadronBrain).sq
		var e: Dictionary = squad.engine if squad != null else {}
		var mode := str(e.get("mode", ""))
		var guide := int(e.get("guide", -1))
		if mode == "escort":
			lead = ai.world.orders.unit_by_uid(int(e.get("charge", 0)))
		elif mode in WorldSlipstream.TRAVEL_MODES and guide != s.uid and not bool(e.get("anchored", false)):
			lead = ai.world.by_uid.get(guide)
	elif ai.mode == "follow" or ai.mode == "cover":
		lead = ai.leader
	elif ai.mode == "guard":
		lead = ai.ward
	if not is_instance_valid(lead) or not (lead is Ship) or not lead.alive or ai.world.by_uid.get(lead.uid) != lead:
		return null
	return lead as Ship


## Does the place of `s` let it slip by itself (a pilot always; a crew ship far from where it is going)?
func _plain_place(s: Ship) -> bool:
	if not s.profile.is_crew:
		return true
	var ai := s.controller as WingmanAI
	if ai == null:
		return false
	var mode := ai.mode
	if ai is SquadronBrain:
		var squad := (ai as SquadronBrain).sq
		mode = str(squad.engine.get("mode", "")) if squad != null else ""
	var place := Vector2.INF
	if mode == "home" or mode == "retreat":
		place = world.mothership(s.team).global_position
	elif ai is SquadronBrain:
		if mode in WorldSlipstream.TRAVEL_MODES:
			var e: Dictionary = (ai as SquadronBrain).sq.engine
			if mode != "idle" or not bool(e.get("anchored", false)):
				place = e.get("anchor", ai.goal) if int(e.get("guide", -1)) == s.uid else ai.goal
	elif (mode == "follow" or mode == "cover") and _plain_leader(s) != null:
		place = ai.goal
	return place != Vector2.INF and s.global_position.distance_to(place) >= (WorldSlipstream.FAR_OFF if s.slip else WorldSlipstream.FAR_ON)

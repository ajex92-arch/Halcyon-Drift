extends Node
## WHAT THIS IS: the check of --ai-set post_guard=3: seat 4, one of the two middle pilots, keeps his own lane while the
## middle defense post of his team stands alone (no finished turret on the team's middle inhibitor node), instead of
## flying to the computer Admiral's waypoint. It prints one PASS or FAIL line a case, some REACHED lines and
## "post_guard_check: N checks, K failures".
## HOW IT WORKS: it freezes the match, launches a seat 1 and a seat 4 Fighter for each team, takes the turrets and the
## post away with the game's own kill, puts the waypoint on the top lane and asks PilotGoals where each pilot would go.
## GOES = no plain station and a goal near the waypoint. STAYS = the plain station in the middle lane, the very goal the
## pilot has with no waypoint at all.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=post_guard_check
## (add --map=standard for the other map).
## WHO USES IT: main.gd loads it for --test=post_guard_check; a check list may run it. Its match is thrown away.

## How many checks a run must make (eleven for each team).
const EXPECTED := 22
## Where on the top lane the waypoint is put: this share of the lane's length, from the team's own end.
const WAYPOINT_AT := 0.55
## A goal this near the waypoint counts as going to it.
const NEAR := 1500.0
## The match second of the late-game cases (the eleventh minute).
const LATE := 660.0

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## "<team>:<seat>" -> Ship.
var _ships := {}


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run the cases for both teams, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	for team in 2:
		for seat: int in [1, 4]:
			_ships["%d:%d" % [team, seat]] = _make(team, seat)
	for team in 2:
		_team_cases(team)
	AiSet.clear()
	if checks != EXPECTED:
		failures += 1
		print("post_guard_check: FAIL check count: %d checks" % checks)
	print("post_guard_check: %d checks, %d failures" % [checks, failures])
	get_tree().quit()


## All the cases of `team`, in the order the match state is changed.
func _team_cases(team: int) -> void:
	var node := _mid_node(team)
	var ps := world.defense_posts.site_of(team, "mid")
	if node == null or ps.post == null:
		_expect(false, "s0 team %d: the middle node and post are there" % team, "node %s, post %s" % [str(node), str(ps.post)])
		return
	var slot := 0
	if _finished(team, node) == 0:
		world.spawn_turret(team, node, slot, "pd", true)
	print("post_guard_check: REACHED team %d at the start: %d finished turrets on the middle node, post %s" % [team, _finished(team, node), ps.state])
	# A finished turret stands.
	var r := _ask(team, 4, "post_guard=3", LATE)
	_expect(_goes(r), "s2b team %d: a finished turret stands, seat 4 goes" % team, _show(r))
	for t: Turret in _on_node(team, node):
		slot = t.slot
		_fell(t, team)
	print("post_guard_check: REACHED team %d alone: %d turrets on the middle node, post %s" % [team, _on_node(team, node).size(), ps.state])
	# The post stands alone.
	var base := _ask(team, 4, "post_guard=3", LATE, false)
	r = _ask(team, 4, "post_guard=3", LATE)
	_expect(_stays(r, base), "s1a team %d: the post alone, seat 4 stays" % team, "%s; no waypoint %s" % [_show(r), _show(base)])
	r = _ask(team, 1, "post_guard=3", LATE)
	_expect(_goes(r), "s1b team %d: the post alone, seat 1 goes" % team, _show(r))
	r = _ask(team, 4, "post_guard=0", LATE)
	_expect(_goes(r), "s2a team %d: value 0, seat 4 goes" % team, _show(r))
	r = _ask(team, 4, "post_guard=3", LATE, true, true)
	_expect(_goes(r), "s2d team %d: a person's waypoint, seat 4 goes" % team, _show(r))
	r = _ask(team, 4, "%d:post_guard=3" % (1 - team), LATE)
	_expect(_goes(r), "s2e team %d: only the other team has the value, seat 4 goes" % team, _show(r))
	# The other period.
	var with3 := _ask(team, 4, "post_guard=3", 20.0, true, true, false)
	var with0 := _ask(team, 4, "post_guard=0", 20.0, true, true, false)
	_expect(_goes(with3) and _goes(with0), "s3a team %d: second 20, a person's waypoint, seat 4 goes with 3 as with 0" % team,
		"3: %s; 0: %s" % [_show(with3), _show(with0)])
	with3 = _ask(team, 4, "post_guard=3", 300.0)
	with0 = _ask(team, 4, "post_guard=0", 300.0)
	_expect(with3[0] == "" and with0[0] == "" and with3[1] == with0[1] and with3[2] == with0[2], "s3b team %d: minute 5, the computer's waypoint, the same goal with 0 and 3" % team,
		"3: %s; 0: %s" % [_show(with3), _show(with0)])
	# A turret in the making does not count.
	var made := world.spawn_turret(team, node, slot, "pd")
	print("post_guard_check: REACHED team %d a turret in the making: built %s, %d on the middle node" % [team, str(made.is_built()), _on_node(team, node).size()])
	base = _ask(team, 4, "post_guard=3", LATE, false)
	r = _ask(team, 4, "post_guard=3", LATE)
	_expect(_stays(r, base), "s1c team %d: a turret in the making, seat 4 stays" % team, "%s; no waypoint %s" % [_show(r), _show(base)])
	_fell(made, team)
	# The post has fallen.
	_fell(ps.post, team)
	print("post_guard_check: REACHED team %d the post has fallen: state %s, %d turrets on the middle node" % [team, ps.state, _on_node(team, node).size()])
	r = _ask(team, 4, "post_guard=3", LATE)
	_expect(_goes(r), "s2c team %d: the post has fallen, seat 4 goes" % team, _show(r))
	# A post being rebuilt counts.
	world.defense_posts.rebuild(team, "mid")
	print("post_guard_check: REACHED team %d a post being rebuilt: state %s" % [team, ps.state])
	base = _ask(team, 4, "post_guard=3", LATE, false)
	r = _ask(team, 4, "post_guard=3", LATE)
	_expect(_stays(r, base), "s1d team %d: a post being rebuilt, seat 4 stays" % team, "%s; no waypoint %s" % [_show(r), _show(base)])


## Count one case and print its line.
func _expect(ok: bool, label: String, detail: String = "") -> void:
	checks += 1
	if ok:
		print("post_guard_check: PASS %s" % label)
	else:
		failures += 1
		print("post_guard_check: FAIL %s: %s" % [label, detail])


## A launched Fighter of `team` in seat `seat`, a middle pilot with nobody at the controls.
func _make(team: int, seat: int) -> Ship:
	var p := PilotProfile.new("pg-%d-%d" % [team, seat], team, seat, false)
	p.hull_id = "fighter"
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.controller = null
	return s


## Ask where seat `seat` of `team` would go: `words` through AiSet.take(), the clock at `at` seconds, a waypoint on the
## top lane unless `waypoint` is false (a person's with `human`), the opening over unless `opening_over` is false.
## Returns [AiSet's answer, the lane of the plain station or "", the goal, the waypoint's place].
func _ask(team: int, seat: int, words: String, at: float, waypoint: bool = true, human: bool = false, opening_over: bool = true) -> Array:
	var why := AiSet.take(words)
	world.time = at
	var ts := world.teams[team]
	ts.waypoint = Vector2.INF
	ts.waypoint_by_human = false
	var pts := MapLayout.lane_points("top", team)
	var p := Util.polyline_at(pts, Util.polyline_length(pts) * WAYPOINT_AT)
	if waypoint:
		ts.set_waypoint(p, human)
	var ship: Ship = _ships["%d:%d" % [team, seat]]
	var brain := world.pilot_ai[ship.profile] as PilotAI
	brain.opening_done = opening_over
	var lane: String = brain.goals._pick_station(ship, ts)
	return [why, lane, brain.goal, p]


## He goes to the waypoint.
func _goes(r: Array) -> bool:
	return r[0] == "" and r[1] == "" and (r[2] as Vector2).distance_to(r[3]) <= NEAR


## He keeps the middle lane: the plain station, the goal of `base` (asked with no waypoint).
func _stays(r: Array, base: Array) -> bool:
	return r[0] == "" and base[0] == "" and r[1] == "mid" and r[2] == base[2]


## An answer of _ask() in words.
func _show(r: Array) -> String:
	return "answer \"%s\", station \"%s\", goal %s, %d from the waypoint" % [r[0], r[1], str(r[2]), roundi((r[2] as Vector2).distance_to(r[3]))]


## The team's middle node of kind "inhibitor", or null.
func _mid_node(team: int) -> ResourceNode:
	for n in world.nodes:
		if n.lane == "mid" and n.node_kind == "inhibitor" and n.side == team:
			return n
	return null


## The living turrets of `team` on `node`.
func _on_node(team: int, node: ResourceNode) -> Array[Turret]:
	var out: Array[Turret] = []
	for t in world.turrets:
		if t.team == team and t.node == node and t.alive:
			out.append(t)
	return out


## How many of them are finished.
func _finished(team: int, node: ResourceNode) -> int:
	var n := 0
	for t: Turret in _on_node(team, node):
		if t.is_built():
			n += 1
	return n


## Destroy `u`, a turret or post of `team`, with the game's own kill.
func _fell(u: Unit, team: int) -> void:
	var info := DamageInfo.new()
	info.source_team = Rules.enemy_of(team)
	world.combat.kill(u, info)

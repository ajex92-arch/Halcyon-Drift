extends Node
## WHAT THIS IS: the check of the fun probe's two test-side parts, the way to a capital ship (the plan order and the
## capital readings) and the fall of a defense post (the kill, the rebuild timer and the post readings).
##
## HOW IT WORKS: setup() sets the four options, makes a fun probe of its own and runs the cases in the running match.
## The capital cases run at once, setting money, research and a hull by hand; the post cases then kill posts and wait
## some ticks. A last case ends the probe through its own time limit and reads the END lines. It reaches the two parts
## only by the probe's "access" and "post" names, so that a missing part fails its own case and no script error.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --sim-only --seed=101 --test=capruns_check
## The last line is "capruns_check: N failures".
##
## WHO USES IT: main.gd loads it for --test=capruns_check. It is a check for anything that changes the fun probe's
## capital-access or defense-post part.

## The "rush" order, typed out here on purpose.
const RUSH := [["f", "research"], ["t", "corvetteChassis"], ["t", "frigateChassis"], ["f", "frigate"], ["f", "capital"], ["t", "destroyerChassis"]]
## The ticks a match second holds.
const PER_S := 60

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0
## The fun probe under test.
var probe: Node
## Its capital-access part (null when the probe has none).
var acc: Object
## Its defense-post part (null when the probe has none).
var pp: Object
## True once the last case waits for the probe to end.
var _ending := false
## True once the result has been printed.
var _finished := false
## Ticks waited for the probe to end.
var _ticks := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_physics_priority = 100
	Game.options["cap-readings"] = true
	Game.options["plan-order"] = "0:rush"
	Game.options["post-kill"] = "1:2"
	Game.options["post-lock-mid"] = "10"
	probe = (load("res://tests/fun_probe.gd") as Script).new()
	add_child(probe)
	probe.call("setup", world)
	acc = probe.get("access")
	pp = probe.get("post")
	if pp != null:
		pp.set("after_secs", 5.0)
	_run()


## The cases, in order; the waits are in the post cases only.
func _run() -> void:
	var redeploy := RedeployFeature.plan_with_early_hyperspace()
	_expect("P1", world.teams[0].plan_override == RUSH, str(world.teams[0].plan_override))
	_expect("P2", world.teams[1].plan_override == redeploy, str(world.teams[1].plan_override))
	_order_cases()
	_capital_cases()
	_head_case()
	_own_fall_case()
	await _post_cases()
	_off_case()
	probe.set("secs", world.time + 1.0)
	_ending = true


## Wait for the probe to end through its own time limit, then judge E1 and print the result.
func _physics_process(_dt: float) -> void:
	if not _ending or _finished:
		return
	_ticks += 1
	var done := bool(probe.get("_done"))
	if not done and _ticks < 600:
		return
	_finished = true
	var capa := _rows(acc, "CAPA_END")
	var post := _rows(pp, "POST_END")
	_expect("E1", done and not capa.is_empty() and not post.is_empty(), "done %s, CAPA_END %d, POST_END %d" % [done, capa.size(), post.size()])
	print("capruns_check: %d checks, %d failures" % [checks, fails])
	print("capruns_check: %d failures" % fails)
	get_tree().quit()


# --- helpers ----------------------------------------------------------------------

## Count one check; print a FAIL line when it does not hold.
func _expect(name: String, ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL %s: %s" % [name, detail])


## The parsed JSON of every line of `part` that starts with `tag` and a space ([] for no part).
func _rows(part: Object, tag: String) -> Array:
	var out: Array = []
	if part == null:
		return out
	var lines: Variant = part.get("lines")
	if lines == null:
		return out
	for text: String in lines:
		if text.begins_with(tag + " "):
			var data: Variant = JSON.parse_string(text.substr(tag.length() + 1))
			if data is Dictionary:
				out.append(data)
	return out


## The rows of team `t` (and seat `seat`, when it is 0 or more).
func _of(rows: Array, t: int, seat: int = -1) -> Array:
	return rows.filter(func(r: Dictionary) -> bool: return int(r.get("t", -1)) == t and (seat < 0 or int(r.get("seat", -1)) == seat))


## Wait `n` physics ticks.
func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## The team 0 AI pilot in seat `seat`.
func _pilot(seat: int) -> PilotProfile:
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot() and p.team == 0 and p.slot == seat:
			return p
	return null


## One tick of the capital part (nothing without it).
func _tick_access() -> void:
	if acc != null:
		acc.call("tick", world)


## One watch of the capital part (nothing without it).
func _watch_access() -> void:
	if acc != null:
		acc.call("watch", world)


## The first unfinished step of team 0 ({} with no part).
func _step_state() -> Dictionary:
	if acc == null:
		return {}
	return acc.call("step_state", world, 0)


## Destroy the post of `team` on `lane` by hand, as the other team.
func _fell(team: int, lane: String) -> void:
	var ps := world.defense_posts.site_of(team, lane)
	if ps.post == null:
		return
	var info := DamageInfo.new()
	info.source_team = Rules.enemy_of(team)
	world.combat.kill(ps.post, info)


# --- the cases ---------------------------------------------------------------------

## P3 and P4: the two orders and the refused texts.
func _order_cases() -> void:
	var sums: Array = []
	var sizes: Array = []
	for name: String in ["rush", "balanced"]:
		var steps: Array = [] if acc == null else acc.call("order_steps", name)
		var sum := 0
		for s: Array in steps:
			var id := str(s[1])
			sum += int(Tech.FACILITIES[id]["cost"]) if str(s[0]) == "f" else int(Tech.TECHS[id]["cost"])
		sums.append(sum)
		sizes.append(steps.size())
	_expect("P3", sums == [7200, 9600] and sizes[1] == 10, "sums %s, sizes %s" % [sums, sizes])
	var kept: Array = world.teams[1].plan_override.duplicate(true)
	var got: Array = []
	if acc != null:
		for text: String in ["2:rush", "1:fast", "1"]:
			got.append(acc.call("apply_order", world, text))
	_expect("P4", got == [false, false, false] and world.teams[1].plan_override == kept, "answers %s" % str(got))


## A1 to A10: money, the queue, a capital hull, the wish and the finished order.
func _capital_cases() -> void:
	var ts: TeamState = world.teams[0]
	var p1 := _pilot(1)
	var p2 := _pilot(2)
	ts.treasury = 0.0
	var st := _step_state()
	var teams_ok := true
	for t in 2:
		var rows := _of(_rows(acc, "CAPA_TEAM"), t)
		teams_ok = teams_ok and not rows.is_empty() and rows[0].has("queue_f") and rows[0].has("queue_r") and rows[0].has("next")
	_expect("A1", st.get("step", "") == "research" and st.get("why", "") == "money" and teams_ok, "%s, team rows %s" % [st, teams_ok])
	ts.treasury = 1000.0
	st = _step_state()
	_expect("A2", st.get("why", "") == "open", str(st))
	ts.queue_facility("research")
	st = _step_state()
	_expect("A3", str(st.get("why", "")).begins_with("queued:") and int(st.get("queue_f", -1)) == 1, str(st))
	p1.credits = 10000.0
	_tick_access()
	p1.credits = 100.0
	_tick_access()
	p1.credits = 10000.0
	_tick_access()
	var lost := _of(_rows(acc, "CAPA_LOST"), 0, 1)
	var afford := _of(_rows(acc, "CAPA_PILOT"), 0, 1).filter(func(r: Dictionary) -> bool: return r.get("ev", "") == "afford")
	var opened := _of(_rows(acc, "CAPA_OPEN"), 0)
	_expect("A4", not afford.is_empty() and opened.is_empty() and lost.any(func(r: Dictionary) -> bool: return r.get("by", "") == "other-purchase"),
		"afford %d, open %d, lost %s" % [afford.size(), opened.size(), lost])
	ts.facilities["capital"] = true
	ts.done["destroyerChassis"] = true
	Events.research_done.emit(0, "destroyerChassis")
	_expect("A5", not _of(_rows(acc, "CAPA_OPEN"), 0).is_empty(), "no CAPA_OPEN row of team 0")
	p1.buy_hull("destroyer", ts)
	world.launch(p1)
	_tick_access()
	var old := p2.role
	p2.role = "admiral"
	p2.credits = 10000.0
	p2.buy_hull("destroyer", ts)
	world.launch(p2)
	_tick_access()
	p2.role = old
	var flown := _of(_rows(acc, "CAPA_PILOT"), 0, 1).filter(func(r: Dictionary) -> bool: return r.get("ev", "") == "capital" and r.get("hull", "") == "destroyer")
	var firsts := _of(_rows(acc, "CAPA_FIRST"), 0)
	var by_pilot := firsts.any(func(r: Dictionary) -> bool: return r.get("who", "") == "pilot" and int(r.get("seat", -1)) == 1)
	var by_admiral := firsts.any(func(r: Dictionary) -> bool: return r.get("who", "") == "admiral" and int(r.get("seat", -1)) == 2)
	lost = _of(_rows(acc, "CAPA_LOST"), 0, 1)
	_expect("A6", not flown.is_empty() and by_pilot and by_admiral and lost.size() == 1,
		"capital %d, first pilot %s, first admiral %s, lost %d" % [flown.size(), by_pilot, by_admiral, lost.size()])
	_watch_access()
	var wishes := _of(_rows(acc, "CAPA_PILOT"), 0).filter(func(r: Dictionary) -> bool: return r.get("ev", "") == "wish")
	_expect("A7", _of(wishes, 0, 1).size() > 0 and _of(wishes, 0, 2).is_empty(), str(wishes))
	var count: int = 0 if acc == null else (acc.get("lines") as Array).size()
	_watch_access()
	_tick_access()
	var capital := _of(_rows(acc, "CAPA_PILOT"), 0, 1).filter(func(r: Dictionary) -> bool: return r.get("ev", "") == "capital")
	var after: int = 0 if acc == null else (acc.get("lines") as Array).size()
	_expect("A8", capital.size() == 1 and after == count, "capital rows %d, lines %d then %d" % [capital.size(), count, after])
	seed(7)
	var a := randi()
	seed(7)
	_tick_access()
	_watch_access()
	if acc != null:
		acc.call("sample", world)
	var b := randi()
	_expect("A9", acc != null and a == b, "part %s, rolls %d and %d" % [acc != null, a, b])
	for s: Array in RUSH:
		if str(s[0]) == "f":
			ts.facilities[s[1]] = true
		else:
			ts.done[s[1]] = true
	st = _step_state()
	_expect("A10", st.get("step", "x") == "" and st.get("why", "") == "done", str(st))


## H1: both head lines and the roster.
func _head_case() -> void:
	var head := _rows(acc, "CAPA_HEAD")
	var post_head := _rows(pp, "POST_HEAD")
	var head_ok: bool = not head.is_empty() and head[0].get("order", "") == "0:rush"
	var post_ok: bool = not post_head.is_empty() and post_head[0].get("kill", "") == "1:2" and int(post_head[0].get("lock", -1)) == 10
	var pilots := _rows(acc, "CAPA_SEAT").filter(func(r: Dictionary) -> bool: return r.get("who", "") == "pilot")
	var keys_ok := pilots.all(func(r: Dictionary) -> bool: return r.has("t") and r.has("seat") and r.has("hull"))
	var seats_ok := pilots.size() == 10 and _of(pilots, 0).size() == 5 and _of(pilots, 1).size() == 5 and keys_ok
	_expect("H1", head_ok and post_ok and seats_ok, "head %s, post head %s, pilot seats %d" % [head_ok, post_ok, pilots.size()])


## K4, before any wait: a middle post that falls before the kill time gets the shorter timer and a PRE_FALL line.
func _own_fall_case() -> void:
	_fell(0, "mid")
	var ps := world.defense_posts.site_of(0, "mid")
	var pre := _of(_rows(pp, "PRE_FALL"), 0)
	var pre_ok := not pre.is_empty() and int(pre[0].get("tick", -2)) == ps.destroyed_tick
	_expect("K4", ps.ready_tick - ps.destroyed_tick == 10 * PER_S and pre_ok, "lock %d ticks, PRE_FALL %s" % [ps.ready_tick - ps.destroyed_tick, pre])


## K1, K2, K3, K8, K5, K6, K7: the kill of team 1's middle post and what follows.
func _post_cases() -> void:
	var ps := world.defense_posts.site_of(1, "mid")
	var stood := ps.is_standing() and ps.destroyed_tick == -1
	await _physics(150)
	var kills := _of(_rows(pp, "POST_KILL"), 1)
	var kill_ok := false
	if not kills.is_empty():
		var k: Dictionary = kills[0]
		kill_ok = bool(k.get("done", false)) and int(k.get("tick", -2)) == ps.destroyed_tick and float((k.get("treasury", [0, 0]) as Array)[0]) > 0.0 and (k.get("pay", []) as Array).size() == world.profiles.size()
	var fell_tick := ps.destroyed_tick
	_expect("K1", stood and not ps.is_standing() and fell_tick >= 119 and kill_ok, "stood %s, standing %s, tick %d, rows %s" % [stood, ps.is_standing(), fell_tick, kills])
	_expect("K2", ps.ready_tick - ps.destroyed_tick == 10 * PER_S, "lock %d ticks" % (ps.ready_tick - ps.destroyed_tick))
	_fell(1, "top")
	var top := world.defense_posts.site_of(1, "top")
	_expect("K3", top.ready_tick - top.destroyed_tick == 18000, "lock %d ticks" % (top.ready_tick - top.destroyed_tick))
	if pp != null:
		pp.call("try_kill", world)
		var old := world.phase
		world.phase = "over"
		pp.call("try_kill", world)
		world.phase = old
	kills = _rows(pp, "POST_KILL")
	var n := kills.size()
	var refused: bool = n >= 2 and kills[n - 2].get("done", true) == false and kills[n - 1].get("done", true) == false
	refused = refused and kills[n - 2].get("why", "") == "not standing" and kills[n - 1].get("why", "") == "match over"
	_expect("K8", refused, str(kills))
	world.teams[1].treasury = 0.0
	await _physics(810)
	_expect("K5", ps.state == PostSite.READY or ps.state == PostSite.BUILDING, ps.state)
	var watched := _of(_rows(pp, "POST_WATCH"), 1).filter(func(r: Dictionary) -> bool: return r.get("lane", "") == "mid")
	var full := not watched.is_empty()
	if full:
		for key: String in ["foe", "atk", "home", "why", "treasury", "gap"]:
			full = full and watched[0].has(key)
	_expect("K6", full, "watch rows %d, first %s" % [watched.size(), watched.slice(0, 1)])
	world.teams[1].treasury = 5000.0
	await _physics(2400)
	var back := _of(_rows(pp, "POST_AFTER"), 1).any(func(r: Dictionary) -> bool: return r.get("lane", "") == "mid" and r.get("turret", "") == "standing" and int(r.get("fall", -2)) == fell_tick)
	_expect("K7", ps.is_standing() and back, "standing %s, after rows %s" % [ps.is_standing(), _rows(pp, "POST_AFTER")])


## O1: with the options off, a second probe has no part that is on and prints no line.
func _off_case() -> void:
	for key: String in ["plan-order", "post-kill", "post-lock-mid"]:
		Game.options.erase(key)
	Game.options["cap-readings"] = "false"
	var two: Node = (load("res://tests/fun_probe.gd") as Script).new()
	add_child(two)
	two.call("setup", world)
	var off := true
	for name: String in ["access", "post"]:
		var part: Variant = two.get(name)
		if part != null and (bool(part.get("on")) or (part.get("lines") as Array).size() > 0):
			off = false
	_expect("O1", off, "a part of the second probe is on")
	two.queue_free()

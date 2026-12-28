extends Node
## WHAT THIS IS: the check of the fun probe's per-team numbers for the AI week (tests/lib/fun_probe_aiw.gd): what a
## hunt and a danger moment are, which losses are counted to them, who is never counted, the mothership's and the
## squadron's numbers, and that "aiw" stands in FUN_JSON.
## HOW IT WORKS: the match is frozen (the world's own physics is off). Each case launches its ships and minions, stands
## them by hand, lets the part look, hands it the deaths and returns "" or what was wrong. The part is reached by
## load(), so the check also runs, red, on the game without it.
## WHO USES IT: main.gd with --test=aiw_probe_check.

## One tick in seconds.
const DT := 1.0 / 60.0
## The part's script.
const PART_PATH := "res://tests/lib/fun_probe_aiw.gd"
## The probe's script.
const PROBE_PATH := "res://tests/fun_probe.gd"
## The cases that must run.
const EXPECTED_CHECKS := 14
## What one team's entry of "aiw" holds.
const KEYS := ["launches", "lost", "lost_minion", "lost_first_20", "lost_first_30", "lost_alone", "hunt", "danger",
	"dmg_ships", "ms_hit_s", "ms_minion_5min", "ms_minion", "wave_home_s", "wave_home_ships", "turrets_lost",
	"squad1_s", "squad1_gone_s"]
## What one kind of moment holds.
const KIND_KEYS := ["n", "s", "lost", "lost_after", "dmg30", "more", "more_lost"]

## The running match (set by setup()).
var world: World
## Cases counted so far.
var checks := 0
## Cases failed so far.
var failures := 0
## The units launched by the case that runs, put away after it.
var _made: Array = []
## The pilots made by the case that runs, taken out after it.
var _crew: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what".
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("aiw_probe_check: PASS %s" % case_name)
	else:
		failures += 1
		print("aiw_probe_check: FAIL %s: %s" % [case_name, what])
	_clear()


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_case("c1_hunt", _c1_hunt())
	_case("c2_danger", _c2_danger())
	_case("c3_flicker", _c3_flicker())
	_case("c4_lost", _c4_lost())
	_case("c5_turns_home", _c5_home())
	_case("c6_never", _c6_never())
	_case("c7_first_alone", _c7_first_alone())
	_case("c8_mothership", _c8_mothership())
	_case("c9_turrets", _c9_turrets())
	_case("c11_damage_more", _c11_damage_more())
	_case("c12_wave_home", _c12_wave_home())
	_case("c13_squadron", _c13_squadron())
	_case("c14_jungle", _c14_jungle())
	_case("c10_fun_json", _c10_fun_json())
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("aiw_probe_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("aiw_probe_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("aiw_probe_check: 0 failures")
	get_tree().quit()


# --- the cases ---------------------------------------------------------------------

## When a hunt moment begins and when not.
func _c1_hunt() -> String:
	if _part() == null:
		return _none()
	var out := ""
	out += _eq("three snubs", _hunt_n({}), 1)
	out += _eq("two snubs", _hunt_n({"snubs": 2}), 0)
	out += _eq("a leader and a snub", _hunt_n({"snubs": 1, "leader": true}), 1)
	out += _eq("minions unseen", _hunt_n({"seen_minions": false}), 0)
	out += _eq("ship unseen", _hunt_n({"seen_ship": false}), 0)
	out += _eq("a frigate", _hunt_n({"enemy": "flak"}), 0)
	out += _eq("snubs at the enemy's place", _hunt_n({"at_enemy": true}), 1)
	out += _eq("corvette, 2300 off", _hunt_n({"ours": "support", "off": 2300.0}), 0)
	out += _eq("corvette, 1900 off", _hunt_n({"ours": "support", "off": 1900.0}), 1)
	out += _eq("small ship, 2500 off", _hunt_n({"off": 2500.0}), 1)
	out += _eq("small ship, 2700 off", _hunt_n({"off": 2700.0}), 0)
	return out


## When a danger moment begins and when not.
func _c2_danger() -> String:
	if _part() == null:
		return _none()
	var out := ""
	for row: Array in [["90 percent", 0.9, 0, 1], ["shields full", 1.0, 0, 0], ["two own minions", 0.9, 2, 0]]:
		var part: Variant = _part()
		var s := _pilot("fighter", _mid(), 0)
		_shields(s, float(row[1]))
		_snubs(4, s.global_position, 1)
		_snubs(int(row[2]), s.global_position, 0)
		_step(part, 0.25)
		out += _eq(str(row[0]), _n(part, "danger"), int(row[3]))
		out += _eq(str(row[0]) + ", no hunt", _n(part, "hunt"), 0)
		_clear()
	return out


## A flicker makes no second moment; after five seconds a new one begins; "s" runs from first to last true look.
func _c3_flicker() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	var e := _danger_ground()
	_step(part, 1.0)
	_show(e, false)
	_step(part, 2.0)
	_show(e, true)
	_step(part, 1.0)
	var out := _eq("after 2 s without", _n(part, "hunt"), 1)
	out += _about("s", _n(part, "hunt", "s"), 3.75)
	_show(e, false)
	_step(part, 4.75)
	_show(e, true)
	_step(part, 0.25)
	out += _eq("after 4.75 s without", _n(part, "hunt"), 1)
	_show(e, false)
	_step(part, 5.0)
	_show(e, true)
	_step(part, 0.25)
	out += _eq("after 5 s without", _n(part, "hunt"), 2)
	out += _about("s kept", _n(part, "hunt", "s"), 8.75)
	return out


## A loss in the moment, 9, 11 and 41 seconds after it; no ship twice; no ship for another's moment.
func _c4_lost() -> String:
	if _part() == null:
		return _none()
	var out := ""
	for row: Array in [[0.0, 1, 0], [9.0, 1, 0], [11.0, 0, 1], [41.0, 0, 0]]:
		var part: Variant = _part()
		var e := _danger_ground()
		var s: Ship = _made[0]
		_step(part, 0.25)
		_show(e, false)
		_step(part, float(row[0]))
		_kill(part, s)
		_kill(part, s)
		var label := "%d s after" % int(row[0])
		out += _eq(label + " lost", _n(part, "hunt", "lost"), int(row[1]))
		out += _eq(label + " lost_after", _n(part, "hunt", "lost_after"), int(row[2]))
		out += _eq(label + " all losses", part.results()[0]["lost"], 1)
		_clear()
	var part2: Variant = _part()
	_danger_ground()
	var far := _pilot("fighter", _mid() + Vector2(0.0, 6000.0), 0)
	_step(part2, 0.25)
	_kill(part2, far)
	out += _eq("another ship's moment", _n(part2, "hunt", "lost"), 0)
	out += _eq("its own loss", part2.results()[0]["lost"], 1)
	return out


## A pilot whose brain has turned home still has its moment and its loss.
func _c5_home() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	_danger_ground()
	var s: Ship = _made[0]
	(world.pilot_ai[s.profile] as PilotAI).state = "home"
	_step(part, 0.25)
	_kill(part, s)
	return _eq("moment", _n(part, "hunt"), 1) + _eq("lost", _n(part, "hunt", "lost"), 1)


## The Admiral, a wingman, a bought ship, a docked pilot and an escape craft are never counted; a wreck only as lost.
func _c6_never() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	var at := _mid()
	var admiral := _ship("fighter", at, 0)
	admiral.profile.role = "admiral"
	var wingman := _ship("fighter", at + Vector2(100.0, 0.0), 0)
	wingman.profile.is_crew = true
	wingman.profile.slot = 200
	var bought := _ship("fighter", at + Vector2(200.0, 0.0), 0)
	bought.profile.is_crew = true
	var escape := _ship("scout", at + Vector2(300.0, 0.0), 0)
	escape.escape_craft = true
	var docked := PilotProfile.new("docked", 0, 90, false)
	world.profiles.append(docked)
	_crew.append(docked)
	var e := _ship("fighter", at + Vector2(1500.0, 0.0), 1)
	_show(e, true)
	_snubs(3, at, 1)
	_step(part, 0.5)
	for s: Ship in [admiral, wingman, bought, escape]:
		_kill(part, s)
	var r: Dictionary = part.results()[0]
	var out := _eq("launches", r["launches"], 0) + _eq("lost", r["lost"], 0) + _eq("moments", r["hunt"]["n"], 0)
	_clear()
	part = _part()
	_danger_ground()
	var w: Ship = _made[0]
	_step(part, 0.25)
	w.wreck = ShipWreck.new()
	_kill(part, w)
	r = part.results()[0]
	out += _eq("wreck: lost", r["lost"], 1) + _eq("wreck: alone", r["lost_alone"], 0)
	out += _eq("wreck: first 30", r["lost_first_30"], 0) + _eq("wreck: hunt lost", r["hunt"]["lost"], 0)
	w.wreck = null
	return out


## Lost within 20 and 30 seconds of launch; lost alone or beside a wingman.
func _c7_first_alone() -> String:
	if _part() == null:
		return _none()
	var part: Variant = _part()
	var a := _pilot("fighter", _mid(), 0)
	var b := _pilot("fighter", _mid() + Vector2(0.0, 6000.0), 0)
	_step(part, 0.25)
	world.time = a.launched_at + 19.0
	_kill(part, a)
	world.time = b.launched_at + 21.0
	_kill(part, b)
	var r: Dictionary = part.results()[0]
	var out := _eq("launches", r["launches"], 2) + _eq("lost", r["lost"], 2)
	out += _eq("first 20", r["lost_first_20"], 1) + _eq("first 30", r["lost_first_30"], 2)
	_clear()
	for row: Array in [[1400.0, 0], [1600.0, 1]]:
		part = _part()
		var s := _pilot("fighter", _mid(), 0)
		var mate := _ship("fighter", _mid() + Vector2(float(row[0]), 0.0), 0)
		mate.profile.is_crew = true
		_step(part, 0.25)
		_kill(part, s)
		out += _eq("wingman %d off" % int(row[0]), part.results()[0]["lost_alone"], int(row[1]))
		_clear()
	return out


## The mothership's first hull damage, what minions took in the 300 seconds after it and in all, and no hit, no number.
func _c8_mothership() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	var ms := world.mothership(0)
	var minion := DamageInfo.new()
	minion.source_is_minion = true
	minion.source_team = 1
	var pilot := DamageInfo.new()
	pilot.source_profile = PilotProfile.new("foe", 1, 91, false)
	var t0 := world.time
	part.on_damage(world, ms, minion, 100.0, 100.0)
	world.time = t0 + 10.0
	part.on_damage(world, ms, pilot, 400.0, 400.0)
	world.time = t0 + 299.0
	part.on_damage(world, ms, minion, 100.0, 100.0)
	world.time = t0 + 301.0
	part.on_damage(world, ms, minion, 100.0, 100.0)
	var r: Dictionary = part.results()[0]
	var out := _eq("ms_hit_s", r["ms_hit_s"], snappedf(t0, 0.1))
	out += _eq("5 min", r["ms_minion_5min"], snappedf(200.0 * 100.0 / ms.hull_max, 0.1))
	out += _eq("in all", r["ms_minion"], snappedf(300.0 * 100.0 / ms.hull_max, 0.1))
	out += _eq("other team", part.results()[1]["ms_hit_s"], -1.0)
	part = _part()
	part.hooked = false
	r = part.results()[0]
	out += _eq("no hook: ms_minion", r["ms_minion"], null) + _eq("no hook: dmg_ships", r["dmg_ships"], null)
	return out


## A turret on a lane site counts for its owner; one on an ore node in the middle does not.
func _c9_turrets() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	var lane: Turret = _turret(true)
	var ore: Turret = _turret(false)
	if lane == null or ore == null:
		return " no free node for the turrets;"
	part.on_turret_destroyed(ore)
	var out := _eq("ore node", part.results()[0]["turrets_lost"], {"top": 0, "mid": 0, "bot": 0})
	part.on_turret_destroyed(lane)
	var want := {"top": 0, "mid": 0, "bot": 0}
	want[lane.node.lane] = 1
	out += _eq("lane site", part.results()[0]["turrets_lost"], want)
	return out


## Pilots' damage in the 30 seconds after a moment began, their damage to ships, and "more of us".
func _c11_damage_more() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	var e := _danger_ground()
	var s: Ship = _made[0]
	_step(part, 0.25)
	s.profile.damage_done += 40.0
	_step(part, 10.0)
	s.profile.damage_done += 5.0
	_step(part, 25.0)
	s.profile.damage_done += 100.0
	_step(part, 1.0)
	var out := _eq("dmg30", _n(part, "hunt", "dmg30"), 45.0)
	var shot := DamageInfo.new()
	shot.source_profile = s.profile
	part.on_damage(world, e, shot, 50.0, 10.0)
	part.on_damage(world, s, shot, 70.0, 10.0)
	out += _eq("dmg_ships", part.results()[0]["dmg_ships"], 50.0)
	out += _eq("one to one: more", _n(part, "hunt", "more"), 0)
	_clear()
	for row: Array in [[1, 0], [2, 1]]:
		part = _part()
		_danger_ground()
		var ours: Ship = _made[0]
		for i in int(row[0]):
			var mate := _ship("fighter", _mid() + Vector2(0.0, -300.0 - 100.0 * i), 0)
			mate.profile.is_crew = true
		_step(part, 0.25)
		_kill(part, ours)
		out += _eq("%d mates: more" % int(row[0]), _n(part, "hunt", "more"), int(row[1]))
		out += _eq("%d mates: more_lost" % int(row[0]), _n(part, "hunt", "more_lost"), int(row[1]))
		_clear()
	return out


## Eight enemy minions at the mothership make a wave, seven do not.
func _c12_wave_home() -> String:
	if _part() == null:
		return _none()
	var out := ""
	for row: Array in [[8, 1.0, 1.0], [7, 0.0, -1.0]]:
		var part: Variant = _part()
		var at := _at(0, 3000.0)
		_pilot("fighter", at, 0)
		_snubs(int(row[0]), at, 1)
		_step(part, 1.0)
		var r: Dictionary = part.results()[0]
		out += _eq("%d minions: seconds" % int(row[0]), r["wave_home_s"], float(row[1]))
		out += _eq("%d minions: ships" % int(row[0]), r["wave_home_ships"], float(row[2]))
		_clear()
	return out


## The first squadron's first ship, and the look at which its record has none, in space, aboard or in refit.
func _c13_squadron() -> String:
	var part: Variant = _part()
	if part == null:
		return _none()
	var q := Squad.new()
	q.id = 900001
	q.team = 0
	q.kind = "squadron"
	q.max_members = 3
	world.squads[q.id] = q
	_step(part, 1.0)
	var out := _eq("bought, no ship yet", part.results()[0]["squad1_s"], -1.0)
	var s := _ship("fighter", _mid(), 0)
	s.profile.is_crew = true
	s.profile.squad_id = q.id
	_step(part, 0.25)
	var first := snappedf(world.time, 0.1)
	_step(part, 2.0)
	out += _eq("first ship", part.results()[0]["squad1_s"], first)
	_retire(s)
	q.refit_item = "refit"
	_step(part, 1.0)
	out += _eq("in refit", part.results()[0]["squad1_gone_s"], -1.0)
	q.refit_item = ""
	q.aboard = 1
	_step(part, 1.0)
	out += _eq("aboard", part.results()[0]["squad1_gone_s"], -1.0)
	q.aboard = 0
	_step(part, 0.25)
	out += _eq("gone", part.results()[0]["squad1_gone_s"], snappedf(world.time, 0.1))
	world.squads.erase(q.id)
	return out


## The jungle pilot counts only while it helps a lane.
func _c14_jungle() -> String:
	if _part() == null:
		return _none()
	var out := ""
	for row: Array in [[false, 0], [true, 1]]:
		var part: Variant = _part()
		_danger_ground()
		var s: Ship = _made[0]
		s.profile.role = "jungle"
		(world.pilot_ai[s.profile] as PilotAI).goals.helping_lane = bool(row[0])
		_step(part, 0.25)
		out += _eq("helping %s" % str(row[0]), _n(part, "hunt"), int(row[1]))
		_clear()
	return out


## "aiw" stands in FUN_JSON for both teams with every key, also with nothing happened, and the probe feeds it.
func _c10_fun_json() -> String:
	var probe: Node = load(PROBE_PATH).new()
	_made.append(probe)
	probe.setup(world)
	var s := _pilot("fighter", _mid(), 0)
	var first: Dictionary = probe._results(probe.ms, 600.0)
	if not first.has("aiw"):
		return " FUN_JSON has no \"aiw\";"
	var out := ""
	var aiw: Array = first["aiw"]
	out += _eq("teams", aiw.size(), 2)
	for t in aiw.size():
		var keys: Array = (aiw[t] as Dictionary).keys()
		out += _eq("team %d keys" % t, keys, KEYS)
		for kind: String in ["hunt", "danger"]:
			out += _eq("team %d %s keys" % [t, kind], (aiw[t].get(kind, {}) as Dictionary).keys(), KIND_KEYS)
	out += _eq("nothing happened", JSON.stringify(probe._results(probe.ms, 600.0)["aiw"]), JSON.stringify(aiw))
	world.tick_count += 15
	world.time += 0.25
	probe._physics_process(DT)
	var info := DamageInfo.new()
	info.source_is_minion = true
	info.source_team = 1
	var lane := _turret(true)
	Events.damage_applied.emit(world.mothership(0), info, 10.0, 10.0)
	Events.unit_killed.emit(s, info)
	if lane == null:
		return out + " no lane turret to destroy;"
	Events.turret_destroyed.emit(lane, 1 - lane.team)
	var r: Dictionary = probe._results(probe.ms, 600.0)["aiw"][0]
	out += _eq("wired: launches", r["launches"], 1) + _eq("wired: lost", r["lost"], 1)
	out += _eq("wired: lost_minion", r["lost_minion"], 1) + _eq("wired: ms_hit_s", float(r["ms_hit_s"]) >= 0.0, true)
	var sum := 0
	for v: int in (r["turrets_lost"] as Dictionary).values():
		sum += v
	out += _eq("wired: turrets", sum, 1)
	return out


# --- helpers -----------------------------------------------------------------------

## A new part, its hit numbers on; null on a game without it.
func _part() -> Variant:
	if not ResourceLoader.exists(PART_PATH):
		return null
	var p: Variant = load(PART_PATH).new()
	if p == null or not p.has_method("tick"):
		return null
	p.hooked = true
	return p


## What a case says on a game without the part.
func _none() -> String:
	return " no part: the probe does not count by team;"


## The point `d` from team `team`'s mothership toward the other one.
func _at(team: int, d: float) -> Vector2:
	var home := world.mothership(team).global_position
	return home + (world.mothership(1 - team).global_position - home).normalized() * d


## Half way between the motherships.
func _mid() -> Vector2:
	return world.mothership(0).global_position.lerp(world.mothership(1).global_position, 0.5)


## Launch a ship of hull `hid` for `team` at `at`, its pilot with no brain.
func _ship(hid: String, at: Vector2, team: int) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	_crew.append(p)
	var s := world.launch(p)
	s.controller = null
	_put(s, at)
	s.velocity = Vector2.ZERO
	_made.append(s)
	return s


## Launch a computer pilot's ship with a brain on the middle lane.
func _pilot(hid: String, at: Vector2, team: int) -> Ship:
	var s := _ship(hid, at, team)
	s.profile.role = "mid"
	var b := PilotAI.new(world, s.profile)
	b.launched_at = world.time
	b.state = "lane"
	b.opening_done = true
	world.pilot_ai[s.profile] = b
	return s


## Stand ship `s` at `at`.
func _put(s: Ship, at: Vector2) -> void:
	s.global_position = at
	world.registry.rebuild_hashes()


## Let team 0 see ship `s`, or not.
func _show(s: Ship, seen: bool) -> void:
	if seen:
		s.visible_mask |= 1
	else:
		s.visible_mask &= ~1


## A minion of `team` and type `type_id` at `at`, seen by the other team or not.
func _minion(team: int, type_id: String, at: Vector2, seen: bool) -> Minion:
	var m := world.spawn_minion(team, type_id, "mid", at)
	m.global_position = at
	if seen:
		m.visible_mask |= 1 << (1 - team)
	else:
		m.visible_mask &= ~(1 << (1 - team))
	world.registry.rebuild_hashes()
	_made.append(m)
	return m


## `n` Snub-Fighters of `team` close to `at`, seen.
func _snubs(n: int, at: Vector2, team: int) -> void:
	for i in n:
		_minion(team, "fighter", at + Vector2(0.0, 40.0 * i), true)


## Set the shields of `s` to the share `f` of full.
func _shields(s: Ship, f: float) -> void:
	s.shields.fill()
	for z in 4:
		s.shields.values[z] *= f


## Our pilot's ship in the middle with three seen enemy snubs at it, and a seen enemy Fighter 1500 off, which is
## returned: a hunt moment as long as it is seen.
func _danger_ground() -> Ship:
	_pilot("fighter", _mid(), 0)
	var e := _ship("fighter", _mid() + Vector2(1500.0, 0.0), 1)
	_show(e, true)
	_snubs(3, _mid(), 1)
	return e


## The hunt moments begun on one look at a ground changed by `how`.
func _hunt_n(how: Dictionary) -> int:
	var part: Variant = _part()
	var at := _mid()
	_pilot(str(how.get("ours", "fighter")), at, 0)
	var there := at + Vector2(float(how.get("off", 1500.0)), 0.0)
	var e := _ship(str(how.get("enemy", "fighter")), there, 1)
	_show(e, bool(how.get("seen_ship", true)))
	var place := there if bool(how.get("at_enemy", false)) else at
	for i in int(how.get("snubs", 3)):
		_minion(1, "fighter", place + Vector2(0.0, 40.0 * i), bool(how.get("seen_minions", true)))
	if bool(how.get("leader", false)):
		_minion(1, "corvette", place + Vector2(-40.0, 0.0), true)
	_step(part, 0.25)
	var n: int = _n(part, "hunt")
	_clear()
	return n


## The number `key` of team 0's moments of kind `kind`.
func _n(part: Variant, kind: String, key: String = "n") -> Variant:
	return part.results()[0][kind][key]


## Let `seconds` pass, the part looking every 15 ticks.
func _step(part: Variant, seconds: float) -> void:
	for i in int(round(seconds * 4.0)):
		world.time += 0.25
		world.tick_count += 15
		world.registry.rebuild_hashes()
		part.tick(world)


## Tell the part that an enemy pilot's blow killed `s`.
func _kill(part: Variant, s: Ship) -> void:
	var info := DamageInfo.new()
	info.source_team = 1 - s.team
	info.source_profile = PilotProfile.new("foe", 1 - s.team, 92, false)
	part.on_unit_killed(world, s, info)


## A turret of team 0 on a lane site (`lane`: one that stands from the start) or on an ore node (not `lane`), a new
## one where none stands; null with no such node.
func _turret(lane: bool) -> Turret:
	if lane:
		for tu: Turret in world.turrets:
			if tu.alive and tu.team == 0 and tu.node != null and MapLayout.is_lane_site_kind(tu.node.node_kind):
				return tu
	for n: ResourceNode in world.nodes:
		var slot := n.free_slot()
		if MapLayout.is_lane_site_kind(n.node_kind) == lane and slot >= 0:
			var t := world.spawn_turret(0, n, slot, "pd", true)
			_made.append(t)
			return t
	return null


## Put unit `u` away without a death's consequences.
func _retire(u: Variant) -> void:
	if u != null and is_instance_valid(u) and u is Unit and (u as Unit).alive:
		world.combat.kill_silently(u)


## Put everything the case made away and take its pilots out.
func _clear() -> void:
	for u: Variant in _made:
		if u != null and is_instance_valid(u) and u is Unit:
			_retire(u)
		elif u != null and is_instance_valid(u) and u is Node and not (u as Node).is_inside_tree():
			(u as Node).free()
	_made.clear()
	for p: PilotProfile in _crew:
		world.profiles.erase(p)
		world.pilot_ai.erase(p)
	_crew.clear()


## Like _eq(), for a time the part rounds to a tenth.
func _about(label: String, got: float, want: float) -> String:
	return "" if absf(got - want) <= 0.06 else " %s: %s, want %s;" % [label, str(got), str(want)]


## The reading "want x, got y" when `got` is not `want`, else "".
func _eq(label: String, got: Variant, want: Variant) -> String:
	var same: bool = typeof(got) == typeof(want) and got == want
	if (typeof(got) == TYPE_INT or typeof(got) == TYPE_FLOAT) and (typeof(want) == TYPE_INT or typeof(want) == TYPE_FLOAT):
		same = is_equal_approx(float(got), float(want))
	return "" if same else " %s: %s, want %s;" % [label, str(got), str(want)]

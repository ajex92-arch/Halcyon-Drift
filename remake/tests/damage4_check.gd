extends Node
## WHAT THIS IS: the check of the damage model's fourth build (rule variant damage_model "on"): pilot ships die by
## lost function. It prints "PASS name" or "FAIL name: what" for each case, then "damage4_check: N checks, K failures".
## HOW IT WORKS: it freezes the match, launches real ships and drives hits and ticks by hand. Both clocks (match time
## and tick count) go on as the world's do. New members are asked by get, call and load, so on a build without them it
## prints FAIL lines and still ends. N other than EXPECTED_CHECKS is a failure.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=damage4_check
## WHO USES IT: main.gd loads it for --test=damage4_check.

## One tick in seconds.
const DT := 1.0 / 60.0
## The directions a hit comes from, against the ship's nose.
const NOSE := 0.0
const TAIL := PI
const LEFT := -PI / 2.0
const RIGHT := PI / 2.0
## The count of cases: any other number at the end is a failure of the check itself.
const EXPECTED_CHECKS := 34
## Hits of 5.5 that kill a Fighter with the model on: from the nose, the tail, the left and all round in turn.
const FIGHTER_ON := [18, 20, 20, 23]
## The same with the model off (the hull number's rule).
const FIGHTER_OFF := [19, 19, 19, 20]
## Hits of 5.5 from behind that kill each small craft with the model on.
const BEHIND := {"scout": 14, "fighter": 20, "lance": 26, "bomber_light": 24, "bomber": 34, "bomber_heavy": 46}
## The cockpit's full health in units of 1/256 point: 480 thousandths of the hull row's points.
const COCKPIT_UNITS := {"scout": 8601, "fighter": 12288, "lance": 15974, "bomber_light": 14745, "bomber": 20889, "bomber_heavy": 28262}

## The running match (set by setup()).
var world: World
## How many cases were run.
var checks := 0
## How many went wrong.
var failures := 0
## The ship's home spot (set by setup()).
var _home := Vector2.ZERO


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what".
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("damage4_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage4_check: FAIL %s: %s" % [case_name, what])


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was: Variant = Game.variants.get("damage_model", null)
	_case("a1_fighter_on", _a1("on", FIGHTER_ON))
	_case("a1_fighter_off", _a1("off", FIGHTER_OFF))
	_case("a2_small_behind", _a2_behind())
	_case("a2_cockpit_units", _a2_units())
	_case("a3_picture_fighter", _a3("fighter", [NOSE, TAIL, LEFT, RIGHT], 23))
	_case("a3_picture_destroyer", _a3("destroyer", [NOSE, TAIL, LEFT, RIGHT], 40))
	_case("a4_hull_gear", _a4())
	_case("a7_crewed_all_out", _a7())
	_case("a8_one_part_hurt", _a8())
	_case("a18_others_hull_rule", _a18())
	_case("a19_parts_off", _a19())
	_case("a20_one_team", _a20())
	_case("a21_twice", _a21())
	_case("b3_tiny_hit", _b3_tiny())
	_case("b3_smallest_500", _b3_500())
	_case("b14_replay_parts", _b14())
	_case("follow_renews", _follow())
	_case("a5_one_breach", _a5())
	_case("a6_last_thousandth", _a6())
	_case("a9_two_openers", _a9(false))
	_case("a9_opener_dead", _a9(true))
	_case("a10_turret_most", _a10(false))
	_case("a10_bought", _a10(true))
	_case("a11_old_breach", _a11())
	_case("a12_bought_drained", _a12())
	_case("b9_opener_gone", _b9())
	_case("b10_turrets_apart", _b10())
	_case("b13_opener_size", _b13())
	_case("a14_crew_no_patient", _a14())
	_case("a15_emergency_repair", _a15())
	_case("a16_thin_goes_home", _a16())
	_case("a17_admiral_strength", _a17())
	_case("c1_shield_reads", _shield_reads())
	_read_cost()
	_read_digest()
	# Last: it ends the match.
	_case("b6_match_over", _b6())
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("damage4_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("damage4_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage4_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Launch a pilot ship of hull `hid` for `team` with the rule variant damage_model set to `mode` at the ship's making,
## standing at home facing east; null when none is made.
func _launch(hid: String, mode: String = "on", team: int = 1) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	if s == null:
		return null
	s.controller = null
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	return s


## Put ship `s` away without a death's consequences, so nothing looks at it again.
func _retire(s: Variant) -> void:
	if s != null and is_instance_valid(s) and (s as Ship).alive:
		(s as Ship).global_position = Vector2(-5000.0, -5000.0)
		world.combat.kill_silently(s)


## One hit of `dmg` damage and strength `strength` from direction `dir`, past the shields, through Combat.
func _shot(s: Unit, dir: float, dmg: float = 5.5, strength: float = 5.5, uid: int = 7, who: PilotProfile = null) -> float:
	var info := DamageInfo.new()
	info.kind = Rules.W_BOLT
	info.amount = dmg
	info.strength = strength
	info.pierce = 1.0
	info.source_uid = uid
	info.source_team = Rules.enemy_of(s.team)
	info.source_profile = who
	info.from_pos = s.global_position + Vector2.from_angle(s.rotation + dir) * 1000.0
	return world.combat.apply_damage(s, info)


## Hits of 5.5 from the directions `dirs` in turn until ship `s` is dead: how many it took (500 = it lives).
func _count(s: Ship, dirs: Array) -> int:
	var n := 0
	while s.alive and n < 500:
		_shot(s, float(dirs[n % dirs.size()]))
		n += 1
	return n


## `n` ticks of ship `s`'s own timers, both clocks going on (a dead ship has none, as in the world).
func _ticks(s: Ship, n: int) -> void:
	for i in n:
		world.time += DT
		world.tick_count += 1
		if s.alive:
			s._timers(DT)


## The ship function ShipMeter reads for `s` (-1 with no reading).
func _function(s: Ship) -> float:
	return float(ShipMeter.read(s).get("function", -1.0))


## The cockpit's row number of ship `s`, -1 for none.
func _cockpit(s: Ship) -> int:
	return -1 if s.parts == null else s.parts.index_of("cockpit")


## A point (ship frame) whose hit lands on armour section `sec`, Vector2.INF when none is found.
func _point(s: Ship, sec: int) -> Vector2:
	var r := s.hit_r if s.hit_r > 0.0 else s.radius
	var reach := s.spine_len * 0.5 + r
	var x := -reach
	while x <= reach:
		for side: float in [-1.0, 1.0]:
			for yy: float in [0.05, 0.3, 0.6, 0.9]:
				var p := Vector2(s.spine_off + x, side * yy * r)
				var got := s.armour.section_on_spine(p, s.spine_len, s.spine_off) if s.hit_r > 0.0 else s.armour.section_at(ArmourSections.from_spine(p, s.spine_len, s.spine_off))
				if got == sec:
					return p
		x += r / 8.0
	return Vector2.INF


## One hit on armour section `sec` of `s` through Combat, from attacker `uid` (`who`, of ship size `size`).
func _shot_section(s: Ship, sec: int, dmg: float, strength: float, uid: int = 7, who: PilotProfile = null, size: int = Rules.SIZE_SMALL) -> float:
	var info := DamageInfo.new()
	info.kind = Rules.W_BOLT
	info.amount = dmg
	info.strength = strength
	info.pierce = 1.0
	info.source_uid = uid
	info.source_profile = who
	info.source_size = size
	info.source_team = Rules.enemy_of(s.team)
	info.from_pos = s.global_position + _point(s, sec).rotated(s.rotation)
	info.impact = info.from_pos
	return world.combat.apply_damage(s, info)


## Knock every part of `s` out (offline, at `pct` percent of its health).
func _all_parts_out(s: Ship, pct: int) -> void:
	for i in s.parts.count():
		s.parts.hp[i] = int(s.parts.rows[i]["hp_max"]) * pct / 100
		s.parts.offline[i] = 1
		s.parts.since[i] = s.parts.tick_n


# --- cases -------------------------------------------------------------------------

## a1: how many hits of 5.5 kill a Fighter from each side, with the model `mode`.
func _a1(mode: String, want: Array) -> String:
	var got: Array = []
	for dirs: Array in [[NOSE], [TAIL], [LEFT], [NOSE, TAIL, LEFT, RIGHT]]:
		var s := _launch("fighter", mode)
		got.append(_count(s, dirs))
	print("damage4_check: INFO a1 %s [nose, tail, left, round]: %s" % [mode, str(got)])
	return "" if got == want else "took %s, want %s" % [str(got), str(want)]


## a2: how many hits of 5.5 from behind kill each small craft.
func _a2_behind() -> String:
	var got := {}
	var what := ""
	for hid: String in BEHIND:
		var s := _launch(hid)
		got[hid] = _count(s, [TAIL])
		if got[hid] != BEHIND[hid]:
			what += " %s took %d, want %d;" % [hid, got[hid], BEHIND[hid]]
	print("damage4_check: INFO a2 from behind: %s" % str(got))
	return what


## a2: each small craft's cockpit holds 480 thousandths of its hull row's points.
func _a2_units() -> String:
	var got := {}
	var what := ""
	for hid: String in COCKPIT_UNITS:
		var s := _launch(hid)
		var c := _cockpit(s)
		got[hid] = -1 if c < 0 else int(s.parts.rows[c]["hp_max"])
		if got[hid] != COCKPIT_UNITS[hid]:
			what += " %s %d, want %d;" % [hid, got[hid], COCKPIT_UNITS[hid]]
		_retire(s)
	print("damage4_check: INFO a2 cockpit units: %s" % str(got))
	return what


## a3: after every hit the hull is the picture of the meter, and it is above 0 while the ship lives.
func _a3(hid: String, dirs: Array, hits: int) -> String:
	var s := _launch(hid)
	var what := ""
	for n in hits:
		if not s.alive:
			break
		_shot(s, float(dirs[n % dirs.size()]))
		if s.alive:
			var f := _function(s)
			if not is_equal_approx(s.hull, s.hull_max * f) or s.hull <= 0.0:
				what = "after hit %d: hull %f, function %f of %f" % [n + 1, s.hull, f, s.hull_max]
				break
		elif s.hull != 0.0:
			what = "dead at hull %f" % s.hull
	_retire(s)
	return what


## a4: a hull with half as much again keeps its worth: half as many hits more, and the cockpit is what ends it.
func _a4() -> String:
	var s := _launch("fighter")
	s.hull_max *= 1.5
	s.hull = s.hull_max
	var parts := s.parts
	var c := _cockpit(s)
	var n := _count(s, [NOSE])
	var want := int(round(1.5 * float(FIGHTER_ON[0])))
	if absi(n - want) > 2:
		return "%d nose hits, want %d within 2" % [n, want]
	if c < 0 or parts.hp[c] != 0:
		return "%d nose hits, but the cockpit is not out" % n
	# Each hit takes two thirds as much off the cockpit (the damage is measured against the hull row's points).
	var lost: Array = []
	for times: float in [1.0, 1.5]:
		var f := _launch("fighter")
		f.hull_max *= times
		f.hull = f.hull_max
		var k := _cockpit(f)
		var before := -1 if k < 0 else f.parts.hp[k]
		for i in 10:
			_shot(f, NOSE)
		lost.append(-1 if k < 0 else before - f.parts.hp[k])
		_retire(f)
	if int(lost[0]) <= 0 or absf(float(lost[1]) * 1.5 - float(lost[0])) > float(lost[0]) * 0.03:
		return "ten hits take %d off the cockpit, %d with half as much hull again" % [lost[0], lost[1]]
	return ""


## a7: a corvette with its crew whole dies by the hit that blacks its last section while every part is out; a part that
## is climbing back counts as out.
func _a7() -> String:
	for pct: int in [0, 30]:
		var s := _launch("logistics")
		_all_parts_out(s, pct)
		var last := s.armour.count - 1
		for i in last:
			s.armour.a_hp[i] = 0
		s.armour.a_hp[last] = 1
		if not s.alive:
			return "dead before the hit"
		_shot_section(s, last, 10.0, 1000.0)
		if s.alive:
			var left := s.armour.a_hp[last]
			_retire(s)
			return "alive at parts %d%%, hull %f, the last section at %d" % [pct, s.hull, left]
	return ""


## a8: one part hurt, none out: the ship lives, and its hull shows less than whole.
func _a8() -> String:
	var s := _launch("logistics")
	s.parts.hp[0] = int(s.parts.rows[0]["hp_max"]) / 3
	_shot(s, TAIL)
	var what := ""
	if not s.alive:
		what = "dead"
	elif not (s.hull < s.hull_max and is_equal_approx(s.hull, s.hull_max * _function(s))):
		what = "hull %f of %f, function %f" % [s.hull, s.hull_max, _function(s)]
	_retire(s)
	return what


## a18 (control): the mothership, turrets, posts, bays, minions and derelicts keep the hull's rule with the model on.
func _a18() -> String:
	Game.variants["damage_model"] = "on"
	var n: ResourceNode = null
	for node: ResourceNode in world.nodes:
		if node.free_slot() >= 0:
			n = node
			break
	if n != null:
		world.spawn_turret(1, n, n.free_slot(), "pd", true)
	world.spawn_bay(1, _home + Vector2(600.0, 0.0))
	world.spawn_minion(1, "fighter", "mid", _home + Vector2(0.0, 600.0))
	world.spawn_derelict("top", "gunship", _home + Vector2(-800.0, 0.0))
	world.registry.rebuild_hashes()
	var seen := {}
	var what := ""
	for u: Unit in world.units.duplicate():
		if u.kind == Unit.K_SHIP or seen.has(u.kind) or u.team == 0:
			continue
		seen[u.kind] = true
		if u.get("by_function") == true:
			what += " %s goes by function;" % Unit.KIND_NAMES[u.kind]
		var before := u.hull
		var got := _shot(u, NOSE)
		if u.alive and not is_equal_approx(u.hull, maxf(0.0, before - got)):
			what += " %s hull %f after %f from %f;" % [Unit.KIND_NAMES[u.kind], u.hull, got, before]
	var names: Array = []
	for k: int in seen:
		names.append(Unit.KIND_NAMES[k])
	print("damage4_check: INFO a18 kinds: %s" % str(names))
	for k: int in [Unit.K_MOTHERSHIP, Unit.K_TURRET, Unit.K_BAY, Unit.K_MINION, Unit.K_MONSTER]:
		if not seen.has(k):
			what += " no %s was checked;" % Unit.KIND_NAMES[k]
	return what


## a19: with --parts=off and the model on, a Fighter dies by its hull (no cockpit), a Destroyer by its crew.
func _a19() -> String:
	var had := Game.options.has("parts")
	var was: Variant = Game.options.get("parts", null)
	Game.options["parts"] = "off"
	var what := ""
	var f := _launch("fighter")
	var n := _count(f, [NOSE])
	if f.get("by_function") == true or n != FIGHTER_OFF[0]:
		what += " Fighter took %d, want %d by its hull;" % [n, FIGHTER_OFF[0]]
	var d := _launch("destroyer")
	if d.parts != null or d.air_crew == null:
		what += " Destroyer has parts or no crew;"
	else:
		d.armour.a_hp[0] = 1
		_shot_section(d, 0, 10.0, 1000.0)
		d.air_crew.set_alive(1)
		_shot_section(d, 0, 10.0, 1000.0)
		if d.alive:
			what += " Destroyer alive with crew %d, hull %f;" % [d.air_crew.alive, d.hull]
	_retire(d)
	if had:
		Game.options["parts"] = was
	else:
		Game.options.erase("parts")
	return what


## a20: the model on for team 1 only: team 0's Fighter dies by its hull, team 1's by its cockpit.
func _a20() -> String:
	var had_given := Game.team_variants_given
	var own: Dictionary = Game.team_variants[1]
	Game.team_variants[1] = {"damage_model": "on"}
	Game.team_variants_given = true
	var zero := _launch("fighter", "off", 0)
	var one := _launch("fighter", "off", 1)
	var n0 := _count(zero, [NOSE])
	var n1 := _count(one, [NOSE])
	Game.team_variants[1] = own
	Game.team_variants_given = had_given
	return "" if n0 == FIGHTER_OFF[0] and n1 == FIGHTER_ON[0] else "team 0 took %d (want %d), team 1 took %d (want %d)" % [n0, FIGHTER_OFF[0], n1, FIGHTER_ON[0]]


## a21: the same 1,200 ticks of hits on a Destroyer twice: the same hull, crew, air, parts and the attacker's money.
func _a21() -> String:
	var got: Array = []
	for round_n in 2:
		var who := PilotProfile.new("A", 0, 90 + round_n, false)
		var s := _launch("destroyer")
		var trace: Array = []
		for t in 1200:
			if s.alive and t % 10 == 0:
				_shot(s, [NOSE, LEFT, LEFT, TAIL][(t / 10) % 4], 30.0, 30.0, 70, who)
			_ticks(s, 1)
			if t % 100 == 99:
				var crew := -1 if s.air_crew == null else s.air_crew.alive
				trace.append([snappedf(s.hull, 0.001), crew, s.alive, who.credits, who.earned])
		got.append(trace)
		var meter_off := s.alive and not is_equal_approx(s.hull, s.hull_max * _function(s))
		_retire(s)
		if meter_off:
			return "the hull is not the meter's after the ticks"
	print("damage4_check: INFO a21 [hull, crew, alive] at the end: %s" % str((got[0] as Array).back()))
	return "" if str(got[0]) == str(got[1]) else "differs: %s / %s" % [str(got[0]), str(got[1])]


## b3: a hit too small for one unit still takes one off the cockpit, and one thousandth off a breached corvette's crew.
func _b3_tiny() -> String:
	var what := ""
	var f := _launch("fighter")
	var c := _cockpit(f)
	var before := -1 if c < 0 else f.parts.hp[c]
	_shot(f, NOSE, 0.001, 0.001)
	if c < 0 or f.parts.hp[c] != before - 1:
		what += " cockpit %d after %d;" % [-1 if c < 0 else f.parts.hp[c], before]
	_retire(f)
	var s := _launch("logistics")
	s.armour.a_hp[0] = 1
	_shot_section(s, 0, 10.0, 1000.0)
	var crew := s.air_crew.alive
	_shot_section(s, 0, 0.001, 0.001)
	if not s.air_crew.is_open(0) or s.air_crew.alive >= crew:
		what += " corvette crew %d after %d;" % [s.air_crew.alive, crew]
	_retire(s)
	return what


## b3: 500 hits of the smallest damage in the game (3, a tail gun) kill a Fighter and a corvette.
func _b3_500() -> String:
	var what := ""
	for hid: String in ["fighter", "logistics"]:
		var s := _launch(hid)
		var n := 0
		while s.alive and n < 500:
			_shot(s, NOSE, 3.0, 3.0)
			n += 1
		print("damage4_check: INFO b3 %s died after %d hits of 3" % [hid, n])
		if s.alive:
			what += " %s alive at hull %f;" % [hid, s.hull]
		_retire(s)
	return what


## b14: --parts is a test option a replay gets back; with no --parts the header's word is as it was.
func _b14() -> String:
	var had := Game.options.has("parts")
	var was: Variant = Game.options.get("parts", null)
	Game.options.erase("parts")
	var without := OrderLog.opts_word()
	Game.options["parts"] = "off"
	var with_off := OrderLog.opts_word()
	var back := {}
	ReplayOptions._sim_options(back, with_off)
	if had:
		Game.options["parts"] = was
	else:
		Game.options.erase("parts")
	if without.contains("parts"):
		return "with no option the word is %s" % without
	return "" if with_off.split(",").has("parts:off") and str(back.get("parts", "")) == "off" else "the word is %s, read back %s" % [with_off, str(back)]


## The new members are reached by name and load(), so the check also runs, and says FAIL, on a game without them.
const LIFE_PATH := "res://scripts/entities/ship_life.gd"


## Have ship `s` work its hull out from what works now (nothing on a game without it).
func _refresh(s: Ship) -> void:
	if s.has_method("follow_meter"):
		s.call("follow_meter")


## The script that says who is owed for a ship's lost crew, or null on a game without it.
func _life() -> Script:
	return load(LIFE_PATH) if ResourceLoader.exists(LIFE_PATH) else null


## The pilots the death card's list names for a slow death of `s` with the killer `killer`.
func _listed(s: Ship, killer: PilotProfile) -> Array:
	var args: Array = [world, s, killer]
	if _life() != null:
		args.append(true)
	var got: Dictionary = (load("res://scripts/team/economy.gd") as Script).callv("_helpers", args)
	return got.keys()


## A pilot of team `team` who is in the match (no ship of their own).
func _pilot(pname: String, team: int) -> PilotProfile:
	var p := PilotProfile.new(pname, team, 40 + world.profiles.size(), false)
	world.profiles.append(p)
	return p


## Open section `sec` of `s` for attacker `uid` (`who`, null for a turret) by the crew's own call: its 5% goes.
func _open(s: Ship, sec: int, uid: int, who: PilotProfile) -> void:
	s.air_crew.open_breach(sec, uid, who)


## `n` thousandths of the crew die through section `sec` (credited to its opener), by a hit of that share of the hull.
func _inside(s: Ship, sec: int, share: float) -> void:
	s.air_crew.hit_inside(sec, s.hull_max * share, s.hull_max)


## Let the air out of `s` and run its ticks until it is dead or `limit` ticks have gone: the ticks it took.
func _drain_to_death(s: Ship, limit: int) -> int:
	s.air_crew.air = 0
	var n := 0
	while s.alive and n < limit:
		_ticks(s, 1)
		n += 1
	return n


## What each pilot of `list` has earned.
func _earned(list: Array) -> Array:
	var out: Array = []
	for p: PilotProfile in list:
		out.append(p.earned)
	return out


## a5: one breach left alone kills a corvette 7,500 ticks after it opened and a Battlecruiser 9,300; sealed at half
## crew the ship lives, and a crew put back aboard shows in the hull again.
func _a5() -> String:
	var what := ""
	for row: Array in [["logistics", 7500], ["battlecruiser", 9300]]:
		var s := _launch(row[0])
		_open(s, 0, 71, null)
		var n := 0
		while s.alive and n < 12000:
			_ticks(s, 1)
			n += 1
		if s.alive or absi(n - int(row[1])) > 2:
			what += " %s dead %s after %d ticks, want %d;" % [row[0], str(not s.alive), n, row[1]]
		_retire(s)
	var t := _launch("logistics")
	_open(t, 0, 71, null)
	t.air_crew.set_alive(t.air_crew.full / 2)
	t.air_crew.seal(0)
	_ticks(t, 20000)
	if not t.alive:
		what += " sealed at half crew: dead;"
	else:
		t.air_crew.set_alive(0)
		_refresh(t)
		var low := t.hull
		t.air_crew.set_alive(t.air_crew.full / 2)
		_refresh(t)
		if not (low == 0.0 and t.hull > 0.0):
			what += " crew back aboard: hull %f, was %f;" % [t.hull, low]
	_retire(t)
	return what


## a6: with one thousandth of the crew left the ship lives and shows 1%; the next tick of the drain kills it in that
## tick, and a dock key pressed in it docks nothing.
func _a6() -> String:
	var s := _launch("logistics")
	_open(s, 0, 71, null)
	s.air_crew.air = 0
	s.air_crew.set_alive(1)
	_refresh(s)
	if not s.alive or s.hull <= 0.0 or ShipMeter.pct(_function(s)) != 1:
		return "alive %s, hull %f, shows %d%%" % [str(s.alive), s.hull, ShipMeter.pct(_function(s))]
	var p := s.profile
	s.global_position = world.mothership(s.team).global_position
	world.time += DT
	world.tick_count += 1
	s.controls.dock = true
	s.sim_update(DT)
	if s.alive or s.air_crew.zero_tick != world.tick_count or p.state == "docked" or p.deaths != 1:
		return "alive %s, zero_tick %d at tick %d, pilot %s, deaths %d" % [str(s.alive), s.air_crew.zero_tick, world.tick_count, p.state, p.deaths]
	return ""


## a9: A opens a breach and kills a tenth of the crew inside, B opens another, the air goes: A is paid the kill (two
## thirds), B the assist (a third), also when A's own ship is gone; the list the death card asks names B.
func _a9(gone: bool) -> String:
	var a := _pilot("A", 0)
	var b := _pilot("B", 0)
	if gone:
		a.state = "dead"
		a.ship = null
	var s := _launch("battlecruiser")
	var victim := s.profile
	_open(s, 0, 71, a)
	_inside(s, 0, 0.1)
	_open(s, 1, 72, b)
	var listed := _listed(s, a)
	var n := _drain_to_death(s, 7000)
	var got := _earned([a, b])
	if s.alive or absi(n - 4800) > 3:
		return "dead %s after %d drain ticks, want 4800" % [str(not s.alive), n]
	if a.kills != 1 or a.assists != 0 or b.kills != 0 or b.assists != 1 or victim.deaths != 1:
		return "kills %d/%d, assists %d/%d, deaths %d" % [a.kills, b.kills, a.assists, b.assists, victim.deaths]
	if not (float(got[1]) > 0.0 and absf(float(got[0]) - 2.0 * float(got[1])) < 1.0):
		return "paid %s, want two thirds and a third" % str(got)
	return "" if listed == [b] else "the card's list: %d pilots" % listed.size()


## a10: a turret's breach cost the most crew: no kill, A and B half each; on a bought Destroyer too.
func _a10(bought: bool) -> String:
	var a := _pilot("A", 0)
	var b := _pilot("B", 0)
	var s := _launch("destroyer")
	if bought:
		s.profile.is_crew = true
	var victim := s.profile
	_open(s, 0, 80, null)
	_inside(s, 0, 0.2)
	_open(s, 1, 71, a)
	_open(s, 2, 72, b)
	_drain_to_death(s, 9000)
	var got := _earned([a, b])
	if s.alive:
		return "alive"
	if a.kills + b.kills != 0 or not (float(got[0]) > 0.0 and absf(float(got[0]) - float(got[1])) < 0.5):
		return "kills %d/%d, paid %s" % [a.kills, b.kills, str(got)]
	if not bought and (a.assists != 1 or b.assists != 1 or victim.deaths != 1):
		return "assists %d/%d, deaths %d" % [a.assists, b.assists, victim.deaths]
	return ""


## a11: A's breach is 60 seconds old and B lands the last hit: B the kill, A the assist.
func _a11() -> String:
	var a := _pilot("A", 0)
	var b := _pilot("B", 0)
	var s := _launch("battlecruiser")
	s.armour.a_hp[0] = 1
	_shot_section(s, 0, 10.0, 1000.0, 71, a)
	_ticks(s, 3600)
	s.air_crew.set_alive(1)
	_shot_section(s, 0, 30.0, 1000.0, 72, b)
	if s.alive or b.kills != 1 or a.assists != 1 or a.kills != 0 or not (a.earned > 0.0 and absf(b.earned - 2.0 * a.earned) < 1.0):
		return "alive %s, B kills %d, A assists %d, paid A %f, B %f" % [str(s.alive), b.kills, a.assists, a.earned, b.earned]
	return ""


## a12: a bought Destroyer drained: its small bounty goes to the pilot who breached it.
func _a12() -> String:
	var a := _pilot("A", 0)
	var s := _launch("destroyer")
	s.profile.is_crew = true
	var pay := s.bounty_value() * float(Rules.tune("kill_value_share", Rules.KILL_VALUE_SHARE)) * a.gear_stats().mul("bounty_pct") * a.income_mult
	_open(s, 0, 71, a)
	_drain_to_death(s, 9000)
	return "" if not s.alive and pay > 0.0 and is_equal_approx(a.earned, pay) else "alive %s, paid %f, want %f" % [str(s.alive), a.earned, pay]


## b9: a pilot who opened the biggest breach and left the match is passed over: the next one has the kill.
func _b9() -> String:
	var a := _pilot("A", 0)
	var b := _pilot("B", 0)
	var s := _launch("destroyer")
	_open(s, 0, 71, a)
	_inside(s, 0, 0.3)
	_open(s, 1, 72, b)
	world.profiles.erase(a)
	_drain_to_death(s, 9000)
	return "" if not s.alive and a.earned == 0.0 and a.kills == 0 and b.kills == 1 else "alive %s, A paid %f, B kills %d" % [str(s.alive), a.earned, b.kills]


## b10: two turrets stay two (their losses are not added), and equal pilots go to the one who opened first.
func _b10() -> String:
	var a := _pilot("A", 0)
	var b := _pilot("B", 0)
	var s := _launch("destroyer")
	_open(s, 0, 80, null)
	_open(s, 1, 81, null)
	_open(s, 2, 71, a)
	_inside(s, 2, 0.04)
	var life := _life()
	if life == null:
		_retire(s)
		return "nothing on this game says who is owed for the crew"
	var first: Variant = (life.call("credit", s) as Dictionary)["first"]
	_retire(s)
	var t := _launch("destroyer")
	_open(t, 1, 72, b)
	_open(t, 0, 71, a)
	var tie: Variant = (life.call("credit", t) as Dictionary)["first"]
	_retire(t)
	return "" if first == a and tie == b else "first of two turrets and A is %s, of B then A is %s" % ["A" if first == a else str(first), "B" if tie == b else str(tie)]


## b13: the size of the opener's ship is kept when the breach opens: a slow death's note says it.
func _b13() -> String:
	var a := _pilot("A", 0)
	var s := _launch("destroyer")
	s.armour.a_hp[0] = 1
	_shot_section(s, 0, 10.0, 1000.0, 71, a, Rules.SIZE_CAPITAL)
	var life := _life()
	if life == null:
		_retire(s)
		return "no note of a slow death on this game"
	var d := life.call("slow_note", s) as DamageInfo
	_retire(s)
	var slow: bool = d.get("slow") == true
	return "" if slow and d.source_profile == a and d.source_size == Rules.SIZE_CAPITAL and d.source == null else "slow %s, size %d, pilot %s" % [str(slow), d.source_size, str(d.source_profile == a)]


## a14: a corvette that lost only crew is no drone's patient and spends no kit; with a broken part both work.
func _a14() -> String:
	var c := _launch("support")
	var carrier := _launch("logistics")
	c.global_position = _home + Vector2(300.0, 0.0)
	world.registry.rebuild_hashes()
	c.air_crew.set_alive(c.air_crew.full / 2)
	_refresh(c)
	c.profile.inventory.resize(maxi(1, c.profile.inventory.size()))
	c.profile.inventory[0] = {"id": Items.KIT["id"], "count": 2}
	var d := world.spawn_repair_drone(carrier, carrier.team, carrier.global_position, RepairDrone.MODE_LOGISTICS)
	var picked: Unit = d._pick_target()
	d.lock_target(c)
	var still := d._target_still_good()
	var kits := c.profile.kit_count()
	ShipAbilities.use_repair_kit(c)
	var what := ""
	if picked == c or still or c.profile.kit_count() != kits or c.hull >= c.hull_max:
		what = "crew only: picked %s, still a patient %s, kits %d of %d;" % [str(picked == c), str(still), c.profile.kit_count(), kits]
	c.parts.hp[0] = 0
	c.parts.offline[0] = 1
	_refresh(c)
	picked = d._pick_target()
	still = d._target_still_good()
	ShipAbilities.use_repair_kit(c)
	if picked != c or not still or c.profile.kit_count() != kits - 1:
		what += " a broken part: picked %s, patient %s, kits %d of %d;" % [str(picked == c), str(still), c.profile.kit_count(), kits]
	world.combat.kill_silently(d)
	_retire(c)
	_retire(carrier)
	return what


## a15: Emergency Repair seals a corvette's one breach (within 130 of the ship's ticks: the cast's work is done in single
## ticks, ShipRepair.rush_tick()); a caster under 40% crew gets nothing for itself.
func _a15() -> String:
	var caster := _launch("logistics")
	var other := _launch("support")
	other.global_position = _home + Vector2(300.0, 0.0)
	world.registry.rebuild_hashes()
	_open(caster, 0, 71, null)
	_open(other, 0, 71, null)
	caster.air_crew.set_alive(caster.air_crew.full * 3 / 10)
	ShipAbilities.use_special(caster)
	for i in 130:
		for s: Ship in [other, caster]:
			s._timers(1.0 / 60.0)
	var what := "" if other.air_crew.open.is_empty() and caster.air_crew.open.size() == 1 else "breaches left: the other %d, the caster's own %d" % [other.air_crew.open.size(), caster.air_crew.open.size()]
	_retire(caster)
	_retire(other)
	return what


## a16: a retreating computer pilot near a repair bay goes home to dock when the crew is thin, and to the bay with a
## full crew and a dead engine.
func _a16() -> String:
	var s := _launch("support")
	var ms := world.mothership(s.team)
	var far := world.mothership(Rules.enemy_of(s.team)).global_position
	# On the middle lane, with the bay 600 further from home; a hit just now, so no recall takes over.
	s.global_position = ms.global_position.lerp(far, 0.3)
	var spot := s.global_position + (far - ms.global_position).normalized() * 600.0
	s.last_damage_time = world.time
	var bay := world.spawn_bay(s.team, spot)
	bay.state = "anchored"
	bay.global_position = spot
	if not world.map.in_open_lane(spot):
		return "the bay's spot %s is not in an open lane" % str(spot)
	# (The world is frozen, so the bay launches no drone of its own: a whole ship takes a bay only for a free one.)
	var drone := world.spawn_repair_drone(bay, s.team, spot, RepairDrone.MODE_BAY)
	bay.drones.append(drone)
	var brain := PilotAI.new(world, s.profile)
	brain.state = "retreat"
	world.registry.rebuild_hashes()
	s.air_crew.set_alive(s.air_crew.full / 2)
	_refresh(s)
	brain.goals.think_home(s, ms)
	var thin: Vector2 = brain.goal
	s.air_crew.set_alive(s.air_crew.full)
	s.parts.hp[s.parts.index_of("pod_l")] = 0
	s.parts.offline[s.parts.index_of("pod_l")] = 1
	_refresh(s)
	brain.goals.think_home(s, ms)
	var whole: Vector2 = brain.goal
	var what := ""
	if thin.distance_to(ms.global_position) > thin.distance_to(bay.global_position):
		what = "at half crew it flies to %s, the bay is at %s;" % [str(thin), str(bay.global_position)]
	if not whole.is_equal_approx(bay.global_position):
		what += " with a full crew it flies to %s, not the bay at %s;" % [str(whole), str(bay.global_position)]
	_retire(s)
	world.combat.kill_silently(drone)
	world.combat.kill_silently(bay)
	return what


## a17: the Admiral rates a Destroyer at half crew as one with half its hull.
func _a17() -> String:
	var s := _launch("destroyer")
	s.air_crew.set_alive(s.air_crew.full / 2)
	_refresh(s)
	var weights: Array = []
	weights.resize(16)
	weights.fill(1000)
	var got := AdmiralStrength.of_ships([s], s.team, weights)
	var want := AdmiralStrength.ship_strength("destroyer", 500, weights)
	_retire(s)
	return "" if got == want else "rated %d, want %d" % [got, want]


## b6: the match ends in a tick (the mothership falls) and a drained ship is behind it in the same tick: it is not
## killed, paid or counted.
func _b6() -> String:
	var a := _pilot("A", 0)
	var s := _launch("logistics")
	var victim := s.profile
	_open(s, 0, 71, a)
	s.air_crew.air = 0
	s.air_crew.set_alive(1)
	var ms := world.mothership(0)
	world.combat.kill(ms, DamageInfo.new())
	_ticks(s, 2)
	if world.winner < 0:
		return "the match did not end"
	return "" if s.alive and a.earned == 0.0 and victim.deaths == 0 else "alive %s, A paid %f, deaths %d" % [str(s.alive), a.earned, victim.deaths]


## c1: a hit the shield soaks whole reads no meter: under a beam for 60 ticks a shielded Destroyer adds only the
## readings it makes anyway, one every FOLLOW_TICKS (10 in 60).
func _shield_reads() -> String:
	var s := _launch("destroyer")
	var before := ShipMeter.reads
	_ticks(s, 60)
	var quiet := ShipMeter.reads - before
	var armour := Array(s.armour.a_hp)
	var through := 0.0
	before = ShipMeter.reads
	for i in 60:
		var info := DamageInfo.new()
		info.kind = Rules.W_BOLT
		info.amount = 1.0
		info.strength = 1.0
		info.source_uid = 71
		info.source_team = Rules.enemy_of(s.team)
		info.from_pos = s.global_position + Vector2.from_angle(s.rotation) * 1000.0
		through += world.combat.apply_damage(s, info)
		_ticks(s, 1)
	var under := ShipMeter.reads - before
	var held := through == 0.0 and Array(s.armour.a_hp) == armour
	_retire(s)
	if not held:
		return "the shield did not soak the beam whole (%f got through)" % through
	return "" if quiet == 10 and under == quiet else "%d readings in 60 quiet ticks, %d under the beam" % [quiet, under]


## Not a case: what 10,000 full readings of the meter take, for a small and a capital ship.
func _read_cost() -> void:
	for hid: String in ["fighter", "battlecruiser"]:
		var s := _launch(hid)
		var from := Time.get_ticks_usec()
		for i in 10000:
			ShipMeter.read(s)
		var us := float(Time.get_ticks_usec() - from)
		print("damage4_check: INFO 10,000 meter readings of a %s: %.0f ms, %.1f microseconds each" % [hid, us / 1000.0, us / 10000.0])
		_retire(s)


## Not a case: one fingerprint of the readings of every hull in 40 made-up states (parts hurt and out, sections
## black, crew thinned), to hold a change of ShipMeter.read()'s working against: equal before and after, to the last bit.
func _read_digest() -> void:
	var all: Array = []
	for hid: String in Ships.HULLS:
		var s := _launch(hid)
		if s == null or s.parts == null:
			continue
		for k in 40:
			for i in s.parts.count():
				var top := int((s.parts.rows[i] as Dictionary)["hp_max"])
				s.parts.hp[i] = (i * 977 + k * 613) * 131 % (top + 1)
				s.parts.offline[i] = 1 if (i + k) % 5 == 0 or k == 39 else 0
			for j in s.armour.count:
				s.armour.a_hp[j] = 0 if (j + k) % 3 == 0 or k == 39 else s.armour.a_max[j]
			if s.air_crew != null:
				s.air_crew.set_alive(s.air_crew.full * (k % 11) / 10)
			var r := ShipMeter.read(s, 1.0 - float(k % 4) / 10.0)
			all.append([hid, r["mobility"], r["firepower"], r["survival"], r["function"]])
		_retire(s)
	print("damage4_check: INFO meter digest over %d readings: %s" % [all.size(), var_to_bytes(all).hex_encode().md5_text()])


## follow: a part that climbs back shows in the hull within FOLLOW_TICKS ticks, with no hit.
func _follow() -> String:
	var s := _launch("destroyer")
	var i := s.parts.index_of("pod_l")
	s.parts.hp[i] = 0
	s.parts.offline[i] = 1
	_shot(s, NOSE)
	var low := s.hull
	s.parts.offline[i] = 0
	s.parts.hp[i] = int(s.parts.rows[i]["hp_max"])
	_ticks(s, 6)
	var what := "" if s.hull > low and is_equal_approx(s.hull, s.hull_max * _function(s)) else "hull %f, was %f, function %f" % [s.hull, low, _function(s)]
	_retire(s)
	return what

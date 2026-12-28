extends Node
## WHAT THIS IS: the check for --ai-set, the test option that sets the computer players' numbers from the command line,
## for both teams or for one. It prints one PASS or FAIL line a case, some REACHED lines and "ai_set_check: N checks, K failures".
## HOW IT WORKS: it freezes the match and reads the numbers where they act. The reader is loaded by its path, so this file
## parses on a game without it. Groups (--ai-case): "unit" (default, 33 checks) gives the reader its words itself; "cli" (4)
## reads what --ai-set=1:snub_turn=2.0;wing_skill=0.5 did; "bad" (1) is run with a bad option, so reaching it is the failure.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --all-ai --no-pilots --no-jungle --seed=7 --test=ai_set_check
## WHO USES IT: main.gd loads it for --test=ai_set_check; a check list may run it. Its match is thrown away.

## Where the reader lives (loaded by path: see above).
const LIB_PATH := "res://scripts/data/ai_set.gd"
## How many checks each group must make.
const EXPECTED := {"unit": 33, "cli": 4, "bad": 1}
## The computer's own skill as a wingman and as a crew, when nothing is set.
const NORMAL_SKILL := 0.77
## Where the two squadrons of a merge scene stand (open ground).
const MERGE_AT := Vector2(20000.0, 15000.0)
## The ten drift numbers' names.
const DRIFT_NAMES := ["snap_off_nose", "drift_stop_err", "drift_range", "drift_min_secs", "drift_max_secs", "drift_wait_secs", "drift_reserve", "drift_mid_skill", "drift_slow_gap", "drift_ahead_secs"]
## This check's own copy of the reader's table: name -> [lowest, highest, may one team be named].
const EXPECT_TABLE := {
	"snub_aim_error": [0.0, 0.5, true], "skiff_aim_error": [0.0, 0.5, true], "leader_aim_error": [0.0, 0.5, true],
	"snub_turn": [0.1, 10.0, true], "skiff_turn": [0.1, 10.0, true], "leader_turn": [0.1, 10.0, true],
	"snub_accel": [10.0, 2000.0, true], "skiff_accel": [10.0, 2000.0, true], "leader_accel": [10.0, 2000.0, true],
	"m_bolt_dmg": [0.0, 200.0, true], "m_torp_dmg": [0.0, 200.0, true], "m_cannon_dmg": [0.0, 200.0, true], "m_pd_dmg": [0.0, 200.0, true],
	"wing_skill": [0.0, 1.0, true], "crew_skill": [0.0, 1.0, true],
	"snap_off_nose": [0.0, 3.2, true], "drift_stop_err": [0.0, 3.2, true], "drift_range": [0.0, 5000.0, true],
	"drift_min_secs": [0.0, 5.0, true], "drift_max_secs": [0.0, 10.0, true], "drift_wait_secs": [0.0, 10.0, true],
	"drift_reserve": [0.0, 200.0, true], "drift_mid_skill": [0.0, 1.0, true], "drift_slow_gap": [0.0, 10.0, true],
	"drift_ahead_secs": [0.0, 3.0, true], "refit_price_share": [0.0, 300.0, false], "sendhome_share": [0.0, 1.0, true], "sendhome_limit_s": [0.0, 3600.0, true],
	"hurt_rule": [0.0, 1.0, true], "crew_seal_s": [0.0, 120.0, true], "post_guard": [0.0, 3.0, true],
	"wing_home_hull": [0.0, 0.95, true], "wing_chase": [0.1, 3.0, true],
}

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The reader's script, or null when the game has none.
var _lib: Script = null
## One launched Fighter of each team, with nobody at the controls.
var _me: Ship = null
var _foe: Ship = null
## What the last drift question saw (for a REACHED line).
var _drift_seen := ""


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run the group --ai-case names, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	if ResourceLoader.exists(LIB_PATH):
		_lib = load(LIB_PATH) as Script
	var group := str(Game.opt("ai-case", "unit"))
	if group == "unit":
		_check_unit()
	elif group == "cli":
		_check_cli()
	elif group == "bad":
		_expect(false, "B0 the match ran with a bad option", "the test was made, so nothing refused the option")
	if checks != int(EXPECTED.get(group, -1)):
		failures += 1
		print("ai_set_check: FAIL check count: %d checks in group %s" % [checks, group])
	print("ai_set_check: %d checks, %d failures" % [checks, failures])
	get_tree().quit()


## Count one check and print its line.
func _expect(ok: bool, label: String, detail: String = "") -> void:
	checks += 1
	if ok:
		print("ai_set_check: PASS %s" % label)
	else:
		failures += 1
		print("ai_set_check: FAIL %s: %s" % [label, detail])


## Give the reader `text`; returns its answer ("" when it took the words).
func _take(text: String) -> String:
	if _lib == null:
		return "no ai_set.gd"
	return str(_lib.call("take", text))


## The numbers the reader holds, as its own text ("?" without a reader).
func _said() -> String:
	if _lib == null:
		return "?"
	return str(_lib.call("describe"))


## Make the reader forget its numbers.
func _clear() -> void:
	if _lib != null:
		_lib.call("clear")


## True when every text of `texts` is refused and leaves nothing kept.
func _all_refused(texts: Array) -> Array:
	var bad := PackedStringArray()
	for t: String in texts:
		_clear()
		var why := _take(t)
		var kept := _said()
		if why == "" or kept != "none":
			bad.append("\"%s\" -> answer \"%s\", kept \"%s\"" % [t, why, kept])
	return [bad.is_empty(), "; ".join(bad)]


## The reader's word on the command line's words `args` ("?" without a reader).
func _words(args: Array) -> String:
	if _lib == null:
		return "?"
	return str(_lib.call("words_error", PackedStringArray(args)))


## The numbers of a new minion: turn, accel, aim error, then each gun's damage.
func _minion(team: int, type_id: String) -> Array:
	var m := world.spawn_minion(team, type_id, "mid", Vector2(MapLayout.CX, MapLayout.CY))
	var out: Array = [m.turn, m.accel, m.aim_error]
	for gun: WeaponMount in m.mounts:
		out.append(float(gun.def["dmg"]))
	m.alive = false
	return out


## The same list as _minion's, worked out from the game's own tables.
func _rows(type_id: String) -> Array:
	var row: Dictionary = Minions.TYPES[type_id]
	var out: Array = [float(row["turn"]), float(row["accel"]) * Minions.pace(type_id), float(row["aim_error"])]
	for wid: String in row["weapons"]:
		out.append(float(Weapons.WEAPONS[wid]["dmg"]))
	return out


## True when two lists of numbers are the same.
func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not is_equal_approx(float(a[i]), float(b[i])):
			return false
	return true


## A new pilot profile of team `team`, in the match's list.
func _profile(team: int) -> PilotProfile:
	var p := PilotProfile.new("ai-set", team, 20 + world.profiles.size(), false)
	p.hull_id = "fighter"
	p.role = "mid"
	world.profiles.append(p)
	return p


## The skill a new wingman brain of team `team` has.
func _wing_skill(team: int) -> float:
	return WingmanAI.new(world, _profile(team)).skill


## The skill a new crew brain of team `team` has.
func _crew_skill(team: int) -> float:
	return SquadronBrain.new(world, _profile(team)).skill


## The skill the old stand-in brain gives ship `s`; the ship is left with nobody at the controls.
func _standin_skill(s: Ship) -> float:
	var sq := Squad.new()
	sq.team = s.team
	var ai := Standin.attach(world, s, sq)
	var got: float = ai.skill
	world.teams[s.team].production.standins.erase(ai)
	s.controller = null
	return got


## Does a new brain drift with `_me` flying fast, away from `_foe` close behind its nose?
func _drifts() -> bool:
	var brain := PilotAI.new(world, _me.profile)
	brain._reset_after_launch()
	_me.global_position = Vector2(MapLayout.CX, MapLayout.CY)
	_me.rotation = 0.0
	_me.velocity = Vector2(0.9 * _me.f_max, 0.0)
	_me.energy.value = _me.energy.max_value
	_me.special_cd = 30.0
	_foe.global_position = _me.global_position + Vector2(-500.0, 0.0)
	_foe.visible_mask = 1 << _me.team
	brain.target = _foe
	brain.skill = 0.95
	var wanted := bool(brain.combat.call("_drift_wanted", _me, 1.0, true))
	_drift_seen = "a launched Fighter at speed %.0f with energy %.0f: drift wanted %s" % [_me.velocity.length(), _me.energy.value, str(wanted)]
	return wanted


## Team 0 back to an empty yard with no squadrons, the clock at 500.
func _reset() -> void:
	var ts: TeamState = world.teams[0]
	var prod := ts.production
	prod.items.clear()
	prod.repeat.clear()
	prod.capacity.reserved = 0
	prod._cap_blocked = false
	ts.research.clear()
	ts.building.clear()
	ts.drone_queue.clear()
	ts.treasury = 9000.0
	for id: int in world.squads.keys():
		if (world.squads[id] as Squad).team == 0:
			world.squads.erase(id)
	ts.defend_point = Vector2.INF
	ts.defend_until = 0.0
	ts.siege_lane = ""
	ts.siege_phase = ""
	Game.unlock_everything = false
	ts.admiral = "ai"
	world.time = 500.0


## A standard Admiral profile with the fleet layer on and the switches `on` on too, with no order delay.
func _prof(on: Array) -> AdmiralProfile:
	var p := AdmiralProfile.make("standard", 0)
	p.set_value("fleet_play", 1)
	p.set_value("fleet_order_delay_ticks", 0)
	for key: String in on:
		p.set_value(key, 1)
	return p


## A bought squadron of `count` Fighters of team 0 (null when the fleet has no room).
func _squad(count: int) -> Squad:
	var it: Dictionary = world.teams[0].production.spawn_now("fighter", count)
	if it.is_empty():
		return null
	return world.squads.get(int(it["squad"])) as Squad


## The ships of squadron `rec` die.
func _end(rec: Squad) -> void:
	if rec == null:
		return
	for uid: int in rec.member_uids:
		var s: Variant = world.by_uid.get(uid)
		if s != null and is_instance_valid(s):
			(s as Unit).alive = false


## Put every ship of `rec` at `at`, spread a little.
func _place(rec: Squad, at: Vector2) -> void:
	var i := 0
	for uid: int in rec.member_uids:
		var s: Variant = world.by_uid.get(uid)
		if s != null and is_instance_valid(s):
			(s as Ship).global_position = at + Vector2(float(i) * 60.0, 0.0)
		i += 1


## A merge scene: squadrons "a" and "b" of `na` and `nb` Fighters that stand together, and a fresh fleet with the merge
## and the send-home step on. No think has run. Empty when the squadrons could not be made.
func _scene(na: int, nb: int) -> Dictionary:
	_reset()
	var ai: AdmiralAI = world.admiral_ai[0]
	ai.lanes.view.prof.set_value("team_view", 1)
	ai.lanes.view.reset()
	var a := _squad(na)
	var b := _squad(nb)
	if a == null or b == null:
		_end(a)
		_end(b)
		return {}
	_place(a, MERGE_AT)
	_place(b, MERGE_AT + Vector2(500.0, 0.0))
	var react := AdmiralReactions.new(world, 0, ai.lanes, ai.field, _prof([]))
	var fleet := AdmiralFleet.new(world, 0, ai.lanes, react, _prof(["fleet_merge", "fleet_sendhome"]))
	fleet.replay_goal("bot")
	return {"a": a, "b": b, "fleet": fleet}


## One think of the scene's fleet at match second `at`.
func _think(sc: Dictionary, at: float) -> void:
	var fleet: AdmiralFleet = sc["fleet"]
	world.time = at
	fleet.view.refresh()
	fleet.think(world.teams[0])


## One merge think over squadrons of `na` and `nb` Fighters: [merged, marked to go home].
func _mg(na: int, nb: int) -> Array:
	var sc := _scene(na, nb)
	if sc.is_empty():
		return [false, false]
	_think(sc, 500.0)
	var fleet: AdmiralFleet = sc["fleet"]
	var out: Array = [int(fleet.counters.get("merge_orders", 0)) == 1, not (fleet.get("_merge_marks") as Dictionary).is_empty()]
	_end(sc["a"])
	_end(sc["b"])
	return out


## The fleet's own thinks merge two one-Fighter squadrons and send the host home; 100 seconds later: [the Retreat was
## sent, the host still counts as going home, it is still on the way-home list after one more think].
func _way_home() -> Array:
	var sc := _scene(1, 1)
	if sc.is_empty():
		return [false, false, false]
	var fleet: AdmiralFleet = sc["fleet"]
	var host: Squad = sc["a"]
	_think(sc, 500.0)
	_think(sc, 501.0)
	var sent := str(host.order.get("kind", "")) == OrderKinds.RETREAT
	world.time = 601.0
	var going := bool(fleet.call("_going_home", host))
	_think(sc, 601.0)
	var kept: bool = (fleet.get("_home") as Dictionary).has(host.id)
	_end(sc["a"])
	_end(sc["b"])
	return [sent, going, kept]


## The three merge scenes under the share `share`: [all merged, marked 1+1, marked 2+1, marked 2+2].
func _merges(share: String) -> Array:
	_take("sendhome_share=" + share)
	var r11 := _mg(1, 1)
	var r21 := _mg(2, 1)
	var r22 := _mg(2, 2)
	return [bool(r11[0]) and bool(r21[0]) and bool(r22[0]), r11[1], r21[1], r22[1]]


## The 33 cases that give the reader its words themselves.
func _check_unit() -> void:
	_check_normal()
	_check_reader()
	# The merge scenes run before the two ships are launched.
	_clear()
	_take("sendhome_limit_s=50")
	var short_limit := _way_home()
	_expect(short_limit == [true, false, false], "P8 a shorter send-home limit has run out", "sent, going, kept = %s" % str(short_limit))
	_clear()
	var p9 := _merges("0.3")
	_expect(p9 == [true, false, false, false], "P9 under a share below one third three merges mark nobody", "merged, marked 1+1 2+1 2+2 = %s" % str(p9))
	_clear()
	var p13 := _merges("0.4")
	_expect(p13 == [true, true, false, false], "P13 under a share above one third only 1+1 is marked", "merged, marked 1+1 2+1 2+2 = %s" % str(p13))
	_me = world.launch(_profile(0))
	_foe = world.launch(_profile(1))
	_me.controller = null
	_foe.controller = null
	_clear()
	_expect(_drifts(), "N4 the computer's Fighter drifts", _drift_seen)
	_clear()
	var n7a := _crew_skill(0)
	var n7b := _standin_skill(_me)
	_expect(is_equal_approx(n7a, NORMAL_SKILL) and is_equal_approx(n7b, NORMAL_SKILL), "N7 a crew and a stand-in have the normal skill", "crew %s, stand-in %s" % [n7a, n7b])
	_check_minions()
	_check_brains()
	_check_rest()


## The controls that need no ship: the game's own numbers with nothing set.
func _check_normal() -> void:
	_clear()
	var t0 := _minion(0, "fighter")
	var t1 := _minion(1, "fighter")
	_expect(_same(t0, _rows("fighter")) and _same(t1, _rows("fighter")), "N1 a Snub-Fighter of either team has its row's numbers", "%s %s" % [str(t0), str(t1)])
	_clear()
	var sk := _minion(0, "bomber")
	var ld := _minion(0, "corvette")
	_expect(_same(sk, _rows("bomber")) and _same(ld, _rows("corvette")), "N2 a Skiff and a Leader have their rows' numbers", "%s %s" % [str(sk), str(ld)])
	_clear()
	var ws := _wing_skill(0)
	_expect(is_equal_approx(ws, NORMAL_SKILL), "N3 a wingman has the normal skill", str(ws))
	_clear()
	var home := _way_home()
	_expect(home == [true, true, true], "N5 100 seconds after its merge a squadron is still going home", "sent, going, kept = %s" % str(home))
	_clear()
	var price := RtsHulls.refit_price("fighter", 3)
	_expect(price == RtsHulls.unit_price("fighter") * 3, "N6 a refit costs the full price", str(price))


## The reader's own cases: what it takes and what it refuses.
func _check_reader() -> void:
	_clear()
	var why := _take("wing_skill=0.5")
	_expect(why == "" and _said() == "0:wing_skill=0.5;1:wing_skill=0.5", "R1 a name with no team is both teams", "answer \"%s\", kept \"%s\"" % [why, _said()])
	_clear()
	why = _take("0:snub_turn=2.0")
	_expect(why == "" and _said().begins_with("0:snub_turn=") and not _said().contains("1:"), "R2 a team before a name is that team", "answer \"%s\", kept \"%s\"" % [why, _said()])
	var r := _all_refused(["snub_speed=1"])
	_expect(r[0], "R3 an unknown name is refused", str(r[1]))
	r = _all_refused(["snub_turn=99", "wing_skill=abc", "snub_turn=nan", "wing_skill=-1"])
	_expect(r[0], "R4 a bad value is refused", str(r[1]))
	r = _all_refused(["", "true", "wing_skill", "2:wing_skill=0.5", "wing_skill=0.5;", "wing_skill=0.5, snub_turn=2"])
	_expect(r[0], "R5 a bad form is refused", str(r[1]))
	r = _all_refused(["wing_skill=0.5;nope=1"])
	_expect(r[0], "R6 one bad part keeps nothing", str(r[1]))
	r = _all_refused(["0:refit_price_share=50", "refit_price_share=33.5", "post_guard=1.5", "post_guard=1", "1:post_guard=2"])
	_clear()
	var one := _take("post_guard=1")
	_expect(r[0] and one.contains("not built yet"), "R7 the refit share takes no team and whole percents only, post_guard 1 and 2 are not built",
		"%s; post_guard=1 -> \"%s\"" % [str(r[1]), one])
	_clear()
	var table: Dictionary = {}
	if _lib != null:
		table = _lib.get_script_constant_map().get("TABLE", {})
	var refused := PackedStringArray()
	for key: String in EXPECT_TABLE:
		for i in 2:
			why = _take("%s=%s" % [key, str(EXPECT_TABLE[key][i])])
			if why != "":
				refused.append(why)
	_expect(table == EXPECT_TABLE and refused.is_empty(), "R8 the table holds the 33 names and takes their bounds",
		"table of %d names, same %s, %d bounds refused" % [table.size(), str(table == EXPECT_TABLE), refused.size()])
	_clear()
	var w1 :=_words(["--ai-set", "--ai-set=wing_skill=0.5"])
	var w2 := _words(["--ai-set=wing_skill=0.5", "--ai-set"])
	var w3 := _words(["--ai-set=wing_skill=0.5", "--ai-set=wing_skill=0.7"])
	var w4 := _words(["--seed=7", "--ai-set=wing_skill=0.5", "--ai-sets"])
	_expect(_lib != null and w1 != "" and w2 != "" and w3 != "" and w4 == "", "R9 the option is given once", "\"%s\" \"%s\" \"%s\" \"%s\"" % [w1, w2, w3, w4])


## The cases that read a minion.
func _check_minions() -> void:
	_clear()
	_take("0:snub_turn=2.0;0:snub_accel=600;0:snub_aim_error=0.1;0:m_bolt_dmg=5")
	var m := _minion(0, "fighter")
	_expect(_same(m, [2.0, 600.0 * Minions.pace("fighter"), 0.1, 5.0]), "P1 a team 0 Snub-Fighter has the set numbers", str(m))
	print("ai_set_check: REACHED P1 a team 0 Snub-Fighter was spawned: turn, accel, aim error, gun damage %s" % str(m))
	var other := _minion(1, "fighter")
	_expect(_same(other, _rows("fighter")), "P2 the other team's Snub-Fighter keeps its row's numbers", str(other))
	var table_dmg := float(Weapons.WEAPONS["m_bolt"]["dmg"])
	_expect(is_equal_approx(table_dmg, 12.0), "P4 the weapons table is not written", str(table_dmg))
	_clear()
	_take("skiff_turn=2.5;leader_accel=300;m_torp_dmg=10;m_cannon_dmg=9")
	var sk := _minion(0, "bomber")
	var ld := _minion(0, "corvette")
	var pd := float(Weapons.WEAPONS["m_pd"]["dmg"])
	var p3 := is_equal_approx(float(sk[0]), 2.5) and is_equal_approx(float(sk[3]), 10.0) and is_equal_approx(float(ld[1]), 300.0 * Minions.pace("corvette")) and is_equal_approx(float(ld[3]), 9.0) and is_equal_approx(float(ld[4]), pd)
	_expect(p3, "P3 a Skiff and a Leader have the set numbers", "%s %s" % [str(sk), str(ld)])
	print("ai_set_check: REACHED P3 a Skiff and a Patrol Leader were spawned: %s and %s" % [str(sk), str(ld)])


## The cases that read a brain.
func _check_brains() -> void:
	_clear()
	_take("0:wing_skill=0.5")
	var w0 := _wing_skill(0)
	var w1 := _wing_skill(1)
	_expect(is_equal_approx(w0, 0.5) and is_equal_approx(w1, NORMAL_SKILL), "P5 a team 0 wingman has the set skill", "team 0 %s, team 1 %s" % [w0, w1])
	print("ai_set_check: REACHED P5 a wingman brain of each team was made: skill %s and %s" % [w0, w1])
	var other := PackedStringArray()
	for n: String in DRIFT_NAMES:
		_clear()
		_take(n + "=0.5")
		var v: Variant = PilotAI.new(world, _me.profile).combat.get(n)
		if v == null or not is_equal_approx(float(v), 0.5):
			other.append("%s=%s" % [n, str(v)])
	_expect(other.is_empty(), "P6 every drift number reaches a new brain", "; ".join(other))
	_clear()
	_take("drift_reserve=200")
	_expect(not _drifts(), "P7 a drift reserve above the battery stops the drift", _drift_seen)
	print("ai_set_check: REACHED P7 %s" % _drift_seen)


## The cases of the refit share, the crews, the next match and the header.
func _check_rest() -> void:
	_clear()
	_take("refit_price_share=50")
	var price := RtsHulls.refit_price("fighter", 3)
	@warning_ignore("integer_division")
	var half := RtsHulls.unit_price("fighter") * 3 * 50 / 100
	_expect(price == half, "P10 a refit costs the set share", "%d, expected %d" % [price, half])
	_clear()
	_take("0:crew_skill=0.5")
	var c0 := _crew_skill(0)
	var c1 := _crew_skill(1)
	_expect(is_equal_approx(c0, 0.5) and is_equal_approx(c1, NORMAL_SKILL), "P11 a team 0 crew has the set skill", "team 0 %s, team 1 %s" % [c0, c1])
	_clear()
	_take("0:crew_skill=0.5")
	var s0 := _standin_skill(_me)
	var s1 := _standin_skill(_foe)
	_expect(is_equal_approx(s0, 0.5) and is_equal_approx(s1, NORMAL_SKILL), "P12 a team 0 stand-in has the set skill", "team 0 %s, team 1 %s" % [s0, s1])
	_clear()
	_take("wing_skill=0.5")
	Game.options["ai-set"] = "wing_skill=0.5"
	if Game.has_method("ai_set_new_match"):
		Game.call("ai_set_new_match")
	var still: bool = Game.options.has("ai-set")
	var kept := _said()
	var skill := _wing_skill(0)
	Game.options.erase("ai-set")
	_expect(not still and kept == "none" and is_equal_approx(skill, NORMAL_SKILL), "P14 the next match drops the option", "option there %s, kept \"%s\", skill %s" % [str(still), kept, skill])
	_clear()
	_take("leader_turn=1.5;skiff_accel=250;skiff_aim_error=0.2;leader_aim_error=0.3;m_pd_dmg=7")
	var ld := _minion(0, "corvette")
	var sk := _minion(0, "bomber")
	var p15 := is_equal_approx(float(ld[0]), 1.5) and is_equal_approx(float(ld[2]), 0.3) and is_equal_approx(float(ld[4]), 7.0) and is_equal_approx(float(sk[1]), 250.0 * Minions.pace("bomber")) and is_equal_approx(float(sk[2]), 0.2)
	_expect(p15, "P15 the other minion numbers are set too", "%s %s" % [str(ld), str(sk)])
	_clear()
	Game.options["ai-set"] = "wing_skill=0.5"
	var word := OrderLog.opts_word()
	Game.options.erase("ai-set")
	_expect(word.contains("ai-set:wing_skill=0.5"), "H1 the recording's header names the option", word)
	_clear()
	var last := _wing_skill(0)
	_expect(is_equal_approx(last, NORMAL_SKILL), "Z1 cleared, a wingman has the normal skill again", str(last))


## What --ai-set=1:snub_turn=2.0;wing_skill=0.5 did.
func _check_cli() -> void:
	var one := _minion(1, "fighter")
	_expect(is_equal_approx(float(one[0]), 2.0), "C1 team 1's Snub-Fighter turns as set", str(one))
	var zero := _minion(0, "fighter")
	_expect(_same(zero, _rows("fighter")), "C2 team 0's Snub-Fighter keeps its row's numbers", str(zero))
	var w0 := _wing_skill(0)
	var w1 := _wing_skill(1)
	_expect(is_equal_approx(w0, 0.5) and is_equal_approx(w1, 0.5), "C3 both teams' wingmen have the set skill", "team 0 %s, team 1 %s" % [w0, w1])
	var word := OrderLog.opts_word()
	_expect(word.contains("ai-set:1:snub_turn=2.0;wing_skill=0.5"), "C4 the recording's header names the command line's words", word)

extends Node
## WHAT THIS IS: the check of the tuned number "turret_hull", a multiplier on the full hull of both turret types
## (Turret.full_hull()). A turret rebuilt under node_persist mends the data's points a second whatever the number.
## The turrets' hull and mend are read from TurretData.TURRETS; case 8 alone writes the numbers the game ships with.
##
## HOW IT WORKS: it has two forms, by the command line.
## Without --tune=turret_hull, setup() waits for a few ticks of a quiet match (no AI pilots, no admiral, no jungle) and
## then walks the cases: it builds turrets on free node slots, takes each one out of the match once it has been
## measured, and steps a building turret's own update and the node_persist repair tick itself. Case 1: without the
## number the hulls are the data's, those standing at the start too, with and without Platform Armor. Case 2: the number
## multiplies them. Case 3: a turret under construction starts at 30%; one destroyed and rebuilt in the game's own way
## reads 30% until node_persist has seen it, then half, and mends the same points a second whatever the number. Case 4:
## research finished under a standing turret keeps its share of the new maximum. Case 5: a hit takes what it says, and
## the post and the repair bay do not read the number. Case 6: the launch option --tune's reader. Case 8: the data's
## hull and mend are the chosen ones. Case 9: a recording whose opening differs is refused, and the sentence about
## another version of the game is given only for a recording of another build with as many units and nothing else
## different. Case 10: what a window does with a refused recording (the pause, the words, and a live match after it).
## With --tune=turret_hull:<number>, case 7 alone runs, in the first tick of the match: the turrets standing at the start
## have the multiplied hull and the posts, motherships and repair bays do not.
## It prints a FAIL line for every check that does not hold, each starting with its case number, then
## "turret_hull_check: N failures (M checks)" ("turret_hull_check: tuned <number>: N failures (M checks)" for case 7).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=turret_hull_check
##   the same with --tune=turret_hull:2 after "--" (and with :3)
##
## WHO USES IT: main.gd loads it for --test=turret_hull_check (it calls setup()); the lead's run_checks list, which has
## the three launches as rows of their own (turret_hull, turret_hull_t2, turret_hull_t3): a second reader of the number
## in the mothership shows only in the last two.

## The name of the tuned number.
const NAME := "turret_hull"
## One match tick in seconds.
const DT := 1.0 / 60.0
## The numbers the game ships with. The other cases read the data; case 8 alone holds it to these, so that a mistyped
## number fails. A change of them on purpose changes this line too.
const PINNED := {"pd": {"hull": 3750.0, "mend": 25.0}, "torp": {"hull": 4500.0, "mend": 30.0}}

## The match.
var world: World
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


## Count one check; print a FAIL line (starting with the case number in `what`) when it does not hold.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
		print("turret_hull_check: FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## Check that `got` is `want` hull points, to `slack`.
func _points(what: String, got: float, want: float, slack: float = 0.01) -> void:
	_check(what, absf(got - want) < slack, "%.3f, want %.3f" % [got, want])


## Set the tuned number to `v`, or take it away when `v` is 0.
func _tuned(v: float) -> void:
	if v == 0.0:
		Game.tunables.erase(NAME)
	else:
		Game.tunables[NAME] = v


## The data's full hull of a turret of type `type`, a new one and one bought back alike.
func _h(type: String) -> float:
	return float(TurretData.TURRETS[type]["hull"])


## The data's points a second a rebuilt one mends (1 on data without the field, so that such a build fails and ends).
func _m(type: String) -> float:
	return float(TurretData.TURRETS[type].get("mend", 1.0))


## The first ore node with a free turret slot: [node, slot].
func _free_slot() -> Array:
	for n: ResourceNode in world.nodes:
		for i in n.slots.size():
			if n.slots[i] == null:
				return [n, i]
	return []


## Build a turret of type `type` for team 0 on a free slot.
func _turret(type: String, instant: bool = true) -> Turret:
	var at := _free_slot()
	return world.spawn_turret(0, at[0], int(at[1]), type, instant)


## Take a measured turret out of the match and free its slot.
func _gone(t: Turret) -> void:
	t.alive = false
	if t.node.slots[t.slot] == t:
		t.node.slots[t.slot] = null


## The full hull of a turret of type `type` built now.
func _built(type: String) -> float:
	var t := _turret(type)
	var out := t.hull_max
	_check("%s built at once is whole" % type, t.hull == t.hull_max, "%.3f of %.3f" % [t.hull, t.hull_max])
	_gone(t)
	return out


## Finish the research `id` for team 0 the way TeamTech does.
func _research(id: String) -> void:
	world.teams[0].apply_effect(Tech.TECHS[id]["effect"])
	world.on_research_done(0, id)


## One hit of `amount` on `u` from the enemy's mothership; how much hull and shield it took.
func _hit(u: Unit, amount: float = 100.0) -> float:
	var before := u.hull + u.shield_total()
	var from := u.global_position + Vector2(0.0, -400.0)
	world.combat.apply_damage(u, DamageInfo.from_unit(world.mothership(1), amount, Rules.W_PURE, from))
	return before - (u.hull + u.shield_total())


## The turrets, posts and motherships standing now and a repair bay launched now, in case `label`: every turret is a
## whole PD turret of the data's hull x `v`; the others are what they are without the number.
func _standing(label: String, v: float) -> void:
	var turrets := 0
	var wrong: Array = []
	for t: Turret in world.turrets:
		if not t.alive:
			continue
		turrets += 1
		if t.ttype != "pd" or absf(t.hull_max - _h("pd") * v) > 0.01 or t.hull != t.hull_max:
			wrong.append("%.0f of %.0f" % [t.hull, t.hull_max])
	_check("%s the lane turrets stand at the start" % label, turrets >= 6, "%d" % turrets)
	_check("%s every turret standing at the start has %.0f" % [label, _h("pd") * v], wrong.is_empty(), "%d of %d do not, the first: %s" % [wrong.size(), turrets, str(wrong.slice(0, 1))])
	_check("%s six posts stand" % label, world.posts.size() == 6, "%d" % world.posts.size())
	for p: DefensePost in world.posts:
		_points("%s a standing post has its own 2,500" % label, p.hull_max, 2500.0)
	for team in 2:
		_points("%s a mothership has its own hull" % label, world.mothership(team).hull_max, 20800.0)
	var bay: RepairBay = world.spawn_bay(0, world.mothership(0).global_position + Vector2(-2000.0, 0.0))
	_points("%s a repair bay has its own hull" % label, bay.hull_max, 600.0)


## Case 7: the match was started with --tune=turret_hull:`v`; nothing here writes the number.
func _case_7(v: float) -> void:
	_standing("7", v)
	_points("7 a PD turret built in this match", _built("pd"), _h("pd") * v)
	_points("7 a torpedo turret built in this match", _built("torp"), _h("torp") * v)


## Case 1: without the number the hulls are the data's (control: a default of 2.0 would turn it red).
func _case_1() -> void:
	_tuned(0.0)
	var ts: TeamState = world.teams[0]
	_standing("1", 1.0)
	_points("1 PD turret without the number", _built("pd"), _h("pd"))
	_points("1 torpedo turret without the number", _built("torp"), _h("torp"))
	_research("platformArmor1")
	_points("1 PD turret, Platform Armor 1", _built("pd"), _h("pd") * 1.25)
	_research("platformArmor2")
	_points("1 PD turret, both Platform Armors", _built("pd"), _h("pd") * 1.5)
	ts.turret_armor = 0.0


## Case 2: the number multiplies the full hull of both types.
func _case_2() -> void:
	_tuned(2.0)
	_points("2 PD turret at 2.0", _built("pd"), _h("pd") * 2.0)
	_points("2 torpedo turret at 2.0", _built("torp"), _h("torp") * 2.0)
	_tuned(1.5)
	_points("2 PD turret at 1.5", _built("pd"), _h("pd") * 1.5)
	_points("2 torpedo turret at 1.5", _built("torp"), _h("torp") * 1.5)
	_tuned(0.0)


## Case 3, first part: at 2.0 a standing lane turret is destroyed by a hit and rebuilt by the admiral's order. It reads
## 30 of 100 until node_persist's tick has seen it, then half of the same full hull, and from there is whole after the
## time the mend's points need.
func _rebuilt_by_the_game(persist: Object) -> void:
	var ms := world.mothership(0)
	var old: Turret = null
	for t: Turret in world.turrets:
		if t.alive and t.team == 0 and (old == null or t.global_position.distance_to(ms.global_position) < old.global_position.distance_to(ms.global_position)):
			old = t
	var n := old.node
	var slot := old.slot
	_hit(old, 1000000.0)
	_check("3 setup: the turret is destroyed", not old.alive and n.slots[slot] == null)
	n.rebuild_lock_until = 0.0
	world.teams[0].treasury = 5000.0
	var said: String = world.command.build_turret(0, n.node_id, "pd")
	var again := n.slots[slot] as Turret
	_check("3 setup: the admiral's order rebuilds it", said == "" and again != null, said)
	if again == null:
		return
	_points("3 it reads 30 of 100 until node_persist has seen it", again.hull, _h("pd") * 2.0 * 0.3)
	await get_tree().physics_frame
	var full := _h("pd") * 2.0
	_points("3 a rebuilt turret has the full hull of a new one", again.hull_max, full)
	_points("3 then half", again.hull, full * 0.5, 1.0)
	var secs := full * 0.5 / _m("pd")
	var ticks := int(round(secs * 60.0))
	for i in range(1, ticks + 1):
		again.sim_update(DT)
		persist.call("tick", DT)
		if i == int(ticks / 2.0):
			_points("3 after half of %.0f s it has three quarters" % secs, again.hull, full * 0.75, 1.0)
		elif i == ticks - 60:
			_check("3 it is not whole a second before %.0f s" % secs, again.hull < full - 1.0, "%.3f" % again.hull)
	_points("3 and it is whole after %.0f s" % secs, again.hull, full)
	_check("3 and built", again.is_built())
	_gone(again)


## Case 3, second part: a turret of type `type` lost and built again (at once, so that only the mend moves its hull),
## the number at `v`, or with no number at all when `v` is 0. What it gains in its first second of mending must be
## `want`; it must be whole after the time `want` points a second need from half, and not a second before.
func _mends(persist: Object, v: float, want: float, type: String = "pd") -> void:
	_tuned(v)
	var at := "without the number" if v == 0.0 else "at %.1f" % v
	if type != "pd":
		at += " (%s)" % type
	var lost := _turret(type)
	persist.call("_on_turret_destroyed", lost, 1)
	_gone(lost)
	var again := _turret(type)
	persist.call("tick", DT)
	_points("3 %s it starts again at half" % at, again.hull, again.hull_max * 0.5)
	var start := again.hull
	var secs := again.hull_max * 0.5 / want
	var ticks := int(round(secs * 60.0))
	for i in range(1, ticks + 1):
		persist.call("tick", DT)
		if i == 60:
			_points("3 %s it mends %.2f points a second" % [at, want], again.hull - start, want)
		elif i == ticks - 60:
			_check("3 %s it is not whole a second before %.0f s" % [at, secs], again.hull < again.hull_max - 1.0, "%.3f" % again.hull)
	_points("3 %s it is whole after %.0f s" % [at, secs], again.hull, again.hull_max)
	_gone(again)


## Case 3: construction and rebuilding with the number.
func _case_3() -> void:
	_tuned(2.0)
	var t := _turret("pd", false)
	_points("3 a new turret starts at 30 of 100", t.hull, _h("pd") * 2.0 * 0.3)
	var ticks := 0
	while t.build_left > 0.0 and ticks < 3000:
		t.sim_update(DT)
		ticks += 1
	_check("3 the build takes its 25 s", ticks == 1500 or ticks == 1501, "%d ticks" % ticks)
	_points("3 and it is whole at the end of them", t.hull, _h("pd") * 2.0)
	_gone(t)
	var persist: Object = world.features.get("node_persist")
	_check("3 setup: the match has node_persist", persist != null)
	if persist == null:
		_tuned(0.0)
		return
	await _rebuilt_by_the_game(persist)
	_mends(persist, 0.0, _m("pd"))
	_mends(persist, 1.0, _m("pd"))
	_mends(persist, 2.0, _m("pd"))
	_mends(persist, 3.0, _m("pd"))
	_mends(persist, 2.0, _m("torp"), "torp")
	_research("platformArmor1")
	_mends(persist, 2.0, _m("pd") * 1.25)
	world.teams[0].turret_armor = 0.0
	_tuned(0.0)


## Case 4: at 2.0 Platform Armor 1, finished while one turret stands at half and one at 40 of 100, gives both a quarter
## more full hull and leaves each its share.
func _case_4() -> void:
	_tuned(2.0)
	var half := _turret("pd")
	var low := _turret("pd")
	half.hull = half.hull_max * 0.5
	low.hull = low.hull_max * 0.4
	_research("platformArmor1")
	_points("4 the standing turret's new maximum", half.hull_max, _h("pd") * 2.5)
	_points("4 and it is still at half", half.hull, _h("pd") * 1.25)
	_points("4 the other one's new maximum", low.hull_max, _h("pd") * 2.5)
	_points("4 and it is still at 40 of 100", low.hull, _h("pd"))
	_gone(half)
	_gone(low)
	world.teams[0].turret_armor = 0.0
	_tuned(0.0)


## The full hull and what a hit of 100 takes, of a post and a repair bay made now.
func _others() -> Array:
	var post: DefensePost = world.spawn_post(world.defense_posts.site_of(0, "top"), true)
	var bay: RepairBay = world.spawn_bay(0, world.mothership(0).global_position + Vector2(2000.0, 0.0))
	return [post.hull_max, _hit(post), bay.hull_max, _hit(bay)]


## Case 5: at 2.0 a hit of 100 takes 100 points off a turret, and a post and a repair bay made now are as without the
## number (controls: another reader of the number in them would turn them red). The mothership's check cannot fail: the
## mothership was made before the number is written here. Only case 7, a launch with --tune, covers it.
func _case_5() -> void:
	_tuned(0.0)
	var plain := _others()
	var ms := world.mothership(0)
	var ms_max := ms.hull_max
	_tuned(2.0)
	var t := _turret("pd")
	_points("5 one hit of 100 takes 100 points", _hit(t), 100.0)
	_points("5 and leaves the rest", t.hull, _h("pd") * 2.0 - 100.0)
	_gone(t)
	var tuned := _others()
	_points("5 the post's full hull is as without the number", tuned[0], plain[0])
	_points("5 a hit on the post takes what it took without", tuned[1], plain[1])
	_points("5 the repair bay's full hull is as without the number", tuned[2], plain[2])
	_points("5 a hit on the repair bay takes what it took without", tuned[3], plain[3])
	world.on_research_done(0, "platformArmor1")
	_points("5 the mothership's full hull is as without the number", ms.hull_max, ms_max)
	_tuned(0.0)


## Case 6: the launch option --tune reads the name and refuses 0 and less; the tunable list has it.
func _case_6() -> void:
	var good: Dictionary = Game.read_tune_pairs("turret_hull:2")
	_check("6 turret_hull:2 is read", good["error"] == "" and good["pairs"] == {"turret_hull": 2.0}, str(good))
	for text: String in ["turret_hull:0", "turret_hull:-1"]:
		var r: Dictionary = Game.read_tune_pairs(text)
		_check("6 %s is refused as out of range" % text, r["pairs"].is_empty() and str(r["error"]).contains("out of range"), str(r))
	var word: Dictionary = Game.read_tune_pairs("turret_hull:x")
	_check("6 turret_hull:x is refused as no number", word["pairs"].is_empty() and str(word["error"]).contains("not a name:number pair"), str(word))
	_check("6 Rules.TUNABLES lists the name", Rules.TUNABLES.has(NAME))


## Case 8: the data holds the chosen numbers, and a turret built in the game has that hull. A rebuilt turret has the same
## full hull (case 3) and mends the data's points (case 3).
func _case_8() -> void:
	_tuned(0.0)
	for type: String in PINNED:
		_points("8 the data's hull of a %s turret" % type, _h(type), float(PINNED[type]["hull"]))
		_points("8 the data's mend of a %s turret" % type, _m(type), float(PINNED[type]["mend"]))
		_points("8 a %s turret built in this match" % type, _built(type), float(PINNED[type]["hull"]))


## Case 9: three made-up recording headers, each this run's own with one opening changed. From another build with as
## many units (as after this change of the hull): refused, with the sentence about another version. From this build, or
## with another number of units: refused without that cause.
func _case_9() -> void:
	const SENTENCE := "This recording was made with another version of the game and cannot be played."
	var player := ReplayPlayer.new()
	var live: String = OrderLog.make_header(world)
	var head: Dictionary = player._head_of(live)
	var fp := str(head.get("fp0", ""))
	var units := int(fp.get_slice(",", 0))
	var build := str(head.get("build", BuildId.UNKNOWN))
	_check("9 setup: this run's header names its opening", units > 0, fp)
	for row: Array in [["another build", units, "made-up-build", true], ["this build", units, build, false], ["another number of units", units + 1, "made-up-build", false]]:
		var logged := head.duplicate()
		logged["fp0"] = "%d,00000000" % int(row[1])
		logged["build"] = row[2]
		player.data = {"header": live, "head": logged, "version": 2}
		var plays := player.check_header(world)
		var said := str(player.get("refusal"))
		_check("9 an opening that differs, %s: the recording is refused" % row[0], not plays)
		_check("9 an opening that differs, %s: the sentence is %s" % [row[0], "given" if row[3] else "not given"], (said == SENTENCE) == bool(row[3]), said)
	# Another build and as many units, but the seed differs too: the general sentence, which names both.
	var other := head.duplicate()
	other["fp0"] = "%d,00000000" % units
	other["build"] = "made-up-build"
	other["seed"] = "999999"
	player.data = {"header": live, "head": other, "version": 2}
	player.check_header(world)
	var words := str(player.get("refusal"))
	_check("9 an opening and a seed that differ: the general sentence", words == "This recording cannot be played (header mismatch: seed, fp0).", words)


## A second match with a person in the Admiral's seat and a computer Admiral against them, stepped by the check.
func _admiral_world() -> World:
	var options := Game.options.duplicate()
	for key: String in ["all-ai", "no-admiral-ai"]:
		Game.options.erase(key)
	seed(7)
	var w := (load("res://scenes/world/world.tscn") as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("admiral")
	Game.options = options
	return w


## `n` ticks of `w`.
func _steps(w: World, n: int) -> void:
	for i in n:
		Game.world = w
		w._physics_process(DT)


## Case 10: the refusal itself, as a window takes it, for a refused --replay and a refused --admiral-replay. The game
## pauses with the words on the screen, and lets the recording go: resumed, it is a live match (a hangar command and an
## order are carried out, the computer Admiral thinks), and the run's next match does not read the recording.
func _case_10() -> void:
	var told: Array = []
	var hear := func(text: String) -> void: told.append(text)
	Events.toast.connect(hear)
	var options := Game.options.duplicate()
	var mark: Variant = Game.get("replay_set_auto")
	for way: String in ["--replay", "--admiral-replay"]:
		var w := _admiral_world()
		var q := w.orders
		_steps(w, 2)
		var player := ReplayPlayer.new()
		player.refusal = "made-up words"
		player.data = {"hashes": {}, "controls": [], "commands": []}
		q.replay = player
		q.replaying = way == "--replay"
		q.replaying_ai = way != "--replay"
		Game.options[way.substr(2)] = "made-up.log"
		Game.options["auto"] = true
		Game.set("replay_set_auto", true)
		told.clear()
		q._refuse_replay(true)
		var paused := get_tree().paused
		get_tree().paused = false
		_check("10 a refused %s: the game pauses and the screen is told why" % way, paused and told == ["made-up words"], "paused %s, told %s" % [paused, told])
		var kept: Array = ["replay", "admiral-replay", "auto"].filter(func(k: String) -> bool: return Game.options.has(k))
		_check("10 a refused %s: the recording is out of this match and of the next" % way, q.replay == null and not q.replaying and not q.replaying_ai and kept.is_empty(), "replaying %s %s, options left %s" % [q.replaying, q.replaying_ai, kept])
		var ai := w.admiral_ai[1 - w.human_team] as AdmiralAI
		var thinks := -1 if ai == null else ai.think_count
		var bought := HumanCmd.run(w, "buy_hull", [Ships.FREE_HULL])
		var sent := q.submit(Order.make(OrderKinds.SET_REPEAT, w.human_team, Rules.ADMIRAL_SEAT, true, {"repeat": 1}, [], "id", "fighter"))
		_steps(w, 600)
		var on := int((w.teams[w.human_team] as TeamState).production.repeat.get("fighter", 0))
		_check("10 a refused %s, resumed: a hangar command and an order are carried out" % way, bought == "" and w.human.hull_id == Ships.FREE_HULL and sent == "" and on == 1, "buy '%s', order '%s', repeat %d" % [bought, sent, on])
		_check("10 a refused %s, resumed: the computer Admiral thinks" % way, ai != null and ai.think_count > thinks, "thought %d times, was %d" % [-1 if ai == null else ai.think_count, thinks])
		remove_child(w)
		w.free()
		Game.world = world
		Game.options = options.duplicate()
	# A --auto the command line itself gave stays.
	var typed := _admiral_world()
	_steps(typed, 2)
	var last := ReplayPlayer.new()
	last.data = {"hashes": {}, "controls": [], "commands": []}
	typed.orders.replay = last
	typed.orders.replaying = true
	Game.options["replay"] = "made-up.log"
	Game.options["auto"] = true
	Game.set("replay_set_auto", false)
	typed.orders._refuse_replay(true)
	get_tree().paused = false
	_check("10 a typed --auto stays", Game.options.has("auto") and not Game.options.has("replay"), "options left %s" % str(["replay", "auto"].filter(func(k: String) -> bool: return Game.options.has(k))))
	remove_child(typed)
	typed.free()
	Game.world = world
	Game.options = options
	Game.set("replay_set_auto", mark)
	Events.toast.disconnect(hear)


## Run case 7 at once when the match was started with the number; else wait for the match's first ticks, walk the cases
## 1 to 6 and 8 to 10 and put the number back as it was. Print the verdict and quit.
func _run() -> void:
	if Game.tune_pairs.has(NAME):
		var v := float(Game.tune_pairs[NAME])
		_case_7(v)
		print("turret_hull_check: tuned %s: %d failures (%d checks)" % [str(v), fails, checks])
		get_tree().quit()
		return
	for i in 10:
		await get_tree().physics_frame
	var saved: Variant = Game.tunables.get(NAME)
	_case_1()
	_case_2()
	await _case_3()
	_case_4()
	_case_5()
	_case_6()
	_case_8()
	_case_9()
	_case_10()
	if saved != null:
		Game.tunables[NAME] = saved
	print("turret_hull_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()

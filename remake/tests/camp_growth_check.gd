extends Node
## WHAT THIS IS: the check of the "jungle_scale" rule switch: jungle camps that grow with the match. With the switch on a
## camp pays 8% more and has 5% more hull and gun damage for every whole 5 minutes of match time, up to 30:00, and takes
## its new step only when it is rebuilt or rests at full hull. With the switch off nothing of this happens or is said.
## With the switch on it also checks when a computer jungler ambushes a hurt enemy (the module's pilot_think).
##
## HOW IT WORKS: setup() reads the switch, sets the match clock by hand and calls the module's tick, then reads camp hull,
## gun damage, what two pilots of the two teams are paid for a camp, the message feed and the help paragraph. No physics frame
## runs. Every value is read from the match, never from the module's own names, so this file parses and runs on a game
## without them and is then red on its own FAIL lines. A run makes EXPECTED_ON or EXPECTED_OFF checks; another count is
## itself a failure. The "WORD" and "INFO" lines are not checks.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --map=trace --variant=jungle_scale:on --test=camp_growth_check
##   (and the same with jungle_scale:off)
##
## HOW TO READ THE OUTPUT: a "camp_growth_check: FAIL <what>" line for each difference, then
## "camp_growth_check: N checks, K failures" and, only when K is 0, "camp_growth_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=camp_growth_check; a check list may run it. It moves the match clock, pays
## pilots and empties the camp list for a moment, so it is only for this check.

## Checks a run with the switch on must make.
const EXPECTED_ON := 38
## Checks a run with the switch off must make.
const EXPECTED_OFF := 7
## The start of the feed's growth line.
const LINE_START := "Jungle camps grow"

## The running match (set by setup()).
var world: World
## The installed module, or null.
var feature: Object = null
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The growth lines the feed was sent.
var lines: Array[String] = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	Events.feed.connect(_on_feed)
	feature = world.features.get("jungle_scale")
	var on := not ["", "off"].has(Game.variant("jungle_scale"))
	if on:
		_group_on()
	else:
		_group_off()
	var want := EXPECTED_ON if on else EXPECTED_OFF
	if checks != want:
		failures += 1
		print("camp_growth_check: FAIL check count %d, expected %d" % [checks, want])
	print("camp_growth_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("camp_growth_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("camp_growth_check: FAIL %s" % what)


## Keep every growth line the feed is sent.
func _on_feed(text: String, _tone: String, _team: int) -> void:
	if text.begins_with(LINE_START):
		lines.append(text)


## The derelicts that are alive.
func _camps() -> Array[Derelict]:
	var out: Array[Derelict] = []
	for u: Unit in world.monsters:
		if u.alive and u is Derelict:
			out.append(u as Derelict)
	return out


## The first live derelict of camp type `type_id`, or null.
func _camp_of(type_id: String) -> Derelict:
	for d: Derelict in _camps():
		if d.ctype == type_id:
			return d
	return null


## Set the match clock to `t` and let the module act on it.
func _at(t: float) -> void:
	world.time = t
	if feature != null:
		feature.call("tick", 100.0)


## True when `d` has its table hull times `f`.
func _hull_is(d: Derelict, f: float) -> bool:
	return absf(d.hull_max - float(d.cdef["hull"]) * f) < 0.01


## True when there are camps and every one has its table hull times `f`.
func _hull_all(f: float) -> bool:
	var ok := not _camps().is_empty()
	for d: Derelict in _camps():
		ok = ok and _hull_is(d, f)
	return ok


## True when every gun of every camp does `want` damage.
func _dmg_all(want: float) -> bool:
	var ok := not _camps().is_empty()
	for d: Derelict in _camps():
		for m: WeaponMount in d.mounts:
			ok = ok and absf(float(m.def["dmg"]) - want) < 0.001
	return ok


## The first pilot of team `team` (no crew, no Admiral), or null.
func _pilot(team: int) -> PilotProfile:
	for q: PilotProfile in world.profiles:
		if q.team == team and not q.is_crew and q.role != "admiral":
			return q
	return null


## Pay camp `d` once: the first pilot of team 0 did 60 parts of the damage, the first pilot of team 1 did 40 and made the
## last hit. True when they were paid `a` and `b` credits and neither treasury changed. An INFO line says what differed.
func _pay_is(d: Derelict, a: float, b: float) -> bool:
	var p := _pilot(0)
	var q := _pilot(1)
	d.damage_log = {900001: [60.0, world.time, p], 900002: [40.0, world.time, q]}
	var info := DamageInfo.new()
	info.source_profile = q
	var p_before := p.earned
	var q_before := q.earned
	var bank0: float = world.teams[0].treasury
	var bank1: float = world.teams[1].treasury
	Economy.on_unit_killed(world, d, info)
	d.damage_log = {}
	var got_a := p.earned - p_before
	var got_b := q.earned - q_before
	var banks := is_equal_approx(world.teams[0].treasury, bank0) and is_equal_approx(world.teams[1].treasury, bank1)
	var ok := absf(got_a - a) < 0.01 and absf(got_b - b) < 0.01 and banks
	if not ok:
		print("camp_growth_check: INFO paid %.2f and %.2f, wanted %.2f and %.2f; treasuries unchanged %s" % [got_a, got_b, a, b, banks])
	return ok


## The help paragraph `heading` with text `text` as the panel would show it. A panel without page_text adds nothing.
func _help(heading: String, text: String) -> String:
	var panel: Script = load("res://scripts/ui/help_panel.gd")
	for m: Dictionary in panel.get_script_method_list():
		if m["name"] == "page_text":
			return str(panel.call("page_text", heading, text))
	return text


## Switch off: 7 checks. Nothing is installed, grown, paid or said.
func _group_off() -> void:
	_expect(feature == null, "off: the module is installed")
	_expect(_hull_all(1.0), "off: camp hull differs from the table at 0:00")
	var d0 := _camp_of("gunship")
	if d0 == null:
		_expect(false, "off: the map has no gunship camp")
		return
	var dmg := float(d0.mounts[0].def["dmg"])
	_expect(_pay_is(d0, 66.0, 71.5), "off: a camp kill did not pay 66 and 71.5")
	_at(1900.0)
	_expect(_hull_all(1.0) and _dmg_all(dmg), "off: camps grew")
	_expect(_pay_is(d0, 66.0, 71.5), "off: a camp's pay changed")
	_expect(lines.is_empty(), "off: the growth line was shown")
	_expect(_help("The jungle", "X") == "X" and _help("Goal", "X") == "X", "off: the help text changed")


## The first docked seat pilot of team `team` who is its jungler (`jungler` true) or is not (false), or null.
func _seat(team: int, jungler: bool) -> PilotProfile:
	for q: PilotProfile in world.profiles:
		if q.team == team and not q.is_crew and q.role != "admiral" and (q.role == "jungle") == jungler and q.state == "docked":
			return q
	return null


## Launch pilot `q` in hull `hull_id`, put the ship at `at` with `frac` of its hull. Returns the ship, or null.
func _fly(q: PilotProfile, hull_id: String, at: Vector2, frac: float) -> Ship:
	if q == null:
		return null
	q.hull_id = hull_id
	var s := world.launch(q)
	if s != null:
		s.global_position = at
		s.hull = s.hull_max * frac
	return s


## Does module `m` send the jungler of ship `hunter` after an enemy pilot? The module first looks at the waves
## again, and the pilot's brain is put in the jungle with no target.
func _ambushes(m: Object, hunter: Ship) -> bool:
	var brain := world.pilot_ai.get(hunter.profile) as PilotAI
	brain.state = "jungle"
	brain.fallback_t = 0.0
	brain.target = null
	m.call("tick", 100.0)
	return bool(m.call("pilot_think", brain, hunter))


## The ambush, 6 checks at 21:40. For each team: its jungler flies near a jungle exit of the middle lane, an
## enemy pilot at 30% hull is at that exit and an enemy minion of that lane is at the team's own end.
func _group_ambush() -> void:
	world.time = 1300.0
	var exit: Vector2 = ((feature.get("exits") as Dictionary)["mid"] as Array)[0]
	var near := exit + Vector2(2000.0, 0.0)
	var hunters: Array[Ship] = []
	var foes: Array[Minion] = []
	for team in 2:
		var hunter := _fly(_seat(team, true), Ships.DEFAULT_HULL, near, 1.0)
		var prey := _fly(_seat(1 - team, false), Ships.DEFAULT_HULL, exit, 0.3)
		if hunter == null or prey == null:
			_expect(false, "ambush: team %d has no jungler or no enemy pilot to fly" % team)
			return
		var foe := world.spawn_minion(1 - team, "fighter", "mid", MapLayout.lane_points("mid", team)[0])
		prey.visible_mask = (1 << team) | (1 << (1 - team))
		foe.visible_mask = prey.visible_mask
		hunters.append(hunter)
		foes.append(foe)
	for team in 2:
		_expect(_ambushes(feature, hunters[team]), "a4: team %d: no ambush with everything seen" % team)
	var seen := foes[0].visible_mask
	foes[0].visible_mask = 1 << 1
	_expect(not _ambushes(feature, hunters[0]), "a1: an ambush for a lane whose only enemy minion is unseen")
	foes[0].visible_mask = seen
	var q := _seat(0, false)
	var role := q.role
	q.role = "jungle"
	var medic := _fly(q, "logistics", near, 1.0)
	_expect(medic != null and not _ambushes(feature, medic), "a2: a jungler in a Logistics Corvette started an ambush")
	q.role = role
	# The match's switch off and one team's own override on: the module is installed, as for such a match.
	var match_value := str(Game.variants.get("jungle_scale", ""))
	Game.variants["jungle_scale"] = "off"
	Game.team_variants[0]["jungle_scale"] = "on"
	var module_script: GDScript = feature.get_script()
	var solo: Object = module_script.new()
	solo.call("install", world)
	for team in 2:
		_expect(not _ambushes(solo, hunters[team]), "a3: team %d: an ambush with the match's switch off and one team's override on" % team)
	world.tick_hooks.erase(Callable(solo, "tick"))
	Game.team_variants[0].erase("jungle_scale")
	Game.variants["jungle_scale"] = match_value


## Switch on: 38 checks, in match-time order, then the Dreadnought, a map without camps, a late start and the ambush.
func _group_on() -> void:
	_expect(feature != null, "on: no module is installed")
	if feature == null:
		return
	var exits: Dictionary = feature.get("exits")
	var all_exits := not exits.is_empty()
	var counts: Array[String] = []
	for lane: String in MapLayout.LANE_ORDER:
		var n: int = (exits.get(lane, []) as Array).size()
		all_exits = all_exits and n > 0
		counts.append("%s %d" % [lane, n])
	_expect(all_exits, "exits: a lane has no jungle exit: %s" % ", ".join(PackedStringArray(counts)))
	print("camp_growth_check: INFO exits %s; camps %d" % [", ".join(PackedStringArray(counts)), _camps().size()])
	var d0 := _camp_of("gunship")
	var d1 := _camp_of("carrier")
	if d0 == null or d1 == null:
		_expect(false, "camps: the map has no gunship camp or no carrier camp")
		return
	var dmg := float(d0.mounts[0].def["dmg"])
	_at(0.0)
	_expect(_hull_all(1.0), "start: camp hull differs from the table")
	_expect(_pay_is(d0, 66.0, 71.5), "start: a camp kill did not pay 66 and 71.5")
	_at(299.99)
	_expect(_hull_all(1.0) and _dmg_all(dmg) and _pay_is(d0, 66.0, 71.5), "before 5:00: camps grew")
	_expect(lines.is_empty(), "before 5:00: the growth line was shown")
	_at(300.0)
	_expect(_hull_all(1.05), "step 1: hull is not x1.05")
	_expect(_dmg_all(dmg * 1.05), "step 1: gun damage is not x1.05")
	_expect(_pay_is(d0, 71.28, 77.22), "step 1: pay is not x1.08")
	_expect(lines.size() == 1, "step 1: the growth line was shown %d times" % lines.size())
	d1.engaged_t = 6.0
	_at(599.99)
	_expect(_hull_is(d0, 1.05), "before 10:00: a camp took step 2 early")
	_at(600.0)
	_expect(_hull_is(d0, 1.10), "step 2: a resting camp is not x1.10")
	_expect(_hull_is(d1, 1.05), "fight: a camp in a fight took a new step")
	# The carrier now lags the clock: its fighter must take the carrier's step, not the match's.
	var s: SnubFighter = world.spawn_snub(d1)
	_at(610.0)
	_expect(absf(s.hull_max - float(Jungle.SNUB["hull"]) * 1.05) < 0.01, "fighter: a Scum Fighter did not take its carrier's step")
	d1.engaged_t = 0.0
	d1.hull = d1.hull_max - 0.0005
	_at(620.0)
	_expect(_hull_is(d1, 1.05), "healing: a camp short of full hull took a new step")
	_expect(_pay_is(d1, 129.6, 140.4), "own step: the pay follows the clock, not the camp's step")
	d1.hull = d1.hull_max
	_at(630.0)
	_expect(_hull_is(d1, 1.10) and d1.hull == d1.hull_max and _pay_is(d1, 139.2, 150.8), "rested: a rested camp did not take the match's step")
	_at(1300.0)
	var id := d0.camp_id
	var old_uid := d0.uid
	world.jungle_director.respawn_camp(id)
	# No tick here: the rebuilt camp must have its step from its spawn.
	var fresh: Derelict = world.jungle_director.camps[id]["unit"]
	_expect(fresh != null and fresh.uid != old_uid and _hull_is(fresh, 1.20) and fresh.hull == fresh.hull_max, "rebuilt: a rebuilt camp did not have the match's step at its spawn")
	_at(1799.99)
	_expect(_hull_all(1.25), "before 30:00: camps are not at step 5")
	_at(1800.0)
	_expect(_hull_all(1.30), "at 30:00: camps are not at step 6")
	_at(1860.0)
	_expect(_hull_all(1.30), "31:00: camps are not at step 6")
	_at(3600.0)
	_expect(_hull_all(1.30), "cap: the growth did not stop at step 6")
	_expect(_pay_is(fresh, 97.68, 105.82), "cap: pay at step 6 is not x1.48")
	var help := _help("The jungle", "X")
	_expect(help.begins_with("X") and help.length() > 1 and _help("Goal", "X") == "X", "help: the jungle paragraph does not say the camps grow")
	_expect(lines.size() == 1, "feed: the growth line was shown %d times in the whole run" % lines.size())
	var dread: Derelict = world.spawn_derelict("epic", "dreadnought", Vector2(MapLayout.CX, MapLayout.H * 0.5))
	var big_dmg := float(dread.mounts[0].def["dmg"])
	_at(3610.0)
	_expect(_hull_is(dread, 1.0) and is_equal_approx(float(dread.mounts[0].def["dmg"]), big_dmg), "epic: the Scum Dreadnought grew")
	var module_script: GDScript = feature.get_script()
	var kept := world.jungle_director.camps
	world.jungle_director.camps = {}
	var said := lines.size()
	var bare: Object = module_script.new()
	bare.call("install", world)
	for t: float in [0.0, 300.0]:
		world.time = t
		bare.call("tick", 100.0)
	_expect(lines.size() == said, "empty: a map without camps was told that camps grow")
	# The World keeps ticking until the run quits: take this module's hook back before the module is freed.
	world.tick_hooks.erase(Callable(bare, "tick"))
	world.jungle_director.camps = kept
	said = lines.size()
	# What a match that starts late has: fresh camps with no step yet (rebuilt at 0:00) and no Dreadnought.
	world.combat.kill_silently(dread)
	world.time = 0.0
	for camp_id: String in kept:
		world.jungle_director.respawn_camp(camp_id)
	var new_gun := _camp_of("gunship")
	var late: Object = module_script.new()
	late.call("install", world)
	world.time = 1500.0
	late.call("tick", 100.0)
	_expect(lines.size() == said, "late: a match that starts at 25:00 said the line at once")
	_expect(_hull_all(1.25) and _dmg_all(dmg * 1.25) and _pay_is(new_gun, 92.4, 100.1), "a5: fresh camps at 25:00 do not have step 5's hull, gun damage and pay")
	late.call("tick", 100.0)
	_expect(_hull_all(1.25) and _dmg_all(dmg * 1.25), "a5: a second tick at 25:00 grew the camps again")
	world.time = 1800.0
	late.call("tick", 100.0)
	_expect(lines.size() == said + 1, "late: a match that starts at 25:00 did not say the line at 30:00")
	_expect(_hull_all(1.30) and _dmg_all(dmg * 1.30) and _pay_is(new_gun, 97.68, 105.82), "a5: fresh camps at 30:00 do not have step 6's hull, gun damage and pay")
	world.tick_hooks.erase(Callable(late, "tick"))
	_group_ambush()
	print("camp_growth_check: WORD help:%s" % help.substr(1))
	for line: String in lines:
		print("camp_growth_check: WORD feed: %s" % line)

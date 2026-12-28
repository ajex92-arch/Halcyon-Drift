extends Node
## WHAT THIS IS: the check of the computer pilots' first dogfight tactic, the break turn: a strike craft
## (the Scout, Fighter or Lance) with a small enemy craft on its tail turns hard across the line to it,
## boosting, for 1.2 seconds, then flies the normal attack again, with a cooldown of 4.0 seconds. It is on
## for the enemy team's computer pilots at Hard, Very hard and Extreme (a level table) and for every
## computer pilot while the start screen's "Break turn (test)" switch is on. It prints one
## "bot_tactics_check: PASS <case>" or "bot_tactics_check: FAIL <case>: <what>" line per case (twelve cases,
## a to l), PROBE lines (numbers to read, never a failure), then "bot_tactics_check: N checks, K failures"
## and, only when K is 0, "bot_tactics_check: 0 failures".
##
## HOW IT WORKS: it freezes the match and sets up one small fight at a time on open ground: a computer
## pilot's ship (a real PilotAI brain, skill and sideways drift pinned) with its nose along +x, and an
## inert enemy Fighter 624 units behind its nose, nose pointing at it (the enemy has no brain and no gun
## and is refilled before every tick). Each tick it moves the clock by hand, lets the brain work the
## controls (and reads them there, before the ship's own tick clears the one-tick buttons), then runs the
## ship's own steps (timers, buttons, stats, ShipFlight.fly) and moves it by its speed. It never uses the
## engine's collision move, so a run does not depend on frame times. It names no new member of the game
## except through get(), call() and _has_script_method(), so on a build without the break it prints FAIL
## lines and never fails to parse. The cases:
##   - (a) off by default: with the switch off and no human seat nothing is at the break point;
##   - (b) on: an enemy on the tail starts a break within 2 ticks (the break overrides the range rules);
##   - (c) the face point is at the break point at 1.1 s into the break and back at the aim point at 1.3 s;
##   - (d) a second break waits out the cooldown;
##   - (e) after the cooldown a new break starts;
##   - (f) a Bomber never breaks (it takes the torpedo arm);
##   - (g) the break never uses a special (no Snap turn, no ping);
##   - (h) the level table and the gate (team_break_turn(), BREAK_TURN and break_on());
##   - (i) the break uses no random draw (two seeds, same controls);
##   - (j) the break pays the turn cost (a Fighter keeps less speed with the cost than without);
##   - (k) the start screen's switch writes the rule variant, and its button shows it;
##   - (l) an enemy whose nose is turned away starts no break.
## The PROBE lines: the speed a Fighter and a Scout keep over a break from top speed (and a Fighter from 60
## percent), the point of open ground used, whether call() reaches a static function, and the widths of the
## start screen's test row and difficulty row.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=bot_tactics_check
##
## WHO USES IT: main.gd loads it for --test=bot_tactics_check; run_checks runs it. It changes only units of
## a frozen match that is thrown away, and puts the break_turn rule variant back as it found it.

## One physics tick, in seconds.
const DT := 1.0 / 60.0
## How far behind the bot's nose the enemy stands: 0.8 times the Fighter's reach of 780, inside 1.2 times the
## reach of the Scout (690) and of the Lance (640).
const TAIL := 624.0
## How near (radians) the face point must be to the break point to count as at it.
const TOL := 0.02

## The running match (set by setup()).
var world: World
## How many checks have run.
var checks := 0
## How many of them went wrong.
var failures := 0
## The open ground the fights are set up on.
var _open := Vector2.ZERO
## How far (world units) every rock is from `_open` (0.0 when no candidate was clear enough).
var _open_clear := 0.0
## Did Game.variants hold the break_turn key when the check started?
var _had_variant := false
## The value the key held (or "off").
var _saved_variant := "off"
## The pilot record of the bot in the case being run.
var _bot_p: PilotProfile
## The pilot record of the inert enemy.
var _enemy_p: PilotProfile
## The bot's ship.
var _bot: Ship
## The inert enemy Fighter.
var _enemy: Ship
## The bot's brain (not its ship's controller: the check works it by hand).
var _brain: PilotAI
## Where the bot was when its brain worked the controls this tick.
var _pre := Vector2.ZERO
## Where the enemy was then.
var _epre := Vector2.ZERO
## True while the bot's stats are held as they are (case j and nothing else).
var _hold_stats := false
## The PilotCombat script (loaded, so its static functions are called by name).
var _pc: Script
## The Difficulty script.
var _diff: Script
## The StartScreen script.
var _ss: Script
## The width of the start screen's test row, read in case k (-1.0 when it was not read).
var _row_w := -1.0
## The width of the start screen's difficulty row.
var _diff_w := -1.0
## The width of the start screen's COMPUTER row.
var _computer_w := -1.0
## The width of the start screen's WINGMEN row (the row of Capital handling), without the break button.
var _wing_w := -1.0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the
## next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	world.minion_director.next_wave = INF
	_run.call_deferred()


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_pc = load("res://scripts/ai/pilot_combat.gd")
	_diff = load("res://scripts/data/difficulty.gd")
	_ss = load("res://scripts/ui/start_screen.gd")
	_had_variant = Game.variants.has("break_turn")
	_saved_variant = str(Game.variants.get("break_turn", "off"))
	_open = _find_open()
	_probe_call()
	_case_a()
	_case_b()
	_case_c()
	_case_d()
	_case_e()
	_case_f()
	_case_g()
	_case_h()
	_case_i()
	_case_j()
	_case_k()
	_case_l()
	_probes()
	if _had_variant:
		Game.variants["break_turn"] = _saved_variant
	else:
		Game.variants.erase("break_turn")
	print("bot_tactics_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("bot_tactics_check: 0 failures")
	get_tree().quit()


## Count one check and print its line: PASS with `label`, or FAIL with `label` and the reason.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("bot_tactics_check: PASS %s%s" % [label, (" (" + detail + ")") if detail != "" else ""])
	else:
		failures += 1
		print("bot_tactics_check: FAIL %s: %s" % [label, detail])


## Does the script `script` have a method called `name` (a static one too)?
func _has_script_method(script: Script, name: String) -> bool:
	if script == null:
		return false
	for md: Dictionary in script.get_script_method_list():
		if String(md["name"]) == name:
			return true
	return false


## The first point of a grid of places around the middle of the map (every 400 units, 10,000 each way) that
## has no rock within 1,800 units (else within 1,500, 1,200, 1,000, 800, 600, then 450), by the rock field's
## exact circle test (its quick clear-space map only reaches 328 units); the middle of the map when none is.
## Prints one PROBE line.
func _find_open() -> Vector2:
	var cands: Array[Vector2] = []
	for iy in 51:
		for ix in 51:
			cands.append(Vector2(MapLayout.CX + float(ix - 25) * 400.0, MapLayout.CY + float(iy - 25) * 400.0))
	for need: float in [1800.0, 1500.0, 1200.0, 1000.0, 800.0, 600.0, 450.0]:
		for p: Vector2 in cands:
			if not world.asteroids.blocked(p, need):
				_open_clear = need
				print("bot_tactics_check: PROBE open ground at %d,%d, no rock within %d" % [roundi(p.x), roundi(p.y), roundi(need)])
				return p
	print("bot_tactics_check: PROBE open ground: no clear place, using the middle of the map %d,%d" % [roundi(cands[1300].x), roundi(cands[1300].y)])
	return cands[1300]


## Take a ship out of the match.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## Make the bot (hull `hid`, team 1, with a real brain) and the inert enemy Fighter (team 0), both at rest,
## and pin the brain: skill 0.95, sideways drift to the left and never flipping, no thinking. Returns
## false when a ship could not be launched.
func _rig(hid: String) -> bool:
	_hold_stats = false
	_bot_p = PilotProfile.new(str(Ships.HULLS[hid]["label"]), 1, 20 + world.profiles.size(), false)
	_bot_p.hull_id = hid
	_bot_p.role = "mid"
	world.profiles.append(_bot_p)
	_brain = PilotAI.new(world, _bot_p)
	world.pilot_ai[_bot_p] = _brain
	_bot = world.launch(_bot_p)
	_enemy_p = PilotProfile.new("Enemy", 0, 20 + world.profiles.size(), false)
	_enemy_p.hull_id = "fighter"
	_enemy_p.role = "mid"
	world.profiles.append(_enemy_p)
	_enemy = world.launch(_enemy_p)
	if _bot == null or _enemy == null:
		return false
	_bot.controller = null
	_enemy.controller = null
	_bot.recompute_stats()
	_brain._reset_after_launch()
	_brain.skill = 0.95
	_brain.orbit = 1.0
	_brain.orbit_t = 99.0
	_brain.think_t = 99.0
	_bot.global_position = _open
	_bot.rotation = 0.0
	_bot.velocity = Vector2.ZERO
	_bot.energy.fill()
	_bot.shields.fill()
	_enemy.velocity = Vector2.ZERO
	return true


## Take the case's two ships out of the match.
func _drop() -> void:
	if _bot != null and is_instance_valid(_bot):
		_put(_bot)
	if _enemy != null and is_instance_valid(_enemy):
		_put(_enemy)
	if _bot_p != null:
		world.pilot_ai.erase(_bot_p)
	_bot = null
	_enemy = null
	_brain = null
	_bot_p = null
	_enemy_p = null


## Start a case: the break_turn variant on or off, a fresh bot of hull `hid` at the open ground with its nose
## along +x, the enemy `dist` units behind its nose, and the seed set last (after everything is built).
## Returns false when a ship could not be launched.
func _begin(hid: String, on: bool, dist: float) -> bool:
	Game.variants["break_turn"] = "on" if on else "off"
	if not _rig(hid):
		return false
	_tail(dist, false)
	seed(7)
	return true


## Put the enemy `dist` units behind the bot's CURRENT nose, at rest, its nose pointing at the bot (or, with
## `away`, turned half a turn from that).
func _tail(dist: float, away: bool) -> void:
	_enemy.global_position = _bot.global_position - Vector2.from_angle(_bot.rotation) * dist
	_enemy.rotation = Util.wrap_angle(_bot.rotation + (PI if away else 0.0))
	_enemy.velocity = Vector2.ZERO


## Before every tick: the enemy at full hull and shields and at rest, the bot's battery full, the brain not
## thinking and holding the enemy as its target; in case j also the stats held.
func _pin() -> void:
	_enemy.hull = _enemy.hull_max
	_enemy.shields.fill()
	_enemy.velocity = Vector2.ZERO
	_bot.energy.fill()
	_brain.think_t = 99.0
	_brain.target = _enemy
	_brain.lock_target = _enemy
	if _hold_stats:
		_bot.stats_t = 999.0
		_bot.stats_dirty = false
		_bot.f_accel = 0.0


## The end time of the break the bot's PilotCombat holds (-1.0 when none was ever started or the member is
## missing).
func _until() -> float:
	var v: Variant = _brain.combat.get("_break_until")
	return float(v) if v != null else -1.0


## Is any break state set (a break or a cooldown was ever started)? A missing member counts as not set.
func _state_set() -> bool:
	var u: Variant = _brain.combat.get("_break_until")
	var k: Variant = _brain.combat.get("_break_cool_until")
	return (u != null and float(u) > 0.0) or (k != null and float(k) > 0.0)


## The ship's own tick, as Ship.sim_update() does it without the guns, the battery and shields, and without
## the engine's collision move: timers, buttons, stats when due, ShipFlight.fly(), the move by the speed,
## and the one-tick buttons used up.
func _step() -> void:
	_bot._timers(DT)
	_bot._requests()
	_bot.stats_t -= DT
	if _bot.stats_dirty or _bot.stats_t <= 0.0:
		_bot.recompute_stats()
	ShipFlight.fly(_bot, DT)
	_bot.global_position += _bot.velocity * DT
	_bot.controls.clear_edges()


## One tick: the clock, the pins, the brain works the controls (read here), then the ship's own tick.
## Returns what was read: "t" (the world time), "until" (the break's end), "running" (a break is on),
## "face_dir" (the face point's direction from where the bot stood), "bp" (how far that is from the break
## point, for the side to the left), "aim" (how far it is from the aim point's direction), the controls
## "forward", "strafe", "boost", "fire" and "special", and after the ship's tick "speed", "rot_err" (the nose
## against the face direction) and "special_t".
func _tick() -> Dictionary:
	world.time += DT
	_pin()
	_pre = _bot.global_position
	_epre = _enemy.global_position
	_brain.update(_bot, DT)
	var c := _bot.controls
	var until := _until()
	var face_dir := (c.face_point - _pre).angle()
	var rec := {
		"t": world.time,
		"until": until,
		"running": until > world.time,
		"face_dir": face_dir,
		"bp": absf(Util.ang_diff((_epre - _pre).angle() + PI * 0.5, face_dir)),
		"aim": absf(Util.ang_diff(face_dir, (c.aim_point - _pre).angle())),
		"forward": c.forward,
		"strafe": c.strafe,
		"boost": c.boost,
		"fire": c.fire,
		"special": c.special,
	}
	_step()
	rec["speed"] = _bot.velocity.length()
	rec["rot_err"] = absf(Util.ang_diff(_bot.rotation, face_dir))
	rec["special_t"] = _bot.special_t
	return rec


## `n` ticks with the enemy where it stands; the records of _tick().
func _ticks(n: int) -> Array:
	var out: Array = []
	for _i in n:
		out.append(_tick())
	return out


## The index of the first record of `recs` whose "running" is true (-1 when none).
func _first_running(recs: Array) -> int:
	for i in recs.size():
		if bool((recs[i] as Dictionary)["running"]):
			return i
	return -1


## Run ticks (the enemy where it stands) until the world time is `t_end` or later, at most `cap` ticks.
## Returns true when it got there.
func _run_until(t_end: float, cap: int) -> bool:
	var n := 0
	while world.time < t_end and n < cap:
		_tick()
		n += 1
	return world.time >= t_end


## The PROBE for call(): a static function (face_toward, which returns its second argument for a hull with no
## side battery) reached by name from a script reference.
func _probe_call() -> void:
	if not _rig("fighter"):
		print("bot_tactics_check: PROBE call() reaches a static function: no ship could be launched")
		_drop()
		return
	var got: Variant = _pc.call("face_toward", _bot, Vector2(100.0, 0.0))
	print("bot_tactics_check: PROBE call() reaches a static function: %s" % str(got))
	_drop()


## (a) Off by default: the variant is off and the frame has no human seat; 120 ticks with an enemy on the tail:
## no face point at the break point and no break state set.
func _case_a() -> void:
	var label := "a off by default: an enemy on the tail changes no control"
	if not _begin("fighter", false, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var seat_ok := world.human_role != "pilot" and world.human_role != "admiral"
	var recs := _ticks(120)
	var bad := ""
	for i in recs.size():
		if float((recs[i] as Dictionary)["bp"]) < TOL and bad == "":
			bad = "tick %d: the face point is at the break point" % (i + 1)
	if _state_set():
		bad = "a break state is set" if bad == "" else bad + "; a break state is set"
	_check(label, seat_ok and recs.size() == 120 and bad == "", "human_role %s, ticks run %d (wanted 120), %s" % [world.human_role, recs.size(), bad if bad != "" else "nothing at the break point"])
	_drop()


## (b) On: within 2 ticks the face point is at the break point, boost is on and forward is 1.0.
func _case_b() -> void:
	var label := "b on: an enemy on the tail starts a break within 2 ticks"
	if not _begin("fighter", true, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var recs := _ticks(2)
	var ok := false
	var seen := ""
	for i in recs.size():
		var r := recs[i] as Dictionary
		seen += "tick %d: off the break point by %.4f rad, boost %s, forward %s; " % [i + 1, float(r["bp"]), r["boost"], r["forward"]]
		if float(r["bp"]) < TOL and bool(r["boost"]) and is_equal_approx(float(r["forward"]), 1.0):
			ok = true
	_check(label, ok and recs.size() == 2, seen)
	_drop()


## (c) Counted from the first break's start: at 1.1 s the face point is at the break point, at 1.3 s it is at
## the controller's own aim point.
func _case_c() -> void:
	var label := "c the face point is at the break point at 1.1 s and back at the aim point at 1.3 s"
	if not _begin("fighter", true, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var recs := _ticks(100)
	var i0 := _first_running(recs)
	if i0 < 0 or i0 > 2:
		_check(label, false, "no break started in the first 3 ticks (first running tick index %d, %d ticks run)" % [i0, recs.size()])
		_drop()
		return
	var mid := recs[i0 + 66] as Dictionary
	var late := recs[i0 + 78] as Dictionary
	var ok_mid := float(mid["bp"]) < TOL and bool(mid["running"])
	var ok_late := float(late["aim"]) < TOL and not bool(late["running"])
	_check(label, ok_mid and ok_late, "break from tick %d; at 1.1 s: %.4f rad off the break point, running %s; at 1.3 s: %.4f rad off the aim point, running %s" % [i0 + 1, float(mid["bp"]), mid["running"], float(late["aim"]), late["running"]])
	_drop()


## (d) A second break waits out the cooldown: after the first break ends, 2.0 s later the enemy is put back on
## the tail each tick and for 0.5 s no face point is at a break point.
func _case_d() -> void:
	var label := "d a second break waits out the cooldown"
	if not _begin("fighter", true, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var first := _ticks(3)
	var i0 := _first_running(first)
	if i0 < 0:
		_check(label, false, "the first break never started (3 ticks run)")
		_drop()
		return
	var first_until := float((first[i0] as Dictionary)["until"])
	var reached := _run_until(first_until + 2.0, 400)
	var bad := ""
	var ran := 0
	for _i in 30:
		_tail(TAIL, false)
		var r := _tick()
		ran += 1
		if (float(r["bp"]) < TOL or bool(r["running"])) and bad == "":
			bad = "tick %d of the watch: a break (off the break point by %.4f rad, running %s)" % [ran, float(r["bp"]), r["running"]]
	_check(label, reached and ran == 30 and bad == "", "first break to %.3f s, waited to %.3f s (reached %s), %d watch ticks (wanted 30): %s" % [first_until, first_until + 2.0, reached, ran, bad if bad != "" else "no break"])
	_drop()


## (e) After the cooldown a new break starts: 4.5 s after the first break ends the enemy is put back on the
## tail and a break starts within 2 ticks.
func _case_e() -> void:
	var label := "e after the cooldown a new break starts"
	if not _begin("fighter", true, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var first := _ticks(3)
	var i0 := _first_running(first)
	if i0 < 0:
		_check(label, false, "the first break never started (3 ticks run)")
		_drop()
		return
	var first_until := float((first[i0] as Dictionary)["until"])
	var reached := _run_until(first_until + 4.5, 600)
	var started := false
	var until := -1.0
	for _i in 2:
		_tail(TAIL, false)
		var r := _tick()
		until = float(r["until"])
		if until > first_until + 0.000001 and bool(r["running"]):
			started = true
	_check(label, reached and started, "first break to %.3f s, waited to %.3f s (reached %s), the break end after the put-back %.3f s" % [first_until, first_until + 4.5, reached, until])
	_drop()


## (f) A Bomber never breaks: it takes the torpedo arm, so with the variant on and an enemy on the tail for 120
## ticks no face point is at a break point and no break state is set.
func _case_f() -> void:
	var label := "f a Bomber never breaks"
	if not _begin("bomber", true, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var torpedo := Ships.has_role("bomber", "torpedo")
	var recs := _ticks(120)
	var bad := ""
	for i in recs.size():
		if float((recs[i] as Dictionary)["bp"]) < TOL and bad == "":
			bad = "tick %d: the face point is at the break point" % (i + 1)
	if _state_set():
		bad = "a break state is set" if bad == "" else bad + "; a break state is set"
	_check(label, torpedo and recs.size() == 120 and bad == "", "the Bomber takes the torpedo arm: %s, ticks run %d (wanted 120), %s" % [torpedo, recs.size(), bad if bad != "" else "nothing at the break point"])
	_drop()


## (g) The break never uses a special: for the Fighter, the Scout and the Lance with the enemy 500 units behind
## the nose, the first break starts, and on every tick of it the special button is off and (Fighter) no Snap
## turn runs.
func _case_g() -> void:
	var label := "g the break never uses a special (no Snap, no ping)"
	var bad := ""
	var ran_all := true
	for hid: String in ["fighter", "scout", "lance"]:
		if not _begin(hid, true, 500.0):
			bad += "%s: a ship could not be launched; " % hid
			_drop()
			continue
		var recs := _ticks(90)
		var i0 := _first_running(recs)
		if recs.size() != 90:
			ran_all = false
		if i0 < 0:
			bad += "%s: the first break never started; " % hid
		else:
			for i in recs.size():
				var r := recs[i] as Dictionary
				if bool(r["running"]) and (bool(r["special"]) or (hid == "fighter" and float(r["special_t"]) > 0.0)) and not bad.contains(hid):
					bad += "%s: tick %d of the break had special %s and special_t %s; " % [hid, i + 1, r["special"], r["special_t"]]
		_drop()
	_check(label, ran_all and bad == "", bad if bad != "" else "three hulls")


## (h) The level table and the gate: the table says Hard, Very hard and Extreme on and Easy and Medium off for
## the enemy of the human's team, nothing for the human's own team or for a match with no human; with the
## variant off and no human seat break_on() is false at every level.
func _case_h() -> void:
	var label := "h the level table and the gate"
	var problems := PackedStringArray()
	var saved := Game.difficulty
	var has_team := _has_script_method(_diff, "team_break_turn")
	if not has_team:
		problems.append("Difficulty has no team_break_turn()")
	var table: Variant = _diff.get_script_constant_map().get("BREAK_TURN")
	if not (table is Dictionary):
		problems.append("Difficulty has no BREAK_TURN table")
	else:
		var keys: Array = (table as Dictionary).keys()
		var same := keys.size() == Difficulty.ORDER.size()
		for id: String in Difficulty.ORDER:
			same = same and keys.has(id)
		if not same:
			problems.append("BREAK_TURN keys are %s, wanted %s" % [keys, Difficulty.ORDER])
	if has_team:
		for level: String in Difficulty.ORDER:
			Game.difficulty = level
			var want := level == Difficulty.HARD or level == Difficulty.VERY_HARD or level == Difficulty.EXTREME
			if bool(_diff.call("team_break_turn", 0, 1)) != want:
				problems.append("%s: team_break_turn(0, 1) is not %s" % [level, want])
			if bool(_diff.call("team_break_turn", 0, 0)):
				problems.append("%s: team_break_turn(0, 0) is true" % level)
			if bool(_diff.call("team_break_turn", -1, 1)) or bool(_diff.call("team_break_turn", -1, 0)):
				problems.append("%s: team_break_turn with no human seat is true" % level)
		Game.difficulty = saved
	if not _has_script_method(_pc, "break_on"):
		problems.append("PilotCombat has no break_on()")
	elif _begin("fighter", false, TAIL):
		for level: String in Difficulty.ORDER:
			Game.difficulty = level
			if bool(_pc.call("break_on", _brain)):
				problems.append("%s: break_on() is true with the variant off and no human seat" % level)
		Game.difficulty = saved
	else:
		problems.append("a ship could not be launched")
	Game.difficulty = saved
	_drop()
	_check(label, problems.is_empty(), "; ".join(problems))


## One run of case i: a fresh Fighter bot, the variant on, `seed_n` set after everything is built, and the
## records of the 72 ticks from the first break's start (empty when no break started in the first 3 ticks).
func _run_i(seed_n: int) -> Array:
	if not _begin("fighter", true, TAIL):
		return []
	seed(seed_n)
	var recs := _ticks(80)
	var i0 := _first_running(recs)
	_drop()
	if i0 < 0 or i0 > 2:
		return []
	return recs.slice(i0, i0 + 72)


## (i) The break uses no random draw: the controls of the first 1.2 s of the break under seed 1 and under seed
## 2 (fresh ships and brain for each run) are the same at every tick.
func _case_i() -> void:
	var label := "i the break uses no random draw"
	var a := _run_i(1)
	var b := _run_i(2)
	if a.size() != 72 or b.size() != 72:
		_check(label, false, "the first break did not start under both seeds (%d and %d records of 72)" % [a.size(), b.size()])
		return
	var bad := ""
	for i in 72:
		var x := a[i] as Dictionary
		var y := b[i] as Dictionary
		if bad == "" and (absf(float(x["face_dir"]) - float(y["face_dir"])) > 0.000001 or x["forward"] != y["forward"] or x["strafe"] != y["strafe"] or x["boost"] != y["boost"] or x["fire"] != y["fire"] or x["special"] != y["special"]):
			bad = "tick %d of the break differs between the seeds (face %.8f and %.8f)" % [i + 1, float(x["face_dir"]), float(y["face_dir"])]
	_check(label, bad == "", bad if bad != "" else "72 ticks equal under seeds 1 and 2")


## One run of case j: a Fighter bot, the variant on, stats held (engine push 0, no recompute), speed 0.75 of
## its top speed (clearly under the drift's speed: 0.8 of the top speed is the gate itself) along its nose, with the hull's turn cost or
## (`no_cost`) none. Returns "ok", "speed" read on
## the first tick from the break's start on which the nose is within 0.05 rad of the face direction, "cost"
## (the hull's turn cost) and "ticks".
func _run_j(no_cost: bool) -> Dictionary:
	if not _begin("fighter", true, TAIL):
		return {"ok": false, "speed": 0.0, "cost": 0.0, "ticks": 0}
	var cost := _bot.f_turn_cost
	_hold_stats = true
	_bot.velocity = Vector2.from_angle(_bot.rotation) * 0.75 * _bot.f_max
	if no_cost:
		_bot.f_turn_cost = 0.0
	seed(3)
	var recs := _ticks(120)
	var i0 := _first_running(recs)
	var speed := 0.0
	var found := false
	if i0 >= 0 and i0 <= 2:
		for i in range(i0, recs.size()):
			if not found and float((recs[i] as Dictionary)["rot_err"]) < 0.05:
				found = true
				speed = float((recs[i] as Dictionary)["speed"])
	_drop()
	return {"ok": found, "speed": speed, "cost": cost, "ticks": recs.size()}


## (j) The break pays the turn cost: the Fighter keeps less speed when its turn cost is the hull's than when it
## is 0.0 (the same set-up and seed), by more than 5 percent.
func _case_j() -> void:
	var label := "j the break pays the turn cost"
	var with_cost := _run_j(false)
	var without := _run_j(true)
	var cost := float(with_cost["cost"])
	if cost <= 0.0:
		_check(label, false, "the Fighter's f_turn_cost is %s, so the case means nothing" % cost)
		return
	if not bool(with_cost["ok"]) or not bool(without["ok"]):
		_check(label, false, "the nose never came within 0.05 rad of the break point after a break started (with the cost: %s, without: %s, %s and %s ticks run)" % [with_cost["ok"], without["ok"], with_cost["ticks"], without["ticks"]])
		return
	var s1 := float(with_cost["speed"])
	var s2 := float(without["speed"])
	_check(label, s1 < 0.95 * s2, "speed with the cost %.2f, without %.2f (ratio %.4f, wanted below 0.95), turn cost %.3f" % [s1, s2, s1 / s2 if s2 > 0.0 else 0.0, cost])


## (k) The start screen's switch writes the rule variant, and the card reads it: the state step, the declared
## default, the effect on a bot, and the button on a real start screen.
func _case_k() -> void:
	var label := "k the start-screen switch writes the rule variant, and the card reads it"
	var problems := PackedStringArray()
	var saved := str(Game.variants.get("break_turn", "off"))
	var has_set := _has_script_method(_ss, "set_break_turn")
	var has_read := _has_script_method(_ss, "break_turn_is_on")
	if not has_set or not has_read:
		problems.append("StartScreen has no set_break_turn() or break_turn_is_on()")
	else:
		# (1) the state step.
		_ss.call("set_break_turn", true)
		if str(Game.variants.get("break_turn", "")) != "on":
			problems.append("set_break_turn(true) did not write on into Game.variants")
		if not bool(_ss.call("break_turn_is_on")) or Game.variant("break_turn") != "on":
			problems.append("the switch does not read back as on")
		if (Game.team_variants[0] as Dictionary).has("break_turn") or (Game.team_variants[1] as Dictionary).has("break_turn"):
			problems.append("the per-team table holds the switch")
		if not FeatureRegistry.is_on_for(0, "break_turn") or not FeatureRegistry.is_on_for(1, "break_turn"):
			problems.append("the feature registry does not see the switch on for both teams")
		_ss.call("set_break_turn", false)
		if str(Game.variants.get("break_turn", "")) != "off" or bool(_ss.call("break_turn_is_on")):
			problems.append("set_break_turn(false) did not write off")
	# (2) the declaration.
	if str(Rules.VARIANT_DEFAULTS.get("break_turn", "")) != "off":
		problems.append("Rules.VARIANT_DEFAULTS has no break_turn with the default off")
	# (3) the effect: the switch turned on by the state step reaches the bot.
	if has_set and _begin("fighter", false, TAIL):
		_ss.call("set_break_turn", true)
		var recs := _ticks(2)
		if _first_running(recs) < 0:
			problems.append("with the switch on through set_break_turn() no break started in 2 ticks")
		_drop()
	elif has_set:
		problems.append("a ship could not be launched")
	Game.variants["break_turn"] = "off"
	# (4) the card: the button of a real start screen.
	var flags := [Game._difficulty_open, Game._team_open, Game._unlock_open, Game._fog_off_open]
	Game._difficulty_open = false
	Game._team_open = false
	Game._unlock_open = false
	Game._fog_off_open = false
	var screen: StartScreen = (load("res://scenes/ui/start_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	var btn: Variant = screen.get("_break_button")
	if not (btn is Button):
		problems.append("the start screen has no _break_button")
	elif not screen.has_method("_toggle_break_turn"):
		problems.append("the start screen has no _toggle_break_turn()")
	else:
		var b := btn as Button
		if b.text != "Break turn (test): off":
			problems.append("the button reads '%s' with the switch off" % b.text)
		screen.call("_toggle_break_turn")
		if b.text != "Break turn (test): ON" or str(Game.variants.get("break_turn", "")) != "on":
			problems.append("after a press the button reads '%s' and the variant is %s" % [b.text, str(Game.variants.get("break_turn", ""))])
		screen.call("_toggle_break_turn")
		if b.text != "Break turn (test): off" or str(Game.variants.get("break_turn", "")) != "off":
			problems.append("after a second press the button reads '%s' and the variant is %s" % [b.text, str(Game.variants.get("break_turn", ""))])
	# The widths of the test row and the difficulty row, for the PROBE.
	var col := screen.get_node("Scroll/Center/Card/Col") as VBoxContainer
	for row in col.get_children():
		if row is HBoxContainer and row.get_child_count() > 0 and row.get_child(0) is Label and (row.get_child(0) as Label).text == "DIFFICULTY":
			_diff_w = (row as Control).get_combined_minimum_size().x
	var cap_btn: Variant = screen.get("_capital_button")
	if cap_btn is Control and (cap_btn as Control).get_parent() is Control:
		_row_w = ((cap_btn as Control).get_parent() as Control).get_combined_minimum_size().x
		_wing_w = _row_w
	if btn is Control and (btn as Control).get_parent() is Control:
		_row_w = ((btn as Control).get_parent() as Control).get_combined_minimum_size().x
	var mem_btn: Variant = screen.get("_memory_button")
	if mem_btn is Control and (mem_btn as Control).get_parent() is Control:
		_computer_w = ((mem_btn as Control).get_parent() as Control).get_combined_minimum_size().x
	screen.free()
	Game._difficulty_open = flags[0]
	Game._team_open = flags[1]
	Game._unlock_open = flags[2]
	Game._fog_off_open = flags[3]
	Game.variants["break_turn"] = saved
	_check(label, problems.is_empty(), "; ".join(problems))


## (l) An enemy whose nose is turned away starts no break: the variant on, the enemy put 624 units behind the
## bot's current nose before every tick with its nose turned half a turn from the bot, 120 ticks: no face point
## at a break point and no break state set.
func _case_l() -> void:
	var label := "l an enemy whose nose is turned away starts no break"
	if not _begin("fighter", true, TAIL):
		_check(label, false, "a ship could not be launched")
		_drop()
		return
	var recs: Array = []
	for _i in 120:
		_tail(TAIL, true)
		recs.append(_tick())
	var bad := ""
	for i in recs.size():
		if float((recs[i] as Dictionary)["bp"]) < TOL and bad == "":
			bad = "tick %d: the face point is at the break point" % (i + 1)
	if _state_set():
		bad = "a break state is set" if bad == "" else bad + "; a break state is set"
	_check(label, recs.size() == 120 and bad == "", "ticks run %d (wanted 120), %s" % [recs.size(), bad if bad != "" else "nothing at the break point"])
	_drop()


## One PROBE run: a bot of hull `hid` from `share` of its top speed with the throttle and flight assist as a
## pilot flies, the variant on. Returns "ok" (a break started and the nose reached the break point), "keeps"
## (the speed then over the speed at the start) and "secs" (from the break's start to then).
func _probe_run(hid: String, share: float) -> Dictionary:
	if not _begin(hid, true, TAIL):
		return {"ok": false, "keeps": 0.0, "secs": 0.0}
	_bot.velocity = Vector2.from_angle(_bot.rotation) * share * _bot.f_max
	var v0 := _bot.velocity.length()
	var recs := _ticks(150)
	var i0 := _first_running(recs)
	var out := {"ok": false, "keeps": 0.0, "secs": 0.0}
	if i0 >= 0 and i0 <= 2:
		for i in range(i0, recs.size()):
			if not bool(out["ok"]) and float((recs[i] as Dictionary)["rot_err"]) < 0.05:
				out["ok"] = true
				out["keeps"] = float((recs[i] as Dictionary)["speed"]) / v0 if v0 > 0.0 else 0.0
				out["secs"] = float(i - i0 + 1) * DT
	_drop()
	return out


## The PROBE lines (never a failure): the speed kept over a break from top speed by the Fighter and the Scout,
## by the Fighter from 60 percent, and the start screen's row widths.
func _probes() -> void:
	for hid: String in ["fighter", "scout"]:
		var r := _probe_run(hid, 1.0)
		if bool(r["ok"]):
			print("bot_tactics_check: PROBE %s break from top speed: keeps %.3f of speed over the break, %.2f s" % [hid, float(r["keeps"]), float(r["secs"])])
		else:
			print("bot_tactics_check: PROBE %s break from top speed: no break at base" % hid)
	var s := _probe_run("fighter", 0.6)
	if bool(s["ok"]):
		print("bot_tactics_check: PROBE fighter break from 60 percent: keeps %.3f" % float(s["keeps"]))
	else:
		print("bot_tactics_check: PROBE fighter break from 60 percent: no break at base")
	print("bot_tactics_check: PROBE start screen test row width: %.0f against the difficulty row %.0f" % [_row_w, _diff_w])
	print("bot_tactics_check: PROBE start screen computer row width: %.0f, wing row width: %.0f" % [_computer_w, _wing_w])

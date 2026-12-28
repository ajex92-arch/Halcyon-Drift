extends Node
## WHAT THIS IS: the check of the deputy (scripts/ai/deputy.gd, scripts/rts/absence.gd and the seat marks): the
## computer Admiral that helps a human Admiral. Every part runs in a match of its own that the check builds and
## steps by hand (a tick at a time), in the seat of a human Admiral:
##   - THE TIMER: the deputy is off; 5,399 ticks with no input leave it off and tick 5,400 (Absence.AWAY_TICKS) switches
##     it on with Balanced; a human order at tick 1,700 moves that to AWAY_TICKS after the order; a camera move does not
##     reset the count, a flying control does; held controls count as long as they are held, a coasting ship's
##     controls (the command view open) do not; the seat-open event is filed once at 5,400 ticks of absence (the same
##     tick as the switch-on) and again only after a new absence; the same scripted input switches it on at the same tick
##     in two matches.
##   - PRESENT AND AWAY: with the human giving an order every 600 ticks the deputy sends builds and research and
##     no waypoint, siege or mothership order and takes no field trip (and makes no brain for the human's Admiral);
##     away, its fleet layer exists, it places the waypoint, declares and watches sieges and flies the Admiral's ship,
##     and still sends no mothership move; the first human input afterwards puts the fleet layer off and hands the
##     seat back to the human's own setting; a match whose deputy is never made sends nothing of the deputy's.
##   - THE AWAY PLAY (_play_cases): the waypoint (with the computer team's as the control); the two siege-return cases
##     (the deputy's own siege is called off at the return, the human's stays), the human's siege untouched while the
##     human is there, a dead one left alone until it stalls, a live one never moved, one with no big ship left after
##     having had one ended; the mothership never moves, at two levels; the forced trip (the brain, the money of the seat,
##     the income and kill pay, the absence stopwatch, the ship mark), the hand-back in two worlds and the replay.
##   - THE SEAT: every order the deputy sends has the seat "deputy" (-1) and the log's "a" marker, the human's
##     orders stay seat 5 and "h"; the outbox's orders cap counts the deputy's seat on the human's team and the
##     Admiral's seat on a computer team; the deputy's seat may send the waypoint and the siege (only allows() keeps a present
##     deputy from them) and may not send the mothership move.
##   - THE CARD AND THE STRIP (with --force-hud, which gives the check a command view): a press on the Deputy cell
##     switches the deputy on and off, the Dep. mode cell steps Balanced, Attack, Defend, Economy in that order, the
##     strip says "Deputy: <preset>" while it is on and exactly "DEPUTY off" while it is off, and its button toggles it.
##   - AFTER A MUTINY (the chair passes to a new computer Admiral): the deputy sends no order and replaces nobody, and a
##     DEPUTY order of the human, queued or handed to the handler directly, changes nothing of the deputy or the new Admiral.
##   - THE FEATURE HOOKS: with the orders, assets, Fortify, doctrine, smart and sinks features on and the deputy on, the
##     human seat's own hooks (the command assets, Fortify, the smart composition calls) act for the deputy's team only
##     while the human is away, the bounties never act for it, the wards and the doctrine research always do; the computer's
##     team acts in every row (the control).
##   - THE BUILD LIST (with --force-hud): a ship the deputy's seat bought reads "deputy" in the build list's row.
##   - AN ORDER THAT ENDS BY ITSELF (_own_end_cases): a bought squadron's Attack that ends with its target dead and the list
##     run out, or with the enemy mothership lost, is no input of the human: the away deputy goes on at its siege; a real
##     order of the human after it ends the absence as always.
## The long part (the option --deputy-secs=<seconds>, off by default) plays the launched match itself with a
## scripted human seat that gives a drone order every 600 ticks until 5:00 and then goes silent. Two scenarios
## (--deputy-scenario=tryafter, the default, or silent): in "tryafter" the human turns the deputy on with Balanced at
## tick 0 (the try-after flow); in "silent" (the control, the first test's scenario) the deputy is off until the 30
## seconds of silence switch it on at 5:30; the third scenario "computer" (for a match started with --all-ai) has no deputy
## and no human order at all, and is judged on the fleet and the research only. A match decided before the given time PASSES if the human team won it
## and FAILS if it lost (a last look never saves a lost match); a match still on at the given time is judged on
## the team's fleet (living, building and waiting ships) being at least 30 percent of the fleet limit and more
## research being done than at 5:00. Every line of the long part names its scenario. At the end of the long part (decided
## or at the given time) one "look" line also prints both teams' mothership, kills, waypoints and field trips and the usage counters,
## and one "gate" line says PASS or FAIL for the match (never lost, and won or at least 30 percent of the fleet kept at the time
## given) with the deputy seat's own waypoints and the human team's field trips.
## A third scenario "tryafter_docked" (the option --deputy-scenario=tryafter_docked) plays like "tryafter" and at 5:00 the scripted human docks the seat's own ship (a --auto run launches it at the start), so the human goes away with the seat docked. It prints a "dock" line at each 600-tick look from 5:00 until the deputy counts the human as away (the first reads docked true; a later one reads docked false, the seat being docked already), one "awaystart" line when the deputy counts the human as away (and counts one check that the seat does not read flying then), and up to 12 "trigger" lines with the seat's state and the field's gate fields (the first when the human team's computer Admiral's field first has a trigger on, then at most one per 600 ticks); after the gate line it closes a trip still out, so that its FIELD_TRIP line prints.
##
## THE TAKEOVER (short part, _takeover_cases, each case prints "deputy_check: PASS <case>" when its checks held): a probe presses
## the forward key and reads it back (the line "takeover input route" names how it worked); then a match whose human Admiral flies
## its own ship (a PlayerController) and gives no input: (a) at the away tick the deputy has taken the ship over (the controller is a
## brain's, the ship reads "deputy", one trip is open); (b) 300 ticks later it still flies it and the stopwatch did not move; (c) a
## flying control of the human gives the ship back on the same step, mid-flight, with the control read and the trip ended
## "handed_back"; (e) 120 ticks later no new takeover opens; (d) in a second match a seat order does the same within one tick. In the
## long part, the two try-after scenarios also check that the human team's computer Admiral made at least one field trip at the end
## (the takeover, when the seat flew at the away start), and print a lost match as a result, not a failure. In the three scenarios with a deputy the long part also prints one "streak" line (the most destroyed trips in a row the human team's computer Admiral made) and fails when it is above 3 (the streak check, _streak_check); the computer scenario prints the same line marked "not judged" and fails nothing on the streak line. A lost match's failure text names the winning team.
##
## HOW IT WORKS: setup() runs the short part and prints "deputy_check: N failures" (a FAIL line for each), or
## with --deputy-secs starts the long part in _physics_process and prints the same last line.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --force-hud --test=deputy_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --deputy-secs=900 --test=deputy_check
##   (add --deputy-scenario=silent for the control scenario; --all-ai in place of --role=admiral with --deputy-scenario=computer for the computer's own match)
##   (add --deputy-scenario=tryafter_docked for the docked-away scenario)
##
##   (the takeover cases need no option of their own: they are part of the short part, and the try-after long part reads them)
##
## WHO USES IT: main.gd loads it for --test=deputy_check (it calls setup()); run_checks has one row for the short part.

## The world scene a check builds its own matches from.
const WORLD_SCENE := "res://scenes/world/world.tscn"

## The launched match (set by setup()).
var world: World
## How many checks failed and how many were made.
var _fails := 0
var _checks := 0  # the checks made
## The order and seat-open records heard while a match is stepped: "team:seat:kind" -> count, and "open:team" -> count.
var _tally := {}
## The long part's two scenarios (the option --deputy-scenario=): the human turns the deputy on at tick 0 and later goes
## silent (the try-after flow, the default), or the human never touches it and the 90 seconds of silence switch it on at tick
## 22,801 (the last scripted order is at tick 17,400).
const SCENARIO_TRY_AFTER := "tryafter"
## The control scenario: the human never touches the deputy (see above).
const SCENARIO_SILENT := "silent"
## The computer scenario (the option --deputy-scenario=computer, meant for a match started with --all-ai): team 0 plays
## with the computer Admiral and no deputy, and no human order is given, so the log shows what the computer does in the
## same match setup.
const SCENARIO_COMPUTER := "computer"
## The docked-away scenario (the option --deputy-scenario=tryafter_docked): the same as "tryafter", and at 5:00 the scripted human docks the seat's own ship (it flies from the start of every --auto run) before going silent, so the human is away with the seat docked.
const SCENARIO_DOCKED := "tryafter_docked"

## The long part: the scenario played (set by setup()).
var _scenario := SCENARIO_TRY_AFTER
## The docked-away scenario: true once the "awaystart" line has been printed.
var _away_seen := false
## The docked-away scenario: how many "trigger" lines have been printed (at most 12).
var _trig_n := 0
## The try-after scenarios: the seat's state at the "awaystart" line ("" until that line).
var _away_state := ""
## The long part: the time to look at (in ticks; 0 = the short part is run).
var _long_end := 0
## The long part: the research done at 5:00 (-1 until then).
var _done300 := -1
## The long part: the last look taken (every 600 ticks): tick, fleet, limit, research done, deputy on, ticks with no input, the human ship out.
var _look := {}
## True while the UI part waits for the HUD and the command view of the launched match.
var _ui_wait := false
## The real time (milliseconds since the program started) at which the UI part began to wait: its 150 s are counted from there, not
## from the start of the program, because the short part before it takes longer on a busy PC.
var _ui_t0 := 0
## True once the UI part has started (it runs once).
var _ui_started := false


## An order log that keeps the lines in memory and writes no file, so a check can read what the match would log.
class MemLog extends OrderLog:
	## The lines of the orders, as OrderLog's record() would write them.
	var lines: Array[String] = []

	## Keep the order's line.
	func record(o: Dictionary, code: String) -> void:
		lines.append(Order.to_line(o, code))

	## Write nothing.
	func header() -> void:
		pass

	## Write nothing.
	func hash_line(_tick: int) -> void:
		pass

	## Write nothing.
	func controls(_tick: int, _seat: int, _c: ShipControls) -> void:
		pass

	## Write nothing.
	func command(_tick: int, _seat: int, _kind: String, _args: Array, _result: String) -> void:
		pass

	## Write nothing.
	func field(_tick: int, _team: int, _op: String, _a: String, _b: String) -> void:
		pass

	## Write nothing.
	func close(_w: World) -> void:
		pass

	## Write nothing.
	func flush() -> void:
		pass


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	w.set_physics_process(false)
	Events.rts_event.connect(_on_event)
	var secs: Variant = Game.opt("deputy-secs")
	if secs != null:
		_long_end = maxi(1800, int(str(secs)) * 60)
		_scenario = str(Game.opt("deputy-scenario", SCENARIO_TRY_AFTER))
		if _scenario != SCENARIO_TRY_AFTER and _scenario != SCENARIO_SILENT and _scenario != SCENARIO_COMPUTER and _scenario != SCENARIO_DOCKED:
			_scenario = SCENARIO_TRY_AFTER
		if _scenario == SCENARIO_COMPUTER:
			print("deputy_check: long part [%s], no human orders and no deputy, looking at %d s" % [_scenario, _long_end / 60])
		else:
			print("deputy_check: long part [%s], the human seat goes silent at 5:00, looking at %d s" % [_scenario, _long_end / 60])
		return
	_timer_cases()
	_controls_cases()
	_present_cases()
	_away_cases()
	_play_cases()
	_own_end_cases()
	_replay_cases()
	_seat_cases()
	_marks_cases()
	_mutiny_cases()
	_hook_cases()
	# The card's cells and the strip need the HUD (the option --force-hud makes one without a window).
	if Game.opt("force-hud") != null:
		_tally.clear()
		w.set_physics_process(true)
		_ui_wait = true
		_ui_t0 = Time.get_ticks_msec()
		return
	print("deputy_check: ui part skipped (no --force-hud)")
	print("deputy_check: %d failures (%d checks)" % [_fails, _checks])
	get_tree().quit()


## The long part: step the launched match in chunks, the scripted human seat acting until 5:00. A match that is decided
## before the time asked for passes only if the human team won it (the last look is only read for "the deputy was on").
func _physics_process(_dt: float) -> void:
	if _long_end == 0 or world == null:
		return
	var team := world.human_team
	var ts: TeamState = world.teams[team]
	for i in 600:
		if world.phase != "play":
			var won := world.winner == team
			print("deputy_check: long [%s] seed %s: the match was decided at tick %d, winner team %d, the human team (%d) %s" % [_scenario, str(Game.opt("seed", "?")), world.tick_count, world.winner, team, "WON" if won else "LOST"])
			# In the two try-after scenarios a lost match is a result (the line above says WON or LOST), not a failure; the
			# silent and computer scenarios keep the old rule.
			if not _is_try_after():
				_check("long: the match decided at tick %d was won by team %d, not by the human team (%d) (a lost match fails whatever the last look showed)" % [world.tick_count, world.winner, team], won)
			if not _look.is_empty() and _scenario != SCENARIO_COMPUTER:
				_check("long: the deputy was on at the last look (tick %d)" % int(_look["tick"]), bool(_look["on"]))
			if _look.is_empty():
				_print_look(0, 0)
			else:
				_print_look(int(_look["fleet"]), int(_look["limit"]))
			_print_gate(true, won, "none" if _look.is_empty() else "", int(_look["fleet"]) if not _look.is_empty() else 0, int(_look["limit"]) if not _look.is_empty() else 0)
			_finish_long()
			return
		if world.tick_count % 600 == 0:
			if world.tick_count == 0 and _is_try_after():
				_human_deputy(world, "balanced")
			if world.tick_count < 18000 and _scenario != SCENARIO_COMPUTER:
				world.orders.submit(Order.make(OrderKinds.DRONE, team, Rules.ADMIRAL_SEAT, true, {"node": ""}))
			if _scenario == SCENARIO_DOCKED and world.tick_count >= 18000:
				_dock_seat()
			var prod := ts.production
			var dep := world.orders.deputy as Deputy
			_look = {"tick": world.tick_count, "fleet": prod.capacity.alive() + prod.ships_in_list(), "limit": prod.capacity.limit(), "done": ts.done.size(), "on": dep != null and dep.preset != "off", "idle": dep.absence.ticks_away() if dep != null else 0, "ship": world.human != null and world.human.ship != null, "why": dep.absence.last_why if dep != null else ""}
		world._physics_process(1.0 / 60.0)
		if _is_try_after():
			_watch_seat()
		if world.tick_count == 18000:
			_done300 = ts.done.size()
		if world.tick_count >= _long_end:
			var prod2 := ts.production
			var d := world.orders.deputy as Deputy
			var now := {"tick": world.tick_count, "fleet": prod2.capacity.alive() + prod2.ships_in_list(), "limit": prod2.capacity.limit(), "done": ts.done.size(), "on": d != null and d.preset != "off"}
			if d == null:
				print("deputy_check: long [%s] seed %s: fleet %d of %d, research done %d at 5:00 and %d now" % [_scenario, str(Game.opt("seed", "?")), int(now["fleet"]), int(now["limit"]), _done300, int(now["done"])])
			else:
				print("deputy_check: long [%s] seed %s: fleet %d of %d, research done %d at 5:00 and %d now, deputy %s, away %s" % [_scenario, str(Game.opt("seed", "?")), int(now["fleet"]), int(now["limit"]), _done300, int(now["done"]), d.preset, str(d.away)])
			_print_look(int(now["fleet"]), int(now["limit"]))
			_print_gate(false, false, "", int(now["fleet"]), int(now["limit"]))
			_judge(now)
			_finish_long()
			return


## The long part's three checks on the look `v` ({tick, fleet, limit, done, on}): the deputy is on (not asked in the
## computer scenario, which has none), the fleet is at least 30 percent of the limit, and more research is done than at 5:00.
func _judge(v: Dictionary) -> void:
	if _scenario != SCENARIO_COMPUTER:
		_check("long: the deputy is on", bool(v["on"]))
	_check("long: the fleet is at least 30 percent of the limit (%d of %d)" % [int(v["fleet"]), int(v["limit"])], int(v["fleet"]) * 100 >= int(v["limit"]) * 30)
	_check("long: more research is done than at 5:00 (%d against %d)" % [int(v["done"]), _done300], int(v["done"]) > _done300)

## Print the one "look" line of the long part (test code only, it reads the match and changes nothing): the tick, the fleet
## `fleet` of `limit`, `ai_acts_seat` and `ai_acts_solo` for team 0 (AdmiralWeak), then for each team its
## mothership hull in percent, kills, waypoints placed (0 when the order counters hold none), field trips of its computer
## Admiral (0 when it has none), and the usage counters of the match.
func _print_look(fleet: int, limit: int) -> void:
	var counts: Dictionary = world.orders.counters()
	var parts: Array[String] = []
	for t in 2:
		var ms := world.mothership(t)
		var pct := roundi(ms.hull_frac() * 100.0) if is_instance_valid(ms) else 0
		var way := int(((counts.get("t%d" % t, {}) as Dictionary).get("WAYPOINT", {}) as Dictionary).get("ok", 0))
		var ai := world.admiral_ai[t] as AdmiralAI
		var trips := ai.field.trips.size() if ai != null and ai.field != null else 0
		parts.append("team %d: mothership %d%%, kills %d, waypoints %d, field trips %d" % [t, pct, world.teams[t].kills, way, trips])
	print("deputy_check: look [%s] seed %s tick %d: fleet %d of %d, ai_acts_seat %s, ai_acts_solo %s, %s, usage %s" % [_scenario, str(Game.opt("seed", "?")), world.tick_count, fleet, limit, str(AdmiralWeak.ai_acts_seat(world, 0)).to_lower(), str(AdmiralWeak.ai_acts_solo(world, 0)).to_lower(), ", ".join(parts), JSON.stringify(Game.usage)])


## Print the one gate line of the long part (test code only, it reads the match and changes nothing, draws no random number):
## "deputy_check: gate [scenario] seed n: PASS|FAIL, result, fleet f of limit (p%), waypoints w, trips t". `decided` says the
## match ended before the time asked for (`won` then says who won it); `fleet` of `limit` is the last look's fleet ("none"
## in `none_word` when the decided match had no look). PASS holds exactly when the match was never lost and it was either
## won or still on at the given time with at least 30 percent of the fleet kept. `w` is the number of WAYPOINT orders the
## human team's deputy seat sent and `t` the field trips of that team's computer Admiral (both "not in log" only when the
## team has no computer Admiral to read).
func _print_gate(decided: bool, won: bool, none_word: String, fleet: int, limit: int) -> void:
	var team := world.human_team
	var ai := world.admiral_ai[team] as AdmiralAI
	var way := str(_n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.WAYPOINT)) if ai != null else "not in log"
	var trips := str(ai.field.trips.size()) if ai != null and ai.field != null else "not in log"
	var result := ""
	var passed := false
	if decided:
		result = ("WON at %d s" if won else "LOST at %d s") % roundi(world.time)
		# A loss in the two try-after scenarios is a match result, never a gate FAIL (the result words say WON or LOST).
		passed = won or _is_try_after()
	else:
		result = "undecided at %d s" % (_long_end / 60)
		passed = fleet * 100 >= limit * 30
	var fleet_text := "fleet %s" % none_word if none_word != "" else "fleet %d of %d (%d%%)" % [fleet, limit, roundi(float(fleet) * 100.0 / float(limit)) if limit > 0 else 0]
	print("deputy_check: gate [%s] seed %s: %s, %s, %s, waypoints %s, trips %s" % [_scenario, str(Game.opt("seed", "?")), "PASS" if passed else "FAIL", result, fleet_text, way, trips])


## The UI part waits for the HUD and the command view of the launched match, then runs; 150 s of real time at most.
func _process(_dt: float) -> void:
	if not _ui_wait or _ui_started or world == null:
		return
	if Time.get_ticks_msec() - _ui_t0 > 150000:
		print("deputy_check: ui part timed out")
		_check("ui: the HUD and the command view came up", false)
		_ui_started = true
		print("deputy_check: %d failures (%d checks)" % [_fails, _checks])
		get_tree().quit()
		return
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or hud.command_view == null or world.human == null or world.phase != "play":
		return
	_ui_started = true
	_ui_cases(hud)


## True for the two scenarios in which the human sets Balanced at tick 0: "tryafter" and the docked-away one.
func _is_try_after() -> bool:
	return _scenario == SCENARIO_TRY_AFTER or _scenario == SCENARIO_DOCKED


## The docked-away scenario: at each 600-tick look from 5:00 on, while the deputy does not count the human as away, dock the seat's own ship if it still flies under the human's PlayerController (World.try_dock from anywhere), and print one "dock" line per look: the seat's state before, whether the dock was made, the state after, and whether the seat is the human's own pilot record (the first look reads docked true; a later look, with the seat docked already, reads docked false).
func _dock_seat() -> void:
	var dep := world.orders.deputy as Deputy
	var seat := world.admiral_profile[world.human_team] as PilotProfile
	if dep == null or dep.away or seat == null:
		return
	var before: String = seat.state
	var docked := false
	if seat.state == "flying" and seat.ship != null and seat.ship.controller is PlayerController:
		docked = world.try_dock(seat.ship, true)
	print("deputy_check: dock [%s] seed %s tick %d: seat %s before, docked %s, seat %s after, same as the human record %s" % [_scenario, str(Game.opt("seed", "?")), world.tick_count, before, str(docked).to_lower(), seat.state, str(seat == world.human).to_lower()])


## The docked-away scenario (reads only: it changes nothing of the match and draws no random number). Once the deputy counts the human as away: print one "awaystart" line at the first tick (the seat's state, whether it has a ship, the team's trips so far) and count one check that the seat does not read flying then; then, at most 12 times, print a "trigger" line at a half-second tick when the human team's computer Admiral's field has a trigger on (the first such tick, then at most one per 600 ticks), with the seat's state and the field's own gate fields.
func _watch_seat() -> void:
	var dep := world.orders.deputy as Deputy
	if dep == null or not dep.away:
		return
	var team := world.human_team
	var seat := world.admiral_profile[team] as PilotProfile
	var ai := world.admiral_ai[team] as AdmiralAI
	var seat_state: String = seat.state if seat != null else "-"
	var has_ship := seat != null and seat.ship != null
	var trips := ai.field.trips.size() if ai != null and ai.field != null else 0
	if not _away_seen:
		_away_seen = true
		_away_state = seat_state
		if _scenario == SCENARIO_DOCKED:
			_check("docked-away: the seat does not read flying at the away start (it reads %s)" % seat_state, seat_state != "flying")
		print("deputy_check: awaystart [%s] seed %s tick %d: seat %s, ship %s, trips %d" % [_scenario, str(Game.opt("seed", "?")), world.tick_count, seat_state, str(has_ship).to_lower(), trips])
	# The trigger lines are the docked-away scenario's only.
	if _scenario != SCENARIO_DOCKED or _trig_n >= 12 or ai == null or ai.field == null or world.tick_count % 30 != 0:
		return
	var f := ai.field
	var why := f.trigger(world.teams[team])
	if why == "":
		return
	if _trig_n > 0 and world.tick_count % 600 != 0:
		return
	_trig_n += 1
	var ms := f.view.own_ms()
	var ms_ok := ms != null and ms.alive
	var ms_avail := ms != null and ms.available()
	print("deputy_check: trigger [%s] seed %s tick %d t=%.1f: reason %s, down %d, seat %s, ship %s, on_trip %s, trips %d, cd_ok %s, chair %s, may_fly %s, brain_null %s, enabled %s, ms_ok %s, ms_avail %s" % [_scenario, str(Game.opt("seed", "?")), world.tick_count, world.time, why, f.pilots_down(), seat_state, str(has_ship).to_lower(), str(f.on_trip).to_lower(), trips, str(world.time >= f.cooldown_until).to_lower(), str(f.chair_needed()).to_lower(), str(f._deputy_may_fly()).to_lower(), str(f.brain == null).to_lower(), str(f.enabled).to_lower(), str(ms_ok).to_lower(), str(ms_avail).to_lower()])


## The try-after scenarios' takeover check (reads only): at the end the human team's computer Admiral made at least one field trip
## when the seat reached the away start flying (the takeover) or docked (the docked path). A match decided before the away start
## and a try-after seat that did not read flying at the away start are results, not failures.
func _takeover_long_check() -> void:
	if not _is_try_after():
		return
	var ai := world.admiral_ai[world.human_team] as AdmiralAI
	var trips := ai.field.trips.size() if ai != null and ai.field != null else 0
	var seed_word := str(Game.opt("seed", "?"))
	if not _away_seen:
		print("deputy_check: takeover [%s] seed %s: no away start: match decided at tick %d" % [_scenario, seed_word, world.tick_count])
		return
	if _scenario == SCENARIO_TRY_AFTER and _away_state != "flying":
		print("deputy_check: takeover [%s] seed %s: no takeover possible: seat %s at the away start" % [_scenario, seed_word, _away_state])
		return
	_check("takeover: team 0 field trips above 0 at the end (seed %s: %d trips)" % [seed_word, trips], trips > 0)


## The most destroyed trips in a row the deputy may make while it flies the seat (a check constant, not a feel value).
const MAX_DESTROYED_IN_ROW := 3


## The streak check (reads only): the longest run of consecutive destroyed trips in the human team's computer Admiral's field trips list (in list order; a trip that ended docked, handed_back or any other way resets the count). In the three deputy scenarios it always prints one line with the count and fails above MAX_DESTROYED_IN_ROW. In the computer scenario, which has no deputy, it prints the same line marked "not judged" and fails nothing.
func _streak_check() -> void:
	var ai := world.admiral_ai[world.human_team] as AdmiralAI
	var run := 0
	var best := 0
	if ai != null and ai.field != null:
		for t in ai.field.trips:
			var ended: String = str((t as Dictionary).get("ended", ""))
			if ended == "destroyed":
				run += 1
				best = maxi(best, run)
			else:
				run = 0
	var seed_word := str(Game.opt("seed", "?"))
	if _scenario == SCENARIO_COMPUTER:
		print("deputy_check: streak [%s] seed %s: %d destroyed in a row (not judged: no deputy in this scenario)" % [_scenario, seed_word, best])
		return
	print("deputy_check: streak [%s] seed %s: %d destroyed in a row" % [_scenario, seed_word, best])
	_check("takeover: no more than %d destroyed trips in a row while the deputy flies the seat (seed %s: %d in a row)" % [MAX_DESTROYED_IN_ROW, seed_word, best], best <= MAX_DESTROYED_IN_ROW)


## Print the last line of the long part and quit.
func _finish_long() -> void:
	_streak_check()
	_takeover_long_check()
	if _scenario == SCENARIO_DOCKED:
		world.end_field_trips("match_end")
	print("deputy_check: %d failures (%d checks)" % [_fails, _checks])
	get_tree().quit()


# --- helpers ---------------------------------------------------------------------------------------------

## Count one check; print a FAIL line when it did not hold.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## A new match in the seat of a human Admiral, built from the world scene and paused (the check steps it). `quiet` leaves
## the computer pilots out (the timer cases need no fighting). The random numbers start from the same seed every time.
func _new_world(quiet: bool) -> World:
	if quiet:
		Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	w.setup("admiral")
	if quiet:
		Game.options.erase("no-pilots")
	Game.world = world
	_tally.clear()
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## Step `w` by `n` ticks.
func _step(w: World, n: int) -> void:
	for i in n:
		w._physics_process(1.0 / 60.0)


## The human gives an order of the Admiral's seat (a drone) from the screen's door; returns the queue's answer.
func _human_drone(w: World) -> String:
	return w.orders.submit(Order.make(OrderKinds.DRONE, w.human_team, Rules.ADMIRAL_SEAT, true, {"node": ""}))


## The human sets the deputy through the DEPUTY order.
func _human_deputy(w: World, word: String) -> String:
	return w.orders.submit(Order.make(OrderKinds.DEPUTY, w.human_team, Rules.ADMIRAL_SEAT, true, {"preset": word}))


## Count a record of the stream (order_done, order_refused, seat_open) while a match is stepped.
func _on_event(rec: Dictionary) -> void:
	var k := str(rec.get("kind", ""))
	var data: Dictionary = rec.get("data", {})
	var key := ""
	if k == "order_done" or k == "order_refused":
		key = "%d:%d:%s" % [int(rec.get("team", -1)), int(data.get("seat", 0)), str(data.get("kind", ""))]
	elif k == "seat_open":
		key = "open:%d" % int(rec.get("team", -1))
	if key != "":
		_tally[key] = int(_tally.get(key, 0)) + 1


## How many orders of `kind` the records heard so far show for `team` and `seat`.
func _n(team: int, seat: int, kind: String) -> int:
	return int(_tally.get("%d:%d:%s" % [team, seat, kind], 0))


## The kinds of the orders heard for `team` and `seat`, sorted.
func _kinds(team: int, seat: int) -> Array:
	var out := []
	for key: String in _tally:
		var parts := key.split(":")
		if parts.size() == 3 and int(parts[0]) == team and int(parts[1]) == seat:
			out.append(parts[2])
	out.sort()
	return out


## How many orders of every kind heard for `team` and `seat`.
func _seat_total(team: int, seat: int) -> int:
	var n := 0
	for k: String in _kinds(team, seat):
		n += _n(team, seat, k)
	return n


## The deputy of match `w`.
func _dep(w: World) -> Deputy:
	return w.orders.deputy


## How many seat-open records were heard for `team`.
func _opens(team: int) -> int:
	return int(_tally.get("open:%d" % team, 0))


# --- the timer ----------------------------------------------------------------------------------------------

## The deputy is made on a human Admiral's team only; the timer switches it on at tick 5,400; the seat-open event.
func _timer_cases() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	_check("timer: a human Admiral's match has a deputy, off at the start", d != null and d.preset == "off" and not d.away and w.admiral_ai[team] == null)
	_check("timer: the other team has no deputy business and keeps its computer Admiral", w.admiral_ai[1 - team] != null)
	_check("timer: the DEPUTY order has a handler and is applied next", w.orders.has_applier(OrderKinds.DEPUTY) and OrderKinds.APPLIES[OrderKinds.DEPUTY] == "next")
	var away_after := Absence.AWAY_TICKS
	_step(w, away_after - 1)
	_check("timer: one tick short of AWAY_TICKS with no input leaves the deputy off", d.preset == "off" and not d.away and w.admiral_ai[team] == null)
	_check("timer: no seat-open event before 5,400 ticks of absence", _opens(team) == 0)
	_step(w, 1)
	_check("timer: tick AWAY_TICKS switches it on with Balanced", d.preset == "balanced" and d.away and w.admiral_ai[team] != null and (w.admiral_ai[team] as AdmiralAI).deputy == d, "%s %s" % [d.preset, str(d.away)])
	var ai := w.admiral_ai[team] as AdmiralAI
	_check("timer: away it plays the fleet layer too (switch on, layer made)", ai.fleet != null and ai.profile.on("fleet_play") and ai.profile.profile_name == "balanced")
	_check("timer: one seat-open event at 5,400 ticks, the tick of the switch-on", _opens(team) == 1, str(_opens(team)))
	_step(w, 300)
	_check("timer: and not again while the absence goes on", _opens(team) == 1, str(_opens(team)))
	# Input ends the absence; a new absence files the event again.
	_human_drone(w)
	_step(w, 3)
	_check("timer: the human's input hands the seat back (away over, fleet layer off, off again)", not d.away and not d.sent_open and w.admiral_ai[team] == null)
	d.absence.last_input = w.tick_count - Absence.OPEN_TICKS
	_step(w, 2)
	_check("timer: a new absence of 5,400 ticks files the event once more", _opens(team) == 2 and d.away, str(_opens(team)))
	_step(w, 120)
	_check("timer: and once only", _opens(team) == 2, str(_opens(team)))
	_drop(w)
	# A human order at tick 1,700 moves the switch-on to AWAY_TICKS after the order took effect.
	w = _new_world(true)
	team = w.human_team
	d = _dep(w)
	_step(w, 1700)
	_human_drone(w)
	_step(w, away_after - 1700)
	_check("timer: an order at tick 1,700 means no switch-on at AWAY_TICKS", d.preset == "off" and not d.away, d.preset)
	_step(w, 1700 + Order.INPUT_DELAY - 1)
	_check("timer: and still none one tick before AWAY_TICKS after the order", d.preset == "off" and not d.away, d.preset)
	_step(w, 1)
	_check("timer: on AWAY_TICKS after the order took effect", d.preset == "balanced" and d.away and w.tick_count == 1700 + Order.INPUT_DELAY + away_after, "%s at tick %d" % [d.preset, w.tick_count])
	_drop(w)
	# A camera move does not reset the count.
	w = _new_world(true)
	d = _dep(w)
	_step(w, 1700)
	if w.camera != null:
		(w.camera as Node2D).position += Vector2(900.0, 0.0)
	_step(w, away_after - 1700)
	_check("timer: a camera move at tick 1,700 does not reset it: on at AWAY_TICKS", d.preset == "balanced" and d.away, d.preset)
	_drop(w)


## The flying controls: the order queue's hook, held controls, one-off requests, the aim point that does not count, the coast.
func _controls_cases() -> void:
	var w := _new_world(true)
	var d := _dep(w)
	var ship := Ship.new()
	_step(w, 1700)
	w.orders.record_controls(ship)
	_check("controls: idle controls of a ship are no input", d.absence.last_input == 0, str(d.absence.last_input))
	ship.controls.forward = 1.0
	w.orders.record_controls(ship)
	_check("controls: the order queue hands the controls to the deputy (forward counts)", d.absence.last_input == 1700, str(d.absence.last_input))
	_step(w, Absence.AWAY_TICKS - 1700)
	_check("controls: a control at tick 1,700 means no switch-on at AWAY_TICKS", d.preset == "off" and not d.away)
	_step(w, 1700)
	_check("controls: and on AWAY_TICKS after it", d.preset == "balanced" and d.away, d.preset)
	ship.free()
	_drop(w)
	# The stopwatch on its own, the clock written by hand.
	w = _new_world(true)
	var ab := Absence.new(w, w.human_team)
	var c := ShipControls.new()
	w.tick_count = 10
	ab.note_controls(c)
	ab.note_controls(c)
	_check("controls: two idle looks are no input", ab.last_input == 0, str(ab.last_input))
	w.tick_count = 11
	c.forward = 1.0
	ab.note_controls(c)
	_check("controls: thrust is input", ab.last_input == 11)
	w.tick_count = 12
	ab.note_controls(c)
	_check("controls: thrust held counts on every tick it is held", ab.last_input == 12)
	w.tick_count = 13
	c.forward = 0.0
	ab.note_controls(c)
	_check("controls: letting go is one change", ab.last_input == 13)
	w.tick_count = 14
	ab.note_controls(c)
	_check("controls: and the idle look after it is none", ab.last_input == 13)
	w.tick_count = 15
	c.aim_point = Vector2(900.0, 0.0)
	ab.note_controls(c)
	_check("controls: an aim point that moves a long way (the camera moved) is no input", ab.last_input == 13, str(ab.last_input))
	w.tick_count = 20
	c.special = true
	ab.note_controls(c)
	_check("controls: a one-off request is input", ab.last_input == 20)
	c.special = false
	c.focus_request = Rules.FOCUS_FRONT
	w.tick_count = 21
	ab.note_controls(c)
	_check("controls: so is a shield request", ab.last_input == 21)
	c.focus_request = -1
	ab.note_controls(c)
	w.tick_count = 30
	w.view_open = true
	c.forward = 1.0
	c.fire = true
	ab.note_controls(c)
	_check("controls: a ship that coasts under the command view is no input", ab.last_input == 21, str(ab.last_input))
	w.view_open = false
	_drop(w)


## While the human is present: the deputy sends builds and research and nothing that is the human seat's.
func _present_cases() -> void:
	var w := _new_world(false)
	var team := w.human_team
	var d := _dep(w)
	var mem := MemLog.new()
	w.orders.log = mem
	var human_orders := 0
	_check("present: the DEPUTY order is taken (Balanced)", _human_deputy(w, "balanced") == "")
	human_orders += 1
	for t in Absence.AWAY_TICKS + 1200:
		if t % 600 == 0 and t > 0:
			_human_drone(w)
			human_orders += 1
		if t == 3 and w.admiral_ai[team] != null:
			# The field forced on: a present deputy must still take no trip.
			(w.admiral_ai[team] as AdmiralAI).field.force_reason = "forced"
		w._physics_process(1.0 / 60.0)
	var ai := w.admiral_ai[team] as AdmiralAI
	_check("present: the deputy runs Balanced and never went away", d.preset == "balanced" and not d.away and ai != null and ai.deputy == d)
	_check("present: the fleet layer is off while the human is there", ai != null and ai.fleet == null)
	var sent := _kinds(team, OrderKinds.DEPUTY_SEAT)
	var builds := _n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.DRONE) + _n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.RESEARCH) + _n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.MODULE)
	_check("present: the deputy sends builds and research (%s)" % str(sent), builds > 0)
	for kind: String in [OrderKinds.WAYPOINT, OrderKinds.SIEGE, OrderKinds.MOTHERSHIP_MOVE, OrderKinds.DEPUTY]:
		_check("present: no %s order from the deputy" % kind, _n(team, OrderKinds.DEPUTY_SEAT, kind) == 0)
	for kind: String in OrderKinds.SQUADRON_KINDS:
		_check("present: no %s squadron order from the deputy while the human is there" % kind, _n(team, OrderKinds.DEPUTY_SEAT, kind) == 0)
	var counts := w.orders.counters()
	var row: Dictionary = (counts.get("t%d" % team, {}) as Dictionary)
	for kind: String in [OrderKinds.WAYPOINT, OrderKinds.SIEGE, OrderKinds.MOTHERSHIP_MOVE]:
		_check("present: the queue's counters show no %s on the human team" % kind, not row.has(kind) or int((row[kind] as Dictionary).get("submitted", 0)) == 0)
	_check("present: the waypoint timer ran (the step was reached) and placed nothing", ai != null and ai.waypoint_t > 0.0 and ai.waypoint_t <= ai.profile.f("waypoint_gap_s"), str(ai.waypoint_t if ai != null else -1.0))
	_check("present: no field trip", ai != null and ai.field.trips.is_empty())
	_check("present: no brain was made for the human's Admiral profile (the brain is made lazily, only for an away trip)", not w.pilot_ai.has(w.admiral_profile[team]))
	# The seat marks.
	_check("seat: the deputy sent orders in this run", _seat_total(team, OrderKinds.DEPUTY_SEAT) > 0)
	_check("seat: the human's own orders are the only seat-5 orders (the deputy's have not taken the Admiral's seat)", _seat_total(team, Rules.ADMIRAL_SEAT) == human_orders, "%d against %d" % [_seat_total(team, Rules.ADMIRAL_SEAT), human_orders])
	var deputy_lines := 0
	var wrong := 0
	var human_lines := 0
	for line in mem.lines:
		var parts := line.split(" ")
		if parts.size() < 9 or parts[2] != str(team):
			continue
		if parts[3] == str(OrderKinds.DEPUTY_SEAT):
			deputy_lines += 1
			if parts[4] != "a":
				wrong += 1
		elif parts[3] == str(Rules.ADMIRAL_SEAT):
			human_lines += 1
			if parts[4] != "h":
				wrong += 1
	_check("seat: every deputy order is logged with seat -1 and the \"a\" marker (%d lines)" % deputy_lines, deputy_lines > 0 and wrong == 0, "%d lines, %d wrong" % [deputy_lines, wrong])
	_check("seat: the human's orders are logged with seat 5 and the \"h\" marker (%d lines)" % human_lines, human_lines > 0)
	_check("seat: the yard's items bought by the deputy carry the seat -1", _yard_seats_ok(w, team))
	_drop(w)


## Is every ship still in `team`'s build list one the deputy bought (the human bought none in the run)? Items of
## the other kinds are made with the Admiral's seat whoever orders them, so only ships are looked at.
func _yard_seats_ok(w: World, team: int) -> bool:
	var ts: TeamState = w.teams[team]
	for it: Dictionary in ts.production.items:
		if str(it.get("kind", "")) == Production.SHIP and int(it.get("seat", Rules.ADMIRAL_SEAT)) != OrderKinds.DEPUTY_SEAT:
			return false
	return true


## While the human is away: the fleet layer, none of the human seat's orders, and the hand-back.
func _away_cases() -> void:
	var w := _new_world(false)
	var team := w.human_team
	var d := _dep(w)
	_step(w, Absence.AWAY_TICKS + 2700)
	var ai := w.admiral_ai[team] as AdmiralAI
	_check("away: the silent seat switched the deputy on with Balanced", d.preset == "balanced" and d.away and ai != null)
	_check("away: its fleet layer exists", ai != null and ai.fleet != null)
	# The waypoint and the siege are the away deputy's now (the cases of _play_cases); the mothership move never is.
	_check("away: still no %s order from the deputy" % OrderKinds.MOTHERSHIP_MOVE, _n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.MOTHERSHIP_MOVE) == 0)
	_check("away: no order of the Admiral's seat on the human team", _seat_total(team, Rules.ADMIRAL_SEAT) == 0, str(_seat_total(team, Rules.ADMIRAL_SEAT)))
	# A field trip is the away deputy's now: any trip that opened is the human seat's own record with a hull.
	_check("away: a field trip, if one opened, is the Admiral seat's own and has a hull", ai != null and ai.field.trips.size() <= 1 and (ai.field.trips.is_empty() or str((ai.field.trips[0] as Dictionary)["hull"]) != ""))
	_check("away: the deputy sent orders (%s)" % str(_kinds(team, OrderKinds.DEPUTY_SEAT)), _seat_total(team, OrderKinds.DEPUTY_SEAT) > 0)
	_drop(w)
	# The first input after being away: the fleet layer off; the seat goes back to the human's setting (off, nothing chosen).
	w = _new_world(true)
	team = w.human_team
	d = _dep(w)
	_step(w, Absence.AWAY_TICKS + 1)
	_check("away: (second match) away at tick AWAY_TICKS + 1 with the layer on", d.away and (w.admiral_ai[team] as AdmiralAI).fleet != null)
	_human_drone(w)
	_step(w, 3)
	_check("away: the first human input ends the absence, the layer is gone and the deputy is off again (nothing was chosen)", not d.away and w.admiral_ai[team] == null and d.preset == "off")
	_drop(w)
	# With a preset chosen, the deputy stays on that preset and only the fleet layer goes off.
	w = _new_world(true)
	team = w.human_team
	d = _dep(w)
	_human_deputy(w, "attack")
	_step(w, Absence.AWAY_TICKS + 1 + 5)
	var ai2 := w.admiral_ai[team] as AdmiralAI
	_check("away: a chosen preset (Attack) stays on while away, with the layer on", d.away and d.preset == "attack" and ai2 != null and ai2.fleet != null and ai2.profile.profile_name == "attack", d.preset)
	_human_drone(w)
	_step(w, 3)
	_check("away: back, it keeps the chosen preset and loses the fleet layer", not d.away and d.preset == "attack" and w.admiral_ai[team] != null and (w.admiral_ai[team] as AdmiralAI).fleet == null)
	_human_deputy(w, "off")
	_step(w, 2)
	_check("away: the DEPUTY order off removes it", d.preset == "off" and w.admiral_ai[team] == null and d.chosen == "off")
	_human_deputy(w, "reckless")
	_step(w, 2)
	var refused: Dictionary = ((w.orders.counters().get("t%d" % team, {}) as Dictionary).get(OrderKinds.DEPUTY, {"refused": {}}) as Dictionary)["refused"]
	_check("away: a word that is no preset is refused and changes nothing", d.preset == "off" and w.admiral_ai[team] == null and int(refused.get("value", 0)) == 1, str(refused))
	_drop(w)


## The replay property, and a match whose deputy is never made.
func _replay_cases() -> void:
	var ticks := []
	for run in 2:
		var w := _new_world(true)
		var d := _dep(w)
		_step(w, 100)
		_human_drone(w)
		var first := -1
		for t in Absence.AWAY_TICKS + 300:
			w._physics_process(1.0 / 60.0)
			if d.away and first < 0:
				first = w.tick_count
		ticks.append(first)
		_drop(w)
	_check("replay: the same scripted input switches the deputy on at the same tick twice (%s)" % str(ticks), ticks[0] == ticks[1] and ticks[0] == 100 + 1 + Absence.AWAY_TICKS, str(ticks))
	# A deputy that is never made sends nothing.
	var w2 := _new_world(true)
	var team := w2.human_team
	var d2 := _dep(w2)
	var quiet_ticks := Absence.AWAY_TICKS + 300
	for t in quiet_ticks:
		if t % 500 == 0:
			_human_drone(w2)
		w2._physics_process(1.0 / 60.0)
	var counts := w2.orders.counters()
	var row: Dictionary = (counts.get("t%d" % team, {}) as Dictionary)
	_check("replay: with no deputy made the human team's counters hold only the scripted drone orders", row.keys() == [OrderKinds.DRONE] and int((row[OrderKinds.DRONE] as Dictionary)["submitted"]) == ceili(float(quiet_ticks) / 500.0), str(row))
	_check("replay: and the deputy sent nothing", d2.preset == "off" and _seat_total(team, OrderKinds.DEPUTY_SEAT) == 0)
	_drop(w2)


## The marks the lists show: the seat-open alert has its words, a refusal of the deputy's order is an alert of its own
## that says "deputy", the build list's row tag reads the seat of the item when the snapshot holds it.
func _marks_cases() -> void:
	var al := AlertList.new(0)
	var open := al.on_event({"kind": "seat_open", "team": 0, "pos": null, "uid": 0, "data": {"seat": Rules.ADMIRAL_SEAT, "ticks": 5400}}, 100)
	_check("marks: the seat-open event is an alert with its own words", not open.is_empty() and str(open["text"]) == "Admiral inactive for 90s" and int(open["priority"]) == 9)
	var human := al.on_event({"kind": "order_refused", "team": 0, "pos": null, "uid": 0, "data": {"seat": Rules.ADMIRAL_SEAT, "reason": "money", "kind": "DRONE"}}, 200)
	var deputy := al.on_event({"kind": "order_refused", "team": 0, "pos": null, "uid": 0, "data": {"seat": OrderKinds.DEPUTY_SEAT, "reason": "money", "kind": "DRONE"}}, 210)
	_check("marks: a refusal of the deputy's order is an alert apart from the human's with the same reason", not human.is_empty() and not deputy.is_empty() and human["key"] != deputy["key"] and int(deputy["seat"]) == OrderKinds.DEPUTY_SEAT and int(human["seat"]) == Rules.ADMIRAL_SEAT, "%s | %s" % [str(human.get("key")), str(deputy.get("key"))])
	var feed := AlertFeed.new()
	_check("marks: the alert list says \"deputy\" on the deputy's refusal and not on the human's", feed.alert_text(deputy).contains("(deputy)") and feed.alert_text(deputy).begins_with("Refused: Need more funds") and not feed.alert_text(human).contains("deputy"), "%s | %s" % [feed.alert_text(deputy), feed.alert_text(human)])
	_check("marks: the seat-open alert reads plainly", feed.alert_text(open) == "Admiral inactive for 90s", feed.alert_text(open))
	feed.free()
	_check("marks: the build list's row tag says deputy for the deputy's seat only", ProductionRow.seat_tag({"seat": OrderKinds.DEPUTY_SEAT}).contains("deputy") and ProductionRow.seat_tag({"seat": Rules.ADMIRAL_SEAT}) == "" and ProductionRow.seat_tag({}) == "")


## After a mutiny the team has a computer Admiral and the human sits as a pilot: the deputy must issue no order and must
## not replace the new Admiral, whether it was away or not. The swap is done by hand as Mutiny.swap does it for a human
## Admiral (the team's admiral kind, the human role and a fresh AdmiralAI), because the mutiny rule is off in this match.
func _mutiny_cases() -> void:
	# The human gave an order (not away), the chair passes, then AWAY_TICKS + 100 of silence: no switch-on, nobody replaced.
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	_step(w, 100)
	_human_drone(w)
	_step(w, 5)
	var fresh := _mutiny_swap(w, team)
	_step(w, Absence.AWAY_TICKS + 100)
	_check("mutiny: the deputy of a mutinied team does not switch on at the end of the silence", d.preset == "off" and not d.away, "%s %s" % [d.preset, str(d.away)])
	_check("mutiny: the new computer Admiral keeps the chair and has no deputy", w.admiral_ai[team] == fresh and fresh.deputy == null)
	_check("mutiny: the deputy issued no order", _seat_total(team, OrderKinds.DEPUTY_SEAT) == 0, str(_kinds(team, OrderKinds.DEPUTY_SEAT)))
	_drop(w)
	# The deputy was away and on when the chair passed: it hands nothing back and replaces nothing.
	w = _new_world(true)
	team = w.human_team
	d = _dep(w)
	_step(w, Absence.AWAY_TICKS + 1)
	var before := _seat_total(team, OrderKinds.DEPUTY_SEAT)
	_check("mutiny: (second match) the deputy is away and on before the chair passes", d.away and d.preset == "balanced")
	fresh = _mutiny_swap(w, team)
	_human_drone(w)
	_step(w, 600)
	_check("mutiny: the new computer Admiral stays after the old deputy's human acts, and the deputy sent no more orders", w.admiral_ai[team] == fresh and fresh.deputy == null and _seat_total(team, OrderKinds.DEPUTY_SEAT) == before, "%d against %d" % [_seat_total(team, OrderKinds.DEPUTY_SEAT), before])
	_drop(w)
	# The order of the human after the chair passed, through the queue and by hand: the deputy must change nothing.
	_mutiny_order_case(false, false)
	_mutiny_order_case(true, false)
	_mutiny_order_case(false, true)
	_mutiny_order_case(true, true)


## Do what Mutiny.swap does on a human Admiral's team (the admiral kind, the human's role, a fresh computer Admiral);
## returns the new Admiral.
func _mutiny_swap(w: World, team: int) -> AdmiralAI:
	var ts: TeamState = w.teams[team]
	ts.admiral = "ai"
	ts.admiral_docked = true
	var fresh := AdmiralAI.new(w, team)
	w.admiral_ai[team] = fresh
	w.human_role = "pilot"
	return fresh


## One match of the order cases after a mutiny: the chair passes to a new computer Admiral (_mutiny_swap) and then the human
## sends the DEPUTY order "attack", through the order queue (a player's only way) or, with `direct`, by calling the deputy's
## handler by hand. `away_before` makes the deputy on and away before the swap (else it is off and the human is present).
## The deputy's words must stay as they were (preset "balanced" when it was away, else "off"; chosen "off"; remembered
## "balanced"), the new Admiral keeps the chair with no deputy, and the handler called by hand answers with the seat text.
func _mutiny_order_case(away_before: bool, direct: bool) -> void:
	var tag := "mutiny: %s order, deputy %s before the swap:" % ["direct" if direct else "queued", "on and away" if away_before else "off"]
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	if away_before:
		_step(w, Absence.AWAY_TICKS + 1)
		_check("%s the deputy is away and on before the chair passes" % tag, d.away and d.preset == "balanced")
	else:
		_step(w, 100)
		_human_drone(w)
		_step(w, 5)
		_check("%s the deputy is off and the human is present before the chair passes" % tag, d.preset == "off" and not d.away)
	var fresh := _mutiny_swap(w, team)
	var answer := ""
	if direct:
		answer = d.apply_order({"settings": {"preset": "attack"}})
	else:
		_human_deputy(w, "attack")
		_step(w, 2)
	var want := "balanced" if away_before else "off"
	var kept: bool = w.admiral_ai[team] == fresh and fresh.deputy == null and d.preset == want and d.chosen == "off" and d.remembered == "balanced"
	_check("%s the new Admiral keeps the chair with no deputy, and the deputy's preset, chosen and remembered words stay (%s, off, balanced)" % [tag, want], kept, "preset %s, chosen %s, remembered %s, deputy of the Admiral: %s" % [d.preset, d.chosen, d.remembered, str((w.admiral_ai[team] as AdmiralAI).deputy)])
	if direct:
		_check("%s the handler answers with the seat text" % tag, answer == OrderKinds.TEXT_SEAT, answer)
	_drop(w)


## The feature hooks that are the human seat's own buttons and calls (the command assets, Fortify, the smart composition
## calls) act for a computer Admiral and for a deputy only while the human is away; the bounties act for a computer
## Admiral that is no deputy; the wards and the doctrine research are building and research and act for a deputy always.
## One match with the variants on: the deputy on with Balanced, first PRESENT (the human gives a drone order every 600
## ticks), then AWAY (AWAY_TICKS + 200 with no input). Each hook is read by what it does: a timer that moves only when its hook
## acts (read twice, 90 ticks apart; it counts as moved only when the two reads differ), Fortify by firing at a mothership
## that loses 6 percent of its hull in one step, the bounty think by the bounties it posts in one call. The computer
## team is the positive control in every row (it must act in both phases). The doctrine research has no timer that shows
## its gate, so it is pinned by AdmiralWeak.ai_acts (a function pin, not a behaviour read).
func _hook_cases() -> void:
	var saved: Dictionary = Game.variants.duplicate()
	Game.variants["orders"] = "on"
	Game.variants["bounties"] = "off"  # on in the standard rules, and it cannot run with "orders"
	Game.variants["assets"] = "on"
	Game.variants["fortify"] = "on"
	Game.variants["doctrine"] = "on"
	Game.variants["admiral_smart"] = "on"
	Game.variants["admiral_sinks"] = "fleet"
	var w := _new_world(true)
	Game.variants = saved
	var team := w.human_team
	var other := 1 - team
	var f := _hook_features(w)
	_check("hooks: the five features are installed with their variants on", f.size() == 5)
	if f.size() < 5:
		_drop(w)
		return
	var orders: AdmiralOrdersFeature = f["orders"]
	_human_deputy(w, "balanced")
	_hook_money(w)
	for i in 4:
		_human_drone(w)
		_step(w, 600)
	var d := _dep(w)
	_check("hooks: the deputy is on with Balanced, its Admiral has it and the human is present", d.preset == "balanced" and not d.away and w.admiral_ai[team] != null and (w.admiral_ai[team] as AdmiralAI).deputy == d)
	# A diagnostic, no check: what stops the old style of bounty think (the treasury, the live bounties, the cooldown, the lane).
	_bounty_diag(w, orders, team)
	_bounty_diag(w, orders, other)
	_hook_phase(w, f, "present")
	# The human's last input is now a few hundred ticks old; AWAY_TICKS + 200 of silence put the deputy away.
	_step(w, Absence.AWAY_TICKS + 200)
	_check("hooks: after AWAY_TICKS + 200 with no input the deputy is away", d.away)
	_hook_phase(w, f, "away")
	_drop(w)


## One phase of the hook cases in match `w` (`phase` is "present" or "away"): every row reads the deputy's team against the
## computer's. In the present phase a human drone order goes in right before each read and a read taken with the deputy
## away is a FAIL line ("not measured"), never counted as "not moved". In the away phase the deputy must be away.
func _hook_phase(w: World, f: Dictionary, phase: String) -> void:
	var team := w.human_team
	var other := 1 - team
	var d := _dep(w)
	var present := phase == "present"
	var orders: AdmiralOrdersFeature = f["orders"]
	# The timers: the smart admiral's call timer, the assets part's think timer, the sinks' ward timer.
	if present:
		_human_drone(w)
	_hook_money(w)
	var mv := _hook_moves(w, f)
	var measured := _hook_measured(d, present, phase + " timers")
	if measured:
		var a: Array = mv[team]
		var c: Array = mv[other]
		_check("hooks: %s: the computer team's three timers (call, assets, wards) all move (%s)" % [phase, str(c)], bool(c[0]) and bool(c[1]) and bool(c[2]))
		_check("hooks: %s: the smart admiral's call timer %s for the deputy's team (%s)" % [phase, "does not move" if present else "moves", str(a)], (not bool(a[0])) if present else bool(a[0]))
		_check("hooks: %s: the assets part's think timer %s for the deputy's team (%s)" % [phase, "does not move" if present else "moves", str(a)], (not bool(a[1])) if present else bool(a[1]))
		_check("hooks: %s: the sinks' ward timer moves for the deputy's team, no gate (%s)" % [phase, str(a)], bool(a[2]))
	# Fortify.
	if present:
		_human_drone(w)
	_hook_money(w)
	var fired := _fortify_fired(w, f)
	measured = _hook_measured(d, present, phase + " fortify")
	if measured:
		_check("hooks: %s: Fortify fires for the computer team at a 6 percent hull loss (the control)" % phase, bool(fired[other]))
		_check("hooks: %s: Fortify %s for the deputy's team at the same loss" % [phase, "does not fire" if present else "fires"], (not bool(fired[team])) if present else bool(fired[team]))
	# The doctrine research: a function pin.
	_check("hooks: %s: the doctrine research is not gated for the deputy's team (function pin: AdmiralWeak.ai_acts)" % phase, AdmiralWeak.ai_acts(w, team) and AdmiralWeak.ai_acts(w, other))
	# The bounty: the control first, then the deputy's team posts nothing (present and away).
	if present:
		_human_drone(w)
	var ctl := _bounty_posts(w, orders, other)
	_check("hooks: %s: the bounty think of the computer team posts one bounty (the control; posted %d, live %d)" % [phase, int(ctl[0]), int(ctl[1])], int(ctl[0]) == 1 and int(ctl[1]) == 1)
	var dep := _bounty_posts(w, orders, team)
	measured = _hook_measured(d, present, phase + " bounty")
	if measured:
		_check("hooks: %s: the bounty think of the deputy's team posts nothing (posted %d, live %d)" % [phase, int(dep[0]), int(dep[1])], int(dep[0]) == 0 and int(dep[1]) == 0)


## Is the human still in the state the phase needs ("present": not away; "away": away)? A FAIL line when not: the read is
## then not measured and nothing is counted as "not moved".
func _hook_measured(d: Deputy, present: bool, what: String) -> bool:
	var ok := (not d.away) if present else d.away
	_check("hooks: %s: the read was taken with the human %s (a read taken otherwise is not measured)" % [what, "present" if present else "away"], ok)
	return ok


## Give both teams plenty of money (the hooks think only with a treasury, and the deputy spends its own).
func _hook_money(w: World) -> void:
	for t in 2:
		(w.teams[t] as TeamState).treasury = 20000.0


## The features whose AI parts the hook cases watch, found through the match's tick hooks: "sinks", "smart", "orders",
## "assets" and "fortify" (one that is not installed is missing from the answer).
func _hook_features(w: World) -> Dictionary:
	var f := {}
	for h: Callable in w.tick_hooks:
		var o: Object = h.get_object()
		if o is AdmiralSinksFeature:
			f["sinks"] = o
		elif o is AdmiralSmartFeature:
			f["smart"] = o
		elif o is AdmiralOrdersFeature:
			f["orders"] = o
		elif o is AdmiralAssetsFeature:
			f["assets"] = o
		elif o is FortifyFeature:
			f["fortify"] = o
	return f


## The three timers that show a hook acting for `team`: the smart admiral's call timer, the assets part's think timer and
## the sinks' ward timer.
func _hook_timers(f: Dictionary, team: int) -> Array:
	var smart: AdmiralSmartFeature = f["smart"]
	var assets: AdmiralAssetsFeature = f["assets"]
	var sinks: AdmiralSinksFeature = f["sinks"]
	var part: AdmiralAssetsAI = assets.ai[team]
	return [float((smart._call_t as Array)[team]), part.think_t, float((sinks._ward_t as Array)[team])]


## Read both teams' timers, step 90 ticks, read again: per team, which of the three timers moved (the two reads differ).
func _hook_moves(w: World, f: Dictionary) -> Array:
	var a0 := _hook_timers(f, 0)
	var a1 := _hook_timers(f, 1)
	_step(w, 90)
	var b0 := _hook_timers(f, 0)
	var b1 := _hook_timers(f, 1)
	var out: Array = [[], []]
	for i in 3:
		(out[0] as Array).append(a0[i] != b0[i])
		(out[1] as Array).append(a1[i] != b1[i])
	return out


## Did Fortify fire for each team at a 6 percent hull loss? Per team: the cooldown is made ready, the mothership's hull is
## set to full, 7 s pass (the hull log is flat), the end time is read, the hull drops by 6 percent of its maximum in one
## step (over the 4 percent in 5 s of the first trigger), 3 s pass and the end time is read again. Returns [team 0 fired,
## team 1 fired].
func _fortify_fired(w: World, f: Dictionary) -> Array:
	var fort: FortifyFeature = f["fortify"]
	for t in 2:
		CommandOrders.reset_cooldown(w, "fortify", t)
		var ms0 := w.mothership(t)
		ms0.hull = ms0.hull_max
	_step(w, 420)
	var before: Array = [float(fort.until[0]), float(fort.until[1])]
	for t in 2:
		var ms1 := w.mothership(t)
		ms1.hull = ms1.hull_max * 0.94
	_step(w, 180)
	return [float(fort.until[0]) != float(before[0]), float(fort.until[1]) != float(before[1])]


## One bounty think of `team` with the five conditions set again right before it (both treasuries 20,000, the siege lane set
## to the lane of a built enemy turret that the team has seen, the bounty order ready, no live bounty, the think timer at
## zero). Returns [the bounties posted by that one call, the team's live bounties after it]; [-1, -1] when the match has
## no such turret.
func _bounty_posts(w: World, orders: AdmiralOrdersFeature, team: int) -> Array:
	_hook_money(w)
	var target: Turret = null
	for tu: Turret in w.turrets:
		if tu.team == 1 - team and tu.alive and tu.is_built() and tu.node != null and tu.node.lane != "":
			target = tu
			break
	if target == null:
		return [-1, -1]
	target.seen_mask |= 1 << team
	var ts := w.teams[team] as TeamState
	var lane_was := ts.siege_lane
	ts.siege_lane = target.node.lane
	CommandOrders.reset_cooldown(w, "bounty", team)
	orders.bounties = []
	orders._ai_t[team] = 0.0
	var before := int(Game.usage.get("bounties_posted", 0))
	orders._ai_think(team)
	var posted := int(Game.usage.get("bounties_posted", 0)) - before
	var live := orders.active_count(team)
	ts.siege_lane = lane_was
	return [posted, live]


## A diagnostic, not a check (it never prints a FAIL line): the old style of bounty think of `team` (only the think timer set
## to zero), with what could stop it printed right before: the treasury against the AI's minimum, the live bounties, the
## bounty order's cooldown, the siege lane (or the push lane) and the built enemy turrets seen on it, and how many bounties the
## call posted. The lines say which return of the think the old case took.
func _bounty_diag(w: World, orders: AdmiralOrdersFeature, team: int) -> void:
	var ts := w.teams[team] as TeamState
	var ai := w.admiral_ai[team] as AdmiralAI
	var lane := ts.siege_lane
	if lane == "" and ai != null:
		lane = ai.lanes.push_lane()
	var seen := 0
	for tu: Turret in w.turrets:
		if tu.team == 1 - team and tu.alive and tu.is_built() and tu.node != null and tu.node.lane == lane and (tu.seen_mask & (1 << team)) != 0 and not orders.has_bounty(tu):
			seen += 1
	print("deputy_check: diag old-style bounty think, team %d: treasury %d (minimum %d), live bounties %d, bounty ready in %.1f s, lane \"%s\" (siege lane \"%s\"), seen built enemy turrets on it %d" % [team, int(ts.treasury), int(AdmiralOrdersFeature.AI_MIN_TREASURY), orders.active_count(team), CommandOrders.ready_in(w, "bounty", team), lane, ts.siege_lane, seen])
	var before := int(Game.usage.get("bounties_posted", 0))
	orders._ai_t[team] = 0.0
	orders._ai_think(team)
	print("deputy_check: diag old-style bounty think, team %d: posted %d" % [team, int(Game.usage.get("bounties_posted", 0)) - before])


## The seat rules: the computer's seat per team, the orders cap, what the deputy's seat may send.
func _seat_cases() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var other := 1 - team
	_check("seat: a computer order on the human team has the deputy's seat", Deputy.computer_seat(w, team) == OrderKinds.DEPUTY_SEAT)
	_check("seat: on a team with a computer Admiral it is the Admiral's seat (nothing changes there)", Deputy.computer_seat(w, other) == Rules.ADMIRAL_SEAT)
	for kind: String in [OrderKinds.SIEGE, OrderKinds.WAYPOINT]:
		_check("seat: the deputy's seat may send %s (its own play while the human is away; only allows() keeps a present deputy from it)" % kind, OrderKinds.may_send(kind, OrderKinds.DEPUTY_SEAT))
	for kind: String in [OrderKinds.MOTHERSHIP_MOVE, OrderKinds.DEPUTY]:
		_check("seat: the deputy's seat may not send %s" % kind, not OrderKinds.may_send(kind, OrderKinds.DEPUTY_SEAT))
	for kind: String in [OrderKinds.DRONE, OrderKinds.RESEARCH, OrderKinds.MODULE, OrderKinds.PRODUCE]:
		_check("seat: the deputy's seat may send %s" % kind, OrderKinds.may_send(kind, OrderKinds.DEPUTY_SEAT))
	# The outbox's orders cap counts the computer's own seat only.
	var prof := AdmiralProfile.make("standard", team)
	var ob_h := AdmiralOutbox.new(w, team, prof)
	var ob_c := AdmiralOutbox.new(w, other, AdmiralProfile.make("standard", other))
	for i in 3:
		w.events_rts.push({"kind": "order_done", "team": team, "data": {"seat": Rules.ADMIRAL_SEAT, "id": 100 + i}})
		w.events_rts.push({"kind": "order_done", "team": other, "data": {"seat": Rules.ADMIRAL_SEAT, "id": 200 + i}})
	for i in 2:
		w.events_rts.push({"kind": "order_refused", "team": team, "data": {"seat": OrderKinds.DEPUTY_SEAT, "id": 300 + i}})
		w.events_rts.push({"kind": "order_refused", "team": other, "data": {"seat": OrderKinds.DEPUTY_SEAT, "id": 400 + i}})
	ob_h._read()
	ob_c._read()
	_check("seat: the human team's cap counts the 2 deputy orders and not the human's 3 (%d)" % ob_h._load(), ob_h._load() == 2)
	_check("seat: a computer team's cap counts its 3 Admiral-seat orders and not 2 of the deputy seat (%d)" % ob_c._load(), ob_c._load() == 3)
	# The decision log hears the deputy's orders on the human team (the deputy is on) and not the human's own.
	_human_deputy(w, "balanced")
	_step(w, 3)
	var lg := AdmiralLog.new(w)
	lg.enabled = true
	var before := lg.order_lines
	lg._on_event({"kind": "order_done", "team": team, "tick": w.tick_count, "data": {"seat": Rules.ADMIRAL_SEAT, "id": 500, "kind": "DRONE"}})
	_check("seat: the decision log skips the human's own order on the human team", lg.order_lines == before)
	lg._on_event({"kind": "order_done", "team": team, "tick": w.tick_count, "data": {"seat": OrderKinds.DEPUTY_SEAT, "id": 501, "kind": "DRONE"}})
	_check("seat: and writes the deputy's", lg.order_lines == before + 1, "%d lines after %d" % [lg.order_lines, before])
	lg.enabled = false
	_drop(w)


# --- the away deputy's play: waypoint, sieges, the Admiral's ship ---------------------------------------------------

## Does the script at `path` have a function called `fname` (a static one counts)? The test names the new statics only
## through this and `_static_call`, so that it parses on code that does not have them yet and prints FAIL lines there.
func _script_has(path: String, fname: String) -> bool:
	var sc := load(path) as GDScript
	if sc == null:
		return false
	for m: Dictionary in sc.get_script_method_list():
		if str(m.get("name", "")) == fname:
			return true
	return false


## Call the static function `fname` of the script at `path` with `args`; null when the script has no such function.
func _static_call(path: String, fname: String, args: Array) -> Variant:
	if not _script_has(path, fname):
		return null
	return (load(path) as GDScript).callv(fname, args)


## A match in the seat of a human Admiral, stepped until the deputy is away (no input for 5,400 ticks). With `word` the human
## first picks that preset (a DEPUTY order, which is input, so the absence starts after it).
func _away_world(quiet: bool, word: String = "") -> World:
	var w := _new_world(quiet)
	var d := _dep(w)
	if word != "":
		_human_deputy(w, word)
		_step(w, 6)
	for i in Absence.AWAY_TICKS + 20:
		if d.away:
			break
		w._physics_process(1.0 / 60.0)
	return w


## Step `w` until the Admiral `ai` has just made one more think (at most 200 ticks); returns whether it did.
func _to_think(w: World, ai: AdmiralAI) -> bool:
	var n := ai.think_count
	for i in 200:
		if ai.think_count != n:
			return true
		w._physics_process(1.0 / 60.0)
	return ai.think_count != n


## A point within 6,000 units of the enemy mothership's hull: its place moved 2,500 units toward our own mothership. A human's
## waypoint there declares a siege (AdmiralCommand.set_waypoint).
func _siege_point(w: World, team: int) -> Vector2:
	var ems := w.mothership(Rules.enemy_of(team))
	return ems.global_position.move_toward(w.map.mothership_pos[team], 2500.0)


## Launch one flak frigate (a big ship) for a made-up pilot of `team` and hold it still; returns the ship.
func _big_ship(w: World, team: int) -> Ship:
	var p := PilotProfile.new("Test frigate", team, 60 + w.profiles.size(), false)
	p.hull_id = "flak"
	w.profiles.append(p)
	var s := w.launch(p)
	if s != null:
		s.velocity = Vector2.ZERO
		s.controller = null
	return s


## What the Admiral's seat holds that a purchase would change: credits, repair kits, modules, gear, the income multiplier
## and the gear's income stat.
func _seat_snap(prof: PilotProfile) -> Dictionary:
	return {"credits": prof.credits, "kits": prof.kit_count(), "modules": prof.modules.duplicate(), "inv": prof.inventory.duplicate(true),
		"mult": prof.income_mult, "gear": prof.gear_stats().g("income")}


## All the cases of the away deputy's play.
func _play_cases() -> void:
	_waypoint_cases()
	_siege_return_case(true)
	_siege_return_case(false)
	_siege_present_case()
	_siege_dead_cases()
	_siege_live_cases()
	_mover_cases()
	_field_cases()
	_handback_case(false)
	_handback_case(true)
	_takeover_cases()
	_replay_play_case()


## ABSENT1: a squadron's Attack that ends by itself files an order event with the Admiral's seat. It is not the human's input.
func _own_end_cases() -> void:
	_own_end_case("list run out")
	_own_end_case("mothership lost")


## One such case: the deputy is away at a siege of its own, a bought squadron's Attack ends by itself (`how`), then the human
## gives a real order.
func _own_end_case(how: String) -> void:
	var w := _away_world(true)
	var team := w.human_team
	var d := _dep(w)
	var ai := w.admiral_ai[team] as AdmiralAI
	var ts: TeamState = w.teams[team]
	var sq := _bought(w, team, 3)
	if ai == null or not d.away or sq == null or not _to_think(w, ai):
		_check("own end (%s): the away Admiral thinks and a squadron is bought" % how, false)
		_drop(w)
		return
	var targets: Array = []
	if how == "list run out":
		for i in 2:
			var foe := _bought(w, Rules.enemy_of(team), 1)
			var uid := int(foe.member_uids[0]) if foe != null else 0
			if w.by_uid.has(uid):
				w.combat.kill_silently(w.by_uid[uid] as Unit)
			targets.append(uid)
	else:
		ts.ems_lost = true
		targets.append(w.mothership(Rules.enemy_of(team)).uid)
	w.command.set_siege(team, str(MapLayout.LANE_ORDER[1]), "gather")
	var lane := ts.siege_lane
	var list: Array = []
	for uid: int in targets:
		list.append({"kind": OrderKinds.ATTACK, "target_kind": "unit", "target": uid, "tick": w.tick_count, "settings": {}})
	sq.order = list.pop_front()
	sq.order_list = list
	var cursor := w.events_rts.next_index(team)
	SquadronThink._end_finished_order(w, sq, w.by_uid[int(sq.member_uids[0])] as Ship)
	var said: Array = w.events_rts.read_from(team, cursor).filter(func(r: Dictionary) -> bool:
		return str(r["kind"]) == "order_refused" and int((r["data"] as Dictionary).get("seat", -1)) == Rules.ADMIRAL_SEAT)
	_check("own end (%s): the Attack ends by itself and one event says so" % how,
		said.size() == 1 and sq.order_list.is_empty() and str(sq.order.get("kind", "")) != OrderKinds.ATTACK, "%d events, standing %s" % [said.size(), sq.order])
	_step(w, 5)
	_check("own end (%s): the away deputy goes on, still away, its siege standing" % how,
		d.away and lane != "" and ts.siege_lane == lane and ts.siege_by == "deputy",
		"away %s, siege \"%s\" by %s, last input %s" % [d.away, ts.siege_lane, ts.siege_by, d.absence.last_why])
	_human_drone(w)
	_step(w, 5)
	_check("own end (%s): a real order after it ends the absence and calls the deputy's siege off" % how,
		not d.away and ts.siege_lane == "" and d.absence.last_why == "order", "away %s, siege \"%s\", last input %s" % [d.away, ts.siege_lane, d.absence.last_why])
	_drop(w)


## A bought squadron of `count` fighters of `team`, launched now; null when the yard has no room.
func _bought(w: World, team: int, count: int) -> Squad:
	var it: Dictionary = (w.teams[team] as TeamState).production.spawn_now("fighter", count)
	return w.squads.get(int(it.get("squad", 0))) as Squad


## ITEM 1: the away deputy places the waypoint (the computer Admiral's team does the same in the same window: the control).
## The timers are set to run out at once, so the case does not wait the 60 and 75 seconds of a match.
func _waypoint_cases() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	_check("waypoint: while the human is there the deputy may not place a waypoint or declare a siege", not d.allows("waypoint") and not d.allows("siege"))
	_check("mover: while the human is there the mothership move is not the deputy's", not d.allows("mover"))
	for i in Absence.AWAY_TICKS + 20:
		if d.away:
			break
		w._physics_process(1.0 / 60.0)
	var ai := w.admiral_ai[team] as AdmiralAI
	var comp := w.admiral_ai[1 - team] as AdmiralAI
	_check("waypoint: the deputy is away and on", d.away and ai != null)
	_check("waypoint: away, the deputy may place the waypoint and declare sieges (the siege itself needs 20:00, too long for a stepped case)", d.allows("waypoint") and d.allows("siege"))
	_check("mover: away, the mothership move is still not the deputy's", not d.allows("mover"))
	# A waypoint needs minions on a lane (AdmiralLanes.push_lane): wait until both teams have some.
	for i in 3600:
		if ai != null and comp != null and not ai.view.own_minions().is_empty() and not comp.view.own_minions().is_empty():
			break
		w._physics_process(1.0 / 60.0)
	if ai != null:
		ai.waypoint_t = 1.0
	if comp != null:
		comp.waypoint_t = 1.0
	_step(w, 300)
	var dep_way := _n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.WAYPOINT)
	var comp_way := _n(1 - team, Rules.ADMIRAL_SEAT, OrderKinds.WAYPOINT)
	_check("waypoint: away, the deputy's seat sent a WAYPOINT order (%d)" % dep_way, dep_way > 0)
	_check("waypoint: and the team has a waypoint marker", w.teams[team].has_waypoint())
	_check("waypoint: the positive control, the computer team placed a waypoint in the same window (%d)" % comp_way, comp_way > 0)
	print("deputy_check: waypoint case, profile waypoint_gap_s %.1f, timers set to 1 s at the away tick" % (ai.profile.f("waypoint_gap_s") if ai != null else -1.0))
	_drop(w)


## ITEM 1, the two siege-return cases: the siege is set right after a think, in the same step as the human's first order, so no
## think falls between the set and the return. `deputy_set`: the deputy's own siege (declarer "deputy", called off at the return);
## else the human's siege declared by their waypoint (declarer "human", survives the return).
func _siege_return_case(deputy_set: bool) -> void:
	var tag := "deputy's" if deputy_set else "human's"
	var w := _away_world(true)
	var team := w.human_team
	var d := _dep(w)
	var ai := w.admiral_ai[team] as AdmiralAI
	var ts: TeamState = w.teams[team]
	if ai == null or not d.away or not _to_think(w, ai):
		_check("siege return (%s): the away Admiral thinks" % tag, false)
		_drop(w)
		return
	if deputy_set:
		w.command.set_siege(team, str(MapLayout.LANE_ORDER[1]), "gather")
	else:
		w.command.set_waypoint(team, _siege_point(w, team), true, true)
	_human_drone(w)
	var lane := ts.siege_lane
	var want := "deputy" if deputy_set else "human"
	_check("siege return (%s): the siege is set" % tag, lane != "")
	_check("siege return (%s): the declarer record reads %s" % [tag, want], str(ts.get("siege_by")) == want, str(ts.get("siege_by")))
	var held := true
	for i in 12:
		if not d.away:
			break
		if ts.siege_lane == "":
			held = false
		w._physics_process(1.0 / 60.0)
	if not held:
		_check("siege not set at the return (%s)" % tag, false)
	_check("siege return (%s): the human's order ended the absence" % tag, not d.away)
	if deputy_set:
		_check("siege return (deputy's): the deputy's own siege is called off at the return", held and ts.siege_lane == "", ts.siege_lane)
	else:
		_step(w, 60)
		_check("siege return (human's): the human's siege survives the return", held and ts.siege_lane == lane, ts.siege_lane)
	_drop(w)


## ITEM 1, case (3): a human's siege is never touched while the human is there (the dead one included: no big ship exists).
func _siege_present_case() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	var ts: TeamState = w.teams[team]
	_human_deputy(w, "balanced")
	_step(w, 5)
	var ai := w.admiral_ai[team] as AdmiralAI
	if ai == null or not _to_think(w, ai):
		_check("present siege: the deputy's Admiral thinks", false)
		_drop(w)
		return
	w.command.set_waypoint(team, _siege_point(w, team), true, true)
	var lane := ts.siege_lane
	var phase := ts.siege_phase
	var began := ts.siege_t
	_check("present siege: the human's siege is declared and recorded as the human's", lane != "" and str(ts.get("siege_by")) == "human", str(ts.get("siege_by")))
	var defended := false
	for t in Absence.AWAY_TICKS + 1200:
		if t % 600 == 0:
			_human_drone(w)
		w._physics_process(1.0 / 60.0)
		if ts.defending(w.time):
			defended = true
	_check("present siege: the human was there all the time", not d.away)
	_check("present siege: the human's siege (lane, phase, start) is untouched while the human is there", ts.siege_lane == lane and ts.siege_phase == phase and ts.siege_t == began,
		"lane %s, phase %s%s" % [ts.siege_lane, ts.siege_phase, ", TeamDefense called it off (team_defense.gd:160-162)" if defended and ts.siege_lane == "" else ""])
	_drop(w)


## Step `w` until the deputy is away (at most AWAY_TICKS + 100); returns whether it is.
func _away_until(w: World) -> bool:
	var d := _dep(w)
	for i in Absence.AWAY_TICKS + 100:
		if d.away:
			break
		w._physics_process(1.0 / 60.0)
	return d.away


## One line of what AdmiralSiege and the team's siege state hold now (for the detail of a failed siege case).
func _siege_diag(w: World, ai: AdmiralAI, ts: TeamState) -> String:
	return "time %.1f siege_t %.1f phase %s by %s, contact_t %.1f contact_for %.1f big_seen %s, bigs %d, enemy mothership seen %s, thinks %d, away %s, allows siege %s" % [
		w.time, ts.siege_t, ts.siege_phase, str(ts.get("siege_by")), ai.siege.contact_t, float(ai.siege.get("contact_for")), str(ai.siege.get("big_seen")), ai.view.own_bigs().size(),
		str(ai.view.enemy_ms_present()), ai.think_count, str(_dep(w).away), str(_dep(w).allows("siege"))]


## ITEM 1, cases (4a) and (4b): the human sets a siege before any big ship exists and then leaves (their own waypoint is input, so
## the 90 seconds of absence start after it). The away deputy leaves it alone while it is not stalled (the default of NEEDS THE
## USER (e)), and ends it once the assault has stalled: the stall time is cut to 20 s on the deputy's own Admiral profile after
## the first look, so that the case does not run the 300 s of a match.
func _siege_dead_cases() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var ts: TeamState = w.teams[team]
	_step(w, 5)
	var bigs := TeamView.of(w, team).own_bigs().size()
	if bigs > 0:
		print("deputy_check: dead siege cases not built, the team has %d big ships at the set tick" % bigs)
		_drop(w)
		return
	w.command.set_waypoint(team, _siege_point(w, team), true, true)
	var lane := ts.siege_lane
	var phase := ts.siege_phase
	var began := ts.siege_t
	_check("dead siege: the human's siege is on", lane != "" and str(ts.get("siege_by")) == "human", str(ts.get("siege_by")))
	var ai: AdmiralAI = null
	if _away_until(w):
		ai = w.admiral_ai[team] as AdmiralAI
	if ai == null or not _to_think(w, ai):
		_check("dead siege: the away Admiral thinks", false)
		_drop(w)
		return
	_to_think(w, ai)
	_to_think(w, ai)
	_check("dead siege (4a): a siege that never had a big ship is left alone for two thinks", ts.siege_lane == lane and ts.siege_phase == phase and ts.siege_t == began, "lane %s phase %s" % [ts.siege_lane, ts.siege_phase])
	ai.profile.set_value("siege_no_contact_s", 20000)
	_to_think(w, ai)
	_to_think(w, ai)
	_check("dead siege (4b): a stalled siege of the human's is called off (the stall time was cut to 20 s, the siege is %.0f s old)" % (w.time - began), ts.siege_lane == "" and str(ts.get("siege_by")) == "", "lane %s, declarer %s; %s" % [ts.siege_lane, str(ts.get("siege_by")), _siege_diag(w, ai, ts)])
	_drop(w)


## ITEM 1, cases (5) and (5b): a live siege of the human's (a big ship exists) is never moved or ended while the away deputy
## watches it, and ends once no big ship is left after having had one.
func _siege_live_cases() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var ts: TeamState = w.teams[team]
	_step(w, 5)
	var big := _big_ship(w, team)
	if big == null:
		print("deputy_check: live siege cases NOT BUILT (no big ship could be launched for the team in a stepped match)")
		_drop(w)
		return
	w.command.set_waypoint(team, _siege_point(w, team), true, true)
	var lane := ts.siege_lane
	var phase := ts.siege_phase
	var began := ts.siege_t
	if TeamView.of(w, team).own_bigs().size() < 1 or lane == "":
		print("deputy_check: live siege cases NOT BUILT (the team's view counts no big ship or no siege was declared)")
		_drop(w)
		return
	var ai: AdmiralAI = null
	if _away_until(w):
		ai = w.admiral_ai[team] as AdmiralAI
	if ai == null or not _to_think(w, ai):
		_check("live siege: the away Admiral thinks", false)
		_drop(w)
		return
	# Move the enemy mothership onto another lane, more than the follow distance off the siege lane.
	var other := ""
	for l in MapLayout.LANE_ORDER:
		if str(l) != lane:
			other = str(l)
			break
	var ems := w.mothership(Rules.enemy_of(team))
	ems.global_position = ts.siege_stage_point(other)
	var off := float(ai.view.enemy_ms_on_lane(lane)["dist"])
	var follow := ai.profile.f("siege_follow_dist")
	if off <= follow:
		print("deputy_check: live siege case (5) is vacuous: the moved enemy mothership is %.0f off the siege lane in the team's view, the follow distance is %.0f" % [off, follow])
	_to_think(w, ai)
	_to_think(w, ai)
	_check("live siege (5): a live siege of the human's is never moved or ended (lane %s, phase %s)" % [ts.siege_lane, ts.siege_phase], ts.siege_lane == lane and ts.siege_phase == phase and ts.siege_t == began and ts.siege_lane != "", _siege_diag(w, ai, ts))
	# (5b) no big ship left after having had one.
	for s: Ship in ai.view.own_bigs():
		w.combat.kill(s, DamageInfo.from_unit(null, 1.0, Rules.W_BOLT, s.global_position))
	_to_think(w, ai)
	_to_think(w, ai)
	_check("live siege (5b): a siege whose big ships are all gone, after it had one, is called off", ts.siege_lane == "", "lane %s; %s" % [ts.siege_lane, _siege_diag(w, ai, ts)])
	_drop(w)

## ITEM 2: the mothership never moves, at two levels, and a deputy's field never counts the chair as needed.
func _mover_cases() -> void:
	_check("mover: the seat rule says no to a MOTHERSHIP_MOVE from the deputy's seat", not OrderKinds.may_send(OrderKinds.MOTHERSHIP_MOVE, OrderKinds.DEPUTY_SEAT))
	var w := _away_world(true)
	var team := w.human_team
	var d := _dep(w)
	var ai := w.admiral_ai[team] as AdmiralAI
	_check("mover: allows(\"mover\") is false away", d.away and not d.allows("mover"))
	_step(w, 600)
	_check("mover: after a full away run the deputy's seat sent no MOTHERSHIP_MOVE", _n(team, OrderKinds.DEPUTY_SEAT, OrderKinds.MOTHERSHIP_MOVE) == 0)
	var r := w.orders.submit(Order.make(OrderKinds.MOTHERSHIP_MOVE, team, OrderKinds.DEPUTY_SEAT, false, {}, [], "point", Vector2(5000.0, 5000.0)))
	_check("mover: a MOTHERSHIP_MOVE sent by hand with the deputy's seat is refused with the seat text", r == OrderKinds.TEXT_SEAT, r)
	# The chair: with the mothership hurt and far from home the computer's field needs the chair, the deputy's never does.
	var comp := w.admiral_ai[1 - team] as AdmiralAI
	for t in 2:
		var ms := w.mothership(t)
		ms.hull = ms.hull_max * 0.3
		ms.global_position = (w.map.mothership_pos[t] as Vector2) + Vector2(4000.0, 0.0)
	_check("mover: the positive control, the computer team's field counts the chair as needed", comp != null and comp.field.chair_needed())
	_check("mover: a deputy's field never counts the chair as needed", ai != null and not ai.field.chair_needed())
	_drop(w)


## ITEM 3, the biggest case: the away deputy flies the Admiral's ship on a forced trip. In one match: the trip opens, the ship has
## a computer brain, the seat's money is not spent, its income and kill pay reach the seat, the stopwatch is not reset, and the
## ship mark reads YOU deputy. The baseline of every money read is the last reading before the trip opens.
func _field_cases() -> void:
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	var prof: PilotProfile = w.admiral_profile[team]
	for i in Absence.AWAY_TICKS + 20:
		if d.away:
			break
		w._physics_process(1.0 / 60.0)
	var ai := w.admiral_ai[team] as AdmiralAI
	if ai == null or not d.away:
		_check("field: the deputy is away and on", false)
		_drop(w)
		return
	var present_brain := w.pilot_ai.has(prof)
	ai.field.force_reason = "forced"
	var hull_before := prof.hull_id
	var base := _seat_snap(prof)
	var launched := false
	for i in 600:
		w._physics_process(1.0 / 60.0)
		if ai.field.trips.size() >= 1:
			launched = true
			break
		base = _seat_snap(prof)
	_check("field: away, a trip opened (%d trips)" % ai.field.trips.size(), launched and ai.field.trips.size() == 1)
	var cur := _seat_snap(prof)
	var sh: Ship = prof.ship
	# (With "deputy_hand" on the launched ship has the deputy's driver, and the seat's brain is behind it; off, the brain alone.)
	var want_brain: Variant = w.pilot_ai.get(prof)
	var got_brain: Variant = null
	if launched and sh != null and sh.controller != null:
		got_brain = sh.controller.get("brain") if Game.variant("deputy_hand") != "off" else sh.controller
	_check("field: the ship flies with a computer brain, not a PlayerController", launched and sh != null and sh.controller != null and not (sh.controller is PlayerController) and want_brain is PilotAI and got_brain == want_brain)
	_check("field: the trip has a hull", launched and str((ai.field.trips[0] as Dictionary)["hull"]) != "")
	_check("field: no brain existed for the human's Admiral before the trip (the brain is made lazily at the launch)", not present_brain)
	_check("money: the seat's credits did not fall at the launch tick (a drop is a purchase)", launched and float(cur["credits"]) >= float(base["credits"]), "%s against %s" % [str(cur["credits"]), str(base["credits"])])
	_check("money: no repair kit and no module were bought at the launch", launched and cur["kits"] == base["kits"] and cur["modules"] == base["modules"])
	_check("money: no gear was bought at the launch (the seat's gear slots are equal)", launched and cur["inv"] == base["inv"])
	_check("money: the ship's hull is the seat's own or the free scout (%s, before %s)" % [prof.hull_id, hull_before], launched and (prof.hull_id == hull_before or prof.hull_id == "scout"))
	_check("money: the income multiplier and the gear's income stat are as at the baseline", launched and cur["mult"] == base["mult"] and cur["gear"] == base["gear"])
	# Kill pay reaches the seat: the ship carries the seat's own profile, and a kill by it pays the seat.
	_check("income: the flying ship's profile is the human seat's profile", launched and sh != null and sh.profile == prof)
	if launched and sh != null:
		var enemy := Rules.enemy_of(team)
		var m := w.spawn_minion(enemy, "bomber", "mid", w.mothership(enemy).global_position)
		var info := DamageInfo.new()
		info.amount = 1.0
		info.kind = Rules.W_PURE
		info.source_uid = sh.uid
		info.source_team = team
		info.source_is_pilot = true
		info.source_profile = prof
		var c0 := prof.credits
		var e0 := prof.earned
		Economy.on_unit_killed(w, m, info)
		w.combat.kill_silently(m)
		var dc := prof.credits - c0
		var de := prof.earned - e0
		_check("income: kill pay from the deputy-flown ship reaches the seat (credits +%.2f, earned +%.2f)" % [dc, de], dc > 0.0 and absf(dc - de) < 0.001)
	else:
		_check("income: kill pay from the deputy-flown ship reaches the seat (needs the trip)", false)
	# The steady income: one second of game time inside the trip.
	var low := false
	var e1 := prof.earned
	var c1 := prof.credits
	if launched:
		for i in 60:
			w._physics_process(1.0 / 60.0)
			if prof.credits < c1:
				low = true
	var rate := float(Rules.tune("passive_income", Rules.PASSIVE_INCOME)) + prof.gear_stats().g("income")
	var inc := prof.earned - e1
	print("deputy_check: income rate %.4f per second, increase in one second %.4f, income_mult %.3f" % [rate, inc, prof.income_mult])
	_check("income: the seat's steady income is unchanged while the deputy flies (%.3f of at least %.3f)" % [inc, rate * prof.income_mult * 0.99], launched and not low and inc >= rate * prof.income_mult * 0.99)
	# The ship mark.
	var mk: Variant = _static_call("res://scripts/ai/deputy.gd", "mark", [sh])
	var lab: Variant = _static_call("res://scripts/entities/ship_visual.gd", "name_label", [true, sh])
	var tag: Variant = _static_call("res://scripts/ui/scoreboard.gd", "name_tag", [prof])
	_check("ui: (m1) the deputy-flown ship's mark reads deputy", launched and mk == "deputy", str(mk))
	_check("ui: (m1) its name tag reads YOU deputy", launched and lab == "YOU deputy", str(lab))
	_check("ui: (m1) its scoreboard cell reads (you, deputy)", launched and tag == " (you, deputy)", str(tag))
	if launched and sh != null:
		var vis := sh.get_node_or_null("Visual") as ShipVisual
		if vis == null:
			_check("ui: (m1) the ship's visual node exists for the redraw case", false)
		else:
			vis._update_gauges(1.0)
			var bits_deputy: int = vis._gauges.bits
			var held_ctrl: Variant = sh.controller
			sh.controller = null
			vis._update_gauges(1.0)
			var bits_other: int = vis._gauges.bits
			sh.controller = held_ctrl
			_check("ui: (m1) the name tag's kept picture is asked for again when the controller changes (%d, %d)" % [bits_deputy, bits_other], bits_deputy != bits_other)
	# (m3) a computer team's pilot ship: no deputy mark, its own display name. Green where the statics do not exist (nothing changes there).
	var cs := _big_ship(w, 1 - team)
	if cs != null:
		var mk3: Variant = _static_call("res://scripts/ai/deputy.gd", "mark", [cs])
		var lab3: Variant = _static_call("res://scripts/entities/ship_visual.gd", "name_label", [false, cs])
		var tag3: Variant = _static_call("res://scripts/ui/scoreboard.gd", "name_tag", [cs.profile])
		var has := _script_has("res://scripts/ai/deputy.gd", "mark") and _script_has("res://scripts/entities/ship_visual.gd", "name_label") and _script_has("res://scripts/ui/scoreboard.gd", "name_tag")
		_check("ui: (m3) a computer team's pilot ship has no deputy mark, its own name in capitals, and no (you) tag", (not has) or (mk3 == "" and lab3 == cs.display_name.to_upper() and tag3 == ""), "%s %s %s" % [str(mk3), str(lab3), str(tag3)])
	# The absence stopwatch is not reset by the deputy's ship: the deputy stays away for 600 more ticks.
	var stayed := launched
	if launched:
		for i in 600:
			w._physics_process(1.0 / 60.0)
			if not d.away:
				stayed = false
	_check("field: the human's absence stopwatch is not reset by the deputy's ship (away for 600 more ticks)", stayed)
	_drop(w)


## ITEM 3, the hand-back: the away trip is out, the human gives an order, and the recalled ship docks; a ship the human then launches
## has a PlayerController and reads YOU. Two worlds: `chosen` false (the deputy was off when the human left, `_go_away` switched
## Balanced on) and true (the human had chosen Attack).
func _handback_case(chosen: bool) -> void:
	var tag := "a preset chosen" if chosen else "the deputy was off"
	var w := _away_world(true, "attack" if chosen else "")
	var team := w.human_team
	var d := _dep(w)
	var ts: TeamState = w.teams[team]
	var prof: PilotProfile = w.admiral_profile[team]
	var ai := w.admiral_ai[team] as AdmiralAI
	if ai == null or not d.away:
		_check("hand-back (%s): the deputy is away and on" % tag, false)
		_drop(w)
		return
	ai.field.force_reason = "forced"
	var launched := false
	for i in 600:
		w._physics_process(1.0 / 60.0)
		if ai.field.trips.size() >= 1:
			launched = true
			break
	_check("hand-back (%s): the away trip opened first" % tag, launched and ai.field.trips.size() == 1)
	var docked := false
	if launched:
		_human_drone(w)
		for i in 2400:
			w._physics_process(1.0 / 60.0)
			if not d.away and prof.state == "docked":
				docked = true
				break
	_check("hand-back (%s): the human is back and the recalled ship ends up docked, the chair is full" % tag, launched and docked and not d.away and ts.admiral_docked)
	var s2: Ship = null
	if docked:
		s2 = w.launch(prof)
	_check("hand-back (%s): a ship the human launches then has a PlayerController" % tag, s2 != null and s2.controller is PlayerController)
	var mk: Variant = _static_call("res://scripts/ai/deputy.gd", "mark", [s2])
	var lab: Variant = _static_call("res://scripts/entities/ship_visual.gd", "name_label", [true, s2])
	var nt: Variant = _static_call("res://scripts/ui/scoreboard.gd", "name_tag", [prof])
	_check("ui: (m2, %s) after the hand-back the human's own ship has no deputy mark, reads YOU and (you)" % tag, launched and docked and mk == "" and lab == "YOU" and nt == " (you)", "%s %s %s" % [str(mk), str(lab), str(nt)])
	_drop(w)


# --- the takeover: the deputy flies the human Admiral's ship while the human is away ------------------------------------

## Print "deputy_check: PASS <case>" when no check failed since the case began (`fails_before` is the failure count then).
## A failing case has printed the FAIL lines of _check.
func _case_pass(case_name: String, fails_before: int) -> void:
	if _fails == fails_before:
		print("deputy_check: PASS %s" % case_name)


## Press (`down` true) or release the forward key by `route`, the way the probe found that works.
func _press_forward(route: String, down: bool) -> void:
	if route == "parse_input_event":
		var ev := InputEventAction.new()
		ev.action = "thrust_forward"
		ev.pressed = down
		ev.strength = 1.0 if down else 0.0
		Input.parse_input_event(ev)
	elif down:
		Input.action_press("thrust_forward")
	else:
		Input.action_release("thrust_forward")


## The input probe: does a pressed action reach Input.get_action_strength in a headless check? Tries Input.action_press, then an
## InputEventAction through Input.parse_input_event; returns "action_press", "parse_input_event" or "neither". Everything it pressed is
## released before it returns.
func _input_route() -> String:
	var route := "neither"
	_press_forward("action_press", true)
	if Input.get_action_strength("thrust_forward") > 0.0:
		route = "action_press"
	_press_forward("action_press", false)
	if route == "neither":
		_press_forward("parse_input_event", true)
		if Input.get_action_strength("thrust_forward") > 0.0:
			route = "parse_input_event"
		_press_forward("parse_input_event", false)
		Input.action_release("thrust_forward")
	return route


## A match in the seat of a human Admiral whose own ship flies under the human's PlayerController before the quiet count starts (the
## seat buys the free hull when it has none, the human launches it), stepped with no input until the deputy is away. Returns the world,
## the ship, the human's controller object, the team, the seat's profile and the deputy.
func _takeover_world() -> Dictionary:
	var w := _new_world(true)
	var team := w.human_team
	var d := _dep(w)
	var prof := w.admiral_profile[team] as PilotProfile
	if prof.hull_id == "":
		prof.buy_hull(Ships.FREE_HULL, w.teams[team])
	var s := w.launch(prof)
	var flies: bool = s != null and s.controller is PlayerController
	_check("takeover: setup: the human's own ship exists and its controller is a PlayerController before the quiet count starts", flies)
	var pc: Variant = s.controller if s != null else null
	if flies:
		for i in Absence.AWAY_TICKS + 20:
			if d.away:
				break
			w._physics_process(1.0 / 60.0)
	return {"w": w, "ship": s, "pc": pc, "team": team, "prof": prof, "d": d}


## Is `s` a live ship whose controller is not the human's PlayerController (some other driver has it)?
func _driven_by_other(s: Ship) -> bool:
	return is_instance_valid(s) and s.alive and s.controller != null and not (s.controller is PlayerController)


## Is the takeover of the world `r` (from _takeover_world) in force: the deputy is away, the seat flies and its ship has another driver?
func _is_taken(r: Dictionary) -> bool:
	var prof: PilotProfile = r["prof"]
	return (r["d"] as Deputy).away and prof.state == "flying" and _driven_by_other(r["ship"] as Ship)


## The first trip record of the team's computer Admiral ("ended" and "reason" read from it), or {} when there is none.
func _first_trip(ai: AdmiralField) -> Dictionary:
	if ai == null or ai.trips.is_empty():
		return {}
	return ai.trips[0] as Dictionary


## The takeover cases of the short part: the probe, then (a) to (c) and (e) in one match and (d) in a second.
## Input is global and the live seat's PlayerController reads it in later cases, so every key pressed here is released before the case ends.
func _takeover_cases() -> void:
	var route := _input_route()
	print("deputy_check: takeover input route %s" % route)
	_check("takeover: probe: a pressed forward key reads back above 0 from Input.get_action_strength (route %s; the key is released again)" % route, route != "neither" and Input.get_action_strength("thrust_forward") == 0.0)
	if route == "neither":
		return
	_takeover_main_cases(route)
	_takeover_order_case()


## Cases (a), (b), (c) and (e): the takeover at the away tick, the hold with no input, the hand-back by a flying control, and the
## quiet 120 ticks after it.
func _takeover_main_cases(route: String) -> void:
	var r := _takeover_world()
	var w: World = r["w"]
	var s: Ship = r["ship"]
	var pc: Variant = r["pc"]
	var team: int = r["team"]
	var prof: PilotProfile = r["prof"]
	var d: Deputy = r["d"]
	var ai := w.admiral_ai[team] as AdmiralAI
	var field: AdmiralField = ai.field if ai != null else null
	# (a) the takeover at the away tick.
	var f0 := _fails
	var taken: bool = pc != null and _is_taken(r)
	var why := "no takeover" if not taken else ""
	var trip := _first_trip(field)
	_check("takeover (a): after the away tick the ship's controller is not a PlayerController and the seat still flies", taken, why)
	_check("takeover (a): the ship reads \"deputy\"", taken and Deputy.mark(s) == "deputy", why if why != "" else "mark %s" % Deputy.mark(s))
	_check("takeover (a): one trip is open on the team's field, its reason a trigger or takeover", taken and field != null and field.on_trip and field.trips.size() == 1 and (str(trip.get("reason", "")) in ["defend", "pilots_down", "takeover"]), why if why != "" else "on_trip %s, trips %d, reason %s" % [str(field != null and field.on_trip), field.trips.size() if field != null else 0, str(trip.get("reason", ""))])
	_case_pass("takeover (a)", f0)
	# (b) the hold: 300 ticks with no input.
	f0 = _fails
	if not taken:
		_check("takeover (b): the ship stays with the deputy for 300 ticks with no input", false, "no takeover")
	else:
		var li0 := d.absence.last_input
		var held := true
		var ended := false
		for i in 300:
			w._physics_process(1.0 / 60.0)
			if not _driven_by_other(s):
				held = false
			if field != null and not field.trips.is_empty() and str((field.trips[0] as Dictionary).get("ended", "")) != "":
				ended = true
		_check("takeover (b): the controller is not a PlayerController on any of 300 ticks with no input", held)
		_check("takeover (b): no trip ended and the stopwatch's last input did not move (the brain's controls never count)", not ended and d.absence.last_input == li0, "ended %s, last_input %d then %d" % [str(ended), li0, d.absence.last_input])
	_case_pass("takeover (b)", f0)
	# (c) the hand-back by a flying control: the key is pressed, one world step, and the ship is the human's again with the key read.
	f0 = _fails
	if not taken:
		_check("takeover (c): a flying control hands the ship back on the same step", false, "no takeover")
	else:
		_press_forward(route, true)
		var late := false
		w._physics_process(1.0 / 60.0)
		var back: bool = is_instance_valid(s) and s.controller == pc
		if not back:
			late = true
			w._physics_process(1.0 / 60.0)
			back = is_instance_valid(s) and s.controller == pc
		var fwd: bool = is_instance_valid(s) and s.controls.forward > 0.0
		var trip_c := _first_trip(field)
		var brain := w.pilot_ai.get(prof) as PilotAI
		_check("takeover (c): after one world step (at most two) the ship's controller is the same PlayerController as before the takeover", back, "no hand-back")
		_check("takeover (c): the pressed forward control is in ship.controls on that step (no input frame lost)", back and fwd, "forward %s" % str(s.controls.forward if is_instance_valid(s) else -1.0))
		_check("takeover (c): the trip ended with handed_back and the brain was not recalled", back and str(trip_c.get("ended", "")) == "handed_back" and brain != null and not brain.recalled, "ended %s, brain %s" % [str(trip_c.get("ended", "")), str(brain != null)])
		if back and late:
			print("deputy_check: takeover (c) hand-back: late by 1 tick")
		_press_forward(route, false)
	_case_pass("takeover (c)", f0)
	# (e) the present phase: 120 ticks after (c) with no further input, no takeover opens again.
	f0 = _fails
	if not taken:
		_check("takeover (e): no takeover opens again while the human is present", false, "no takeover")
	else:
		var trips_before := field.trips.size() if field != null else 0
		var same := true
		for i in 120:
			w._physics_process(1.0 / 60.0)
			if not is_instance_valid(s) or s.controller != pc:
				same = false
		var trips_after := field.trips.size() if field != null else 0
		_check("takeover (e): the controller stays the same PlayerController for 120 ticks and no new trip opens", same and trips_after == trips_before, "same %s, trips %d then %d" % [str(same), trips_before, trips_after])
	_case_pass("takeover (e)", f0)
	_press_forward(route, false)
	_drop(w)


## Case (d): in a second match the taken-over ship goes back to the human's PlayerController within one tick of a seat order.
func _takeover_order_case() -> void:
	var r := _takeover_world()
	var w: World = r["w"]
	var s: Ship = r["ship"]
	var pc: Variant = r["pc"]
	var team: int = r["team"]
	var prof: PilotProfile = r["prof"]
	var ai := w.admiral_ai[team] as AdmiralAI
	var field: AdmiralField = ai.field if ai != null else null
	var f0 := _fails
	var taken: bool = pc != null and _is_taken(r)
	if not taken:
		_check("takeover (d): a seat order hands the ship back within one tick", false, "no takeover")
	else:
		_human_drone(w)
		var ran := -1
		var back_at := -1
		for i in 5:
			w._physics_process(1.0 / 60.0)
			if ran < 0 and _n(team, Rules.ADMIRAL_SEAT, OrderKinds.DRONE) > 0:
				ran = i
			if is_instance_valid(s) and s.controller == pc:
				back_at = i
				break
		var trip := _first_trip(field)
		var brain := w.pilot_ai.get(prof) as PilotAI
		_check("takeover (d): the ship is the human's PlayerController again within one tick of the tick that ran the order", ran >= 0 and back_at >= 0 and back_at - ran <= 1, "order ran at step %d, hand-back at step %d" % [ran, back_at])
		_check("takeover (d): the brain was not recalled and the trip ended handed_back", brain != null and not brain.recalled and str(trip.get("ended", "")) == "handed_back", "ended %s, brain %s" % [str(trip.get("ended", "")), str(brain != null)])
		if ran >= 0 and back_at - ran == 1:
			print("deputy_check: takeover (d) hand-back: late by 1 tick")
	_case_pass("takeover (d)", f0)
	_drop(w)


## ITEM 3, the replay property: the same scripted input twice gives the same trip start and the same ship place at a fixed tick.
## A trip must have opened (so the case is red where the deputy flies nothing).
func _replay_play_case() -> void:
	var starts := []
	var spots := []
	var opened := []
	for run in 2:
		var w := _away_world(true)
		var team := w.human_team
		var ai := w.admiral_ai[team] as AdmiralAI
		var prof: PilotProfile = w.admiral_profile[team]
		if ai != null:
			ai.field.force_reason = "forced"
		_step(w, 700)
		opened.append(ai != null and ai.field.trips.size() == 1)
		starts.append(float((ai.field.trips[0] as Dictionary)["start"]) if ai != null and not ai.field.trips.is_empty() else -1.0)
		spots.append(prof.ship.global_position if prof.ship != null else Vector2.INF)
		_drop(w)
	_check("replay: the same scripted input gives the same trip start and ship place twice (%s, %s)" % [str(starts), str(spots)], opened[0] and opened[1] and starts[0] == starts[1] and spots[0] == spots[1])


# --- the card and the strip -------------------------------------------------------------------------------------

## Wait `n` frames (the launched match ticks meanwhile).
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait until the deputy of the launched match runs `want` (at most 60 frames); returns whether it does.
func _wait_preset(d: Deputy, want: String) -> bool:
	for i in 60:
		if d.preset == want:
			return true
		await get_tree().process_frame
	return d.preset == want


## The build list's rows (the launched match, the HUD up): a ship the deputy's seat bought reads "deputy" in the row's
## mark and one the human's seat bought reads nothing; the panel's snapshot is what the row is drawn from.
func _build_list_cases(view: CommandView) -> void:
	var prod := (world.teams[world.human_team] as TeamState).production
	var panel := view.prod
	var dep_item := prod.add_ship("fighter", 1, OrderKinds.DEPUTY_SEAT)
	var own_item := prod.add_ship("bomber", 1, Rules.ADMIRAL_SEAT)
	var dep_row := {}
	var own_row := {}
	for e: Dictionary in panel._build_entries(prod):
		var snap: Dictionary = panel._snapshot(prod, e, {})
		if str(dep_item["id"]) in (e["ids"] as Array):
			dep_row = snap
		elif str(own_item["id"]) in (e["ids"] as Array):
			own_row = snap
	_check("ui: a deputy-placed order's build-list row reads deputy", not dep_row.is_empty() and int(dep_row.get("seat", Rules.ADMIRAL_SEAT)) == OrderKinds.DEPUTY_SEAT and ProductionRow.seat_tag(dep_row).contains("deputy"), str(dep_row))
	_check("ui: the human's own order's build-list row reads no deputy mark", not own_row.is_empty() and ProductionRow.seat_tag(own_row) == "", str(own_row))


## The card's Deputy and Dep. mode cells and the strip's deputy button, in the launched match: a press on the Deputy cell
## switches the deputy on and off, the Dep. mode cell steps the four presets in order, the strip follows and the cells say
## the preset. Then the summary line.
func _ui_cases(hud: Hud) -> void:
	await _frames(40)
	hud._close_others(null)
	var view := hud.command_view
	var d: Deputy = world.orders.deputy
	if d == null or world.human_role != "admiral" or not view.is_showing():
		_check("ui: an Admiral seat with the command view showing and a deputy", false)
	else:
		var card := view.card
		card.set_page("base")
		card.refresh()
		view.refresh()
		var strip: Button = view.strip._b["deputy"]
		_check("ui: the strip says exactly DEPUTY off while the deputy is off", strip.text == "DEPUTY off", strip.text)
		_check("ui: the Deputy cell is not lit and says Off", not bool(CardState.snapshot(card, "base", "deputy").get("picked", false)) and str(CardState.snapshot(card, "base", "deputy")["sub"]) == "Off")
		CardActions.run(card, "base", "deputy")
		_check("ui: a press on the Deputy cell answers on the result line", view.overlay.result_text == "Deputy: Balanced", view.overlay.result_text)
		_check("ui: the deputy is on with Balanced after the order is carried out", await _wait_preset(d, "balanced"), d.preset)
		view.refresh()
		_check("ui: the strip reads Deputy: Balanced", strip.text == "Deputy: Balanced", strip.text)
		card.refresh()
		var on_cell := CardState.snapshot(card, "base", "deputy")
		_check("ui: the Deputy cell is lit and says Balanced", bool(on_cell.get("picked", false)) and str(on_cell["sub"]) == "Balanced", str(on_cell))
		CardActions.run(card, "base", "deputy")
		_check("ui: a second press switches it off", await _wait_preset(d, "off"), d.preset)
		view.refresh()
		_check("ui: and the strip is back to exactly DEPUTY off", strip.text == "DEPUTY off", strip.text)
		var seen: Array = []
		for i in 4:
			CardActions.run(card, "base", "deputy_preset")
			var want: String = AdmiralProfileData.PRESET_NAMES[(i + 1) % 4]
			seen.append(want if await _wait_preset(d, want) else d.preset)
		_check("ui: the preset cell steps attack, defend, economy, balanced and turns the deputy on", seen == ["attack", "defend", "economy", "balanced"], str(seen))
		card.refresh()
		_check("ui: the preset cell says the preset in force", str(CardState.snapshot(card, "base", "deputy_preset")["sub"]) == "Balanced")
		strip.pressed.emit()
		_check("ui: a click on the strip's deputy button switches it off", await _wait_preset(d, "off"), d.preset)
		strip.pressed.emit()
		_check("ui: and on again with the preset last used", await _wait_preset(d, "balanced"), d.preset)
		strip.pressed.emit()
		await _wait_preset(d, "off")
		_build_list_cases(view)
	print("deputy_check: %d failures (%d checks)" % [_fails, _checks])
	get_tree().quit()

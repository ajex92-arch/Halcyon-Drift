extends Node
## WHAT THIS IS: the "capital minute probe": a check (and, later, a measuring
## tool) for the pilot save switch. The switch (--pilot-save-for=destroyer or
## =battlecruiser, with --pilot-save-seats=<slot list>) makes the named computer
## pilots save their money for one capital hull instead of buying cheaper
## ships on the way. This probe plays a computer-only match with the switch set
## and asks: did a saving pilot really buy nothing cheaper than the capital hull,
## could the test have caught a cheaper buy at all (do pilots that do not save
## buy cheaper hulls in the same run), and does every named pilot's stats page
## carry the "first_capital" record?
##
## HOW IT WORKS: it reads the match and draws no random numbers, so the match
## plays exactly as without it. It reads the two options itself (Game.opt) and,
## when the game has the option helper (Game.pilot_save_target), checks that the
## helper agrees with its own reading. Every tick it watches each pilot's hull
## (PilotProfile.hull_id): a move to a different hull that costs less than the
## target is a cheap buy, except the move from no hull to the free scout (a death
## clears the hull, and a saver then takes the scout). It also notes when each
## team unlocked the target hull and whether a named pilot ever held the price
## plus the 120-credit reserve. The "afforded" note is kept for each pilot, and
## only from the tick on which that pilot's own team has the target unlocked.
## At the end (--secs, or when the match is over) it prints one line per case,
## "capital_minute_probe: PASS <case>", "capital_minute_probe: FAIL <case> <detail>"
## or "capital_minute_probe: NOT RUN <case> <detail>", and the final line
## "capital_minute_probe: <k> failures, <m> not run" (k the failed cases, m the
## cases not run; both are always printed, even at 0), and quits. The cases:
##   C0 seats    a named seat has a pilot page on both teams, every named seat that
##               exists does so on both teams, and the game's helper agrees.
##   C1 save     no named pilot bought a hull cheaper than the target, and at least
##               one named saver whose team had unlocked the target and who then
##               held the price plus the reserve really flew it (its page's
##               first_capital record has the target as its hull). Printed as NOT
##               RUN (counted in m, never a pass) when no named pilot's team had
##               unlocked the target and the pilot afforded it, or when that
##               happened only in the last 60 seconds, since the switch was then not
##               put to the test. A saver afforded more than 60 seconds before the
##               end with no capital record is a FAIL, except the computer Admiral's
##               seat when it never launched after affording (INFO, see C2). (The
##               60-second window is a default of the build, still open for the
##               designer.)
##   C1b control at least one pilot that is not named bought a cheaper hull, so the
##               detector of C1 can see a buy at all.
##   C2 record   every named pilot's stats page (StatsRecorder, which needs
##               --record-stats) has the "first_capital" key in its to_dict(), and
##               the value is not null for a pilot that afforded the target more
##               than 60 seconds before the end. Two exceptions. The computer
##               Admiral's seat never launches by itself (it flies only when the
##               game sends it), so when it never launched after it afforded the
##               target, early or late, it is not tested: one INFO line names it, it
##               is in neither k nor m, and if every pilot that afforded the target
##               is left out this way the case prints NOT RUN once, counted once in
##               m, never a PASS. Any other seat with a null record is a FAIL, and a
##               null in the last 60 seconds is skipped: the case prints NOT RUN
##               once, counted once in m, and no PASS, whatever the number of
##               skipped pilots. A run in which no pilot afforded the target
##               checks the key only and says nothing about the record's value.
## Just before the final line it prints the match end, "match over" or "time limit",
## with the game time and the winner (-1 when there is none); the run length is read
## from that line, not from --secs. Each pilot's line carries its first_capital hull,
## minute and second. One "afford" line per named pilot gives the game time it
## afforded the target and the margin to the 60-second window.
## A seat above 5 (the default list names seat 9) has no pilot in the normal match
## and is reported as absent, never as a failure.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/; the stats file must be in a folder that exists):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --seed=7 --sim-only --record-stats=<run folder>/stats.json --pilot-save-for=destroyer --pilot-save-seats=1,5,9 --test=capital_minute_probe --secs=900
## Options of the probe:
##   --secs=N              how many game seconds to watch (default 1800).
##   --pilot-save-for=X    the hull to save for: destroyer or battlecruiser (read by
##                         the game, and by the probe for its own check).
##   --pilot-save-seats=L  the seats that save, a comma list of slot numbers (default
##                         1,5,9; seat 5 is the computer Admiral).
##   --capmin-unlock       probe only, off by default: in setup, both teams get the
##                         capital facility and the destroyer research, so the save
##                         case can run (the battlecruiser stays locked, so with
##                         --pilot-save-for=battlecruiser the save case is NOT RUN).
##                         The switch sets each team's capital facility, which also
##                         opens the Admiral's capital saving and production, the
##                         capital research column, msIon and waveArmor3, so an
##                         unlocked match is a different match from the default row.
## Never use --bank or --late with it: both hand out money or research and would
## hide the saving.
##
## WHO USES IT: main.gd loads it for --test=capital_minute_probe. The lead's check
## list runs it as the row "capital_minute".

## Game time (seconds) to watch for when --secs is not given.
const DEFAULT_SECS := 1800.0
## The seats that save when --pilot-save-seats is not given.
const DEFAULT_SEATS := [1, 5, 9]
## The two hulls a pilot can save for.
const TARGETS := ["destroyer", "battlecruiser"]
## The credits a pilot keeps spare when it buys a hull (PilotShopping.shop).
const RESERVE := 120.0
## Seconds before the end of the run in which a missing capital record is not a
## failure (the pilot had no time left to fly the hull).
const LATE_WINDOW := 60.0
## Every printed line starts with this.
const TAG := "capital_minute_probe: "
## The name of the option helper in the game, when the build has it.
const HELPER := "pilot_save_target"

## True when --capmin-unlock is given: setup() then unlocks the destroyer for both
## teams. Off by default.
var _unlock_now := false
## The running match (set by setup()).
var world: World
## Game time (seconds) at which to stop.
var secs := DEFAULT_SECS
## The hull the named pilots save for ("" when the option is missing or wrong).
var target := ""
## The price of the target hull (the destroyer's when there is no target).
var target_price := 0.0
## The named seats (slot numbers), as the probe reads them.
var seats: Array = []
## Every pilot with a page (no bought ship's crew).
var _pilots: Array = []
## Whether the game has the option helper.
var _helper_present := false
## How many pilots the helper disagreed with the probe's own reading on.
var _helper_bad := 0
## Each pilot's hull on the previous tick: PilotProfile -> hull id.
var _prev := {}
## The cheap buys of named pilots (one text for each).
var _flags: Array = []
## How many cheaper-hull buys pilots that are not named made (the control).
var _control_buys := 0
## For each named pilot (PilotProfile -> game time): the first tick on which its
## team had the target unlocked and its credits were at least the price plus the
## reserve. A pilot with no entry never afforded the target.
var _afforded_at := {}
## For each pilot with an entry in _afforded_at (PilotProfile -> count): how many
## ships its stats page had counted as launched on the tick it afforded the target.
var _launches_at := {}
## Per team: the game time the team first had the target unlocked, or -1.
var _unlock_at: Array = [-1.0, -1.0]
## Per team: the game time the first ship of the target hull was in space, or -1
## (the probe's own copy of the first-seen note of the difficulty probe).
var _first_seen: Array = [-1.0, -1.0]
## The match clock at the last tick counted.
var _last_time := 0.0
## True once the final line is printed, so it is printed only once.
var _done := false
## How many cases failed.
var _failures := 0
## How many cases were not run.
var _not_run := 0


## main.gd calls this once, right after the World is built. Read the options and
## the pilots (the stats pages do not exist yet: they are made after this call).
func setup(w: World) -> void:
	world = w
	secs = float(Game.opt("secs", DEFAULT_SECS))
	# Step 1: the target hull and the named seats, from the options.
	var raw_target = Game.opt("pilot-save-for")
	if raw_target is String and TARGETS.has(raw_target):
		target = raw_target
	var raw_seats = Game.opt("pilot-save-seats")
	if raw_seats is String:
		for part: String in (raw_seats as String).split(","):
			var s := part.strip_edges()
			if s.is_valid_int():
				seats.append(int(s))
	if seats.is_empty():
		seats = DEFAULT_SEATS.duplicate()
	# The probe-only switch: unlock the destroyer for both teams (the same lines as
	# the late-game test setup, for the capital facility and the destroyer research).
	var raw_unlock = Game.opt("capmin-unlock")
	_unlock_now = raw_unlock is bool and raw_unlock
	if _unlock_now:
		for t in 2:
			var ts := world.teams[t] as TeamState
			ts.facilities["capital"] = true
			ts.done["destroyerChassis"] = true
	var price_of := target if target != "" else "destroyer"
	target_price = float(Ships.HULLS[price_of]["price"])
	# Step 2: the pilots, and (when the game has the helper) whether it agrees.
	_helper_present = Game.has_method(HELPER)
	for p: PilotProfile in world.profiles:
		if p.is_crew:
			continue
		_pilots.append(p)
		if _helper_present:
			var got = Game.call(HELPER, p.slot)
			var want := target if seats.has(p.slot) else ""
			if str(got) != want:
				_helper_bad += 1
	print(TAG, "setup target=", target, " seats=", seats, " secs=", secs, " helper=", _helper_present)


## Every tick (after the World's own tick): when the World ticked this frame,
## watch the hulls, the credits and the unlock; stop at the end time or when the
## match is over.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	if world.time > _last_time:
		_last_time = world.time
		_track()
	if world.time >= secs or world.phase != "play":
		_finish()


## Whether pilot `p` is one of the named (saving) pilots.
func _is_named(p: PilotProfile) -> bool:
	return target != "" and seats.has(p.slot)


## One tick: look for the team's unlock of the target first (so that the unlock's
## own tick counts), then for a move to a cheaper hull and for the credits of a
## named pilot.
func _track() -> void:
	if target != "":
		for t in 2:
			if float(_unlock_at[t]) < 0.0 and (world.teams[t] as TeamState).ship_unlocked(target):
				_unlock_at[t] = world.time
	for p: PilotProfile in _pilots:
		var named := _is_named(p)
		var h: String = p.hull_id
		if not _prev.has(p):
			# The first tick: this is the start hull, not a buy.
			_prev[p] = h
		else:
			var before: String = _prev[p]
			if h != before and h != "" and Ships.HULLS.has(h):
				var free_scout := before == "" and h == Ships.FREE_HULL
				if not free_scout and float(Ships.HULLS[h]["price"]) < target_price:
					if named:
						_flags.append("team %d seat %d bought %s at %.1f" % [p.team, p.slot, h, world.time])
					else:
						_control_buys += 1
			_prev[p] = h
		# Afforded counts only after this pilot's own team has the target. The test is
		# credits against the price plus the reserve only: it ignores the trade-in of
		# the hull the pilot holds, which the shop counts, so a saver that buys with
		# trade-in may be flagged late or never. That can only give a false NOT RUN,
		# never a false PASS.
		if named and not _afforded_at.has(p) and float(_unlock_at[p.team]) >= 0.0 and p.credits >= target_price + RESERVE:
			_afforded_at[p] = world.time
			_launches_at[p] = _launches_of(p)
	if target == "":
		return
	for s: Ship in world.ships:
		if s.alive and s.team <= 1 and s.hull_id == target and float(_first_seen[s.team]) < 0.0:
			_first_seen[s.team] = world.time


## Print the cases and the final line, and end the run.
func _finish() -> void:
	if _done:
		return
	_done = true
	# Step 0: the option itself.
	if target == "":
		_fail("setup", "no valid --pilot-save-for (destroyer or battlecruiser)")
	# Step 0b: the measurement lines (no pass or fail on the minutes).
	_print_measures()
	_print_afford()
	# Step 1: C0, the named seats.
	var on_team: Array = [{}, {}]
	for p: PilotProfile in _pilots:
		(on_team[p.team] as Dictionary)[p.slot] = true
	var any_both := false
	var odd: Array = []
	for s: int in seats:
		var a: bool = (on_team[0] as Dictionary).has(s)
		var b: bool = (on_team[1] as Dictionary).has(s)
		if a and b:
			any_both = true
		elif a or b:
			odd.append(s)
		print(TAG, "seat ", s, " ", "present" if (a or b) else "absent")
	if any_both and odd.is_empty() and _helper_bad == 0:
		_pass("seats")
	else:
		_fail("seats", "both-teams seat found=%s one-team-only seats=%s helper disagreed on %d pilots" % [any_both, odd, _helper_bad])
	# Step 2: C1 and C1c, a named pilot buying a cheaper hull.
	# reached: a named pilot's team had the target unlocked and the pilot then held
	# the price plus the reserve. early: that happened more than LATE_WINDOW before
	# the end, so the pilot had time to fly it.
	var reached := not _afforded_at.is_empty()
	var early := false
	var first_afforded := -1.0
	for p: PilotProfile in _afforded_at:
		var at := float(_afforded_at[p])
		if at <= world.time - LATE_WINDOW:
			early = true
		if first_afforded < 0.0 or at < first_afforded:
			first_afforded = at
	if not _flags.is_empty():
		_fail("save", "%d cheaper-hull buys: %s" % [_flags.size(), _joined(_flags.slice(0, 5))])
	elif reached and _saver_flew_target():
		_pass("save")
	elif reached and early:
		_fail("save", "a named saver afforded the %s (first at %.1f s of %.1f) but no named pilot's page has it as first_capital (stats recorder %s)" % [target, first_afforded, world.time, "present" if get_parent().get("stats") != null else "missing"])
	elif reached:
		_skip("save", "(afforded only in the last %.0f s)" % LATE_WINDOW)
	else:
		_skip("save", "(target never unlocked or never afforded)")
	print(TAG, "reach=", reached, " flags=", _flags.size())
	# Step 3: C1b, the control: a pilot that is not named does buy cheaper hulls.
	if _control_buys >= 1:
		_pass("control")
	else:
		_fail("control", "no unnamed pilot bought a hull cheaper than the target in %.0f seconds" % world.time)
	# Step 4: C2, the stats page of every named pilot has the first_capital key.
	_check_record()
	# The match end: the run length comes from here, never from --secs.
	print(TAG, "match over" if world.phase != "play" else "time limit", " at ", world.time, " s (winner ", world.winner, ")")
	print(TAG, _failures, " failures, ", _not_run, " not run")
	get_tree().quit()


## Whether a named pilot's page has the target as its first_capital hull.
func _saver_flew_target() -> bool:
	for p: PilotProfile in _pilots:
		if not _is_named(p):
			continue
		var page := _page_of(p)
		if page == null:
			continue
		var fc = page.to_dict().get("first_capital")
		if fc is Dictionary and str((fc as Dictionary).get("hull", "")) == target:
			return true
	return false


## C2: the stats recorder's page of each named pilot has the "first_capital" key
## in its to_dict(), and the value is a record (not null) for a pilot that afforded
## the target more than LATE_WINDOW seconds before the end. A null for a pilot that
## afforded it only inside the window is skipped: the case then prints NOT RUN once
## (naming those pilots, counted once in m) and no PASS. A pilot that never afforded
## the target is checked for the key only. The computer Admiral's seat is left out
## when its record is null and it launched no ship after the tick on which it
## afforded the target (that seat flies only when the game sends it): one INFO line
## names it, and it joins neither the nulls nor the late list. When at least one
## pilot afforded the target and all of them are left out, the case prints NOT RUN
## once (counted once in m) and no PASS.
func _check_record() -> void:
	var rec = get_parent().get("stats")
	if rec == null:
		_fail("record", "no stats recorder (the row lacks --record-stats)")
		return
	var missing: Array = []
	var nulls: Array = []
	var late: Array = []
	var checked := 0
	var flagged_n := 0
	var left_out_n := 0
	for p: PilotProfile in _pilots:
		if not _is_named(p):
			continue
		var page := _page_of(p)
		checked += 1
		var who := "team %d seat %d" % [p.team, p.slot]
		if page == null:
			missing.append("%s (no page)" % who)
			continue
		var d := page.to_dict()
		if _afforded_at.has(p):
			flagged_n += 1
		if not d.has("first_capital"):
			missing.append(who)
		elif d["first_capital"] == null and _afforded_at.has(p):
			var at := float(_afforded_at[p])
			if p.role == "admiral" and _launches_of(p) == int(_launches_at.get(p, 0)):
				# The computer Admiral's seat flies only when sent: no launch after the
				# afford tick, so there is no record to ask for. Not tested, not a fail.
				left_out_n += 1
				print(TAG, "INFO record team %d seat %d (admiral) not tested: no launch after afford at %.1f s (the Admiral's seat flies only when sent)" % [p.team, p.slot, at])
			elif at <= world.time - LATE_WINDOW:
				nulls.append("%s (afforded at %.1f s)" % [who, at])
			else:
				late.append(who)
	if checked == 0:
		_fail("record", "no named pilot with a page")
	elif missing.is_empty() and nulls.is_empty():
		# PASS only when no pilot was skipped; a skipped pilot makes the case not run.
		if late.is_empty() and not (flagged_n > 0 and left_out_n == flagged_n):
			_pass("record")
	else:
		var parts: Array = []
		if not missing.is_empty():
			parts.append("first_capital key missing for: %s" % _joined(missing))
		if not nulls.is_empty():
			parts.append("first_capital is null for a saver that afforded the target: %s" % _joined(nulls))
		_fail("record", _joined(parts))
	# The record case counts as not run once, whatever the number of skipped pilots.
	if checked > 0 and not late.is_empty():
		_skip("record", "%s (null in the last %.0f s)" % [_joined(late), LATE_WINDOW])
	elif flagged_n > 0 and left_out_n == flagged_n:
		# Every pilot that afforded the target was left out: nothing was tested, never a PASS.
		_skip("record", "(no flagged pilot tested)")


## How many launches the stats page of pilot `p` has counted so far (its public
## "launches" field, read without any call that has side effects), or 0 when there
## is no page.
func _launches_of(p: PilotProfile) -> int:
	var page := _page_of(p)
	if page == null:
		return 0
	return page.launches


## The stats page of pilot `p`, or null when there is no recorder or no page.
func _page_of(p: PilotProfile) -> StatsPilotRecord:
	var rec = get_parent().get("stats")
	if rec == null:
		return null
	for pg: StatsPilotRecord in (rec as StatsRecorder).pages:
		if pg.profile == p:
			return pg
	return null


## A game time as match minutes with one decimal, or "never" for a time below 0.
func _minutes(t: float) -> String:
	return "never" if t < 0.0 else "%.1f" % (t / 60.0)


## The measurement lines: one per pilot (its first capital launch and capital
## minutes from the stats page, "never" and 0.0 when the build or the run has none),
## then per team the first target ship in space and the team's unlock of the target.
func _print_measures() -> void:
	for p: PilotProfile in _pilots:
		var first := "never"
		var cap_min := 0.0
		var page := _page_of(p)
		if page != null:
			var d := page.to_dict()
			if d.get("first_capital") is Dictionary:
				var fc: Dictionary = d["first_capital"]
				# "minute" is the match clock in whole minutes, rounded down.
				first = "%s minute=%d (whole minutes, rounded down) second=%.1f" % [str(fc.get("hull", "")), int(fc.get("minute", 0)), float(fc.get("second", 0.0))]
			# capital_min is the minutes flown in capital hulls (the stats key of that
			# name), NOT the minute of the first capital launch.
			cap_min = float(d.get("capital_min", 0.0))
		print(TAG, "pilot team=%d seat=%d saving=%s hull=%s first_capital=%s capital_min=%.1f (minutes flown in capital hulls, not the minute of the first capital)" % [p.team, p.slot, "yes" if _is_named(p) else "no", p.hull_id, first, cap_min])
	for t in 2:
		# The first target ship counts any live ship of that hull on the team, the
		# Admiral's included, not only a saver's.
		print(TAG, "team %d first %s (any live ship, the Admiral's included) at %s" % [t, target, _minutes(float(_first_seen[t]))])
		print(TAG, "team %d unlock %s at %s" % [t, target, _minutes(float(_unlock_at[t]))])


## One line per named pilot: the game time it afforded the target (its team had it
## unlocked and its credits reached the price plus the reserve) and the margin to the
## late window, which opens LATE_WINDOW seconds before the end of the run. A positive
## margin is the seconds by which the pilot afforded it before the window (a null
## record is then a failure); a negative one means inside the window (NOT RUN).
func _print_afford() -> void:
	for p: PilotProfile in _pilots:
		if not _is_named(p):
			continue
		if _afforded_at.has(p):
			var at := float(_afforded_at[p])
			var margin := (world.time - LATE_WINDOW) - at
			print(TAG, "afford team=%d seat=%d at %.1f s, margin to the %.0f s window %+.1f s (end %.1f s)" % [p.team, p.slot, at, LATE_WINDOW, margin, world.time])
		else:
			print(TAG, "afford team=%d seat=%d never (the trade-in is not counted)" % [p.team, p.slot])


## The texts of `parts` in one line, separated by "; ".
func _joined(parts: Array) -> String:
	var out := ""
	for x in parts:
		out += ("; " if out != "" else "") + str(x)
	return out


## Print a passed case.
func _pass(label: String) -> void:
	print(TAG, "PASS ", label)


## Print a case that was not run and count it.
func _skip(label: String, detail: String) -> void:
	_not_run += 1
	print(TAG, "NOT RUN ", label, " ", detail)


## Print a failed case and count it.
func _fail(label: String, detail: String) -> void:
	_failures += 1
	print(TAG, "FAIL ", label, " ", detail)

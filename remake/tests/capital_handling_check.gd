extends Node
## WHAT THIS IS: the check of the "capital_handling" test switch (rule variant
## capital_handling, start-screen button "Capital handling (test)"). With the
## switch on, the two size class 3 hulls, the Destroyer and the Battlecruiser,
## get main engines (f_accel) x1.30, side thrust (f_strafe) x1.10, turn rate
## (f_turn) x1.10 and kick cap (f_kick_cap) x1.10; reverse thrust and top speed
## stay as they are. With the switch off, or for any other hull, every number is
## exactly what it was.
##
## HOW IT WORKS: it launches one ship of each hull, takes the ship away from its
## engine pods (a bare ship, because the pods multiply after the switch), works
## its numbers out through the game's own ShipStats.recompute with the variant
## off, sets the variant on in Game.variants and works them out again. It
## compares the two as ratios (is_equal_approx, never ==): 1.00 for every number
## of every hull but the two capital ships, the factors above for those two (on
## team 0, and again on team 1, because the switch is for both teams), and 1.00
## again when the variant is put back to off (nothing piles up from one
## recompute to the next). The new code is reached only through the rule
## variants (Game.variants, Rules.VARIANT_DEFAULTS) and the feature registry
## (FeatureRegistry.FEATURES, ResourceLoader.exists on the script path), never
## by a typed name, so a tree without the switch fails by FAIL lines and never by
## a parse error. A second group asks the start screen's state step, written as
## a function (StartScreen.set_capital_handling: it writes "on" or "off" into
## Game.variants, the match-wide dictionary, and leaves the per-team table alone),
## and a third the hangar card (FlightTimes.line_for: blank for the Destroyer and
## the Battlecruiser with the switch on, today's sentence with it off, and the
## same sentence on and off for every other hull).
## It prints a PASS or FAIL line for every case, then
## "capital_handling_check: N checks, M failures" and, when M is 0,
## "capital_handling_check: 0 failures". It also counts it as a failure when
## fewer than MIN_RATIOS ratio cases ran.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --seed=1 --no-pilots --no-jungle --no-admiral-ai --test=capital_handling_check
##
## WHO USES IT: main.gd loads it for --test=capital_handling_check. It changes
## only units of a frozen match that is thrown away, and puts the variant back
## as it found it.

## The variant key of the switch.
const KEY := "capital_handling"
## The script of the switch's feature module.
const SCRIPT_PATH := "res://scripts/features/capital_handling.gd"
## The hulls the switch changes: the size class 3 hulls.
const CAPITALS := ["destroyer", "battlecruiser"]
## The factor on the main engines' push of a capital ship.
const ACCEL_FACTOR := 1.30
## The factor on the side thrust, the turn rate and the kick cap.
const SIDE_FACTOR := 1.10
## The fewest ratio cases a green run must have counted.
const MIN_RATIOS := 8
## The numbers that are compared: the Ship variable and the factor the switch
## gives it for a capital ship.
const NUMBERS := {
	"f_max": 1.0, "f_accel": ACCEL_FACTOR, "f_reverse": 1.0,
	"f_strafe": SIDE_FACTOR, "f_turn": SIDE_FACTOR, "f_kick_cap": SIDE_FACTOR,
}

## The running match (set by setup()).
var world: World
## How many checks have run so far.
var checks := 0
## How many of them were ratio cases.
var ratios := 0
## How many things have gone wrong so far.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match
## and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run every group of checks, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had: bool = Game.variants.has(KEY)
	var old: Variant = Game.variants.get(KEY, "off")
	_check_registry()
	_check_hulls()
	_check_state_step()
	_check_card()
	if had:
		Game.variants[KEY] = old
	else:
		Game.variants.erase(KEY)
	_expect(ratios >= MIN_RATIOS, "at least %d ratio cases ran (%d did)" % [MIN_RATIOS, ratios])
	print("capital_handling_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("capital_handling_check: 0 failures")
	get_tree().quit()


## Count one check, print its PASS or FAIL line (the one counting helper).
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if ok:
		print("capital_handling_check: PASS %s" % what)
	else:
		failures += 1
		print("capital_handling_check: FAIL %s" % what)


## The switch is declared with the default "off" and has its line in the feature
## registry, and its script is there.
func _check_registry() -> void:
	_expect(str(Rules.VARIANT_DEFAULTS.get(KEY, "")) == "off", "the variant %s is declared in Rules.VARIANT_DEFAULTS with the default off" % KEY)
	var listed := false
	for entry: Array in FeatureRegistry.FEATURES:
		if str(entry[0]) == KEY:
			listed = true
	_expect(listed, "the feature registry has a line for %s" % KEY)
	_expect(ResourceLoader.exists(SCRIPT_PATH), "the feature module script %s exists" % SCRIPT_PATH)


## Every hull on team 0, and the two capital ships also on team 1: the numbers
## with the variant off against the numbers with it on.
func _check_hulls() -> void:
	for hid: String in Ships.ORDER:
		_check_hull(hid, 0, CAPITALS.has(hid))
	for hid: String in CAPITALS:
		_check_hull(hid, 1, true)


## The start screen's state step: the function the button calls puts "on" or "off" in
## Game.variants (what --variant fills and the match header writes), reads back through
## Game.variant(), and never touches the per-team table.
func _check_state_step() -> void:
	StartScreen.set_capital_handling(true)
	_expect(str(Game.variants.get(KEY, "")) == "on", "the button's state step writes on into Game.variants")
	_expect(Game.variant(KEY) == "on" and StartScreen.capital_handling_is_on(), "the switch reads back as on")
	_expect(not (Game.team_variants[0] as Dictionary).has(KEY) and not (Game.team_variants[1] as Dictionary).has(KEY), "the per-team table does not hold the switch (both teams)")
	_expect(FeatureRegistry.is_on(KEY), "the feature registry sees the switch on")
	StartScreen.set_capital_handling(false)
	_expect(str(Game.variants.get(KEY, "")) == "off", "the button's state step writes off into Game.variants")
	_expect(Game.variant(KEY) == "off" and not StartScreen.capital_handling_is_on(), "the switch reads back as off")
	_expect(not FeatureRegistry.is_on(KEY), "the feature registry sees the switch off")


## The hangar card: with the switch on the Destroyer's and the Battlecruiser's sentence is blank
## and every other hull's is what it was; with it off the two have today's sentence.
func _check_card() -> void:
	Game.variants[KEY] = "off"
	var off := {}
	for hid: String in Ships.ORDER:
		off[hid] = FlightTimes.line_for(hid)
	Game.variants[KEY] = "on"
	for hid: String in Ships.ORDER:
		var on := FlightTimes.line_for(hid)
		if CAPITALS.has(hid):
			_expect(on == "", "%s card is blank with the switch on" % hid)
			_expect(str(off[hid]) != "" or not Rules.big_hull_flight(), "%s card has today's sentence with the switch off" % hid)
		else:
			_expect(on == str(off[hid]), "%s card is the same with the switch on and off" % hid)


## The numbers of one new ship of hull `hid` for team `team` with the variant
## off, on and off again; `changed` says whether the switch changes this hull.
func _check_hull(hid: String, team: int, changed: bool) -> void:
	var s := _launch(hid, team)
	if s == null:
		_expect(false, "%s team %d: a ship was launched" % [hid, team])
		return
	s.parts = null
	Game.variants[KEY] = "off"
	ShipStats.recompute(s, true)
	var off := _numbers(s)
	Game.variants[KEY] = "on"
	ShipStats.recompute(s, true)
	var on := _numbers(s)
	Game.variants[KEY] = "off"
	ShipStats.recompute(s, true)
	var back := _numbers(s)
	for key: String in NUMBERS:
		var want: float = float(NUMBERS[key]) if changed else 1.0
		# The kick cap belongs to the ships-of-the-line flight: without that model the
		# ship has none to multiply (the card check below has the same guard).
		if key == "f_kick_cap" and not s.f_line:
			want = 1.0
		_ratio("%s team %d: %s on / off" % [hid, team, key], float(off[key]), float(on[key]), want)
		if changed and team == 0:
			_ratio("%s team %d: %s off again / off" % [hid, team, key], float(off[key]), float(back[key]), 1.0)
	s.alive = false
	world.registry.rebuild_hashes()


## Launch a ship of hull `hid` for `team` with nobody at the controls, or null.
func _launch(hid: String, team: int) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	if s != null:
		s.controller = null
	return s


## The compared numbers of ship `s`, by Ship variable name.
func _numbers(s: Ship) -> Dictionary:
	var out := {}
	for key: String in NUMBERS:
		out[key] = float(s.get(key))
	return out


## One ratio case: `on` over `off` is `want`. A number that is 0 in the old
## state has nothing to scale, so it must still be 0 and `want` must be 1.
func _ratio(label: String, off: float, on: float, want: float) -> void:
	ratios += 1
	if off == 0.0:
		_expect(on == 0.0 and want == 1.0, "%s (the old number is 0, the new one is %s)" % [label, on])
	else:
		_expect(is_equal_approx(on / off, want), "%s is x%.4f, wanted x%.2f (%s -> %s)" % [label, on / off, want, off, on])

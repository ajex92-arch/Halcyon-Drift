extends Node
## WHAT THIS IS: the check of the computer's passive templates (CS7 in its cut form, slices CS7c-1 and CS7c-2). The
## table Builds.CPU_TEMPLATES holds two or three templates for each (temperament, hull) pair of the computer's wish
## lists, each of two passive parts. With the cpu_templates switch on, a computer pilot buys the for-sale parts of one
## of them, picked by the match seed, its seat and its life (its deaths); it prefers the templates its Admiral's
## composition call names (the tag anti_strike); and it may fly home for a template part it lacks. With the switch
## off it buys as before.
##
## HOW IT WORKS: it builds the normal match with no pilots and freezes it (no physics). It reads the table through the
## script's constants (get_script_constant_map), so the check parses on a game without the table and is then red on
## its own FAIL lines. It makes two pilot records of its own (team 0, seat 3, the flex role, so the support
## temperament, on a Support Corvette) and a pilot brain for each (PilotAI), calls the brain's shop() at the lives 0, 1
## and 2, and asks wants_shopping() for a launched ship, with the switch (Game.variants) and the team's composition
## call (TeamState.comp_call) set by the check and put back after. Today only the PD Module is for sale
## (Parts.for_sale), so a pick shows as whether the PD Module is bought: one of the Support Corvette's three templates
## carries it. It uses no timing. EXPECTED_CHECKS is the number of checks the run must make: 7 table + 5 buying +
## 5 trip home = 17. A different count is itself a failure, so a check that quietly stops running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=cpu_template_check
##
## HOW TO READ THE OUTPUT: a "cpu_template_check: FAIL <what>" line for each difference, then
## "cpu_template_check: N checks, K failures" (and, only when K is 0, "cpu_template_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=cpu_template_check; a check list may run it. It adds pilot records, sets
## the switch and launches a ship in the match it builds, so it is only for this check.

## How many checks one run must make (7 table + 5 buying + 5 trip home).
const EXPECTED_CHECKS := 17
## The switch this check sets (Rules.VARIANT_DEFAULTS).
const SWITCH := "cpu_templates"
## How many records the table must hold.
const COUNT := 21
## How many of them carry the PD Module (and so the tag anti_strike).
const PD_COUNT := 6
## How many (temperament, hull) pairs the wish lists and the two late first picks name.
const PAIRS := 23
## The seat of the check's own pilot records (team 0); with the flex role, the support temperament.
const SEAT := 3
## The credits a check pilot holds before each shop and each trip question.
const PURSE := 3000.0
## The slot kinds of a passive part.
const PASSIVE_KINDS := ["utility", "engine", "armour", "shield", "reactor"]

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The table Builds.CPU_TEMPLATES, or [] on a game without it (read by _run()).
var _rows: Array = []
## The life at which the buying pilot buys the PD Module with no call (-1 when not exactly one does).
var _pd_life := -1


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("cpu_template_check: FAIL %s" % what)


## Read the table, run every group, put the switch back, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var saved := Game.variant(SWITCH)
	var consts: Dictionary = (load("res://scripts/data/builds.gd") as Script).get_script_constant_map()
	_rows = consts.get("CPU_TEMPLATES", [])
	_group_table()
	_group_buy()
	_group_trip()
	Game.variants[SWITCH] = saved
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("cpu_template_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("cpu_template_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("cpu_template_check: 0 failures")
	get_tree().quit()


## The table: its size; every record valid (Fit.validate), passive (its parts table rows of the passive kinds, no
## Standard row), its two parts named once each in "order", its stats the sum of its parts' (Fit.apply); the tag
## anti_strike on exactly the records that carry the PD Module; two or three records for every (temperament, hull) pair.
func _group_table() -> void:
	_expect(_rows.size() == COUNT, "table count: %d records, want %d" % [_rows.size(), COUNT])
	var valid := 0
	var passive := 0
	var two := 0
	var stats := 0
	var pd := 0
	var tagged := 0
	var same := 0
	for t: Dictionary in _rows:
		var parts: Dictionary = t["parts"]
		var order: Array = t["order"]
		if (Fit.validate(t)["errors"] as Array).is_empty():
			valid += 1
		if _passive(parts):
			passive += 1
		if parts.size() == 2 and order.size() == 2 and order[0] != order[1] and parts.values().has(order[0]) and parts.values().has(order[1]):
			two += 1
		if _stats_ok(t):
			stats += 1
		var has_pd := parts.values().has("pd_module")
		var has_tag := (t["tags"] as Array).has("anti_strike")
		if has_pd:
			pd += 1
		if has_tag:
			tagged += 1
		if has_pd == has_tag:
			same += 1
	_expect(valid == COUNT, "table valid: %d of %d records" % [valid, COUNT])
	_expect(passive == COUNT, "table passive: %d of %d records" % [passive, COUNT])
	_expect(two == COUNT, "table two parts: %d of %d records" % [two, COUNT])
	_expect(stats == COUNT, "table stats: %d of %d records" % [stats, COUNT])
	_expect(pd == PD_COUNT and tagged == PD_COUNT and same == COUNT, "table anti_strike tags: %d with the PD Module, %d tagged, %d agree, want %d, %d and %d" % [pd, tagged, same, PD_COUNT, PD_COUNT, COUNT])
	var covered := 0
	var off: Array = []
	for pair: Array in _pairs():
		var n := _count(String(pair[1]), String(pair[0]))
		if n >= 2 and n <= 3:
			covered += 1
		else:
			off.append("%s %s %d" % [pair[0], pair[1], n])
	_expect(covered == PAIRS, "table pairs: %d of %d pairs with 2 or 3 templates, the first not: %s" % [covered, PAIRS, str(off.slice(0, 3))])


## Buying with the switch: one shop() at each of the lives 0, 1 and 2 (PilotProfile.deaths), each from the same start
## (a docked pilot on a Support Corvette with PURSE credits and no part). The switch off: no life buys the PD Module (a
## control: the pilot buys by Builds.TEMPLATES, whose parts are not for sale). The switch on: exactly one life does (one
## of the three templates carries it, and consecutive lives take consecutive templates), and the same again; with the
## call anti_strike all three do (the one template tagged anti_strike); with the call anti_capital (no template tagged)
## the same one life as with no call.
func _group_buy() -> void:
	var p := PilotProfile.new("CPU template check", 0, SEAT, false)
	p.role = "flex"
	p.hull_id = "support"
	world.profiles.append(p)
	var brain := PilotAI.new(world, p)
	var ts: TeamState = world.teams[0]
	var call_was := ts.comp_call
	ts.comp_call = ""
	Game.variants[SWITCH] = "off"
	var off := _pd_lives(brain, p)
	_expect(off.is_empty(), "control switch off buys: lives buying the PD Module %s, want none" % str(off))
	Game.variants[SWITCH] = "on"
	var lives := _pd_lives(brain, p)
	_expect(lives.size() == 1, "picks vary by life: lives buying the PD Module %s, want exactly one of 0, 1 and 2" % str(lives))
	_pd_life = int(lives[0]) if lives.size() == 1 else -1
	var again := _pd_lives(brain, p)
	_expect(_pd_life >= 0 and again == lives, "same life, same pick: %s, then %s" % [str(lives), str(again)])
	ts.comp_call = "anti_strike"
	var called := _pd_lives(brain, p)
	_expect(called == [0, 1, 2], "anti_strike call: lives buying the PD Module %s, want [0, 1, 2]" % str(called))
	ts.comp_call = "anti_capital"
	var capital := _pd_lives(brain, p)
	_expect(lives.size() == 1 and capital == lives, "anti_capital call: lives buying the PD Module %s, want %s" % [str(capital), str(lives)])
	ts.comp_call = call_was
	Game.variants[SWITCH] = "off"


## The trip home for a template part, asked of a launched ship (wants_shopping()): with the switch on, the call
## anti_strike, PURSE credits and no part, the pilot flies home for the PD Module ("part:pd_module"); no part trip with
## a small bank, with the part already held, or with the switch off (three controls; a fourth, first, that the launch made a ship at all, so a missing ship fails loudly). The pilot's life is the one that
## bought the PD Module with no call, so the pick is the PD Module's template with the call or without it.
func _group_trip() -> void:
	var q := PilotProfile.new("CPU template trip", 0, SEAT, false)
	q.role = "flex"
	q.hull_id = "support"
	q.deaths = maxi(_pd_life, 0)
	world.profiles.append(q)
	var brain := PilotAI.new(world, q)
	brain.opening_done = true
	var s := world.launch(q)
	_expect(s != null, "control trip ship launched: World.launch() made no ship, so the trip question is never asked")
	var ts: TeamState = world.teams[0]
	var call_was := ts.comp_call
	ts.comp_call = "anti_strike"
	Game.variants[SWITCH] = "on"
	q.credits = PURSE
	var r := _trip(brain, s)
	_expect(r == "part:pd_module", "trip home for a template part: answered [%s], want [part:pd_module]" % r)
	q.credits = 1500.0
	r = _trip(brain, s)
	_expect(not r.begins_with("part:"), "control small bank: answered [%s], want no part trip" % r)
	q.credits = PURSE
	q.modules.append("pd_module")
	r = _trip(brain, s)
	_expect(not r.begins_with("part:"), "control part held: answered [%s], want no part trip" % r)
	q.modules.clear()
	Game.variants[SWITCH] = "off"
	r = _trip(brain, s)
	_expect(not r.begins_with("part:"), "control switch off trip: answered [%s], want no part trip" % r)
	ts.comp_call = call_was


# --- helpers ----------------------------------------------------------------------------

## True when every part of `parts` (slot id -> part id) is a table row of a passive kind and not a Standard row.
func _passive(parts: Dictionary) -> bool:
	for pid: Variant in parts.values():
		var id := String(pid)
		if not Parts.ROWS.has(id) or Parts.HIDDEN.has(id):
			return false
		if not PASSIVE_KINDS.has(String(Parts.ROWS[id]["kind"])):
			return false
	return true


## True when Fit.apply's stats of template `t` are its parts' stats added key by key.
func _stats_ok(t: Dictionary) -> bool:
	var want := {}
	for pid: Variant in (t["parts"] as Dictionary).values():
		var id := String(pid)
		if not Parts.ROWS.has(id):
			return false
		var st: Dictionary = Parts.ROWS[id]["stats"]
		for k: Variant in st.keys():
			want[k] = float(want.get(k, 0.0)) + float(st[k])
	return Fit.apply(t)["stats"] == want


## Every (temperament, hull) pair the templates must cover: the hull wish lists, then the two late first picks.
func _pairs() -> Array:
	var out: Array = []
	for temp: Variant in Ships.HULL_PREF:
		for h: Variant in Ships.HULL_PREF[temp]:
			out.append([String(temp), String(h)])
	for temp: Variant in Ships.WISH_LATE_FIRST:
		out.append([String(temp), String(Ships.WISH_LATE_FIRST[temp])])
	return out


## How many records of the table have hull `hull` and carry the temperament `temp` in their tags.
func _count(hull: String, temp: String) -> int:
	var n := 0
	for t: Dictionary in _rows:
		if String(t["hull"]) == hull and (t["tags"] as Array).has(temp):
			n += 1
	return n


## The lives (0, 1 and 2, set as the profile's deaths) at which one shop() of `brain` buys the PD Module, each from
## the same start: PURSE credits and no part (the kits and gear a shop buys stay; they do not touch the parts).
func _pd_lives(brain: PilotAI, p: PilotProfile) -> Array:
	var out: Array = []
	for life in 3:
		p.deaths = life
		p.credits = PURSE
		p.modules.clear()
		brain.shopping.shop()
		if p.modules.has("pd_module"):
			out.append(life)
	p.modules.clear()
	return out


## The answer of wants_shopping() for ship `s`, or "no ship" when the launch made none.
func _trip(brain: PilotAI, s: Ship) -> String:
	if s == null:
		return "no ship"
	return brain.shopping.wants_shopping(s)

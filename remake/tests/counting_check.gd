extends Node
## WHAT THIS IS: the check that the counting tools count the right ships: bought ships and wingmen (crews) and the
## computer Admiral stay out of the pilots' numbers, a shot's shooter is named, and a tool's late start keeps the
## middle turrets when --symmetric is given.
## HOW IT WORKS: setup() launches its own ships where a case needs them, gives each a brain by hand, calls the tool's
## own function and reads its counts. Nothing ticks between the calls, so a ship stands still. A tool is made from its
## file and freed again. A count that a tool does not have reads as null and fails its case.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --sim-only --seed=7 --map=standard --no-pilots --no-jungle --no-admiral-ai --test=counting_check
## Add --counting-case=captain for the captain check's late start, which needs a match nothing else has started late.
## The last line is "counting_check: N failures".
## WHO USES IT: main.gd loads it for --test=counting_check, a check for changes to the counting tools under tests/.

## The farming probe's file.
const FARMING := "res://tests/farming_probe.gd"
## The fun probe's file.
const FUN := "res://tests/fun_probe.gd"
## The fun probe's kill book.
const KILLS := "res://tests/lib/fun_probe_kills.gd"
## The fun probe's time part (the kill book is made with one).
const TIME := "res://tests/lib/fun_probe_time.gd"
## The flight gate's file.
const FLIGHT := "res://tests/flight_gate.gd"
## The pilot audit's file.
const AUDIT := "res://tests/pilot_audit.gd"
## The captain check's file.
const CAPTAIN := "res://tests/captain_check.gd"
## The fun probe's drift reading.
const DRIFT := "res://tests/lib/fun_probe_drift.gd"

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many checks failed.
var fails := 0


## main.gd calls this once, right after the World is built. The cases run here, in order; the late start goes last.
func setup(w: World) -> void:
	world = w
	process_physics_priority = 100
	if str(Game.opt("counting-case", "")) == "captain":
		_start_case("D2", CAPTAIN)
		return
	_farming_cases()
	_admiral_cases()
	_cause_cases()
	_flight_cases()
	_drift_cases()
	_start_case("D1", AUDIT)


## The first physics tick: print the result and quit.
func _physics_process(_dt: float) -> void:
	set_physics_process(false)
	print("counting_check: %d checks, %d failures" % [checks, fails])
	print("counting_check: %d failures" % fails)
	get_tree().quit()


## F1, F2: the farming probe's stuck ships and its lane pilots.
func _farming_cases() -> void:
	var farm := _tool(FARMING)
	farm.set("world", world)
	var crew := _ship(0, "fighter", true, 100, Vector2(MapLayout.CX, MapLayout.CY))
	_stand(farm, crew)
	var bought: Dictionary = (farm.get("_tot") as Dictionary).duplicate()
	var notes := (farm.get("_stuck_notes") as Array).size()
	crew.alive = false
	var pilot := _ship(0, "fighter", false, 2, Vector2(MapLayout.CX + 500.0, MapLayout.CY))
	_stand(farm, pilot)
	var both: Dictionary = farm.get("_tot")
	pilot.alive = false
	var ok := _is(bought, "crew_stuck_episodes", 1.0) and _is(bought, "crew_stuck_lane_episodes", 1.0) and _is(bought, "stuck_episodes", 0.0)
	ok = ok and _is(bought, "stuck_lane_episodes", 0.0) and _is(bought, "stuck_s", 0.0) and _is(bought, "stuck_hull_fighter", 0.0) and notes == 0
	ok = ok and _is(both, "stuck_episodes", 1.0) and _is(both, "stuck_lane_episodes", 1.0) and _is(both, "crew_stuck_episodes", 1.0)
	_expect("F1", ok, "bought ship %s (notes %d), then a pilot too %s" % [str(bought), notes, str(both)])

	var admiral := PilotProfile.new("count-adm", 0, 31, false)
	admiral.role = "admiral"
	var got: Array = [farm.call("_is_lane", crew.profile), farm.call("_is_lane", admiral), farm.call("_is_lane", pilot.profile)]
	_expect("F2", got == [false, false, true], "lane pilot? bought ship, Admiral, mid pilot: %s" % str(got))
	farm.free()


## A1 to A3: the Admiral's own deaths are counted apart.
func _admiral_cases() -> void:
	var at := Vector2(MapLayout.CX, MapLayout.CY)
	var hunter := _ship(0, "fighter", false, 3, at)
	var admiral := _ship(1, "fighter", false, 30, at)
	admiral.profile.role = "admiral"
	var pilot := _ship(1, "fighter", false, 4, at)
	var book: Object = (load(KILLS) as GDScript).new((load(TIME) as GDScript).new())
	book.call("on_unit_killed", world, admiral, DamageInfo.from_unit(hunter, 10.0, Rules.W_BOLT, at))
	var seen := "ship_deaths %s, admiral_deaths %s, deaths_by %s, pilot_kills %s" % [str(book.get("ship_deaths")), str(book.get("admiral_deaths")),
			str(book.get("deaths_by")), str(book.get("pilot_kills"))]
	_expect("A1", book.get("ship_deaths") == 0 and book.get("admiral_deaths") == 1 and (book.get("deaths_by") as Dictionary).is_empty()
			and book.get("pilot_kills") == 1, seen)

	var minion := world.spawn_minion(0, "fighter", "mid", at)
	book.call("on_unit_killed", world, admiral, DamageInfo.from_unit(minion, 10.0, Rules.W_BOLT, at))
	book.call("on_unit_killed", world, pilot, DamageInfo.from_unit(minion, 10.0, Rules.W_BOLT, at))
	var out: Dictionary = book.call("results", world, [], [], [0.0, 0.0, 0.0, 0.0], 0.0, 0.0)
	var split: Variant = (out.get("minion_deaths_by_type", {}) as Dictionary).get("fighter")
	seen = "ship_deaths %s, admiral_deaths %s, deaths_by %s, minion fighter %s" % [str(out.get("ship_deaths")), str(out.get("admiral_deaths")), str(out.get("deaths_by")), str(split)]
	_expect("A2", out.get("ship_deaths") == 1 and out.get("admiral_deaths") == 2 and out.get("deaths_by") == {"minion": 1} and split == 1, seen)

	var probe := _tool(FUN)
	add_child(probe as Node)
	probe.call("setup", world)
	(probe.get("kills") as Object).set("ship_deaths", 3)
	(probe.get("kills") as Object).set("admiral_deaths", 1)
	var line: Dictionary = probe.call("_results", probe.get("ms"), 100.0)
	var per := snappedf(3.0 / maxf(1.0, float(line["pilots"])) / 0.01 * 10.0, 0.01)
	seen = "admiral_deaths %s, kills_per_min %s (want 400), deaths_per_pilot_per_10min %s (want %s)" % [str(line.get("admiral_deaths")),
			str(line["kills_per_min"]), str(line["deaths_per_pilot_per_10min"]), str(per)]
	_expect("A3", line.get("admiral_deaths") == 1 and is_equal_approx(line["kills_per_min"], 400.0) and is_equal_approx(line["deaths_per_pilot_per_10min"], per), seen)
	probe.free()
	for s: Ship in [hunter, admiral, pilot]:
		s.alive = false


## B1, B2: who the kill book names as the killer.
func _cause_cases() -> void:
	var at := Vector2(MapLayout.CX, MapLayout.CY)
	var book: Object = (load(KILLS) as GDScript).new((load(TIME) as GDScript).new())
	var hunter := _ship(0, "fighter", false, 3, at)
	var gone := DamageInfo.from_unit(null, 10.0, Rules.W_BOLT, at)
	gone.source_is_minion = true
	var crash := DamageInfo.from_unit(null, 10.0, Rules.W_COLLISION, at)
	crash.source_is_minion = true
	var got: Array = [book.call("_cause", gone), book.call("_cause", crash), book.call("_cause", DamageInfo.from_unit(hunter, 10.0, Rules.W_BOLT, at))]
	_expect("B1", got == ["minion", "rock", "pilot"], "shooter gone, crash, pilot: %s" % str(got))

	var crew := _ship(0, "fighter", true, 100, at)
	var lost := DamageInfo.from_unit(crew, 10.0, Rules.W_BOLT, at)
	lost.source = null
	var wing := _ship(0, "fighter", true, Crew.WING_SLOT_FIRST, at)
	got = [book.call("_cause", DamageInfo.from_unit(crew, 10.0, Rules.W_BOLT, at)), book.call("_cause", lost),
			book.call("_cause", DamageInfo.from_unit(wing, 10.0, Rules.W_BOLT, at)), book.call("_cause", DamageInfo.from_unit(null, 10.0, Rules.W_BOLT, at))]
	_expect("B2", got == ["crew", "crew", "other", "other"], "bought ship, bought ship gone, wingman, nobody: %s" % str(got))
	hunter.alive = false
	crew.alive = false
	wing.alive = false


## C1, C2: the flight gate's big ships: a pilot's and a bought one, both inside reach of the enemy mothership.
func _flight_cases() -> void:
	var gate := _tool(FLIGHT)
	gate.set("world", world)
	var audit := _tool(AUDIT)
	gate.set("_audit", audit)
	var at := world.mothership(1).global_position
	var pilot := _ship(0, "flak", false, 5, at)
	var crew := _ship(0, "flak", true, 101, at)
	gate.call("_look")
	var reach: Variant = (gate.get("_reach_s") as Array)[0]
	var bought: Variant = gate.get("_crew_reach_s")
	var first: Variant = null if bought == null else (bought as Array)[0]
	_expect("C1", reach == {"flak": 0.5} and first == {"flak": 0.5}, "pilots' seconds %s, bought ships' %s" % [str(reach), str(first)])
	var bigs: int = (gate.get("_bigs") as Dictionary).size()
	var others: Variant = gate.get("_crew_bigs")
	var count: int = -1 if others == null else (others as Dictionary).size()
	_expect("C2", bigs == 1 and count == 1, "pilots' big ships %d, bought %d" % [bigs, count])
	pilot.alive = false
	crew.alive = false
	gate.free()
	audit.free()


## E1: the drift reading's numbers of their own: a hit after the drift, a death inside a window, a window cut at the end.
func _drift_cases() -> void:
	var part := _tool(DRIFT)
	part.set("on", true)
	part.set("world", world)
	# Ship 1 hits during its drift only, ship 2 only in the two seconds after it.
	for uid: int in [1, 2]:
		part.call("note_drift", uid, true, 10.0)
		if uid == 1:
			part.call("note_hit", uid, 10.5)
		part.call("note_drift", uid, false, 11.0)
		if uid == 2:
			part.call("note_hit", uid, 12.0)
	part.call("close_old", 20.0)
	# Ship 3 dies in the seconds after its drift, ship 4 long after them.
	for uid: int in [3, 4]:
		part.call("note_drift", uid, true, 30.0)
		part.call("note_drift", uid, false, 31.0)
		part.call("note_death", uid, false, 32.0 if uid == 3 else 40.0)
	# Ship 5 still drifts when the match ends.
	part.call("note_drift", 5, true, 50.0)
	part.call("finish")
	var out: Dictionary = part.call("results")
	var got: Array = [out.get("followed_by_hit"), out.get("followed_after"), out.get("deaths_in_drift"), out.get("deaths_in_window"),
			out.get("cut"), out.get("cut_by_end")]
	_expect("E1", got == [2, 1, 0, 1, 2, 1], "followed, after the drift, died drifting, died in a window, cut, cut at the end: %s" % str(got))


## D1, D2: the late start of the tool at `path` keeps Cinder's three middle turrets with --symmetric, and takes them without.
func _start_case(label: String, path: String) -> void:
	Game.options["late"] = true
	Game.options["bars"] = true
	Game.options["symmetric"] = true
	var first := _tool(path)
	first.call("setup", world)
	var kept := _cinder_mid()
	Game.options.erase("symmetric")
	var second := _tool(path)
	second.call("setup", world)
	var left := _cinder_mid()
	_expect(label, kept == 3 and left == 0, "Cinder's middle turrets with --symmetric %d, without %d" % [kept, left])
	first.free()
	second.free()


## Count one check; print a FAIL line when it does not hold.
func _expect(label: String, ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL %s: %s" % [label, detail])


## A new tool from the file at `path` (not yet in the tree).
func _tool(path: String) -> Object:
	return (load(path) as GDScript).new()


## Put a ship of `hull` for `team` at `at`, with a record in seat `slot` and a brain: a bought squadron's when `crew`.
func _ship(team: int, hull: String, crew: bool, slot: int, at: Vector2) -> Ship:
	var p := PilotProfile.new("count-%d" % world.profiles.size(), team, slot, false)
	p.hull_id = hull
	p.is_crew = crew
	world.profiles.append(p)
	var s := world.spawner.spawn_pilot_ship(p, at, 0.0)
	if crew:
		s.controller = SquadronBrain.new(world, p)
	else:
		s.controller = PilotAI.new(world, p)
	p.ship = s
	return s


## Let the farming probe look at ship `s` five times while it stands, far from its goal.
func _stand(farm: Object, s: Ship) -> void:
	(s.controller as PilotAI).goal = s.global_position + Vector2(3000.0, 0.0)
	for i in 5:
		farm.call("_positions")


## True when counter `key` of `d` (0 when absent) is `want`.
func _is(d: Dictionary, key: String, want: float) -> bool:
	return is_equal_approx(float(d.get(key, 0.0)), want)


## How many of Cinder's middle lane turrets stand.
func _cinder_mid() -> int:
	var n := 0
	for t: Turret in world.turrets:
		if t.alive and t.team == Rules.CINDER and t.node != null and t.node.lane == "mid" and MapLayout.is_lane_site_kind(t.node.node_kind):
			n += 1
	return n

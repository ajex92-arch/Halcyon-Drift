extends Node
## WHAT THIS IS: the new-map check. It tests the engine side of the second map:
## the plan step that makes camps and entrances (and their straight roads) from a
## plan, the rotated cover ellipses, the plan's size and breakable keys, the site
## slot that stands on its node's centre, the removed drawings, the open grid under
## written rocks, a node's optional "via" key (a bent road, its dots and its links) and
## the map start option.
## It tests all of that on
## the small made-up plan (tests/data/half_turn_plan.json) and checks that the
## standard map is untouched; when the new map is the running map (the default: no --map, or --map=trace) it also tests the real new map in
## the running match, every expectation worked out from the map's own file.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs
## everything at once and quits. Nothing here waits (no await): a plan is made the
## active plan, the map is built from it with MapBuilder, the answers are read, and
## the standard plan is put back, all inside one function call, so no other script
## ever sees the test plan. Every thing the new code adds (the plan step's script,
## the statics TURRET_SCALE, POST_SCALE and ROCKS_BREAKABLE, the option reader of
## world_setup.gd, the six-argument add_ellipse) is reached through a loaded
## script by name, never by a typed call, so a tree without it fails by assertion
## (N00) instead of by a parse error, and a case that needs a missing thing is
## skipped and counted. A case skipped because --map was not given is skipped for
## the option (printed with its reason, never a failure). Every expected number is
## worked out here from the plan file, never read back from the code under test,
## except the standard map's pinned numbers.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --test=new_map_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=trace --test=new_map_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=standard --test=new_map_check
## With no --map the new map is the running map (the default), as with --map=trace; --map=standard runs on the standard map.
## It needs no match time (it ends within seconds).
##
## HOW TO READ THE OUTPUT: one line per case, "PASS <label>" or "FAIL <label>
## <what is wrong>", "SKIP <label> <reason>" for a skipped case, then
## "new_map_check: N checks, M failures" and, when M is 0, "new_map_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=new_map_check (for --test=<name> it
## loads tests/<name>.gd, adds it after the World and calls setup()).

## The made-up half-turn plan.
const PLAN_PATH := "res://tests/data/half_turn_plan.json"
## The new map's file.
const TRACE_PATH := "res://data/maps/trace.json"
## The script of the plan step, reached by name.
const PLAN_STEP_SCRIPT := "res://scripts/world/map_builder_plan.gd"
## The script of the route step, reached by name.
const ROUTE_STEP_SCRIPT := "res://scripts/world/map_builder_route.gd"
## The script of the map facade, reached by name.
const LAYOUT_SCRIPT := "res://scripts/data/map_layout.gd"
## The script of the plan loader, reached by name.
const PLAN_SCRIPT := "res://scripts/data/map_plan.gd"
## The script that makes a match (it holds the option reader).
const SETUP_SCRIPT := "res://scripts/world/world_setup.gd"
## The script of the cover part of vision.
const COVER_SCRIPT := "res://scripts/world/vision_cover.gd"
## The statics the plan's size and breakable keys add to the map facade.
const STATICS := ["TURRET_SCALE", "POST_SCALE", "ROCKS_BREAKABLE"]
## How many cases there are (N00 to N20), for the skipped count when nothing can run.
const CASE_COUNT := 21

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have printed a line.
var _checks := 0
## How many of them failed.
var _fails := 0
## How many cases (or parts of one) were skipped because a thing they need is missing.
var _skipped_missing := 0
## How many cases (or parts of one) were skipped because --map was not given, or
## because the new map's file is not in the tree yet.
var _skipped_option := 0
## The script of MapLayout, reached by name.
var _ml: Script
## The script of MapPlan, reached by name.
var _mp: Script
## The test plan as read from its file (every number a float).
var _d: Dictionary = {}
## The map option given at launch (null when none).
var _opt: Variant = null
## True when --map=trace is in play (the real map).
var _real := false
## The new map's file as read (empty when --map is not trace or the file is not there).
var _td: Dictionary = {}
## The plan that was in play when the check started (put back by _restore()).
var _start_plan: Variant = null
## The width of the plan that was in play when the check started.
var _start_w := 0.0
## The symmetry that was in play when the check started.
var _start_sym := ""
## The test plan as a MapPlan (made once; null when it was refused).
var _test_plan: Variant = null
## Is the plan step's script there?
var _have_step := false
## Are the three statics there?
var _have_statics := false
## Is the option reader there?
var _have_reader := false
## True while the case being run was skipped as a whole (it prints no PASS).
var _case_skipped := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run every check, print the
## result and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Run every case, print the verdict.
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_ml = load(LAYOUT_SCRIPT)
	_mp = load(PLAN_SCRIPT)
	_opt = Game.opt("map")
	_real = _opt != null and str(_opt) == "trace"
	_start_plan = _ml.get("_plan")
	_start_w = float(_ml.get("W"))
	_start_sym = str(_ml.get("SYMMETRY"))
	_d = JSON.parse_string(FileAccess.get_file_as_string(PLAN_PATH))
	if _real and FileAccess.file_exists(TRACE_PATH):
		_td = JSON.parse_string(FileAccess.get_file_as_string(TRACE_PATH))
	_have_step = ResourceLoader.exists(PLAN_STEP_SCRIPT)
	_have_statics = true
	var missing: Array = []
	if not _have_step:
		missing.append("MapBuilderPlan")
	for s: String in STATICS:
		if _ml.get(s) == null:
			_have_statics = false
			missing.append(s)
	_have_reader = _setup_has("read_map_option")
	if not _have_reader:
		missing.append("read_map_option")
	_check("N00 new code exists", missing.is_empty(), "missing: " + str(missing))
	_run_cases()
	if missing.is_empty():
		_check("no case is skipped", _skipped_missing == 0, "%d cases skipped for a missing thing" % _skipped_missing)
	print("new_map_check: %d cases skipped for a missing thing" % _skipped_missing)
	print("new_map_check: %d cases skipped for an option or a file that is not there" % _skipped_option)
	print("new_map_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("new_map_check: 0 failures")
	print("RESULT new_map_check %d failures, %d ms" % [_fails, Time.get_ticks_msec() - t0])


## Run the cases. The cases that build a map from the test plan sit between
## use_plan() and use_standard() with nothing that waits.
func _run_cases() -> void:
	_case("N01 option: when the standard map is asked for (no option, or --map=standard) the standard map is in play", _n01())
	_case("N02 option: --map=trace puts the new map in play", _n02())
	_case("N03 option: a bad id is refused with a reason and the standard map is used", _n03())
	var loaded: Dictionary = _mp.call("load_file", PLAN_PATH)
	var bad6: Array = []
	var n06_skipped := false
	if bool(loaded["ok"]):
		_test_plan = loaded["plan"]
		# From here to _restore() nothing may wait: no other script sees the swap.
		_ml.call("use_plan", _test_plan)
		var builder := MapBuilder.new()
		var info := builder._run()
		_case("N04 plan step: camps and entrances are built from the plan with their partners when generate.jungle is false, and an entrance flagged partner_closed has no partner", _n04(info))
		_case("N05 plan step: the keep-outs of camps are listed and the winding paths are not made", _n05(builder, info))
		bad6 = _n06(info)
		n06_skipped = _case_skipped
		_case_skipped = false
		_case("N10 open grid: a cell under a rock is not open lane on a map with written rocks, and the standard map's grid is unchanged", _n10(info))
		_case("N14 site slot: on a plan's lane sites (the test plan and, with --map=trace, the real map) each node's one slot stands exactly on its node centre, and on the standard map each lane site's slot is NODE_RADIUS + 140 from its node centre", _n14(info))
		_case("N15 via reader: a node's optional via list is kept as points in the order given, and a via on a node with no gate, an empty list, more than three points, a point that is not two numbers, a point outside the map and a via that is not a list are each refused, naming the node", _n15())
		_case("N16 via road: with two via points on its node the plan step makes the node's road from its gate's inside point through them in order to its centre and the partner road through the partner points, leaves the camp roads straight and keeps the route graph joined", _n16())
		_case("N17 bent road dots: on the test plan with two via points on its node every point of the node's road and the middle dot of each of its legs is a dot of the route graph, on the road and on its partner, and the camp's straight road keeps its dots at every fifth of its length", _n17())
		_case("N18 bent road links: on the test plan with a rock on the second leg of a bent road the link the rock is in the way of is left out and every other link of the road is there, a straight road keeps every link with a rock on it, and the route step's ROAD_PAD is the largest corvette's radius", _n18())
		_restore()
	else:
		_check("N04 to N14 need the test plan", false, "the test plan was refused: " + str(loaded["why"]))
	bad6.append_array(_n06_real())
	_case_skipped = n06_skipped
	_case("N06 links: each plan node with a gate has a road from its gate's inside point to its centre (straight, or through the node's via points on the real map), and each camp a straight one from the nearest inside point of its quad, in jungle_paths with their partners, the route graph reaches each from its entrance dot, and on the real map no level-1 route link has a rock in the way of the largest corvette", bad6)
	_case("N07 cover: a rotated ellipse marks the cells whose centres lie inside the turned ellipse, and rot_deg 0 gives exactly the cells of the old axis-aligned test", _n07())
	_case("N08 sizes: the turret and post radii are the base number times the plan's scale, and exactly the base number on the standard plan", _n08())
	_case("N09 rocks: with rocks_breakable false damage() changes nothing and with true it still destroys a rock", _n09())
	_case("N11 removals: the faint holder fill of every site, the lane and node names and the dashed lane line are no longer drawn", _n11())
	_case("N11b state rings: the world view draws the state ring of a building, contested or locked site, and no ring is drawn for any other state", _n11b())
	_case("N12 the new map's numbers", _n12())
	_case("N19 map pick: the start screen's MAP row sets exactly the launch option --map, New map gives the new map and Standard the standard map", _n19())
	_case("N20 default map: a launch that names no map plays the new map, Standard stays a pick, and no MAP tooltip says the standard map is the default", _n20())
	_case("N13 restore: the plan that was in play at the start is in play again after the check", _n13())


## Print one line for a case: PASS when `bad` is empty, else FAIL with what is wrong.
## A case that was skipped as a whole (its SKIP line is printed) prints no PASS.
func _case(label: String, bad: Array) -> void:
	if _case_skipped:
		_case_skipped = false
		if bad.is_empty():
			return
	_check(label, bad.is_empty(), "; ".join(PackedStringArray(bad)))


## Print one PASS or FAIL line and count it.
func _check(label: String, ok: bool, detail: String) -> void:
	_checks += 1
	if ok:
		print("PASS %s" % label)
	else:
		_fails += 1
		print("FAIL %s %s" % [label, detail])


## Print a skip line for a whole case that needs a thing the tree does not have yet.
func _skip_missing(label: String, what: String) -> Array:
	_skipped_missing += 1
	_case_skipped = true
	print("SKIP %s needs %s, which is missing" % [label, what])
	return []


## Print a skip line for a part of a case that needs a thing the tree does not have
## yet (the rest of the case ran and prints its own PASS or FAIL).
func _skip_part_missing(label: String, what: String) -> Array:
	_skipped_missing += 1
	print("SKIP %s needs %s, which is missing" % [label, what])
	return []


## Print a skip line for a whole case that needs an option or a file that is not there.
func _skip_option(label: String, why: String) -> Array:
	_skipped_option += 1
	_case_skipped = true
	print("SKIP %s %s" % [label, why])
	return []


## Print a skip line for a part of a case that needs a file that is not there yet.
func _skip_part_option(label: String, why: String) -> Array:
	_skipped_option += 1
	print("SKIP %s %s" % [label, why])
	return []


## Is there a function `fname` in the script of world_setup.gd?
func _setup_has(fname: String) -> bool:
	if not ResourceLoader.exists(SETUP_SCRIPT):
		return false
	var s: Script = load(SETUP_SCRIPT)
	for m: Dictionary in s.get_script_method_list():
		if str(m["name"]) == fname:
			return true
	return false


## The plan's [x, y] list `a` as a Vector2.
func _pt(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


## The half-turn partner of `p` on the test plan (12000 square), worked out here.
func _partner(p: Vector2) -> Vector2:
	var s: Array = _d["size"]
	return Vector2(float(s[0]) - p.x, float(s[1]) - p.y)


## Are `a` and `b` the same point (within a hundredth of a world unit)?
func _near(a: Vector2, b: Vector2) -> bool:
	return a.distance_to(b) < 0.01


## The entry of the built map's list `list` whose "id" is `id`, or an empty dictionary.
func _by_id(list: Array, id: String) -> Dictionary:
	for e: Dictionary in list:
		if str(e.get("id", "")) == id:
			return e
	return {}


## The test plan's text parsed again (a copy that a case may change), so a case can
## add a key and read it back through MapPlan.from_dict.
func _plan_copy() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(PLAN_PATH))


## N01: when the standard map is asked for (no option, or --map=standard) the standard map is in play.
func _n01() -> Array:
	if _opt != null and str(_opt) != "standard":
		return _skip_option("N01", "(the new map is in play, by default or by --map=trace: the standard form is run by --map=standard)")
	var bad: Array = []
	if float(_ml.get("W")) != 40000.0:
		bad.append("W is %s, want 40000" % _ml.get("W"))
	if str(_ml.get("SYMMETRY")) != "mirror":
		bad.append("SYMMETRY is %s, want mirror" % _ml.get("SYMMETRY"))
	return bad


## N02: --map=trace puts the new map in play (44,600 square, half-turn).
func _n02() -> Array:
	if not _real:
		return _skip_option("N02", "(--map=trace was not given)")
	var bad: Array = []
	if float(_ml.get("W")) != 44600.0:
		bad.append("W is %s, want 44600" % _ml.get("W"))
	if str(_ml.get("SYMMETRY")) != "half_turn":
		bad.append("SYMMETRY is %s, want half_turn" % _ml.get("SYMMETRY"))
	return bad


## N03: the option reader answers null and an empty reason for an absent value, ""
## and "standard"; the plan for an accepted id; null and a reason for a refused one.
func _n03() -> Array:
	if not _have_reader:
		return _skip_missing("N03", "read_map_option")
	var ws: Script = load(SETUP_SCRIPT)
	var bad: Array = []
	for v: Variant in [null, "", "standard"]:
		var r: Dictionary = ws.call("read_map_option", v)
		if r.get("plan") != null or str(r.get("why", "x")) != "":
			bad.append("%s did not give no plan and no reason: %s" % [str(v), str(r)])
	for v: String in ["Bad Id", "no_such_map"]:
		var r: Dictionary = ws.call("read_map_option", v)
		if r.get("plan") != null or str(r.get("why", "")) == "":
			bad.append("%s was not refused with a reason: %s" % [v, str(r)])
	if FileAccess.file_exists(TRACE_PATH):
		var r: Dictionary = ws.call("read_map_option", "trace")
		if r.get("plan") == null or str(r.get("why", "x")) != "":
			bad.append("trace was not accepted: %s" % str(r.get("why", "")))
	else:
		_skip_part_option("N03 (the trace file part)", "(data/maps/trace.json is not in the tree yet)")
	return bad


## N04: camps and entrances from the plan, each with its partner; an entrance that
## carries partner_closed has no partner.
func _n04(info: MapInfo) -> Array:
	if not _have_step:
		return _skip_missing("N04", "MapBuilderPlan")
	var bad: Array = []
	var camp: Dictionary = _d["camps"][0]
	var a := _by_id(info.camps, "tl_a")
	var b := _by_id(info.camps, "br_a")
	if a.is_empty() or not _near(a["pos"], _pt(camp["pos"])):
		bad.append("tl_a is missing or not at the plan's place")
	if b.is_empty() or not _near(b["pos"], _partner(_pt(camp["pos"]))) or str(b["quad"]) != "br":
		bad.append("br_a is missing, misplaced or not in quad br")
	if info.camps.size() != 2:
		bad.append("%d camps, want 2" % info.camps.size())
	var pe: Dictionary = _d["entrances"][0]
	var tl: Dictionary = {}
	var br: Dictionary = {}
	for e: Dictionary in info.entrances:
		if str(e["quad"]) == "tl":
			tl = e
		elif str(e["quad"]) == "br":
			br = e
	if info.entrances.size() != 2 or tl.is_empty() or br.is_empty():
		bad.append("%d entrances, want 2 (tl and br)" % info.entrances.size())
	else:
		if not _near(tl["lane"], _pt(pe["lane_pt"])) or not _near(tl["inside"], _pt(pe["inside"])):
			bad.append("the tl entrance is not the plan's")
		for k: String in ["lane", "inside", "edge"]:
			if not _near(br[k], _partner(tl[k])):
				bad.append("br %s is %s, want %s" % [k, br[k], _partner(tl[k])])
		if tl.has("partner_closed") or br.has("partner_closed"):
			bad.append("an unflagged entrance carries partner_closed")
	# The same plan with e_1 flagged: one entrance, no partner, and the record says so.
	var d := _plan_copy()
	d["entrances"][0]["partner_closed"] = true
	var r: Dictionary = _mp.call("from_dict", d)
	if not bool(r["ok"]):
		bad.append("the flagged plan was refused: " + str(r["why"]))
	else:
		_ml.call("use_plan", r["plan"])
		var info2 := MapBuilder.build()
		_ml.call("use_plan", _test_plan)
		if info2.entrances.size() != 1:
			bad.append("the flagged plan built %d entrances, want 1" % info2.entrances.size())
		elif str(info2.entrances[0]["quad"]) != "tl" or info2.entrances[0].get("partner_closed", false) != true:
			bad.append("the flagged entrance is not the authored tl one carrying partner_closed true")
	return bad


## N05: the camps' keep-out circles are listed (and the plan's keep_clear circles), no
## gate is made, and every jungle path there is is a straight three-point road.
func _n05(builder: MapBuilder, info: MapInfo) -> Array:
	if not _have_step:
		return _skip_missing("N05", "MapBuilderPlan")
	var bad: Array = []
	var camp_p := _pt(_d["camps"][0]["pos"])
	var want := [camp_p, _partner(camp_p)]
	var found := 0
	var camp_circles := 0
	for k: Dictionary in builder.keep_out:
		if absf(float(k["r"]) - MapLayout.CAMP_CLEAR_RADIUS) < 0.001:
			camp_circles += 1
			for w: Vector2 in want:
				if _near(k["c"], w):
					found += 1
	if camp_circles != 2 or found != 2:
		bad.append("%d camp keep-outs (%d at the camps), want 2 and 2" % [camp_circles, found])
	if not builder.gates.is_empty():
		bad.append("%d gates were made, want none" % builder.gates.size())
	for pl: PackedVector2Array in info.jungle_paths:
		if pl.size() != 3:
			bad.append("a jungle path has %d points, want 3 (a straight road)" % pl.size())
			break
		if not _near((pl[0] + pl[2]) * 0.5, pl[1]):
			bad.append("a jungle path bends: its middle point is not the middle of its ends")
			break
	return bad


## The route graph's dots reachable from dot `start`, through every link.
func _reach(info: MapInfo, start: int) -> Dictionary:
	var seen := {start: true}
	var todo: Array = [start]
	while not todo.is_empty():
		var i: int = todo.pop_back()
		for l: Array in info.route.adj[i]:
			var j := int(l[0])
			if not seen.has(j):
				seen[j] = true
				todo.append(j)
	return seen


## N06: the straight roads: node roads first, then camp roads, each followed by its
## partner, and the route graph links each road to its entrance's dot.
func _n06(info: MapInfo) -> Array:
	if not _have_step:
		return _skip_missing("N06", "MapBuilderPlan")
	var bad: Array = []
	var inside := _pt(_d["entrances"][0]["inside"])
	var node := _pt(_d["nodes"][0]["pos"])
	var camp := _pt(_d["camps"][0]["pos"])
	var want: Array = []
	for to: Vector2 in [node, camp]:
		want.append(PackedVector2Array([inside, (inside + to) * 0.5, to]))
		want.append(PackedVector2Array([_partner(inside), (_partner(inside) + _partner(to)) * 0.5, _partner(to)]))
	if info.jungle_paths.size() != want.size():
		return ["%d jungle paths, want %d" % [info.jungle_paths.size(), want.size()]]
	for i in want.size():
		var got: PackedVector2Array = info.jungle_paths[i]
		var w: PackedVector2Array = want[i]
		if got.size() != 3:
			bad.append("path %d has %d points" % [i, got.size()])
			continue
		for j in 3:
			if not _near(got[j], w[j]):
				bad.append("path %d point %d is %s, want %s" % [i, j, got[j], w[j]])
				break
	var g := info.route
	var start := g.dot_at(inside)
	if start < 0:
		bad.append("the route graph has no dot at the entrance's inside point")
	else:
		var seen := _reach(info, start)
		for to: Vector2 in [node, camp]:
			var at := g.dot_at(to)
			if at < 0 or not seen.has(at):
				bad.append("the route graph does not reach %s from the entrance's dot" % to)
	return bad


## N06 on the running new map (only with --map=trace): its roads are the straight
## roads of the file's gated nodes and camps with their partners, the route graph
## reaches each road's far end from its first point, and each road a rock lies on is
## printed as an INFO line (not a failure: the report lists them).
## A node that carries "via" in the file has the road its gate's inside point, its via points
## in order and its centre (and the partner copy turned half a turn); each leg's two ends are
## dots the route graph joins at the road's level and no leg has a rock in the way of the
## largest corvette. On the real map no level-1 route link at all has a rock in the way of it.
func _n06_real() -> Array:
	if not _real or _td.is_empty() or not _have_step:
		return []
	var bad: Array = []
	var m: MapInfo = world.map
	var names: Array = []
	for nd: Dictionary in _td["nodes"]:
		if nd.has("gate"):
			names.append("node " + str(nd["id"]))
	for c: Dictionary in _td["camps"]:
		names.append("camp " + str(c["id"]))
	if m.jungle_paths.size() != 2 * names.size():
		return ["%d jungle paths on the new map, want %d" % [m.jungle_paths.size(), 2 * names.size()]]
	var blocked: Array = []
	var pad: float = _corvette_pad()
	# The roads the file gives to the nodes that carry "via" (a node without it has a straight road).
	var via_of: Dictionary = {}
	for nd: Dictionary in _td["nodes"]:
		if nd.has("gate") and nd.has("via"):
			via_of["node " + str(nd["id"])] = _file_road(nd)
	for i in m.jungle_paths.size():
		var pl: PackedVector2Array = m.jungle_paths[i]
		var label: String = str(names[i >> 1]) + (" (partner)" if i % 2 == 1 else "")
		var filed: PackedVector2Array = via_of.get(str(names[i >> 1]), PackedVector2Array())
		var why: String = _road_why(pl, filed, i % 2 == 1)
		if why != "":
			bad.append("%s: %s" % [label, why])
			continue
		var from := m.route.dot_at(pl[0])
		var to := m.route.dot_at(pl[pl.size() - 1])
		if from < 0 or to < 0 or not _reach(m, from).has(to):
			bad.append("%s: the route graph does not join the road's two ends" % label)
		if _legs_blocked(pl, 0.0):
			blocked.append(label)
		if not filed.is_empty():
			bad.append_array(_legs_joined(m, pl, label, int(m.jungle_path_levels[i])))
			if _legs_blocked(pl, pad):
				bad.append("%s: a leg of its road has a rock in the way of a ship of radius %d" % [label, roundi(pad)])
	# No level-1 route link of the whole graph may have a rock in the way of the largest corvette.
	var route: RouteGraph = m.route
	var checked := 0
	var cut: Array = []
	for a in route.adj.size():
		for e: Array in route.adj[a]:
			var b: int = e[0]
			if b < a or int(e[3]) != 1:
				continue
			checked += 1
			if not world.asteroids.segment_hit(route.pos[a], route.pos[b], pad).is_empty():
				cut.append("%s to %s" % [_xy(route.pos[a]), _xy(route.pos[b])])
	if not cut.is_empty():
		bad.append("%d of %d level-1 route links have a rock in the way of a ship of radius %d: %s" % [cut.size(), checked, roundi(pad), ", ".join(PackedStringArray(cut))])
	print("INFO N06 blocked roads on the new map: %d %s" % [blocked.size(), str(blocked)])
	return bad


## N15: the optional node key "via". The plan reader keeps a node's via points as points, in
## the order given, and refuses a via on a node with no gate, an empty list, more than three
## points, a point that is not two numbers, a point outside the map and a via that is not a
## list, each time naming the node.
func _n15() -> Array:
	var bad: Array = []
	var d: Dictionary = _plan_copy()
	d["nodes"][0]["via"] = [[2900, 5900], [3500, 5900]]
	var r: Dictionary = _mp.call("from_dict", d)
	if not bool(r["ok"]):
		return ["a plan with two via points was refused: " + str(r["why"])]
	var plan: Object = r["plan"]
	var nodes: Array = plan.get("nodes")
	var n0: Dictionary = nodes[0]
	var got: Array = n0.get("via", [])
	if got.size() != 2:
		bad.append("the plan kept %d via points, want 2" % got.size())
	elif not _near(got[0], Vector2(2900.0, 5900.0)) or not _near(got[1], Vector2(3500.0, 5900.0)):
		bad.append("the via points are %s, want (2900, 5900) and (3500, 5900) in that order" % str(got))
	var refused: Array = [
		["a via on a node with no gate", [[2900, 5900]], true],
		["an empty via list", [], false],
		["four via points", [[2900, 5900], [3000, 5900], [3100, 5900], [3200, 5900]], false],
		["a via point with one number", [[2900]], false],
		["a via point outside the map", [[99999, 5]], false],
		["a via that is not a list", 5, false],
	]
	for e: Array in refused:
		var why: String = _via_why(e[1], bool(e[2]))
		if why == "":
			bad.append("%s was not refused" % str(e[0]))
		elif not (why.contains("h_j1") or why.contains("nodes[0]")):
			bad.append("%s was refused without naming the node or its index: %s" % [str(e[0]), why])
	var kept_one: String = _via_why([[2900, 5900]], false)
	if kept_one != "":
		bad.append("one via point (the smallest valid count) was refused: " + kept_one)
	var kept_max: String = _via_why([[2900, 5900], [3000, 5900], [3100, 5900]], false)
	if kept_max != "":
		bad.append("three via points (VIA_MAX) were refused: " + kept_max)
	return bad


## The reason the test plan is refused when its node's via is `via` (an empty text when it
## is accepted); `drop_gate` first takes the gate off the node.
func _via_why(via: Variant, drop_gate: bool) -> String:
	var d: Dictionary = _plan_copy()
	d["nodes"][0]["via"] = via
	if drop_gate:
		(d["nodes"][0] as Dictionary).erase("gate")
	var r: Dictionary = _mp.call("from_dict", d)
	if bool(r["ok"]):
		return ""
	return str(r["why"])


## N16: the plan step makes a node's road through its via points. On the test plan with two
## via points on its node, the node's road runs from its gate's inside point through them in
## order to the node's centre, its partner copy runs through the partner points, the two
## roads keep the node's level, the camp roads are still straight three-point roads, and the
## route graph reaches the node's centre from the gate's inside point.
func _n16() -> Array:
	var bad: Array = []
	var inside: Vector2 = _pt(_d["entrances"][0]["inside"])
	var node: Vector2 = _pt(_d["nodes"][0]["pos"])
	var want: PackedVector2Array = PackedVector2Array([inside, Vector2(2900.0, 5900.0), Vector2(3500.0, 5900.0), node])
	var d: Dictionary = _plan_copy()
	d["nodes"][0]["via"] = [[2900, 5900], [3500, 5900]]
	# No ore rocks on this node, so no seeded rock can stand on the bent road (MapLayout.ore_rocks_of reads "ore").
	d["nodes"][0]["ore"] = 0
	var r: Dictionary = _mp.call("from_dict", d)
	if not bool(r["ok"]):
		return ["a plan with two via points was refused: " + str(r["why"])]
	_ml.call("use_plan", r["plan"])
	var info: MapInfo = MapBuilder.build()
	_ml.call("use_plan", _test_plan)
	if info.jungle_paths.size() != 4:
		return ["%d jungle paths, want 4 (the node's road and the camp's, each with its partner)" % info.jungle_paths.size()]
	for i in 2:
		var got: PackedVector2Array = info.jungle_paths[i]
		if got.size() != 4:
			bad.append("road %d has %d points, want 4" % [i, got.size()])
			continue
		for j in 4:
			var w: Vector2 = want[j] if i == 0 else _partner(want[j])
			if not _near(got[j], w):
				bad.append("road %d point %d is %s, want %s" % [i, j, got[j], w])
				break
	for i in range(2, 4):
		var camp_road: PackedVector2Array = info.jungle_paths[i]
		if camp_road.size() != 3:
			bad.append("camp road %d has %d points, want 3" % [i, camp_road.size()])
		elif not _near(camp_road[1], (camp_road[0] + camp_road[2]) * 0.5):
			bad.append("camp road %d is not straight: its middle point is %s, want the midpoint of its ends" % [i, camp_road[1]])
	if info.jungle_path_levels.size() != 4 or info.jungle_path_levels[0] != 1 or info.jungle_path_levels[1] != 1:
		bad.append("the road levels are %s, want 1 for the node's road and its partner" % str(info.jungle_path_levels))
	var start: int = info.route.dot_at(inside)
	var far: int = info.route.dot_at(node)
	if start < 0 or far < 0 or not _reach(info, start).has(far):
		bad.append("the route graph does not reach the node's centre from the gate's inside point")
	return bad


## N17: the dots of a bent road. On the test plan with two via points on its node, every
## point of the node's road and the middle dot of each of its legs is a dot of the route
## graph, on the road and on its partner (the legs are 671, 600 and 600 units long, so each
## is cut into two pieces), and the camp's straight road keeps its dots: one at every fifth
## of its length, on the road and on its partner.
func _n17() -> Array:
	var bad: Array = []
	var d: Dictionary = _plan_copy()
	d["nodes"][0]["via"] = [[2900, 5900], [3500, 5900]]
	var r: Dictionary = _mp.call("from_dict", d)
	if not bool(r["ok"]):
		return ["a plan with two via points was refused: " + str(r["why"])]
	_ml.call("use_plan", r["plan"])
	var info: MapInfo = MapBuilder.build()
	_ml.call("use_plan", _test_plan)
	var chain: PackedVector2Array = _bent_chain()
	for i in 2:
		for k in chain.size():
			var q: Vector2 = chain[k] if i == 0 else _partner(chain[k])
			if info.route.dot_at(q) < 0:
				bad.append("road %d has no dot at %s" % [i, _xy(q)])
	var inside: Vector2 = _pt(_d["entrances"][0]["inside"])
	var camp: Vector2 = _pt(_d["camps"][0]["pos"])
	for k in 6:
		var s: Vector2 = inside.lerp(camp, float(k) / 5.0)
		for i in 2:
			var q: Vector2 = s if i == 0 else _partner(s)
			if info.route.dot_at(q) < 0:
				bad.append("the camp's straight road %d has no dot at %s" % [i, _xy(q)])
	return bad


## The points the node's road of the test plan with via points (2900, 5900) and (3500,
## 5900) has dots at: the gate's inside point, the node's centre, the two via points and
## the middle of each leg (worked out by hand: the legs are 671, 600 and 600 units long, and
## a leg of 450 or less is one piece, a longer one is cut into equal pieces of at most 450).
func _bent_chain() -> PackedVector2Array:
	var inside: Vector2 = _pt(_d["entrances"][0]["inside"])
	var node: Vector2 = _pt(_d["nodes"][0]["pos"])
	return PackedVector2Array([inside, Vector2(2750.0, 6200.0), Vector2(2900.0, 5900.0), Vector2(3200.0, 5900.0), Vector2(3500.0, 5900.0), Vector2(3500.0, 6200.0), node])


## A point as text with whole numbers, for the messages of the cases above and below.
func _xy(p: Vector2) -> String:
	return "(%d, %d)" % [roundi(p.x), roundi(p.y)]


## The radius of the largest corvette, read from the hull data the way the map check reads it.
func _corvette_pad() -> float:
	var radii: Dictionary = preload("res://tests/lib/map_check_choke.gd").ship_radii()
	return float(radii["corvette_max"])


## Is a rock of the built map in the way of a ship of radius `pad` flying the link from `a` to
## `b`? Worked out here from the map's rocks (each counts at 0.95 of its radius, as the
## asteroid field counts it), by the rock's centre against the closest point of the link, not
## by the route step's own function.
func _rock_blocks(info: MapInfo, a: Vector2, b: Vector2, pad: float) -> bool:
	for i in info.rock_pos.size():
		var c: Vector2 = info.rock_pos[i]
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(c, a, b)
		if q.distance_to(c) <= float(info.rock_r[i]) * 0.95 + pad:
			return true
	return false


## Is there a link between the route graph's dots `a` and `b`?
func _linked(info: MapInfo, a: int, b: int) -> bool:
	for l: Array in info.route.adj[a]:
		if int(l[0]) == b:
			return true
	return false


## N18: the route step's build-time skip guard. (1) On the test plan with two via points on
## its node and one extra rock on the road's second leg, the one link the rock is in the way
## of is left out and every other link of the road is there, on the road and on its
## partner (the rocks are read from the built map). (2) A straight road keeps every link
## even with a rock on it: the guard is only for a road that carries a via. (3) The route
## step's ROAD_PAD is the largest corvette's radius.
func _n18() -> Array:
	var bad: Array = []
	var pad: float = _corvette_pad()
	var d: Dictionary = _plan_copy()
	d["nodes"][0]["via"] = [[2900, 5900], [3500, 5900]]
	d["nodes"][0]["ore"] = 0
	(d["rocks"] as Array).append([3050, 5900, 60, 1])
	var r: Dictionary = _mp.call("from_dict", d)
	if not bool(r["ok"]):
		return ["a plan with two via points and a rock was refused: " + str(r["why"])]
	_ml.call("use_plan", r["plan"])
	var info: MapInfo = MapBuilder.build()
	_ml.call("use_plan", _test_plan)
	var chain: PackedVector2Array = _bent_chain()
	var read := 0
	var cut := 0
	for i in 2:
		var ids := PackedInt32Array()
		for k in chain.size():
			var q: Vector2 = chain[k] if i == 0 else _partner(chain[k])
			var id: int = info.route.dot_at(q)
			if id < 0:
				bad.append("road %d has no dot at %s, so its links cannot be read" % [i, _xy(q)])
				break
			ids.append(id)
		if ids.size() != chain.size():
			continue
		read += 1
		for k in range(1, ids.size()):
			var a: Vector2 = info.route.pos[ids[k - 1]]
			var b: Vector2 = info.route.pos[ids[k]]
			var blocked: bool = _rock_blocks(info, a, b, pad)
			var linked: bool = _linked(info, ids[k - 1], ids[k])
			if blocked:
				cut += 1
			if linked == blocked:
				bad.append("road %d: the link %s to %s is %s" % [i, _xy(a), _xy(b), "there although a rock is in its way" if linked else "missing although no rock is in its way"])
	if read == 2 and cut == 0:
		bad.append("the added rock is in the way of no link of the bent road")
	var d2: Dictionary = _plan_copy()
	(d2["rocks"] as Array).append([3050, 6500, 60, 1])
	var r2: Dictionary = _mp.call("from_dict", d2)
	if not bool(r2["ok"]):
		bad.append("a plan with a rock on the straight road was refused: " + str(r2["why"]))
	else:
		_ml.call("use_plan", r2["plan"])
		var info2: MapInfo = MapBuilder.build()
		_ml.call("use_plan", _test_plan)
		var inside: Vector2 = _pt(_d["entrances"][0]["inside"])
		var node: Vector2 = _pt(_d["nodes"][0]["pos"])
		var pts := PackedVector2Array([inside, (inside + node) * 0.5, node])
		for i in 2:
			var prev := -1
			for k in 3:
				var q: Vector2 = pts[k] if i == 0 else _partner(pts[k])
				var id: int = info2.route.dot_at(q)
				if id < 0:
					bad.append("the straight road %d has no dot at %s" % [i, _xy(q)])
				elif prev >= 0 and not _linked(info2, prev, id):
					bad.append("the straight road %d lost its link to %s although it carries no via" % [i, _xy(q)])
				prev = id
	var consts: Dictionary = (load(ROUTE_STEP_SCRIPT) as Script).get_script_constant_map()
	if not consts.has("ROAD_PAD"):
		bad.append("MapBuilderRoute has no constant ROAD_PAD")
	elif absf(float(consts["ROAD_PAD"]) - pad) > 0.001:
		bad.append("ROAD_PAD is %d but the largest corvette's radius is %d" % [roundi(float(consts["ROAD_PAD"])), roundi(pad)])
	return bad


## The road the file gives the node `nd` (a node record of the real map's file that carries
## "via"): the gate's inside point, the via points in order and the node's centre.
func _file_road(nd: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for en: Dictionary in _td["entrances"]:
		if str(en["id"]) == str(nd["gate"]):
			out.append(_pt(en["inside"]))
	var via: Array = nd.get("via", [])
	for v in via:
		out.append(_pt(v))
	out.append(_pt(nd["pos"]))
	return out


## Why the built road `pl` is not what the file says (an empty text when it is). A node that
## carries "via" in the file has the road `filed` (and, when `partner`, that road turned half a
## turn); every other road is a straight three-point road.
func _road_why(pl: PackedVector2Array, filed: PackedVector2Array, partner: bool) -> String:
	if filed.is_empty():
		if pl.size() != 3 or not _near((pl[0] + pl[2]) * 0.5, pl[1]):
			return "its road is not a straight three-point road"
		return ""
	if pl.size() != filed.size():
		return "its road has %d points, the file's via list makes %d" % [pl.size(), filed.size()]
	for k in filed.size():
		var w: Vector2 = MapLayout.partner(filed[k]) if partner else filed[k]
		if not _near(pl[k], w):
			return "its road point %d is %s, the file says %s" % [k, _xy(pl[k]), _xy(w)]
	return ""


## Does any leg of the road `pl` have a rock in the way of a ship of radius `pad`?
func _legs_blocked(pl: PackedVector2Array, pad: float) -> bool:
	for k in range(pl.size() - 1):
		if not world.asteroids.segment_hit(pl[k], pl[k + 1], pad).is_empty():
			return true
	return false


## Leg by leg: are the two ends of each leg of the road `pl` (size level `lv`) dots of the
## route graph, and does the graph join them at that level? (The road is a chain and its node
## has no other link, so a link left out of the graph shows as a leg that is not joined.)
func _legs_joined(m: MapInfo, pl: PackedVector2Array, label: String, lv: int) -> Array:
	var bad: Array = []
	for k in range(pl.size() - 1):
		var from: int = m.route.dot_at(pl[k])
		var to: int = m.route.dot_at(pl[k + 1])
		if from < 0 or to < 0:
			bad.append("%s: leg %d has no dot at %s" % [label, k + 1, _xy(pl[k] if from < 0 else pl[k + 1])])
		elif m.route.node_path_level(from, to, lv).is_empty():
			bad.append("%s: leg %d from %s to %s is not joined at level %d" % [label, k + 1, _xy(pl[k]), _xy(pl[k + 1]), lv])
	return bad


## Put back the plan that was in play when the check started.
func _restore() -> void:
	_ml.call("use_plan", _start_plan)


## The cells of a patch on `cover` as a dictionary of cell numbers.
func _cell_set(cover: Object, id: int) -> Dictionary:
	var out := {}
	for c: int in cover.cells[id]:
		out[c] = true
	return out


## N07: a rotated ellipse's cells and the old test for rot_deg 0.
func _n07() -> Array:
	var bad: Array = []
	var vs := Vision.new()
	vs.cell = 100.0
	vs.cols = 40
	vs.rows = 40
	var centre := Vector2(2000, 2000)
	var hw := 800.0
	var hh := 300.0
	# The old axis-aligned test, worked here.
	var old := {}
	for cy in vs.rows:
		for cx in vs.cols:
			var dx := ((float(cx) + 0.5) * vs.cell - centre.x) / hw
			var dy := ((float(cy) + 0.5) * vs.cell - centre.y) / hh
			if dx * dx + dy * dy <= 1.0:
				old[cx + cy * vs.cols] = true
	var plain := VisionCover.new(vs)
	var pid := plain.add_ellipse("cloud", centre, hw, hh)
	var got := _cell_set(plain, pid)
	if got.size() != old.size() or got.keys() != old.keys():
		bad.append("the old five-argument call gives %d cells, the old test %d" % [got.size(), old.size()])
	var args := 0
	for m: Dictionary in (load(COVER_SCRIPT) as Script).get_script_method_list():
		if str(m["name"]) == "add_ellipse":
			args = (m["args"] as Array).size()
	if args != 6:
		return bad + _skip_part_missing("N07 (the rotated part)", "the six-argument add_ellipse")
	var zero := VisionCover.new(vs)
	var zid: int = zero.callv("add_ellipse", ["cloud", centre, hw, hh, "", 0])
	var zset := _cell_set(zero, zid)
	if zset.size() != old.size() or zset.keys() != old.keys():
		bad.append("rot_deg 0 gives %d cells, the old test %d" % [zset.size(), old.size()])
	for rot in [30, 90, -45]:
		var c := cos(deg_to_rad(float(rot)))
		var s := sin(deg_to_rad(float(rot)))
		var want := {}
		for cy in vs.rows:
			for cx in vs.cols:
				var ox := (float(cx) + 0.5) * vs.cell - centre.x
				var oy := (float(cy) + 0.5) * vs.cell - centre.y
				var u := ox * c + oy * s
				var v := -ox * s + oy * c
				if (u / hw) * (u / hw) + (v / hh) * (v / hh) <= 1.0:
					want[cx + cy * vs.cols] = true
		var rc := VisionCover.new(vs)
		var rid: int = rc.callv("add_ellipse", ["cloud", centre, hw, hh, "", rot])
		var rset := _cell_set(rc, rid)
		var extra := 0
		var lost := 0
		for k in rset:
			extra += 0 if want.has(k) else 1
		for k in want:
			lost += 0 if rset.has(k) else 1
		if extra != 0 or lost != 0:
			bad.append("rot_deg %d: %d cells too many, %d missing" % [rot, extra, lost])
		if rot == 90 and rset.keys() == old.keys():
			bad.append("rot_deg 90 gave the unturned ellipse")
	return bad


## N08: the radii are the base number times the plan's scale.
func _n08() -> Array:
	if not _have_statics:
		return _skip_missing("N08", "TURRET_SCALE, POST_SCALE or ROCKS_BREAKABLE")
	var bad: Array = []
	var d := _plan_copy()
	d["scales"] = {"turret": 2000, "post": 3000}
	var r: Dictionary = _mp.call("from_dict", d)
	if not bool(r["ok"]):
		bad.append("the plan with scales was refused: " + str(r["why"]))
	else:
		# Nothing waits between use_plan() and _restore().
		_ml.call("use_plan", r["plan"])
		var ts: Variant = _ml.get("TURRET_SCALE")
		var ps: Variant = _ml.get("POST_SCALE")
		_restore()
		if ts != 2.0 or ps != 3.0:
			bad.append("the scales read %s and %s, want 2 and 3" % [ts, ps])
	# What the running match should have: 1 and 1 on the standard map, the file's on the new map.
	var want_t := 1.0
	var want_p := 1.0
	if _real and not _td.is_empty() and _td.has("scales"):
		want_t = float(_td["scales"]["turret"]) / 1000.0
		want_p = float(_td["scales"]["post"]) / 1000.0
	if _ml.get("TURRET_SCALE") != want_t or _ml.get("POST_SCALE") != want_p:
		bad.append("the plan in play has scales %s and %s, want %s and %s" % [_ml.get("TURRET_SCALE"), _ml.get("POST_SCALE"), want_t, want_p])
	var base_post := float(PostData.POST["radius"])
	for t: Turret in world.turrets:
		var want_r := float(TurretData.TURRETS[t.ttype]["radius"]) * want_t
		if t.radius != want_r:
			bad.append("a %s turret has radius %s, want %s" % [t.ttype, t.radius, want_r])
			break
	for p: DefensePost in world.posts:
		if p.radius != base_post * want_p:
			bad.append("a post has radius %s, want %s" % [p.radius, base_post * want_p])
			break
	if world.turrets.is_empty() or world.posts.is_empty():
		bad.append("the running match has %d turrets and %d posts" % [world.turrets.size(), world.posts.size()])
	return bad


## N09: damage() does nothing when the plan's rocks are not breakable, and still
## destroys a rock when they are.
func _n09() -> Array:
	if not _have_statics:
		return _skip_missing("N09", "TURRET_SCALE, POST_SCALE or ROCKS_BREAKABLE")
	var bad: Array = []
	var f: AsteroidField = world.asteroids
	var target := -1
	for i in f.pos.size():
		if f.alive[i] == 1 and f.node_rock[i] == 0:
			target = i
			break
	if target < 0:
		return ["the running match has no ordinary rock to hit"]
	var plans: Array = []
	for breakable in [false, true]:
		var d := _plan_copy()
		d["rocks_breakable"] = breakable
		var r: Dictionary = _mp.call("from_dict", d)
		if not bool(r["ok"]):
			return ["the plan with rocks_breakable %s was refused: %s" % [breakable, str(r["why"])]]
		plans.append(r["plan"])
	# Nothing waits between use_plan() and _restore().
	_ml.call("use_plan", plans[0])
	f.damage(target, 1.0e9)
	var survived := f.alive[target] == 1
	_ml.call("use_plan", plans[1])
	f.damage(target, 1.0e9)
	var destroyed := f.alive[target] == 0
	_restore()
	if not survived:
		bad.append("an unbreakable rock was destroyed")
	if not destroyed:
		bad.append("a breakable rock survived 1e9 damage")
	return bad


## N10: on a map with written rocks a cell under a rock is not open lane; the
## standard map's grid has the cells the old rule gives.
func _n10(info: MapInfo) -> Array:
	var bad: Array = []
	# The test plan: its rock (6000, 6000) lies on the middle of the mid lane.
	if info.in_open_lane(Vector2(6000, 6000)):
		bad.append("the cell under the rock at (6000, 6000) is open lane")
	if not info.in_open_lane(Vector2(4000, 8000)):
		bad.append("an open lane cell with no rock on it at (4000, 8000) is not open lane")
	var sd := MapBuilder.new()
	_ml.call("use_standard")
	var std := sd._run()
	var cols := int(ceil(float(_ml.get("W")) / MapInfo.OPEN_CELL))
	var rows := int(ceil(float(_ml.get("H")) / MapInfo.OPEN_CELL))
	# The cell sets, not their sizes: the first cell that differs is named.
	var open_old := {}
	var open_new := {}
	var first_diff := ""
	for cy in rows:
		for cx in cols:
			var c := Vector2((float(cx) + 0.5) * MapInfo.OPEN_CELL, (float(cy) + 0.5) * MapInfo.OPEN_CELL)
			var open := false
			for id: String in std.lanes:
				if Util.dist_to_polyline(c, std.lanes[id]) < float(std.lane_half[id]):
					open = true
			for mp: Vector2 in std.mothership_pos:
				if c.distance_to(mp) < float(_ml.get("BASE_CLEAR_RADIUS")):
					open = true
			var now := std.in_open_lane(c)
			if open:
				open_old[cx + cy * cols] = true
			if now:
				open_new[cx + cy * cols] = true
			if open != now and first_diff == "":
				first_diff = "cell (%d, %d) is %s, the old rule says %s" % [cx, cy, "open" if now else "closed", "open" if open else "closed"]
	if open_old.keys() != open_new.keys() or first_diff != "":
		bad.append("the standard map's open cells differ from the old rule's (%d against %d): %s" % [open_new.size(), open_old.size(), first_diff])
	_ml.call("use_plan", _test_plan)
	return bad


## N11: the fill, the names and the dashed lane line are no longer drawn (read as
## text; the empty-slot circle is still there; the state ring is checked by N11b).
func _n11() -> Array:
	var bad: Array = []
	var rn := FileAccess.get_file_as_string("res://scripts/entities/resource_node.gd")
	var md := FileAccess.get_file_as_string("res://scripts/world/map_decor.gd")
	if rn.find("draw_circle(Vector2.ZERO, r, Palette.with_alpha(col, 0.04))") >= 0:
		bad.append("resource_node.gd still draws the ring's fill")
	if rn.find("draw_arc(sp, 70.0") < 0:
		bad.append("resource_node.gd lost the empty-slot circle")
	if md.find("_draw_names") >= 0:
		bad.append("map_decor.gd still has _draw_names")
	if md.find("_dashed(") >= 0:
		bad.append("map_decor.gd still has _dashed(")
	return bad


## N11b: the world view draws the state ring of a building, contested or locked site, once, after the state condition and
## inside the state branch only (read as text; the plain site gets no ring).
func _n11b() -> Array:
	var bad: Array = []
	var rn := FileAccess.get_file_as_string("res://scripts/entities/resource_node.gd")
	if rn.is_empty():
		bad.append("could not read resource_node.gd")
		return bad
	var branch := 'if String(v["state"]) != SiteMarks.PLAIN:'
	var ring := 'SiteMarks.draw_ring(self, Vector2.ZERO, r, v, 6.0, _px(), true)'
	var word := '_draw_word(SiteMarks.word_world(v), r)'
	var cond := 'if String(v["state"]) == TurretSite.BUILDING or String(v["state"]) == TurretSite.CONTESTED or String(v["state"]) == TurretSite.LOCKED:'
	var bi := rn.find(branch)
	if bi < 0:
		bad.append("the world view's state branch is missing")
	else:
		var wi := rn.find(word, bi)
		var ri := rn.find(ring, bi)
		if ri < 0 or wi < 0 or ri > wi:
			bad.append("the world view does not draw the state ring of a non-plain site (the ring call is missing or comes after the word)")
	if rn.find('SiteMarks.held_view') >= 0 or rn.find('draw_arc(Vector2.ZERO, r, 0.0, TAU') >= 0:
		bad.append("a plain site gets a ring again")
	if rn.count('SiteMarks.draw_ring(') != 1:
		bad.append("the world view draws a ring outside the state branch (the ring call must occur exactly once)")
	if bi >= 0:
		var wi2 := rn.find(word, bi)
		var ri2 := rn.find(ring, bi)
		var ci := rn.find(cond, bi)
		if ci < 0 or wi2 < 0 or ci > wi2:
			bad.append("the state ring is not limited to the building, contested and locked states")
		elif ri2 >= 0 and ri2 < ci:
			bad.append("the ring call comes before the state condition")
	return bad


## N12: the new map's numbers, each worked from its file (only with --map=trace).
func _n12() -> Array:
	if not _real:
		return _skip_option("N12", "(--map=trace was not given)")
	if _td.is_empty():
		return _skip_option("N12", "(data/maps/trace.json is not in the tree yet)")
	var bad: Array = []
	var m: MapInfo = world.map
	var size: Array = _td["size"]
	var w := float(size[0])
	var h := float(size[1])
	if float(_ml.get("W")) != w or float(_ml.get("H")) != h:
		bad.append("the size is %s x %s, the file says %s x %s" % [_ml.get("W"), _ml.get("H"), w, h])
	var sites := 0
	var jungle := 0
	for nd: Dictionary in m.nodes:
		if str(nd["kind"]) in ["outer", "inner", "inhibitor"]:
			sites += 1
		elif str(nd["kind"]) == "jungle_team":
			jungle += 1
	var want_sites := 2 * (_td["sites"] as Array).size()
	var want_jungle := 2 * (_td["nodes"] as Array).size()
	if sites != want_sites or sites != 18:
		bad.append("%d lane sites, want %d (18)" % [sites, want_sites])
	if jungle != want_jungle or jungle != 8:
		bad.append("%d jungle nodes, want %d (8)" % [jungle, want_jungle])
	if world.posts.size() != 2 * (_td["stations"] as Array).size() or world.posts.size() != 6:
		bad.append("%d posts, want %d (6)" % [world.posts.size(), 2 * (_td["stations"] as Array).size()])
	var want_camps := 2 * (_td["camps"] as Array).size()
	if m.camps.size() != want_camps or want_camps != 4:
		bad.append("%d camps, want %d (4)" % [m.camps.size(), want_camps])
	var flagged := 0
	for e: Dictionary in _td["entrances"]:
		flagged += 1 if bool(e.get("partner_closed", false)) else 0
	var want_ent := 2 * (_td["entrances"] as Array).size() - flagged
	if m.entrances.size() != want_ent:
		bad.append("%d entrances, want %d" % [m.entrances.size(), want_ent])
	# The rocks: first the gate walls' rocks (the plan step lays them before the
	# file's rocks; each rock of a "mirror" wall followed by its partner), then each
	# rock of the file followed by its partner, then the unpaired ones.
	var plain: Array = []
	for i in m.rock_pos.size():
		if m.rock_node[i] == 0:
			plain.append([m.rock_pos[i], float(m.rock_r[i])])
	var want: Array = []
	if MapLayout.SYMMETRY == "half_turn":
		var corridors: Array = []
		for id: String in MapLayout.LANE_ORDER:
			var l: Dictionary = MapLayout.LANES[id]
			corridors.append({"id": id, "pts": PackedVector2Array(l["points"]), "half": float(l["half"])})
		for rec: Dictionary in MapLayout.GATE_WALLS:
			for gr: Dictionary in MapBuilderPlan.lay_wall(rec, corridors):
				var gp: Vector2 = gr["p"]
				want.append([gp, float(gr["r"])])
				if bool(rec["mirror"]) and gp.distance_to(MapLayout.partner(gp)) > 1.0:
					want.append([MapLayout.partner(gp), float(gr["r"])])
	for rk: Array in _td["rocks"]:
		var p := Vector2(float(rk[0]), float(rk[1]))
		want.append([p, float(rk[2])])
		var q := Vector2(w - p.x, h - p.y)
		if p.distance_to(q) > 1.0:
			want.append([q, float(rk[2])])
	for rk: Array in _td["rocks_unpaired"]:
		want.append([Vector2(float(rk[0]), float(rk[1])), float(rk[2])])
	# The pebbles (the optional key) come last, each followed by its partner.
	for pb: Array in _td.get("pebbles", []):
		var pp := Vector2(float(pb[0]), float(pb[1]))
		want.append([pp, float(pb[2])])
		var pq := Vector2(w - pp.x, h - pp.y)
		if pp.distance_to(pq) > 1.0:
			want.append([pq, float(pb[2])])
	if plain.size() != want.size():
		bad.append("%d plain rocks, want %d" % [plain.size(), want.size()])
	else:
		for i in want.size():
			if plain[i][0] != want[i][0] or absf(float(plain[i][1]) - float(want[i][1])) > 0.001:
				bad.append("rock %d is not the file's pair order" % i)
				break
	# Inside the map, and clear of every keep-clear circle (the game's 95 percent hit circle).
	var outside := 0
	var worst := {}
	var least := {"nodes": INF, "camps": INF, "bosses": INF}
	var kinds := {700: "nodes", 650: "camps", 1400: "bosses"}
	var too_close := 0
	for g: Array in plain:
		var p: Vector2 = g[0]
		var r: float = g[1]
		if p.x < 0.0 or p.y < 0.0 or p.x > w or p.y > h:
			outside += 1
		for k: Dictionary in _td["keep_clear"]:
			var need := float(k["r"])
			var d := _pt(k["pos"]).distance_to(p) - 0.95 * r
			if kinds.has(int(need)):
				least[kinds[int(need)]] = minf(float(least[kinds[int(need)]]), d)
			if d < need - 1.0:
				too_close += 1
				worst = {"p": p, "r": r, "need": need, "d": d}
	if outside != 0:
		bad.append("%d rocks lie outside the map" % outside)
	if too_close != 0:
		bad.append("%d rock and circle pairs are too close, e.g. %s" % [too_close, str(worst)])
	# The keep-clear list against what was built: every circle of 700 stands on a built
	# jungle node, every one of 650 on a built camp, every one of 1,400 on a boss spot
	# of the file (the built map keeps no boss spots), so a thing missing from the list
	# or moved in the build is seen.
	var built := {700: [], 650: [], 1400: []}
	for nd: Dictionary in m.nodes:
		if str(nd["kind"]) == "jungle_team":
			(built[700] as Array).append(nd["pos"])
	for c: Dictionary in m.camps:
		(built[650] as Array).append(c["pos"])
	for bs: Dictionary in _td["boss_spots"]:
		(built[1400] as Array).append(_pt(bs["pos"]))
	var matched := 0
	var first_miss := ""
	for k: Dictionary in _td["keep_clear"]:
		var found := false
		if built.has(int(k["r"])):
			for bp: Vector2 in built[int(k["r"])]:
				if bp.distance_to(_pt(k["pos"])) < 0.5:
					found = true
		if found:
			matched += 1
		elif first_miss == "":
			first_miss = "r %d at %s" % [int(k["r"]), str(_pt(k["pos"]))]
	var circles := (_td["keep_clear"] as Array).size()
	var built_total := (built[700] as Array).size() + (built[650] as Array).size() + (built[1400] as Array).size()
	if matched != circles or built_total != circles:
		bad.append("keep_clear circles matching a built node, camp or boss spot: %d of %d (built %d); first miss: %s" % [matched, circles, built_total, first_miss])
	print("INFO N12 least clearance (95 percent hit circle): nodes %s, camps %s, boss spots %s (the design's: 916, 927, 2119)" % [least["nodes"], least["camps"], least["bosses"]])
	var ms: Vector2 = (_ml.get("MOTHERSHIPS") as Array)[0]["pos"]
	if ms != Vector2(1770, 42830):
		bad.append("Aurelian's mothership is at %s, want (1770, 42830)" % ms)
	return bad


## N19: the start screen's map pick sets exactly the launch option --map. The MAP row is built alone
## (StartScreen._build_map() on a StartScreen that is not in the scene, as admiral_profile_ui_check builds
## the COMPUTER row). At the start the pressed button matches the launch line (New map without --map or with --map=trace, Standard
## with --map=standard). New map puts "trace" into Game.options["map"], the value --map=trace gives, and
## that option read as WorldSetup.build() reads it gives the 44,600 half-turn map; Standard takes the option
## away (WorldSetup reads no option as the standard map, as it reads --map=standard), and gives the 40,000 mirror map. The option and the plan in play are put
## back. The new code is reached by name, so a tree without it fails here by assertion.
func _n19() -> Array:
	var bad: Array = []
	if not Game.has_method("choose_map"):
		bad.append("Game has no choose_map")
	var screen := StartScreen.new()
	if not screen.has_method("_build_map"):
		bad.append("StartScreen has no _build_map")
	if not bad.is_empty():
		screen.free()
		return bad
	if not FileAccess.file_exists(TRACE_PATH):
		screen.free()
		return _skip_option("N19", "(data/maps/trace.json is not in the tree)")
	var had: bool = Game.options.has("map")
	var old: Variant = Game.options.get("map")
	var col := VBoxContainer.new()
	screen.call("_build_map", col, 0)
	var buttons: Dictionary = screen.get("_map_buttons")
	if buttons.keys() != ["standard", "trace"]:
		bad.append("the buttons are %s, want standard and trace" % str(buttons.keys()))
	else:
		var want_start: Array = ["trace"] if _real else ["standard"]
		if _pressed_maps(buttons) != want_start:
			bad.append("at the start %s is pressed, want %s" % [str(_pressed_maps(buttons)), str(want_start)])
		(buttons["trace"] as Button).pressed.emit()
		if str(Game.options.get("map", "<none>")) != "trace":
			bad.append("New map set the option to %s, want trace" % str(Game.options.get("map", "<none>")))
		if _pressed_maps(buttons) != ["trace"]:
			bad.append("after New map %s is pressed" % str(_pressed_maps(buttons)))
		var got_new: Array = _map_from_option()
		if got_new != [44600.0, "half_turn"]:
			bad.append("with New map the option gives %s, want [44600, half_turn]" % str(got_new))
		(buttons["standard"] as Button).pressed.emit()
		if Game.options.has("map"):
			bad.append("Standard left the option %s, want no option" % str(Game.options["map"]))
		if _pressed_maps(buttons) != ["standard"]:
			bad.append("after Standard %s is pressed" % str(_pressed_maps(buttons)))
		var got_std: Array = _map_from_option()
		if got_std != [40000.0, "mirror"]:
			bad.append("with Standard the option gives %s, want [40000, mirror]" % str(got_std))
	if had:
		Game.options["map"] = old
	else:
		Game.options.erase("map")
	col.free()
	screen.free()
	return bad


## The map the launch option gives as WorldSetup.build() reads it (world_setup.gd step 2): [W, SYMMETRY] of
## the plan made active from read_map_option(Game.opt("map")), the standard plan when it gives none. The plan
## in play at the start is put back before it returns; nothing waits in between.
func _map_from_option() -> Array:
	var ws: Script = load(SETUP_SCRIPT)
	var r: Dictionary = ws.call("read_map_option", Game.opt("map"))
	if r.get("plan") != null:
		_ml.call("use_plan", r["plan"])
	else:
		_ml.call("use_standard")
	var out: Array = [float(_ml.get("W")), str(_ml.get("SYMMETRY"))]
	_restore()
	return out


## The map ids whose MAP row button shows pressed.
func _pressed_maps(buttons: Dictionary) -> Array:
	var out: Array = []
	for map_id: String in buttons:
		if (buttons[map_id] as Button).button_pressed:
			out.append(map_id)
	return out


## N20: the default map. A launch that names no map and is no --replay plays the new map (Game.fill_default_map()); a
## launch that names one (--map=standard too) keeps it; a --replay takes its map from its log, so a recording with no map
## word still plays the standard map. Tried on made-up options (each result read as WorldSetup.build() reads it, the plan
## in play put back); then, when the launch line of this run names no map and no replay, on the running match itself (the
## option and the map in play). The words of the two MAP row tooltips must no longer say that a launch starts on the
## standard map. The new code is reached by name, so a tree without it fails here by assertion. Four rules of the default
## are read here as well (the lead's ruling, STOP lines S7 to S10 of the brief): an absent option still plays the standard
## map; the one call of fill_default_map stands in _parse_options after the ReplayOptions.fill call; no other code of
## res://scripts names the default; choosing Standard leaves no key and choosing New map sets trace.
func _n20() -> Array:
	var bad: Array = []
	if not FileAccess.file_exists(TRACE_PATH):
		return _skip_option("N20", "(data/maps/trace.json is not in the tree)")
	for map_id: String in StartScreen.MAP_TIPS:
		var tip: String = String(StartScreen.MAP_TIPS[map_id])
		if tip.contains("starts on the standard map") or tip.contains("unless you pick New map"):
			bad.append("the %s tooltip still names the standard map as the default: %s" % [map_id, tip])
	if not Game.has_method("fill_default_map"):
		bad.append("Game has no fill_default_map")
	else:
		var cases: Array = [
			["no option", {}, "trace", [44600.0, "half_turn"]],
			["--map=standard", {"map": "standard"}, "standard", [40000.0, "mirror"]],
			["--map=trace", {"map": "trace"}, "trace", [44600.0, "half_turn"]],
			["--replay", {"replay": "recording.log"}, "<none>", [40000.0, "mirror"]],
		]
		for c: Array in cases:
			var given: Dictionary = c[1]
			Game.call("fill_default_map", given)
			var got_opt: String = str(given.get("map", "<none>"))
			if got_opt != str(c[2]):
				bad.append("%s gave the option %s, want %s" % [str(c[0]), got_opt, str(c[2])])
			var got_map: Array = _map_of(given.get("map"))
			if got_map != c[3]:
				bad.append("%s plays %s, want %s" % [str(c[0]), str(got_map), str(c[3])])
		bad.append_array(_n20_source())
	var got_null: Array = _map_of(null)
	if got_null != [40000.0, "mirror"]:
		bad.append("an absent option plays %s, want [40000.0, mirror] (the standard map): the default is a value in Game.options, never a change of what no option means" % str(got_null))
	bad.append_array(_n20_pick())
	var named := false
	for a: String in OS.get_cmdline_user_args():
		if a.get_slice("=", 0) in ["--map", "--replay"]:
			named = true
	if named:
		_skip_part_option("N20 (the running match part)", "(the launch line names a map or a replay)")
	else:
		if str(_opt) != "trace":
			bad.append("no --map was given, and the option is %s, want trace" % str(_opt))
		if _start_w != 44600.0 or _start_sym != "half_turn":
			bad.append("no --map was given, and the map in play is %s %s, want 44600 half_turn" % [str(_start_w), _start_sym])
	return bad


## The map a launch option value gives as WorldSetup.build() reads it (remake/scripts/world/world_setup.gd step 2): [W, SYMMETRY] of the plan
## made active from read_map_option(value), the standard plan when it gives none. The plan in play at the start is put
## back before it returns; nothing waits in between.
func _map_of(value: Variant) -> Array:
	var ws: Script = load(SETUP_SCRIPT)
	var r: Dictionary = ws.call("read_map_option", value)
	if r.get("plan") != null:
		_ml.call("use_plan", r["plan"])
	else:
		_ml.call("use_standard")
	var out: Array = [float(_ml.get("W")), str(_ml.get("SYMMETRY"))]
	_restore()
	return out


## The code lines of a script file as text: each line as it stands, the empty lines and the comment lines (a line whose first
## character after the white space is #) left out. Read only.
func _code_lines(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for raw: String in FileAccess.get_file_as_string(path).split("\n"):
		var line: String = raw.trim_suffix("\r")
		var bare: String = line.strip_edges()
		if bare != "" and not bare.begins_with("#"):
			out.append(line)
	return out


## The source rules of the default (STOP lines S8 and S9 of the brief), read as text from the files, nothing written: the
## one call of fill_default_map stands in _parse_options after its ReplayOptions.fill call, and no code line of any other
## script under res://scripts names the default, so it is never set at match start, in WorldSetup.build or in a start
## screen's ready function.
func _n20_source() -> Array:
	var bad: Array = []
	var game: PackedStringArray = _code_lines("res://scripts/autoload/game.gd")
	var in_parse := false
	var calls := 0
	var fill_at := -1
	var call_at := -1
	for i: int in range(game.size()):
		var line: String = game[i]
		if line.begins_with("func ") or line.begins_with("static func "):
			in_parse = line.begins_with("func _parse_options(")
		if in_parse and fill_at < 0 and line.contains("ReplayOptions.fill(options)"):
			fill_at = i
		if line.contains("fill_default_map(") and not line.begins_with("func "):
			calls += 1
			if in_parse and call_at < 0:
				call_at = i
	if calls != 1:
		bad.append("game.gd has %d code lines that call fill_default_map, want 1" % calls)
	if fill_at < 0 or call_at < fill_at:
		bad.append("the fill_default_map call is not inside _parse_options after the ReplayOptions.fill call (call at code line %d, fill at code line %d)" % [call_at, fill_at])
	var hits: Array = []
	_scan_scripts("res://scripts", hits)
	if not hits.is_empty():
		bad.append("fill_default_map or Game.DEFAULT_MAP is named in code outside game.gd: %s" % str(hits))
	return bad


## Every .gd file under `dir_path`, the game autoload left out, whose code lines name the default: its path goes into `hits`.
func _scan_scripts(dir_path: String, hits: Array) -> void:
	for f: String in DirAccess.get_files_at(dir_path):
		var p: String = dir_path.path_join(f)
		if not f.ends_with(".gd") or p == "res://scripts/autoload/game.gd":
			continue
		for line: String in _code_lines(p):
			if line.contains("fill_default_map") or line.contains("Game.DEFAULT_MAP"):
				hits.append(p)
				break
	for d: String in DirAccess.get_directories_at(dir_path):
		_scan_scripts(dir_path.path_join(d), hits)


## The pick rules (STOP line S10): choosing New map puts trace into the option; choosing Standard leaves no key at all (the
## default never makes "standard" an entry). The option is put back as it was.
func _n20_pick() -> Array:
	var bad: Array = []
	var had: bool = Game.options.has("map")
	var old: Variant = Game.options.get("map")
	Game.choose_map("trace")
	if str(Game.options.get("map", "<none>")) != "trace":
		bad.append("choosing New map gave the option %s, want trace" % str(Game.options.get("map", "<none>")))
	Game.choose_map("standard")
	if Game.options.has("map"):
		bad.append("choosing Standard left the option map = %s, want no key" % str(Game.options["map"]))
	if had:
		Game.options["map"] = old
	else:
		Game.options.erase("map")
	return bad


## N13: the plan that was in play at the start is in play again.
func _n13() -> Array:
	var bad: Array = []
	if _ml.get("_plan") != _start_plan:
		bad.append("the plan in play is not the one that was in play at the start")
	if float(_ml.get("W")) != _start_w:
		bad.append("the size is %s, was %s at the start" % [_ml.get("W"), _start_w])
	if str(_ml.get("SYMMETRY")) != _start_sym:
		bad.append("the symmetry is %s, was %s at the start" % [_ml.get("SYMMETRY"), _start_sym])
	return bad


## N14: a plan site's one slot stands on its node centre; a standard lane site's
## slot stands NODE_RADIUS + 140 from its centre.
func _n14(info: MapInfo) -> Array:
	var bad: Array = []
	var lane_kinds := ["outer", "inner", "inhibitor"]
	var n := 0
	for nd: Dictionary in info.nodes:
		if str(nd["kind"]) in lane_kinds:
			n += 1
			var sp: PackedVector2Array = nd["slot_pos"]
			if sp.size() != 1 or sp[0] != nd["pos"]:
				bad.append("%s: its slot is not on its centre" % nd["id"])
	if n != 6:
		bad.append("%d lane sites on the test plan, want 6" % n)
	# The standard map: the arc at NODE_RADIUS + 140.
	_ml.call("use_standard")
	var std := MapBuilder.new()._run()
	var radius := MapLayout.NODE_RADIUS + 140.0
	var count := 0
	for nd: Dictionary in std.nodes:
		if str(nd["kind"]) in lane_kinds:
			count += 1
			var sp: PackedVector2Array = nd["slot_pos"]
			if sp.size() != 1 or absf(sp[0].distance_to(nd["pos"]) - radius) > 0.001:
				bad.append("standard %s: its slot is not NODE_RADIUS + 140 from its centre" % nd["id"])
	if count != 18:
		bad.append("%d lane sites on the standard map, want 18" % count)
	if _real:
		for nd: Dictionary in world.map.nodes:
			if str(nd["kind"]) in lane_kinds:
				var sp: PackedVector2Array = nd["slot_pos"]
				if sp.size() != 1 or sp[0] != nd["pos"]:
					bad.append("new map %s: its slot is not on its centre" % nd["id"])
					break
	_ml.call("use_plan", _test_plan)
	return bad

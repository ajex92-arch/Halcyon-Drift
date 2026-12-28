extends Node
## WHAT THIS IS: the route reach check. It asks the live road map (RouteGraph) which
## places a ship of each size level can reach from a mothership: for a target (an ore
## node that has a gate, its partner copy, a monster camp, and on the new map the
## inside dot of every gate) and a level L, can a ship that asks at level L find a
## road from the dot just off a mothership's bow to the target's dot? On the new
## map the answers are fixed by the size levels the map builder gives the jungle:
## levels 0 and 1 reach everything, level 3 reaches only the two level 3 roads' nodes
## (h_j2 and h_j3, and their copies) and the inside dots of the four wide gates, and
## level 4 (the lanes) reaches nothing in the jungle. On the standard map only levels
## 0 and 4 exist, and the check only holds the level calls to the old small-or-not
## calls.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs every
## check once, prints one table line per target, a "FAIL level <L> reaches <target>
## (expected yes|no)" line for each wrong answer, the level 3 fit table (new map only:
## information, never a failure), then "route_reach_levels: <k> checks, <n> failures"
## and "RESULT route_reach_levels <n> failures", and quits. One check is one level
## against one target; a check passes when both teams' bow dots give the expected
## answer. The count k is fixed per map (EXPECTED_TRACE, EXPECTED_STANDARD), and the
## run fails when it ran another number. Boss spots have no route target yet (T-131).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that
## holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --test=route_reach_levels
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=trace --test=route_reach_levels
## It needs no match time (it ends within seconds).
##
## HOW TO READ THE OUTPUT: "REACH <target> L0=<y|n> L1=<y|n> ..." table lines, FAIL
## lines for wrong answers, on the new map "LEVEL3 FIT <dot>-<dot> pad <r> clear
## <yes|no>" lines and a "LEVEL3 FIT: <n> links, <b> blocked" line, then the two
## closing lines above.
##
## WHO USES IT: main.gd loads it for --test=route_reach_levels (for --test=<name> it
## loads tests/<name>.gd, adds it after the World and calls setup()).

## How many checks the new map's run holds: 4 levels (0, 1, 3, 4) times 41 targets
## (4 nodes with a gate, their 4 copies, 4 camps, 29 gate inside dots) = 164.
const EXPECTED_TRACE := 164
## How many checks the standard map's run holds: 2 levels (0 and 4) times 22
## targets (6 nodes with a gate, the 2 team nodes' copies, 14 camps) = 44.
const EXPECTED_STANDARD := 44
## The size levels asked on the new map.
const LEVELS_TRACE := [0, 1, 3, 4]
## The size levels asked on the standard map.
const LEVELS_STANDARD := [0, 4]
## The nodes whose roads are level 3 on the new map (their copies are named with a
## quote after the id).
const LEVEL3_NODES := ["h_j2", "h_j3", "h_j2'", "h_j3'"]
## How near (world units) a route dot must be to a position to stand for it.
const DOT_NEAR := 40.0

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have run.
var _checks := 0
## How many checks failed.
var _fails := 0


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


## Run every check and print the table, the fit table and the verdict.
func _run() -> void:
	var info := world.map
	var route := info.route
	var new_map := MapLayout.SYMMETRY == "half_turn"
	var levels: Array = LEVELS_TRACE if new_map else LEVELS_STANDARD
	var bows: Array = []
	for t in 2:
		var bow: Vector2 = info.mothership_pos[t] + Vector2.from_angle(info.mothership_facing[t]) * MapBuilder.BASE_NODE_OFFSET
		bows.append(_dot_at(route, bow))
	print("INFO map=%s dots=%d bow dots=%s" % ["trace" if new_map else "standard", route.node_count(), str(bows)])
	var targets := _targets(info, new_map)
	for tg: Dictionary in targets:
		var dot := _dot_at(route, tg["pos"])
		var line := "REACH %s" % str(tg["id"])
		for lv: int in levels:
			var got := _reached(route, bows, dot, lv, false)
			var want: Array = _reached(route, bows, dot, lv, true)
			if new_map:
				var w_all := _want(tg, lv)
				want = [w_all, w_all]
			_checks += 1
			line += " L%d=%s" % [lv, "y" if got[0] else "n"]
			if dot < 0 or got[0] != want[0] or got[1] != want[1]:
				_fails += 1
				print("FAIL level %d reaches %s (expected %s)" % [lv, str(tg["id"]), "yes" if want[0] else "no"])
				print("INFO %s" % ("no route dot at that target" if dot < 0 else "team 0 got %s, team 1 got %s" % [str(got[0]), str(got[1])]))
		print(line)
	if new_map:
		_fit_table(route)
	print("INFO boss spots have no route target yet (T-131)")
	var expected := EXPECTED_TRACE if new_map else EXPECTED_STANDARD
	if _checks != expected:
		_fails += 1
		print("FAIL count: ran %d checks, expected %d" % [_checks, expected])
	print("route_reach_levels: %d checks, %d failures" % [_checks, _fails])
	print("RESULT route_reach_levels %d failures" % _fails)


## The targets: every node with a gate, its partner copy (named with a quote; a
## node on the centre line has none), every camp, and on the new map the inside dot
## of every gate. Each is {"id", "pos", "kind", "wide"}.
func _targets(info: MapInfo, new_map: bool) -> Array:
	var out: Array = []
	for nd: Dictionary in MapLayout.NODES:
		if not nd.has("gate"):
			continue
		var p: Vector2 = nd["pos"]
		out.append({"id": str(nd["id"]), "pos": p, "kind": "node", "wide": false})
		var pc := MapLayout.partner(p)
		if pc.distance_to(p) > 1.0:
			out.append({"id": str(nd["id"]) + "'", "pos": pc, "kind": "node", "wide": false})
	for c: Dictionary in info.camps:
		out.append({"id": str(c["id"]), "pos": c["pos"], "kind": "camp", "wide": false})
	if new_map:
		for e: Dictionary in info.entrances:
			var ins: Vector2 = e["inside"]
			out.append({"id": "inside(%d,%d)" % [roundi(ins.x), roundi(ins.y)], "pos": ins, "kind": "inside", "wide": str(e.get("size", "small")) == "large"})
	return out


## The answer the check expects on the new map for level `lv` and target `tg`:
## levels 0 and 1 reach every target, level 3 reaches the level 3 roads' nodes and the
## inside dots of the wide gates, level 4 reaches none.
func _want(tg: Dictionary, lv: int) -> bool:
	if lv <= 1:
		return true
	if lv == 4:
		return false
	if str(tg["kind"]) == "node":
		return LEVEL3_NODES.has(str(tg["id"]))
	if str(tg["kind"]) == "inside":
		return bool(tg["wide"])
	return false


## Does a ship asking at level `lv` find a road from each team's bow dot to `dot`?
## [team 0's answer, team 1's answer]. With `old_form` true the old small-or-not call
## answers instead (small at level 0, not small otherwise). A target with no dot is
## not reached.
func _reached(route: RouteGraph, bows: Array, dot: int, lv: int, old_form: bool) -> Array:
	var out: Array = []
	for t in 2:
		var ok := dot >= 0 and int(bows[t]) >= 0
		if ok and old_form:
			ok = not route.node_path(int(bows[t]), dot, lv == 0).is_empty()
		elif ok:
			ok = not route.node_path_level(int(bows[t]), dot, lv).is_empty()
		out.append(ok)
	return out


## The route dot standing within DOT_NEAR of `p` (the nearest one), or -1.
func _dot_at(route: RouteGraph, p: Vector2) -> int:
	var best := -1
	var bd := DOT_NEAR
	for i in route.pos.size():
		var d := route.pos[i].distance_to(p)
		if d < bd:
			bd = d
			best = i
	return best


## The level 3 fit table (new map only; information, never a failure): one line per
## level 3 link between two jungle dots (an entrance link is not listed), with the
## largest capital radius as pad and whether a ship of that radius flies it clear. A
## pair with two entries counts once, at its highest level.
func _fit_table(route: RouteGraph) -> void:
	var pad := _capital_radius()
	var seen := {}
	var n := 0
	var blocked := 0
	for a in route.adj.size():
		for e: Array in route.adj[a]:
			var b: int = e[0]
			if b < a or int(route.level[a]) >= RouteGraph.LEVEL_LANES or int(route.level[b]) >= RouteGraph.LEVEL_LANES:
				continue
			var key := Vector2i(a, b)
			seen[key] = maxi(int(seen.get(key, 0)), int(e[3]))
	for key: Vector2i in seen:
		if int(seen[key]) != 3:
			continue
		var pa := route.pos[key.x]
		var pb := route.pos[key.y]
		# The raw reader's own test (map_check_routes.gd, links()): the link is clear
		# when no rock lies within the pad of the segment.
		var clear := world.asteroids.segment_hit(pa, pb, pad).is_empty()
		n += 1
		if not clear:
			blocked += 1
		print("LEVEL3 FIT %d,%d-%d,%d pad %d clear %s" % [roundi(pa.x), roundi(pa.y), roundi(pb.x), roundi(pb.y), roundi(pad), "yes" if clear else "no"])
	print("LEVEL3 FIT: %d links, %d blocked" % [n, blocked])


## The largest capital ship radius (world units), from Ships.HULLS.
func _capital_radius() -> float:
	var best := 0.0
	for id: String in Ships.HULLS:
		var d: Dictionary = Ships.HULLS[id]
		if int(d["size"]) == Rules.SIZE_CAPITAL:
			best = maxf(best, float(d["radius"]))
	return best

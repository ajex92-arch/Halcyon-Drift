extends Node
## WHAT THIS IS: the ore list test. It prints where every ore rock of every
## node of the built map stands (in the node's own list order, which a mining
## drone's choice of rock goes by), and, on the new map (the trace map), the
## four capital roads of the two jungle nodes h_j2 and h_j3 (their path
## points) and the capital ship's pad. It also checks the optional node key
## "ore_moves": each move's new point must really be where an ore rock of the
## built node stands, and its half-turn copy where the partner node's ore
## rock stands. Nothing in play changes and nothing is written to disk: it is a
## measuring tool for the picking of ore moves and a check that they were applied.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick prints
## everything once and quits. In this order: (a) an ORE line for every ore rock
## of every node of the map, an ORE_COUNT line per node, and one INFO consts
## line; (b) when the new-map guard holds (the plan lists the nodes h_j2 and h_j3
## with gates, and the map holds two paths of three points per such node or
## camp), a ROAD line for each of the four roads and one INFO pads line, else one
## INFO line saying the roads are not printed; (d) for every plan node that has
## "ore_moves", an INFO line, and a FAIL line for each move that was not
## applied; (c) the RESULT line, last, because it counts the FAIL lines.
##
## HOW TO RUN IT:
##   godot --headless --path remake -- --auto --all-ai --map=trace --test=route_ore_list
## Without --map=trace it runs on the standard map (no roads, no moves: the ORE
## lines are the standard map's own).
##
## HOW TO READ THE OUTPUT: "ORE <node id> <index> <x> <y> r <radius>" (two
## decimals), "ORE_COUNT <node id> <n>", "INFO consts ..." (the node radius, the
## road clearance and the ore rocks per node), "ROAD <label> (x,y) (x,y) (x,y)"
## (one decimal; the last point is the node centre), "INFO pads capital_raw
## <r> capital <pad> margin <m>", "INFO ore_moves <plan id> <n>", "FAIL ore_move
## <plan id> <k> not applied", and last "RESULT route_ore_list <failures>
## failures; nodes <n>; ore rocks <k>; roads <4 or 0>". Only a FAIL line is a
## failure.
##
## WHO USES IT: main.gd loads it for --test=route_ore_list (it adds the node
## after the World and calls setup()). The ore-moves brief's check list runs it
## on the trace map and on the standard map.

## How close (world units) a moved rock must stand to its listed new point.
const POS_TOL := 0.01

## The running match (set by setup()).
var world: World
## True once the test has run (it runs once).
var _done := false
## The number of FAIL lines.
var _fails := 0
## The lines of part (d), printed before the RESULT line.
var _move_lines: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run the test and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Run the parts in order, then print the result.
func _run() -> void:
	var nodes: Array = world.map.nodes
	if nodes.is_empty():
		print("FAIL no nodes")
		_fails += 1
	var total := _part_a(nodes)
	var roads := _part_b()
	_part_d()
	print("RESULT route_ore_list %d failures; nodes %d; ore rocks %d; roads %d" % [_fails, nodes.size(), total, roads])


## Part (a): the ORE lines, the ORE_COUNT lines and INFO consts. Returns the
## number of ore rocks printed.
func _part_a(nodes: Array) -> int:
	var total := 0
	for nd: Dictionary in nodes:
		var ore: Array = nd.get("ore", [])
		for i in ore.size():
			var o: Dictionary = ore[i]
			var p: Vector2 = o["pos"]
			print("ORE %s %d %.2f %.2f r %.2f" % [str(nd["id"]), i, p.x, p.y, float(o["r"])])
		print("ORE_COUNT %s %d" % [str(nd["id"]), ore.size()])
		total += ore.size()
	print("INFO consts node_radius %s road_clear %s ore_rocks %d" % [str(MapLayout.NODE_RADIUS), str(MapBuilderNodes.ROAD_CLEAR), MapLayout.ORE_ROCKS])
	return total


## Part (b): the four roads and the capital pad, when the new-map guard holds.
## Returns 4 when they were printed, else 0.
func _part_b() -> int:
	var names: Array = []
	for nd: Dictionary in MapLayout.NODES:
		if nd.has("gate"):
			names.append("node " + str(nd["id"]))
	for c: Dictionary in MapLayout.CAMPS:
		names.append("camp " + str(c["id"]))
	var paths: Array = world.map.jungle_paths
	var ok: bool = names.has("node h_j2") and names.has("node h_j3") and paths.size() == 2 * names.size()
	if ok:
		for p in paths:
			if (p as PackedVector2Array).size() != 3:
				ok = false
	if not ok:
		print("INFO roads not printed: not the new map")
		return 0
	for label: String in ["node h_j2", "node h_j3"]:
		var at: int = names.find(label) * 2
		for k in 2:
			var pts: PackedVector2Array = paths[at + k]
			print("ROAD %s%s (%.1f,%.1f) (%.1f,%.1f) (%.1f,%.1f)" % [label, " (partner)" if k == 1 else "", pts[0].x, pts[0].y, pts[1].x, pts[1].y, pts[2].x, pts[2].y])
	var cap := 0.0
	for id: String in Ships.HULLS:
		var d: Dictionary = Ships.HULLS[id]
		if int(d["size"]) == Rules.SIZE_CAPITAL:
			cap = maxf(cap, float(d["radius"]))
	print("INFO pads capital_raw %s capital %s margin %s" % [_n(cap), _n(cap + RouteGraph.ENTRY_MARGIN), _n(RouteGraph.ENTRY_MARGIN)])
	return 4


## Part (d): every plan node with "ore_moves" must show each move's new point in
## its built node and the partner point in the copy.
func _part_d() -> void:
	for nd: Dictionary in MapLayout.NODES:
		if not nd.has("ore_moves"):
			continue
		var moves: Array = nd["ore_moves"]
		var pid := str(nd["id"])
		print("INFO ore_moves %s %d" % [pid, moves.size()])
		var own := _ore_of(MapLayout.copy_id(pid, 0))
		var copy := _ore_of(MapLayout.copy_id(pid, 1))
		for k in moves.size():
			var mv: Array = moves[k]
			var np: Vector2 = mv[1]
			if not (_holds(own, np) and _holds(copy, MapLayout.partner(np))):
				print("FAIL ore_move %s %d not applied" % [pid, k])
				_fails += 1


## The ore list of the built node `id` ([] when there is no such node).
func _ore_of(id: String) -> Array:
	for nd: Dictionary in world.map.nodes:
		if str(nd["id"]) == id:
			return nd.get("ore", [])
	return []


## Does an ore rock of `ore` stand within POS_TOL of `p`?
func _holds(ore: Array, p: Vector2) -> bool:
	for o: Dictionary in ore:
		if (o["pos"] as Vector2).distance_to(p) <= POS_TOL:
			return true
	return false


## A number for a line: a whole number without a decimal point.
func _n(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(roundi(v))
	return str(snappedf(v, 0.1))

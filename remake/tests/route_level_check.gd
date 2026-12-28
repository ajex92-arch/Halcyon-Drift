extends Node
## WHAT THIS IS: the route level check. It tests the size levels of the road
## map (RouteGraph): that every dot and link of the live map carries a level, that
## the old "small or not" calls give the same answers as the level calls at level
## 0 (small) and level 4 (not small), that a small hand-built graph is searched by
## the level rule exactly, and that a level outside 0 to 4 is clamped.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs a
## fixed list of named checks once, prints and quits. A check that loops over many
## things is one check: it fails when the loop ran zero times or any item failed,
## and prints "INFO <check> items=<k>". The live checks read World.map.route, the
## graph the running match uses. The hand-built checks make their own RouteGraph
## (no rock test), with dots in a fixed order so their numbers are known:
## A(0,0) level 4, B(1000,0) level 3, C(2000,0) level 1, D(3000,0) level 0,
## E(4000,0) level 4, F(2000,3000) level 4, linked A-B 4, B-C 3, C-D 1, D-E 0,
## A-F 4, F-E 4. The rule under test: a ship that asks at level L may use a dot or
## a link whose level is L or higher (the start dot is always allowed).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --test=route_level_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=trace --seed=7 --test=route_level_check
## It needs no match time (it ends within seconds).
##
## HOW TO READ THE OUTPUT: one line per check, "PASS <label>" or "FAIL <label>
## <what is wrong>", "INFO" lines with counts, then "route_level_check: N checks,
## M failures" and "RESULT route_level_check M failures". The run also fails when N
## is not EXPECTED.
##
## WHO USES IT: main.gd loads it for --test=route_level_check (for --test=<name>
## it loads tests/<name>.gd, adds it after the World and calls setup()).

## How many checks the list holds. The run fails if it ran a different number.
const EXPECTED := 32
## How many start dots and end dots the wrapper checks use.
const SPREAD := 20
## The ship radius for a small ship's entry and path questions (world units).
const RADIUS_SMALL := 12.0
## The ship radius for a big ship's entry and path questions (world units).
const RADIUS_BIG := 44.0

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have run.
var _checks := 0
## The labels of the checks that failed.
var _fails: Array[String] = []


## remake/scripts/main.gd calls this once, right after the World is built.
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


## Count one check and print its line.
func _check(label: String, ok: bool, detail := "") -> void:
	_checks += 1
	if ok:
		print("PASS ", label)
	else:
		_fails.append(label)
		print("FAIL ", label, " ", detail)


## One loop check: it passes only when the loop ran at least once and no item was bad.
func _loop_check(label: String, rec: Dictionary) -> void:
	print("INFO ", label, " items=", rec["items"])
	var ok: bool = int(rec["items"]) > 0 and int(rec["bad"]) == 0
	_check(label, ok, "items=%d bad=%d first bad: %s" % [rec["items"], rec["bad"], rec["first"]])


## A fresh record for a loop check.
func _new_rec() -> Dictionary:
	return {"items": 0, "bad": 0, "first": ""}


## Add one item to a loop record; `same` false marks it bad.
func _note(rec: Dictionary, same: bool, what: String) -> void:
	rec["items"] = int(rec["items"]) + 1
	if not same:
		rec["bad"] = int(rec["bad"]) + 1
		if str(rec["first"]) == "":
			rec["first"] = what


## A dot list written as its numbers joined by commas.
func _ids(a: PackedInt32Array) -> String:
	var s := PackedStringArray()
	for i in a:
		s.append(str(i))
	return ",".join(s)


## Run every check, print the verdict.
func _run() -> void:
	var g: RouteGraph = world.map.route
	print("INFO map=", "trace" if str(Game.opt("map")) == "trace" else "standard", " dots=", g.node_count())
	_check_census(g)
	_check_agreement(g)
	_check_wrappers(g)
	_check_hand_graph()
	_check_clamp()
	if _checks != EXPECTED:
		_fails.append("count")
		print("FAIL count: ran %d checks, expected %d" % [_checks, EXPECTED])
	print("route_level_check: %d checks, %d failures" % [_checks, _fails.size()])
	print("RESULT route_level_check %d failures" % _fails.size())


## (a) Census, one check: every dot's level and every link's level on the live
## graph is in the map's set: 0 or 4 on the standard map, 1, 3 or 4 on the new
## (half_turn) map, whose jungle has size levels 1 and 3.
func _check_census(g: RouteGraph) -> void:
	var rec := _new_rec()
	var new_map := MapLayout.SYMMETRY == "half_turn"
	var allowed: Array = [1, 3, 4] if new_map else [0, 4]
	var dots := [0, 0, 0, 0, 0]
	var links := [0, 0, 0, 0, 0]
	for i in g.node_count():
		var lv := int(g.level[i])
		_note(rec, allowed.has(lv), "dot %d has level %d" % [i, lv])
		dots[clampi(lv, 0, 4)] += 1
		for e: Array in g.adj[i]:
			var el := int(e[3])
			_note(rec, allowed.has(el), "link %d-%d has level %d" % [i, int(e[0]), el])
			if int(e[0]) > i:
				links[clampi(el, 0, 4)] += 1
	print("INFO census dots level0=%d level1=%d level3=%d level4=%d links level0=%d level1=%d level3=%d level4=%d" % [dots[0], dots[1], dots[3], dots[4], links[0], links[1], links[3], links[4]])
	_loop_check("a census: every dot and link is level %s" % ("1, 3 or 4" if new_map else "0 or 4"), rec)


## (b) Agreement, three checks: the jungle mark and the small-only bool still say
## what the level says, and every link has its mirror at the other end.
func _check_agreement(g: RouteGraph) -> void:
	var r1 := _new_rec()
	var r2 := _new_rec()
	var forward := {}
	for a in g.node_count():
		_note(r1, int(g.jungle[a]) == (1 if int(g.level[a]) < 4 else 0), "dot %d jungle %d level %d" % [a, int(g.jungle[a]), int(g.level[a])])
		for e: Array in g.adj[a]:
			_note(r2, bool(e[1]) == (int(e[3]) < 4), "link %d-%d bool %s level %d" % [a, int(e[0]), str(e[1]), int(e[3])])
			var key := "%d,%d,%d" % [a, int(e[0]), int(e[3])]
			forward[key] = int(forward.get(key, 0)) + 1
	var r3 := _new_rec()
	for key: String in forward:
		var parts := key.split(",")
		var back := "%s,%s,%s" % [parts[1], parts[0], parts[2]]
		_note(r3, int(forward.get(back, 0)) == int(forward[key]), "link %s has no matching mirror" % key)
	_loop_check("b1 agreement: jungle mark equals level below 4", r1)
	_loop_check("b2 agreement: small-only bool equals level below 4", r2)
	_loop_check("b3 agreement: every link has its mirror at the other end (as a multiset)", r3)


## (c) Wrappers, eight checks: on the live graph each old form gives the same
## answer as its level form at level 0 (small) and level 4 (not small), compared whole.
@warning_ignore("integer_division")
func _check_wrappers(g: RouteGraph) -> void:
	var n := g.node_count()
	var starts: Array[int] = []
	var ends: Array[int] = []
	for k in SPREAD:
		starts.append((k * n) / SPREAD)
		ends.append(((k * n) / SPREAD + 3) % n)
	var r_near := _new_rec()
	var r_path := _new_rec()
	var r_pathb := _new_rec()
	var r_cost := _new_rec()
	var r_entry := _new_rec()
	var r_entryb := _new_rec()
	var r_route := _new_rec()
	var r_routeb := _new_rec()
	for k in starts.size():
		for j in ends.size():
			var a := starts[k]
			var b := ends[j]
			if a == b:
				continue
			for small in [true, false]:
				var lv := 0 if small else 4
				var old := g.node_path(a, b, small)
				_note(r_path, old == g.node_path_level(a, b, lv), "node_path %d %d %s" % [a, b, str(small)])
				if old.size() >= 3:
					var ban := PackedInt32Array([old[old.size() / 2]])
					_note(r_pathb, g.node_path(a, b, small, ban) == g.node_path_level(a, b, lv, ban), "node_path banned %d %d %s" % [a, b, str(small)])
	for j in ends.size():
		for small in [true, false]:
			var lv := 0 if small else 4
			_note(r_cost, g.costs_to(ends[j], small) == g.costs_to_level(ends[j], lv), "costs_to %d %s" % [ends[j], str(small)])
	for k in starts.size():
		var p := g.pos[starts[k]] + Vector2(37, -23)
		var b := ends[k]
		for small in [true, false]:
			var lv := 0 if small else 4
			var r := RADIUS_SMALL if small else RADIUS_BIG
			var tag := "%d %s" % [k, str(small)]
			_note(r_near, g.nearest(p, small) == g.nearest_level(p, lv), "nearest " + tag)
			_note(r_entry, g.entry(p, b, small, r) == g.entry_level(p, b, lv, r), "entry " + tag)
			_note(r_route, g.path(p, g.pos[b], small, r) == g.path_level(p, g.pos[b], lv, r), "path " + tag)
			var ans := g.node_path(starts[k], b, small)
			if ans.size() >= 3:
				var ban := PackedInt32Array([ans[ans.size() / 2]])
				_note(r_entryb, g.entry(p, b, small, r, ban) == g.entry_level(p, b, lv, r, ban), "entry banned " + tag)
				_note(r_routeb, g.path(p, g.pos[b], small, r, ban) == g.path_level(p, g.pos[b], lv, r, ban), "path banned " + tag)
	_loop_check("c1 wrapper: nearest equals nearest_level at 0 and 4", r_near)
	_loop_check("c2 wrapper: node_path equals node_path_level at 0 and 4", r_path)
	_loop_check("c3 wrapper: node_path with banned equals node_path_level", r_pathb)
	_loop_check("c4 wrapper: costs_to equals costs_to_level at 0 and 4", r_cost)
	_loop_check("c5 wrapper: entry equals entry_level at 0 and 4", r_entry)
	_loop_check("c6 wrapper: entry with banned equals entry_level", r_entryb)
	_loop_check("c7 wrapper: path equals path_level at 0 and 4", r_route)
	_loop_check("c8 wrapper: path with banned equals path_level", r_routeb)


## (d) and (e) The hand-built graph, sixteen checks. Dots A to F are 0 to 5.
func _check_hand_graph() -> void:
	var h := RouteGraph.new()
	var na := h.add_node_level(Vector2(0, 0), 4)
	var nb := h.add_node_level(Vector2(1000, 0), 3)
	var nc := h.add_node_level(Vector2(2000, 0), 1)
	var nd := h.add_node_level(Vector2(3000, 0), 0)
	var ne := h.add_node_level(Vector2(4000, 0), 4)
	var nf := h.add_node_level(Vector2(2000, 3000), 4)
	h.connect_nodes_level(na, nb, 4)
	h.connect_nodes_level(nb, nc, 3)
	h.connect_nodes_level(nc, nd, 1)
	h.connect_nodes_level(nd, ne, 0)
	h.connect_nodes_level(na, nf, 4)
	h.connect_nodes_level(nf, ne, 4)
	var all_way := PackedInt32Array([na, nb, nc, nd, ne])
	var via_f := PackedInt32Array([na, nf, ne])
	var p1 := h.node_path_level(na, ne, 0)
	_check("d1 hand graph: A to E at level 0 goes through B, C and D", p1 == all_way, _ids(p1))
	var p2 := h.node_path_level(na, ne, 1)
	_check("d2 hand graph: A to E at level 1 goes round D through F", p2 == via_f, _ids(p2))
	var p3 := h.node_path_level(na, ne, 3)
	_check("d3 hand graph: A to E at level 3 goes round C through F", p3 == via_f, _ids(p3))
	var p4 := h.node_path_level(na, ne, 4)
	_check("d4 hand graph: A to E at level 4 goes round B through F", p4 == via_f, _ids(p4))
	var p5 := h.node_path_level(na, nd, 1)
	_check("d5 hand graph: A to D at level 1 is empty (D is level 0)", p5.is_empty(), _ids(p5))
	var p6 := h.node_path_level(na, nc, 1)
	_check("d6 hand graph: A to C at level 1 is A, B, C", p6 == PackedInt32Array([na, nb, nc]), _ids(p6))
	var p7 := h.node_path_level(na, nc, 3)
	_check("d7 hand graph: A to C at level 3 is empty (C is level 1)", p7.is_empty(), _ids(p7))
	var c0 := h.costs_to_level(ne, 0)
	_check("d8 hand graph: cost from C to E at level 0 is 2000", absf(c0[nc] - 2000.0) < 0.01, str(c0[nc]))
	var c1 := h.costs_to_level(ne, 1)
	_check("d9 hand graph: cost from C to E at level 1 is about 9211.1 (E, F, A, B, C)", absf(c1[nc] - 9211.1) < 0.1, str(c1[nc]))
	var c3 := h.costs_to_level(ne, 3)
	_check("d10 hand graph: cost from C to E at level 3 is INF (C is level 1)", c3[nc] == INF, str(c3[nc]))
	var q1 := h.nearest_level(Vector2(2950, 0), 1)
	_check("d11 hand graph: nearest dot to (2950, 0) at level 1 is C", q1 == nc, str(q1))
	var q0 := h.nearest_level(Vector2(2950, 0), 0)
	_check("d12 hand graph: nearest dot to (2950, 0) at level 0 is D", q0 == nd, str(q0))
	# The cache key: ask (A, C) at level 0 first, then (A, B) at level 2.
	var k1 := h.node_path_level(na, nc, 0)
	var k2 := h.node_path_level(na, nb, 2)
	_check("d13 hand graph: the cache keeps levels apart ((A, C) at 0 does not answer (A, B) at 2)", k1 == PackedInt32Array([na, nb, nc]) and k2 == PackedInt32Array([na, nb]), _ids(k1) + " / " + _ids(k2))
	var bn := h.node_path_level(na, ne, 0, PackedInt32Array([nc]))
	_check("d14 hand graph: with C banned, A to E at level 0 goes through F", bn == via_f, _ids(bn))
	var o1 := h.node_path(na, ne, true)
	_check("e1 old form on the hand graph: node_path(A, E, true) is the level 0 answer", o1 == p1, _ids(o1))
	var o2 := h.node_path(na, ne, false)
	_check("e2 old form on the hand graph: node_path(A, E, false) is the level 4 answer", o2 == p4, _ids(o2))


## (f) The clamp, four checks, on a separate graph: a level outside 0 to 4 is
## clamped, never stored as given.
func _check_clamp() -> void:
	var k := RouteGraph.new()
	var x := k.add_node_level(Vector2(0, 0), -1)
	var y := k.add_node_level(Vector2(100, 0), 9)
	_check("f1 clamp: add_node_level(-1) gives level 0 and a jungle dot", int(k.level[x]) == 0 and int(k.jungle[x]) == 1, "level %d jungle %d" % [int(k.level[x]), int(k.jungle[x])])
	_check("f2 clamp: add_node_level(9) gives level 4 and no jungle", int(k.level[y]) == 4 and int(k.jungle[y]) == 0, "level %d jungle %d" % [int(k.level[y]), int(k.jungle[y])])
	k.connect_nodes_level(x, y, 9)
	var e: Array = k.adj[x][0]
	_check("f3 clamp: connect_nodes_level(9) makes a level 4 link that is not small-only", int(e[3]) == 4 and not bool(e[1]), "level %d small %s" % [int(e[3]), str(e[1])])
	var pair := PackedInt32Array([x, y])
	var hi := k.node_path_level(x, y, 9)
	var lo := k.node_path_level(x, y, -3)
	_check("f4 clamp: asking at 9 gives the level 4 answer and at -3 the level 0 answer", hi == pair and hi == k.node_path_level(x, y, 4) and lo == pair and lo == k.node_path_level(x, y, 0), _ids(hi) + " / " + _ids(lo))

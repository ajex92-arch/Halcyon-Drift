extends Node
## WHAT THIS IS: the capital-pad road probe for the new map (the trace map). It
## holds every level-3 link of the h_j2 and h_j3 roads (and their partner
## copies) against the rocks with the capital ship's clearance, names the
## blocking rocks by position, tests whether each road's two ends lie inside a
## rock at that clearance, finds the nearest clear point to an end that is
## inside, and searches for a one-bend road for each whole road and for each
## run of blocked links. Nothing in play changes: it is a measuring tool, and
## the numbers it prints are what the next routing step is designed from. A
## blocked link, an end that is inside, a NONE or an unusable via is DATA, not a
## failure. The only FAIL lines are setup and self-test failures.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs
## every part once, prints, and quits. The parts, in the order they run:
##   A  setup: the road labels, the guard (is this the new map after the
##      level-3 roads were added?), the two pads (raw capital radius, and that
##      radius plus the route graph's entry margin)
##   B  links: every level-3 link between two jungle dots, at both pads, in both
##      rock sets, with the rocks that block it, then the runs of blocked links
##      per road
##   C  ends: each road's first and last point against the rocks, and for an end
##      that is inside, the nearest clear point (also clear for the partner copy)
##   D  bends: the one-bend search for each whole road and each run, inside one
##      time budget
##   G  the RESULT line and one ROUTE_JSON line
## A self-test mode (--self-test) replaces B, C and D with five checks against
## one pretend rock list. The level-3 walk, the jungle test and the bend search
## are copies of the road-clearance probe's and the reach-levels check's own, so
## that nothing outside this file is read for its answers.
## Pads: the raw pad is the biggest capital ship radius from the ship table; the
## capital pad is that plus the route graph's entry margin. Two rock sets are
## used: "nominal" is the map's own rock list at 95 percent of each radius plus
## the pad, "physical" is the field in the running match (the asteroid segment
## test).
## Options: --bend-grid=<units> (default 100), --bend-budget-s=<seconds>
## (default 240), --self-test.
##
## HOW TO RUN IT:
##   godot --headless --path remake -- --auto --all-ai --map=trace --test=route_capital_probe
## It needs no match time. Without --map=trace it prints one FAIL line (the
## standard map has no level-3 roads) and stops.
##
## HOW TO READ THE OUTPUT: "INFO pads" (raw radius, pad, margin), "LINK <road>
## (a)-(b) pad <p> <nominal|physical> CLEAR" or "BLOCKED rocks <k>: (x,y) r <r>
## t <t>; ..." (the rocks that touch the padded link, by position), "INFO
## links" (counts, and the same road's distance for each link), "RUN <road> <i>
## links <k> from (x,y) to (x,y)" (a run of blocked links and the clear dots
## that border it), "ENDS" lines (is a road's end inside a rock, which rocks, by
## how much), "NEAREST" lines (the closest point that is clear, and why the end
## is not), "BEND" lines (the via of the shortest one-bend road, its length
## against the straight length, "jungle ok", or NONE, TIMEOUT, SKIPPED), then
## "RESULT route_capital_probe <failures> failures; ..." with the counts and
## last "ROUTE_JSON {...}". A NONE or TIMEOUT at grid 100 is not proof that no
## one-bend road exists: a finer grid (--bend-grid=50) and a bigger budget can
## be tried.
##
## WHO USES IT: main.gd loads it for --test=route_capital_probe (it adds the node
## after the World and calls setup()). It is run by hand when the routing of the
## level-3 roads is worked on; it is in no check list.

## How far (world units) the bend search's box reaches beyond the road on every side.
const BOX_GROW := 1500.0
## The nearest-point search: grid step and reach (world units).
const NEAR_STEP := 25.0
const NEAR_REACH := 800.0
## A link farther than this from every one of the four roads is "road ?".
const ROAD_FAR := 600.0
## Two dots of the road and its partner copy match within this distance.
const PARTNER_TOL := 40.0
## At most this many rocks are printed per link line.
const ROCKS_MAX := 5


## A list of round rocks (centre and radius) with a coarse square grid, so that
## "which rocks lie near this box or line" does not look at every rock.
class RockSet:
	var pos := PackedVector2Array()
	var rad := PackedFloat32Array()
	var cell := 1000.0
	var cells := {}
	var max_r := 0.0

	func _init(p: PackedVector2Array, r: PackedFloat32Array) -> void:
		pos = p
		rad = r
		for i in pos.size():
			max_r = maxf(max_r, rad[i])
			var key := Vector2i(floori(pos[i].x / cell), floori(pos[i].y / cell))
			if not cells.has(key):
				cells[key] = PackedInt32Array()
			var lst: PackedInt32Array = cells[key]
			lst.append(i)
			cells[key] = lst

	## True when rock i (at 95 percent of its radius plus pad) can touch the box.
	func _meets(i: int, x0: float, y0: float, x1: float, y1: float, pad: float) -> bool:
		var rr := rad[i] * 0.95 + pad
		var p := pos[i]
		return p.x + rr >= x0 and p.x - rr <= x1 and p.y + rr >= y0 and p.y - rr <= y1

	## The rocks that can touch the box x0,y0 to x1,y1 (at 95 percent of the
	## radius plus pad).
	func in_box(x0: float, y0: float, x1: float, y1: float, pad: float) -> PackedInt32Array:
		var out := PackedInt32Array()
		var reach := max_r * 0.95 + pad
		var cx0 := floori((x0 - reach) / cell)
		var cx1 := floori((x1 + reach) / cell)
		var cy0 := floori((y0 - reach) / cell)
		var cy1 := floori((y1 + reach) / cell)
		# A box that covers more squares than there are rocks: look at every rock.
		if (cx1 - cx0 + 1) * (cy1 - cy0 + 1) > pos.size():
			for i in pos.size():
				if _meets(i, x0, y0, x1, y1, pad):
					out.append(i)
			return out
		for cy in range(cy0, cy1 + 1):
			for cx in range(cx0, cx1 + 1):
				var key := Vector2i(cx, cy)
				if cells.has(key):
					for j: int in (cells[key] as PackedInt32Array):
						if _meets(j, x0, y0, x1, y1, pad):
							out.append(j)
		return out

	## The first rock the segment a to b touches among the listed rocks:
	## {"index", "t"} (the smallest t, the lowest index on a tie) or {}.
	func hit_in(idx: PackedInt32Array, a: Vector2, b: Vector2, pad: float) -> Dictionary:
		var best_t := 2.0
		var best := -1
		for i in idx:
			var t := Util.seg_circle_t(a, b, pos[i], rad[i] * 0.95 + pad)
			if t >= 0.0 and (t < best_t or (t == best_t and i < best)):
				best_t = t
				best = i
		if best < 0:
			return {}
		return {"index": best, "t": best_t}

	## The first rock the segment a to b touches ({} when clear).
	func hit(a: Vector2, b: Vector2, pad: float) -> Dictionary:
		var idx := in_box(minf(a.x, b.x), minf(a.y, b.y), maxf(a.x, b.x), maxf(a.y, b.y), pad)
		return hit_in(idx, a, b, pad)

	## The index of a rock that contains point p (at 95 percent of its radius
	## plus pad), or -1.
	func inside(p: Vector2, pad: float) -> int:
		var idx := in_box(p.x, p.y, p.x, p.y, pad)
		for i in idx:
			var rr := rad[i] * 0.95 + pad
			if p.distance_squared_to(pos[i]) <= rr * rr:
				return i
		return -1

	## Every rock the segment a to b touches, in order of t: [{"x","y","r","t"}].
	func touching(a: Vector2, b: Vector2, pad: float) -> Array:
		var out: Array = []
		var idx := in_box(minf(a.x, b.x), minf(a.y, b.y), maxf(a.x, b.x), maxf(a.y, b.y), pad)
		for i in idx:
			var t := Util.seg_circle_t(a, b, pos[i], rad[i] * 0.95 + pad)
			if t >= 0.0:
				out.append({"x": roundi(pos[i].x), "y": roundi(pos[i].y), "r": roundi(rad[i]), "t": t})
		out.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return float(p["t"]) < float(q["t"]))
		return out

	## Every rock that holds point p, deepest first: [{"x","y","r","depth"}], with
	## depth = 0.95 r + pad - distance (how far the circle would have to shrink).
	func holders(p: Vector2, pad: float) -> Array:
		var out: Array = []
		var idx := in_box(p.x, p.y, p.x, p.y, pad)
		for i in idx:
			var rr := rad[i] * 0.95 + pad
			var d := p.distance_to(pos[i])
			if d <= rr:
				out.append({"x": roundi(pos[i].x), "y": roundi(pos[i].y), "r": roundi(rad[i]), "depth": rr - d})
		out.sort_custom(func(p2: Dictionary, q2: Dictionary) -> bool: return float(p2["depth"]) > float(q2["depth"]))
		return out


## The running match (set by setup()).
var world: World
## True once the probe has run (it runs once).
var _done := false
## The number of FAIL lines (setup and self-test only).
var _fails := 0
## The plan the map was built from (MapLayout's _plan).
var _plan: Variant = null
## "node <id>" per gated node, then "camp <id>" (no partner entries).
var _names: Array = []
## world.map.jungle_paths.
var _paths: Array = []
## True once part A's guard passed.
var _roads_ok := false
## The raw capital radius and the capital pad.
var _cap := 0.0
var _pad := 0.0
## The level-3 pairs the walk found, as Vector2i(a, b), in the walk's order.
var _l3: Array = []
## The four roads' path indexes: h_j3, h_j3 (partner), h_j2, h_j2 (partner).
var _four: Array = []
## The rock sets of the running match: {"nom": RockSet, "fn": Callable, "pos", "rad"}.
var _sets := {}
## Part B: every link record, every run record.
var _links: Array = []
var _runs: Array = []
var _blk := {"phys_cap": 0, "phys_pad": 0, "nom_cap": 0, "nom_pad": 0}
var _compare := "DIFFERS"
var _asym := 0
## Part C: path index -> {"first": rec, "last": rec} (ends), and "<path>|<side>" -> nearest result.
var _ends := {}
var _near := {}
var _ends_inside := 0
var _near_found := 0
## Part D: the BEND records and the counts.
var _bend_recs: Array = []
var _cnt := {"whole": {"true": 0, "adj": 0, "none": 0, "timeout": 0, "skipped": 0}, "runs": {"true": 0, "adj": 0, "none": 0, "timeout": 0, "skipped": 0}}
var _unusable_seen := 0
var _d_left := 0
var _d_t0 := 0
var _d_budget_ms := 0
var _d_secs := 0.0
var _offsets: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run the probe and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Run the parts in order, then print the result.
func _run() -> void:
	var selftest := bool(Game.opt("self-test", false))
	var ok := _part_a()
	if selftest:
		if ok:
			_part_f()
		else:
			print("selftest not run: setup failed")
	elif ok:
		_part_b()
		_part_c()
		_part_d()
	_part_g(selftest)


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

## A number for a line: a whole number without a decimal point.
func _n(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(roundi(v))
	return str(snappedf(v, 0.1))


## A point as "(x,y)" in whole world units.
func _pt(v: Vector2) -> String:
	return "(%d,%d)" % [roundi(v.x), roundi(v.y)]


## The label of path i: its pair's label, with " (partner)" on the odd one.
func _road_label(i: int) -> String:
	return str(_names[i >> 1]) + (" (partner)" if i % 2 == 1 else "")


## The path index of the road "node <id>" (the non-partner copy).
func _road_of(label: String) -> int:
	return _names.find(label) * 2


## The level-3 links, walked as the reach-levels check walks them: for each entry
## of route.adj[a] with b >= a, both dots below the lanes level, keep the highest
## level per pair; the pairs whose kept level is 3. In the walk's order.
func _walk_level3(route: RouteGraph) -> Array:
	var seen := {}
	for a in route.adj.size():
		for e: Array in route.adj[a]:
			var b: int = e[0]
			if b < a or int(route.level[a]) >= RouteGraph.LEVEL_LANES or int(route.level[b]) >= RouteGraph.LEVEL_LANES:
				continue
			var key := Vector2i(a, b)
			seen[key] = maxi(int(seen.get(key, 0)), int(e[3]))
	var out: Array = []
	for key: Vector2i in seen:
		if int(seen[key]) == 3:
			out.append(key)
	return out


## The rock sets of the running match.
func _match_sets() -> Dictionary:
	return {"nom": RockSet.new(world.map.rock_pos, world.map.rock_r), "fn": Callable(world.asteroids, "segment_hit"),
		"pos": world.asteroids.pos, "rad": world.asteroids.rad}


## A pretend rock list (both rock sets are it) for the self-test.
func _pretend_sets(centres: PackedVector2Array, radii: PackedFloat32Array) -> Dictionary:
	var one := RockSet.new(centres, radii)
	return {"nom": one, "fn": Callable(one, "hit"), "pos": one.pos, "rad": one.rad}


## One test of the segment a to b at one pad in one rock set. Returns {"blocked",
## "n", "rocks": [{"x","y","r","t","tag"?}]}. Nominal: every rock whose padded
## circle the segment meets. Physical: the first rock the field's own test
## names, then the nominal ones at the same pad, marked "(nominal)".
func _seg_test(a: Vector2, b: Vector2, pad: float, kind: String, sets: Dictionary) -> Dictionary:
	var nom: RockSet = sets["nom"]
	if kind == "nominal":
		var all: Array = nom.touching(a, b, pad)
		return {"blocked": not all.is_empty(), "n": all.size(), "rocks": all}
	var fn: Callable = sets["fn"]
	var h: Dictionary = fn.call(a, b, pad)
	if h.is_empty():
		return {"blocked": false, "n": 0, "rocks": []}
	var pp: PackedVector2Array = sets["pos"]
	var rr: PackedFloat32Array = sets["rad"]
	var i: int = h["index"]
	var rocks: Array = [{"x": roundi(pp[i].x), "y": roundi(pp[i].y), "r": roundi(rr[i]), "t": float(h["t"]), "tag": ""}]
	for m: Dictionary in nom.touching(a, b, pad):
		if absi(int(m["x"]) - int(rocks[0]["x"])) <= 1 and absi(int(m["y"]) - int(rocks[0]["y"])) <= 1:
			continue
		m["tag"] = " (nominal)"
		rocks.append(m)
	return {"blocked": true, "n": rocks.size(), "rocks": rocks}


## "(x,y) r <r> t <t>; ..." for up to ROCKS_MAX rocks.
func _rocks_text(rocks: Array) -> String:
	var parts := PackedStringArray()
	for k in mini(rocks.size(), ROCKS_MAX):
		var m: Dictionary = rocks[k]
		parts.append("(%d,%d) r %d t %.2f%s" % [int(m["x"]), int(m["y"]), int(m["r"]), float(m["t"]), str(m.get("tag", ""))])
	return "; ".join(parts)


## The LINK line of one link test.
func _link_line(label: String, a: Vector2, b: Vector2, pad: float, kind: String, res: Dictionary) -> String:
	var head := "LINK %s %s-%s pad %s %s " % [label, _pt(a), _pt(b), _n(pad), kind]
	if not bool(res["blocked"]):
		return head + "CLEAR"
	return head + "BLOCKED rocks %d: %s" % [int(res["n"]), _rocks_text(res["rocks"])]


## The jungle test of one point: "" when it is usable, else "lane <id>" (the first
## lane in LANE_ORDER the point lies inside) or "keep-clear <index>".
func _jungle_reason(via: Vector2) -> String:
	for id: String in MapLayout.LANE_ORDER:
		var l: Dictionary = MapLayout.LANES[id]
		var d: float = Util.dist_to_polyline(via, PackedVector2Array(l["points"])) - float(l["half"])
		if d < 0.0:
			return "lane " + id
	for k in MapLayout.KEEP_CLEAR.size():
		var kc: Dictionary = MapLayout.KEEP_CLEAR[k]
		var kpos: Vector2 = kc["pos"]
		if via.distance_to(kpos) < float(kc["r"]):
			return "keep-clear %d" % k
	return ""


## The jungle test of a via, and of its partner copy when the partner is used.
func _jungle_both(via: Vector2, use_partner: bool) -> String:
	var r := _jungle_reason(via)
	if r == "" and use_partner:
		var r2 := _jungle_reason(MapLayout.partner(via))
		if r2 != "":
			return "partner " + r2
	return r


## Why a single point is not usable: "rock (x,y)", "rock physical", "outside map",
## "lane <id>", "keep-clear <index>", or "" when it is usable.
func _point_reason(p: Vector2, pad: float, sets: Dictionary, jungle_on: bool) -> String:
	if p.x < 0.0 or p.y < 0.0 or p.x > MapLayout.W or p.y > MapLayout.H:
		return "outside map"
	var nom: RockSet = sets["nom"]
	var i := nom.inside(p, pad)
	if i >= 0:
		return "rock (%d,%d)" % [roundi(nom.pos[i].x), roundi(nom.pos[i].y)]
	var fn: Callable = sets["fn"]
	var h: Dictionary = fn.call(p, p, pad)
	if not h.is_empty():
		return "rock physical"
	if jungle_on:
		return _jungle_reason(p)
	return ""


## Why a point and its partner copy are not both usable ("" when they are).
func _fail_reason(p: Vector2, pad: float, sets: Dictionary, jungle_on: bool) -> String:
	var r := _point_reason(p, pad, sets, jungle_on)
	if r != "":
		return r
	var r2 := _point_reason(MapLayout.partner(p), pad, sets, jungle_on)
	if r2 != "":
		return "partner " + r2
	return ""


## A one-line check of the self-test: print FAIL when it does not hold.
func _selfcheck(name_: String, holds: bool) -> void:
	if not holds:
		print("FAIL selftest %s" % name_)
		_fails += 1


# ---------------------------------------------------------------------------
# Part A: setup
# ---------------------------------------------------------------------------

## Build the labels, check that this is the post-2a new map, make the pads.
## Returns false (after a FAIL line) when it is not.
func _part_a() -> bool:
	var ml: Script = load("res://scripts/data/map_layout.gd")
	_plan = ml.get("_plan")
	_names = []
	if _plan != null:
		for nd: Dictionary in MapLayout.NODES:
			if nd.has("gate"):
				_names.append("node " + str(nd["id"]))
		for c: Dictionary in MapLayout.CAMPS:
			_names.append("camp " + str(c["id"]))
	_paths = world.map.jungle_paths
	var route: RouteGraph = world.map.route
	_l3 = []
	if route != null:
		_l3 = _walk_level3(route)
	var ok := _plan != null and _names.has("node h_j2") and _names.has("node h_j3") and _paths.size() == 2 * _names.size() and _l3.size() > 0
	if ok:
		for p in _paths:
			if (p as PackedVector2Array).size() != 3:
				ok = false
	if not ok:
		print("FAIL setup not the post-2a new map: %d paths, %d names, level3 %d" % [_paths.size(), _names.size(), _l3.size()])
		_fails += 1
		return false
	_roads_ok = true
	_cap = 0.0
	for id: String in Ships.HULLS:
		var d: Dictionary = Ships.HULLS[id]
		if int(d["size"]) == Rules.SIZE_CAPITAL:
			_cap = maxf(_cap, float(d["radius"]))
	_pad = _cap + RouteGraph.ENTRY_MARGIN
	var j3 := _road_of("node h_j3")
	var j2 := _road_of("node h_j2")
	_four = [j3, j3 + 1, j2, j2 + 1]
	_sets = _match_sets()
	print("INFO pads capital_raw %s capital %s margin %s" % [_n(_cap), _n(_pad), _n(RouteGraph.ENTRY_MARGIN)])
	var nom: RockSet = _sets["nom"]
	print("INFO rocks nominal %d physical %d" % [nom.pos.size(), (_sets["pos"] as PackedVector2Array).size()])
	return true


# ---------------------------------------------------------------------------
# Part B: the links and their runs
# ---------------------------------------------------------------------------

## The path index of the road a link belongs to (the nearest of all roads, if it
## is one of the four and within ROAD_FAR), or -1; and the distance to it.
func _road_for(mid: Vector2) -> Vector2:
	var best := -1
	var best_d := INF
	for i in _paths.size():
		var d := Util.dist_to_polyline(mid, _paths[i])
		if d < best_d:
			best_d = d
			best = i
	if best < 0 or not _four.has(best) or best_d > ROAD_FAR:
		return Vector2(-1.0, best_d)
	return Vector2(float(best), best_d)


func _part_b() -> void:
	var route: RouteGraph = world.map.route
	var pads := [["raw", _cap], ["pad", _pad]]
	for key: Vector2i in _l3:
		var pa: Vector2 = route.pos[key.x]
		var pb: Vector2 = route.pos[key.y]
		var rd := _road_for((pa + pb) * 0.5)
		var ri := int(rd.x)
		var label := _road_label(ri) if ri >= 0 else "road ?"
		print("INFO links road %s %s-%s dist %d" % [label, _pt(pa), _pt(pb), roundi(rd.y)])
		var rec := {"road": ri, "label": label, "a": pa, "b": pb, "dist": rd.y, "tests": [], "blk_pad_phys": false}
		for pe: Array in pads:
			var pad: float = pe[1]
			for kind: String in ["nominal", "physical"]:
				var res := _seg_test(pa, pb, pad, kind, _sets)
				print(_link_line(label, pa, pb, pad, kind, res))
				(rec["tests"] as Array).append({"pad": pe[0], "set": kind, "blocked": bool(res["blocked"]), "rocks": res["rocks"]})
				if bool(res["blocked"]):
					var k := ("phys_" if kind == "physical" else "nom_") + ("cap" if pe[0] == "raw" else "pad")
					_blk[k] = int(_blk[k]) + 1
					if kind == "physical" and pe[0] == "pad":
						rec["blk_pad_phys"] = true
		_links.append(rec)
	var n := _l3.size()
	_compare = "ok" if n == 36 and int(_blk["phys_cap"]) == 24 else "DIFFERS"
	print("INFO links level3 %d; blocked physical at %s %d, at %s %d; nominal at %s %d, at %s %d" % [n, _n(_cap), int(_blk["phys_cap"]), _n(_pad), int(_blk["phys_pad"]), _n(_cap), int(_blk["nom_cap"]), _n(_pad), int(_blk["nom_pad"])])
	print("INFO links compare_2a %s" % _compare)
	_compute_runs()


## The runs of consecutive links blocked (physical, at the pad) on each of the four roads.
func _compute_runs() -> void:
	for ri: int in _four:
		var pts: PackedVector2Array = _paths[ri]
		var first := pts[0]
		var items: Array = []
		for L: Dictionary in _links:
			if int(L["road"]) != ri:
				continue
			var a: Vector2 = L["a"]
			var b: Vector2 = L["b"]
			if a.distance_to(first) > b.distance_to(first):
				var tmp := a
				a = b
				b = tmp
			items.append({"a": a, "b": b, "blk": bool(L["blk_pad_phys"]), "key": ((a + b) * 0.5).distance_to(first)})
		items.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return float(p["key"]) < float(q["key"]))
		var open := -1
		var run_i := 0
		for k in items.size() + 1:
			var broken := k > 0 and k < items.size() and (items[k - 1]["b"] as Vector2).distance_to(items[k]["a"]) > 1.0
			var blocked := k < items.size() and bool(items[k]["blk"])
			if open >= 0 and (k == items.size() or broken or not blocked):
				run_i += 1
				var e := k - 1
				var rr := {"road": ri, "i": run_i, "k": e - open + 1, "has_a": open > 0, "a": items[open]["a"],
					"has_b": e < items.size() - 1, "b": items[e]["b"]}
				_runs.append(rr)
				print("RUN %s %d links %d from %s to %s" % [_road_label(ri), run_i, int(rr["k"]),
					_pt(rr["a"]) if bool(rr["has_a"]) else "end", _pt(rr["b"]) if bool(rr["has_b"]) else "end"])
				open = -1
			if blocked and open < 0:
				open = k


## The runs of path ri, in order.
func _runs_of(ri: int) -> Array:
	var out: Array = []
	for r: Dictionary in _runs:
		if int(r["road"]) == ri:
			out.append(r)
	return out


## True when run r of one road matches run q of its partner copy (the partner's
## dots mapped back with MapLayout.partner, within PARTNER_TOL; an "end" side
## matches an "end" side).
func _run_match(r: Dictionary, q: Dictionary) -> bool:
	if bool(r["has_a"]) != bool(q["has_a"]) or bool(r["has_b"]) != bool(q["has_b"]):
		return false
	if bool(r["has_a"]) and MapLayout.partner(q["a"]).distance_to(r["a"]) > PARTNER_TOL:
		return false
	if bool(r["has_b"]) and MapLayout.partner(q["b"]).distance_to(r["b"]) > PARTNER_TOL:
		return false
	return true


## Compare each road's runs with its partner's; print what differs (data).
func _compare_runs() -> void:
	for pi in [_four[0], _four[2]]:
		var pr := _runs_of(pi)
		var qr := _runs_of(pi + 1)
		for r: Dictionary in pr:
			var hit := false
			for q: Dictionary in qr:
				hit = hit or _run_match(r, q)
			if not hit:
				_asym += 1
				print("RUNS ASYMMETRIC %s run %d has no matching run on its partner copy" % [_road_label(pi), int(r["i"])])
		for q: Dictionary in qr:
			var hit2 := false
			for r2: Dictionary in pr:
				hit2 = hit2 or _run_match(r2, q)
			if not hit2:
				_asym += 1
				print("RUNS ASYMMETRIC %s run %d is partner-only (not searched)" % [_road_label(pi + 1), int(q["i"])])


# ---------------------------------------------------------------------------
# Part C: the ends and the nearest clear point
# ---------------------------------------------------------------------------

## The ENDS record of point p at pad.
func _end_record(p: Vector2, pad: float, sets: Dictionary) -> Dictionary:
	var nom: RockSet = sets["nom"]
	var hold := nom.holders(p, pad)
	var fn: Callable = sets["fn"]
	var phys_in := not (fn.call(p, p, pad) as Dictionary).is_empty()
	return {"pt": p, "nominal": "inside" if not hold.is_empty() else "clear", "physical": "inside" if phys_in else "clear",
		"inside": not hold.is_empty() or phys_in, "rocks": hold}


func _ends_line(label: String, side: String, rec: Dictionary) -> String:
	var parts := PackedStringArray()
	for m: Dictionary in rec["rocks"]:
		parts.append("(%d,%d) r %d depth %.1f" % [int(m["x"]), int(m["y"]), int(m["r"]), float(m["depth"])])
	return "ENDS %s %s %s nominal %s physical %s rocks %d: %s" % [label, side, _pt(rec["pt"]), rec["nominal"], rec["physical"], (rec["rocks"] as Array).size(), "; ".join(parts)]


## The search offsets (a square grid of NEAR_STEP within NEAR_REACH), nearest first.
func _near_offsets() -> Array:
	if _offsets.is_empty():
		var n := int(NEAR_REACH / NEAR_STEP)
		for ix in range(-n, n + 1):
			for iy in range(-n, n + 1):
				var o := Vector2(float(ix) * NEAR_STEP, float(iy) * NEAR_STEP)
				if o.length() <= NEAR_REACH:
					_offsets.append(o)
		_offsets.sort_custom(func(p: Vector2, q: Vector2) -> bool:
			var lp := p.length_squared()
			var lq := q.length_squared()
			if lp != lq:
				return lp < lq
			if p.y != q.y:
				return p.y < q.y
			return p.x < q.x)
	return _offsets


## The nearest point to `end` (grid NEAR_STEP, within NEAR_REACH) that is clear of
## every padded rock in both sets, jungle ok when `jungle_on`, and whose partner
## copy is too. Returns {"found", "p", "d", "end_reason", "fail_p", "fail_reason"}:
## fail_p is, when none is found, the nearest point that is clear of the rocks
## but fails otherwise (else the end itself).
func _nearest(end: Vector2, pad: float, sets: Dictionary, jungle_on: bool) -> Dictionary:
	var end_reason := _fail_reason(end, pad, sets, jungle_on)
	var res := {"found": false, "p": end, "d": 0.0, "end_reason": end_reason, "fail_p": end, "fail_reason": end_reason}
	var fail_found := false
	for o: Vector2 in _near_offsets():
		var p := end + o
		var r := _fail_reason(p, pad, sets, jungle_on)
		if r == "":
			res["found"] = true
			res["p"] = p
			res["d"] = o.length()
			return res
		if not fail_found and not r.contains("rock") and not r.contains("outside"):
			fail_found = true
			res["fail_p"] = p
			res["fail_reason"] = r
	return res


## The NEAREST line of one search (and the label/side it is for).
func _near_line(label: String, side: String, res: Dictionary, node: Vector2, note: String) -> String:
	if bool(res["found"]):
		var p: Vector2 = res["p"]
		return "NEAREST %s %s %s distance %d from the end, %d from the node, jungle ok; the end itself fails by %s%s" % [
			label, side, _pt(p), roundi(float(res["d"])), roundi(p.distance_to(node)), res["end_reason"], note]
	return "NEAREST %s %s none within %d; nearest failing %s %s%s" % [label, side, int(NEAR_REACH), _pt(res["fail_p"]), res["fail_reason"], note]


func _part_c() -> void:
	for ri: int in _four:
		var pts: PackedVector2Array = _paths[ri]
		_ends[ri] = {}
		for side: String in ["first", "last"]:
			var p := pts[0] if side == "first" else pts[2]
			var rec := _end_record(p, _pad, _sets)
			_ends[ri][side] = rec
			print(_ends_line(_road_label(ri), side, rec))
			if bool(rec["inside"]):
				_ends_inside += 1
	for ri: int in _four:
		var pts: PackedVector2Array = _paths[ri]
		for side: String in ["first", "last"]:
			var rec: Dictionary = _ends[ri][side]
			if not bool(rec["inside"]):
				continue
			var res := _nearest(rec["pt"], _pad, _sets, true)
			_near["%d|%s" % [ri, side]] = res
			if bool(res["found"]):
				_near_found += 1
			print(_near_line(_road_label(ri), side, res, pts[2], ""))
	# A non-partner end that is clear while the partner's matching end is inside:
	# NEAREST around the non-partner end (part D adjusts that end).
	for ri: int in [_four[0], _four[2]]:
		var pts: PackedVector2Array = _paths[ri]
		for side: String in ["first", "last"]:
			var rec: Dictionary = _ends[ri][side]
			var prec: Dictionary = _ends[ri + 1][side]
			if bool(rec["inside"]) or not bool(prec["inside"]):
				continue
			var res := _nearest(rec["pt"], _pad, _sets, true)
			_near["%d|%s" % [ri, side]] = res
			print(_near_line(_road_label(ri), side, res, pts[2], "; searched because the partner copy's end is inside"))


## The end part D uses for side `side` of non-partner path ri: {"pt", "adjusted", "skip"}.
func _eff_end(ri: int, side: String) -> Dictionary:
	var pts: PackedVector2Array = _paths[ri]
	var p := pts[0] if side == "first" else pts[2]
	var key := "%d|%s" % [ri, side]
	if _near.has(key):
		var res: Dictionary = _near[key]
		if bool(res["found"]):
			return {"pt": res["p"], "adjusted": true, "skip": false}
		return {"pt": p, "adjusted": true, "skip": true}
	return {"pt": p, "adjusted": false, "skip": false}


# ---------------------------------------------------------------------------
# Part D: the bends
# ---------------------------------------------------------------------------

## A RockSet of the listed rocks of `rs` only.
func _subset(rs: RockSet, idx: PackedInt32Array) -> RockSet:
	var p := PackedVector2Array()
	var r := PackedFloat32Array()
	for i in idx:
		p.append(rs.pos[i])
		r.append(rs.rad[i])
	return RockSet.new(p, r)


## True when the straight leg a to b clears the physical set.
func _phys_clear(fn: Callable, a: Vector2, b: Vector2, pad: float) -> bool:
	var h: Dictionary = fn.call(a, b, pad)
	return h.is_empty()


## The shortest road of one bend from `first` to `last`: the best grid point V (a
## "via") such that first to V and V to last are clear at `pad` in the physical
## set and then in the nominal set, and so are the same two legs of the partner
## copy when `use_partner`. The grid is `grid` units over the box of the two
## ends grown by BOX_GROW and clipped to the map, scanned row by row from the
## top left. With `jungle_on`, a V that passes the rocks is also tested by the
## jungle test: a V that fails it is "unusable", is kept only as the shortest
## unusable one, and never prunes; only a usable V updates the best so far.
## Stops at `deadline_ms` (Time.get_ticks_msec) and says so.
func _bend_search(first: Vector2, last: Vector2, use_partner: bool, pad: float, sets: Dictionary, grid: int, deadline_ms: int, jungle_on: bool) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var res := {"found": false, "timeout": false, "via": Vector2.ZERO, "length": 0.0, "straight": first.distance_to(last),
		"box_w": 0, "box_h": 0, "points": 0, "rocks": 0, "secs": 0.0,
		"un_found": false, "un_via": Vector2.ZERO, "un_reason": "", "jungle": ""}
	var nom: RockSet = sets["nom"]
	var map_w := MapLayout.W
	var map_h := MapLayout.H
	var x0 := maxf(minf(first.x, last.x) - BOX_GROW, 0.0)
	var x1 := minf(maxf(first.x, last.x) + BOX_GROW, map_w)
	var y0 := maxf(minf(first.y, last.y) - BOX_GROW, 0.0)
	var y1 := minf(maxf(first.y, last.y) + BOX_GROW, map_h)
	var pf := MapLayout.partner(first)
	var pl := MapLayout.partner(last)
	var idx := nom.in_box(x0, y0, x1, y1, pad)
	if use_partner:
		var qx0 := maxf(minf(pf.x, pl.x) - BOX_GROW, 0.0)
		var qx1 := minf(maxf(pf.x, pl.x) + BOX_GROW, map_w)
		var qy0 := maxf(minf(pf.y, pl.y) - BOX_GROW, 0.0)
		var qy1 := minf(maxf(pf.y, pl.y) + BOX_GROW, map_h)
		var seen := {}
		for k in idx:
			seen[k] = true
		for m in nom.in_box(qx0, qy0, qx1, qy1, pad):
			if not seen.has(m):
				idx.append(m)
	var local := _subset(nom, idx)
	var phys_fn: Callable = sets["fn"]
	var nx := int((x1 - x0) / float(grid)) + 1
	var ny := int((y1 - y0) / float(grid)) + 1
	res["box_w"] = roundi(x1 - x0)
	res["box_h"] = roundi(y1 - y0)
	res["points"] = nx * ny
	res["rocks"] = idx.size()
	var best_len := INF
	var best := Vector2.ZERO
	var un_len := INF
	var timed := false
	for iy in ny:
		var vy := y0 + float(iy * grid)
		for ix in nx:
			if Time.get_ticks_msec() > deadline_ms:
				timed = true
				break
			var v := Vector2(x0 + float(ix * grid), vy)
			var total := first.distance_to(v) + v.distance_to(last)
			if total >= best_len:
				continue
			if local.inside(v, pad) >= 0:
				continue
			var pv := MapLayout.partner(v)
			# (1) the physical set: the road's two legs, then the partner's two.
			if not _phys_clear(phys_fn, first, v, pad) or not _phys_clear(phys_fn, v, last, pad):
				continue
			if use_partner and (not _phys_clear(phys_fn, pf, pv, pad) or not _phys_clear(phys_fn, pv, pl, pad)):
				continue
			# (2) the nominal set, only for a V that passed (1).
			if not local.hit(first, v, pad).is_empty() or not local.hit(v, last, pad).is_empty():
				continue
			if use_partner and (not local.hit(pf, pv, pad).is_empty() or not local.hit(pv, pl, pad).is_empty()):
				continue
			if jungle_on:
				var jr := _jungle_both(v, use_partner)
				if jr != "":
					if total < un_len:
						un_len = total
						res["un_found"] = true
						res["un_via"] = v
						res["un_reason"] = jr
					continue
			best_len = total
			best = v
		if timed:
			break
	res["timeout"] = timed
	if best_len < INF:
		res["found"] = true
		res["via"] = best
		res["length"] = best_len
		res["jungle"] = _jungle_both(best, use_partner)
	res["secs"] = float(Time.get_ticks_msec() - t0) / 1000.0
	return res


## The BEND line of one search result.
func _bend_line(label: String, which: String, pad: float, res: Dictionary, grid: int, adjusted: bool) -> String:
	var head := "BEND %s %s pad %s " % [label, which, _n(pad)]
	var via: Vector2 = res["via"]
	if bool(res["timeout"]):
		var s := head + "TIMEOUT at grid %d after %.1f s; best so far " % [grid, float(res["secs"])]
		if bool(res["found"]):
			return s + "%s length %d" % [_pt(via), roundi(float(res["length"]))]
		return s + "none"
	if bool(res["found"]):
		var jw := "jungle ok" if str(res["jungle"]) == "" else "jungle " + str(res["jungle"])
		return head + "via %s length %d straight %d grid %d %s%s" % [_pt(via), roundi(float(res["length"])), roundi(float(res["straight"])), grid, jw, " adjusted ends" if adjusted else ""]
	var s2 := head + "NONE found at grid %d" % grid
	if bool(res["un_found"]):
		s2 += "; shortest unusable %s %s" % [_pt(res["un_via"]), res["un_reason"]]
	return s2 + (" adjusted ends" if adjusted else "")


func _part_d() -> void:
	var grid := maxi(int(Game.opt("bend-grid", 100)), 1)
	_d_budget_ms = int(float(Game.opt("bend-budget-s", 240)) * 1000.0)
	_compare_runs()
	var tasks: Array = []
	for lb: String in ["node h_j3", "node h_j2"]:
		var ri := _road_of(lb)
		tasks.append({"label": lb, "which": "whole", "grp": "whole", "e1": _eff_end(ri, "first"), "e2": _eff_end(ri, "last")})
	for ri: int in [_four[0], _four[2]]:
		for r: Dictionary in _runs_of(ri):
			var e1 := {"pt": r["a"], "adjusted": false, "skip": false} if bool(r["has_a"]) else _eff_end(ri, "first")
			var e2 := {"pt": r["b"], "adjusted": false, "skip": false} if bool(r["has_b"]) else _eff_end(ri, "last")
			tasks.append({"label": _road_label(ri), "which": "run %d" % int(r["i"]), "grp": "runs", "e1": e1, "e2": e2})
	_d_left = 0
	for t: Dictionary in tasks:
		if not bool(t["e1"]["skip"]) and not bool(t["e2"]["skip"]):
			_d_left += 1
	_d_t0 = Time.get_ticks_msec()
	for t: Dictionary in tasks:
		var label: String = t["label"]
		var which: String = t["which"]
		var cnt: Dictionary = _cnt[t["grp"]]
		var e1: Dictionary = t["e1"]
		var e2: Dictionary = t["e2"]
		var rec := {"label": label, "which": which, "result": "skipped", "adjusted": false}
		if bool(e1["skip"]) or bool(e2["skip"]):
			print("BEND %s %s pad %s SKIPPED end inside, no clear point within %d" % [label, which, _n(_pad), int(NEAR_REACH)])
			cnt["skipped"] = int(cnt["skipped"]) + 1
			_bend_recs.append(rec)
			continue
		var adjusted := bool(e1["adjusted"]) or bool(e2["adjusted"])
		var remaining := _d_budget_ms - (Time.get_ticks_msec() - _d_t0)
		var share := maxf(float(remaining), 0.0) / float(maxi(_d_left, 1))
		var res := _bend_search(e1["pt"], e2["pt"], true, _pad, _sets, grid, Time.get_ticks_msec() + int(share), true)
		_d_left -= 1
		print(_bend_line(label, which, _pad, res, grid, adjusted))
		print("INFO bend %s %s box %dx%d points %d rocks %d seconds %.1f" % [label, which, int(res["box_w"]), int(res["box_h"]), int(res["points"]), int(res["rocks"]), float(res["secs"])])
		rec["adjusted"] = adjusted
		rec["e1"] = [roundi((e1["pt"] as Vector2).x), roundi((e1["pt"] as Vector2).y)]
		rec["e2"] = [roundi((e2["pt"] as Vector2).x), roundi((e2["pt"] as Vector2).y)]
		if bool(res["timeout"]):
			rec["result"] = "timeout"
			cnt["timeout"] = int(cnt["timeout"]) + 1
		elif bool(res["found"]):
			rec["result"] = "via"
			rec["via"] = [roundi((res["via"] as Vector2).x), roundi((res["via"] as Vector2).y)]
			rec["length"] = snappedf(float(res["length"]), 0.1)
			rec["straight"] = snappedf(float(res["straight"]), 0.1)
			cnt["adj" if adjusted else "true"] = int(cnt["adj" if adjusted else "true"]) + 1
		else:
			rec["result"] = "none"
			cnt["none"] = int(cnt["none"]) + 1
		if bool(res["un_found"]):
			_unusable_seen += 1
			rec["unusable"] = "%s %s" % [_pt(res["un_via"]), res["un_reason"]]
		_bend_recs.append(rec)
	_d_secs = float(Time.get_ticks_msec() - _d_t0) / 1000.0
	print("INFO bends seconds %.1f of a budget of %.1f" % [_d_secs, float(_d_budget_ms) / 1000.0])


# ---------------------------------------------------------------------------
# Part F: the self-test
# ---------------------------------------------------------------------------

func _part_f() -> void:
	var route: RouteGraph = world.map.route
	var pad := _pad
	var grid := maxi(int(Game.opt("bend-grid", 100)), 1)
	# The first level-3 link of "node h_j3" (the walk's order).
	var j3 := _road_of("node h_j3")
	var la := Vector2.ZERO
	var lb := Vector2.ZERO
	var have_link := false
	for key: Vector2i in _l3:
		var pa: Vector2 = route.pos[key.x]
		var pb: Vector2 = route.pos[key.y]
		var mid := (pa + pb) * 0.5
		var best := -1
		var best_d := INF
		for i in _paths.size():
			var d := Util.dist_to_polyline(mid, _paths[i])
			if d < best_d:
				best_d = d
				best = i
		if best == j3:
			la = pa
			lb = pb
			have_link = true
			break
	if not have_link:
		_selfcheck("F1 a level-3 link of node h_j3 exists", false)
		_selfcheck("F2 a level-3 link of node h_j3 exists", false)
	else:
		var lmid := (la + lb) * 0.5
		var one := _pretend_sets(PackedVector2Array([lmid]), PackedFloat32Array([100.0]))
		var f1 := true
		for kind: String in ["nominal", "physical"]:
			var res := _seg_test(la, lb, pad, kind, one)
			print(_link_line("node h_j3", la, lb, pad, kind, res))
			var rocks: Array = res["rocks"]
			f1 = f1 and bool(res["blocked"]) and not rocks.is_empty() and int(rocks[0]["x"]) == roundi(lmid.x) and int(rocks[0]["y"]) == roundi(lmid.y)
		_selfcheck("F1 link with a rock at its middle is blocked by that rock", f1)
		var none := _pretend_sets(PackedVector2Array(), PackedFloat32Array())
		var f2 := true
		for kind2: String in ["nominal", "physical"]:
			f2 = f2 and not bool(_seg_test(la, lb, pad, kind2, none)["blocked"])
		_selfcheck("F2 link with no rocks is clear", f2)
		# F3: the end at the rock's centre is inside, by 0.95 r + pad; the nearest clear point is at least that far.
		var rec := _end_record(lmid, pad, one)
		print(_ends_line("node h_j3", "first", rec))
		var need := 0.95 * 100.0 + pad
		var holds: Array = rec["rocks"]
		var f3 := bool(rec["inside"]) and not holds.is_empty() and absf(float(holds[0]["depth"]) - need) < 0.05
		var nr := _nearest(lmid, pad, one, false)
		print(_near_line("node h_j3", "first", nr, lmid, ""))
		f3 = f3 and bool(nr["found"]) and float(nr["d"]) >= need - 0.01
		_selfcheck("F3 end at a rock's centre is inside; the nearest clear point lies beyond 0.95 r + pad", f3)
	# F4: one rock at the middle of the road "node h_j3"; a via is found, its legs keep clear, and it is longer than straight.
	var road: PackedVector2Array = _paths[j3]
	var first := road[0]
	var last := road[2]
	var rmid := road[1]
	var need4 := 0.95 * 100.0 + pad
	var rock1 := _pretend_sets(PackedVector2Array([rmid]), PackedFloat32Array([100.0]))
	if first.distance_to(rmid) <= need4 or last.distance_to(rmid) <= need4:
		print("FAIL selftest F4 setup")
		_fails += 1
	else:
		var res4 := _bend_search(first, last, true, pad, rock1, grid, Time.get_ticks_msec() + 60000, false)
		print(_bend_line("node h_j3", "whole", pad, res4, grid, false))
		var f4 := bool(res4["found"]) and not bool(res4["timeout"])
		if f4:
			var via: Vector2 = res4["via"]
			var d1 := Geometry2D.get_closest_point_to_segment(rmid, first, via).distance_to(rmid)
			var d2 := Geometry2D.get_closest_point_to_segment(rmid, via, last).distance_to(rmid)
			var own_len := first.distance_to(via) + via.distance_to(last)
			f4 = d1 >= need4 - 0.01 and d2 >= need4 - 0.01 and own_len > first.distance_to(last)
			print("INFO selftest F4 leg distances %.1f %.1f need %.1f, length %.1f straight %.1f, jungle %s" % [d1, d2, need4, own_len, first.distance_to(last), "ok" if str(res4["jungle"]) == "" else str(res4["jungle"])])
		_selfcheck("F4 one-bend road around one rock (legs clear, longer than straight)", f4)
	# F5: one rock whose padded circle covers the whole box: NONE.
	var big := _pretend_sets(PackedVector2Array([rmid]), PackedFloat32Array([60000.0]))
	var res5 := _bend_search(first, last, true, pad, big, grid, Time.get_ticks_msec() + 60000, false)
	print(_bend_line("node h_j3", "whole", pad, res5, grid, false))
	_selfcheck("F5 no bend when one rock covers the box", not bool(res5["found"]) and not bool(res5["timeout"]))


# ---------------------------------------------------------------------------
# Part G: the result
# ---------------------------------------------------------------------------

func _rocks_json(rocks: Array) -> Array:
	var out: Array = []
	for m: Dictionary in rocks:
		out.append([int(m["x"]), int(m["y"]), int(m["r"]), snappedf(float(m["t"]) if m.has("t") else float(m.get("depth", 0.0)), 0.01)])
	return out


func _part_g(selftest: bool) -> void:
	if selftest:
		print("RESULT route_capital_probe %d failures; selftest" % _fails)
		return
	if not _roads_ok:
		print("RESULT route_capital_probe %d failures; setup failed" % _fails)
		print("ROUTE_JSON ", JSON.stringify({"failures": _fails, "paths": _paths.size(), "names": _names.size(), "level3": _l3.size()}))
		return
	var w: Dictionary = _cnt["whole"]
	var r: Dictionary = _cnt["runs"]
	print(("RESULT route_capital_probe %d failures; pad %s (raw %s); level3 links %d blocked physical %d at pad, %d at raw; compare_2a %s; runs %d; "
		+ "ends inside %d of 8, nearest found %d; bends whole found true-ends %d found adjusted-ends %d none %d timeout %d skipped %d; "
		+ "runs found true-ends %d found adjusted-ends %d none %d timeout %d; runs asymmetric %d; unusable seen %d") % [
		_fails, _n(_pad), _n(_cap), _l3.size(), int(_blk["phys_pad"]), int(_blk["phys_cap"]), _compare, _runs.size(),
		_ends_inside, _near_found, int(w["true"]), int(w["adj"]), int(w["none"]), int(w["timeout"]), int(w["skipped"]),
		int(r["true"]), int(r["adj"]), int(r["none"]), int(r["timeout"]), _asym, _unusable_seen])
	var links: Array = []
	for L: Dictionary in _links:
		var tests: Array = []
		for t: Dictionary in L["tests"]:
			tests.append({"pad": t["pad"], "set": t["set"], "blocked": t["blocked"], "rocks": _rocks_json(t["rocks"])})
		links.append({"road": L["label"], "a": [roundi((L["a"] as Vector2).x), roundi((L["a"] as Vector2).y)],
			"b": [roundi((L["b"] as Vector2).x), roundi((L["b"] as Vector2).y)], "dist": roundi(float(L["dist"])), "tests": tests})
	var runs: Array = []
	for q: Dictionary in _runs:
		runs.append({"road": _road_label(int(q["road"])), "i": q["i"], "links": q["k"],
			"from": [roundi((q["a"] as Vector2).x), roundi((q["a"] as Vector2).y)] if bool(q["has_a"]) else "end",
			"to": [roundi((q["b"] as Vector2).x), roundi((q["b"] as Vector2).y)] if bool(q["has_b"]) else "end"})
	var ends: Array = []
	for ri: int in _four:
		for side: String in ["first", "last"]:
			var e: Dictionary = _ends[ri][side]
			ends.append({"road": _road_label(ri), "side": side, "pt": [roundi((e["pt"] as Vector2).x), roundi((e["pt"] as Vector2).y)],
				"nominal": e["nominal"], "physical": e["physical"], "rocks": _rocks_json(e["rocks"])})
	var nears: Array = []
	for key: String in _near:
		var nr: Dictionary = _near[key]
		var parts := key.split("|")
		nears.append({"road": _road_label(int(parts[0])), "side": parts[1], "found": nr["found"],
			"p": [roundi((nr["p"] as Vector2).x), roundi((nr["p"] as Vector2).y)], "d": snappedf(float(nr["d"]), 0.1),
			"end_reason": nr["end_reason"], "fail_reason": nr["fail_reason"]})
	var j := {
		"failures": _fails,
		"pads": {"capital_raw": _cap, "capital": _pad, "margin": RouteGraph.ENTRY_MARGIN},
		"links": links, "runs": runs, "ends": ends, "nearest": nears, "bends": _bend_recs, "bend_seconds": _d_secs,
		"counts": {"level3": _l3.size(), "blocked": _blk, "compare_2a": _compare, "asymmetric": _asym, "unusable_seen": _unusable_seen, "bends": _cnt},
	}
	print("ROUTE_JSON ", JSON.stringify(j))

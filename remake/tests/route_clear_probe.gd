extends Node
## WHAT THIS IS: the road-clearance probe for the new map (the trace map). It
## holds every jungle road and every route link of the map against the rocks
## with a ship's real clearance, and prints exactly which rock blocks which
## road, whether a clear one-bend road exists around it, and whether the road
## from entrance e_13 to ore node h_j1 is clear. Nothing in play changes: it is
## a measuring tool, and the numbers it prints are what the next routing step
## (the fix for the blocked roads) is designed from. A blocked road is DATA
## here, printed as a BLOCKED line, not a failure. The only FAIL lines are
## setup and self-test failures.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs
## every part once, prints, and quits. The parts, in the order they run:
##   A  setup: the road labels, the guard (is this the new map's set of roads?),
##      the three clearance pads
##   B  roads: each of the 12 jungle roads (node roads and camp roads, each with
##      its partner copy), each of its two segments, each pad, against both rock
##      sets, plus where each road's two ends lie
##   D  the e_13 road: the straight road from entrance e_13's inside point to
##      node h_j1 (and its partner copy), tested like part B
##   E  links: every link of the route graph, with the pad of its kind
##   C  bends: for each blocked road, the shortest road of one bend (two
##      straight legs) that is clear for the road and its partner copy, found
##      on a grid inside a time budget
##   G  the RESULT line and one ROUTE_JSON line
##   H  (only with --via2) the two-via bends of node h_j1: the shortest roads of two via points
##      that clear every rock, pebble, lane and keep-clear circle (VIA2 lines), the road the
##      map has checked the same way (VIA2 BUILT lines), and with --via2-ore the ore rocks in the way
## (D and E run before C so that C's time budget cannot starve them.) A self-test
## mode (--self-test) replaces B to E with six checks against one pretend rock.
## Pads: strike = the biggest strike craft radius plus the route graph's entry
## margin, corvette = the smallest corvette radius plus the margin, capital =
## the biggest capital ship radius plus the margin (used only for the roads to
## h_j2 and h_j3 and their copies, where capital ships may fly). The radii are
## read from the ship table at run time. Two rock sets are used: "nominal" is
## the map's own rock list at 95 percent of each radius (what a build-time test
## must use), "physical" is the field in the running match (the asteroid
## segment test).
## Options: --bend-grid=<units> (default 100), --bend-budget-s=<seconds>
## (default 240), --self-test, and --via2 (part H) with --via2-grid=<units> (default 100),
## --via2-margin=<units> (default 10), --via2-budget-s=<seconds> (default 300) and --via2-ore.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --map=trace --test=route_clear_probe
## It needs no match time. Without --map=trace it prints one FAIL line (the
## standard map's roads are not the new map's) and stops.
##
## HOW TO READ THE OUTPUT: "INFO" lines (counts, pads, seconds), then
## "ROAD <label> seg <n> pad <p> <nominal|physical> CLEAR" or "... BLOCKED rock
## <index> at (x,y) r <radius> t <how far along the segment>", "ENDS" lines
## (is a road's first or last point inside a rock), "LINK" lines (blocked route
## links, at most 60 per rock set), "BEND" lines (the one-bend road found, with
## its length against the straight length, how far it lies from each lane's
## edge, and whether it stays in the jungle: "jungle ok", or "jungle unusable
## ..." when its via point lies inside a lane or a keep-clear circle; NONE found
## and TIMEOUT lines too), then "RESULT route_clear_probe <failures> failures;
## ..." with the counts and last "ROUTE_JSON {...}". A TIMEOUT's "best so far"
## favours the top of the search box, because the grid is scanned row by row
## from the top left. A NONE or TIMEOUT at grid 100 is not proof that no
## one-bend road exists: a finer grid (--bend-grid=50) and a bigger budget can
## be tried.
##
## WHO USES IT: main.gd loads it for --test=route_clear_probe (it adds the node
## after the World and calls setup()). It is run by hand when the routing of the
## new map is worked on; it is in no check list.

const Choke := preload("res://tests/lib/map_check_choke.gd")

## How far (world units) the bend search's box reaches beyond the road on every side.
const BOX_GROW := 1500.0
## Part E's own time budget (seconds), so that RESULT is always reached.
const LINKS_BUDGET_S := 120.0
## At most this many blocked links are printed per rock set.
const LINK_LINES_MAX := 60
## The most points a road may have on the new map: the gate's inside point, one to three via
## points (a node's "via", see MapPlan) and the node's centre.
const ROAD_POINTS_MAX := 5
## Part H: the node whose road it bends.
const VIA2_NODE := "h_j1"
## Part H: the gap (world units) from a road to a pebble's edge that pebble_check's rule R5 demands.
const VIA2_PEBBLE_GAP := 280.0
## Part H: how many of the shortest bends it prints.
const VIA2_KEEP := 8
## Part H: the road lengths it tries in turn, as multiples of the straight road's length.
const VIA2_CAPS := [1.15, 1.3, 1.45, 1.6, 1.8, 2.2, 3.0]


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


## The running match (set by setup()).
var world: World
## True once the probe has run (it runs once).
var _done := false
## The number of FAIL lines (setup and self-test only).
var _fails := 0
## The plan the map was built from (MapLayout's _plan).
var _plan: Variant = null
## The six road labels ("node <id>" per gated node, then "camp <id>").
var _names: Array = []
## world.map.jungle_paths (12 roads on the new map).
var _paths: Array = []
## True once part A's guard passed (the roads are the new map's 12, and the labels fit them).
var _roads_ok := false
## Pad name -> pad (world units): "strike", "corvette", "capital".
var _pads := {}
## The map's own rocks, as a RockSet.
var _nom: RockSet
## The physical rock set: {"fn": Callable(a, b, pad) -> {"index","t"} or {}, "pos", "rad"}.
var _phys := {}
## "label|pad|set" -> true when blocked (false when clear), for every road tested.
var _res := {}
## Every BLOCKED road record.
var _blocked_recs: Array = []
## Every ENDS record.
var _ends_recs: Array = []
## Every BEND record.
var _bend_recs: Array = []
## Roads with any segment blocked at pad 0 (N06's test).
var _pad0 := 0
## True once part D ran; its two roads (points) and whether the partner is closed.
var _e13_ran := false
var _e13_closed := false
var _e13_pts: Array = []
## Part C's counts.
var _bends := {"found": 0, "none": 0, "timeout": 0, "clear": 0, "of": 0}
## Part E's counts.
var _link_blocked := {"nominal": 0, "physical": 0}
var _links_checked := 0
var _links_total := 0
var _links_timeout := false
var _links_secs := 0.0
var _part_c_secs := 0.0
## Part H's pebbles: the centres and radii of the pebbles near the search box (and near its
## partner's box).
var _peb_pos := PackedVector2Array()
var _peb_r := PackedFloat32Array()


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
		_part_f(ok)
	elif ok and bool(Game.opt("via2", false)):
		_part_h()
	elif ok:
		_part_b()
		_part_d()
		_part_e()
		_part_c()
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


## The label of road i of the 12: its pair's label, with " (partner)" on the odd one.
func _road_label(i: int) -> String:
	return str(_names[i >> 1]) + (" (partner)" if i % 2 == 1 else "")


## The pads a road is tested at: strike and corvette, and capital too for the
## roads to h_j2 and h_j3 and their partner copies.
func _pads_for(label: String) -> Array:
	var out: Array = [["strike", _pads["strike"]], ["corvette", _pads["corvette"]]]
	if label.begins_with("node h_j2") or label.begins_with("node h_j3"):
		out.append(["capital", _pads["capital"]])
	return out


## True when the road `label` (or, with partners, its partner copy) is BLOCKED at pad `pad_name` in either rock set.
func _pair_blocked(label: String, pad_name: String, with_partner: bool) -> bool:
	var labels: Array = [label]
	if with_partner:
		labels.append(label + " (partner)")
	for lb: String in labels:
		for kind: String in ["nominal", "physical"]:
			if _res.get("%s|%s|%s" % [lb, pad_name, kind], false):
				return true
	return false


## How many of the 12 roads are blocked at the pad in the rock set.
func _road_count(pad_name: String, kind: String) -> int:
	var n := 0
	if not _roads_ok:
		return n
	for i in _paths.size():
		if _res.get("%s|%s|%s" % [_road_label(i), pad_name, kind], false):
			n += 1
	return n


# ---------------------------------------------------------------------------
# Part A: setup
# ---------------------------------------------------------------------------

## Build the labels, check that this is the new map's set of roads, make the
## pads. Returns false (after a FAIL line) when it is not.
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
		var camp4 := Game.variant("camp4")
		if camp4 != "" and camp4 != "off":
			for cx: Dictionary in MapLayout.CAMPS_EXTRA:
				_names.append("camp " + str(cx["id"]))
		print("INFO camp4 variant [%s]" % camp4)
	_paths = world.map.jungle_paths
	var labels_n := _names.size()
	print("INFO paths %d labels %d" % [_paths.size(), labels_n])
	var bad := _plan == null or _paths.size() == 0 or _paths.size() != 2 * labels_n
	if not bad:
		for p in _paths:
			var pl: PackedVector2Array = p
			if pl.size() < 3 or pl.size() > ROAD_POINTS_MAX:
				bad = true
	if bad:
		print("FAIL setup not the new map's roads: %d paths, want %d" % [_paths.size(), 2 * labels_n])
		_fails += 1
		return false
	_roads_ok = true
	var radii := Choke.ship_radii()
	var margin := RouteGraph.ENTRY_MARGIN
	var strike: float = radii["strike"]
	var corvette: float = radii["corvette"]
	var cap_r := 0.0
	var corvette_max := 0.0
	for id: String in Ships.HULLS:
		var d: Dictionary = Ships.HULLS[id]
		if int(d["size"]) == Rules.SIZE_CAPITAL:
			cap_r = maxf(cap_r, float(d["radius"]))
		elif int(d["size"]) == Rules.SIZE_MEDIUM:
			corvette_max = maxf(corvette_max, float(d["radius"]))
	_pads = {"strike": strike + margin, "corvette": corvette + margin, "capital": cap_r + margin, "corvette_max": corvette_max}
	print("INFO pads strike %s corvette %s capital %s corvette_max %s" % [_n(_pads["strike"]), _n(_pads["corvette"]), _n(_pads["capital"]), _n(corvette_max)])
	var ids: Array = _plan.entrance_ids
	print("INFO entrances e_13 %d e_14 %d e_11 %d" % [ids.find("e_13"), ids.find("e_14"), ids.find("e_11")])
	# The rock sets: the map's own list (nominal) and the field in the match (physical).
	_nom = RockSet.new(world.map.rock_pos, world.map.rock_r)
	_phys = {"fn": Callable(world.asteroids, "segment_hit"), "pos": world.asteroids.pos, "rad": world.asteroids.rad}
	print("INFO rocks nominal %d physical %d" % [_nom.pos.size(), world.asteroids.pos.size()])
	return true


# ---------------------------------------------------------------------------
# Part B: the 12 roads
# ---------------------------------------------------------------------------

## One test of one segment a to b at one pad in one rock set ("nominal" with
## the RockSet `nom`, "physical" with `phys`). Returns the record.
func _seg_record(label: String, seg: int, pad_name: String, pad: float, a: Vector2, b: Vector2, kind: String, nom: RockSet, phys: Dictionary) -> Dictionary:
	var rec := {"label": label, "seg": seg, "pad": pad_name, "set": kind, "blocked": false, "rock": -1, "x": 0, "y": 0, "r": 0.0, "t": 0.0}
	var h: Dictionary
	var rp: PackedVector2Array
	var rr: PackedFloat32Array
	if kind == "nominal":
		h = nom.hit(a, b, pad)
		rp = nom.pos
		rr = nom.rad
	else:
		var fn: Callable = phys["fn"]
		h = fn.call(a, b, pad)
		rp = phys["pos"]
		rr = phys["rad"]
	if not h.is_empty():
		var i: int = h["index"]
		rec["blocked"] = true
		rec["rock"] = i
		rec["x"] = roundi(rp[i].x)
		rec["y"] = roundi(rp[i].y)
		rec["r"] = snappedf(rr[i], 0.1)
		rec["t"] = float(h["t"])
	return rec


## Part B for one road: the records of every segment, pad and rock set, in the
## order they print (segment, then pad, then rock set). `pad_list` is
## [[name, pad], ...].
func _road_records(label: String, pts: PackedVector2Array, pad_list: Array, nom: RockSet, phys: Dictionary) -> Array:
	var out: Array = []
	for s in pts.size() - 1:
		for pe: Array in pad_list:
			var pad_name: String = pe[0]
			var pad: float = pe[1]
			for kind: String in ["nominal", "physical"]:
				out.append(_seg_record(label, s + 1, pad_name, pad, pts[s], pts[s + 1], kind, nom, phys))
	return out


## The printed line of a road record.
func _road_line(rec: Dictionary) -> String:
	var head := "ROAD %s seg %d pad %s %s " % [rec["label"], rec["seg"], rec["pad"], rec["set"]]
	if not rec["blocked"]:
		return head + "CLEAR"
	return head + "BLOCKED rock %d at (%d,%d) r %s t %.2f" % [rec["rock"], rec["x"], rec["y"], _n(float(rec["r"])), float(rec["t"])]


## The ENDS record of a road at a pad: is its first or last point inside a
## nominal rock (at 95 percent of its radius plus pad)? A road whose end is
## inside a rock can have no bend.
func _ends_record(label: String, first: Vector2, last: Vector2, pad_name: String, pad: float, nom: RockSet) -> Dictionary:
	return {"label": label, "pad": pad_name,
		"first": "inside" if nom.inside(first, pad) >= 0 else "clear",
		"last": "inside" if nom.inside(last, pad) >= 0 else "clear"}


## Run the records of one road, print them, keep the results.
func _run_road(label: String, pts: PackedVector2Array, pad_list: Array) -> void:
	for rec: Dictionary in _road_records(label, pts, pad_list, _nom, _phys):
		print(_road_line(rec))
		var key := "%s|%s|%s" % [label, rec["pad"], rec["set"]]
		if rec["blocked"]:
			_res[key] = true
			_blocked_recs.append(rec)
		elif not _res.has(key):
			_res[key] = false
	for pe: Array in pad_list:
		var er := _ends_record(label, pts[0], pts[pts.size() - 1], pe[0], pe[1], _nom)
		_ends_recs.append(er)
		print("ENDS %s pad %s first %s last %s" % [label, er["pad"], er["first"], er["last"]])


## Test the 12 roads, then count the ones N06 (pad 0) calls blocked.
func _part_b() -> void:
	for i in _paths.size():
		var pts: PackedVector2Array = _paths[i]
		var label := _road_label(i)
		_run_road(label, pts, _pads_for(label))
	var n0 := 0
	for p in _paths:
		var pl: PackedVector2Array = p
		var bl := false
		for s in pl.size() - 1:
			if world.asteroids.segment_blocked(pl[s], pl[s + 1]):
				bl = true
		if bl:
			n0 += 1
	_pad0 = n0
	print("INFO pad0 blocked roads %d of %d" % [n0, _paths.size()])


# ---------------------------------------------------------------------------
# Part D: the e_13 road
# ---------------------------------------------------------------------------

## The road "e_13 to h_j1" (one straight segment from the entrance's inside
## point to the node) and its partner copy, tested like part B. These two roads
## are never counted among the 12.
func _part_d() -> void:
	var ids: Array = _plan.entrance_ids
	var idx: int = ids.find("e_13")
	var h1 := Vector2.ZERO
	var found := false
	for nd: Dictionary in MapLayout.NODES:
		if str(nd["id"]) == "h_j1":
			h1 = nd["pos"]
			found = true
	if idx < 0 or idx >= MapLayout.ENTRANCES.size() or not found:
		print("FAIL setup e_13 or h_j1 not found in the plan")
		_fails += 1
		return
	var ent: Dictionary = MapLayout.ENTRANCES[idx]
	var first: Vector2 = ent["inside"]
	_e13_closed = bool(ent.get("partner_closed", false))
	var pa := PackedVector2Array([first, h1])
	var pb := PackedVector2Array([MapLayout.partner(first), MapLayout.partner(h1)])
	_e13_pts = [pa, pb]
	var base_pads: Array = [["strike", _pads["strike"]], ["corvette", _pads["corvette"]]]
	if _e13_closed:
		print("INFO e_13 partner closed")
	_run_road("e_13 to h_j1", pa, base_pads)
	if not _e13_closed:
		_run_road("e_13 to h_j1 (partner)", pb, base_pads)
	_e13_ran = true


## True when the e_13 road (or its partner, when open) is blocked at the pad in the rock set.
func _e13_blocked(pad_name: String, kind: String) -> bool:
	if not _e13_ran:
		return false
	if _res.get("e_13 to h_j1|%s|%s" % [pad_name, kind], false):
		return true
	return (not _e13_closed) and bool(_res.get("e_13 to h_j1 (partner)|%s|%s" % [pad_name, kind], false))


# ---------------------------------------------------------------------------
# Part E: the route links
# ---------------------------------------------------------------------------

## Part E for one link a to b: the records of both rock sets.
func _link_records(a: Vector2, b: Vector2, small: bool, pad: float, nom: RockSet, phys: Dictionary) -> Array:
	var out: Array = []
	for kind: String in ["nominal", "physical"]:
		var rec := _seg_record("link", 1, "small" if small else "open", pad, a, b, kind, nom, phys)
		rec["a"] = a
		rec["b"] = b
		rec["small"] = small
		out.append(rec)
	return out


## The printed line of a blocked link record.
func _link_line(rec: Dictionary) -> String:
	var a: Vector2 = rec["a"]
	var b: Vector2 = rec["b"]
	return "LINK %s to %s %s %s BLOCKED rock %d at (%d,%d)" % [_pt(a), _pt(b), "small" if rec["small"] else "open", rec["set"], rec["rock"], rec["x"], rec["y"]]


## Every route link once (b >= a, as the map check's link row does), small-only
## links at the strike pad and the others at the corvette pad, in both rock sets.
func _part_e() -> void:
	var route: RouteGraph = world.map.route
	var t0 := Time.get_ticks_msec()
	var budget_ms := int(LINKS_BUDGET_S * 1000.0)
	for a in route.adj.size():
		for e: Array in route.adj[a]:
			var b0: int = e[0]
			if b0 >= a:
				_links_total += 1
	var printed := {"nominal": 0, "physical": 0}
	var cut := {"nominal": 0, "physical": 0}
	for a in route.adj.size():
		if _links_timeout:
			break
		for e: Array in route.adj[a]:
			var b: int = e[0]
			if b < a:
				continue
			if Time.get_ticks_msec() - t0 > budget_ms:
				_links_timeout = true
				break
			var small := bool(e[1])
			var pad: float = _pads["strike"] if small else _pads["corvette"]
			_links_checked += 1
			for rec: Dictionary in _link_records(route.pos[a], route.pos[b], small, pad, _nom, _phys):
				if not rec["blocked"]:
					continue
				var kind: String = rec["set"]
				_link_blocked[kind] = int(_link_blocked[kind]) + 1
				if int(printed[kind]) < LINK_LINES_MAX:
					print(_link_line(rec))
					printed[kind] = int(printed[kind]) + 1
				else:
					cut[kind] = int(cut[kind]) + 1
	_links_secs = float(Time.get_ticks_msec() - t0) / 1000.0
	for kind: String in ["nominal", "physical"]:
		if int(cut[kind]) > 0:
			print("INFO links: %d more blocked links not printed (%s)" % [int(cut[kind]), kind])
	if _links_timeout:
		print("LINKS TIMEOUT after %.1f s; %d of %d links checked" % [_links_secs, _links_checked, _links_total])
	print("INFO links seconds %.1f (checked %d of %d; blocked nominal %d physical %d)" % [_links_secs, _links_checked, _links_total, int(_link_blocked["nominal"]), int(_link_blocked["physical"])])


# ---------------------------------------------------------------------------
# Part C: the bends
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


## The shortest road of one bend from `first` to `last`: the best grid point V
## (a "via") such that first to V and V to last are clear at `pad` in the
## physical set and then in the nominal set, and so are the same two legs of the
## partner copy when `use_partner`. The grid is `grid` world units, over the
## road's bounding box grown by 1500 and clipped to the map, scanned row by row
## from the top left; a V longer than the best so far is skipped without a test
## (that never changes the answer: the shortest wins, the first found on a tie).
## Stops at `deadline_ms` (Time.get_ticks_msec) and says so. Returns {"found",
## "timeout", "via", "length", "straight", "box_w", "box_h", "points", "tested",
## "rocks", "secs"}.
func _bend_search(first: Vector2, last: Vector2, use_partner: bool, pad: float, nom: RockSet, phys: Dictionary, grid: int, deadline_ms: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var res := {"found": false, "timeout": false, "via": Vector2.ZERO, "length": 0.0, "straight": first.distance_to(last),
		"box_w": 0, "box_h": 0, "points": 0, "tested": 0, "rocks": 0, "secs": 0.0}
	var map_w := MapLayout.W
	var map_h := MapLayout.H
	var x0 := maxf(minf(first.x, last.x) - BOX_GROW, 0.0)
	var x1 := minf(maxf(first.x, last.x) + BOX_GROW, map_w)
	var y0 := maxf(minf(first.y, last.y) - BOX_GROW, 0.0)
	var y1 := minf(maxf(first.y, last.y) + BOX_GROW, map_h)
	var pf := MapLayout.partner(first)
	var pl := MapLayout.partner(last)
	# The rock prefilter: the nominal rocks that can touch the box (and the partner's box).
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
	var phys_fn: Callable = phys["fn"]
	var nx := int((x1 - x0) / float(grid)) + 1
	var ny := int((y1 - y0) / float(grid)) + 1
	res["box_w"] = roundi(x1 - x0)
	res["box_h"] = roundi(y1 - y0)
	res["points"] = nx * ny
	res["rocks"] = idx.size()
	var best_len := INF
	var best := Vector2.ZERO
	var tested := 0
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
			tested += 1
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
			best_len = total
			best = v
		if timed:
			break
	res["timeout"] = timed
	res["tested"] = tested
	if best_len < INF:
		res["found"] = true
		res["via"] = best
		res["length"] = best_len
	res["secs"] = float(Time.get_ticks_msec() - t0) / 1000.0
	return res


## Does the via point stay in the jungle? It is "unusable" when it lies inside
## a lane (its distance to a lane's polyline is below the lane's half-width) or
## inside a keep-clear circle. Returns {"verdict": "ok" or "unusable lane <id>"
## or "unusable keep-clear <index>", "lanes": "<id> <distance minus half-width> ..."}.
func _jungle(via: Vector2) -> Dictionary:
	var parts := PackedStringArray()
	var verdict := "ok"
	for id: String in MapLayout.LANE_ORDER:
		var l: Dictionary = MapLayout.LANES[id]
		var d: float = Util.dist_to_polyline(via, PackedVector2Array(l["points"])) - float(l["half"])
		parts.append("%s %d" % [id, roundi(d)])
		if d < 0.0 and verdict == "ok":
			verdict = "unusable lane " + id
	if verdict == "ok":
		for k in MapLayout.KEEP_CLEAR.size():
			var kc: Dictionary = MapLayout.KEEP_CLEAR[k]
			var kpos: Vector2 = kc["pos"]
			if via.distance_to(kpos) < float(kc["r"]):
				verdict = "unusable keep-clear %d" % k
				break
	return {"verdict": verdict, "lanes": " ".join(parts)}


## The BEND line of one search result (and its record, appended to _bend_recs).
func _bend_line(label: String, pad_name: String, res: Dictionary, grid: int) -> String:
	var rec := {"label": label, "pad": pad_name, "result": "none", "via_x": 0, "via_y": 0, "length": 0.0,
		"straight": snappedf(float(res["straight"]), 0.1), "jungle": "n/a", "lanes": ""}
	var line := "BEND %s pad %s " % [label, pad_name]
	var via: Vector2 = res["via"]
	if bool(res["timeout"]):
		rec["result"] = "timeout"
		line += "TIMEOUT at grid %d after %.1f s; best so far " % [grid, float(res["secs"])]
		if bool(res["found"]):
			rec["via_x"] = roundi(via.x)
			rec["via_y"] = roundi(via.y)
			rec["length"] = snappedf(float(res["length"]), 0.1)
			line += "%s length %d" % [_pt(via), roundi(float(res["length"]))]
		else:
			line += "none"
		line += " jungle n/a"
	elif bool(res["found"]):
		var j := _jungle(via)
		rec["result"] = "via"
		rec["via_x"] = roundi(via.x)
		rec["via_y"] = roundi(via.y)
		rec["length"] = snappedf(float(res["length"]), 0.1)
		rec["lanes"] = j["lanes"]
		rec["jungle"] = "ok" if j["verdict"] == "ok" else "unusable"
		line += "via %s length %d straight %d grid %d lanes %s jungle %s" % [_pt(via), roundi(float(res["length"])), roundi(float(res["straight"])), grid, j["lanes"], j["verdict"]]
	else:
		line += "NONE found at grid %d jungle n/a" % grid
	_bend_recs.append(rec)
	return line


## The searches part C will run, in order: e_13's (at each pad it is blocked
## at), the h_j3 road at the capital pad (always), the h_j2 road at the capital
## pad (only if blocked there), then each of the 6 roads at each pad it (or its
## partner copy) is blocked at. Each is {"label", "pad_name", "pad", "first",
## "last", "partner", "clear"}.
func _bend_tasks() -> Array:
	var tasks: Array = []
	if _e13_ran:
		var pa: PackedVector2Array = _e13_pts[0]
		for pn: String in ["strike", "corvette"]:
			if _e13_blocked(pn, "nominal") or _e13_blocked(pn, "physical"):
				tasks.append({"label": "e_13 to h_j1", "pad_name": pn, "pad": _pads[pn], "first": pa[0], "last": pa[pa.size() - 1],
					"partner": not _e13_closed, "clear": false})
	for lb: String in ["node h_j3", "node h_j2"]:
		var k := _names.find(lb)
		if k < 0:
			continue
		var blocked := _pair_blocked(lb, "capital", true)
		if lb == "node h_j3" or blocked:
			var pts: PackedVector2Array = _paths[2 * k]
			tasks.append({"label": lb, "pad_name": "capital", "pad": _pads["capital"], "first": pts[0], "last": pts[pts.size() - 1],
				"partner": true, "clear": not blocked})
	for k in _names.size():
		var pts2: PackedVector2Array = _paths[2 * k]
		for pn2: String in ["strike", "corvette"]:
			if _pair_blocked(str(_names[k]), pn2, true):
				tasks.append({"label": str(_names[k]), "pad_name": pn2, "pad": _pads[pn2], "first": pts2[0], "last": pts2[pts2.size() - 1],
					"partner": true, "clear": false})
	return tasks


## Part C: the bend searches, inside one time budget.
func _part_c() -> void:
	var grid := maxi(int(Game.opt("bend-grid", 100)), 1)
	var budget_ms := int(float(Game.opt("bend-budget-s", 240)) * 1000.0)
	var tasks := _bend_tasks()
	_bends["of"] = tasks.size()
	var c0 := Time.get_ticks_msec()
	var left := tasks.size()
	for t: Dictionary in tasks:
		var label: String = t["label"]
		var pad_name: String = t["pad_name"]
		if bool(t["clear"]):
			_bends["clear"] = int(_bends["clear"]) + 1
			_bend_recs.append({"label": label, "pad": pad_name, "result": "clear", "via_x": 0, "via_y": 0, "length": 0.0, "straight": 0.0, "jungle": "n/a", "lanes": ""})
			print("BEND %s pad %s clear, no bend needed at grid %d jungle n/a" % [label, pad_name, grid])
			left -= 1
			continue
		# Its share of the budget: what is left over the searches left.
		var remaining := budget_ms - (Time.get_ticks_msec() - c0)
		var share := maxf(float(remaining), 0.0) / float(left)
		var deadline := Time.get_ticks_msec() + int(share)
		var first: Vector2 = t["first"]
		var last: Vector2 = t["last"]
		var res := _bend_search(first, last, bool(t["partner"]), float(t["pad"]), _nom, _phys, grid, deadline)
		print(_bend_line(label, pad_name, res, grid))
		print("INFO bend %s pad %s box %dx%d points %d rocks %d seconds %.1f" % [label, pad_name, int(res["box_w"]), int(res["box_h"]), int(res["points"]), int(res["rocks"]), float(res["secs"])])
		if bool(res["timeout"]):
			_bends["timeout"] = int(_bends["timeout"]) + 1
		elif bool(res["found"]):
			_bends["found"] = int(_bends["found"]) + 1
		else:
			_bends["none"] = int(_bends["none"]) + 1
		left -= 1
	_part_c_secs = float(Time.get_ticks_msec() - c0) / 1000.0
	print("INFO bends seconds %.1f of a budget of %.1f" % [_part_c_secs, float(budget_ms) / 1000.0])


# ---------------------------------------------------------------------------
# Part H: the two-via bends of node h_j1 (only with --via2)
# ---------------------------------------------------------------------------

## Part H asks one question of the built map: which roads of two via points (three straight
## legs) lead from the inside point of the gate of node VIA2_NODE to the node's centre and are
## clear, for the road and for its half-turn partner copy, of every rock at the largest
## corvette's pad plus a margin (the nominal rock list and the physical field; with --via2-ore
## the node's own ore rocks are left out of both), of every pebble by rule R5's gap plus the
## margin, and of every lane corridor and keep-clear circle (the node's own circle aside). It
## prints the shortest ones as "VIA2 <rank> via (x,y) then (x,y) length ..." lines, the road
## the map has as "VIA2 BUILT ..." lines, and ends with "VIA2 DONE ...". When it finds none it
## prints the best single-via bends with the pebbles they break ("VIA1 ..." lines). The grid,
## the margin and the time are options: --via2-grid=<units> (default 100), --via2-margin=<units>
## (default 10), --via2-budget-s=<seconds> (default 300).


## The rocks of the nominal set that can touch the search box `box` or its partner's `pbox` at
## `pad`, as a RockSet. With `ore_free` the ore rocks of the node (and of its partner copy)
## are left out.
func _via2_local(box: Rect2, pbox: Rect2, pad: float, ore_free: bool, node: Vector2) -> RockSet:
	var idx := _nom.in_box(box.position.x, box.position.y, box.end.x, box.end.y, pad)
	var seen := {}
	for k in idx:
		seen[k] = true
	for m in _nom.in_box(pbox.position.x, pbox.position.y, pbox.end.x, pbox.end.y, pad):
		if not seen.has(m):
			idx.append(m)
	if ore_free:
		var kept := PackedInt32Array()
		var pnode := MapLayout.partner(node)
		for k in idx:
			var near_node: bool = _nom.pos[k].distance_to(node) <= MapLayout.NODE_RADIUS or _nom.pos[k].distance_to(pnode) <= MapLayout.NODE_RADIUS
			if world.map.rock_node[k] == 1 and near_node:
				continue
			kept.append(k)
		idx = kept
	return _subset(_nom, idx)


## Fill the pebble list: every pebble of the field (the rocks from pebble_from on) that lies in
## `box` or in `pbox`.
func _via2_pebbles(box: Rect2, pbox: Rect2) -> void:
	_peb_pos = PackedVector2Array()
	_peb_r = PackedFloat32Array()
	if world.asteroids.pebble_from < 0:
		return
	for i in range(world.asteroids.pebble_from, world.asteroids.pos.size()):
		var p: Vector2 = world.asteroids.pos[i]
		if box.has_point(p) or pbox.has_point(p):
			_peb_pos.append(p)
			_peb_r.append(world.asteroids.rad[i])


## True when the straight leg a to b, and the same leg of the partner copy, has no rock in the
## way of a ship of radius `pad`: in the nominal set `local` and, unless `ore_free`, in the
## physical field.
func _via2_rocks_ok(a: Vector2, b: Vector2, pad: float, local: RockSet, ore_free: bool) -> bool:
	var pa := MapLayout.partner(a)
	var pb := MapLayout.partner(b)
	if not local.hit(a, b, pad).is_empty() or not local.hit(pa, pb, pad).is_empty():
		return false
	if ore_free:
		return true
	var fn: Callable = _phys["fn"]
	return _phys_clear(fn, a, b, pad) and _phys_clear(fn, pa, pb, pad)


## The indices (in the pebble list) of the pebbles that the leg a to b, or the same leg of the
## partner copy, comes closer to than rule R5 allows (VIA2_PEBBLE_GAP and the pebble's radius)
## with `margin` added.
func _via2_broken(a: Vector2, b: Vector2, margin: float) -> Array:
	var out: Array = []
	var pa := MapLayout.partner(a)
	var pb := MapLayout.partner(b)
	for i in _peb_pos.size():
		var need := VIA2_PEBBLE_GAP + float(_peb_r[i]) + margin
		var c := _peb_pos[i]
		if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < need or Geometry2D.get_closest_point_to_segment(c, pa, pb).distance_to(c) < need:
			out.append(i)
	return out


## The smallest gap (world units) between the road `pts` (and its partner copy) and the lane
## corridors and the keep-clear circles other than the node's own, sampled every 100 units; a
## negative number means the road runs inside one.
func _via2_zone_gap(pts: PackedVector2Array) -> float:
	var best := INF
	var node := pts[pts.size() - 1]
	var pnode := MapLayout.partner(node)
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var steps := maxi(1, int(ceil(a.distance_to(b) / 100.0)))
		for s in steps + 1:
			var p := a.lerp(b, float(s) / float(steps))
			var both: Array = [p, MapLayout.partner(p)]
			for q: Vector2 in both:
				for id: String in MapLayout.LANE_ORDER:
					var l: Dictionary = MapLayout.LANES[id]
					best = minf(best, Util.dist_to_polyline(q, PackedVector2Array(l["points"])) - float(l["half"]))
				for kc: Dictionary in MapLayout.KEEP_CLEAR:
					var kp: Vector2 = kc["pos"]
					for c: Vector2 in [kp, MapLayout.partner(kp)]:
						if c.distance_to(node) < 1.0 or c.distance_to(pnode) < 1.0:
							continue
						best = minf(best, q.distance_to(c) - float(kc["r"]))
	return best


## The smallest clearances of the road `pts` and its partner copy: "rock" is the least
## distance from a rock of `local` (at 0.95 of its radius) to a leg minus `pad`, "pebble" the
## least distance from a pebble's edge to a leg minus VIA2_PEBBLE_GAP.
func _via2_gaps(pts: PackedVector2Array, pad: float, local: RockSet) -> Dictionary:
	var rock := INF
	var peb := INF
	for q in 2:
		for k in pts.size() - 1:
			var a := pts[k] if q == 0 else MapLayout.partner(pts[k])
			var b := pts[k + 1] if q == 0 else MapLayout.partner(pts[k + 1])
			for i in local.pos.size():
				var c := local.pos[i]
				rock = minf(rock, Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) - float(local.rad[i]) * 0.95 - pad)
			for i in _peb_pos.size():
				var c2 := _peb_pos[i]
				peb = minf(peb, Geometry2D.get_closest_point_to_segment(c2, a, b).distance_to(c2) - float(_peb_r[i]) - VIA2_PEBBLE_GAP)
	return {"rock": rock, "pebble": peb}


## Sort order of the bends: the shorter first.
func _via2_total_less(a: Array, b: Array) -> bool:
	return float(a[0]) < float(b[0])


## Sort order of the single-via bends: the fewer broken pebbles first, then the shorter.
func _via2_near_less(a: Array, b: Array) -> bool:
	var ca: int = (a[2] as Array).size()
	var cb: int = (b[2] as Array).size()
	if ca != cb:
		return ca < cb
	return float(a[0]) < float(b[0])


## May an ore rock of radius `r` (the node's ore rock number `self_i`) stand at `q`? It must
## keep clear of the road's legs (0.95 of its radius, `pad` and `margin`), of the other ore
## rocks (1.6 times the two radii, as the node placer keeps them; `pos_now` holds their
## places, moved ones included), of the other rocks of `local` (20 units to spare) and of the
## pebbles (rule R7's 250, and `margin`).
func _via2_ore_spot_ok(q: Vector2, r: float, self_i: int, pos_now: Dictionary, road: PackedVector2Array, pad: float, margin: float, local: RockSet) -> bool:
	for k in road.size() - 1:
		if Geometry2D.get_closest_point_to_segment(q, road[k], road[k + 1]).distance_to(q) < r * 0.95 + pad + margin:
			return false
	for j in pos_now.keys():
		if int(j) == self_i:
			continue
		var pj: Vector2 = pos_now[j]
		if pj.distance_to(q) < (r + float(world.map.rock_r[int(j)])) * 1.6:
			return false
	if local.inside(q, r * 0.95 + 20.0) >= 0:
		return false
	for i in _peb_pos.size():
		if q.distance_to(_peb_pos[i]) - r - float(_peb_r[i]) < 250.0 + margin:
			return false
	return true


## The ore rocks of the node that stand within `margin` of the road `road` (the distance from
## a leg to the rock's edge at 0.95 of its radius, minus `pad`): a VIA2 ORE line for each leg
## it touches (a rock within `margin` of two legs prints two lines), then one VIA2 ORE_MOVE
## line for the rock, with the ore_moves entry [old x, old y, new
## x, new y] for a new place inside the node's area (the new point's distance from the centre
## plus the radius at most NODE_RADIUS) that keeps clear of the road, the other ore rocks, the
## other rocks and the pebbles (`_via2_ore_spot_ok`). `local` is the nominal set without the
## node's ore rocks.
func _via2_ore(road: PackedVector2Array, node: Vector2, pad: float, margin: float, local: RockSet) -> void:
	var mi := world.map
	var ores: Array = []
	for i in mi.rock_pos.size():
		if mi.rock_node[i] == 1 and mi.rock_pos[i].distance_to(node) <= MapLayout.NODE_RADIUS:
			ores.append(i)
	var pos_now := {}
	for i in ores:
		pos_now[i] = mi.rock_pos[i]
	print("INFO via2 ore rocks of %s: %d" % [VIA2_NODE, ores.size()])
	for i in ores:
		var c: Vector2 = mi.rock_pos[i]
		var r: float = mi.rock_r[i]
		var gaps: Array = []
		for k in road.size() - 1:
			var d := Geometry2D.get_closest_point_to_segment(c, road[k], road[k + 1]).distance_to(c) - r * 0.95 - pad
			gaps.append(d)
		var touched := false
		for k in gaps.size():
			if float(gaps[k]) < margin:
				touched = true
				print("VIA2 ORE rock %d at %s r %d gap %d leg %d" % [i, _pt(c), roundi(r), roundi(float(gaps[k])), k + 1])
		if not touched:
			continue
		var best := Vector2.ZERO
		var best_d := INF
		for ia in 72:
			for dd in range(140, int(MapLayout.NODE_RADIUS - r) - 4, 20):
				var q := node + Vector2.from_angle(float(ia) * TAU / 72.0) * float(dd)
				if q.distance_to(c) >= best_d:
					continue
				if _via2_ore_spot_ok(q, r, i, pos_now, road, pad, margin, local):
					best_d = q.distance_to(c)
					best = q
		if best_d < INF:
			var q2 := best.round()
			pos_now[i] = q2
			print("VIA2 ORE_MOVE %d %d %d %d" % [roundi(c.x), roundi(c.y), roundi(q2.x), roundi(q2.y)])
		else:
			print("VIA2 ORE_MOVE none found for rock %d" % i)


## Part H (see its heading).
func _part_h() -> void:
	var grid := maxi(int(Game.opt("via2-grid", 100)), 1)
	var margin := float(Game.opt("via2-margin", 10))
	var ore_free := bool(Game.opt("via2-ore", false))
	var t0 := Time.get_ticks_msec()
	var deadline := t0 + int(float(Game.opt("via2-budget-s", 300)) * 1000.0)
	var node := Vector2.ZERO
	var first := Vector2.ZERO
	var have_node := false
	for nd: Dictionary in MapLayout.NODES:
		if str(nd["id"]) == VIA2_NODE and nd.has("gate"):
			node = nd["pos"]
			first = MapLayout.ENTRANCES[int(nd["gate"])]["inside"]
			have_node = true
	if not have_node:
		print("FAIL via2 node %s or its gate not found in the plan" % VIA2_NODE)
		_fails += 1
		return
	var pad_plain: float = float(_pads["corvette_max"])
	var pad := pad_plain + margin
	var straight := first.distance_to(node)
	# The search box: the road's bounding box grown by BOX_GROW, clipped to the map, and the partner's.
	var x0 := maxf(minf(first.x, node.x) - BOX_GROW, 0.0)
	var x1 := minf(maxf(first.x, node.x) + BOX_GROW, MapLayout.W)
	var y0 := maxf(minf(first.y, node.y) - BOX_GROW, 0.0)
	var y1 := minf(maxf(first.y, node.y) + BOX_GROW, MapLayout.H)
	var box := Rect2(x0, y0, x1 - x0, y1 - y0)
	var pf := MapLayout.partner(first)
	var pn := MapLayout.partner(node)
	var pbox := Rect2(minf(pf.x, pn.x) - BOX_GROW, minf(pf.y, pn.y) - BOX_GROW, absf(pf.x - pn.x) + 2.0 * BOX_GROW, absf(pf.y - pn.y) + 2.0 * BOX_GROW)
	_via2_pebbles(box.grow(400.0), pbox.grow(400.0))
	var local := _via2_local(box, pbox, pad, ore_free, node)
	print("INFO via2 node %s from %s to %s straight %d grid %d margin %d pad %d rocks %d pebbles %d set %s" % [VIA2_NODE, _pt(first), _pt(node), roundi(straight), grid, roundi(margin), roundi(pad), local.pos.size(), _peb_pos.size(), "nominal without the node's ore" if ore_free else "nominal and physical"])
	# Every grid point that is not inside a rock or a lane or a keep-clear circle: its leg from the
	# gate (first leg) and its leg to the node (last leg), and the single-via roads.
	var nx := int((x1 - x0) / float(grid)) + 1
	var ny := int((y1 - y0) / float(grid)) + 1
	var from_first: Array = []
	var to_node: Array = []
	var one: Array = []
	var points := 0
	var rock_first := 0
	var rock_last := 0
	var timed := false
	for iy in ny:
		for ix in nx:
			if Time.get_ticks_msec() > deadline:
				timed = true
				break
			var v := Vector2(x0 + float(ix * grid), y0 + float(iy * grid))
			if local.inside(v, pad) >= 0 or local.inside(MapLayout.partner(v), pad) >= 0:
				continue
			if str(_jungle(v)["verdict"]) != "ok":
				continue
			points += 1
			var r1 := _via2_rocks_ok(first, v, pad, local, ore_free)
			var r2 := _via2_rocks_ok(v, node, pad, local, ore_free)
			var b1: Array = _via2_broken(first, v, margin) if r1 else []
			var b2: Array = _via2_broken(v, node, margin) if r2 else []
			if r1:
				rock_first += 1
				if b1.is_empty():
					from_first.append([v, first.distance_to(v)])
			if r2:
				rock_last += 1
				if b2.is_empty():
					to_node.append([v, v.distance_to(node)])
			if r1 and r2:
				var both := b1.duplicate()
				for q in b2:
					if not both.has(q):
						both.append(q)
				one.append([first.distance_to(v) + v.distance_to(node), v, both])
		if timed:
			break
	# The two-via roads, by the length limits in turn (a limit's pass tests only the roads between
	# the last limit and this one), until a pass finds one.
	var sols: Array = []
	var lo := 0.0
	var tested := 0
	for cap: float in VIA2_CAPS:
		var limit := straight * cap
		for ea: Array in from_first:
			var v1: Vector2 = ea[0]
			var d1: float = ea[1]
			if d1 >= limit:
				continue
			for eb: Array in to_node:
				var v2: Vector2 = eb[0]
				var mid := v1.distance_to(v2)
				var total := d1 + mid + float(eb[1])
				if total < lo or total >= limit or mid < float(grid):
					continue
				if Time.get_ticks_msec() > deadline:
					timed = true
					break
				tested += 1
				if not _via2_rocks_ok(v1, v2, pad, local, ore_free) or not _via2_broken(v1, v2, margin).is_empty():
					continue
				if _via2_zone_gap(PackedVector2Array([first, v1, v2, node])) < 0.0:
					continue
				sols.append([total, v1, v2])
			if timed:
				break
		if timed or not sols.is_empty():
			break
		lo = limit
	sols.sort_custom(_via2_total_less)
	var rank := 0
	for s: Array in sols:
		rank += 1
		if rank > VIA2_KEEP:
			break
		var w1: Vector2 = s[1]
		var w2: Vector2 = s[2]
		var rd := PackedVector2Array([first, w1, w2, node])
		var gp := _via2_gaps(rd, pad_plain, local)
		print("VIA2 %d via %s then %s length %d straight %d plus %d rock_gap %d pebble_gap %d zone_gap %d" % [rank, _pt(w1), _pt(w2), roundi(float(s[0])), roundi(straight), roundi(float(s[0]) - straight), roundi(float(gp["rock"])), roundi(float(gp["pebble"])), roundi(_via2_zone_gap(rd))])
		if ore_free:
			_via2_ore(rd, node, pad_plain, margin, local)
	if sols.is_empty():
		print("VIA2 NONE found at grid %d margin %d (%s): usable points %d, rock-clear first legs %d, rock-clear last legs %d, first legs also clear of pebbles %d, last legs also clear of pebbles %d, middle legs tested %d" % [grid, roundi(margin), "timeout" if timed else "complete", points, rock_first, rock_last, from_first.size(), to_node.size(), tested])
		one.sort_custom(_via2_near_less)
		var shown := 0
		for e: Array in one:
			if shown >= 3:
				break
			shown += 1
			var bl: Array = e[2]
			var named: Array = []
			for pi in bl:
				named.append("%s r %d" % [_pt(_peb_pos[int(pi)]), roundi(float(_peb_r[int(pi)]))])
			print("VIA1 %d via %s length %d breaks %d pebbles: %s" % [shown, _pt(e[1]), roundi(float(e[0])), bl.size(), "; ".join(PackedStringArray(named))])
	# The road the map has, held to the same rules (a straight road before the data, a bent road after).
	var bk := _names.find("node " + VIA2_NODE)
	if bk >= 0 and _roads_ok:
		var built: PackedVector2Array = _paths[2 * bk]
		var built_ok := true
		for j in built.size() - 1:
			var ok_rock := _via2_rocks_ok(built[j], built[j + 1], pad, local, false)
			var ok_peb := _via2_broken(built[j], built[j + 1], margin).is_empty()
			built_ok = built_ok and ok_rock and ok_peb
			print("VIA2 BUILT leg %d %s to %s rocks %s pebbles %s" % [j + 1, _pt(built[j]), _pt(built[j + 1]), "CLEAR" if ok_rock else "BLOCKED", "CLEAR" if ok_peb else "BLOCKED"])
		print("VIA2 BUILT road of %d points %s zone_gap %d" % [built.size(), "CLEAR" if built_ok else "BLOCKED", roundi(_via2_zone_gap(built))])
	print("VIA2 DONE found %d best %d seconds %.1f %s" % [sols.size(), roundi(float(sols[0][0])) if not sols.is_empty() else 0, float(Time.get_ticks_msec() - t0) / 1000.0, "timeout" if timed else "complete"])


# ---------------------------------------------------------------------------
# Part F: the self-test
# ---------------------------------------------------------------------------

## One check of the self-test: print FAIL when it does not hold.
func _selfcheck(name_: String, holds: bool) -> void:
	if not holds:
		print("FAIL selftest %s" % name_)
		_fails += 1


## The self-test (only with --self-test): parts B, C and E against one pretend
## rock that is not on the map. Each part takes its rock list, pad and road or
## link as arguments, so the real parts and this test run the same code.
func _part_f(ok: bool) -> void:
	if not ok:
		print("INFO selftest not run: setup failed")
		return
	var road: PackedVector2Array = _paths[0]
	var mid := road[1]
	var pad: float = _pads["strike"]
	var one := RockSet.new(PackedVector2Array([mid]), PackedFloat32Array([100.0]))
	var phys := {"fn": Callable(one, "hit"), "pos": one.pos, "rad": one.rad}
	var strike_list: Array = [["strike", pad]]
	# F1 and F2: part B on road 0 with one rock at its middle point.
	var recs := _road_records("road 0", road, strike_list, one, phys)
	for rec: Dictionary in recs:
		print(_road_line(rec))
	var f1 := true
	var f2 := true
	for rec: Dictionary in recs:
		if int(rec["seg"]) == 1:
			f1 = f1 and bool(rec["blocked"]) and int(rec["rock"]) == 0
		else:
			f2 = f2 and bool(rec["blocked"]) and int(rec["rock"]) == 0 and absf(float(rec["t"])) < 0.005
	_selfcheck("F1 road 0 seg 1 blocked by rock 0", f1)
	_selfcheck("F2 road 0 seg 2 blocked by rock 0 at t 0", f2)
	# F3: part C finds a one-bend road around one rock of radius 100; its legs
	# are checked here, not through part C's code.
	var grid := maxi(int(Game.opt("bend-grid", 100)), 1)
	var first := road[0]
	var last := road[road.size() - 1]
	var res := _bend_search(first, last, true, pad, one, phys, grid, Time.get_ticks_msec() + 60000)
	print(_bend_line("road 0", "strike", res, grid))
	var via: Vector2 = res["via"]
	var f3 := bool(res["found"]) and not bool(res["timeout"])
	if f3:
		var need := 0.95 * 100.0 + pad - 0.01
		var d1 := Geometry2D.get_closest_point_to_segment(mid, first, via).distance_to(mid)
		var d2 := Geometry2D.get_closest_point_to_segment(mid, via, last).distance_to(mid)
		var own_len := first.distance_to(via) + via.distance_to(last)
		f3 = d1 >= need and d2 >= need and own_len > first.distance_to(last)
		print("INFO selftest F3 leg distances %.1f %.1f need %.1f, length %.1f straight %.1f" % [d1, d2, need, own_len, first.distance_to(last)])
	_selfcheck("F3 one-bend road around one rock (legs clear, longer than straight)", f3)
	# F4: one rock that covers the whole search box: no bend.
	var big := RockSet.new(PackedVector2Array([mid]), PackedFloat32Array([60000.0]))
	var phys_big := {"fn": Callable(big, "hit"), "pos": big.pos, "rad": big.rad}
	var res4 := _bend_search(first, last, true, pad, big, phys_big, grid, Time.get_ticks_msec() + 60000)
	print(_bend_line("road 0", "strike", res4, grid))
	_selfcheck("F4 no bend when one rock covers the box", not bool(res4["found"]) and not bool(res4["timeout"]))
	# F5 and F6: part E on the first link (lowest a, then lowest b).
	var route: RouteGraph = world.map.route
	var la := -1
	var lb := -1
	var lsmall := false
	for a in route.adj.size():
		for e: Array in route.adj[a]:
			var b: int = e[0]
			if b > a and (lb < 0 or b < lb):
				lb = b
				lsmall = bool(e[1])
		if lb >= 0:
			la = a
			break
	if la < 0:
		print("FAIL selftest F5 no route link found")
		_fails += 1
		return
	var lpad: float = _pads["strike"] if lsmall else _pads["corvette"]
	var pa: Vector2 = route.pos[la]
	var pb: Vector2 = route.pos[lb]
	var lone := RockSet.new(PackedVector2Array([(pa + pb) * 0.5]), PackedFloat32Array([100.0]))
	var lphys := {"fn": Callable(lone, "hit"), "pos": lone.pos, "rad": lone.rad}
	var f5 := true
	for rec: Dictionary in _link_records(pa, pb, lsmall, lpad, lone, lphys):
		f5 = f5 and bool(rec["blocked"])
		if bool(rec["blocked"]):
			print(_link_line(rec))
	_selfcheck("F5 link with a rock at its middle is blocked", f5)
	var empty := RockSet.new(PackedVector2Array(), PackedFloat32Array())
	var ephys := {"fn": Callable(empty, "hit"), "pos": empty.pos, "rad": empty.rad}
	var f6 := true
	for rec: Dictionary in _link_records(pa, pb, lsmall, lpad, empty, ephys):
		f6 = f6 and not bool(rec["blocked"])
	_selfcheck("F6 link with no rocks is clear", f6)


# ---------------------------------------------------------------------------
# Part G: the result
# ---------------------------------------------------------------------------

## "blocked" or "clear" for the e_13 field of RESULT ("n/a" when part D did not run).
func _e13_word(pad_name: String, kind: String) -> String:
	if not _e13_ran:
		return "n/a"
	return "blocked" if _e13_blocked(pad_name, kind) else "clear"


## The RESULT line and the ROUTE_JSON line.
func _part_g(selftest: bool) -> void:
	if selftest:
		print("RESULT route_clear_probe %d failures; selftest" % _fails)
		return
	var sp := _road_count("strike", "physical")
	var n06 := "ok" if sp >= _pad0 else "LOWER by %d" % (_pad0 - sp)
	var cap_n := _road_count("capital", "nominal")
	var cap_p := _road_count("capital", "physical")
	print(("RESULT route_clear_probe %d failures; roads blocked of 12: strike nominal %d strike physical %d corvette nominal %d corvette physical %d; "
		+ "capital nominal %d/4 physical %d/4; pad0 %d; N06_compare %s; bends found %d none %d timeout %d clear %d of %d; "
		+ "e_13 strike nominal %s strike physical %s corvette nominal %s corvette physical %s; links blocked nominal %d physical %d") % [
		_fails, _road_count("strike", "nominal"), sp, _road_count("corvette", "nominal"), _road_count("corvette", "physical"),
		cap_n, cap_p, _pad0, n06, int(_bends["found"]), int(_bends["none"]), int(_bends["timeout"]), int(_bends["clear"]), int(_bends["of"]),
		_e13_word("strike", "nominal"), _e13_word("strike", "physical"), _e13_word("corvette", "nominal"), _e13_word("corvette", "physical"),
		int(_link_blocked["nominal"]), int(_link_blocked["physical"])])
	# ROUTE_JSON: the counts, every road's flags, every BLOCKED item, every ENDS and BEND record.
	var roads: Array = []
	var labels: Array = []
	if _roads_ok:
		for i in _paths.size():
			labels.append(_road_label(i))
	if _e13_ran:
		labels.append("e_13 to h_j1")
		if not _e13_closed:
			labels.append("e_13 to h_j1 (partner)")
	for lb: String in labels:
		var flags := {"label": lb}
		for pn: String in ["strike", "corvette", "capital"]:
			if _res.has("%s|%s|nominal" % [lb, pn]):
				flags[pn] = {"nominal": bool(_res["%s|%s|nominal" % [lb, pn]]), "physical": bool(_res["%s|%s|physical" % [lb, pn]])}
		roads.append(flags)
	var j := {
		"failures": _fails,
		"paths": _paths.size(), "labels": _names.size(),
		"pads": {"strike": _pads.get("strike", 0.0), "corvette": _pads.get("corvette", 0.0), "capital": _pads.get("capital", 0.0)},
		"roads_blocked": {"strike_nominal": _road_count("strike", "nominal"), "strike_physical": sp,
			"corvette_nominal": _road_count("corvette", "nominal"), "corvette_physical": _road_count("corvette", "physical"),
			"capital_nominal": cap_n, "capital_physical": cap_p},
		"pad0": _pad0, "n06_compare": n06,
		"bends": _bends, "bend_seconds": _part_c_secs,
		"e_13": {"ran": _e13_ran, "partner_closed": _e13_closed,
			"strike_nominal": _e13_word("strike", "nominal"), "strike_physical": _e13_word("strike", "physical"),
			"corvette_nominal": _e13_word("corvette", "nominal"), "corvette_physical": _e13_word("corvette", "physical")},
		"links": {"checked": _links_checked, "total": _links_total, "timeout": _links_timeout, "seconds": _links_secs,
			"blocked_nominal": int(_link_blocked["nominal"]), "blocked_physical": int(_link_blocked["physical"])},
		"roads": roads,
		"blocked": _blocked_recs,
		"ends": _ends_recs,
		"bend_list": _bend_recs,
	}
	print("ROUTE_JSON ", JSON.stringify(j))

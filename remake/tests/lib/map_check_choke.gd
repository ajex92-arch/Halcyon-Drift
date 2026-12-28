extends RefCounted
## WHAT THIS IS: the "chokes" half of the map check (tests/map_check.gd). A
## choke is the narrow gap at every jungle entrance: it is meant to let strike
## craft in and keep corvettes and bigger ships out. This works out, for
## every entrance, the biggest ship that can still get through, and checks it
## against the ship sizes in Ships.
##
## HOW IT WORKS: a ship is a circle (its radius is in Ships.HULLS) and a rock
## is a circle. A circle of radius R fits through a gap when its centre can
## stay at least (rock radius + R) from every rock the whole way. For one
## entrance we look at a strip of space across the gate, from the open lane
## outside it to the jungle point just inside it (the entrance's `lane`,
## `edge` and `inside` points). We cut the strip into thin slices; in each
## slice every rock forbids a stretch of the slice (where a centre of radius
## R would touch it), and what is left are the free stretches. R can pass if
## free stretches of neighbouring slices overlap all the way along. Trying
## bigger and bigger R (halving the search) gives the biggest R that passes:
## the "passable radius" of that gate. A gate between two rocks whose edges
## are CHOKE_GAP apart has a passable radius of CHOKE_GAP / 2 (35 for 70).
##
## Two sets of rocks are tried, because the game keeps two sizes for a rock:
##   nominal   MapInfo's rocks at their drawn radius. This is what the plan
##             promises ("a choke 70 wide").
##   physical  the AsteroidField's collision circles in the running match
##             (smaller by 5%, and a few rocks grown by AsteroidField's gap
##             sealing). This is what a ship really bumps into.
##
## On the new (half_turn) map the rule is the other way round: its gates are walls
## with a gap of exact width, so a small gate must let a corvette through and stop
## a frigate and a large gate must let a capital ship through (check 1, _gap_check()),
## and walls() holds the laid walls against the built map (check 1b) and each gap
## against its width (check 1c), printing GATE WALL and GATE ROCKS proof lines.
##
## WHO USES IT: tests/map_check.gd. It uses add() and check() of
## tests/lib/map_check_layout.gd.

const Layout := preload("res://tests/lib/map_check_layout.gd")

## How far (world units) outside the corridor's edge the strip starts, in
## the open lane.
const LANE_SIDE := 250.0
## How far (world units) to each side of the entrance line the strip reaches.
const HALF_WIDTH := 300.0
## The distance between two slices of the strip (world units).
const SLICE := 2.0
## The biggest ship radius tried (world units).
const SEARCH_MAX := 160.0
## The biggest ship radius tried on the new (half_turn) map: its wide gates must
## be searched past a capital ship's radius (about 260).
const SEARCH_MAX_HALF_TURN := 300.0
## How far (world units) the edge of a wall rock must stay from every corridor in
## check 1b (the paper rules ask 10; 9 here leaves room for float rounding).
const WALL_CORRIDOR_CLEAR := 9.0
## The wall ends that are left open on purpose (the end rock lies within 600 of a
## base-clear circle, so no cluster is drawn there and they are left
## open), written from the paper run: the file ends and their copies.
const OPEN_ENDS := [Vector2(15876, 39163), Vector2(28724, 5437), Vector2(9716, 30855), Vector2(34884, 13745), Vector2(13131, 34029), Vector2(31469, 10571), Vector2(5500, 28798), Vector2(39100, 15802)]
## The rocks of the new clusters at wall ends (x, y, radius; each paired cluster
## rock and its copy), written from the paper run.
const CLUSTER_ROCKS := [Vector3(15727, 25090, 264), Vector3(28873, 19510, 264), Vector3(18949, 21949, 264), Vector3(25651, 22651, 264), Vector3(20605, 20403, 264), Vector3(23995, 24197, 264), Vector3(20761, 20091, 198), Vector3(23839, 24509, 198), Vector3(23333, 24914, 264), Vector3(21267, 19686, 264)]
## The one-off rocks removed from the two road starts (x, y, radius), written from
## the paper run: none may be built.
const REMOVED_ROCKS := [Vector3(8214, 7785, 396), Vector3(7027, 8907, 396), Vector3(7093, 9501, 396), Vector3(6763, 9237, 396), Vector3(7159, 8973, 396), Vector3(6961, 8841, 373), Vector3(8082, 7851, 396), Vector3(7027, 9501, 396), Vector3(8346, 7917, 385)]
## The search stops when the answer is known to this many world units.
const SEARCH_STEP := 0.05
## Only rocks this close (world units) to an entrance's edge point can matter.
const NEAR := 900.0


## Check every entrance of the map. Adds rows, and puts the passable radii
## into `nums["chokes"]`. `strict_physical` makes "the physical gate lets a
## corvette through" a failure; otherwise it is only a warning.
static func chokes(w: World, rows: Array, nums: Dictionary, strict_physical: bool) -> void:
	var info := w.map
	var radii := ship_radii()
	var strike: float = radii["strike"]
	var corvette: float = radii["corvette"]
	var sets := _rock_sets(w)
	var nominal: Array = []
	var physical: Array = []
	var shut: Array = []
	var narrow_ends: Array = []
	var per_gate: Array = []
	for e: Dictionary in info.entrances:
		var fr := _frame(e)
		var rn := _strip_rocks(sets["nominal"], fr)
		var rp := _strip_rocks(sets["physical"], fr)
		var pn := pass_radius(rn, fr["u0"], fr["u1"])
		var pp := pass_radius(rp, fr["u0"], fr["u1"])
		nominal.append(pn)
		physical.append(pp)
		per_gate.append([roundi((e["edge"] as Vector2).x), roundi((e["edge"] as Vector2).y), snappedf(pn, 0.1), snappedf(pp, 0.1)])
		# A gate that stops a corvette must do it at the gate, not because
		# the open space at either end of the strip is too small for one.
		if not _ends_free(rn, fr["u0"], fr["u1"], corvette) or not _ends_free(rp, fr["u0"], fr["u1"], corvette):
			narrow_ends.append("(%d,%d)" % [roundi((e["edge"] as Vector2).x), roundi((e["edge"] as Vector2).y)])
	var n := nominal.size()
	var nom_lo := _min(nominal)
	var nom_hi := _max(nominal)
	var phys_lo := _min(physical)
	var phys_hi := _max(physical)
	# The gates that break the plan, named by where they cross the corridor's
	# edge: too tight for a strike craft, or loose enough for a corvette.
	var tight: Array = []
	var loose: Array = []
	for i in n:
		var at: Array = per_gate[i]
		if nominal[i] < strike or physical[i] < strike:
			tight.append("(%d,%d)" % [at[0], at[1]])
		if nominal[i] >= corvette:
			loose.append("(%d,%d)" % [at[0], at[1]])
	# The plan: a strike craft fits, a corvette does not.
	var strike_ok := n > 0 and tight.is_empty()
	var stop_nominal := n > 0 and loose.is_empty() and narrow_ends.is_empty()
	Layout.check(rows, "gates let strike craft through", strike_ok,
		"%d gates; passable radius %.1f to %.1f (as planned), %.1f to %.1f (as built); the biggest strike craft has radius %d%s" % [n, nom_lo, nom_hi, phys_lo, phys_hi, int(strike), "" if tight.is_empty() else "; too tight: " + ", ".join(tight.slice(0, 6))])
	if MapLayout.SYMMETRY == "half_turn":
		# The new map's rule is the other way round: its gates let corvettes through
		# (check 1), and its walls are held to their records (checks 1b and 1c).
		_gap_check(info, rows, nominal, physical, per_gate, radii)
	else:
		Layout.check(rows, "gates stop corvettes (as planned)", stop_nominal,
			"passable radius at most %.1f; the smallest corvette has radius %d%s%s" % [nom_hi, int(corvette), "" if loose.is_empty() else "; too loose: " + ", ".join(loose.slice(0, 6)),
				"" if narrow_ends.is_empty() else "; open space too narrow at the ends of " + ", ".join(narrow_ends.slice(0, 4))])
		# The game: do the rocks a ship really bumps into keep a corvette out?
		for i in n:
			if physical[i] >= corvette:
				shut.append(i)
		var detail := "as built the passable radius is %.1f to %.1f against a corvette's %d" % [phys_lo, phys_hi, int(corvette)]
		if shut.is_empty():
			Layout.add(rows, "pass", "gates stop corvettes (as built)", detail)
		else:
			detail += "; %d of %d gates would let a corvette-sized ship squeeze through" % [shut.size(), n]
			Layout.add(rows, "fail" if strict_physical else "warn", "gates stop corvettes (as built)", detail)
	nums["chokes"] = {"gates": n, "strike_radius": strike, "corvette_radius": corvette, "choke_gap": MapLayout.CHOKE_GAP,
		"nominal": {"min": snappedf(nom_lo, 0.1), "max": snappedf(nom_hi, 0.1)}, "physical": {"min": snappedf(phys_lo, 0.1), "max": snappedf(phys_hi, 0.1)},
		"corvette_fits_as_built": shut.size(), "per_gate_x_y_nominal_physical": per_gate}
	if MapLayout.SYMMETRY == "half_turn" and not MapLayout.GATE_WALLS.is_empty():
		walls(w, rows, nums)


## Check 1 (new map): every small gate lets a corvette through (a passable radius
## of at least the largest corvette radius plus 8) and stops a frigate (below the
## smallest frigate radius), and every large gate lets a capital ship through (at
## least the largest capital radius plus 8), both as planned and as built. One row
## over all gates; its FAIL text names each failing gate by the (x, y) where its
## link crosses the corridor's edge.
static func _gap_check(info: MapInfo, rows: Array, nominal: Array, physical: Array, per_gate: Array, radii: Dictionary) -> void:
	var corv: float = radii["corvette_max"]
	var frig: float = radii["frigate"]
	var cap: float = radii["capital"]
	var bad: Array = []
	var small := 0
	var large := 0
	for i in info.entrances.size():
		var e: Dictionary = info.entrances[i]
		var is_large := str(e.get("size", "small")) == "large"
		if is_large:
			large += 1
		else:
			small += 1
		var ok := true
		for r: float in [float(nominal[i]), float(physical[i])]:
			if r < (cap if is_large else corv) + 8.0:
				ok = false
			if not is_large and r >= frig:
				ok = false
		if not ok:
			var at: Array = per_gate[i]
			bad.append("(%d,%d) %s gate passable radius %.1f as planned, %.1f as built" % [at[0], at[1], "large" if is_large else "small", float(nominal[i]), float(physical[i])])
	Layout.check(rows, "check 1: small gates let corvettes through and stop frigates, large gates let capital ships through", bad.is_empty() and small + large == nominal.size() and nominal.size() > 0,
		"%d small gates (passable radius from %.0f up to under %.0f), %d large gates (from %.0f up)%s" % [small, corv + 8.0, frig, large, cap + 8.0, "" if bad.is_empty() else "; failing: " + ", ".join(bad.slice(0, 6))])


## Checks 1b and 1c (new map), plus the proof lines. Lays every record of
## MapLayout.GATE_WALLS with MapBuilderPlan.lay_wall() (and the partner copy of each
## "mirror" record) and holds the result against the built map: every laid rock is
## built; each outer end seals against a drawn rock within the seal tolerance (an end
## in OPEN_ENDS is skipped and printed); neighbours overlap; no wall rock is in a
## corridor; no gap lies near the closed copy of the one closed entrance; no two
## built rocks share a centre; each gate's link keeps its pad from every wall and
## cluster rock; none of the REMOVED_ROCKS is built. Check 1c: each gap's two rocks
## are edge to edge as wide as the entrance's width, within 1.
static func walls(w: World, rows: Array, nums: Dictionary) -> void:
	var info := w.map
	var radii := ship_radii()
	var corridors: Array = []
	for id: String in MapLayout.LANE_ORDER:
		var l: Dictionary = MapLayout.LANES[id]
		corridors.append({"id": id, "pts": PackedVector2Array(l["points"]), "half": float(l["half"])})
	var laid: Array = []
	for rec: Dictionary in MapLayout.GATE_WALLS:
		var rocks := MapBuilderPlan.lay_wall(rec, corridors)
		laid.append({"id": str(rec["id"]), "copy": false, "rocks": rocks, "rec": rec})
		if bool(rec["mirror"]):
			var copy_rocks: Array = []
			for rk: Dictionary in rocks:
				var d := rk.duplicate()
				d["p"] = MapLayout.partner(rk["p"])
				copy_rocks.append(d)
			laid.append({"id": str(rec["id"]), "copy": true, "rocks": copy_rocks, "rec": rec})
	# The drawn set: the plan's rocks, their partner copies and the unpaired rocks.
	var drawn := PackedVector3Array()
	for rk: Array in MapLayout.PLAN_ROCKS:
		drawn.append(Vector3(float(rk[0]), float(rk[1]), float(rk[2])))
		var pp := MapLayout.partner(Vector2(float(rk[0]), float(rk[1])))
		drawn.append(Vector3(pp.x, pp.y, float(rk[2])))
	for rk: Array in MapLayout.PLAN_ROCKS_UNPAIRED:
		drawn.append(Vector3(float(rk[0]), float(rk[1]), float(rk[2])))
	var seal_tol: float = 2.0 * float(radii["corvette_max"])
	var missing: Array = []
	var shared: Array = []
	var seals: Array = []
	var overlaps: Array = []
	var in_corridor: Array = []
	var skipped: Array = []
	var gate_rocks := 0
	var link_bad: Array = []
	var widths_bad: Array = []
	var gap_centres: Array = []
	var gaps_seen := 0
	for wl: Dictionary in laid:
		var rocks: Array = wl["rocks"]
		var name := "%s %s" % [wl["id"], "copy" if bool(wl["copy"]) else "file"]
		print("GATE WALL %s rocks %d" % [name, rocks.size()])
		gate_rocks += rocks.size()
		var rec: Dictionary = wl["rec"]
		for k in rocks.size():
			var rk: Dictionary = rocks[k]
			var p: Vector2 = rk["p"]
			var r: float = rk["r"]
			# (i) built, and (vi) built once
			var hits := 0
			var exact := 0
			for j in info.rock_pos.size():
				if info.rock_pos[j].distance_to(p) <= 1.0:
					hits += 1
					if absf(info.rock_r[j] - r) <= 1.0:
						exact += 1
			if exact == 0:
				missing.append("%s rock %d at (%d,%d)" % [name, k, roundi(p.x), roundi(p.y)])
			if hits > 1:
				shared.append("%s rock %d at (%d,%d)" % [name, k, roundi(p.x), roundi(p.y)])
			# (iv) corridor
			var clear := INF
			for c: Dictionary in corridors:
				clear = minf(clear, Util.dist_to_polyline(p, c["pts"]) - float(c["half"]) - r)
			if clear < WALL_CORRIDOR_CLEAR:
				in_corridor.append("%s rock %d at (%d,%d) %.1f from a corridor" % [name, k, roundi(p.x), roundi(p.y), clear])
			# (iii) neighbours overlap (the two rocks of one gap are the gap)
			if k + 1 < rocks.size():
				var nx: Dictionary = rocks[k + 1]
				var is_gap := str(rk["kind"]) == "gap" and not bool(rk["far"]) and str(nx["kind"]) == "gap" and bool(nx["far"]) and int(rk["gap"]) == int(nx["gap"])
				if not is_gap and p.distance_to(nx["p"]) > r + float(nx["r"]) - 10.0 + 0.001:
					overlaps.append("%s rocks %d and %d: %.1f apart, %.1f allowed" % [name, k, k + 1, p.distance_to(nx["p"]), r + float(nx["r"]) - 10.0])
			# gap centres and (1c) the width
			if str(rk["kind"]) == "gap" and not bool(rk["far"]):
				var far: Dictionary = rocks[k + 1]
				gaps_seen += 1
				var gp: Array = (rec["gaps"] as Array)[int(rk["gap"])]
				var width := float((MapLayout.ENTRANCES[int(gp[2])] as Dictionary)["width"])
				var edge_gap := p.distance_to(far["p"]) - r - float(far["r"])
				gap_centres.append((p + (far["p"] as Vector2)) * 0.5)
				if absf(edge_gap - width) > 1.0:
					widths_bad.append("%s gap %s: %.2f wide, want %.0f" % [name, gp[0], edge_gap, width])
		# (ii) the two outer ends seal against a drawn rock
		for e_at in [0, rocks.size() - 1]:
			var ep: Vector2 = (rocks[e_at] as Dictionary)["p"]
			var is_open := false
			for oe: Vector2 in OPEN_ENDS:
				if oe.distance_to(ep) <= 1.0:
					is_open = true
			if is_open:
				skipped.append("%s end (%d,%d)" % [name, roundi(ep.x), roundi(ep.y)])
				continue
			var best := INF
			for dr: Vector3 in drawn:
				best = minf(best, Vector2(dr.x, dr.y).distance_to(ep) - float((rocks[e_at] as Dictionary)["r"]) - dr.z)
			if best > seal_tol + 0.001:
				seals.append("%s end (%d,%d) is %.1f from drawn rock (limit %.0f)" % [name, roundi(ep.x), roundi(ep.y), best, seal_tol])
	for s: String in skipped:
		print("INFO check 1b: outer end left open on purpose (base clear): " + s)
	# the cluster rocks: each is built once
	var cluster_found := 0
	for cr: Vector3 in CLUSTER_ROCKS:
		var n_hit := 0
		for j in info.rock_pos.size():
			if info.rock_pos[j].distance_to(Vector2(cr.x, cr.y)) <= 1.0 and absf(info.rock_r[j] - cr.z) <= 1.0:
				n_hit += 1
		if n_hit == 1:
			cluster_found += 1
		else:
			missing.append("cluster rock (%d,%d) built %d times" % [roundi(cr.x), roundi(cr.y), n_hit])
	# (v) no gap centre near the closed copy of the closed entrance
	var closed_near: Array = []
	for e: Dictionary in info.entrances:
		if bool(e.get("partner_closed", false)):
			var shut_edge := MapLayout.partner(e["edge"])
			for gc: Vector2 in gap_centres:
				if gc.distance_to(shut_edge) < 600.0:
					closed_near.append("gap centre (%d,%d) is %.0f from the closed copy" % [roundi(gc.x), roundi(gc.y), gc.distance_to(shut_edge)])
	# (vii) each gate's link keeps its pad from every wall rock and cluster rock
	for e: Dictionary in info.entrances:
		var pad: float = radii["capital"] if str(e.get("size", "small")) == "large" else radii["corvette_max"]
		var a: Vector2 = e["edge"]
		var b: Vector2 = e["inside"]
		for wl: Dictionary in laid:
			for rk: Dictionary in wl["rocks"]:
				var dd := Geometry2D.get_closest_point_to_segment(rk["p"], a, b).distance_to(rk["p"]) - float(rk["r"])
				if dd < pad:
					link_bad.append("link at (%d,%d): a %s wall rock is %.1f clear, pad %.0f" % [roundi(a.x), roundi(a.y), wl["id"], dd, pad])
		for cr: Vector3 in CLUSTER_ROCKS:
			var dc := Geometry2D.get_closest_point_to_segment(Vector2(cr.x, cr.y), a, b).distance_to(Vector2(cr.x, cr.y)) - cr.z
			if dc < pad:
				link_bad.append("link at (%d,%d): a cluster rock is %.1f clear, pad %.0f" % [roundi(a.x), roundi(a.y), dc, pad])
	# (viii) none of the removed one-off rocks is built
	var revived: Array = []
	for rr: Vector3 in REMOVED_ROCKS:
		for j in info.rock_pos.size():
			if info.rock_pos[j].distance_to(Vector2(rr.x, rr.y)) <= 1.0 and absf(info.rock_r[j] - rr.z) <= 1.0:
				revived.append("(%d,%d) r%d" % [roundi(rr.x), roundi(rr.y), roundi(rr.z)])
	print("GATE ROCKS %d CLUSTER ROCKS %d" % [gate_rocks, cluster_found])
	var all_bad: Array = missing + shared + seals + overlaps + in_corridor + closed_near + link_bad + revived
	Layout.check(rows, "check 1b: gate walls hold (built, sealed ends, overlap, corridors, closed copy, links, removed rocks)", all_bad.is_empty(),
		"%d walls, %d gate rocks, %d cluster rocks, %d open ends skipped, %d removed rocks checked%s" % [laid.size(), gate_rocks, cluster_found, skipped.size(), REMOVED_ROCKS.size(),
			"" if all_bad.is_empty() else "; failing: " + "; ".join(all_bad.slice(0, 5))])
	Layout.check(rows, "check 1c: every gap is as wide as its entrance", widths_bad.is_empty() and gaps_seen == info.entrances.size(),
		"%d gaps checked%s" % [gaps_seen, "" if widths_bad.is_empty() else "; failing: " + "; ".join(widths_bad.slice(0, 5))])
	nums["gate_walls"] = {"walls": laid.size(), "gate_rocks": gate_rocks, "cluster_rocks": cluster_found, "gaps": gaps_seen}


## The biggest radius to try in pass_radius(): SEARCH_MAX, or
## SEARCH_MAX_HALF_TURN on the new map.
static func search_max() -> float:
	return SEARCH_MAX_HALF_TURN if MapLayout.SYMMETRY == "half_turn" else SEARCH_MAX


## Ship radii read from Ships.HULLS: {"strike": the biggest strike craft (size
## class 0), "corvette": the smallest corvette (class 1), "corvette_max": the
## biggest corvette, "frigate": the smallest frigate (class 2), "capital": the
## biggest capital ship (class 3)}.
static func ship_radii() -> Dictionary:
	var strike := 0.0
	var corvette := INF
	var corvette_max := 0.0
	var frigate := INF
	var capital := 0.0
	for id: String in Ships.HULLS:
		var d: Dictionary = Ships.HULLS[id]
		var rad := float(d["radius"])
		if int(d["size"]) == Rules.SIZE_SMALL:
			strike = maxf(strike, rad)
		elif int(d["size"]) == Rules.SIZE_MEDIUM:
			corvette = minf(corvette, rad)
			corvette_max = maxf(corvette_max, rad)
		elif int(d["size"]) == Rules.SIZE_LARGE:
			frigate = minf(frigate, rad)
		elif int(d["size"]) == Rules.SIZE_CAPITAL:
			capital = maxf(capital, rad)
	return {"strike": strike, "corvette": corvette, "corvette_max": corvette_max, "frigate": frigate, "capital": capital}


## The two sets of rocks as lists of Vector3(x, y, radius): "nominal" is the
## map's own rocks (MapInfo); "physical" is the field in the running match,
## each rock at the size of its collision circle (read back from the physics
## engine, so the 5% the game takes off is not written in here).
static func _rock_sets(w: World) -> Dictionary:
	var nominal := PackedVector3Array()
	for i in w.map.rock_pos.size():
		nominal.append(Vector3(w.map.rock_pos[i].x, w.map.rock_pos[i].y, w.map.rock_r[i]))
	var physical := PackedVector3Array()
	var field := w.asteroids
	for i in field.pos.size():
		if field.alive[i] == 1:
			physical.append(Vector3(field.pos[i].x, field.pos[i].y, float(PhysicsServer2D.shape_get_data(field.shapes[i]))))
	return {"nominal": nominal, "physical": physical}


## The strip across entrance `e`, as a frame: origin `o` (where the entrance
## crosses the corridor's edge), unit vector `u` along the way in (from the
## lane towards the jungle), `v` across it, and where the strip starts and
## ends along `u`: `u0` in the open lane, `u1` at the jungle point `inside`.
static func _frame(e: Dictionary) -> Dictionary:
	var dir := ((e["inside"] as Vector2) - (e["lane"] as Vector2)).normalized()
	var edge: Vector2 = e["edge"]
	return {"o": edge, "u": dir, "v": Vector2(-dir.y, dir.x), "u0": -LANE_SIDE, "u1": ((e["inside"] as Vector2) - edge).dot(dir)}


## The rocks that can matter for a strip, in the strip's own coordinates:
## Vector3(along, across, radius).
static func _strip_rocks(rocks: PackedVector3Array, fr: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var o: Vector2 = fr["o"]
	var u: Vector2 = fr["u"]
	var v: Vector2 = fr["v"]
	for r: Vector3 in rocks:
		var d := Vector2(r.x, r.y) - o
		if d.length() < NEAR:
			out.append(Vector3(d.dot(u), d.dot(v), r.z))
	return out


## The biggest circle radius that can travel from the start of the strip
## (u = `u0`) to its end (`u1`) among `rocks` (strip coordinates). Searches
## between 0 and SEARCH_MAX by halving; a strip that even a point cannot
## cross gives 0, and one that SEARCH_MAX crosses gives SEARCH_MAX.
static func pass_radius(rocks: PackedVector3Array, u0: float, u1: float) -> float:
	var top := search_max()
	if not crosses(rocks, u0, u1, 0.0):
		return 0.0
	if crosses(rocks, u0, u1, top):
		return top
	var lo := 0.0
	var hi := top
	while hi - lo > SEARCH_STEP:
		var mid := (lo + hi) * 0.5
		if crosses(rocks, u0, u1, mid):
			lo = mid
		else:
			hi = mid
	return lo


## Can a circle of radius `radius` get from the start of the strip to its
## end? Walk the slices: keep the free stretches that join up with a free
## stretch of the slice before.
static func crosses(rocks: PackedVector3Array, u0: float, u1: float, radius: float) -> bool:
	var slices := int(ceil((u1 - u0) / SLICE)) + 1
	var reach: Array = []
	for k in slices:
		var free := _free_stretches(rocks, minf(u0 + float(k) * SLICE, u1), radius)
		var now: Array = []
		if k == 0:
			now = free
		else:
			for f: Vector2 in free:
				for p: Vector2 in reach:
					if minf(f.y, p.y) - maxf(f.x, p.x) > 0.000001:
						now.append(f)
						break
		if now.is_empty():
			return false
		reach = now
	return true


## Is there free space for a circle of radius `radius` at both ends of the
## strip (so that a failure to cross is the gate's doing)?
static func _ends_free(rocks: PackedVector3Array, u0: float, u1: float, radius: float) -> bool:
	return not _free_stretches(rocks, u0, radius).is_empty() and not _free_stretches(rocks, u1, radius).is_empty()


## The stretches (Vector2(from, to), across the strip) of the slice at `u`
## where the centre of a circle of radius `radius` touches no rock. Every
## rock forbids the stretch where its distance is under (its radius + radius);
## what remains of -HALF_WIDTH..HALF_WIDTH is free.
static func _free_stretches(rocks: PackedVector3Array, u: float, radius: float) -> Array:
	var forbidden: Array = []
	for r: Vector3 in rocks:
		var reach := r.z + radius
		var du := absf(u - r.x)
		if du < reach:
			var half := sqrt(reach * reach - du * du)
			forbidden.append(Vector2(r.y - half, r.y + half))
	forbidden.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var free: Array = []
	var cursor := -HALF_WIDTH
	for f: Vector2 in forbidden:
		if f.x > cursor:
			free.append(Vector2(cursor, minf(f.x, HALF_WIDTH)))
		cursor = maxf(cursor, f.y)
		if cursor >= HALF_WIDTH:
			break
	if cursor < HALF_WIDTH:
		free.append(Vector2(cursor, HALF_WIDTH))
	return free.filter(func(s: Vector2) -> bool: return s.y - s.x > 0.000001)


## The smallest number in `xs` (0 for an empty list).
static func _min(xs: Array) -> float:
	var m := INF
	for x in xs:
		m = minf(m, float(x))
	return 0.0 if xs.is_empty() else m


## The largest number in `xs` (0 for an empty list).
static func _max(xs: Array) -> float:
	var m := -INF
	for x in xs:
		m = maxf(m, float(x))
	return 0.0 if xs.is_empty() else m

class_name MapBuilderPlan
extends RefCounted
## WHAT THIS IS: the plan step of the map maker (a part of MapBuilder, kept in its
## own file). A plan whose "generate" list has "jungle" off writes out its own
## rocks, so the jungle step (MapBuilderJungle) does not run for it; this step
## makes what that step would have made from the plan's own lists: the monster
## camps, the jungle entrances and the circles that keep rocks away from them.
##
## HOW IT WORKS: the plan step runs in the place of the jungle step, takes no
## random numbers, and makes no winding paths.
##   1. Camps: every camp of MapLayout.CAMPS (plus MapLayout.CAMPS_EXTRA while the
##      "camp4" variant is on) is written into the map twice, as authored and as
##      its partner under the plan's symmetry (the id swaps the quarter prefix:
##      "tl_a" becomes "br_a" under the half-turn), with a keep-out circle of
##      MapLayout.CAMP_CLEAR_RADIUS around each. The camps on the centre line
##      (MapLayout.CAMPS_CENTRE) are written once.
##   2. Entrances: every entrance of MapLayout.ENTRANCES is written into the map
##      with its edge point (where the line from the lane point to the inside
##      point crosses the lane's edge) and, unless the entrance carries
##      "partner_closed", with its partner copy. An entrance flagged
##      "partner_closed" keeps the flag on its built record: its partner is shut
##      by a drawn rock, so no partner entrance is made. An entrance's "size" and "width"
##      (a half-turn plan's gate) are copied onto its built record and its partner's.
##   3. Roads: every plan node that has a gate (MapLayout.NODES) gets a straight
##      road from the inside point of its gate to its centre, and every camp one
##      from the inside point of the nearest entrance of its own quarter (a tie
##      goes to the entrance listed first). A road has three points, the middle
##      one on the line, so the route step puts dots along it, and it is added
##      with its partner copy (the node roads first, then the camp roads). A road
##      is made even where a rock lies on it; the route graph and the map checks
##      report that. Each road also gets a size level in MapInfo.jungle_path_levels
##      (3 for the road to a node the plan lists in level3_roads, else 1).
##      A node that carries "via" (see MapPlan) gets a bent road instead: its points are the
##      gate's inside point, the via points in order and the node's centre, and the partner
##      copy runs through the partner points. The route step puts its dots along it as along
##      any other road.
##   4. Keep-clear circles: each circle of the plan's keep_clear list is added
##      to the builder's keep-out list.
##   5. Gate walls (half-turn plans only): each record of MapLayout.GATE_WALLS is
##      laid by lay_wall() as a ragged, slightly bowed row of rocks with one gap of
##      exact width at each gate, and its rocks are added to the builder's rock
##      list with the record's "mirror" flag (a mirror wall also gets its partner
##      copy when the rocks are copied). lay_wall() takes no random number and
##      searches nothing: the record's points are the whole answer.
## The camps and entrances code is a copy of the jungle step's, kept apart on
## purpose (a shared function would move the order of the standard map's jungle
## paths); the standard map's tests guard the jungle copy.
##
## WHO USES IT: only MapBuilder._run(), which makes one, calls run() once and
## throws it away. The camps and entrances it makes are read by the route step
## and by the jungle director and the AI.

## The map builder this part works for. We use its map (info) and its lists
## (corridors, keep_out).
var mb: MapBuilder


## Remember the builder. MapBuilder makes this part once per map.
func _init(builder: MapBuilder) -> void:
	mb = builder


## Lay out the camps, the entrances and the keep-out circles (see HOW IT WORKS).
func run() -> void:
	# The camps to lay out: MapLayout.CAMPS, plus (only for the "camp4" variant)
	# MapLayout.CAMPS_EXTRA.
	var camp_list: Array = MapLayout.CAMPS
	var camp4 := Game.variant("camp4")
	if camp4 != "" and camp4 != "off":
		camp_list = MapLayout.CAMPS + MapLayout.CAMPS_EXTRA
	# Step 1: camps. A partner camp's id swaps its quarter.
	for cd: Dictionary in camp_list:
		var p: Vector2 = cd["pos"]
		mb.info.camps.append({"id": cd["id"], "type": cd["type"], "pos": p, "quad": cd["quad"]})
		var mq: String = MapLayout.partner_quad(cd["quad"])
		mb.info.camps.append({"id": mq + str(cd["id"]).substr(2), "type": cd["type"], "pos": MapLayout.partner(p), "quad": mq})
		mb.keep_out.append({"c": p, "r": MapLayout.CAMP_CLEAR_RADIUS})
		mb.keep_out.append({"c": MapLayout.partner(p), "r": MapLayout.CAMP_CLEAR_RADIUS})
	for cd: Dictionary in MapLayout.CAMPS_CENTRE:
		mb.info.camps.append({"id": cd["id"], "type": cd["type"], "pos": cd["pos"], "quad": cd["quad"]})
		mb.keep_out.append({"c": cd["pos"], "r": MapLayout.CAMP_CLEAR_RADIUS})
	# Step 2: entrances. `lane` is on the corridor's centre line, `inside` is just
	# inside the jungle, `edge` is where the line between them crosses the corridor's
	# edge.
	for e: Dictionary in MapLayout.ENTRANCES:
		var lane_pt: Vector2 = e["lane"]
		var inside: Vector2 = e["inside"]
		var corr := _corridor_at(lane_pt)
		var dir := (inside - lane_pt).normalized()
		var edge := lane_pt + dir * float(corr["half"])
		var closed := bool(e.get("partner_closed", false))
		for t in 2:
			if t == 1 and closed:
				continue
			var ent := {"quad": e["quad"] if t == 0 else MapLayout.partner_quad(e["quad"]),
				"lane": lane_pt if t == 0 else MapLayout.partner(lane_pt),
				"inside": inside if t == 0 else MapLayout.partner(inside),
				"edge": edge if t == 0 else MapLayout.partner(edge)}
			if closed:
				ent["partner_closed"] = true
			if e.has("size"):
				ent["size"] = e["size"]
			if e.has("width"):
				ent["width"] = e["width"]
			mb.info.entrances.append(ent)
	# Step 3: the straight roads, the node roads first and then the camp roads. The
	# middle point makes the route step put dots along the road.
	for nd: Dictionary in MapLayout.NODES:
		if nd.has("gate"):
			var from: Vector2 = MapLayout.ENTRANCES[int(nd["gate"])]["inside"]
			var to: Vector2 = nd["pos"]
			# A node named in the plan's level3_roads has a level 3 road (the node
			# list entry carries its id), every other road is level 1.
			var level := 3 if MapLayout.LEVEL3_ROADS.has(str(nd["id"])) else 1
			var road := PackedVector2Array([from, (from + to) * 0.5, to])
			if nd.has("via"):
				road = PackedVector2Array([from])
				for vp: Vector2 in nd["via"]:
					road.append(vp)
				road.append(to)
			_add_path(road, level)
	for cd: Dictionary in camp_list:
		var near := _nearest_inside(str(cd["quad"]), cd["pos"])
		if near.x >= 0.0:
			var to: Vector2 = cd["pos"]
			_add_path(PackedVector2Array([near, (near + to) * 0.5, to]), 1)
	# Step 4: the plan's keep-clear circles.
	for k: Dictionary in MapLayout.KEEP_CLEAR:
		mb.keep_out.append({"c": k["pos"], "r": float(k["r"])})
	# Step 5: the gate walls (half-turn plans only; the standard plan has none).
	if MapLayout.SYMMETRY == "half_turn":
		for rec: Dictionary in MapLayout.GATE_WALLS:
			for rk: Dictionary in lay_wall(rec, mb.corridors):
				mb.rocks.append({"p": rk["p"], "r": rk["r"], "node": false, "mirror": bool(rec["mirror"])})


## The inside point of the entrance of quarter `quad` that is nearest to `p` (the
## first one listed on a tie), or (-1, -1) when the quarter has no entrance.
func _nearest_inside(quad: String, p: Vector2) -> Vector2:
	var best := Vector2(-1.0, -1.0)
	var bd := INF
	for e: Dictionary in MapLayout.ENTRANCES:
		if str(e["quad"]) == quad:
			var d := (e["inside"] as Vector2).distance_to(p)
			if d < bd:
				bd = d
				best = e["inside"]
	return best


## Add a road of size level `level` to the map, followed by its partner copy (the
## same level, so jungle_paths and jungle_path_levels stay in step).
func _add_path(pl: PackedVector2Array, level: int) -> void:
	mb.info.jungle_paths.append(pl)
	mb.info.jungle_path_levels.append(level)
	var m := PackedVector2Array()
	for p in pl:
		m.append(MapLayout.partner(p))
	mb.info.jungle_paths.append(m)
	mb.info.jungle_path_levels.append(level)


## The corridor (a lane, from MapBuilder.corridors) whose centre line is closest to
## `p`. On a tie, the one listed first wins.
func _corridor_at(p: Vector2) -> Dictionary:
	var best: Dictionary = mb.corridors[0]
	var bd := INF
	for c: Dictionary in mb.corridors:
		var d := Util.dist_to_polyline(p, c["pts"])
		if d < bd:
			bd = d
			best = c
	return best


## How far (world units) a wall segment bows toward the jungle: this share of its
## chord, never more than WALL_BOW_CAP.
const WALL_BOW := 0.06
## The most a wall segment bows (world units).
const WALL_BOW_CAP := 250.0
## How far (world units) an interior wall rock sits off the wall's path.
const WALL_OFFSET := 30.0
## How far before its entrance's inside point (world units, along the entrance's
## link) a gap's centre must lie; a bow that breaks this is cut in steps of 10.
const WALL_Z6 := 150.0
## The radii of the interior wall rocks, used in turn (the first interior rock of
## a run takes the entry at index 1).
const WALL_CYCLE := [150.0, 110.0, 135.0, 90.0, 125.0, 100.0]


## Lay one gate wall record (see MapPlan's "gate_walls") and return its rocks in
## path order, each {"p": Vector2, "r": float, "kind": "end", "gap" or "int",
## "gap": gap index (gap rocks only), "far": true for the far rock of a gap}.
## `corridors` is the builder's list of lanes. Nothing is searched and no random
## number is used: the record's points are the whole answer. Along the wall's path
## (circular arcs through the points, bowed toward the jungle, a straight stretch
## where the record squares a gap) the rocks are: an end rock of radius
## MapBuilder.GATE_R on each outer end; two rocks of that radius at each gap, set
## so their edges are exactly the entrance's width apart; and between each two of
## these a run of interior rocks of the WALL_CYCLE radii, spaced evenly so the
## run ends exactly on its last fixed rock, each pushed WALL_OFFSET off the path
## (toward the jungle for odd places, toward the lane for even ones).
static func lay_wall(rec: Dictionary, corridors: Array) -> Array:
	var pts: Array = rec["points"]
	var gaps: Array = rec["gaps"]
	var square: Array = rec["square"]
	var n := pts.size()
	var nseg := n - 1
	var stretch: Array = []
	var jn: Array = []
	var s: Array = []
	for i in nseg:
		var st := square.has(i)
		stretch.append(st)
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[i + 1]
		if st:
			jn.append(Vector2.ZERO)
			s.append(0.0)
		else:
			jn.append(_wall_jungle_normal(p0, p1, corridors))
			s.append(minf(WALL_BOW * p0.distance_to(p1), WALL_BOW_CAP))
	var links: Array = []
	var widths: Array = []
	for g: Array in gaps:
		var e: Dictionary = MapLayout.ENTRANCES[int(g[2])]
		var a: Vector2 = e["lane"]
		var b: Vector2 = e["inside"]
		if int(g[1]) == 1:
			a = MapLayout.partner(a)
			b = MapLayout.partner(b)
		links.append([a, b])
		if not e.has("width"):
			push_error("MapBuilderPlan.lay_wall: entrance %s has no width" % str(g[0]))
			return []
		widths.append(float(e["width"]))
	var segs: Array = []
	var tt: Array = []
	var crossings: Array = []
	while true:
		segs = []
		for i in nseg:
			segs.append(_wall_seg(pts[i], pts[i + 1], float(s[i]), jn[i]))
		tt = [0.0]
		for sg: Dictionary in segs:
			tt.append(float(tt[tt.size() - 1]) + float(sg["len"]))
		crossings = []
		var bad: Array = []
		for k in gaps.size():
			var lk: Array = links[k]
			var cr := _wall_cross(segs, tt, lk[0], lk[1])
			if cr.is_empty():
				push_error("MapBuilderPlan.lay_wall: the link of gap %d of wall %s meets no segment" % [k, str(rec["id"])])
				return []
			crossings.append(cr)
			if (cr[2] as Vector2).distance_to(lk[1]) - WALL_Z6 < 0.0:
				bad.append(int(cr[3]))
		if bad.is_empty():
			break
		var cut := false
		for si: int in bad:
			if not bool(stretch[si]) and float(s[si]) > 0.0:
				s[si] = maxf(0.0, float(s[si]) - 10.0)
				cut = true
		if not cut:
			push_error("MapBuilderPlan.lay_wall: wall %s cannot keep a gap %d before its inside point" % [str(rec["id"]), int(WALL_Z6)])
			break
	var total: float = tt[tt.size() - 1]
	var junctions: Array = []
	for i in range(1, n - 1):
		if not square.has(i) and not square.has(i - 1):
			junctions.append(float(tt[i]))
	var fixed: Array = []
	fixed.append({"t": 0.0, "r": MapBuilder.GATE_R, "kind": "end", "gap": -1, "far": false})
	for k in gaps.size():
		var cr: Array = crossings[k]
		var t_g: float = cr[1]
		var t_near := 0.0
		var t_far := 0.0
		if bool(stretch[int(cr[3])]):
			t_near = float(tt[int(cr[3])])
			t_far = float(tt[int(cr[3]) + 1])
		else:
			var target: float = float(widths[k]) + 2.0 * MapBuilder.GATE_R
			var lo := 0.0
			var hi := minf(t_g, total - t_g)
			while hi - lo > 0.005:
				var mid := (lo + hi) * 0.5
				if _wall_point(segs, tt, t_g - mid).distance_to(_wall_point(segs, tt, t_g + mid)) < target:
					lo = mid
				else:
					hi = mid
			var h := (lo + hi) * 0.5
			t_near = t_g - h
			t_far = t_g + h
		fixed.append({"t": t_near, "r": MapBuilder.GATE_R, "kind": "gap", "gap": k, "far": false})
		fixed.append({"t": t_far, "r": MapBuilder.GATE_R, "kind": "gap", "gap": k, "far": true})
	fixed.append({"t": total, "r": MapBuilder.GATE_R, "kind": "end", "gap": -1, "far": false})
	# The runs: the end to the first near rock, a far rock to the next near rock,
	# the last far rock to the end.
	var run_pairs: Array = [[fixed[0], fixed[1]]]
	for k in range(gaps.size() - 1):
		run_pairs.append([fixed[2 + 2 * k], fixed[3 + 2 * k]])
	run_pairs.append([fixed[fixed.size() - 2], fixed[fixed.size() - 1]])
	var out: Array = []
	out.append(_wall_rock(segs, tt, fixed[0]))
	for ri in run_pairs.size():
		var fa: Dictionary = (run_pairs[ri] as Array)[0]
		var fb: Dictionary = (run_pairs[ri] as Array)[1]
		if ri > 0:
			out.append(_wall_rock(segs, tt, fa))
		var d_run: float = float(fb["t"]) - float(fa["t"])
		var ra: float = fa["r"]
		var rb: float = fb["r"]
		var m := 0
		var rads: Array = []
		var f := 1.0
		while true:
			rads = []
			for kk in range(1, m + 1):
				rads.append(float(WALL_CYCLE[kk % 6]))
			var chain: Array = [ra] + rads + [rb]
			var len_t := 0.0
			for i in chain.size() - 1:
				len_t += float(chain[i]) + float(chain[i + 1]) - 40.0
			if len_t >= d_run:
				f = d_run / len_t
				break
			m += 1
		if d_run < 150.0:
			m = 0
			rads = []
		var t := float(fa["t"])
		var prev := ra
		for kk in range(1, m + 1):
			var r: float = rads[kk - 1]
			t += (prev + r - 40.0) * f
			var p := _wall_point(segs, tt, t)
			var moved := true
			for jt: float in junctions:
				if absf(t - jt) < r:
					moved = false
			if moved:
				var way := 1.0 if kk % 2 == 1 else -1.0
				p += _wall_normal(segs, tt, t) * (WALL_OFFSET * way)
			out.append({"p": p, "r": r, "kind": "int", "gap": -1, "far": false})
			prev = r
		out.append(_wall_rock(segs, tt, fb))
	return out


## One fixed rock of a wall (an end rock or a gap rock) as the dictionary
## lay_wall() returns: its place on the path at `fixed["t"]`.
static func _wall_rock(segs: Array, tt: Array, fixed: Dictionary) -> Dictionary:
	return {"p": _wall_point(segs, tt, float(fixed["t"])), "r": float(fixed["r"]), "kind": fixed["kind"], "gap": fixed["gap"], "far": fixed["far"]}


## The segment of a wall path that holds path position `t` and the position within
## that segment: [segment index, offset].
static func _wall_locate(segs: Array, tt: Array, t: float) -> Array:
	t = clampf(t, 0.0, float(tt[tt.size() - 1]))
	for i in segs.size():
		if t <= float(tt[i + 1]) + 1e-9:
			return [i, t - float(tt[i])]
	return [segs.size() - 1, float((segs[segs.size() - 1] as Dictionary)["len"])]


## The point of a wall path at path position `t`.
static func _wall_point(segs: Array, tt: Array, t: float) -> Vector2:
	var at := _wall_locate(segs, tt, t)
	return _seg_point(segs[int(at[0])], float(at[1]))


## The jungle-side unit normal of a wall path at path position `t`.
static func _wall_normal(segs: Array, tt: Array, t: float) -> Vector2:
	var at := _wall_locate(segs, tt, t)
	return _seg_normal(segs[int(at[0])], float(at[1]))


## The unit normal, pointing to the jungle side, of the chord `p0` to `p1`: the
## side away from the nearest lane centre line seen from the chord's midpoint.
static func _wall_jungle_normal(p0: Vector2, p1: Vector2, corridors: Array) -> Vector2:
	var m := (p0 + p1) * 0.5
	var ch := (p1 - p0).normalized()
	var n := Vector2(-ch.y, ch.x)
	var best := Vector2.ZERO
	var bd := INF
	for c: Dictionary in corridors:
		var pl: PackedVector2Array = c["pts"]
		for i in pl.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(m, pl[i], pl[i + 1])
			var d := m.distance_to(q)
			if d < bd - 1e-9:
				bd = d
				best = q
	if n.dot(m - best) < 0.0:
		n = -n
	return n


## One segment of a wall path from `p0` to `p1`: a straight stretch when `s` is 0,
## else the minor circular arc through both points whose middle lies `s` from the
## chord's midpoint toward `jn`. A dictionary with "len" (its length) and what
## _seg_point() and _seg_cross() need.
static func _wall_seg(p0: Vector2, p1: Vector2, s: float, jn: Vector2) -> Dictionary:
	var c := p0.distance_to(p1)
	var seg := {"p0": p0, "p1": p1, "jn": jn, "straight": s < 1e-9}
	if s < 1e-9:
		seg["len"] = c
		seg["u"] = (p1 - p0) / c
		return seg
	var r := (c * c / 4.0 + s * s) / (2.0 * s)
	var ctr := (p0 + p1) * 0.5 - jn * (r - s)
	var th0 := atan2(p0.y - ctr.y, p0.x - ctr.x)
	var th1 := atan2(p1.y - ctr.y, p1.x - ctr.x)
	var d := th1 - th0
	while d > PI:
		d -= TAU
	while d <= -PI:
		d += TAU
	seg["R"] = r
	seg["C"] = ctr
	seg["th0"] = th0
	seg["sig"] = 1.0 if d > 0.0 else -1.0
	seg["span"] = absf(d)
	seg["len"] = r * absf(d)
	return seg


## The point of segment `seg` at offset `t` along it.
static func _seg_point(seg: Dictionary, t: float) -> Vector2:
	if bool(seg["straight"]):
		return (seg["p0"] as Vector2) + (seg["u"] as Vector2) * t
	var r: float = seg["R"]
	var th: float = float(seg["th0"]) + float(seg["sig"]) * t / r
	var ctr: Vector2 = seg["C"]
	return Vector2(ctr.x + r * cos(th), ctr.y + r * sin(th))


## The jungle-side unit normal of segment `seg` at offset `t` along it.
static func _seg_normal(seg: Dictionary, t: float) -> Vector2:
	if bool(seg["straight"]):
		return seg["jn"]
	var th: float = float(seg["th0"]) + float(seg["sig"]) * t / float(seg["R"])
	return Vector2(cos(th), sin(th))


## Where the link from `a` to `b` first meets segment `seg`: [u along the link,
## offset along the segment, the point], or an empty list when it does not.
static func _seg_cross(seg: Dictionary, a: Vector2, b: Vector2) -> Array:
	if bool(seg["straight"]):
		var p0: Vector2 = seg["p0"]
		var p1: Vector2 = seg["p1"]
		var r := b - a
		var sv := p1 - p0
		var den := r.cross(sv)
		if absf(den) < 1e-12:
			return []
		var u := (p0 - a).cross(sv) / den
		var v := (p0 - a).cross(r) / den
		if u >= -1e-9 and u <= 1.0 + 1e-9 and v >= -1e-9 and v <= 1.0 + 1e-9:
			var q := a + r * u
			return [u, p0.distance_to(q), q]
		return []
	var ctr: Vector2 = seg["C"]
	var rad: float = seg["R"]
	var dl := b - a
	var fv := a - ctr
	var qa := dl.dot(dl)
	var qb := 2.0 * fv.dot(dl)
	var qc := fv.dot(fv) - rad * rad
	var disc := qb * qb - 4.0 * qa * qc
	if disc < 0.0:
		return []
	var sq := sqrt(disc)
	var roots: Array = [(-qb - sq) / (2.0 * qa), (-qb + sq) / (2.0 * qa)]
	roots.sort()
	for u: float in roots:
		if u < -1e-9 or u > 1.0 + 1e-9:
			continue
		var q := a + dl * u
		var th := atan2(q.y - ctr.y, q.x - ctr.x)
		var rel: float = float(seg["sig"]) * (th - float(seg["th0"]))
		while rel < -1e-9:
			rel += TAU
		while rel >= TAU - 1e-9:
			rel -= TAU
		if rel <= float(seg["span"]) + 1e-9:
			return [u, rad * maxf(rel, 0.0), q]
	return []


## Where the link from `a` to `b` first meets the wall path (walking from `a`):
## [u, path position, the point, segment index], or an empty list.
static func _wall_cross(segs: Array, tt: Array, a: Vector2, b: Vector2) -> Array:
	var best: Array = []
	for i in segs.size():
		var r := _seg_cross(segs[i], a, b)
		if r.is_empty():
			continue
		if best.is_empty() or float(r[0]) < float(best[0]) - 1e-12:
			best = [r[0], float(tt[i]) + float(r[1]), r[2], i]
	return best

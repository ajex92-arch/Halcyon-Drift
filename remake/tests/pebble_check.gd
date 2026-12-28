extends Node
## WHAT THIS IS: the pebble check. Pebbles are the small, sight-free, unbreakable
## rocks that the new map's file lists under its optional "pebbles" key (radius
## about 50). This test prints the map's old rocks and the facts a placement
## script needs (lanes, bases, keep-clear circles, camps, turret sites, gate
## entrances, jungle roads, route links), and, when the map has pebbles, checks
## every pebble against the rules of its placement: every pebble has its half-turn
## partner, stands outside every exclusion zone, keeps its distance from every
## rock and every other pebble, is not sealed, and blocks no sight.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick (after
## world_setup has sealed the gaps) prints everything once and quits. It writes
## nothing to disk. Every number it prints is read from the running map, never from
## a list typed here, except the rule constants below, which a placement script
## shares. Before the pebbles exist (AsteroidField.pebble_from is missing or -1)
## all rocks count as old rocks and only the old-rock lines, the hashes and the
## inputs are printed.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=trace --test=pebble_check
## Without --map=trace it checks the standard map, which has no pebbles.
##
## HOW TO READ THE OUTPUT: INFO lines carry the constants and the map size. ROCK,
## OLDROCK_HASH and VISION_HASH describe the old rocks and the fog grid (they must
## stay the same when pebbles are added). LANE, BASE, KEEP, CAMP, SITE, ENTRANCE,
## ROAD and LINK are the placement inputs. With pebbles: PEBBLE lines, FAIL lines
## (pebble_partner, pebble_zone with the rule name, pebble_sealed, pebble_sight),
## DENSITY lines per quarter. The last line is RESULT pebble_check <n> failures; a
## run with no failure line ends "0 failures".
##
## WHO USES IT: the check list (a row per map) and the placement script, which reads
## this test's log.

## Smallest surface gap between a pebble and any old rock (rule R7).
const GAP_ROCK := 250.0
## Smallest distance between the centres of two pebbles (rule R8).
const D_MIN := 500.0
## Gap from a pebble's edge to a road or gate line, beyond the pebble's radius (R5).
const ROAD_CLEAR := 280.0
## Margin beyond a lane's half width and the pebble's radius (R2).
const LANE_MARGIN := 300.0
## Margin beyond the base clearing radius and the pebble's radius (R3).
const BASE_MARGIN := 300.0
## Margin beyond a keep-clear circle's radius and the pebble's radius (R4).
const KEEP_MARGIN := 100.0
## The radius around a camp that stays free of pebbles, before the margin (R4).
const CAMP_KEEP := 650.0
## Distance beyond the pebble's radius that a turret site or station keeps (R9).
const SITE_CLEAR := 400.0
## Margin beyond a route link's pad and the pebble's radius (R6).
const LINK_MARGIN := 4.0
## The cell size (world units) of the inner-jungle grid (R1).
const R1_CELL := 100.0

## The running match (set by setup()).
var world: World
## True once the check has run.
var _done := false
## How many FAIL lines were printed.
var _fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick; the first one does the whole check and quits.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Print one FAIL line and count it.
func _fail(text: String) -> void:
	_fails += 1
	print("FAIL ", text)


## Format a point as "(x.xx,y.yy)".
func _pt(p: Vector2) -> String:
	return "(%.2f,%.2f)" % [p.x, p.y]


## Distance from point `p` to the segment a-b.
func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 0.0:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Distance from point `p` to the polyline `pts`.
func _poly_dist(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for k in range(pts.size() - 1):
		best = minf(best, _seg_dist(p, pts[k], pts[k + 1]))
	if pts.size() == 1:
		best = p.distance_to(pts[0])
	return best


## The quarter name ("tl", "bl", "tr", "br") of a pebble at `p`: on Aurelian's side
## "tl" when x + y is under the map width, else "bl"; on Vhorr's side the partner
## quarter of the quarter of the point's half-turn partner.
func _quad(p: Vector2) -> String:
	if MapLayout.home_side(p) == 0:
		return "tl" if p.x + p.y < MapLayout.W else "bl"
	return MapLayout.partner_quad(_quad(MapLayout.partner(p)))


## The whole check: print, check, and print the result line.
func _run() -> void:
	var f := world.asteroids
	var pebble_from: int = int(f.get("pebble_from")) if "pebble_from" in f else -1
	var n_old: int = pebble_from if pebble_from >= 0 else f.pos.size()
	if f.pos.size() == 0:
		_fail("no rocks")
	print("INFO consts gap_rock %d d_min %d road_clear %d lane_margin %d base_margin %d keep_margin %d camp_keep %d site_clear %d link_margin %d" % [int(GAP_ROCK), int(D_MIN), int(ROAD_CLEAR), int(LANE_MARGIN), int(BASE_MARGIN), int(KEEP_MARGIN), int(CAMP_KEEP), int(SITE_CLEAR), int(LINK_MARGIN)])
	_print_old_rocks(n_old)
	_print_vision_hash()
	var inputs := _print_inputs()
	if pebble_from >= 0:
		_check_pebbles(pebble_from, n_old, inputs)
	var pebbles := 0 if pebble_from < 0 else f.pos.size() - pebble_from
	print("RESULT pebble_check %d failures; rocks %d; pebbles %d; links %d" % [_fails, n_old, pebbles, int(inputs["links"].size())])


## Print every old rock (index below `n_old`, after sealing) and the hash of them.
func _print_old_rocks(n_old: int) -> void:
	var f := world.asteroids
	var parts := PackedStringArray()
	for i in n_old:
		var is_node := 1 if f.node_rock[i] == 1 else 0
		print("ROCK %d %.2f %.2f r %.2f node %d" % [i, f.pos[i].x, f.pos[i].y, f.rad[i], is_node])
		var s := "%.2f,%.2f,%.3f,%d,%.4f" % [f.pos[i].x, f.pos[i].y, f.rad[i], f.node_rock[i], f.shade[i]]
		var poly: PackedVector2Array = f.outline[i]
		for q in poly:
			s += ";%.2f,%.2f" % [q.x, q.y]
		parts.append(s)
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update("\n".join(parts).to_utf8_buffer())
	print("OLDROCK_HASH %d %s" % [n_old, hc.finish().hex_encode()])


## Print the hash of the fog grid's blocked cells.
func _print_vision_hash() -> void:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(world.vision.blocked)
	print("VISION_HASH ", hc.finish().hex_encode())


## Print the placement inputs from the running map and return them in lists:
## {"lanes": [{half, pts}], "bases": [Vector2], "keeps": [{c, r}], "camps": [Vector2],
## "sites": [Vector2], "entrances": [[a, b]], "roads": [PackedVector2Array],
## "links": [{a, b, pad}]}.
func _print_inputs() -> Dictionary:
	var m := world.map
	var out := {"lanes": [], "bases": [], "keeps": [], "camps": [], "sites": [], "entrances": [], "roads": [], "links": []}
	for id: String in m.lanes:
		var pts: PackedVector2Array = m.lanes[id]
		var s := "LANE %s half %d" % [id, int(m.lane_half[id])]
		for q in pts:
			s += " " + _pt(q)
		print(s)
		out["lanes"].append({"half": float(m.lane_half[id]), "pts": pts})
	for t in m.mothership_pos.size():
		var bp: Vector2 = m.mothership_pos[t]
		print("BASE %d %s clear %d" % [t, _pt(bp), int(MapLayout.BASE_CLEAR_RADIUS)])
		out["bases"].append(bp)
	for k: Dictionary in MapLayout.KEEP_CLEAR:
		var kc: Vector2 = k["pos"]
		for c in [kc, MapLayout.partner(kc)]:
			print("KEEP %s r %d" % [_pt(c), int(k["r"])])
			out["keeps"].append({"c": c, "r": float(k["r"])})
	for c: Dictionary in m.camps:
		print("CAMP %s %s" % [str(c["id"]), _pt(c["pos"])])
		out["camps"].append(c["pos"])
	for nd: Dictionary in m.nodes:
		if str(nd["kind"]) in ["outer", "inner", "inhibitor"]:
			print("SITE ", _pt(nd["pos"]))
			out["sites"].append(nd["pos"])
	for st: Dictionary in MapLayout.PLAN_STATIONS:
		var sp: Vector2 = st["pos"]
		for c in [sp, MapLayout.partner(sp)]:
			print("SITE ", _pt(c))
			out["sites"].append(c)
	for e in m.entrances.size():
		var en: Dictionary = m.entrances[e]
		print("ENTRANCE e%d %s %s" % [e, _pt(en["lane"]), _pt(en["inside"])])
		out["entrances"].append([en["lane"], en["inside"]])
	for r in m.jungle_paths.size():
		var jp: PackedVector2Array = m.jungle_paths[r]
		var s2 := "ROAD %d" % r
		for q in jp:
			s2 += " " + _pt(q)
		print(s2)
		out["roads"].append(jp)
	var radii: Dictionary = preload("res://tests/lib/map_check_choke.gd").ship_radii()
	var route := m.route
	for a in route.adj.size():
		for e: Array in route.adj[a]:
			var b: int = e[0]
			if b < a:
				continue
			var lvl := int(e[3])
			var pad: float = radii["strike"] if lvl == 0 else (radii["corvette_max"] if lvl == 1 else (radii["capital"] if lvl == 3 else radii["corvette"]))
			print("LINK %d %d %s %s level %d pad %d" % [a, b, _pt(route.pos[a]), _pt(route.pos[b]), lvl, roundi(pad)])
			out["links"].append({"a": route.pos[a], "b": route.pos[b], "pad": pad})
	print("INFO map w %d h %d symmetry %s" % [int(MapLayout.W), int(MapLayout.H), MapLayout.SYMMETRY])
	return out


## The outer cells of the R1 grid: every cell joined to the map border through
## cells that are not in a lane corridor and not in a base clearing. Returns a
## PackedByteArray (1 = outer), indexed x + y * cols; `cols` is set in `dims`.
func _outer_cells(inputs: Dictionary, dims: Vector2i) -> PackedByteArray:
	var cols := dims.x
	var rows := dims.y
	var free := PackedByteArray()
	free.resize(cols * rows)
	for cy in rows:
		for cx in cols:
			var c := Vector2((float(cx) + 0.5) * R1_CELL, (float(cy) + 0.5) * R1_CELL)
			free[cx + cy * cols] = 1 if _in_jungle_cell(c, inputs) else 0
	var outer := PackedByteArray()
	outer.resize(cols * rows)
	var stack: Array[int] = []
	for cx in cols:
		stack.append(cx)
		stack.append(cx + (rows - 1) * cols)
	for cy in rows:
		stack.append(cy * cols)
		stack.append(cols - 1 + cy * cols)
	while not stack.is_empty():
		var k: int = stack.pop_back()
		if outer[k] == 1 or free[k] == 0:
			continue
		outer[k] = 1
		var x := k % cols
		var y := k / cols
		if x > 0:
			stack.append(k - 1)
		if x < cols - 1:
			stack.append(k + 1)
		if y > 0:
			stack.append(k - cols)
		if y < rows - 1:
			stack.append(k + cols)
	return outer


## Is the point `c` outside every lane corridor and every base clearing?
func _in_jungle_cell(c: Vector2, inputs: Dictionary) -> bool:
	for l: Dictionary in inputs["lanes"]:
		if _poly_dist(c, l["pts"]) < float(l["half"]):
			return false
	for bp: Vector2 in inputs["bases"]:
		if c.distance_to(bp) < MapLayout.BASE_CLEAR_RADIUS:
			return false
	return true


## Check every pebble (index `pebble_from` on) against its rules and print the lines.
func _check_pebbles(pebble_from: int, n_old: int, inputs: Dictionary) -> void:
	var f := world.asteroids
	var total := f.pos.size()
	# Step 1: the partner pairs, in file order.
	var k := pebble_from
	while k < total:
		var p: Vector2 = f.pos[k]
		var q := MapLayout.partner(p)
		if p.distance_to(q) > 1.0:
			if k + 1 >= total or f.pos[k + 1].distance_to(q) > 0.01 or absf(f.rad[k + 1] - f.rad[k]) > 0.01:
				_fail("pebble_partner %d" % k)
			k += 2
		else:
			k += 1
	# Step 2: the rules, pebble by pebble.
	var dims := Vector2i(int(ceil(MapLayout.W / R1_CELL)), int(ceil(MapLayout.H / R1_CELL)))
	var outer := _outer_cells(inputs, dims)
	var quads := {"tl": 0, "bl": 0, "tr": 0, "br": 0}
	for i in range(pebble_from, total):
		var p: Vector2 = f.pos[i]
		var r: float = f.rad[i]
		var q := _quad(p)
		quads[q] = int(quads[q]) + 1
		print("PEBBLE %d %.2f %.2f r %.2f quad %s" % [i, p.x, p.y, r, q])
		for rule in _broken_rules(i, p, r, pebble_from, n_old, inputs, outer, dims):
			_fail("pebble_zone %d %s" % [i, rule])
		_check_sealed_and_sight(i, p, r, n_old)
	for q: String in ["tl", "bl", "tr", "br"]:
		print("DENSITY %s pebbles %d" % [q, int(quads[q])])


## The names of the rules that pebble `i` (at `p`, radius `r`) breaks, in order.
func _broken_rules(i: int, p: Vector2, r: float, pebble_from: int, n_old: int, inputs: Dictionary, outer: PackedByteArray, dims: Vector2i) -> PackedStringArray:
	var f := world.asteroids
	var bad := PackedStringArray()
	# R1: the pebble's own cell must be inner jungle.
	var cx := clampi(int(p.x / R1_CELL), 0, dims.x - 1)
	var cy := clampi(int(p.y / R1_CELL), 0, dims.y - 1)
	if outer[cx + cy * dims.x] == 1 or not _in_jungle_cell(Vector2((float(cx) + 0.5) * R1_CELL, (float(cy) + 0.5) * R1_CELL), inputs):
		bad.append("inner")
	for l: Dictionary in inputs["lanes"]:
		if _poly_dist(p, l["pts"]) < float(l["half"]) + LANE_MARGIN + r:
			bad.append("lane")
			break
	for bp: Vector2 in inputs["bases"]:
		if p.distance_to(bp) < MapLayout.BASE_CLEAR_RADIUS + BASE_MARGIN + r:
			bad.append("base")
			break
	for kp: Dictionary in inputs["keeps"]:
		if p.distance_to(kp["c"]) < float(kp["r"]) + KEEP_MARGIN + r:
			bad.append("keep")
			break
	for cp: Vector2 in inputs["camps"]:
		if p.distance_to(cp) < CAMP_KEEP + KEEP_MARGIN + r:
			bad.append("camp")
			break
	for road: PackedVector2Array in inputs["roads"]:
		if _poly_dist(p, road) < ROAD_CLEAR + r:
			bad.append("road")
			break
	for en: Array in inputs["entrances"]:
		if _seg_dist(p, en[0], en[1]) < ROAD_CLEAR + r:
			bad.append("gate")
			break
	for ln: Dictionary in inputs["links"]:
		var a: Vector2 = ln["a"]
		var b: Vector2 = ln["b"]
		if world.map.in_open_lane((a + b) * 0.5):
			continue
		if _seg_dist(p, a, b) < float(ln["pad"]) + r + LINK_MARGIN:
			bad.append("link")
			break
	for j in n_old:
		if p.distance_to(f.pos[j]) - r - f.rad[j] < GAP_ROCK:
			bad.append("rock_gap")
			break
	for j in range(pebble_from, f.pos.size()):
		if j != i and p.distance_to(f.pos[j]) < D_MIN:
			bad.append("spacing")
			break
	for sp: Vector2 in inputs["sites"]:
		if p.distance_to(sp) < SITE_CLEAR + r:
			bad.append("site")
			break
	return bad


## Check that pebble `i` kept the radius from the file (no sealing) and that its
## fog cell is not blocked by the pebble itself.
func _check_sealed_and_sight(i: int, p: Vector2, r: float, n_old: int) -> void:
	var f := world.asteroids
	var want: float = float(world.map.rock_r[i])
	if absf(r - want) > 0.001:
		_fail("pebble_sealed %d" % i)
	var v := world.vision
	var cell: int = v.cell_of(p)
	if v.blocked[cell] != 1:
		return
	# The cell is blocked: some old rock must block it by the fog rule.
	var cx := cell % v.cols
	var cy := cell / v.cols
	var centre := Vector2((float(cx) + 0.5) * v.cell, (float(cy) + 0.5) * v.cell)
	for j in n_old:
		if f.alive[j] == 0:
			continue
		if centre.distance_to(f.pos[j]) < f.rad[j] * 0.9:
			return
		if f.rad[j] > 60.0 and v.cell_of(f.pos[j]) == cell:
			return
	_fail("pebble_sight %d" % i)

extends Node
## WHAT THIS IS: the check of the compose step and of the store of fitted hulls of the alien look (the red team's drawing, the Vhorr hulls
## drawn by CinderPaint; CD1 slice 2, second piece). CinderPaint.compose() merges extra pieces into a hull's outline and plates and prepares
## the whole; CinderPaint.fitted_hull() keeps the result by hull id, fit key and state in the painter's own store; the key texts are
## DrawCache.fit_cache_key() and its state DrawCache.STATE_FIT, which the game already has (made with the amber painter's half).
## No part piece exists in the game yet, so this file defines ONE stand-in piece (a thin box that runs from inside the nose to two units
## beyond it, kind module) that is used only here: never in a data table, never fitted, never on sale. It prints
## "cinder_compose_check: FAIL <what>" for each difference, one "cinder_compose_check: REACHED ..." line, then
## "cinder_compose_check: N checks, K failures" (and, only when K is 0, "cinder_compose_check: 0 failures").
##
## HOW IT WORKS: it builds the normal match and freezes it, but it reads and changes no match state and draws nothing: it reads the
## prepared shapes (CinderPaint) and the data tables. The new functions are named only through _script_has and _static_call, so the test
## runs on a game that has none of them (every check but the two controls (f) is then red, with a FAIL line and no script error).
## EXPECTED_CHECKS is the number of checks the run must make: (a) 20 + (b) 10 + (c) 20 + (d) 8 + (e) 2 + (f) 2 = 62. A different count is
## itself a failure.
## (a) compose with no extra piece gives the hull's own shape, as bytes and polygon by polygon, on each of the ten hulls; (b) an empty fit
## key answers hull(id) itself and stores nothing, on each hull; (c) with the stand-in the composed shape has the plate, both outlines
## reach two units further at the nose and nothing else moves, on each strike craft; (d) the store: a first fit is composed once, the same
## key is answered from the store, another fit key, hull or state is another entry, a stored shape is what compose makes, the plain shape is
## untouched and the amber painter's store is not touched; (e) a mirrored piece and a piece that lies apart; (f) two controls that hold on
## the unchanged game.
## It proves the shapes equal; it is no pixel proof (a determinism run with drawing on only shows that play is unchanged).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=cinder_compose_check
##
## WHO USES IT: remake/scripts/main.gd loads it for --test=cinder_compose_check; a check list may run it. It only reads: the match stands still.

## The painter script, named by path (see HOW IT WORKS).
const PAINTER := "res://scripts/entities/cinder_paint.gd"
## The id of the one stand-in piece (it exists in this file only).
const STAND_IN := "standin_pod"
## Two fit keys, in the text DrawCache.fit_key makes for a real build (slot=part, sorted, joined by commas).
const FIT_A := "engine=engines"
const FIT_B := "engine=engines,reactor=capacitor"
## How many checks one run must make (counted from this file: 20 + 10 + 20 + 8 + 2 + 2).
const EXPECTED_CHECKS := 62

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## How many times a stand-in maker was asked for its piece (the store's misses).
var _made := 0
## How many calls were really made, for the REACHED line.
var _reached := {"empty": 0, "merged": 0, "fitted": 0}


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("cinder_compose_check: FAIL %s" % what)


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_group_control()
	_group_empty()
	_group_empty_fit()
	_group_merge()
	_group_store()
	_group_edge()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("cinder_compose_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("cinder_compose_check: REACHED empty-fit composes %d, stand-in merges %d, fitted_hull calls %d" % [_reached["empty"], _reached["merged"], _reached["fitted"]])
	print("cinder_compose_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("cinder_compose_check: 0 failures")
	get_tree().quit()


## Does the script at `path` have a function called `fname` (a static one counts)? The new statics are named only through this and
## _static_call, so that the test parses on code that does not have them yet and prints FAIL lines there.
func _script_has(path: String, fname: String) -> bool:
	var sc := load(path) as GDScript
	if sc == null:
		return false
	for m: Dictionary in sc.get_script_method_list():
		if str(m.get("name", "")) == fname:
			return true
	return false


## Call the static function `fname` of the script at `path` with `args`; null when the script has no such function.
func _static_call(path: String, fname: String, args: Array) -> Variant:
	if not _script_has(path, fname):
		return null
	return (load(path) as GDScript).callv(fname, args)


## How many fitted hulls the Vhorr store holds (-1 when the painter has no store yet).
func _cache_size() -> int:
	var v: Variant = _static_call(PAINTER, "fit_cache_size", [])
	return int(v) if v != null else -1


## Are `a` and `b` both there and equal as bytes (every key, in order, every packed array)?
func _bytes_equal(a: Variant, b: Variant) -> bool:
	return a != null and b != null and var_to_bytes(a) == var_to_bytes(b)


## Do shapes `a` and `b` have the same outline, simple outline and plates, polygon by polygon?
func _same_polys(a: Variant, b: Dictionary) -> bool:
	if not (a is Dictionary):
		return false
	var da: Dictionary = a
	if da["sil"] != b["sil"] or da["lo"] != b["lo"]:
		return false
	var pa: Array = da["parts"]
	var pb: Array = b["parts"]
	if pa.size() != pb.size():
		return false
	for i in pa.size():
		if pa[i]["fill"] != pb[i]["fill"] or int(pa[i]["shade"]) != int(pb[i]["shade"]):
			return false
	return true


## The table of hull `hid` in CinderShapes (the Fighter's for an unknown id, as CinderPaint.hull does).
func _table(hid: String) -> Dictionary:
	var t: Dictionary = CinderShapes.HULLS.get(hid, CinderShapes.HULLS[Ships.DEFAULT_HULL])
	return t


## The ids of the strike craft (size class 0) of Ships.ORDER, in order.
func _strike() -> Array:
	var out: Array = []
	for hid: String in Ships.ORDER:
		if int(Ships.HULLS[hid]["size"]) == 0:
			out.append(hid)
	return out


## The box that holds every point of a polygon.
func _box(poly: PackedVector2Array) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p: Vector2 in poly:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return Rect2(lo, hi - lo)


## Is box `b` the box `a` with its nose end (the highest x) two units further and the other three sides where they were?
func _reach(a: Rect2, b: Rect2) -> bool:
	return absf(b.end.x - (a.end.x + 2.0)) < 0.01 and absf(b.position.x - a.position.x) < 0.01 and absf(b.position.y - a.position.y) < 0.01 and absf(b.end.y - a.end.y) < 0.01


## Is box `b` the box `a`, side by side?
func _same_box(a: Rect2, b: Rect2) -> bool:
	return absf(b.end.x - a.end.x) < 0.01 and absf(b.position.x - a.position.x) < 0.01 and absf(b.position.y - a.position.y) < 0.01 and absf(b.end.y - a.end.y) < 0.01


## The stand-in piece for hull `hid`: a box from 8 units inside the hull's nose to 2 units beyond it and 1 unit wide (so it starts inside
## the outline even where the nose is notched, and the merged outline grows by exactly two units at the nose), written in the winding of the
## hull's outline. A piece in the shape of the pieces of AurelianShapes.
func _pod(hid: String) -> Dictionary:
	var rec: Dictionary = CinderPaint.hull(hid)
	var sil: PackedVector2Array = rec["sil"]
	var x_max := _box(sil).end.x
	var pts: Array = [Vector2(-8.0, -0.5), Vector2(2.0, -0.5), Vector2(2.0, 0.5), Vector2(-8.0, 0.5)]
	if Geometry2D.is_polygon_clockwise(PackedVector2Array(pts)) != Geometry2D.is_polygon_clockwise(sil):
		pts.reverse()
	return {"id": STAND_IN, "kind": "module", "shade": 1, "attach": Vector2(x_max, 0.0), "mirror": false, "pts": pts}


## The maker the store asks for the pieces of a fit on a miss: counts the ask and gives the stand-in for hull `hid`.
func _make_pod(hid: String) -> Array:
	_made += 1
	return [_pod(hid)]


## Group (f): 2 checks, controls that hold on the unchanged game: the strike craft are the Scout, Fighter, Lance Fighter and Bomber, and
## every hull of Ships.ORDER has its own Vhorr table.
func _group_control() -> void:
	_expect(_strike() == ["scout", "fighter", "lance", "bomber"], "(f) the strike craft of Ships.ORDER are the scout, fighter, lance and bomber")
	var all_there := true
	for hid: String in Ships.ORDER:
		all_there = all_there and CinderShapes.HULLS.has(hid)
	_expect(all_there, "(f) every hull of Ships.ORDER has a Vhorr table in CinderShapes")


## Group (a): 20 checks, two on each hull of Ships.ORDER. Compose with no extra piece gives the hull's own prepared shape: as bytes (every
## key and every packed array, so every point, triangle and colour the painter draws from) and polygon by polygon (the outline, the simple
## outline and each plate).
func _group_empty() -> void:
	for hid: String in Ships.ORDER:
		var raw: Dictionary = _table(hid)
		var own: Dictionary = CinderPaint.hull(hid)
		var made: Variant = _static_call(PAINTER, "compose", [raw, []])
		if made != null:
			_reached["empty"] += 1
		_expect(_bytes_equal(made, own), "(a) %s: compose with no extra piece is the hull's own prepared shape" % hid)
		_expect(_same_polys(made, own), "(a) %s: compose with no extra piece has the same outline, simple outline and plates, polygon by polygon" % hid)


## Group (b): 10 checks, one on each hull. An empty fit key answers the hull's own shape, asks for no piece and stores nothing.
func _group_empty_fit() -> void:
	for hid: String in Ships.ORDER:
		var made_before := _made
		var size_before := _cache_size()
		var rec: Variant = _static_call(PAINTER, "fitted_hull", [hid, "", _make_pod.bind(hid), DrawCache.STATE_FIT])
		if rec != null:
			_reached["fitted"] += 1
		_expect(rec is Dictionary and is_same(rec, CinderPaint.hull(hid)) and _made == made_before and _cache_size() == size_before, "(b) %s: an empty fit key answers the hull's own shape, asks for no piece and stores nothing" % hid)


## Group (c): 20 checks, five on each strike craft. With the stand-in piece the composed shape has one more plate, the plate being the piece
## in its place and shade and part of the picture; the merged outline and the simple outline each grow by the stand-in's two units at the
## nose and keep their other three sides; the engine lights, veins and jets are as they were; the hull's own shape and table are untouched.
func _group_merge() -> void:
	for hid: String in _strike():
		var raw: Dictionary = _table(hid)
		var own: Dictionary = CinderPaint.hull(hid)
		var snap := var_to_bytes(own)
		var parts_n := (raw["parts"] as Array).size()
		var sil_n := (raw["sil"] as Array).size()
		var lo_n := (raw["lo"] as Array).size()
		var pod := _pod(hid)
		var made: Variant = _static_call(PAINTER, "compose", [raw, [pod]])
		var m: Dictionary = made if made is Dictionary else {}
		if not m.is_empty():
			_reached["merged"] += 1
		var at: Vector2 = pod["attach"]
		var want := PackedVector2Array()
		for p: Vector2 in (pod["pts"] as Array):
			want.append(at + p)
		var own_plates: Array = own["parts"]
		var plates: Array = m.get("parts", [])
		var ok1: bool = not m.is_empty() and plates.size() == own_plates.size() + 1 and int(plates.back()["shade"]) == int(pod["shade"]) and plates.back()["fill"] == want and (m["body_idx"] as PackedInt32Array).size() > (own["body_idx"] as PackedInt32Array).size()
		_expect(ok1, "(c) %s: the stand-in is one more plate, of its shade and place, and part of the picture" % hid)
		var ok2 := false
		var ok3 := false
		if not m.is_empty():
			ok2 = _reach(_box(own["sil"] as PackedVector2Array), _box(m["sil"] as PackedVector2Array)) and absf(float(m["len"]) - (float(own["len"]) + 2.0)) < 0.01 and m["sil"] != own["sil"]
			ok3 = _reach(_box(own["lo"] as PackedVector2Array), _box(m["lo"] as PackedVector2Array)) and m["lo"] != own["lo"]
		_expect(ok2, "(c) %s: the merged outline reaches two units further at the nose and starts where it did" % hid)
		_expect(ok3, "(c) %s: the simple outline reaches two units further at the nose and starts where it did" % hid)
		var ok4: bool = not m.is_empty() and m["glow"] == own["glow"] and m["nozzles"] == own["nozzles"] and m["jet"] == own["jet"] and var_to_bytes(m["veins"]) == var_to_bytes(own["veins"]) and float(m["body"]) == float(own["body"])
		_expect(ok4, "(c) %s: the engine lights, veins and jets stay as they were" % hid)
		var ok5: bool = not m.is_empty() and var_to_bytes(CinderPaint.hull(hid)) == snap and (raw["parts"] as Array).size() == parts_n and (raw["sil"] as Array).size() == sil_n and (raw["lo"] as Array).size() == lo_n
		_expect(ok5, "(c) %s: the hull's own shape and table are untouched by compose" % hid)


## Group (d): 8 checks on the store, on the Fighter and the Scout. Each step is judged by what it changed (the asks of the maker and the
## size of the store), so the checks do not depend on one another's counts.
func _group_store() -> void:
	var own: Dictionary = CinderPaint.hull("fighter")
	var snap := var_to_bytes(own)
	var st := DrawCache.STATE_FIT
	var mk_f := _make_pod.bind("fighter")
	var mk_s := _make_pod.bind("scout")
	var amber0 := AurelianPaint.fit_cache_size()
	var m0 := _made
	var n0 := _cache_size()
	var a1: Variant = _static_call(PAINTER, "fitted_hull", ["fighter", FIT_A, mk_f, st])
	var m1 := _made
	var n1 := _cache_size()
	var a2: Variant = _static_call(PAINTER, "fitted_hull", ["fighter", FIT_A, mk_f, st])
	var m2 := _made
	var n2 := _cache_size()
	var a3: Variant = _static_call(PAINTER, "fitted_hull", ["fighter", FIT_B, mk_f, st])
	var m3 := _made
	var n3 := _cache_size()
	var a4: Variant = _static_call(PAINTER, "fitted_hull", ["scout", FIT_A, mk_s, st])
	var m4 := _made
	var n4 := _cache_size()
	var a5: Variant = _static_call(PAINTER, "fitted_hull", ["fighter", FIT_A, mk_f, st + 1])
	var m5 := _made
	var n5 := _cache_size()
	for a: Variant in [a1, a2, a3, a4, a5]:
		if a != null:
			_reached["fitted"] += 1
	_expect(a1 is Dictionary and m1 == m0 + 1 and n1 == n0 + 1 and (a1["parts"] as Array).size() == (own["parts"] as Array).size() + 1, "(d) the first fit of a hull is composed once, with its piece, and stored")
	_expect(a1 is Dictionary and is_same(a1, a2) and m2 == m1 and n2 == n1, "(d) the same hull, fit key and state is answered from the store: no piece asked for, nothing new stored, the same shape")
	_expect(a3 is Dictionary and not is_same(a3, a1) and m3 == m2 + 1 and n3 == n2 + 1, "(d) another fit key on the same hull is another stored shape")
	_expect(a4 is Dictionary and not is_same(a4, a1) and m4 == m3 + 1 and n4 == n3 + 1, "(d) the same fit key on another hull is another stored shape")
	_expect(a5 is Dictionary and not is_same(a5, a1) and m5 == m4 + 1 and n5 == n4 + 1, "(d) the same hull and fit key in another state is another stored shape")
	var fresh: Variant = _static_call(PAINTER, "compose", [_table("fighter"), [_pod("fighter")]])
	_expect(a2 is Dictionary and _bytes_equal(a2, fresh), "(d) a stored shape is what compose makes of the same piece")
	_expect(a1 is Dictionary and var_to_bytes(CinderPaint.hull("fighter")) == snap, "(d) the plain shape of the hull is untouched by the store")
	_expect(a1 is Dictionary and (a1 as Dictionary).has("body_pts") and not (a1 as Dictionary).has("pts") and AurelianPaint.fit_cache_size() == amber0, "(d) the Vhorr store is its own: a Vhorr shape, and the amber store is not touched")


## Group (e): 2 checks on the Fighter, on the two ways a piece can be placed that the stand-in does not take: a mirrored piece (placed
## twice, the port copy with y turned over and its points in the other order) and a piece that lies apart from the outline.
func _group_edge() -> void:
	var raw: Dictionary = _table("fighter")
	var own: Dictionary = CinderPaint.hull("fighter")
	var own_plates: Array = own["parts"]
	var wing := {"id": "standin_wing", "kind": "module", "shade": 2, "attach": Vector2(0.0, 1.0), "mirror": true, "pts": [Vector2(-2.0, -0.4), Vector2(2.0, -0.4), Vector2(2.0, 0.4), Vector2(-2.0, 0.4)]}
	var made1: Variant = _static_call(PAINTER, "compose", [raw, [wing]])
	var m1: Dictionary = made1 if made1 is Dictionary else {}
	if not m1.is_empty():
		_reached["merged"] += 1
	var starboard := PackedVector2Array()
	var port := PackedVector2Array()
	for p: Vector2 in (wing["pts"] as Array):
		starboard.append(Vector2(0.0, 1.0) + p)
		port.append(Vector2(p.x, -(1.0 + p.y)))
	port.reverse()
	var plates1: Array = m1.get("parts", [])
	var ok1: bool = not m1.is_empty() and plates1.size() == own_plates.size() + 2 and plates1[plates1.size() - 2]["fill"] == starboard and plates1[plates1.size() - 1]["fill"] == port and int(plates1.back()["shade"]) == 2 and _same_box(_box(own["sil"] as PackedVector2Array), _box(m1["sil"] as PackedVector2Array))
	_expect(ok1, "(e) a mirrored piece is placed twice, the port copy turned over and running the other way round")
	var far := _pod("fighter")
	var at: Vector2 = far["attach"]
	far["attach"] = Vector2(at.x + 30.0, 0.0)
	var made2: Variant = _static_call(PAINTER, "compose", [raw, [far]])
	var m2: Dictionary = made2 if made2 is Dictionary else {}
	if not m2.is_empty():
		_reached["merged"] += 1
	var plates2: Array = m2.get("parts", [])
	var ok2: bool = not m2.is_empty() and plates2.size() == own_plates.size() + 1 and m2["sil"] == own["sil"] and m2["lo"] == own["lo"] and absf(float(m2["len"]) - float(own["len"])) < 0.01
	_expect(ok2, "(e) a piece that lies apart leaves both outlines as they were and is still one more plate")

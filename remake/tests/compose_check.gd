extends Node
## WHAT THIS IS: the check of the compose step and of the store of fitted hulls of the steel look (the amber team's drawing; CD1 slice 2,
## first piece). AurelianPaint.compose() adds extra pieces to a hull's own pieces and prepares the whole; AurelianPaint.fitted_hull()
## keeps the result by hull id, fit key and state; DrawCache.fit_key(), DrawCache.fit_cache_key() and DrawCache.STATE_FIT name them.
## No part piece exists in the game yet, so this file defines ONE stand-in piece (a small box at the nose, kind module) that is used
## only here: never in a data table, never fitted, never on sale. It prints "compose_check: FAIL <what>" for each difference, one
## "compose_check: REACHED ..." line, then "compose_check: N checks, K failures" (and, only when K is 0, "compose_check: 0 failures").
##
## HOW IT WORKS: it builds the normal match and freezes it, but it reads and changes no match state and draws nothing: it reads the
## prepared records (AurelianPaint), the data tables and the pure key functions. The new functions are named only through
## _script_has and _static_call and the new constants only through the script's constant map, so the test runs on a game that has
## none of them (every check but the control (f) is then red, with a FAIL line and no script error). EXPECTED_CHECKS is the number
## of checks the run must make: (a) 8 + (b) 20 + (c) 10 + (d) 12 + (e) 7 + (f) 1 = 58. A different count is itself a failure.
## (a) the key texts; (b) compose with no extra piece gives the hull's own record, as bytes and polygon by polygon, on each of the ten
## hulls; (c) an empty fit key answers hull(id) itself and stores nothing, on each hull; (d) with the stand-in the composed record has
## the piece, the outline reaches two units further at the nose and nothing else moves, on each strike craft; (e) the store: a first
## fit is composed once, the same key is answered from the store, another fit key, hull or state is another entry, a stored record
## is what compose makes, the plain record is untouched; (f) a control that holds on the unchanged game.
## It proves the records equal; it is no pixel proof (a determinism run with drawing on only shows that play is unchanged).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=compose_check
##
## WHO USES IT: remake/scripts/main.gd loads it for --test=compose_check; a check list may run it. It only reads: the match stands still.

## The painter and the cache scripts, named by path (see HOW IT WORKS).
const PAINTER := "res://scripts/entities/aurelian_paint.gd"
const CACHE := "res://scripts/entities/draw_cache.gd"
## The id of the one stand-in piece (it exists in this file only).
const STAND_IN := "standin_pod"
## Two fit keys, in the text DrawCache.fit_key makes for a real build (slot=part, sorted, joined by commas).
const FIT_A := "engine=engines"
const FIT_B := "engine=engines,reactor=capacitor"
## How many checks one run must make (counted from this file: 8 + 20 + 10 + 12 + 7 + 1).
const EXPECTED_CHECKS := 58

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
		print("compose_check: FAIL %s" % what)


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_group_control()
	_group_keys()
	_group_empty()
	_group_empty_fit()
	_group_merge()
	_group_store()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("compose_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("compose_check: REACHED empty-fit composes %d, stand-in merges %d, fitted_hull calls %d" % [_reached["empty"], _reached["merged"], _reached["fitted"]])
	print("compose_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("compose_check: 0 failures")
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


## The integer constant `cname` of the script at `path` (-1 when it has none).
func _const(path: String, cname: String) -> int:
	var consts: Dictionary = (load(path) as Script).get_script_constant_map()
	return int(consts.get(cname, -1))


## How many fitted hulls the store holds (-1 when the painter has no store yet).
func _cache_size() -> int:
	var v: Variant = _static_call(PAINTER, "fit_cache_size", [])
	return int(v) if v != null else -1


## Is `v` the text `want`?
func _is_text(v: Variant, want: String) -> bool:
	return typeof(v) == TYPE_STRING and String(v) == want


## Are `a` and `b` both there and equal as bytes (every key, in order, every packed array)?
func _bytes_equal(a: Variant, b: Variant) -> bool:
	return a != null and b != null and var_to_bytes(a) == var_to_bytes(b)


## Do records `a` and `b` have the same outline and the same placed pieces, polygon by polygon?
func _same_polys(a: Variant, b: Dictionary) -> bool:
	if not (a is Dictionary):
		return false
	var da: Dictionary = a
	if da["sil"] != b["sil"]:
		return false
	var pa: Array = da["pieces"]
	var pb: Array = b["pieces"]
	if pa.size() != pb.size():
		return false
	for i in pa.size():
		if str(pa[i]["id"]) != str(pb[i]["id"]) or pa[i]["pts"] != pb[i]["pts"]:
			return false
	return true


## The ids of the strike craft (size class 0) of Ships.ORDER, in order.
func _strike() -> Array:
	var out: Array = []
	for hid: String in Ships.ORDER:
		if int(Ships.HULLS[hid]["size"]) == 0:
			out.append(hid)
	return out


## The lowest and highest x of a polygon, as Vector2(lowest, highest).
func _x_range(poly: PackedVector2Array) -> Vector2:
	var lo := INF
	var hi := -INF
	for p: Vector2 in poly:
		lo = minf(lo, p.x)
		hi = maxf(hi, p.x)
	return Vector2(lo, hi)


## The stand-in piece for hull `hid`: a box from one unit inside the hull's nose to two units beyond it (so it overlaps the hull and
## the merged outline grows by exactly two units), written in the winding of the hull's first piece. A piece in the shape of the
## pieces of AurelianShapes.
func _pod(hid: String) -> Dictionary:
	var rec: Dictionary = AurelianPaint.hull(hid)
	var x_max := (_x_range(rec["sil"] as PackedVector2Array)).y
	var pts: Array = [Vector2(-1.0, -1.0), Vector2(2.0, -1.0), Vector2(2.0, 1.0), Vector2(-1.0, 1.0)]
	var first: PackedVector2Array = (rec["pieces"] as Array)[0]["pts"]
	if Geometry2D.is_polygon_clockwise(PackedVector2Array(pts)) != Geometry2D.is_polygon_clockwise(first):
		pts.reverse()
	return {"id": STAND_IN, "kind": "module", "shade": 1, "attach": Vector2(x_max, 0.0), "mirror": false, "pts": pts}


## The maker the store asks for the pieces of a fit on a miss: counts the ask and gives the stand-in for hull `hid`.
func _make_pod(hid: String) -> Array:
	_made += 1
	return [_pod(hid)]


## Group (f): 1 check, a control that holds on the unchanged game: the strike craft are the Scout, Fighter, Lance Fighter and Bomber.
func _group_control() -> void:
	_expect(_strike() == ["scout", "fighter", "lance", "bomber"], "(f) the strike craft of Ships.ORDER are the scout, fighter, lance and bomber")


## Group (a): 8 checks on the key texts of DrawCache and its constants.
func _group_keys() -> void:
	var k1: Variant = _static_call(CACHE, "fit_key", [{}])
	_expect(_is_text(k1, ""), "(a) no fitted part gives the empty fit key")
	var k2: Variant = _static_call(CACHE, "fit_key", [{"reactor": "capacitor", "engine": "engines"}])
	_expect(_is_text(k2, FIT_B), "(a) the fit key lists slot=part, sorted, joined by commas")
	var k3: Variant = _static_call(CACHE, "fit_key", [{"engine": "engines", "reactor": "capacitor"}])
	_expect(_is_text(k3, FIT_B) and _is_text(k2, FIT_B), "(a) the fit key does not depend on the order the slots were filled in")
	var k4: Variant = _static_call(CACHE, "fit_key", [{"engine": "engines", "reactor": ""}])
	_expect(_is_text(k4, FIT_A), "(a) an empty slot is left out of the fit key")
	var c0: Variant = _static_call(CACHE, "fit_cache_key", ["fighter", FIT_A, 1])
	_expect(_is_text(c0, "fighter|engine=engines|1"), "(a) the store key is the hull id, the fit key and the state, joined by bars")
	var ch: Variant = _static_call(CACHE, "fit_cache_key", ["scout", FIT_A, 1])
	var cf: Variant = _static_call(CACHE, "fit_cache_key", ["fighter", FIT_B, 1])
	var cs: Variant = _static_call(CACHE, "fit_cache_key", ["fighter", FIT_A, 2])
	var seen := {}
	for c: Variant in [c0, ch, cf, cs]:
		seen[str(c)] = typeof(c) == TYPE_STRING
	_expect(seen.size() == 4 and not seen.values().has(false), "(a) another hull, another fit key or another state each give another store key")
	_expect(_const(CACHE, "STATE_BASE") == 0 and _const(CACHE, "STATE_FIT") == 1, "(a) the fit-bearing state is 1 and the plain state stays 0")
	var build: Dictionary = Fit.build_from_modules("fighter", ["engines", "capacitor"])
	var k8: Variant = _static_call(CACHE, "fit_key", [build["parts"]])
	_expect(_is_text(k8, FIT_B), "(a) the fit key of a real build of two parts is slot=part, sorted")


## Group (b): 20 checks, two on each hull of Ships.ORDER. Compose with no extra piece gives the hull's own prepared record: as bytes
## (every key and every packed array, so every point, triangle and colour the painter draws from) and polygon by polygon (the outline
## and each placed piece).
func _group_empty() -> void:
	for hid: String in Ships.ORDER:
		var raw: Dictionary = AurelianShapes.HULLS[hid]
		var own: Dictionary = AurelianPaint.hull(hid)
		var made: Variant = _static_call(PAINTER, "compose", [raw, [], _const(PAINTER, "DRESS_AUREL")])
		if made != null:
			_reached["empty"] += 1
		_expect(_bytes_equal(made, own), "(b) %s: compose with no extra piece is the hull's own prepared record" % hid)
		_expect(_same_polys(made, own), "(b) %s: compose with no extra piece has the same outline and the same pieces, polygon by polygon" % hid)


## Group (c): 10 checks, one on each hull. An empty fit key answers the hull's own record, asks for no piece and stores nothing.
func _group_empty_fit() -> void:
	for hid: String in Ships.ORDER:
		var made_before := _made
		var size_before := _cache_size()
		var rec: Variant = _static_call(PAINTER, "fitted_hull", [hid, "", _make_pod.bind(hid), _const(CACHE, "STATE_FIT")])
		if rec != null:
			_reached["fitted"] += 1
		_expect(rec is Dictionary and is_same(rec, AurelianPaint.hull(hid)) and _made == made_before and _cache_size() == size_before, "(c) %s: an empty fit key answers the hull's own record, asks for no piece and stores nothing" % hid)


## Group (d): 12 checks, three on each strike craft. With the stand-in piece the composed record has one more piece, drawn in the
## picture; the merged outline grows by the stand-in's two units at the nose and starts where it did; the engine lights, the mount
## sockets and the jets are as they were.
func _group_merge() -> void:
	for hid: String in _strike():
		var raw: Dictionary = AurelianShapes.HULLS[hid]
		var own: Dictionary = AurelianPaint.hull(hid)
		var made: Variant = _static_call(PAINTER, "compose", [raw, [_pod(hid)], _const(PAINTER, "DRESS_AUREL")])
		var m: Dictionary = made if made is Dictionary else {}
		if not m.is_empty():
			_reached["merged"] += 1
		var own_pieces: Array = own["pieces"]
		var pieces: Array = m.get("pieces", [])
		var ok1: bool = not m.is_empty() and pieces.size() == own_pieces.size() + 1 and str(pieces.back()["id"]) == STAND_IN and (m["pts"] as PackedVector2Array).size() > (own["pts"] as PackedVector2Array).size()
		_expect(ok1, "(d) %s: the stand-in is one more placed piece and is part of the picture" % hid)
		var ok2 := false
		if not m.is_empty():
			var was := _x_range(own["sil"] as PackedVector2Array)
			var now := _x_range(m["sil"] as PackedVector2Array)
			ok2 = absf(now.y - (was.y + 2.0)) < 0.01 and absf(now.x - was.x) < 0.01 and absf(float(m["len"]) - (float(own["len"]) + 2.0)) < 0.01 and m["sil"] != own["sil"]
		_expect(ok2, "(d) %s: the merged outline grows by the stand-in's two units at the nose and starts where it did" % hid)
		var ok3: bool = not m.is_empty() and m["nozzles"] == own["nozzles"] and var_to_bytes(m["sockets"]) == var_to_bytes(own["sockets"]) and m["jet"] == own["jet"]
		_expect(ok3, "(d) %s: the engine lights, the mount sockets and the jets stay as they were" % hid)


## Group (e): 7 checks on the store, on the Fighter and the Scout. Each step is judged by what it changed (the asks of the maker and the
## size of the store), so the checks do not depend on one another's counts.
func _group_store() -> void:
	var own: Dictionary = AurelianPaint.hull("fighter")
	var snap := var_to_bytes(own)
	var st := _const(CACHE, "STATE_FIT")
	var mk_f := _make_pod.bind("fighter")
	var mk_s := _make_pod.bind("scout")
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
	_expect(a1 is Dictionary and m1 == m0 + 1 and n1 == n0 + 1 and (a1["pieces"] as Array).size() == (own["pieces"] as Array).size() + 1, "(e) the first fit of a hull is composed once, with its piece, and stored")
	_expect(a1 is Dictionary and is_same(a1, a2) and m2 == m1 and n2 == n1, "(e) the same hull, fit key and state is answered from the store: no piece asked for, nothing new stored, the same record")
	_expect(a3 is Dictionary and not is_same(a3, a1) and m3 == m2 + 1 and n3 == n2 + 1, "(e) another fit key on the same hull is another stored record")
	_expect(a4 is Dictionary and not is_same(a4, a1) and m4 == m3 + 1 and n4 == n3 + 1, "(e) the same fit key on another hull is another stored record")
	_expect(a5 is Dictionary and not is_same(a5, a1) and m5 == m4 + 1 and n5 == n4 + 1, "(e) the same hull and fit key in another state is another stored record")
	var fresh: Variant = _static_call(PAINTER, "compose", [AurelianShapes.HULLS["fighter"], [_pod("fighter")], _const(PAINTER, "DRESS_AUREL")])
	_expect(a2 is Dictionary and _bytes_equal(a2, fresh), "(e) a stored record is what compose makes of the same piece")
	_expect(a1 is Dictionary and var_to_bytes(AurelianPaint.hull("fighter")) == snap, "(e) the plain record of the hull is untouched by the store")

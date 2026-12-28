extends Node
## WHAT THIS IS: the check of the trace tool (tests/trace_map.gd), the tool that
## turns a hand-drawn picture of a map into the rocks of a map file. It never
## reads the real picture: it draws a small made-up picture in memory (64 by 64
## pixels: open ground, rock clumps, river, a black void patch, a speck, and
## river whose half-turn lies on rock) and asks the tool for the rocks, then checks
## the answers against what the made-up picture is known to hold.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs
## everything at once and quits. The tool's functions are static and are reached by
## name through the loaded script (never by a typed call), so a tree without the
## tool fails by assertion (T01) instead of by a parse error, and a case that needs
## the tool is skipped and counted. The picture is made with Image.create and
## set_pixel; no picture file is read or written. The picture's frame is its own:
## the box is the whole picture, one pixel is 100 world units, and the half-turn
## partner of pixel (x, y) is (63 - x, 62 - y); Aurelian's half is the pixels with
## y at least x. Every expected number is worked out here from the picture's own
## rectangles, never typed from the tool's output.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --test=trace_map_check
## It needs no match time (it ends within seconds).
##
## HOW TO READ THE OUTPUT: one line per case, "PASS <label>" or "FAIL <label>
## <what is wrong>", then "trace_map_check: N checks, M failures" and, when M is
## 0, "trace_map_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=trace_map_check (for --test=<name> it
## loads tests/<name>.gd, adds it after the World and calls setup()).

## The tool's script.
const TOOL := "res://tests/trace_map.gd"
## The functions of the tool that the check reaches by name.
const NEEDED := ["real_frame", "trace", "plan_text", "run_files"]
## How many cases there are (T01 to T09), for the skipped count when nothing can run.
const CASE_COUNT := 9
## Rock colour of the made-up picture (what the real picture's clumps have).
var ROCK := Color8(16, 24, 19)
## River colour of the made-up picture.
var RIVER := Color8(19, 156, 197)
## Open ground colour.
var OPEN := Color8(150, 153, 108)
## Void (outside the drawn map) colour.
var VOID_C := Color8(0, 0, 0)
## The picture's frame colour (outside the box).
var GREY := Color8(128, 128, 128)
## Rectangles of the picture as [x0, y0, x1, y1] (both ends included), pixel numbers.
const R_B := [1, 38, 6, 45]
## The river whose half-turn lies on the top six rows of block B.
const R_RIVER_B := [57, 19, 62, 24]
## Clump C1 (its lower right corner is under a river's half-turn).
const R_C1 := [12, 30, 27, 45]
## The river whose half-turn lies on C1's lower right corner (4 by 4 pixels).
const R_RIVER_C1 := [36, 17, 39, 20]
## Clump C3 (3 rows below C1: a gap shorter than the closing gap).
const R_C3 := [12, 49, 27, 60]
## Clump C2 (6 pixels from C1: a gap longer than the closing gap).
const R_C2 := [33, 42, 40, 55]
## The black void patch.
const R_VOID := [46, 55, 51, 60]
## The 3 by 3 rock speck.
const R_SPECK := [55, 58, 57, 60]
## The river strip along C1's top edge.
const R_STRIP := [12, 26, 27, 29]
## The three rows between C1 and C3 that the tool closes.
const R_GAP := [12, 46, 27, 48]
## The corner of C1 that is set D (rock whose half-turn is river), pixels.
const R_D_C := [24, 42, 27, 45]
## The top six rows of block B, set D.
const R_D_B := [1, 38, 6, 43]

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have printed a line.
var _checks := 0
## How many of them failed.
var _fails := 0
## How many cases could not run because the tool is missing.
var _skipped := 0
## The tool's script, or null when it is missing.
var _tool: Script
## The made-up picture.
var _img: Image
## The made-up picture's frame.
var _frame := {"x0": 0, "x1": 63, "y0": 0, "y1": 62, "hx": 63, "hy": 62, "w": 6300, "h": 6200,
	"scale_milli": 100000, "chain_cap_u": 396, "fill_cap_u": 495, "gap_u": 450, "speck_px": 40}
## The result of the first run on the made-up picture (no keep-clear circle).
var _res: Dictionary = {}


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


## Run every case, print the verdict.
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var missing: Array = []
	if ResourceLoader.exists(TOOL):
		_tool = load(TOOL)
		var names := {}
		for m: Dictionary in _tool.get_script_method_list():
			names[str(m["name"])] = true
		for n: String in NEEDED:
			if not names.has(n):
				missing.append(n)
	else:
		missing = NEEDED.duplicate()
	_check("T01 trace: the tool exists", missing.is_empty(), "missing: " + str(missing))
	if missing.is_empty():
		_img = _make_picture()
		_res = _trace(_plan([]))
		_case("T02 trace: two runs on the synthetic picture give the same bytes", _t02())
		_case("T03 trace: each clump comes out as chain circles inside it, none past the chain cap, and the inside filled", _t03())
		_case("T04 trace: a rock whose 95 percent hit circle reaches a river pixel is shrunk to clear it, or dropped under 1.5 px", _t04())
		_case("T05 trace: specks under 40 px are dropped before and after the river clear", _t05())
		_case("T06 trace: rock inside a keep_clear circle is removed", _t06())
		_case("T07 trace: a gap under MIN_GAP between two clumps is closed", _t07())
		_case("T08 trace: the output has `rocks` and `rocks_unpaired` as lists of [x, y, r, kind] whole numbers, and an unpaired rock is written only in `rocks_unpaired` and never in `rocks`", _t08())
		_case("T09 trace: numbers are whole, the picture is read from a path given, and no picture or reference list is written anywhere", _t09())
		_check("no case is skipped", _skipped == 0, "%d cases skipped" % _skipped)
	else:
		_skipped = CASE_COUNT - 1
	print("trace_map_check: %d cases skipped" % _skipped)
	print("trace_map_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("trace_map_check: 0 failures")
	print("RESULT trace_map_check %d failures, %d ms" % [_fails, Time.get_ticks_msec() - t0])


## Print one line for a case: PASS when `bad` is empty, else FAIL with what is wrong.
func _case(label: String, bad: Array) -> void:
	_check(label, bad.is_empty(), "; ".join(PackedStringArray(bad)))


## Print one PASS or FAIL line and count it.
func _check(label: String, ok: bool, detail: String) -> void:
	_checks += 1
	if ok:
		print("PASS %s" % label)
	else:
		_fails += 1
		print("FAIL %s %s" % [label, detail])


## Fill the rectangle `r` ([x0, y0, x1, y1], both ends included) of `img` with `c`.
func _fill(img: Image, r: Array, c: Color) -> void:
	for y in range(int(r[1]), int(r[3]) + 1):
		for x in range(int(r[0]), int(r[2]) + 1):
			img.set_pixel(x, y, c)


## Is pixel (x, y) inside the rectangle `r`?
func _in(r: Array, x: int, y: int) -> bool:
	return x >= int(r[0]) and x <= int(r[2]) and y >= int(r[1]) and y <= int(r[3])


## The made-up picture: grey outside the box (row 63), open ground inside, then the
## clumps, the rivers, the void patch and the speck.
func _make_picture() -> Image:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(GREY)
	_fill(img, [0, 0, 63, 62], OPEN)
	for r: Array in [R_B, R_C1, R_C3, R_C2, R_SPECK]:
		_fill(img, r, ROCK)
	for r: Array in [R_RIVER_B, R_RIVER_C1, R_STRIP]:
		_fill(img, r, RIVER)
	_fill(img, R_VOID, VOID_C)
	return img


## A plan (as parsed JSON, so every number is a float) with the keep-clear circles
## `circles` (each [x, y, r]) and no rocks.
func _plan(circles: Array) -> Dictionary:
	var keeps: Array = []
	for c: Array in circles:
		keeps.append({"pos": [c[0], c[1]], "r": c[2]})
	var text := '{"format": "halcyon-map", "version": 1, "id": "trace", "name": "Trace test", "size": [6300, 6200], "seed": 4141, "symmetry": "half_turn", "keep_clear": %s, "generate": {"jungle": false, "edge": false, "walls": false, "fill": false}, "rocks": [], "rocks_unpaired": []}' % JSON.stringify(keeps)
	return JSON.parse_string(text)


## Run the tool's trace on the made-up picture with plan `plan` and frame `frame`.
func _trace(plan: Dictionary, frame: Dictionary = {}) -> Dictionary:
	return _tool.call("trace", _img, plan, _frame if frame.is_empty() else frame)


## World x of the middle of pixel column `x` in the made-up frame.
func _wx(x: int) -> int:
	return 3150 + (2 * x - 63) * 50


## World y of the middle of pixel row `y` in the made-up frame.
func _wy(y: int) -> int:
	return 3100 + (2 * y - 62) * 50


## Is world point (`px`, `py`) inside a circle of `rocks` ([x, y, r, kind]), with `slack` to spare?
func _covered(rocks: Array, px: float, py: float, slack: float) -> bool:
	for rk: Array in rocks:
		if Vector2(float(rk[0]), float(rk[1])).distance_to(Vector2(px, py)) <= float(rk[2]) + slack:
			return true
	return false


## Is pixel (x, y) one that a circle of the traced clumps and void may cover: C1
## without its set D corner, C2, C3, the closed strip between C1 and C3, or the void.
func _allowed(x: int, y: int) -> bool:
	if _in(R_C1, x, y) and not _in(R_D_C, x, y):
		return true
	return _in(R_C2, x, y) or _in(R_C3, x, y) or _in(R_GAP, x, y) or _in(R_VOID, x, y)


## T02: the plan text of two runs is equal, ends with a newline, and reads back as JSON.
func _t02() -> Array:
	var bad: Array = []
	var a: Dictionary = _res
	var b: Dictionary = _trace(_plan([]))
	var ta: String = _tool.call("plan_text", _plan([]), a)
	var tb: String = _tool.call("plan_text", _plan([]), b)
	if ta != tb:
		bad.append("two runs gave different text")
	if not ta.ends_with("\n") or ta.ends_with("\n\n"):
		bad.append("the text does not end with exactly one newline")
	var parsed: Variant = JSON.parse_string(ta)
	if not (parsed is Dictionary):
		bad.append("the text is not a JSON object")
	elif (parsed["rocks"] as Array).size() != (a["rocks"] as Array).size():
		bad.append("the text holds %d rocks, the result %d" % [(parsed["rocks"] as Array).size(), (a["rocks"] as Array).size()])
	if (a["rocks"] as Array).is_empty():
		bad.append("the run found no rocks")
	return bad


## T03: circles inside the clumps (and the void), chain circles within the cap, every
## pixel of Aurelian's half covered.
func _t03() -> Array:
	var bad: Array = []
	var rocks: Array = _res["rocks"]
	var chain := int((_res["counts"] as Dictionary).get("chain", -1))
	if chain < 1 or chain > rocks.size():
		return ["the chain count is %d of %d rocks" % [chain, rocks.size()]]
	var outside := 0
	for i in rocks.size():
		var rk: Array = rocks[i]
		var r := float(rk[2])
		if r > 495.0 or (i < chain and r > 396.0):
			bad.append("rock %d has radius %d past its cap (chain 396, fill 495)" % [i, int(r)])
			break
		for y in 63:
			for x in 64:
				if Vector2(_wx(x), _wy(y)).distance_to(Vector2(float(rk[0]), float(rk[1]))) <= r - 1.0 and not _allowed(x, y):
					outside += 1
	if outside != 0:
		bad.append("%d pixels inside a circle are not in a clump, the closed strip or the void" % outside)
	var uncovered := 0
	for y in 63:
		for x in 64:
			if y >= x and (_in(R_C2, x, y) or _in(R_C3, x, y) or _in(R_VOID, x, y) or (_in(R_C1, x, y) and not _in(R_D_C, x, y))):
				if not _covered(rocks, float(_wx(x)), float(_wy(y)), 1.0):
					uncovered += 1
	if uncovered != 0:
		bad.append("%d clump or void pixels of Aurelian's half are in no circle" % uncovered)
	return bad


## T04: no rock's 95 percent hit circle reaches a river pixel (or its half-turn, for a
## paired rock), and the tool's shrink function clears or drops a circle that does.
func _t04() -> Array:
	var bad: Array = []
	var river: Array = []
	for y in 63:
		for x in 64:
			if _img.get_pixel(x, y).to_rgba32() == RIVER.to_rgba32():
				river.append([x, y])
	if river.is_empty():
		return ["the picture holds no river"]
	var pair_hit := 0
	var own_hit := 0
	for rk: Array in _res["rocks"]:
		for rv: Array in river:
			for part in [false, true]:
				var x := int(rv[0])
				var y := int(rv[1])
				if part:
					x = 63 - x
					y = 62 - y
				var d := Vector2(_wx(x), _wy(y)).distance_to(Vector2(float(rk[0]), float(rk[1])))
				if d < 0.95 * float(rk[2]):
					pair_hit += 1
	for rk: Array in _res["rocks_unpaired"]:
		for rv: Array in river:
			if Vector2(_wx(int(rv[0])), _wy(int(rv[1]))).distance_to(Vector2(float(rk[0]), float(rk[1]))) < 0.95 * float(rk[2]):
				own_hit += 1
	if pair_hit != 0:
		bad.append("%d river pixel and paired rock pairs are within the 95 percent hit circle" % pair_hit)
	if own_hit != 0:
		bad.append("%d river pixel and unpaired rock pairs are within the 95 percent hit circle" % own_hit)
	if not _has_method("shrink_to_clear"):
		return bad + ["the tool has no shrink_to_clear"]
	# A circle (1000, 1000, 300) with a river pixel 250 away: 0.95 * 263 = 249.85 clears it, 264 does not.
	var got: int = _tool.call("shrink_to_clear", 1000, 1000, 300, [[1000, 1250]], _frame)
	if got != 263:
		bad.append("shrink_to_clear gave %d, want 263" % got)
	# A river pixel 40 away: the radius that clears it (42) is under 1.5 px (150 units): dropped.
	got = _tool.call("shrink_to_clear", 1000, 1000, 300, [[1000, 1040]], _frame)
	if got != 0:
		bad.append("shrink_to_clear gave %d, want 0 (dropped)" % got)
	# A river pixel 400 away: nothing to clear.
	got = _tool.call("shrink_to_clear", 1000, 1000, 300, [[1000, 1400]], _frame)
	if got != 300:
		bad.append("shrink_to_clear gave %d, want 300 (unchanged)" % got)
	return bad


## Does the tool have a function called `fname`?
func _has_method(fname: String) -> bool:
	for m: Dictionary in _tool.get_script_method_list():
		if str(m["name"]) == fname:
			return true
	return false


## T05: no paired rock stands on the 3 by 3 speck, nor on the part of block B that is
## left (under 40 pixels) once the river's half-turn has cleared the rest.
func _t05() -> Array:
	var bad: Array = []
	var rocks: Array = _res["rocks"]
	for rk: Array in rocks:
		var x := float(rk[0])
		var y := float(rk[1])
		if x >= _wx(55) and x <= _wx(57) and y >= _wy(58) and y <= _wy(60):
			bad.append("a rock stands at (%d, %d) on the raw speck" % [int(x), int(y)])
			break
	for rk: Array in rocks:
		var x := float(rk[0])
		var y := float(rk[1])
		if x >= _wx(1) and x <= _wx(6) and y >= _wy(44) and y <= _wy(45):
			bad.append("a rock stands at (%d, %d) on the 12 pixels left of block B" % [int(x), int(y)])
			break
	return bad


## T06: with a keep-clear circle on C2 no rock's 95 percent hit circle reaches it, and
## exactly the rocks that did are gone.
func _t06() -> Array:
	var bad: Array = []
	var cx := float(_wx(36))
	var cy := float(_wy(48))
	var radius := 300.0
	var with_circle := _trace(_plan([[cx, cy, radius]]))
	var before: Array = _res["rocks"]
	var after: Array = with_circle["rocks"]
	var removed := 0
	for rk: Array in before:
		if Vector2(float(rk[0]), float(rk[1])).distance_to(Vector2(cx, cy)) - 0.95 * float(rk[2]) < radius:
			removed += 1
	if removed == 0:
		bad.append("the circle meets no rock of the plain run, so it proves nothing")
	if after.size() != before.size() - removed:
		bad.append("%d rocks with the circle, want %d (%d removed)" % [after.size(), before.size() - removed, removed])
	for rk: Array in after:
		if Vector2(float(rk[0]), float(rk[1])).distance_to(Vector2(cx, cy)) - 0.95 * float(rk[2]) < radius:
			bad.append("a rock at (%d, %d) r %d reaches the circle" % [int(rk[0]), int(rk[1]), int(rk[2])])
			break
	return bad


## T07: the strip between C1 and C3 (a 400 unit gap, under the 450 closing gap) is in a
## rock, with the gap switched off it is not, and the 600 unit gap between C1 and C2 is
## left open.
func _t07() -> Array:
	var bad: Array = []
	var mid_x := float(_wx(18))
	var mid_y := float(_wy(47))
	if not _covered(_res["rocks"], mid_x, mid_y, 1.0):
		bad.append("the middle of the 3 pixel gap is in no rock")
	var open_frame := _frame.duplicate()
	open_frame["gap_u"] = 0
	var open_res := _trace(_plan([]), open_frame)
	if _covered(open_res["rocks"], mid_x, mid_y, 1.0):
		bad.append("with no closing gap the middle of the gap is still in a rock, so the case proves nothing")
	var wide_x := float(_wx(30))
	var wide_y := float(_wy(44))
	if _covered(_res["rocks"], wide_x, wide_y, 1.0):
		bad.append("the 6 pixel gap between C1 and C2 was closed")
	return bad


## T08: whole-number lists, set D only in rocks_unpaired.
func _t08() -> Array:
	var bad: Array = []
	for key: String in ["rocks", "rocks_unpaired"]:
		var list: Variant = _res.get(key)
		if not (list is Array):
			bad.append("%s is not a list" % key)
			continue
		for rk: Variant in list:
			if not (rk is Array) or (rk as Array).size() != 4:
				bad.append("an entry of %s is not [x, y, r, kind]" % key)
				break
			var whole := true
			for v: Variant in rk:
				whole = whole and typeof(v) == TYPE_INT
			if not whole:
				bad.append("an entry of %s holds a number that is not whole" % key)
				break
	var unpaired: Array = _res["rocks_unpaired"]
	var in_b := 0
	var in_c := 0
	for rk: Array in unpaired:
		var x := float(rk[0])
		var y := float(rk[1])
		var hit_b := x >= _wx(1) and x <= _wx(6) and y >= _wy(38) and y <= _wy(43)
		var hit_c := x >= _wx(24) and x <= _wx(27) and y >= _wy(42) and y <= _wy(45)
		in_b += 1 if hit_b else 0
		in_c += 1 if hit_c else 0
		if not (hit_b or hit_c):
			bad.append("an unpaired rock at (%d, %d) is not on set D" % [int(x), int(y)])
			break
	if in_b < 1 or in_c < 1:
		bad.append("set D has %d unpaired rocks in block B and %d in C1's corner, want at least 1 each" % [in_b, in_c])
	for rk: Array in _res["rocks"]:
		var x := float(rk[0])
		var y := float(rk[1])
		if (x >= _wx(1) and x <= _wx(6) and y >= _wy(38) and y <= _wy(43)) or (x >= _wx(24) and x <= _wx(27) and y >= _wy(42) and y <= _wy(45)):
			bad.append("a paired rock at (%d, %d) stands on set D" % [int(x), int(y)])
			break
	return bad


## T09: the text has no fraction, the tool refuses a missing picture and a wrong
## output name and a picture smaller than the frame's box with a reason and writes nothing, and its source holds no picture
## path, no reference list and no write of a picture.
func _t09() -> Array:
	var bad: Array = []
	var text: String = _tool.call("plan_text", _plan([]), _res)
	var re := RegEx.new()
	re.compile("[0-9]\\.[0-9]")
	if re.search(text) != null:
		bad.append("the plan text holds a number with a fraction")
	var r1: Dictionary = _tool.call("run_files", "res://tests/no_such_picture.png", "res://tests/data/half_turn_plan.json", "res://data/maps/trace.json")
	if bool(r1.get("ok", true)) or str(r1.get("why", "")) == "" or str(r1.get("why", "")).find("picture") < 0:
		bad.append("a missing picture was not refused with a reason naming the picture: %s" % str(r1))
	var r2: Dictionary = _tool.call("run_files", "res://tests/no_such_picture.png", "res://tests/data/half_turn_plan.json", "res://data/maps/other.json")
	if bool(r2.get("ok", true)) or str(r2.get("why", "")).find("trace.json") < 0:
		bad.append("an output path that is not data/maps/trace.json was not refused with a reason naming it: %s" % str(r2))
	var r3: Dictionary = _tool.call("run_files", "res://tests/no_such_picture.png", "res://tests/data/half_turn_plan.json", "res:\\data\\maps\\trace.json")
	if str(r3.get("why", "")).find("trace.json") >= 0:
		bad.append("the backslash form of the output path was refused as the wrong file name")
	var src := FileAccess.get_file_as_string(TOOL)
	if src.find("save_png") >= 0:
		bad.append("the tool's source writes a picture")
	var drive := RegEx.new()
	drive.compile("(^|[^A-Za-z])[A-Za-z]:[\\\\/]")
	if drive.search(src) != null:
		bad.append("the tool's source holds a drive path")
	if src.find("Image.load_from_file") < 0:
		bad.append("the tool does not read the picture with Image.load_from_file")
	var small: Dictionary = _tool.call("trace", Image.create(40, 80, false, Image.FORMAT_RGB8), _plan([]), _frame)
	if not small.has("error") or str(small.get("error", "")).find("picture") < 0:
		bad.append("a picture smaller than the frame's box was not refused with a reason naming the picture: %s" % str(small.keys()))
	return bad

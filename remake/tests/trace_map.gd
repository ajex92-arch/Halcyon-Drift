extends Node
## WHAT THIS IS: the trace tool. It turns a hand-drawn picture of a map into the
## rocks of a map file: it reads the picture, finds the rock clumps, the river and
## the void outside the drawn map, and writes the plan's two rock lists, `rocks`
## (Aurelian's half only; the map maker adds each rock's half-turn partner) and
## `rocks_unpaired` (drawn rock that has no partner), as circles. It is a test
## tool, run by hand and never by the game: nothing in the game loads it.
##
## HOW IT WORKS (all in whole numbers, so two runs give the same bytes):
##   1. Every pixel inside the picture's frame (its box) is sorted: rock (dark
##      green-black: the biggest colour channel at most 80, green over red by at
##      least 3, green not under blue), river (a colour within 40 of the river's),
##      or void (grey or black, the outside of the drawn map).
##   2. Rock specks under 40 pixels are dropped.
##   3. Rock under either half's river is cleared: a pixel stays rock only when
##      neither it nor its half-turn partner pixel is river (the pixel (x, y) has
##      the partner (hx - x, hy - y)). Specks under 40 pixels are dropped again.
##      Rock that lies under the OTHER half's river but not under its own is set D:
##      it is kept as drawn and written as unpaired rocks.
##   4. Aurelian's half (the pixels below the diagonal through the picture's
##      centre) is the half that is written; the other half is its half-turn. The
##      clumps are worked on the whole picture made symmetric, so a clump across
##      the diagonal has no seam. Set D is worked on the whole picture, both halves.
##   5. A gap between two different clumps shorter than MIN_GAP is closed with
##      rock (a pixel path joining them), so no gap too narrow for a ship stays
##      open.
##   6. Each clump becomes circles: a chain along its outline (each circle the
##      biggest that fits inside the clump, at most 6 pixels, in boundary scan
##      order) and, for any inside pixel left uncovered, a filler circle (at most
##      7.5 pixels). The void is treated the same way: its chain is the wall along
##      the map's edge (kind 2) and its filler the outside fill (kind 3). Set D is
##      covered greedily: each round takes the circle that covers the most pixels of
##      D not yet covered (a tie goes to the bigger circle, then to the first in scan
##      order) and the rounds stop when the best covers fewer than 3 new pixels. A
##      circle is centred on a pixel of D, is at most 6 pixels, and is as big as fits
##      in the drawn rock.
##   7. Every circle whose 95 percent hit circle reaches a river pixel is shrunk
##      until it clears it, or dropped when it would be under 1.5 pixels.
##   8. A rock whose 95 percent hit circle reaches a keep-clear circle of the plan
##      is removed.
## The output lists hold [x, y, radius, kind] whole numbers in world units, chain
## rocks first in scan order and then filler rocks in scan order; kind is 1 for a
## clump, 2 for the map's edge wall and 3 for the outside fill. plan_text() writes
## the plan with its rock lists in a fixed key order and a trailing newline.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/): the picture, the plan without rocks and the file to write
## are given as launch options, never written in this file:
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --trace-picture=<png> --trace-plan=<plan json> --trace-out=<.../data/maps/trace.json> --test=trace_map
## It prints its counts and the time of each stage, and "trace_map: done" only
## after the file is written. It refuses an output name that does not end with
## data/maps/trace.json, a missing picture or plan, and a picture smaller than the frame's box, each with one printed
## reason. The check of this tool (tests/trace_map_check.gd) uses its own made-up
## picture and never reads or writes a picture file.
##
## WHO USES IT: tests/trace_map_check.gd calls its static functions by name; main.gd
## loads it for --test=trace_map (for --test=<name> it loads tests/<name>.gd, adds it
## after the World and calls setup()).

## The output file name every written plan must end with.
const OUT_SUFFIX := "data/maps/trace.json"
## The smallest a drawn clump may be (pixels) before the speck rule drops it.
const SPECK_PX := 40
## The river colour of the picture (red, green, blue).
const RIVER_RGB := [19, 156, 197]
## How near (squared colour distance, 40 squared) a colour must be to the river's.
const RIVER_TOL2 := 1600
## The order the plan's keys are written in (any other key follows, sorted).
const KEY_ORDER := ["format", "version", "id", "name", "size", "seed", "symmetry", "lane_partner", "rocks_breakable",
	"scales", "motherships", "base_clear_radius", "lanes", "sites", "stations", "nodes", "camps", "camps_centre",
	"camps_extra", "entrances", "cover", "boss_spots", "keep_clear", "generate", "rocks", "rocks_unpaired"]

## The running match (set by setup()).
var world: World
## True once the tool has run (it runs once).
var _done := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run the tool from the launch
## options, print the verdict and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	var picture := str(Game.opt("trace-picture", ""))
	var plan := str(Game.opt("trace-plan", ""))
	var out := str(Game.opt("trace-out", ""))
	var r := run_files(picture, plan, out)
	if bool(r["ok"]):
		print("trace_map: counts %s" % str(r["counts"]))
		print("trace_map: stage times (ms) %s" % str(r["times"]))
		print("trace_map: done")
	else:
		print("trace_map: refused: %s" % str(r["why"]))
	get_tree().quit()


## The frame of the real picture: its box (columns x0 to x1 and rows y0 to y1, ends
## included), the sums hx and hy that give a pixel's half-turn partner (hx - x,
## hy - y), the world's width and height, the scale in thousandths of a world unit
## per pixel, and the caps and gaps in world units. All whole numbers.
static func real_frame() -> Dictionary:
	return {"x0": 14, "x1": 689, "y0": 12, "y1": 688, "hx": 703, "hy": 700, "w": 44600, "h": 44600,
		"scale_milli": 65976, "chain_cap_u": 396, "fill_cap_u": 495, "gap_u": 450, "speck_px": SPECK_PX}


## Read the picture at `picture_path` and the plan (without rocks) at `plan_path`,
## trace, and write the plan with its rocks to `out_path`. Returns {"ok", "why"}
## and, when it worked, "counts" and "times". The output name is checked first (with
## every backslash turned into a slash), then the picture, then the plan.
static func run_files(picture_path: String, plan_path: String, out_path: String) -> Dictionary:
	if not out_path.replace("\\", "/").ends_with(OUT_SUFFIX):
		return {"ok": false, "why": "the output file must end with %s" % OUT_SUFFIX}
	if picture_path == "" or not FileAccess.file_exists(picture_path):
		return {"ok": false, "why": "the picture file was not found"}
	if plan_path == "" or not FileAccess.file_exists(plan_path):
		return {"ok": false, "why": "the plan file was not found"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(plan_path))
	if not (parsed is Dictionary):
		return {"ok": false, "why": "the plan file is not a JSON object"}
	var img := Image.load_from_file(picture_path)
	if img == null or img.is_empty():
		return {"ok": false, "why": "the picture could not be read as an image"}
	var res := trace(img, parsed, real_frame())
	if res.has("error"):
		return {"ok": false, "why": str(res["error"])}
	var text := plan_text(parsed, res)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "why": "the output file could not be opened for writing"}
	f.store_string(text)
	f.close()
	return {"ok": true, "why": "", "counts": res["counts"], "times": res["times"]}


## Trace picture `img` with frame `frame` and plan `plan` (parsed JSON; only its
## keep_clear list is read). Returns {"rocks": Array, "rocks_unpaired": Array,
## "counts": Dictionary, "times": Dictionary}. The pixel partner used throughout
## (pixel i's partner is n - 1 - i) holds only when the box's ends add up to the
## half-turn sums (x0 + x1 = hx and y0 + y1 = hy); a frame that breaks that is
## refused, and so is a picture smaller than the frame's box: the answer carries an "error" text and no rocks.
@warning_ignore("integer_division")
static func trace(img: Image, plan: Dictionary, frame: Dictionary) -> Dictionary:
	var times := {}
	var t0 := Time.get_ticks_msec()
	var x0 := int(frame["x0"])
	var y0 := int(frame["y0"])
	if x0 + int(frame["x1"]) != int(frame["hx"]) or y0 + int(frame["y1"]) != int(frame["hy"]):
		return {"error": "the frame's box does not match its half-turn sums (x0 + x1 must be hx and y0 + y1 must be hy)",
			"rocks": [], "rocks_unpaired": [], "counts": {}, "times": {}}
	if img.get_width() <= int(frame["x1"]) or img.get_height() <= int(frame["y1"]):
		return {"error": "the picture is %d by %d pixels, smaller than the frame's box (it needs at least %d by %d)" % [img.get_width(), img.get_height(), int(frame["x1"]) + 1, int(frame["y1"]) + 1],
			"rocks": [], "rocks_unpaired": [], "counts": {}, "times": {}}
	var gw := int(frame["x1"]) - x0 + 1
	var gh := int(frame["y1"]) - y0 + 1
	var n := gw * gh
	var counts := {}
	# Stage 1: sort every pixel of the box.
	var im: Image = img.duplicate()
	im.convert(Image.FORMAT_RGB8)
	var data := im.get_data()
	var iw := im.get_width()
	var rock := PackedByteArray()
	rock.resize(n)
	var river := PackedByteArray()
	river.resize(n)
	var voidm := PackedByteArray()
	voidm.resize(n)
	for cy in gh:
		for cx in gw:
			var o := ((y0 + cy) * iw + x0 + cx) * 3
			var r := int(data[o])
			var g := int(data[o + 1])
			var b := int(data[o + 2])
			var hi := maxi(r, maxi(g, b))
			var i := cy * gw + cx
			if hi <= 80 and g - r >= 3 and g >= b:
				rock[i] = 1
			else:
				var dr: int = r - int(RIVER_RGB[0])
				var dg: int = g - int(RIVER_RGB[1])
				var db: int = b - int(RIVER_RGB[2])
				if dr * dr + dg * dg + db * db <= RIVER_TOL2:
					river[i] = 1
				elif hi - mini(r, mini(g, b)) <= 6:
					voidm[i] = 1
	times["classify"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	# Stage 2: specks out of the raw rock.
	var speck_px := int(frame.get("speck_px", SPECK_PX))
	counts["specks_before"] = _drop_specks(rock, gw, gh, speck_px)
	# Stage 3: clear rock under either half's river (the partner of pixel i is n - 1 - i).
	var rp := PackedByteArray()
	rp.resize(n)
	var set_d := PackedByteArray()
	set_d.resize(n)
	for i in n:
		if rock[i] == 1 and river[i] == 0:
			if river[n - 1 - i] == 0:
				rp[i] = 1
			else:
				set_d[i] = 1
	counts["specks_after"] = _drop_specks(rp, gw, gh, speck_px)
	var d_px := 0
	for i in n:
		d_px += set_d[i]
	counts["set_d_px"] = d_px
	# Stage 4: Aurelian's half, and the whole picture made symmetric from it.
	var half := PackedByteArray()
	half.resize(n)
	var diff := int(frame["hy"]) - int(frame["hx"])
	for cy in gh:
		for cx in gw:
			# Pixel (x0 + cx, y0 + cy) is Aurelian's when 2 * (y - x) is over hy - hx.
			if 2 * ((y0 + cy) - (x0 + cx)) > diff:
				half[cy * gw + cx] = 1
	var sym := PackedByteArray()
	sym.resize(n)
	var sym_void := PackedByteArray()
	sym_void.resize(n)
	for i in n:
		var from := i if half[i] == 1 else n - 1 - i
		sym[i] = rp[from]
		sym_void[i] = voidm[from]
	times["clear"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	# Stage 5: close the gaps between different clumps.
	counts["bridged"] = _close_gaps(sym, river, sym_void, gw, gh, int(frame["gap_u"]), int(frame["scale_milli"]))
	times["close"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	# Stage 6: circles for the clumps and the void.
	var scale_milli := int(frame["scale_milli"])
	var chain_cap2 := _cap2(int(frame["chain_cap_u"]), scale_milli)
	var fill_cap2 := _cap2(int(frame["fill_cap_u"]), scale_milli)
	var clump_set := _region_circles(sym, half, gw, gh, false, chain_cap2, fill_cap2)
	var void_set := _region_circles(sym_void, half, gw, gh, true, chain_cap2, fill_cap2)
	times["circles"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	# The chain entries (kind 1 for a clump, 2 for the void), then the filler ones
	# (kind 1, kind 3), each list in scan order of the pixel that started the circle.
	var chain: Array = []
	for e: Array in clump_set["chain"]:
		chain.append([e[0], e[1], e[2], e[3], 1])
	for e: Array in void_set["chain"]:
		chain.append([e[0], e[1], e[2], e[3], 2])
	var fill: Array = []
	for e: Array in clump_set["fill"]:
		fill.append([e[0], e[1], e[2], e[3], 1])
	for e: Array in void_set["fill"]:
		fill.append([e[0], e[1], e[2], e[3], 3])
	chain.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	fill.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	# Stage 7 and 8 for the paired rocks: world numbers, river clear (against the river
	# and its half-turn), keep-clear.
	var keeps := _keep_list(plan)
	var stats := {"trimmed": 0, "dropped": 0, "removed": 0}
	var rocks: Array = []
	var chain_kept := 0
	var edge_kept := 0
	var outside_kept := 0
	for pass_i in 2:
		var list: Array = chain if pass_i == 0 else fill
		for e: Array in list:
			var rk := _finish(e, x0, y0, frame, river, true, gw, gh, keeps, stats)
			if rk.is_empty():
				continue
			rocks.append(rk)
			if pass_i == 0:
				chain_kept += 1
				edge_kept += 1 if int(rk[3]) == 2 else 0
			else:
				outside_kept += 1 if int(rk[3]) == 3 else 0
	# Set D: greedy cover, then the same river and keep-clear steps against its own river.
	var unpaired: Array = []
	for e: Array in _greedy_cover(set_d, rock, gw, gh, chain_cap2):
		var rk := _finish([e[0], e[1], e[2], e[3], 1], x0, y0, frame, river, false, gw, gh, keeps, stats)
		if not rk.is_empty():
			unpaired.append(rk)
	times["finish"] = Time.get_ticks_msec() - t0
	counts["chain"] = chain_kept
	counts["fill"] = rocks.size() - chain_kept
	counts["edge_chain"] = edge_kept
	counts["outside_fill"] = outside_kept
	counts["river_trimmed"] = int(stats["trimmed"])
	counts["river_dropped"] = int(stats["dropped"])
	counts["keep_clear_removed"] = int(stats["removed"])
	counts["unpaired"] = unpaired.size()
	counts["rocks"] = rocks.size()
	return {"rocks": rocks, "rocks_unpaired": unpaired, "counts": counts, "times": times}


## The plan's keep-clear circles as [[x, y, r]] whole numbers.
static func _keep_list(plan: Dictionary) -> Array:
	var out: Array = []
	for k: Variant in plan.get("keep_clear", []):
		var pos: Array = (k as Dictionary)["pos"]
		out.append([int(pos[0]), int(pos[1]), int((k as Dictionary)["r"])])
	return out


## A circle entry [key, cx, cy, r2] (grid numbers) as a finished rock [x, y, r, kind]
## in world units, or an empty list when its river clear drops it or a keep-clear
## circle removes it. `entry` carries the kind as its fifth item. `paired` says the
## rock also stands in its half-turn partner's place, so the partner's river counts.
@warning_ignore("integer_division")
static func _finish(entry: Array, x0: int, y0: int, frame: Dictionary, river: PackedByteArray, paired: bool,
		gw: int, gh: int, keeps: Array, stats: Dictionary) -> Array:
	var scale_milli := int(frame["scale_milli"])
	var cx := int(entry[1])
	var cy := int(entry[2])
	var x := _world_x(x0 + cx, frame)
	var y := _world_y(y0 + cy, frame)
	var r := _world_r(int(entry[3]), scale_milli)
	# Stage 7: the 95 percent hit circle against the river pixels near the circle.
	var reach := (r * 1000) / scale_milli + 2
	var n := gw * gh
	var dmin2 := -1
	for py in range(maxi(0, cy - reach), mini(gh - 1, cy + reach) + 1):
		for px in range(maxi(0, cx - reach), mini(gw - 1, cx + reach) + 1):
			var i := py * gw + px
			if river[i] == 1 or (paired and river[n - 1 - i] == 1):
				var dx := _world_x(x0 + px, frame) - x
				var dy := _world_y(y0 + py, frame) - y
				var d2 := dx * dx + dy * dy
				if 10000 * d2 < 9025 * r * r and (dmin2 < 0 or d2 < dmin2):
					dmin2 = d2
	if dmin2 >= 0:
		r = _shrunk_radius(dmin2, scale_milli)
		if r == 0:
			stats["dropped"] = int(stats["dropped"]) + 1
			return []
		stats["trimmed"] = int(stats["trimmed"]) + 1
	# Stage 8: keep-clear circles.
	for k: Array in keeps:
		var kx := int(k[0]) - x
		var ky := int(k[1]) - y
		var reach_u := 100 * int(k[2]) + 95 * r
		if 10000 * (kx * kx + ky * ky) < reach_u * reach_u:
			stats["removed"] = int(stats["removed"]) + 1
			return []
	return [x, y, r, int(entry[4])]


## The radius (whole world units) of the biggest circle whose 95 percent hit circle
## stays strictly under the distance whose square is `dmin2`, or 0 when that is under
## 1.5 pixels (`scale_milli` thousandths of a unit per pixel).
@warning_ignore("integer_division")
static func _shrunk_radius(dmin2: int, scale_milli: int) -> int:
	var r := _isqrt((10000 * dmin2 - 1) / 9025)
	if r * 2000 < 3 * scale_milli:
		return 0
	return r


## The tool's shrink step on its own, for the check: circle (`x`, `y`, `r`) in world
## units and `river`, a list of [x, y] world points of river pixels. Returns the
## circle's radius when no river point is inside its 95 percent hit circle, else the
## shrunk radius, or 0 when that is under 1.5 pixels of `frame`.
static func shrink_to_clear(x: int, y: int, r: int, river: Array, frame: Dictionary) -> int:
	var dmin2 := -1
	for p: Array in river:
		var dx := int(p[0]) - x
		var dy := int(p[1]) - y
		var d2 := dx * dx + dy * dy
		if 10000 * d2 < 9025 * r * r and (dmin2 < 0 or d2 < dmin2):
			dmin2 = d2
	if dmin2 < 0:
		return r
	return _shrunk_radius(dmin2, int(frame["scale_milli"]))


## World x of the middle of pixel column `px`: the centre of the world plus the
## offset from the picture's centre, rounded to a whole unit.
@warning_ignore("integer_division")
static func _world_x(px: int, frame: Dictionary) -> int:
	return int(frame["w"]) / 2 + _round_div((2 * px - int(frame["hx"])) * int(frame["scale_milli"]), 2000)


## World y of the middle of pixel row `py` (see _world_x()).
@warning_ignore("integer_division")
static func _world_y(py: int, frame: Dictionary) -> int:
	return int(frame["h"]) / 2 + _round_div((2 * py - int(frame["hy"])) * int(frame["scale_milli"]), 2000)


## World radius of a circle of `r2` squared pixels, rounded to a whole unit.
@warning_ignore("integer_division")
static func _world_r(r2: int, scale_milli: int) -> int:
	var k := _isqrt(4 * r2 * scale_milli * scale_milli / 1000000)
	return (k + 1) / 2


## The cap `cap_u` world units as squared pixels (rounded down).
@warning_ignore("integer_division")
static func _cap2(cap_u: int, scale_milli: int) -> int:
	return (cap_u * cap_u * 1000000) / (scale_milli * scale_milli)


## `a` divided by `b` (positive), rounded down also for a negative `a`.
@warning_ignore("integer_division")
static func _fdiv(a: int, b: int) -> int:
	if a >= 0:
		return a / b
	return -((-a + b - 1) / b)


## `a` divided by `b` (positive), rounded to the nearest whole number (halves up).
static func _round_div(a: int, b: int) -> int:
	return _fdiv(2 * a + b, 2 * b)


## The whole square root of `v` rounded down, exact.
static func _isqrt(v: int) -> int:
	if v <= 0:
		return 0
	var r := int(sqrt(float(v)))
	while r * r > v:
		r -= 1
	while (r + 1) * (r + 1) <= v:
		r += 1
	return r


## The smallest whole number whose square is at least `v`.
static func _ceil_sqrt(v: int) -> int:
	var r := _isqrt(v)
	return r if r * r == v else r + 1


## Label the 4-connected clumps of `mask` (grid `gw` by `gh`): {"label": per pixel (0
## for none, else the clump number from 1), "sizes": pixels per clump number}.
static func _components(mask: PackedByteArray, gw: int, gh: int) -> Dictionary:
	var n := gw * gh
	var label := PackedInt32Array()
	label.resize(n)
	var sizes := PackedInt32Array([0])
	var stack := PackedInt32Array()
	for start in n:
		if mask[start] == 0 or label[start] != 0:
			continue
		var id := sizes.size()
		var count := 0
		label[start] = id
		stack.append(start)
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			count += 1
			var cx := i % gw
			if cx > 0 and mask[i - 1] == 1 and label[i - 1] == 0:
				label[i - 1] = id
				stack.append(i - 1)
			if cx < gw - 1 and mask[i + 1] == 1 and label[i + 1] == 0:
				label[i + 1] = id
				stack.append(i + 1)
			if i >= gw and mask[i - gw] == 1 and label[i - gw] == 0:
				label[i - gw] = id
				stack.append(i - gw)
			if i + gw < n and mask[i + gw] == 1 and label[i + gw] == 0:
				label[i + gw] = id
				stack.append(i + gw)
		sizes.append(count)
	return {"label": label, "sizes": sizes}


## Clear every clump of `mask` under `min_px` pixels in place; return how many pixels
## were cleared.
static func _drop_specks(mask: PackedByteArray, gw: int, gh: int, min_px: int) -> int:
	var comp := _components(mask, gw, gh)
	var label: PackedInt32Array = comp["label"]
	var sizes: PackedInt32Array = comp["sizes"]
	var cleared := 0
	for i in mask.size():
		if mask[i] == 1 and sizes[label[i]] < min_px:
			mask[i] = 0
			cleared += 1
	return cleared


## Close every gap between two different clumps of `solid` that is under `gap_u`
## world units: grow every clump by breadth-first steps (4 neighbours) over free
## pixels (not river and not void), and where two different clumps' growths meet
## within the allowed number of steps, fill the pixel path between them with rock.
## The steps allowed are those whose length is under the gap. Returns how many pixels
## were added.
@warning_ignore("integer_division")
static func _close_gaps(solid: PackedByteArray, river: PackedByteArray, voidm: PackedByteArray, gw: int, gh: int,
		gap_u: int, scale_milli: int) -> int:
	if gap_u <= 0:
		return 0
	var steps_max := (gap_u * 1000 - 1) / scale_milli
	if steps_max < 1:
		return 0
	var n := gw * gh
	var comp := _components(solid, gw, gh)
	var clump: PackedInt32Array = comp["label"]
	var depth := PackedInt32Array()
	depth.resize(n)
	depth.fill(-1)
	var parent := PackedInt32Array()
	parent.resize(n)
	var queue := PackedInt32Array()
	for i in n:
		if solid[i] == 1:
			depth[i] = 0
			parent[i] = -1
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		if depth[i] >= steps_max - 1:
			continue
		var cx := i % gw
		for step in 4:
			var j := -1
			if step == 0 and i >= gw:
				j = i - gw
			elif step == 1 and cx > 0:
				j = i - 1
			elif step == 2 and cx < gw - 1:
				j = i + 1
			elif step == 3 and i + gw < n:
				j = i + gw
			if j >= 0 and depth[j] < 0 and river[j] == 0 and voidm[j] == 0:
				depth[j] = depth[i] + 1
				parent[j] = i
				clump[j] = clump[i]
				queue.append(j)
	var added := 0
	var bridge := PackedByteArray()
	bridge.resize(n)
	for i in n:
		if depth[i] < 0:
			continue
		var cx := i % gw
		for step in 2:
			var j := -1
			if step == 0 and cx < gw - 1:
				j = i + 1
			elif step == 1 and i + gw < n:
				j = i + gw
			if j < 0 or depth[j] < 0 or clump[j] == clump[i]:
				continue
			if depth[i] + depth[j] + 1 > steps_max:
				continue
			for start: int in [i, j]:
				var p := start
				while p >= 0:
					bridge[p] = 1
					p = parent[p]
	for i in n:
		if bridge[i] == 1 and solid[i] == 0:
			solid[i] = 1
			added += 1
	return added


## The exact squared distance, in pixels squared, from every pixel to the nearest pixel
## that is not solid (0 for a pixel that is not solid). The picture's outside counts as
## solid when `outside_solid` is true, else as not solid.
@warning_ignore("integer_division")
static func _edt(solid: PackedByteArray, gw: int, gh: int, outside_solid: bool) -> PackedInt32Array:
	var w := gw + 2
	var h := gh + 2
	var inf := 1000000
	var sp := PackedByteArray()
	sp.resize(w * h)
	sp.fill(1 if outside_solid else 0)
	for y in gh:
		for x in gw:
			sp[(y + 1) * w + x + 1] = solid[y * gw + x]
	# Phase 1: the distance up or down a column to the nearest pixel that is not solid.
	var g := PackedInt32Array()
	g.resize(w * h)
	for x in w:
		g[x] = inf if sp[x] == 1 else 0
		for y in range(1, h):
			var i := y * w + x
			if sp[i] == 0:
				g[i] = 0
			elif g[i - w] < inf:
				g[i] = g[i - w] + 1
			else:
				g[i] = inf
		for y in range(h - 2, -1, -1):
			var i := y * w + x
			if g[i + w] + 1 < g[i]:
				g[i] = g[i + w] + 1
	# Phase 2: along each row, the lower envelope of the parabolas (x - i)^2 + g(i)^2.
	var dt := PackedInt32Array()
	dt.resize(w * h)
	var s := PackedInt32Array()
	s.resize(w)
	var t := PackedInt32Array()
	t.resize(w)
	for y in h:
		var row := y * w
		var q := 0
		s[0] = 0
		t[0] = 0
		for u in range(1, w):
			var gu := g[row + u]
			while q >= 0:
				var gs := g[row + s[q]]
				var ft := (t[q] - s[q]) * (t[q] - s[q]) + gs * gs
				var fu := (t[q] - u) * (t[q] - u) + gu * gu
				if ft > fu:
					q -= 1
				else:
					break
			if q < 0:
				q = 0
				s[0] = u
			else:
				var gs2 := g[row + s[q]]
				var cut := 1 + _fdiv(u * u - s[q] * s[q] + gu * gu - gs2 * gs2, 2 * (u - s[q]))
				if cut < w:
					q += 1
					s[q] = u
					t[q] = cut
		for u in range(w - 1, -1, -1):
			var gs3 := g[row + s[q]]
			dt[row + u] = (u - s[q]) * (u - s[q]) + gs3 * gs3
			if u == t[q]:
				q -= 1
	var out := PackedInt32Array()
	out.resize(gw * gh)
	for y in gh:
		for x in gw:
			out[y * gw + x] = dt[(y + 1) * w + x + 1]
	return out


## The best circle centre for pixel (`bx`, `by`): among pixels within `win` of it, the
## one whose circle (the squared radius `d2` there, at most `cap2`) covers the pixel and is
## biggest; a tie goes to the nearer centre, then to the first in scan order. Returns
## [cx, cy, r2].
static func _best_centre(d2: PackedInt32Array, gw: int, gh: int, bx: int, by: int, win: int, cap2: int) -> Array:
	var best_r2 := mini(d2[by * gw + bx], cap2)
	var best_dd := 0
	var best_x := bx
	var best_y := by
	for cy in range(maxi(0, by - win), mini(gh - 1, by + win) + 1):
		for cx in range(maxi(0, bx - win), mini(gw - 1, bx + win) + 1):
			var dc := d2[cy * gw + cx]
			if dc == 0:
				continue
			var dd := (cx - bx) * (cx - bx) + (cy - by) * (cy - by)
			var r2 := mini(dc, cap2)
			if dd <= r2 and (r2 > best_r2 or (r2 == best_r2 and dd < best_dd)):
				best_r2 = r2
				best_dd = dd
				best_x = cx
				best_y = cy
	return [best_x, best_y, best_r2]


## Mark every solid pixel inside the circle (`cx`, `cy`, `r2` squared pixels) as
## covered; return how many were newly covered.
static func _cover(covered: PackedByteArray, solid: PackedByteArray, gw: int, gh: int, cx: int, cy: int, r2: int) -> int:
	var reach := _isqrt(r2)
	var fresh := 0
	for y in range(maxi(0, cy - reach), mini(gh - 1, cy + reach) + 1):
		for x in range(maxi(0, cx - reach), mini(gw - 1, cx + reach) + 1):
			var i := y * gw + x
			if solid[i] == 1 and covered[i] == 0 and (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r2:
				covered[i] = 1
				fresh += 1
	return fresh


## Is solid pixel (`cx`, `cy`) on the outline of its region (a 4-neighbour that is not
## solid; the picture's outside counts as not solid unless `outside_solid`)?
static func _is_outline(solid: PackedByteArray, gw: int, gh: int, cx: int, cy: int, outside_solid: bool) -> bool:
	var i := cy * gw + cx
	if cx == 0 or cx == gw - 1 or cy == 0 or cy == gh - 1:
		if not outside_solid:
			return true
	if cx > 0 and solid[i - 1] == 0:
		return true
	if cx < gw - 1 and solid[i + 1] == 0:
		return true
	if cy > 0 and solid[i - gw] == 0:
		return true
	return cy < gh - 1 and solid[i + gw] == 0


## The chain and filler circles of the region `solid`, for the pixels in Aurelian's
## `half` only. Returns {"chain": [[key, cx, cy, r2]], "fill": [...]}, key being the
## number of the pixel that started the circle (scan order).
@warning_ignore("integer_division")
static func _region_circles(solid: PackedByteArray, half: PackedByteArray, gw: int, gh: int, outside_solid: bool,
		chain_cap2: int, fill_cap2: int) -> Dictionary:
	var n := gw * gh
	var d2 := _edt(solid, gw, gh, outside_solid)
	var covered := PackedByteArray()
	covered.resize(n)
	var chain: Array = []
	var fill: Array = []
	var chain_win := _ceil_sqrt(chain_cap2)
	for i in n:
		if solid[i] == 0 or half[i] == 0 or covered[i] == 1:
			continue
		var cx := i % gw
		var cy := i / gw
		if not _is_outline(solid, gw, gh, cx, cy, outside_solid):
			continue
		var c := _best_centre(d2, gw, gh, cx, cy, chain_win, chain_cap2)
		chain.append([i, c[0], c[1], c[2]])
		_cover(covered, solid, gw, gh, int(c[0]), int(c[1]), int(c[2]))
	var fill_win := _ceil_sqrt(fill_cap2)
	for i in n:
		if solid[i] == 0 or half[i] == 0 or covered[i] == 1:
			continue
		var cx := i % gw
		var cy := i / gw
		var c := _best_centre(d2, gw, gh, cx, cy, fill_win, fill_cap2)
		fill.append([i, c[0], c[1], c[2]])
		_cover(covered, solid, gw, gh, int(c[0]), int(c[1]), int(c[2]))
	return {"chain": chain, "fill": fill}


## Cover the pixels of set D (the mask `target`) greedily: each round takes the circle
## that covers the most pixels of D not yet covered (a tie goes to the bigger circle,
## then to the first in scan order), and it stops when the best covers fewer than 3.
## A circle is centred on a pixel of D, is at most `cap2` squared pixels, and is as big
## as fits inside the drawn rock (the mask `rock`: the rock around a piece of D counts,
## so a thin piece still gets a big circle). Returns [[key, cx, cy, r2]] in the order
## taken.
@warning_ignore("integer_division")
static func _greedy_cover(target: PackedByteArray, rock: PackedByteArray, gw: int, gh: int, cap2: int) -> Array:
	var n := gw * gh
	var out: Array = []
	var d2 := _edt(rock, gw, gh, false)
	# The candidate centres (the pixels of D, in scan order), the squared radius of
	# each one's circle, and how many uncovered pixels of D each one's circle holds.
	var cand := PackedInt32Array()
	var r2s := PackedInt32Array()
	for i in n:
		if target[i] == 1:
			cand.append(i)
			r2s.append(mini(d2[i], cap2))
	if cand.is_empty():
		return out
	var covered := PackedByteArray()
	covered.resize(n)
	var score := PackedInt32Array()
	score.resize(cand.size())
	for k in cand.size():
		score[k] = _fresh(target, covered, gw, gh, cand[k], r2s[k])
	var span := 2 * _ceil_sqrt(cap2)
	while true:
		var best := -1
		for k in cand.size():
			if score[k] >= 3 and (best < 0 or score[k] > score[best] or (score[k] == score[best] and r2s[k] > r2s[best])):
				best = k
		if best < 0:
			break
		var bi := cand[best]
		var bx := bi % gw
		var by := bi / gw
		_cover(covered, target, gw, gh, bx, by, r2s[best])
		out.append([bi, bx, by, r2s[best]])
		# Only the circles that overlap the one just taken have a new count.
		for k in cand.size():
			var kx := cand[k] % gw
			var ky := cand[k] / gw
			if absi(kx - bx) <= span and absi(ky - by) <= span and score[k] > 0:
				score[k] = _fresh(target, covered, gw, gh, cand[k], r2s[k])
	return out


## How many pixels of `target` not yet in `covered` lie inside the circle of squared
## radius `r2` centred on pixel `i`.
@warning_ignore("integer_division")
static func _fresh(target: PackedByteArray, covered: PackedByteArray, gw: int, gh: int, i: int, r2: int) -> int:
	var cx := i % gw
	var cy := i / gw
	var reach := _isqrt(r2)
	var fresh := 0
	for y in range(maxi(0, cy - reach), mini(gh - 1, cy + reach) + 1):
		for x in range(maxi(0, cx - reach), mini(gw - 1, cx + reach) + 1):
			var j := y * gw + x
			if target[j] == 1 and covered[j] == 0 and (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r2:
				fresh += 1
	return fresh


## The plan `plan` with its `rocks` and `rocks_unpaired` taken from `result` (what
## trace() returned), as text: a fixed key order, whole numbers only, and one
## trailing newline.
static func plan_text(plan: Dictionary, result: Dictionary) -> String:
	var copy: Dictionary = plan.duplicate(true)
	copy["rocks"] = result["rocks"]
	copy["rocks_unpaired"] = result["rocks_unpaired"]
	var keys: Array = []
	for k: String in KEY_ORDER:
		if copy.has(k):
			keys.append(k)
	var rest: Array = []
	for k: Variant in copy.keys():
		if not (str(k) in KEY_ORDER):
			rest.append(str(k))
	rest.sort()
	keys.append_array(rest)
	var lines: Array = []
	for k: String in keys:
		lines.append("  %s: %s" % [JSON.stringify(k), _top_value(copy[k])])
	return "{\n" + ",\n".join(PackedStringArray(lines)) + "\n}\n"


## A top-level value: a short list or object on one line, a list of lists or objects
## one item to a line.
static func _top_value(v: Variant) -> String:
	if v is Array:
		var a: Array = v
		if a.is_empty():
			return "[]"
		var flat := true
		for e: Variant in a:
			if e is Array or e is Dictionary:
				flat = false
		if flat:
			return _inline(v)
		var items: Array = []
		for e: Variant in a:
			items.append("    " + _inline(e))
		return "[\n" + ",\n".join(PackedStringArray(items)) + "\n  ]"
	return _inline(v)


## A value on one line: numbers whole, text quoted, lists and objects in brackets.
static func _inline(v: Variant) -> String:
	if v is Dictionary:
		var d: Dictionary = v
		var parts: Array = []
		for k: Variant in d.keys():
			parts.append("%s: %s" % [JSON.stringify(str(k)), _inline(d[k])])
		return "{" + ", ".join(PackedStringArray(parts)) + "}"
	if v is Array:
		var parts: Array = []
		for e: Variant in (v as Array):
			parts.append(_inline(e))
		return "[" + ", ".join(PackedStringArray(parts)) + "]"
	if v is String:
		return JSON.stringify(v)
	if v is bool:
		return "true" if v else "false"
	if v == null:
		return "null"
	return str(int(v))

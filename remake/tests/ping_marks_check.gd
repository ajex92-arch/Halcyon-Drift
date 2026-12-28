extends Node
## WHAT THIS IS: the check of the white ping marks (PingGlyphs, and the marks PingDraw lists and the minimap
## draws). It proves the numbers and the shapes of the marks (sizes, the pulse at birth, the fade at the end of
## life, one distinct white symbol per kind, the minimap's own shapes), which pings get a mark (every live ping of
## the team that is not refused, plain pings included), that a merged repeat restarts the pulse with one mark, that
## the map asks to be redrawn while a mark shows, and, by reading the code's text, that no mark carries a word and
## that both the map and the minimap call the drawing function.
##
## HOW IT WORKS: setup() takes the finished World and stops its clock; the first physics tick of this node runs
## every case at once and quits. Nothing waits (no await). Everything the marks job adds is reached by name through
## the loaded script, a method list or has_method with callv, never by a typed call, so a tree that lacks it fails
## by counted FAIL lines and never by a parse error. Every pass or fail goes through one helper, _check(), which
## prints one line and counts. A ping is sent through the order queue like the team wheel does and carried out by
## one world tick; the cases use different seats so the flood limits of one never decide another, and move the
## match clock by hand (as tests/ping_check.gd does) to let the gap between two pings pass. The look itself (the
## picture) is not drawn here: the lead looks at it.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-jungle --no-admiral-ai --seed=7 --test=ping_marks_check
##
## HOW TO READ THE OUTPUT: one line per check, "PASS <label>" or "FAIL <label> <what is wrong>", then
## "ping_marks_check: N checks, M failures" and, when M is 0, "ping_marks_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=ping_marks_check (it loads tests/<name>.gd, adds it after the World
## and calls setup()). It only reads the game it runs in.

## The script of the drawing class, tested for before it is loaded.
const GLYPHS_PATH := "res://scripts/ui/rts/ping_glyphs.gd"
## The script of the map's ping drawing.
const DRAW_PATH := "res://scripts/ui/rts/ping_draw.gd"
## The script of the minimap (read as text only).
const MINIMAP_PATH := "res://scripts/ui/minimap.gd"
## The four kinds that are drawn white.
const WHITE_KINDS := ["look", "attack", "defend", "retreat"]
## Every kind of ping.
const ALL_KINDS := ["look", "attack", "defend", "retreat", "danger"]
## The static function of PingDraw that gives a team's marks without an instance (the minimap's route).
const STATIC_ROUTE := "team_marks"
## The static function of PingDraw that gives how many redraws the marks asked for (the check's counter).
const COUNTER_NAME := "redraw_requests"

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have printed a line.
var _checks := 0
## How many of them failed.
var _fails := 0
## The script of PingGlyphs, or null when the file is missing.
var _pg: Script
## The names of the methods of PingGlyphs.
var _pg_names := {}
## The script of PingDraw.
var _pd: Script
## The names of the methods of PingDraw.
var _pd_names := {}
## A PingDraw for team 0 (the human's team in the check).
var _d0: PingDraw
## A PingDraw for team 1 (its book is never written here, so it stays empty).
var _d1: PingDraw


## main.gd calls this once, right after the World is built. The match's own clock stops: the check takes the ticks.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)


## Godot calls this every tick. On the first one, run every case, print the result and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Run every case and print the verdict.
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_load_scripts()
	_p01()
	_p02()
	_p03()
	_p04()
	_p05()
	_p09()
	_p11()
	_p12()
	_p14()
	_world_cases()
	print("ping_marks_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("ping_marks_check: 0 failures")
	print("RESULT ping_marks_check %d failures, %d ms" % [_fails, Time.get_ticks_msec() - t0])


## Print a PASS or FAIL line for the check `what` (`ok` = it passed), with a `detail`, and count the failure.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", what, detail if not ok else ""])
	if not ok:
		_fails += 1


## Load the two scripts that the job adds to or makes, each only when its file is there, and list their methods.
func _load_scripts() -> void:
	if ResourceLoader.exists(GLYPHS_PATH):
		_pg = load(GLYPHS_PATH)
	if ResourceLoader.exists(DRAW_PATH):
		_pd = load(DRAW_PATH)
	if _pg != null:
		for m: Dictionary in _pg.get_script_method_list():
			_pg_names[str(m["name"])] = true
	if _pd != null:
		for m: Dictionary in _pd.get_script_method_list():
			_pd_names[str(m["name"])] = true
	_check("P00 the PingGlyphs script is there with its five functions", _pg != null and _pg_names.has("size_of") and _pg_names.has("shape") and _pg_names.has("pulse_scale") and _pg_names.has("fade_alpha") and _pg_names.has("draw_mark"), str(_pg_names.keys()))


## Call the static function `fn` of PingGlyphs with `args`; null when the function is missing.
func _pg_call(fn: String, args: Array) -> Variant:
	if _pg == null or not _pg_names.has(fn):
		return null
	return _pg.callv(fn, args)


## A number answered by PingGlyphs (or -1.0 when it is not a number, so a missing function never passes).
func _num(v: Variant) -> float:
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return -1.0


## True when `a` and `b` differ by less than `eps`.
func _near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) < eps


## The size PingGlyphs gives for `kind`, on the map or on the minimap.
func _size_of(kind: String, on_minimap: bool) -> float:
	return _num(_pg_call("size_of", [kind, on_minimap]))


## The strokes PingGlyphs gives for `kind` at `size` (empty when anything is missing).
func _shape(kind: String, size: float, on_minimap: bool) -> Array:
	var v: Variant = _pg_call("shape", [kind, size, on_minimap])
	if v is Array:
		return v as Array
	return []


## One text that stands for a whole stroke list, so two shapes can be compared.
func _sig(strokes: Array) -> String:
	var parts := PackedStringArray()
	for s: Variant in strokes:
		if s is Dictionary:
			var d: Dictionary = s
			parts.append("%s/%s/%s" % [str(d.get("pts", "")), str(d.get("closed", "")), str(d.get("fill", ""))])
	return "|".join(parts)


## Is `s` a well-formed stroke: exactly the keys pts, closed and fill, two or more points, two booleans?
func _stroke_ok(s: Variant) -> bool:
	if not (s is Dictionary):
		return false
	var d: Dictionary = s
	var ks: Array = d.keys()
	ks.sort()
	if ks != ["closed", "fill", "pts"]:
		return false
	if not (d["pts"] is PackedVector2Array) or typeof(d["closed"]) != TYPE_BOOL or typeof(d["fill"]) != TYPE_BOOL:
		return false
	return (d["pts"] as PackedVector2Array).size() >= 2


## The points of stroke `s`.
func _pts(s: Variant) -> PackedVector2Array:
	var d: Dictionary = s
	return d["pts"] as PackedVector2Array


## The middle of the points of stroke `s` (the average).
func _centroid(s: Variant) -> Vector2:
	var pts := _pts(s)
	var sum := Vector2.ZERO
	for p: Vector2 in pts:
		sum += p
	return sum / float(maxi(pts.size(), 1))


## The larger of the width and the height of stroke `s`.
func _extent(s: Variant) -> float:
	var pts := _pts(s)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p: Vector2 in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return maxf(hi.x - lo.x, hi.y - lo.y)


# --- the pure cases -------------------------------------------------------------------------

## P01: each of the four white kinds has strokes of its own (a distinct vertex list), well-formed, no text, and the
## colours are ICE with a VOID outline 1.5 pixels wide.
func _p01() -> void:
	var sigs := {}
	var present := true
	var formed := true
	for k: String in WHITE_KINDS:
		var st := _shape(k, 20.0, false)
		present = present and not st.is_empty()
		for s: Variant in st:
			formed = formed and _stroke_ok(s)
		sigs[k] = _sig(st)
	_check("P01 each white kind has strokes", present, str(sigs.keys()))
	_check("P01 every stroke has exactly pts, closed and fill (points only: no text)", present and formed)
	var distinct := present
	for i in WHITE_KINDS.size():
		for j in range(i + 1, WHITE_KINDS.size()):
			if str(sigs[WHITE_KINDS[i]]) == str(sigs[WHITE_KINDS[j]]):
				distinct = false
	_check("P01 the four white kinds have four distinct shapes", distinct)
	var consts: Dictionary = _pg.get_script_constant_map() if _pg != null else {}
	_check("P01 the white is ICE", consts.get("INK", Color(0, 0, 0, 0)) == Palette.ICE, str(consts.get("INK", "missing")))
	_check("P01 the outline is VOID", consts.get("OUTLINE", Color(0, 0, 0, 0)) == Palette.VOID, str(consts.get("OUTLINE", "missing")))
	_check("P01 the outline is 1.5 pixels wide", _near(_num(consts.get("OUTLINE_PX", null)), 1.5), str(consts.get("OUTLINE_PX", "missing")))
	var src := FileAccess.get_file_as_string(GLYPHS_PATH)
	_check("P01 the glyph source is read and names Palette.ICE and Palette.VOID", not src.is_empty() and src.contains("Palette.ICE") and src.contains("Palette.VOID"), "bytes %d" % src.length())


## P02: danger has no strokes of its own (it is Glyphs.danger) and is 14 pixels or more on the minimap.
func _p02() -> void:
	var present := _pg != null and _pg_names.has("shape")
	_check("P02 danger has an empty stroke list on the map and on the minimap", present and _shape("danger", 22.0, false).is_empty() and _shape("danger", 14.0, true).is_empty())
	var mini := _size_of("danger", true)
	_check("P02 the danger sign is 14 pixels or more on the minimap", mini >= 14.0, str(mini))


## P03: size_of for every kind, on the map and on the minimap, is the number the job fixes.
func _p03() -> void:
	var world_want := {"look": 16.0, "attack": 20.0, "defend": 20.0, "retreat": 20.0, "danger": 22.0}
	var mini_want := {"look": 8.0, "attack": 8.0, "defend": 9.0, "retreat": 9.0}
	for k: String in ALL_KINDS:
		var got := _size_of(k, false)
		_check("P03 size_of(%s) on the map is %s" % [k, world_want[k]], _near(got, float(world_want[k])), str(got))
	for k: String in mini_want:
		var got := _size_of(k, true)
		_check("P03 size_of(%s) on the minimap is %s" % [k, mini_want[k]], _near(got, float(mini_want[k])), str(got))


## P04: the placing pulse is 2 at age 0, 1 from age 18, never below 1, never above 2, and goes down in a straight line.
func _p04() -> void:
	var at0 := _num(_pg_call("pulse_scale", [0]))
	var at18 := _num(_pg_call("pulse_scale", [18]))
	var at9 := _num(_pg_call("pulse_scale", [9]))
	var before := _num(_pg_call("pulse_scale", [-3]))
	_check("P04 the pulse is 2.0 at age 0", _near(at0, 2.0), str(at0))
	_check("P04 the pulse is 1.0 at age 18", _near(at18, 1.0), str(at18))
	_check("P04 the pulse is 1.5 half way (age 9)", _near(at9, 1.5), str(at9))
	_check("P04 an age before birth is held at 2.0", _near(before, 2.0), str(before))
	var ok := _pg_names.has("pulse_scale")
	var last := 3.0
	for age in range(0, 200):
		var v := _num(_pg_call("pulse_scale", [age]))
		ok = ok and v >= 1.0 and v <= last + 0.0001
		last = v
	_check("P04 for ages 0 to 199 the pulse never goes below 1 and never rises", ok, "last %s" % str(last))


## P05: the fade is 1 up to age 960, 0.4 at age 1200 and after, and straight between.
func _p05() -> void:
	var a0 := _num(_pg_call("fade_alpha", [0]))
	var a960 := _num(_pg_call("fade_alpha", [960]))
	var a961 := _num(_pg_call("fade_alpha", [961]))
	var a1080 := _num(_pg_call("fade_alpha", [1080]))
	var a1200 := _num(_pg_call("fade_alpha", [1200]))
	var a1300 := _num(_pg_call("fade_alpha", [1300]))
	_check("P05 the alpha is 1.0 at age 0 and at age 960", _near(a0, 1.0) and _near(a960, 1.0), "%s %s" % [a0, a960])
	_check("P05 the alpha is a little under 1 at age 961", a961 < 1.0 and a961 > 0.99, str(a961))
	_check("P05 the alpha is 0.7 half way (age 1080)", _near(a1080, 0.7), str(a1080))
	_check("P05 the alpha is 0.4 at age 1200 and after", _near(a1200, 0.4) and _near(a1300, 0.4), "%s %s" % [a1200, a1300])
	var ok := _pg_names.has("fade_alpha")
	var last := 2.0
	for age in range(0, 1300, 10):
		var v := _num(_pg_call("fade_alpha", [age]))
		ok = ok and v >= 0.4 - 0.0001 and v <= last + 0.0001
		last = v
	_check("P05 the alpha never rises and never goes below 0.4", ok, "last %s" % str(last))


## P09: the minimap shapes: Look is four open brackets, one in each corner; Retreat is three filled dots 120 degrees
## apart (no ring and no chevron); neither is the ring or the chevron the minimap already draws.
func _p09() -> void:
	var look := _shape("look", 8.0, true)
	var brackets := look.size() == 4
	var corners := {}
	for s: Variant in look:
		brackets = brackets and _stroke_ok(s)
		if _stroke_ok(s):
			var d: Dictionary = s
			brackets = brackets and not bool(d["closed"]) and not bool(d["fill"]) and (d["pts"] as PackedVector2Array).size() == 3
			var c := _centroid(s)
			corners["%d%d" % [signi(int(c.x * 100.0)), signi(int(c.y * 100.0))]] = true
	_check("P09 the minimap Look is four open brackets", brackets, "%d strokes" % look.size())
	_check("P09 the four brackets stand in the four corners", corners.size() == 4, str(corners.keys()))
	var retreat := _shape("retreat", 9.0, true)
	var dots := retreat.size() == 3
	var small := true
	var angles: Array = []
	for s: Variant in retreat:
		dots = dots and _stroke_ok(s)
		if _stroke_ok(s):
			var d: Dictionary = s
			dots = dots and bool(d["fill"])
			small = small and _extent(s) <= 3.0
			angles.append(rad_to_deg(_centroid(s).angle()))
	_check("P09 the minimap Retreat is three filled dots", dots, "%d strokes" % retreat.size())
	_check("P09 each dot is small (a dot, not a ring or a chevron)", dots and small)
	var even := angles.size() == 3
	if even:
		var diffs: Array = []
		for i in 3:
			diffs.append(fposmod(float(angles[(i + 1) % 3]) - float(angles[i]), 360.0))
		diffs.sort()
		even = _near(float(diffs[0]), 120.0, 1.0) and _near(float(diffs[2]), 120.0, 1.0)
	_check("P09 the three dots are evenly round the middle", even, str(angles))


## P11: the words scan: neither ping_draw.gd nor ping_glyphs.gd calls draw_string or draw_string_outline. Each source
## is read first and must not be empty, so an unreadable file is a failure and never a pass.
func _p11() -> void:
	for path: String in [DRAW_PATH, GLYPHS_PATH]:
		var src := FileAccess.get_file_as_string(path)
		_check("P11 %s is read (not empty)" % path.get_file(), not src.is_empty(), "bytes %d" % src.length())
		var found := PackedStringArray()
		for word: String in ["draw_string", "draw_char", "draw_multiline_string"]:
			if src.contains(word):
				found.append(word)
		_check("P11 %s calls no text command (draw_string, draw_char, draw_multiline_string and their outline forms)" % path.get_file(), not src.is_empty() and found.is_empty(), ",".join(found))


## The text of function `fn` in `src`: from its "func" line to the blank gap or the next function, "" when absent.
func _body_of(src: String, fn: String) -> String:
	var start := src.find("func %s(" % fn)
	if start < 0:
		return ""
	var end := src.length()
	for stop: String in ["\n\n\n", "\nfunc ", "\nstatic func "]:
		var at := src.find(stop, start + 5)
		if at >= 0:
			end = mini(end, at)
	return src.substr(start, end - start)


## P12: the map's draw path calls PingGlyphs.draw_mark and no longer calls the old per-line mark; the minimap's moving
## layer (_draw_live()) reaches PingGlyphs.draw_mark once per mark: one call site, inside a loop, in the new function
## that _draw_live() calls (guarded by vt >= 0), and not inside _draw_marks.
func _p12() -> void:
	var draw_src := FileAccess.get_file_as_string(DRAW_PATH)
	var draw_body := _body_of(draw_src, "_draw")
	_check("P12 ping_draw.gd is read and has a _draw()", not draw_src.is_empty() and not draw_body.is_empty(), "bytes %d" % draw_src.length())
	_check("P12 PingDraw._draw() calls PingGlyphs.draw_mark (through mark_at)", draw_src.contains("PingGlyphs.draw_mark("), "no call in the file")
	_check("P12 PingDraw._draw() loops over marks() and calls mark_at(", draw_body.contains("marks()") and draw_body.contains("mark_at("), "_draw() lacks marks() or mark_at(")
	_check("P12 the old mark_at(b, px) call in the order-line loop is gone", not draw_body.is_empty() and not draw_body.contains("mark_at(b"), "still there")
	var mm_src := FileAccess.get_file_as_string(MINIMAP_PATH)
	_check("P12 minimap.gd is read (not empty)", not mm_src.is_empty(), "bytes %d" % mm_src.length())
	var needle := "PingGlyphs.draw_mark("
	var count := mm_src.count(needle)
	_check("P12 minimap.gd has exactly one PingGlyphs.draw_mark call site", count == 1, "%d call sites" % count)
	if count != 1:
		return
	var at := mm_src.find(needle)
	var fstart := maxi(mm_src.rfind("\nfunc ", at), mm_src.rfind("\nstatic func ", at))
	var head := mm_src.substr(fstart + 1, 120)
	var fname := head.get_slice("(", 0).get_slice("func ", 1).strip_edges()
	var fbody := _body_of(mm_src, fname)
	var lines := fbody.split("\n")
	var call_line := -1
	for i in lines.size():
		if lines[i].contains(needle):
			call_line = i
	var in_loop := false
	if call_line >= 0:
		var indent := lines[call_line].length() - lines[call_line].lstrip("\t").length()
		for i in call_line:
			var ind := lines[i].length() - lines[i].lstrip("\t").length()
			if lines[i].lstrip("\t").begins_with("for ") and ind < indent:
				in_loop = true
	_check("P12 the call site is inside a for loop of its own function", in_loop, "function '%s'" % fname)
	var draw_all := _body_of(mm_src, "_draw_live")
	_check("P12 the minimap _draw_live() is the draw of its moving layer", mm_src.contains("_live.draw.connect(_draw_live)"), "no connect in the file")
	_check("P12 the minimap _draw_live() calls that function (%s)" % fname, not fname.is_empty() and draw_all.contains("%s(" % fname), fname)
	var guarded := false
	var dlines := draw_all.split("\n")
	for i in dlines.size():
		if not fname.is_empty() and dlines[i].contains("%s(" % fname):
			guarded = dlines[i].contains("vt >= 0") or (i > 0 and dlines[i - 1].contains("vt >= 0"))
	_check("P12 that call is guarded by vt >= 0 (a spectator has no marks)", guarded)
	var marks_body := _body_of(mm_src, "_draw_marks")
	_check("P12 the call is beside _draw_marks, not inside it", not marks_body.is_empty() and not marks_body.contains("PingGlyphs") and not marks_body.contains("%s(" % fname))


## P14: the danger sign keeps its stroke at map zoom. Glyphs.danger clamps its stroke in canvas units (at least 1.5), so
## at zoom 0.25 (px 4) a call with size * px would draw a 0.75 screen pixel line: on the map (px not 1) draw_mark must draw
## it under a scale of px, at the origin with the screen size, and put the transform back (source read of the danger branch).
func _p14() -> void:
	var src := FileAccess.get_file_as_string(GLYPHS_PATH)
	var body := _body_of(src, "draw_mark")
	_check("P14 ping_glyphs.gd is read and has a draw_mark()", not src.is_empty() and not body.is_empty(), "bytes %d" % src.length())
	var start := body.find("KIND_DANGER")
	var stop := body.find("return", start) if start >= 0 else -1
	var branch := body.substr(start, stop - start) if start >= 0 and stop > start else ""
	_check("P14 the danger branch of draw_mark is found", not branch.is_empty())
	var scaled := branch.count("draw_set_transform(") >= 2 and branch.contains("Vector2(px, px)") and branch.contains("Vector2.ZERO, size")
	_check("P14 on the map the danger sign is drawn under a scale of px (set, drawn at the origin, put back), so its stroke is at least 1.5 screen pixels at px 4", scaled, "branch: %s" % branch.replace("\n", " "))


# --- the cases that need the running match -------------------------------------------------

## A computer pilot's brain of team 0 that flies a live ship now (a pilot of seat 0 to 4, not a crew), or null.
func _find_brain() -> PilotAI:
	for prof: PilotProfile in world.pilot_ai.keys():
		if prof.team != 0 or prof.is_crew or prof.slot >= Rules.PILOTS_PER_TEAM:
			continue
		var s := prof.ship
		if s != null and is_instance_valid(s) and s.alive and prof.state == "flying":
			return world.pilot_ai[prof] as PilotAI
	return null


## Take `ticks` whole ticks of the world.
func _step(ticks: int) -> void:
	for i in ticks:
		world._physics_process(1.0 / 60.0)


## Let `ticks` ticks pass for the flood limits by moving the clock (no pilot flies on meanwhile).
func _wait(ticks: int) -> void:
	world.tick_count += ticks


## Send a plain PING for team 0 from `seat`: kind `what` at point (x, 0). Gives "" or the refusal text.
func _send(seat: int, what: String, x: int) -> String:
	var rec := Order.make(OrderKinds.PING, 0, seat, true, {"what": what}, [], "point", Vector2i(x, 0))
	return world.orders.submit(rec)


## An order "attack" from the test seat to the pilot of seat `slot` at point (x, 0): 301 ticks pass first (the flood
## gap), the order is sent, one tick carries it out, and the live order waiting for that pilot comes back (or null).
func _order_at(slot: int, x: int) -> Ping:
	_wait(301)
	var rec := Order.make(OrderKinds.PING, 0, OrderKinds.TEST_SEAT, false, {"what": "attack", "to": slot}, [], "point", Vector2i(x, 0))
	var msg := world.orders.submit(rec)
	_step(1)
	if msg != "":
		_check("an order to pilot %d at %d is accepted" % [slot + 1, x], false, msg)
	return (world.pings[0] as PingBook).newest_sent_to(slot, world.tick_count)


## The marks PingDraw `d` lists now ([] when it has no marks() at all).
func _marks_of(d: PingDraw) -> Array:
	if not d.has_method("marks"):
		return []
	var v: Variant = d.callv("marks", [])
	if v is Array:
		return v as Array
	return []


## The marks team `team` should show now, worked from its book: every live ping that is not refused, oldest first.
func _expected_marks(team: int) -> Array:
	var out: Array = []
	var book := world.pings[team] as PingBook
	for p: Ping in book.live(world.tick_count):
		if p.state == PingData.STATE_REFUSED:
			continue
		out.append({"kind": p.what, "point": p.point, "age": world.tick_count - p.born, "state": p.state})
	return out


## How many of `marks` stand at point (x, 0).
func _at_x(marks: Array, x: int) -> int:
	var n := 0
	for m: Variant in marks:
		if m is Dictionary and (m as Dictionary).get("point", Vector2(-1.0, -1.0)) == Vector2(float(x), 0.0):
			n += 1
	return n


## The mark of `marks` that stands at point (x, 0), or an empty dictionary.
func _mark_at_x(marks: Array, x: int) -> Dictionary:
	for m: Variant in marks:
		if m is Dictionary and (m as Dictionary).get("point", Vector2(-1.0, -1.0)) == Vector2(float(x), 0.0):
			return m as Dictionary
	return {}


## The cases P06, P07, P08, P10 and P13 on the running match, in the order the clock needs.
func _world_cases() -> void:
	_d0 = PingDraw.new()
	world.add_child(_d0)
	_d0.setup(world, 0)
	_d1 = PingDraw.new()
	world.add_child(_d1)
	_d1.setup(world, 1)
	var waited := 0
	while _find_brain() == null and waited < 6000:
		_step(30)
		waited += 30
	var empty_book := (world.pings[0] as PingBook).is_empty() and (world.pings[1] as PingBook).is_empty()
	_check("P10 setup: both books are empty before the cases", empty_book)
	_check("P10 PingDraw has wants_redraw()", _d0.has_method("wants_redraw"))
	_check("P10 with an empty book wants_redraw() is false", _d0.has_method("wants_redraw") and not bool(_d0.callv("wants_redraw", [])) and not bool(_d1.callv("wants_redraw", [])))
	_p06()
	_send_plain()
	_p07()
	_p08()
	_p10()
	_p13()
	_d0.queue_free()
	_d1.queue_free()


## P06: a refused order lists no mark; an accepted order lists its mark with the state "accepted" (the dot).
func _p06() -> void:
	var brain := _find_brain()
	_check("P06 a flying pilot of team 0 exists for the cases", brain != null)
	if brain == null:
		return
	var prof := brain.profile
	var ship := prof.ship
	var slot := prof.slot
	brain.think_t = 1.0e9
	brain.state = "lane"
	ship.global_position = Vector2(1000.0, 0.0)
	_check("P06 PingDraw has marks()", _d0.has_method("marks"))
	# A refused order: the pilot is retreating when it answers.
	var a := _order_at(slot, 600)
	brain.state = "retreat"
	PilotPings.think(world, ship, brain)
	brain.state = "lane"
	_check("P06 setup: the first order was refused", a != null and a.state == PingData.STATE_REFUSED, "" if a == null else a.state)
	var after_refusal := _marks_of(_d0)
	_check("P06 a refused order lists no mark", _d0.has_method("marks") and _at_x(after_refusal, 600) == 0 and after_refusal == _expected_marks(0), str(after_refusal))
	# An accepted order.
	var b := _order_at(slot, 500)
	PilotPings.think(world, ship, brain)
	_check("P06 setup: the second order was accepted", b != null and b.state == PingData.STATE_ACCEPTED, "" if b == null else b.state)
	var after_accept := _marks_of(_d0)
	var mk := _mark_at_x(after_accept, 500)
	_check("P06 an accepted order lists its mark with the state accepted", not mk.is_empty() and str(mk.get("state", "")) == PingData.STATE_ACCEPTED and str(mk.get("kind", "")) == "attack", str(after_accept))
	_check("P06 the refused order still has no mark beside it", _d0.has_method("marks") and _at_x(after_accept, 600) == 0)


## Send one plain ping of each kind for team 0 from five seats (the danger kind twice), and carry them out.
func _send_plain() -> void:
	var sent := ""
	sent += _send(0, "look", 1100)
	sent += _send(1, "attack", 1200)
	sent += _send(2, "defend", 1300)
	sent += _send(3, "retreat", 1400)
	sent += _send(4, "danger", 1500)
	sent += _send(4, "danger", 1600)
	_step(1)
	_check("P07 setup: the six plain pings were accepted", sent == "", sent)


## P07: marks() lists every live non-refused ping of the team, plain pings included, with the four keys, in the
## book's order; entries() stays the order lines only (keys from, to, dotted); the static route gives the same list.
func _p07() -> void:
	var marks := _marks_of(_d0)
	var want := _expected_marks(0)
	_check("P07 marks() lists exactly the live non-refused pings of the team, oldest first", _d0.has_method("marks") and marks == want and want.size() >= 7, "got %d, want %d" % [marks.size(), want.size()])
	var kinds := {}
	var keys_ok := not marks.is_empty()
	for m: Variant in marks:
		var d: Dictionary = m
		var ks: Array = d.keys()
		ks.sort()
		keys_ok = keys_ok and ks == ["age", "kind", "point", "state"]
		kinds[str(d.get("kind", ""))] = int(kinds.get(str(d.get("kind", "")), 0)) + 1
	_check("P07 each mark has the keys kind, point, age and state", keys_ok)
	_check("P07 the plain pings are marked: look, attack, defend, retreat and two dangers", int(kinds.get("look", 0)) >= 1 and int(kinds.get("attack", 0)) >= 2 and int(kinds.get("defend", 0)) == 1 and int(kinds.get("retreat", 0)) == 1 and int(kinds.get("danger", 0)) == 2, str(kinds))
	var ents := _d0.entries()
	var ent_ok := ents.size() == 1
	for e: Dictionary in ents:
		var ks: Array = e.keys()
		ks.sort()
		ent_ok = ent_ok and ks == ["dotted", "from", "to"]
	_check("P07 entries() is unchanged: one order line only, keys from, to, dotted", ent_ok, str(ents))
	var has_route := _pd != null and _pd_names.has(STATIC_ROUTE)
	_check("P07 PingDraw has the static route %s(world, team)" % STATIC_ROUTE, has_route)
	if has_route:
		var routed: Variant = _pd.callv(STATIC_ROUTE, [world, 0])
		_check("P07 the static route gives the same marks as marks()", routed is Array and routed == marks, str(routed))


## P08: a merge (the same kind, the same seat, within MERGE_TICKS) renews born, so the age restarts at once, with one
## mark only and no count.
func _p08() -> void:
	_check("P08 setup: the first ping of the seat was accepted", _send(5, "look", 2100) == "")
	_step(1)
	_wait(30)
	var before := _marks_of(_d0)
	var first := _mark_at_x(before, 2100)
	_check("P08 before the repeat the mark is at least 30 ticks old", _d0.has_method("marks") and not first.is_empty() and int(first.get("age", 0)) >= 30, str(first))
	var answer := _send(5, "look", 2200)
	_step(1)
	var after := _marks_of(_d0)
	var second := _mark_at_x(after, 2200)
	_check("P08 the repeat is accepted (merged)", answer == "", answer)
	_check("P08 the merge moved the one mark: none at the old point, one at the new", _d0.has_method("marks") and _at_x(after, 2100) == 0 and _at_x(after, 2200) == 1, str(after))
	_check("P08 the merged mark's age restarted (at most 2 ticks)", not second.is_empty() and int(second.get("age", 99)) <= 2, str(second))
	_check("P08 the merge added no mark: the count is the same as before (and not zero)", before.size() >= 1 and after.size() == before.size(), "%d then %d" % [before.size(), after.size()])
	_check("P08 the marks still equal the live non-refused book", after == _expected_marks(0))


## P10: with a plain ping in the book wants_redraw() is true.
func _p10() -> void:
	var yes := _d0.has_method("wants_redraw") and bool(_d0.callv("wants_redraw", []))
	_check("P10 with plain pings in the book wants_redraw() is true", yes)
	var other := _d1.has_method("wants_redraw") and not bool(_d1.callv("wants_redraw", []))
	_check("P10 the other team's empty book still gives false", other)


## P13: the redraw is requested while wants_redraw() is true: the counter rises when _process runs with a plain ping
## in the book and does not rise with an empty book.
func _p13() -> void:
	var has_counter := _pd != null and _pd_names.has(COUNTER_NAME)
	_check("P13 PingDraw has the redraw counter %s()" % COUNTER_NAME, has_counter)
	if not has_counter:
		return
	var c0 := int(_pd.callv(COUNTER_NAME, []))
	_d0._process(0.016)
	var c1 := int(_pd.callv(COUNTER_NAME, []))
	_d1._process(0.016)
	var c2 := int(_pd.callv(COUNTER_NAME, []))
	_check("P13 with a plain ping in the book _process asks for a redraw (the counter rose)", c1 > c0, "%d then %d" % [c0, c1])
	_check("P13 with an empty book _process asks for no redraw (the counter did not rise)", c2 == c1, "%d then %d" % [c1, c2])
	# Once more when the last mark goes: a node that drew last frame (its flag is set here) and now has nothing asks once, then stops.
	_d1._drawn = true
	var c3 := int(_pd.callv(COUNTER_NAME, []))
	_d1._process(0.016)
	var c4 := int(_pd.callv(COUNTER_NAME, []))
	_d1._process(0.016)
	var c5 := int(_pd.callv(COUNTER_NAME, []))
	_check("P13 one more redraw is asked for when the last mark has gone, then none", c4 == c3 + 1 and c5 == c4, "%d, %d, %d" % [c3, c4, c5])

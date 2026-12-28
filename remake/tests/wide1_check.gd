extends Node
## WHAT THIS IS: the check of the far-zoom icons in one drawing command (WIDE1): the triangle helper LineList reaches as far
## as a smooth line does, and the icon layer puts ready-made icons one after the other into as few drawing commands as their
## points allow. That a player sees no difference is shown by pictures (tests/speed1a_shots.gd), not here.
##
## HOW IT WORKS: setup() waits for the HUD (the overlay makes the icon layer). The helper's cases measure the points of a
## closed line, an open line, a full turn and a thin line. The icon layer's cases look from 20,000 world units across (icons
## on), then hold the layer's own snapshot and hand it made-up records, and read what it handed to the renderer and what it
## keeps ready. The helper and the layer's newer members are reached by name, so on a build without them the cases fail one
## by one. It prints "PASS" or "FAIL" for every case, then "wide1_check: N failures (M checks)".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-admiral-ai --force-hud --seed=7 --test=wide1_check
##
## WHO USES IT: main.gd loads it for --test=wide1_check (it calls setup()).

## Where the helper is.
const LINES_PATH := "res://scripts/world/line_list.gd"
## The team colours put in for the colour case.
const CASE_COLS := [Color(0.0, 1.0, 0.0), Color(0.0, 0.0, 1.0)]

## The running match (set by setup()).
var world: World
## The match's HUD.
var hud: Hud
## The far-zoom icon layer.
var layer: IconLayer
## How many cases ran.
var checks := 0
## How many cases failed.
var fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


## Count one case and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("wide1_check: ", "PASS " if ok else "FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## Wait `n` frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Every case, then the end line.
func _run() -> void:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.overlay != null and hud.overlay.icons != null:
			break
		await get_tree().physics_frame
	_helper()
	_check("the HUD and the icon layer exist (use --force-hud --role=admiral)", hud != null and hud.overlay != null and hud.overlay.icons != null)
	if hud != null and hud.overlay != null and hud.overlay.icons != null:
		layer = hud.overlay.icons
		await _icons()
	IconLayer.active = false
	print("wide1_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


## How far the points of `at` (four at each corner of the line through `pts`) lie from the straight lines of the segments
## that meet at their own corner: the largest of those distances.
func _reach(at: PackedVector2Array, pts: PackedVector2Array) -> float:
	var segs := pts.size() - 1
	var closed := segs > 1
	var most := 0.0
	for i in at.size():
		var k := i / 4
		for s: int in ([posmod(k - 1, segs), posmod(k, segs)] if closed else [0]):
			most = maxf(most, absf((at[i] - pts[s]).dot((pts[s + 1] - pts[s]).normalized().orthogonal())))
	return most


## A new LineList, or null on a build without the helper.
func _list() -> RefCounted:
	if not ResourceLoader.exists(LINES_PATH):
		return null
	return (load(LINES_PATH) as Script).new()


## The helper's cases: how far a closed line (and its solid part), an open line, a full turn, a thinner line and a hard
## line reach.
func _helper() -> void:
	_check("the helper LineList is there", _list() != null)
	if _list() == null:
		return
	var square := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100), Vector2(0, 0)])
	var l := _list()
	l.call("line", square, Color.WHITE, 4.0)
	var at: PackedVector2Array = l.get("at")
	_check("a closed line reaches half its width plus half the border (2.625)", is_equal_approx(_reach(at, square), 2.625) and at.size() == 16, "%.4f, %d points" % [_reach(at, square), at.size()])
	var shades: PackedColorArray = l.get("cols")
	var full := PackedVector2Array()
	for i in at.size():
		if shades[i].a > 0.0:
			full.append(at[i])
	# The solid points come two at a corner, so their corners are counted in twos.
	var solid := 0.0
	for i in full.size():
		var k := i / 2
		solid = maxf(solid, absf((full[i] - square[k]).dot((square[k + 1] - square[k]).normalized().orthogonal())))
	_check("and is solid to half its width less half the border (1.375), as a smooth line is", full.size() == 8 and is_equal_approx(solid, 1.375), "%.4f, %d solid points" % [solid, full.size()])
	var straight := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	l = _list()
	l.call("line", straight, Color.WHITE, 4.0)
	at = l.get("at")
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p: Vector2 in at:
		lo = lo.min(p)
		hi = hi.max(p)
	_check("an open line reaches 2.625 to each side and 1.25 past each end", lo.is_equal_approx(Vector2(-1.25, -2.625)) and hi.is_equal_approx(Vector2(101.25, 2.625)), "%s to %s" % [str(lo), str(hi)])
	var ring := PackedVector2Array()
	for i in 24:
		ring.append(Vector2.from_angle(TAU * float(i) / 23.0) * 50.0)
	l = _list()
	l.call("arc", Vector2.ZERO, 50.0, 0.0, TAU, 24, Color.WHITE, 3.0)
	at = l.get("at")
	_check("a full turn closes and reaches 2.125", absf(_reach(at, ring) - 2.125) < 0.001 and at.size() == 23 * 4, "%.4f, %d points" % [_reach(at, ring), at.size()])
	l = _list()
	l.call("line", straight, Color.WHITE, 1.4)
	_check("a line under two units wide has a thinner border (1.4 reaches 1.225)", is_equal_approx(_reach(l.get("at"), straight), 1.225), "%.4f" % _reach(l.get("at"), straight))
	l = _list()
	l.call("line", straight, Color.WHITE, 4.0, 0.0)
	var cols: PackedColorArray = l.get("cols")
	var clear_used := 0
	for i: int in (l.get("idx") as PackedInt32Array):
		if cols[i].a == 0.0:
			clear_used += 1
	_check("a hard line has no border (two triangles, no clear point used)", (l.get("idx") as PackedInt32Array).size() == 6 and clear_used == 0, "%d numbers, %d clear" % [(l.get("idx") as PackedInt32Array).size(), clear_used])


## A record of the icon layer's snapshot: kind, place, team, shape, living, most, selected (see IconLayer._items).
func _rec(kind: int, at: Vector2, team: int, shape: String, alive: int, most: int, selected: bool) -> Array:
	return [kind, at.x, at.y, team, shape, alive, most, selected]


## Hand the held layer `items` and let it draw them.
func _show(items: Array) -> void:
	layer.set("_items", items)
	layer.queue_redraw()
	await _frames(3)


## The ready icon of record `it` ([] on a build that keeps none).
func _ready_icon(it: Array) -> Array:
	return layer.call("_ready_icon", it) if layer.has_method("_ready_icon") else []


## How many of the colours of the ready icon `pic` are `col`.
func _count(pic: Array, col: Color) -> int:
	return 0 if pic.is_empty() else (pic[1] as PackedColorArray).count(col)


## The last picture of `items` against what their ready icons hold: the points handed over in all, the commands, the longest.
func _handed(items: Array) -> String:
	var want := 0
	for it: Array in items:
		var pic := _ready_icon(it)
		want += 0 if pic.is_empty() else (pic[0] as PackedVector2Array).size()
	var got := 0
	var longest := 0
	var lists: Variant = layer.get("sent")
	var n := 0
	if lists != null:
		for x: int in (lists as PackedInt32Array):
			n += 1
			got += x
			longest = maxi(longest, x)
	return "%d of %d points in %d commands, the longest %d, %s" % [got, want, n, longest, "whole" if want > 0 and got == want and longest <= 65535 else "NOT whole"]


## The icon layer's cases, from 20,000 world units across.
func _icons() -> void:
	var cam := world.camera
	var z := get_viewport().get_visible_rect().size.x / 20000.0
	cam.target_zoom = z
	cam.zoom = Vector2(z, z)
	await _frames(8)
	_check("the icons are on from 20,000 across", IconLayer.active)
	layer.set_process(false)
	var home := world.mothership(0).global_position
	var shapes := IconLayer.SHAPES.keys()
	var many: Array = []
	for i in 400:
		var kind := i % 4
		many.append(_rec(kind, home + Vector2(100.0 * (i % 20), 100.0 * (i / 20)), i % 2, str(shapes[i % shapes.size()]) if kind == 0 else "", 1 + i % 3 if kind == 0 else 1, 3 if kind == 0 else 0, i % 40 == 0))
	await _show(many)
	var told := _handed(many)
	_check("400 icons: every record is drawn and every triangle handed over", layer.icons_drawn == 400 and layer.items().size() == 400 and told.ends_with(" whole"), "%d drawn, %s" % [layer.icons_drawn, told])
	var big: Array = []
	for i in 400:
		big.append(_rec(0, home + Vector2(100.0 * (i % 20), 100.0 * (i / 20)), i % 2, "chevron", 12, 12, true))
	await _show(big)
	told = _handed(big)
	var lists: Variant = layer.get("sent")
	_check("400 large icons: two commands or more, none over 65,535 points, no triangle lost", layer.icons_drawn == 400 and lists != null and (lists as PackedInt32Array).size() >= 2 and told.ends_with(" whole"), told)

	var a := _ready_icon(_rec(0, home, 0, "chevron", 3, 3, false))
	var b := _ready_icon(_rec(0, home + Vector2(500, 500), 0, "chevron", 3, 3, false))
	_check("two records alike share one ready icon", not a.is_empty() and is_same(a, b))
	var other := [_ready_icon(_rec(0, home, 0, "chevron", 2, 3, false)), _ready_icon(_rec(0, home, 0, "chevron", 3, 4, false)),
		_ready_icon(_rec(0, home, 1, "chevron", 3, 3, false)), _ready_icon(_rec(0, home, 0, "bowtie", 3, 3, false)),
		_ready_icon(_rec(0, home, 0, "chevron", 3, 3, true))]
	var own := not a.is_empty()
	for o: Array in other:
		own = own and not o.is_empty() and not is_same(o, a)
	_check("another strength, team, shape or selection has its own", own)
	_check("brackets only on the selected", _count(a, Palette.ICE) == 0 and _count(other[4], Palette.ICE) > 0, "%d and %d points" % [_count(a, Palette.ICE), _count(other[4], Palette.ICE)])
	# Team colours of the case's own, put in where the layer asks for them.
	var script := layer.get_script() as Script
	var rec := _rec(0, home, 0, "chevron", 3, 3, false)
	script.set("check_cols", CASE_COLS)
	await _show([rec])
	var c := _ready_icon(rec)
	_check("a changed team colour is in the next picture", _count(c, CASE_COLS[0]) > 0 and _count(c, Palette.team(0)) == 0, "%d points in the new colour, %d in the old" % [_count(c, CASE_COLS[0]), _count(c, Palette.team(0))])
	script.set("check_cols", [])
	await _show([rec])
	var d := _ready_icon(rec)
	_check("and the palette's colour is back after it", _count(d, Palette.team(0)) > 0 and _count(d, CASE_COLS[0]) == 0, "%d points" % _count(d, Palette.team(0)))
	layer.set_process(true)

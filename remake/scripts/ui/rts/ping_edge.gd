class_name PingEdge
extends Control
## WHAT THIS IS: the edge tab of the team pings. A live ping of the human's team whose point is off the screen gets a small
## dark tab on the screen edge, on the line from the middle of the screen to the point, with the ping's own small white
## symbol on it (the same drawing as on the minimap) and a short square notch on the side toward the point. A tab is never a
## triangle (HudAlarm draws those) and carries no word, digit or letter. It fades as the ping ages, as the mark on the map
## does (PingGlyphs.fade_alpha). A ping that is refused, a ping that has run out and a ping whose point is on the screen get
## no tab, and a viewer with no team (a spectator) gets none. Every live ping off the screen gets its own tab: there is no cap
## and no tidying, so tabs of pings in one direction may overlap (Danger pings are never limited, so there can be many).
##
## HOW IT WORKS: a Control over the whole HUD that lets the mouse through. Once a frame _process() reads the team's marks
## (PingDraw.team_marks, the list the map and the minimap show) and keeps them; while there is a mark to show and the match is
## being played for a viewing team it asks to be redrawn every frame, and when there is nothing it hides itself and sets
## `drawn_tabs` to 0 (so a count read later is never stale). _draw() maps each mark's point to the screen with the viewport's
## canvas transform, as HudAlarm._draw does, makes the tabs with layout() (the walk out along the line from the middle of the
## screen to the point, to a room inside the margin), and draws each: a VOID body (tab_points, a plain rectangle), an ICE edge,
## a rectangular notch toward the point, and the glyph. entries() is the list of marks as {at (screen position), kind, alpha};
## layout() makes the tabs of such a list; both are static so a check can read them without a picture.
##
## WHO USES IT: Hud.setup() makes one (kept as `ping_edge`); tests/ping_marks_b_check.gd reads layout(), entries(),
## tab_points() and drawn_tabs.

## The width (screen pixels) of a tab body.
const TAB_W := 24.0
## The height (screen pixels) of a tab body.
const TAB_H := 16.0
## The spare room (screen pixels) between the screen edge and the outer end of a tab's body and notch: the middle of a tab
## rests half its body plus the notch plus this far in, so the body and the notch stay on the screen on every edge.
const EDGE_GAP := 2.0
## The width (screen pixels) of the notch on the side toward the ping.
const NOTCH_W := 6.0
## The length (screen pixels) of the notch.
const NOTCH_L := 4.0
## The strength of the body's dark fill, before the ping's own fade.
const FILL_ALPHA := 0.85
## The strength of the edge line, before the ping's own fade.
const EDGE_ALPHA := 0.6
## The width (screen pixels) of the edge line.
const EDGE_PX := 1.5

## The world whose pings are shown.
var world: World
## How many tabs the last _draw() drew (0 while the node is hidden): a check reads it.
var drawn_tabs := 0
## The marks read by the last _process(): one {kind, point, age, state} for each (PingDraw.team_marks).
var _marks: Array = []


## Called by Hud.setup(): remember the world, cover the whole screen, let the mouse through and stay hidden until a tab is
## needed.
func setup(h: Hud) -> void:
	world = h.world
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## The list of the marks of team `t` of world `w` as the tabs read it: one {"at" (the point mapped through `xf`, the viewport's
## canvas transform), "kind", "alpha" (the fade strength of the ping's age)} for each live ping that is not refused. It only
## reads the team's book (PingDraw.team_marks: a null or missing book gives an empty list).
static func entries(w: World, t: int, xf: Transform2D) -> Array:
	return _entries_of(PingDraw.team_marks(w, t), xf)


## The tabs for `list` (entries as entries() makes them), `centre` the middle of the screen (so the screen is the rectangle
## from the origin to twice `centre`) and `room` the half sizes of the rectangle the tabs' middles walk out to. An entry on the
## screen gets no tab; every other gets one, in order, with no cap. Each tab is a Dictionary {"at" (its middle, on the walk
## out along the line from the middle of the screen to the entry), "dir" (the unit direction of that line), "kind", "alpha"}.
static func layout(list: Array, centre: Vector2, room: Vector2) -> Array:
	var out: Array = []
	var screen := Rect2(Vector2.ZERO, centre * 2.0)
	for e: Dictionary in list:
		var at: Vector2 = e["at"]
		if screen.has_point(at):
			continue
		var dir := at - centre
		if dir.length() < 1.0:
			continue
		dir = dir.normalized()
		var k := minf(room.x / maxf(absf(dir.x), 0.0001), room.y / maxf(absf(dir.y), 0.0001))
		out.append({"at": centre + dir * k, "dir": dir, "kind": str(e["kind"]), "alpha": float(e["alpha"])})
	return out


## The body of a tab whose middle is `at`: a plain rectangle TAB_W by TAB_H, four points (never a triangle). `dir` is the
## direction toward the ping; the body does not turn with it (the notch does).
static func tab_points(at: Vector2, _dir: Vector2) -> PackedVector2Array:
	var half := Vector2(TAB_W, TAB_H) * 0.5
	return PackedVector2Array([at + Vector2(-half.x, -half.y), at + Vector2(half.x, -half.y), at + Vector2(half.x, half.y), at + Vector2(-half.x, half.y)])


## The notch of a tab whose middle is `at` with the ping toward `dir`: a small rectangle on the side of the body that faces the
## ping (left, right, top or bottom, whichever the direction points at most).
static func notch_rect(at: Vector2, dir: Vector2) -> Rect2:
	if absf(dir.x) >= absf(dir.y):
		var side := 1.0 if dir.x >= 0.0 else -1.0
		var x := at.x + side * (TAB_W * 0.5) + (0.0 if side > 0.0 else -NOTCH_L)
		return Rect2(Vector2(x, at.y - NOTCH_W * 0.5), Vector2(NOTCH_L, NOTCH_W))
	var up := 1.0 if dir.y >= 0.0 else -1.0
	var y := at.y + up * (TAB_H * 0.5) + (0.0 if up > 0.0 else -NOTCH_L)
	return Rect2(Vector2(at.x - NOTCH_W * 0.5, y), Vector2(NOTCH_W, NOTCH_L))


## Once a frame: read the marks, decide whether anything is to be drawn (a live mark, a viewing team and a match being
## played), ask for a redraw while it is, hide when it is not, and set drawn_tabs to 0 when hidden.
func _process(_dt: float) -> void:
	var want := false
	_marks = []
	if world != null and world.viewer_team >= 0 and world.phase == "play":
		_marks = PingDraw.team_marks(world, world.human_team)
		want = not _marks.is_empty()
	visible = want
	if want:
		queue_redraw()
	else:
		drawn_tabs = 0


## Draw the tabs of the marks that are off the screen: body, edge, notch, glyph.
func _draw() -> void:
	drawn_tabs = 0
	if world == null:
		return
	var xf := get_viewport().get_canvas_transform()
	var centre := size * 0.5
	var room := centre - Vector2(TAB_W * 0.5 + NOTCH_L + EDGE_GAP, TAB_H * 0.5 + NOTCH_L + EDGE_GAP)
	for t: Dictionary in layout(_entries_of(_marks, xf), centre, room):
		var at: Vector2 = t["at"]
		var dir: Vector2 = t["dir"]
		var kind := str(t["kind"])
		if kind == PingGlyphs.WARN_KIND:
			continue
		var a := float(t["alpha"])
		draw_colored_polygon(tab_points(at, dir), Palette.with_alpha(Palette.VOID, FILL_ALPHA * a))
		var closed := tab_points(at, dir)
		closed.append(closed[0])
		draw_polyline(closed, Palette.with_alpha(Palette.ICE, EDGE_ALPHA * a), EDGE_PX, true)
		var notch := notch_rect(at, dir)
		draw_rect(notch, Palette.with_alpha(Palette.VOID, FILL_ALPHA * a))
		draw_rect(notch, Palette.with_alpha(Palette.ICE, EDGE_ALPHA * a), false, EDGE_PX)
		PingGlyphs.draw_mark(self, kind, at, PingGlyphs.size_of(kind, true), a, 1.0, true)
		drawn_tabs += 1


## The entries of `marks` (PingDraw.team_marks' list) with each point mapped through `xf`.
static func _entries_of(marks: Array, xf: Transform2D) -> Array:
	var out: Array = []
	for m: Dictionary in marks:
		out.append({"at": xf * (m["point"] as Vector2), "kind": str(m["kind"]), "alpha": PingGlyphs.fade_alpha(int(m["age"]))})
	return out

class_name PingDraw
extends Node2D
## WHAT THIS IS: what the world shows of the human's team pings. Every live ping of the team that is not refused
## gets a mark at its point (PingGlyphs: white corner brackets for Look here, an X for Attack, a shield for Defend,
## three dots for Retreat, the danger triangle for Danger), plain pings included; an accepted order also gets a small
## solid dot under its mark. For every live order to a named pilot of the team it also draws the order line from the
## ordered pilot's ship to the order's point: dotted while the pilot has not answered ("sent"), solid once the pilot has
## accepted. A refused order, an order that has run out and an order whose pilot has no live ship draw no line, and a
## refused order draws no mark. No mark carries a word.
##
## HOW IT WORKS: a Node2D the HUD adds to the World beside the wing marks (it draws in world units, with every size
## multiplied by `px`, how many world units one screen pixel covers, 1 / camera zoom, so a mark and the line keep their
## look at any zoom). It is not a Control, so it takes no mouse. marks() is the list of marks that would be drawn, one
## {kind, point, age, state} for each (the check reads it; the minimap reads the same list through the static
## team_marks()); entries() is the list of order lines, one {from, to, dotted} for each. _draw() draws exactly those
## two lists, the lines first and the marks over them. A mark's age is the world's tick count minus the ping's birth
## tick (a merged repeat sets the birth tick again, so the age restarts), never the wall clock: a mark is drawn at
## twice its size at birth, shrinking to its size over 18 ticks, steady until 16 seconds of age and then fading to 40
## percent at the end of its life (PingGlyphs.pulse_scale and fade_alpha). The colours of a white mark and of the line
## are ICE. It asks to be redrawn every frame only while there is a mark or a line to show, and once more when the last
## one goes; each such request is counted (redraw_requests()) so a check can see it.
##
## WHO USES IT: Hud.setup() makes it (one add_child beside the wing marks); tests/ping_check.gd reads entries();
## tests/ping_marks_check.gd reads marks(), wants_redraw() and the counter; the minimap calls team_marks().

## The alpha of the order line.
const LINE_ALPHA := 0.7
## The width (screen pixels) of the order line.
const LINE_PX := 1.5
## The length (screen pixels) of one dash of a dotted line.
const DASH_PX := 8.0
## The gap (screen pixels) between two dashes of a dotted line.
const GAP_PX := 8.0
## The radius (screen pixels) of the solid dot under the mark of an accepted order (4 pixels across).
const DOT_R_PX := 2.0
## How far (screen pixels) the accepted dot lies under the foot of the mark.
const DOT_GAP_PX := 5.0

## How many redraws the marks and lines have asked for so far (a check reads it through redraw_requests()).
static var _redraws := 0

## The world the lines are read from.
var world: World
## The team whose orders are drawn.
var team := 0
## True when the last frame drew something (so one more redraw clears it).
var _drawn := false


## Called by Hud.setup() (and by tests): remember the world and the team; sit just under the Admiral's overlay.
func setup(w: World, t: int) -> void:
	world = w
	team = t
	z_index = 19


## How many redraws the marks and lines have asked for, all PingDraw nodes together (behaviour-neutral: only a check reads it).
static func redraw_requests() -> int:
	return _redraws


## The marks team `t` of world `w` should show now: one {kind, point, age, state} for every live ping of the team that is
## not refused (a plain ping too), oldest first; age is the world's tick count minus the ping's birth tick. It only reads
## the team's book. The minimap calls this (it has no PingDraw to ask).
static func team_marks(w: World, t: int) -> Array:
	var out: Array = []
	if w == null or t < 0 or w.pings.size() <= t:
		return out
	var book := w.pings[t] as PingBook
	if book != null and not book.is_empty():
		for p: Ping in book.live(w.tick_count):
			if p.state == PingData.STATE_REFUSED:
				continue
			out.append({"kind": p.what, "point": p.point, "age": w.tick_count - p.born, "state": p.state})
	# The first-loss warning marks (PingWarn) join the list even when the team's ping book is empty.
	out.append_array(PingWarn.marks(w, t))
	return out


## The marks this node's team shows now (see team_marks()).
func marks() -> Array:
	return team_marks(world, team)


## Is there anything to show (a mark or an order line)? The node asks for a redraw while this is true.
func wants_redraw() -> bool:
	return not marks().is_empty() or not entries().is_empty()


## What would be drawn as order lines now: one {from, to, dotted} for each live order to a named pilot of the team that is
## "sent" (dotted) or "accepted" (solid) and whose pilot has a live ship. Nothing else is ever listed.
func entries() -> Array:
	var out: Array = []
	if world == null or world.pings.size() <= team:
		return out
	var book := world.pings[team] as PingBook
	if book == null or book.is_empty():
		return out
	for p: Ping in book.live(world.tick_count):
		if not p.is_order() or p.state == PingData.STATE_REFUSED:
			continue
		var ship := _ship_of(p.to)
		if ship == null:
			continue
		out.append({"from": CameraRig.pos(ship), "to": p.point, "dotted": p.state == PingData.STATE_SENT})
	return out


## The live ship of the team's pilot in seat `slot` (not a bought ship's crew), or null.
func _ship_of(slot: int) -> Ship:
	for prof: PilotProfile in world.profiles:
		if prof.team == team and prof.slot == slot and not prof.is_crew and slot != Rules.ADMIRAL_SEAT:
			var s := prof.ship
			if s != null and is_instance_valid(s) and s.alive:
				return s
	return null


## Redraw while there is a mark or a line to show (and once more when it goes); every request is counted.
func _process(_dt: float) -> void:
	var want := wants_redraw()
	if want or _drawn:
		_redraws += 1
		queue_redraw()
	_drawn = want


## Draw the order lines, then the marks over them.
func _draw() -> void:
	var px := 1.0 / maxf(world.camera.zoom.x, 0.0001) if world != null and world.camera != null else 1.0
	var col := Palette.with_alpha(Palette.ICE, LINE_ALPHA)
	for e: Dictionary in entries():
		var a: Vector2 = e["from"]
		var b: Vector2 = e["to"]
		if bool(e["dotted"]):
			_dashes(a, b, px, col)
		else:
			draw_line(a, b, col, LINE_PX * px)
	for m: Dictionary in marks():
		if str(m["kind"]) == PingGlyphs.WARN_KIND:
			continue
		var at: Vector2 = m["point"]
		mark_at(at, str(m["kind"]), int(m["age"]), str(m["state"]), px)
	# The warning marks are drawn once, with their own birth settle and slow fade (not the held age of the list's entry).
	PingWarn.draw_marks(self, world, team, px)


## Draw the mark of a ping of kind `kind` that is `age` ticks old and in state `state`, centred on `point`: the symbol at its
## pulse size and strength, and, for an accepted order, a 4-pixel solid ICE dot under it (sizes in screen pixels, times `px`).
func mark_at(point: Vector2, kind: String, age: int, state: String, px: float) -> void:
	var size := PingGlyphs.size_of(kind, false) * PingGlyphs.pulse_scale(age)
	var alpha := PingGlyphs.fade_alpha(age)
	PingGlyphs.draw_mark(self, kind, point, size, alpha, px, false)
	if state == PingData.STATE_ACCEPTED:
		var foot := point + Vector2(0.0, (size * 0.5 + DOT_GAP_PX) * px)
		draw_circle(foot, DOT_R_PX * px, Palette.with_alpha(Palette.ICE, alpha))


## A dotted line from `a` to `b`: dashes DASH_PX long with GAP_PX between them (screen pixels, times `px`).
func _dashes(a: Vector2, b: Vector2, px: float, col: Color) -> void:
	var total := a.distance_to(b)
	if total <= 0.0:
		return
	var dir := (b - a) / total
	var step := (DASH_PX + GAP_PX) * px
	var pts := PackedVector2Array()
	var at := 0.0
	while at < total:
		pts.append(a + dir * at)
		pts.append(a + dir * minf(at + DASH_PX * px, total))
		at += step
	draw_multiline(pts, col, LINE_PX * px)

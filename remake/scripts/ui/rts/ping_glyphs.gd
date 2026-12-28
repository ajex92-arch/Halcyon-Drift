class_name PingGlyphs
extends RefCounted
## WHAT THIS IS: the white ping marks, drawn in code: one symbol for each kind of team ping, so a ping can be seen
## at its point on the map and on the minimap. Look here is four corner brackets round an empty middle, Attack a bold
## X, Defend a shield (flat top, pointed bottom), Retreat three dots round a small empty middle. They are white
## (ICE) with a dark (VOID) outline. Only Danger has colour: it is the danger triangle sign (Glyphs.danger) and
## nothing else of its own. No mark carries a word, a digit or a letter.
##
## HOW IT WORKS: only static functions and constants, no state. size_of() gives the size of a kind in screen pixels
## (on the map or on the minimap, where marks are smaller and Defend is solid), shape() gives the strokes of a kind as
## plain data ({"pts", "closed", "fill"}, centred on the origin, so a test can measure them), pulse_scale() and
## fade_alpha() turn a ping's age in ticks into a size factor (2 at birth, shrinking to 1 over 18 ticks) and a
## strength (steady to 16 seconds, then down to 40 percent at the 20 seconds of its life), and draw_mark() draws one
## mark on a canvas item from those strokes: the outline first, the white over it. `px` is how many canvas units one
## screen pixel covers (the map's 1 / zoom; 1 on the minimap, whose canvas is already scaled), so a mark keeps its
## size on the screen at any zoom. The caller multiplies the size by pulse_scale() and gives the strength from
## fade_alpha(); the age is always the world's tick count minus the ping's birth tick, never the wall clock.
##
## WHO USES IT: PingDraw (the marks on the map), the minimap (the marks of the human's team); tests/ping_marks_check.gd
## measures it.

## The colour of the four white kinds (ICE).
const INK := Palette.ICE
## The colour of the dark outline round them (VOID).
const OUTLINE := Palette.VOID
## How far (screen pixels) the outline reaches beyond the white.
const OUTLINE_PX := 1.5
## The width (screen pixels) of the white strokes of Look, Defend and Retreat on the map, and on the minimap.
const STROKE_PX := 2.0
## The same on the minimap (thinner: the whole mark is under half the size).
const STROKE_MINI_PX := 1.2
## The width (screen pixels) of the bold X of Attack on the map.
const ATTACK_PX := 2.5
## The width of the X of Attack on the minimap: 2 pixels, a quarter of its 8-pixel width, so the two strokes still
## cross as a plain X once the 1.5-pixel outline is round them.
const ATTACK_MINI_PX := 2.0
## The sizes (screen pixels at 1280x720) of the kinds on the map, as the side of the mark.
const WORLD_SIZES := {"look": 16.0, "attack": 20.0, "defend": 20.0, "retreat": 20.0, "danger": 22.0, "warn": 26.0}
## The sizes of the kinds on the minimap (the danger sign is the side of its triangle, never under 14).
const MINI_SIZES := {"look": 8.0, "attack": 8.0, "defend": 9.0, "retreat": 9.0, "danger": 14.0, "warn": 13.0}
## The kind word of the first-loss warning mark (PingWarn): not a ping, a ring with a missing piece round a squadron that lost a ship.
const WARN_KIND := "warn"
## The colour of the warning mark (VEIL, the teal): the one non-danger kind that is not white.
const WARN_INK := Palette.VEIL
## Where the right arc of the warning ring starts, in degrees (0 is straight right, 90 straight down; GUESS: the designer's -12).
const WARN_ARC_START_DEG := -12.0
## The degrees between two points of an arc (GUESS: the designer's 14, so an arc of 7 points covers 84 degrees).
const WARN_ARC_STEP_DEG := 14.0
## The points of each of the two arcs (GUESS: the designer's 7).
const WARN_ARC_POINTS := 7
## The radius of the ring as a share of the mark's side (GUESS: the designer's 0.5).
const WARN_RADIUS := 0.5
## How many ticks the placing pulse lasts (0.3 seconds at 60 ticks to the second).
const PULSE_TICKS := 18
## The size factor of a mark at birth (it shrinks to 1 over PULSE_TICKS).
const PULSE_START := 2.0
## The age (ticks) up to which a mark is at full strength (16 seconds).
const FADE_FROM := 960
## The strength a mark has at the end of its life.
const FADE_FLOOR := 0.4
## How many corners a dot is made of.
const DOT_SIDES := 8


## The size of the mark of `kind` in screen pixels, on the map or on the minimap (0 for a word that is no kind).
static func size_of(kind: String, on_minimap: bool) -> float:
	var table: Dictionary = MINI_SIZES if on_minimap else WORLD_SIZES
	return float(table.get(kind, 0.0))


## The strokes of the mark of `kind` at side `size`, centred on the origin, as {"pts": PackedVector2Array,
## "closed": bool, "fill": bool}. Look: four open corner brackets. Attack: two open diagonal lines. Defend: one closed
## shield (hollow on the map, filled on the minimap). Retreat: three filled dots round the middle. Danger and an unknown
## kind: none (Danger is drawn by Glyphs.danger).
static func shape(kind: String, size: float, on_minimap: bool) -> Array:
	match kind:
		"look":
			return _brackets(size)
		"attack":
			return _cross(size)
		"defend":
			return [{"pts": _shield(size), "closed": true, "fill": on_minimap}]
		"retreat":
			return _dots(size, on_minimap)
		"warn":
			return _warn_arcs(size)
	return []


## The four corner brackets of a square of side `size`: each is three points (along, corner, along), open.
static func _brackets(size: float) -> Array:
	var h := size * 0.5
	var arm := size * 0.3
	var out: Array = []
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			out.append({"pts": PackedVector2Array([Vector2(sx * h, sy * (h - arm)), Vector2(sx * h, sy * h), Vector2(sx * (h - arm), sy * h)]), "closed": false, "fill": false})
	return out


## The two open arcs of the warning ring of side `size`: a ring of two thirds with the top third gone, a right arc and its mirror.
static func _warn_arcs(size: float) -> Array:
	var right := PackedVector2Array()
	var left := PackedVector2Array()
	for i in WARN_ARC_POINTS:
		var at := Vector2.from_angle(deg_to_rad(WARN_ARC_START_DEG + WARN_ARC_STEP_DEG * float(i))) * (size * WARN_RADIUS)
		right.append(at)
		left.insert(0, Vector2(-at.x, at.y))
	return [{"pts": right, "closed": false, "fill": false}, {"pts": left, "closed": false, "fill": false}]


## The two strokes of the X of a square of side `size`.
static func _cross(size: float) -> Array:
	var h := size * 0.5
	return [
		{"pts": PackedVector2Array([Vector2(-h, -h), Vector2(h, h)]), "closed": false, "fill": false},
		{"pts": PackedVector2Array([Vector2(-h, h), Vector2(h, -h)]), "closed": false, "fill": false},
	]


## The corners of a shield of side `size`: a flat top, straight sides, a point at the bottom (clockwise, starting at the middle
## of the top edge so the seam of the closed outline lies on a straight edge and not at a corner).
static func _shield(size: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, -0.5 * size),
		Vector2(0.4 * size, -0.5 * size),
		Vector2(0.4 * size, 0.1 * size),
		Vector2(0.0, 0.5 * size),
		Vector2(-0.4 * size, 0.1 * size),
		Vector2(-0.4 * size, -0.5 * size),
	])


## Three filled dots, 120 degrees apart round the middle (one at the top). On the map a dot is 14 percent of `size` in
## radius; on the minimap it is 1 pixel (a 2-pixel dot).
static func _dots(size: float, on_minimap: bool) -> Array:
	var ring := size * 0.33
	var r := 1.0 if on_minimap else size * 0.14
	var out: Array = []
	for i in 3:
		var at := Vector2.from_angle(-PI * 0.5 + TAU * float(i) / 3.0) * ring
		var pts := PackedVector2Array()
		for j in DOT_SIDES:
			pts.append(at + Vector2.from_angle(TAU * float(j) / float(DOT_SIDES)) * r)
		out.append({"pts": pts, "closed": true, "fill": true})
	return out


## The size factor of a mark that is `age` ticks old: PULSE_START at birth, in a straight line down to 1 at PULSE_TICKS,
## 1 after that (an age before birth counts as birth).
static func pulse_scale(age: int) -> float:
	if age <= 0:
		return PULSE_START
	if age >= PULSE_TICKS:
		return 1.0
	return PULSE_START - (PULSE_START - 1.0) * float(age) / float(PULSE_TICKS)


## The strength (0 to 1) of a mark that is `age` ticks old: 1 up to FADE_FROM, then in a straight line down to FADE_FLOOR at
## the end of a ping's life (PingData.LIFE_TICKS), and FADE_FLOOR after that.
static func fade_alpha(age: int) -> float:
	if age <= FADE_FROM:
		return 1.0
	if age >= PingData.LIFE_TICKS:
		return FADE_FLOOR
	return 1.0 - (1.0 - FADE_FLOOR) * float(age - FADE_FROM) / float(PingData.LIFE_TICKS - FADE_FROM)


## The width (screen pixels) of the white stroke of `kind`.
static func stroke_px(kind: String, on_minimap: bool) -> float:
	if kind == "attack":
		return ATTACK_MINI_PX if on_minimap else ATTACK_PX
	return STROKE_MINI_PX if on_minimap else STROKE_PX


## Draw one mark on canvas item `ci` (call it from the item's own drawing function): kind `kind`, middle at `centre`,
## side `size` screen pixels (the caller has already multiplied it by pulse_scale()), strength `alpha`, `px` canvas units
## to a screen pixel. Danger is Glyphs.danger (drawn under a scale of px when px is not 1); the four white kinds are drawn
## outline first, white over it.
static func draw_mark(ci: CanvasItem, kind: String, centre: Vector2, size: float, alpha: float, px: float, on_minimap: bool) -> void:
	if kind == PingData.KIND_DANGER:
		if is_equal_approx(px, 1.0):
			Glyphs.danger(ci, centre, size, alpha)
		else:
			# Glyphs.danger clamps its stroke in canvas units (at least 1.5), so at map zoom it is drawn under a scale of px,
			# at the origin with the screen size: its stroke then stays at least 1.5 screen pixels at any zoom.
			ci.draw_set_transform(centre, 0.0, Vector2(px, px))
			Glyphs.danger(ci, Vector2.ZERO, size, alpha)
			ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var ink := Palette.with_alpha(WARN_INK if kind == WARN_KIND else INK, alpha)
	var edge := Palette.with_alpha(OUTLINE, alpha)
	var w := stroke_px(kind, on_minimap)
	for s: Dictionary in shape(kind, size, on_minimap):
		var src: PackedVector2Array = s["pts"]
		var pts := PackedVector2Array()
		for p: Vector2 in src:
			pts.append(centre + p * px)
		if bool(s["closed"]):
			pts.append(pts[0])
		if bool(s["fill"]):
			ci.draw_polyline(pts, edge, 2.0 * OUTLINE_PX * px, true)
			ci.draw_colored_polygon(pts.slice(0, pts.size() - 1), ink)
		else:
			ci.draw_polyline(pts, edge, (w + 2.0 * OUTLINE_PX) * px, true)
			ci.draw_polyline(pts, ink, w * px, true)

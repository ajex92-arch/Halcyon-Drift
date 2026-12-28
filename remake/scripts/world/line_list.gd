class_name LineList
extends RefCounted
## WHAT THIS IS: a way to draw many lines, rings, discs and shapes with one drawing command. A smooth line (draw_polyline,
## draw_arc with antialiasing) costs three commands, a circle one, and each is made anew on every _draw() and sent again in
## every picture. A LineList collects them as triangles and hands the renderer one list, in the order they were added, so
## they blend as before. CircleBatch does this for circles, AsteroidFieldChunk for the rocks, TurretPaint for the gun heads;
## this is the same for lines. It only draws; it changes nothing in the game.
##
## HOW IT WORKS: line() puts four points across the line at every corner (clear, solid, solid, clear) on the mitre of its
## two sides. Where the line is solid and where it is clear follows what draw_polyline() draws with antialiasing
## (measured on Godot 4.7.2 with lines drawn 20 and 50 times enlarged), which is not half the width: the soft border lies
## partly inside the width. Up to two units wide: solid to a quarter of the width, clear at seven eighths of it. Wider:
## solid to half the width less half the border, clear at half the width plus half the border (measured 0.05 units or less
## off at 3 and 4 units wide; other widths are not used). The ends of an open smooth line fade over one whole border
## beyond the end. A line with no border (feather 0) is a plain line. disc() is the 64-corner fan of draw_circle(),
## shape() the triangles of draw_colored_polygon(). draw() hands the list to a canvas item; loose() gives the same
## triangles with no shared points, so that many ready pictures can be put one after the other (IconLayer).
##
## WHO USES IT: IconLayer (the far-zoom icons), ScumDen (the scrap round a den), tests/wide1_check.gd (the helper and the
## icons), tests/wide1_den_check.gd (a den's list).

## How wide the soft border of a smooth line is (units of the drawing; thinner in proportion for a line under two units).
const FEATHER := 1.25
## The part of the border that lies inside half the width, in a line up to THIN units wide.
const INSIDE_THIN := 0.4
## The same in a wider line.
const INSIDE_WIDE := 0.5
## The widest line that counts as thin.
const THIN := 2.0
## The longest a mitre may grow at a sharp corner, in half widths.
const MITRE_MAX := 3.0

## The points of the list.
var at := PackedVector2Array()
## The colour of each point.
var cols := PackedColorArray()
## The triangles, three numbers of points each, in the order they are drawn.
var idx := PackedInt32Array()


## The line through `pts`, `width` wide; closed when the last point is the first. `feather` 0 = a hard edge, as a plain line has.
func line(pts: PackedVector2Array, col: Color, width: float, feather: float = FEATHER) -> void:
	var n := pts.size()
	if n < 2:
		return
	var closed := n > 2 and pts[0].is_equal_approx(pts[n - 1])
	if closed:
		n -= 1
	var border := feather * minf(1.0, width * 0.5)
	var solid := width * 0.5 - border * (INSIDE_THIN if width <= THIN else INSIDE_WIDE)
	var wide := solid + border
	var clear := Color(col.r, col.g, col.b, 0.0)
	var base := at.size()
	var segs := n if closed else n - 1
	var before := (pts[0] - pts[n - 1]).normalized().orthogonal() if closed else (pts[1] - pts[0]).normalized().orthogonal()
	for k in n:
		var after := before
		if closed or k < n - 1:
			after = (pts[(k + 1) % n] - pts[k]).normalized().orthogonal()
		var m := (before + after).normalized()
		m /= maxf(1.0 / MITRE_MAX, m.dot(after))
		before = after
		var p := pts[k]
		at.append(p - m * wide)
		at.append(p - m * solid)
		at.append(p + m * solid)
		at.append(p + m * wide)
		cols.append(clear)
		cols.append(col)
		cols.append(col)
		cols.append(clear)
	for k in segs:
		var a := base + k * 4
		var b := base + ((k + 1) % n) * 4
		for r in 3:
			if feather <= 0.0 and r != 1:
				continue
			# The first border strip is cut along its other diagonal, the two other strips alike: where the mitres of a sharp
			# corner make the strips skew, the colour between the points depends on it, and so does draw_polyline().
			if r == 0:
				idx.append_array(PackedInt32Array([a, a + 1, b + 1, a, b + 1, b]))
			else:
				idx.append_array(PackedInt32Array([a + r, a + r + 1, b + r, b + r, a + r + 1, b + r + 1]))
	if closed or feather <= 0.0:
		return
	# The two ends of an open line fade out along the line too, as a smooth line's do.
	for last: bool in [false, true]:
		var from := base + ((n - 1) * 4 if last else 0)
		var on := (pts[n - 1] - pts[n - 2] if last else pts[0] - pts[1]).normalized() * (wide - solid)
		var cap := at.size()
		for j in 4:
			at.append(at[from + j] + on)
			cols.append(clear)
		# Each outer quad is cut from its solid point to its far corner, so that the corners of the end stay square.
		idx.append_array(PackedInt32Array([from, from + 1, cap, cap, from + 1, cap + 1]))
		idx.append_array(PackedInt32Array([from + 1, from + 2, cap + 1, cap + 1, from + 2, cap + 2]))
		idx.append_array(PackedInt32Array([from + 2, from + 3, cap + 3, from + 2, cap + 3, cap + 2]))


## The smooth arc round `c` with radius `r` from angle `from` to `to`, made of `points` points (as draw_arc() counts them),
## `width` wide.
func arc(c: Vector2, r: float, from: float, to: float, points: int, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	pts.resize(points)
	for i in points:
		pts[i] = c + Vector2.from_angle(from + (to - from) * float(i) / float(points - 1)) * r
	line(pts, col, width)


## A dashed circle: `n` smooth dashes with gaps as long as the dashes (as SiteMarks.dashed_circle() draws it).
func dashes(c: Vector2, r: float, col: Color, width: float, n: int) -> void:
	var step := TAU / float(n)
	for i in n:
		var a := step * float(i)
		arc(c, r, a, a + step * 0.5, 6, col, width)


## The filled disc round `c` with radius `r`, `points` corners (draw_circle() has 64).
func disc(c: Vector2, r: float, col: Color, points: int = 64) -> void:
	var base := at.size()
	at.append(c)
	cols.append(col)
	for i in points:
		at.append(c + Vector2.from_angle(TAU * float(i) / float(points)) * r)
		cols.append(col)
	for i in points:
		idx.append_array(PackedInt32Array([base, base + 1 + i, base + 1 + (i + 1) % points]))


## The filled shape with corners `pts` (nothing for a shape that cannot be cut into triangles).
func shape(pts: PackedVector2Array, col: Color) -> void:
	var cut := Geometry2D.triangulate_polygon(pts)
	var base := at.size()
	for p in pts:
		at.append(p)
		cols.append(col)
	for i in cut:
		idx.append(base + i)


## The triangles with no shared points: [points, colours], three points for each triangle.
func loose() -> Array:
	var p := PackedVector2Array()
	var c := PackedColorArray()
	p.resize(idx.size())
	c.resize(idx.size())
	for k in idx.size():
		p[k] = at[idx[k]]
		c[k] = cols[idx[k]]
	return [p, c]


## Hand everything to the renderer on `ci` (the node whose _draw() is running) as one command.
func draw(ci: CanvasItem) -> void:
	if not idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, at, cols)

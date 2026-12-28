class_name AsteroidFieldChunk
extends Node2D
## WHAT THIS IS: one drawing "chunk" of the AsteroidField: a square patch
## of the map (AsteroidField.CHUNK, 4,000 world units wide) that draws the
## rocks whose centres are inside it.
##
## HOW IT WORKS: Godot remembers what a node drew last time, so _draw() only
## runs again when someone asks for it (queue_redraw()). The field asks
## once after all rocks are added, and again whenever a rock in this chunk
## is destroyed. Each live rock is a filled lumpy shape (its outline) with a
## soft-edged line in Palette.ROCK_EDGE; destroyed rocks are simply left out.
## All rocks of the patch go to the graphics card as ONE list of triangles
## (drawing()), rock by rock, each rock's fill and then its edge, so a patch
## costs one drawing command instead of two a rock. The edge is what a smooth
## line 4 units wide draws: solid 2 units to each side, fading to clear at
## 3.25, its corners mitred. A shape that cannot be cut into triangles is
## drawn by the two plain calls between two such lists.
## Splitting the map into chunks means a destroyed rock only redraws its
## own patch, not the whole map.
##
## WHO USES IT: AsteroidField._add() makes the chunks (as its children,
## drawn behind the units) and adds rock numbers to `members`;
## AsteroidField.build() and destroy() ask them to redraw.

## The asteroid field whose rocks we draw (we read its pos, alive, outline,
## shade and node_rock lists).
var field: AsteroidField
## The numbers of the rocks drawn by this chunk.
var members := PackedInt32Array()


## Half the width of the edge line's solid part, and where its soft border has faded to clear (world units).
const EDGE_SOLID := 2.0
const EDGE_CLEAR := 3.25


## The steps of drawing(), kept from the first drawing until remake() so that breaking a rock builds nothing anew; empty =
## build them at the next drawing.
var _kept: Array = []
## For each rock of a triangle list in _kept: [its step, the place of its first index number, how many it has].
var _where: Dictionary = {}


## Draw every live rock in this chunk: the kept steps, in order.
func _draw() -> void:
	if _kept.is_empty():
		_where = {}
		_kept = drawing(_where)
	for step: Dictionary in _kept:
		if step.has("rock"):
			_draw_plain(step["rock"])
		else:
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), step["idx"], step["at"], step["cols"])


## Rock `i` was destroyed: its triangles become empty (every index number the same point) and the patch is sent again.
func drop(i: int) -> void:
	if _where.has(i):
		var w: Array = _where[i]
		var step: Dictionary = w[0]
		var idx: PackedInt32Array = step["idx"]
		for t in range(w[1], w[1] + w[2]):
			idx[t] = 0
		step["idx"] = idx
		_where.erase(i)
	else:
		for s in range(_kept.size() - 1, -1, -1):
			if _kept[s].get("rock", -1) == i:
				_kept.remove_at(s)
	queue_redraw()


## Rocks changed their shape: build the steps anew at the next drawing.
func remake() -> void:
	_kept = []
	_where = {}
	queue_redraw()


## The patch's picture as a list of steps, in the order of `members`: a triangle list {"at": points, "cols": their colours,
## "idx": three indices a triangle} holding the fill and then the edge of each rock, or {"rock": i} for a rock whose shape
## cannot be cut into triangles (drawn with the two plain calls). Dead rocks are in neither. `where` is filled as _where is.
func drawing(where: Dictionary = {}) -> Array:
	# Room first: n fill corners and 4 n edge points a rock; 3 (n - 2) fill and 18 n edge indices.
	var corners := 0
	for i in members:
		if field.alive[i] != 0:
			corners += (field.outline[i] as PackedVector2Array).size()
	var at := PackedVector2Array()
	at.resize(corners * 5)
	var cols := PackedColorArray()
	cols.resize(corners * 5)
	var idx := PackedInt32Array()
	idx.resize(corners * 21)
	var v := 0
	var t := 0
	var steps: Array = []
	# The rocks of the list being filled: [rock, first index number, how many].
	var placed: Array = []
	var edge := Palette.ROCK_EDGE
	var clear := Color(edge.r, edge.g, edge.b, 0.0)
	for i in members:
		if field.alive[i] == 0:
			continue
		var pts := _corners(i)
		var n := pts.size()
		var cut := Geometry2D.triangulate_polygon(pts)
		if cut.is_empty():
			if t > 0:
				var part := {"at": at.slice(0, v), "cols": cols.slice(0, v), "idx": idx.slice(0, t)}
				for r: Array in placed:
					where[r[0]] = [part, r[1], r[2]]
				placed.clear()
				steps.append(part)
				v = 0
				t = 0
			steps.append({"rock": i})
			continue
		# The fill.
		var first := t
		var fill := _fill(i)
		for k in n:
			at[v + k] = pts[k]
			cols[v + k] = fill
		for c in cut:
			idx[t] = v + c
			t += 1
		v += n
		# The edge: at every corner four points across the line (clear, solid, solid, clear) on the mitre of its two sides.
		var side := (pts[0] - pts[n - 1]).normalized().orthogonal()
		for k in n:
			var next := (pts[(k + 1) % n] - pts[k]).normalized().orthogonal()
			var m := (side + next).normalized()
			m /= maxf(0.4, m.dot(next))
			side = next
			var p := pts[k]
			var q := v + k * 4
			at[q] = p - m * EDGE_CLEAR
			at[q + 1] = p - m * EDGE_SOLID
			at[q + 2] = p + m * EDGE_SOLID
			at[q + 3] = p + m * EDGE_CLEAR
			cols[q] = clear
			cols[q + 1] = edge
			cols[q + 2] = edge
			cols[q + 3] = clear
		# Three quads between each corner and the next.
		for k in n:
			var a := v + k * 4
			var b := v + ((k + 1) % n) * 4
			for r in 3:
				idx[t] = a + r
				idx[t + 1] = a + r + 1
				idx[t + 2] = b + r
				idx[t + 3] = b + r
				idx[t + 4] = a + r + 1
				idx[t + 5] = b + r + 1
				t += 6
		v += n * 4
		placed.append([i, first, t - first])
	if t > 0:
		at.resize(v)
		cols.resize(v)
		idx.resize(t)
		var last := {"at": at, "cols": cols, "idx": idx}
		for r: Array in placed:
			where[r[0]] = [last, r[1], r[2]]
		steps.append(last)
	return steps


## The corners of rock `i`'s outline, moved to where the rock is.
func _corners(i: int) -> PackedVector2Array:
	var p := field.pos[i]
	var poly: PackedVector2Array = field.outline[i]
	var pts := PackedVector2Array()
	pts.resize(poly.size())
	for k in poly.size():
		pts[k] = p + poly[k]
	return pts


## The fill colour of rock `i`: a mix of Palette.ROCK_A and Palette.ROCK_B by its shade; an ore rock is tinted 25% towards
## Palette.ORE_ROCK.
func _fill(i: int) -> Color:
	var fill := Palette.ROCK_A.lerp(Palette.ROCK_B, field.shade[i])
	if field.node_rock[i] == 1:
		fill = fill.lerp(Palette.ORE_ROCK, 0.25)
	return fill


## Rock `i` with the two plain calls: the filled shape, then its edge (4 units wide, closed by repeating the first corner).
func _draw_plain(i: int) -> void:
	var pts := _corners(i)
	draw_colored_polygon(pts, _fill(i))
	pts.append(pts[0])
	draw_polyline(pts, Palette.ROCK_EDGE, 4.0, true)

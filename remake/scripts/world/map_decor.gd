class_name MapDecor
extends Node2D
## WHAT THIS IS: the background picture of the map, under everything else:
## a starfield, faint bands showing the lane corridors, the base clearings
## around the motherships, and the heaps of scrap round the Scum dens (one
## ScumDen node per camp). It is only decoration: it changes nothing in the game.
##
## HOW IT WORKS: setup() scatters the stars once (with its own random
## number maker, Mulberry seeded 99, so the sky is the same every match and
## no other random numbers are disturbed) and asks Godot to draw. Godot
## remembers the drawing, so _draw() runs again only when Godot is asked to
## redraw this node. The stars are drawn through a CircleBatch (two drawing
## commands for all 1,400 of them, not one command each), the same circles in the
## same places.
##
## WHO USES IT: the World scene has one, the "MapDecor" node; WorldSetup
## calls setup(). It reads World.map (lanes, motherships, camps).

## The world we draw the map of (null until setup()).
var world: World
## The stars: x and y position (world units) and size (1 to 4; a star is
## drawn with a radius of 6 times its size).
var stars := PackedVector3Array()


## Remember the world, scatter 1,400 stars over the whole map, and ask Godot to
## draw. z_index -10 puts this under everything else. With --sim-only
## (Game.sim_only) nothing is drawn, so we make no stars and hide ourselves.
func setup(w: World) -> void:
	world = w
	if Game.sim_only:
		visible = false
		return
	z_index = -10
	var rng := Mulberry.new(99)
	# Three random numbers per star: x, then y, then size.
	for i in 1400:
		stars.append(Vector3(rng.next() * MapLayout.W, rng.next() * MapLayout.H, 1.0 + rng.next() * 3.0))
	queue_redraw()
	# The Scum dens: scrap and warning beacons round every camp, one small node each (not with
	# --no-jungle, which has no camps).
	if not Game.opt("no-jungle", false):
		for c: Dictionary in w.map.camps:
			var den := ScumDen.new()
			add_child(den)
			den.setup(c["pos"], float(Jungle.CAMPS[c["type"]]["radius"]), str(c["id"]).hash())


## Draw the whole background (nothing before setup()).
func _draw() -> void:
	if world == null:
		return
	# A faint dark wash over the map, then the stars.
	draw_rect(Rect2(0, 0, MapLayout.W, MapLayout.H), Palette.with_alpha(Palette.INK, 0.25))
	# The stars in one batch: a few drawing commands instead of one for every star.
	var batch := CircleBatch.new()
	var star_col := Palette.with_alpha(Palette.ICE, 0.25)
	for s: Vector3 in stars:
		batch.add(Vector2(s.x, s.y), s.z * 6.0, star_col)
	batch.draw(self)
	# The lane corridors (10% see-through colour).
	var lane_fill := Palette.with_alpha(Palette.LANE, 0.10)
	for id: String in world.map.lanes:
		var pts: PackedVector2Array = world.map.lanes[id]
		var half: float = world.map.lane_half[id]
		_band(pts, half, lane_fill)
	# Each team's base clearing: a very faint disc in the team colour with
	# a ring around it.
	for t in 2:
		var mp: Vector2 = world.map.mothership_pos[t]
		draw_circle(mp, MapLayout.BASE_CLEAR_RADIUS, Palette.with_alpha(Palette.team(t), 0.025))
		draw_arc(mp, MapLayout.BASE_CLEAR_RADIUS, 0.0, TAU, 128, Palette.with_alpha(Palette.team(t), 0.18), 14.0, true)


## Draw a corridor as a filled band `half` wide on each side of its centre
## line `pts`: a rectangle along every piece of the line, plus a circle at
## every point so the joins and ends are rounded.
func _band(pts: PackedVector2Array, half: float, col: Color) -> void:
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var n := (b - a).normalized().orthogonal() * half
		draw_colored_polygon(PackedVector2Array([a + n, b + n, b - n, a - n]), col)
		draw_circle(a, half, col)
	draw_circle(pts[pts.size() - 1], half, col)

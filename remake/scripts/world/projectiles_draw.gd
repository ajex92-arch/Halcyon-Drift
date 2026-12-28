class_name ProjectilesDraw
extends RefCounted
## WHAT THIS IS: draws the rounds in flight and the beam lines on the
## screen. A part of Projectiles, kept in its own file. Drawing only: it
## never changes the game.
##
## HOW IT WORKS: this is a "static library" of functions. Between calls it keeps only the list being filled (emptied when
## sent) and two templates made on first use (a disc of radius 1 and the index numbers).
## When Godot redraws the screen it calls Projectiles._draw(), which hands
## itself to draw_all(). We work out the part of the map the camera shows
## (plus a 200 world-unit margin) and skip rounds outside it. Enemy rounds
## in fog the viewing team can't see are skipped too; our own are always
## drawn. Each round is drawn along its flight:
##   torpedo: a small dart with a bar of tail fins, a hot motor dot and a
##            faint plume behind it (4 drawing commands); a Bomber's torpedo
##            that is not armed yet is the dart dimmed, without the motor dot
##            and the plume (2 drawing commands);
##   shell:   a thick streak;
##   flak:    a short streak;
##   others (bolts, point defense): a thin streak.
## All rounds of one picture go to the graphics card as ONE list of plain triangles (gather_rounds()), each round's shapes
## in the order named here, sent before the beams: one drawing command instead of one to five a round. The "drawing
## commands" counted below are the shapes a round is made of in that list.
## Beams are a wide faint glow with a thin bright core. Ion beams are
## shield-blue; other beams take the team's bolt colour. An enemy beam is
## hidden only when the viewer can see neither of its two ends.
## A Lance bolt is different: Projectiles keeps it in beam_fades for BOLT_SHOW seconds, and it is drawn as a jagged, forked line
## (jag_points, fork_points) that fades out with its colours' alpha scaled by the time left.
## T-126b: the team shapes (Set 3, "Bead and Barb"). Aurelian rounds are round and solid, Vhorr rounds angular, and hollow
## where drawn 5 pixels wide or more; the Scum's rounds, torpedoes and beams (no team) keep the plain drawing above.
##   bolt, point defense, flak, shell: the head is R = the hit circle's radius in pixels, never under the kind's floor
##            (1.3, 1.5, 1.8 pixels); the tail is max(base, 3 R) long and max(base, R) wide. Aurelian: the tail line and a
##            bead at the head (2 commands). Vhorr: one seven-point polygon, a barbed head on the tail (1 command), with a
##            VOID triangle that hollows a head 5 pixels across or more (2 commands). A minion's round is 0.85 of every
##            fixed size, as well as 0.6 dim.
##   torpedo: Aurelian a nose disc ahead of the dart; Vhorr a VOID core in the dart (5 commands armed, 3 not armed).
##   beams (Lance, ion): at the far end Aurelian a bead (radius 2.2 pixels), Vhorr a barb, and a Vhorr core 3 pixels wide or
##            more a VOID centre line (3 commands, 4 for that core, with the glow and the core). Ion beams stay shield blue
##            for both teams, so the shape is the only team cue on them.
##
## Sizes are multiplied by "px" (one screen pixel in world units, which
## depends on the camera zoom), so streaks keep the same size on screen at
## any zoom. Every streak is at least as wide as its round's hit circle
## (streak_width()); the rounds are drawn friendly first and hostile last
## (draw_order()), so a hostile round is never hidden under a friendly one; a
## round a minion fired is drawn at 0.6 of its colour (round_alpha()); a round
## that is no longer live is not drawn.
##
## A torpedo's drawing is sized by its radius, but the radius used is never
## under 3 screen pixels, so the picture is never smaller than the hit circle
## that point defense and flak shoot at. At the start zoom that floor rules, and
## all torpedoes are the same size. The motor dot beats about twice a second:
## the beat comes from the match clock alone, nothing random, so every
## torpedo beats together and the beat stops while the match is paused.
##
## WHO USES IT: only Projectiles._draw().

## How strong (0..1) the hull and the fins of a torpedo that is not armed yet are
## drawn.
const COLD_ALPHA := 0.7
## The triangles of a Vhorr round, as corner numbers of barb_polygon(): the point between the shoulders, the two barbs
## and the tail's two halves. Of a torpedo's dart(), a fan from its nose. And of one triangle.
const BARB_TRIS: PackedInt32Array = [0, 1, 2, 0, 2, 5, 0, 5, 6, 2, 3, 4, 2, 4, 5]
const DART_TRIS: PackedInt32Array = [0, 1, 2, 0, 2, 3, 0, 3, 4]
const ONE_TRI: PackedInt32Array = [0, 1, 2]
## The list is sent early once it holds this many points (the points of one command stay under 65,536).
const LIST_FULL := 60000

## The rounds' list being filled: three points a triangle (no index list) and a colour for each point. Sent by _send().
static var _at := PackedVector2Array()
static var _cols := PackedColorArray()
## True while gather_rounds() fills the list; a round asked for on its own (a check) is sent at once.
static var _gather := false
## A disc of radius 1 round (0, 0) as plain triangles, made from CircleBatch's ring (draw_circle()'s own 64 corners) on first use.
static var _unit_disc := PackedVector2Array()
## 0, 1, 2 and on: the list's index numbers (its points stand three a triangle already), made on first use.
static var _seq := PackedInt32Array()


## Draw every visible round and last tick's beam lines onto `proj` (the
## Projectiles node). Only call this from Projectiles._draw().
static func draw_all(proj: Projectiles) -> void:
	# Step 1: the part of the map the camera shows (plus a margin), and how
	# big one screen pixel is in world units.
	var cam := proj.get_viewport().get_camera_2d()
	var zoom := cam.zoom.x if cam != null else 1.0
	var view := proj.get_viewport_rect().size / zoom
	var center := cam.get_screen_center_position() if cam != null else Vector2.ZERO
	var rect := Rect2(center - view * 0.5, view).grow(200.0)
	var px := 1.0 / maxf(0.02, zoom)
	var world := proj.world
	var viewer_team := proj.viewer_team
	# Step 2: the rounds, gathered into one list and sent as one command, under the beams.
	gather_rounds(proj, rect, px)
	_send(proj)
	# Step 3: the beams, each [a, b, team, width, kind]: a wide faint glow
	# under a thin bright core (at least 2 screen pixels wide).
	for bm: Array in proj.beams_draw:
		var bt: int = bm[2]
		var a: Vector2 = bm[0]
		var b: Vector2 = bm[1]
		if viewer_team >= 0 and bt != viewer_team and not world.vision.is_visible(viewer_team, a) and not world.vision.is_visible(viewer_team, b):
			continue
		var w := maxf(float(bm[3]), 2.0 * px)
		var col := Palette.SHIELD if int(bm[4]) == Rules.W_ION else Palette.bolt(bt)
		proj.draw_line(a, b, Palette.with_alpha(col, 0.35), w * 2.5)
		proj.draw_line(a, b, col, w)
		# T-126b: the team's shape at the far end (the Scum's beam, with no team, keeps the plain two lines).
		if bt == Rules.HALCYON or bt == Rules.CINDER:
			_draw_beam_end(proj, a, b, bt, w, col, px)
	# Step 4: the Lance bolts still fading, each [a, b, team, width, kind, left, total]: a jagged, forked line (jag_points and
	# fork_points, fixed for the whole fade), every colour's alpha scaled by left / total.
	for fb: Array in proj.beam_fades:
		var ft: int = fb[2]
		var fa: Vector2 = fb[0]
		var fbp: Vector2 = fb[1]
		if viewer_team >= 0 and ft != viewer_team and not world.vision.is_visible(viewer_team, fa) and not world.vision.is_visible(viewer_team, fbp):
			continue
		var fade := clampf(float(fb[5]) / maxf(float(fb[6]), 0.0001), 0.0, 1.0)
		var fw := maxf(float(fb[3]), 2.0 * px)
		var fcol := Palette.SHIELD if int(fb[4]) == Rules.W_ION else Palette.bolt(ft)
		var jag := jag_points(fa, fbp, BOLT_JAG)
		var fork := fork_points(fa, fbp, BOLT_JAG, jag)
		var glow := Color(fcol.r, fcol.g, fcol.b, 0.35 * fade)
		var core := Color(fcol.r, fcol.g, fcol.b, fcol.a * fade)
		proj.draw_polyline(jag, glow, fw * 2.5)
		proj.draw_polyline(jag, core, fw)
		proj.draw_polyline(fork, core, fw * 0.5)
		if ft == Rules.HALCYON or ft == Rules.CINDER:
			_draw_beam_end(proj, fa, fbp, ft, fw, core, px, fade, jag)


## Fill the list with every live round inside `rect` that the viewer may see, in draw_order(), `px` one screen pixel in world
## units. The list is left for _send() (it sends itself early only when full).
static func gather_rounds(proj: Projectiles, rect: Rect2, px: float) -> void:
	var world := proj.world
	var viewer_team := proj.viewer_team
	var live := proj.live
	var pos := proj.pos
	var team := proj.team
	var kind := proj.kind
	var vel := proj.vel
	var radius := proj.radius
	# The torpedo motor's beat (about 0.8 to 1.2): worked out once here, from the
	# match clock, for every torpedo.
	var pulse := 1.0 + 0.2 * sin(14.0 * world.time)
	_gather = true
	# Each live round on screen that the viewer may see: the viewer's own and friendly rounds first, hostile rounds last (so a
	# hostile round is never hidden under a friendly one). A round that is not live (it stopped being dangerous this tick) is not in the order.
	for i in draw_order(proj):
		if live[i] == 0:
			continue
		# The drawn place: between where the round was one tick ago and where it is (CameraRig's render pose).
		var p := CameraRig.lerp_shot(proj.prev[i], pos[i])
		if not rect.has_point(p):
			continue
		if viewer_team >= 0 and team[i] != viewer_team and not world.vision.is_visible(viewer_team, p):
			continue
		# Its colour, and the direction it flies (straight right if it is
		# not moving), so the streak can point backwards.
		var col := Palette.bolt(team[i])
		var k := kind[i]
		var v := vel[i]
		var sp := v.length()
		var dir := v / sp if sp > 0.0 else Vector2.RIGHT
		# A minion's round is drawn dimmer than a pilot's.
		var dim := round_alpha(proj.src_minion[i])
		if dim < 1.0:
			col = Palette.with_alpha(col, dim)
		# Its shape depends on the weapon kind; every streak is at least as wide as the round's hit circle.
		if _at.size() >= LIST_FULL:
			_send(proj)
		if k == Rules.W_TORP:
			_draw_torpedo(proj, p, dir, maxf(radius[i], 3.0 * px), col, px, pulse, proj.armed(i), team[i])
		elif team[i] == Rules.HALCYON or team[i] == Rules.CINDER:
			_draw_round(proj, k, p, dir, radius[i], col, px, team[i], dim, proj.src_minion[i])
		else:
			# The Scum's rounds (no team) stay a plain streak.
			match k:
				Rules.W_SHELL:
					_line(p, p - dir * 16.0 * px, col, streak_width(k, radius[i], px))
				Rules.W_FLAK:
					_line(p, p - dir * 6.0 * px, Palette.with_alpha(col, 0.9 * dim), streak_width(k, radius[i], px))
				_:
					_line(p, p - dir * 9.0 * px, col, streak_width(k, radius[i], px))
	_gather = false


## Hand the list to `proj` as one command and empty it (nothing to do when it is empty). Only inside a drawing of `proj`.
static func _send(proj: Projectiles) -> void:
	if _at.is_empty():
		return
	while _seq.size() < _at.size():
		var from := _seq.size()
		_seq.resize(from + 4096)
		for i in range(from, from + 4096):
			_seq[i] = i
	RenderingServer.canvas_item_add_triangle_array(proj.get_canvas_item(), _seq.slice(0, _at.size()), _at, _cols)
	_at.clear()
	_cols.clear()


## Add `n` points of colour `col` to the colours (for the points just added).
static func _paint(n: int, col: Color) -> void:
	var block := PackedColorArray()
	block.resize(n)
	block.fill(col)
	_cols.append_array(block)


## A plain line into the list: the four corners draw_line() makes, as two triangles.
static func _line(from: Vector2, to: Vector2, col: Color, width: float) -> void:
	var t := (to - from).orthogonal().normalized() * width * 0.5
	_at.append_array(PackedVector2Array([from + t, from - t, to - t, from + t, to - t, to + t]))
	_paint(6, col)


## A disc into the list: the same 64 triangles round its middle that draw_circle() makes.
static func _disc(at: Vector2, r: float, col: Color) -> void:
	if _unit_disc.is_empty():
		CircleBatch._make_templates()
		for i in CircleBatch.SEGMENTS:
			_unit_disc.append(Vector2.ZERO)
			_unit_disc.append(CircleBatch._ring[i])
			_unit_disc.append(CircleBatch._ring[(i + 1) % CircleBatch.SEGMENTS])
	_at.append_array(Transform2D(0.0, Vector2(r, r), 0.0, at) * _unit_disc)
	_paint(_unit_disc.size(), col)


## Triangles already made into the list: the corners `pts`, three numbers of `tris` a triangle.
static func _shape(pts: PackedVector2Array, tris: PackedInt32Array, col: Color) -> void:
	for c in tris:
		_at.append(pts[c])
	_paint(tris.size(), col)


## The width (world units) of the streak of a round of weapon kind `k` whose hit circle has radius `radius`, where `px` is one screen pixel
## in world units: the kind's fixed screen width (a shell 3 pixels, flak 2, anything else 1.6), never less than the hit circle's
## diameter, so a round is never drawn thinner than the circle that hits things.
static func streak_width(k: int, radius: float, px: float) -> float:
	var fixed := 3.0 * px if k == Rules.W_SHELL else (2.0 * px if k == Rules.W_FLAK else 1.6 * px)
	return maxf(fixed, 2.0 * radius)


## How strong a round's colour is: 0.6 for a round a minion fired (`minion` is 1), 1 for every other.
static func round_alpha(minion: int) -> float:
	return 0.6 if minion == 1 else 1.0


## Is a round of team `round_team` hostile to the viewer? The viewer is a team (`viewer_team`, 0 or 1: every other team is hostile) or, for
## a viewer below 0 who sees everything, the side of the Aurelian team (everything else is hostile).
static func is_hostile(round_team: int, viewer_team: int) -> bool:
	if viewer_team >= 0:
		return round_team != viewer_team
	return round_team != Rules.HALCYON


## The slots of the live rounds in the order they are drawn: the viewer's own and friendly rounds first, then the hostile ones, each group
## in the order of the live list (a round that is not live is left out).
static func draw_order(proj: Projectiles) -> PackedInt32Array:
	var order := PackedInt32Array()
	var hostile := PackedInt32Array()
	for i in proj.active:
		if proj.live[i] == 0:
			continue
		if is_hostile(proj.team[i], proj.viewer_team):
			hostile.append(i)
		else:
			order.append(i)
	order.append_array(hostile)
	return order


## Draw one torpedo on `proj` as a spindle, in four drawing commands (the last
## one lies on top): a faint plume behind it, a dart-shaped hull, a bar of
## tail fins and a hot motor dot. A torpedo that is not armed yet (`armed` is
## false) is the same dart cold: the hull and the fins at 70% strength, and no
## plume and no motor dot (two drawing commands), so the motor and the plume
## light up at the arming distance. `p` is the torpedo's position (the centre of
## its hit circle), `dir` the unit vector it flies along, `r` its drawn radius
## (world units), `col` its team's bolt colour, `px` one screen pixel in world
## units and `pulse` the motor dot's size factor for this frame. T-126b: `team` Aurelian adds a nose disc and Vhorr a VOID core
## in the dart (one more drawing command each: 5 armed, 3 not armed); any other team keeps the plain torpedo. Drawing only.
static func _draw_torpedo(proj: Projectiles, p: Vector2, dir: Vector2, r: float, col: Color, px: float, pulse: float, armed: bool, team: int = Rules.NEUTRAL) -> void:
	# The sideways direction (at right angles to the flight).
	var side := dir.orthogonal()
	# Step 1: the plume, a faint line behind the motor (armed torpedoes only).
	if armed:
		_line(p - dir * 2.2 * r, p - dir * 7.2 * r, Palette.with_alpha(col, 0.3), maxf(px, 0.4 * r))
	# Step 2: the hull, a five-point dart: nose, two shoulders, two tail corners.
	var hull_col := col if armed else Palette.with_alpha(col, COLD_ALPHA)
	_shape(dart(p, dir, r), DART_TRIS, hull_col)
	# T-126b, the team's shape: Vhorr's dart has a dark core (the dart at half size about the centre); Aurelian's has a round
	# nose disc (centre 1.2 r ahead, radius 0.8 r). The Scum's torpedo keeps the plain dart.
	if team == Rules.CINDER:
		_shape(dart(p, dir, r * 0.5), DART_TRIS, Palette.VOID)
	elif team == Rules.HALCYON:
		_disc(p + dir * 1.2 * r, 0.8 * r, hull_col)
	# Step 3: the tail fins, a bar across the flight just ahead of the tail.
	_line(p - dir * 1.6 * r - side * 1.3 * r, p - dir * 1.6 * r + side * 1.3 * r, Palette.with_alpha(col, 0.85 if armed else COLD_ALPHA), maxf(px, 0.3 * r))
	# Step 4: the motor, a dot at the tail, pulled 60% toward white, on top
	# (armed torpedoes only).
	if armed:
		_disc(p - dir * 2.2 * r, 0.55 * r * pulse, col.lerp(Color.WHITE, 0.6))
	if not _gather:
		_send(proj)


## The five corners of a torpedo's dart at `p` flying along `dir`, drawn radius `r` (world units): nose, shoulder, two tail
## corners, shoulder. Scaled about `p` by the radius, so the core of a Vhorr torpedo is dart() at half the radius.
static func dart(p: Vector2, dir: Vector2, r: float) -> PackedVector2Array:
	var side := dir.orthogonal()
	return PackedVector2Array([
		p + dir * 2.0 * r,
		p + dir * 0.6 * r + side * 0.8 * r,
		p - dir * 2.0 * r + side * 0.45 * r,
		p - dir * 2.0 * r - side * 0.45 * r,
		p + dir * 0.6 * r - side * 0.8 * r,
	])


## T-126b: the size of a round a minion fired against a pilot's (`minion` is 1 for a minion's round): 0.85, else 1. It scales the
## round's fixed sizes (tail, head floor), never the part that covers its hit circle.
static func minion_size(minion: int) -> float:
	return 0.85 if minion == 1 else 1.0


## The floor of a round's head half-width in screen pixels, by weapon kind: 1.5 for flak, 1.8 for a shell, 1.3 for any other.
static func head_floor(k: int) -> float:
	return 1.8 if k == Rules.W_SHELL else (1.5 if k == Rules.W_FLAK else 1.3)


## The tail of a round, as (length, width) in screen pixels at its base: a shell 16 x 3, flak 6 x 2, any other 9 x 1.6.
static func tail_base(k: int) -> Vector2:
	return Vector2(16.0, 3.0) if k == Rules.W_SHELL else (Vector2(6.0, 2.0) if k == Rules.W_FLAK else Vector2(9.0, 1.6))


## The head half-width R (screen pixels) of a round of kind `k` with hit radius `radius` (world units): the hit circle's radius
## in pixels, but never under the kind's floor (head_floor(), x `size`).
static func head_radius(k: int, radius: float, px: float, size: float = 1.0) -> float:
	return maxf(radius / px, head_floor(k) * size)


## The tail of a round (screen pixels): its length max(base length, 3 R) and its width max(base width, R), the bases x `size`.
static func tail(k: int, big_r: float, size: float = 1.0) -> Vector2:
	var b := tail_base(k) * size
	return Vector2(maxf(b.x, 3.0 * big_r), maxf(b.y, big_r))


## The half-width H (screen pixels) of a Vhorr round's barbed head: max(R, tail width / 2 + 0.9).
static func barb_half(big_r: float, tail_w: float) -> float:
	return maxf(big_r, tail_w * 0.5 + 0.9)


## The seven corners of a Vhorr round's barbed head and tail, in world units: `p` is the head, `dir` the flight, `h` the head's
## half-width, `length` and `width` the tail, all in world units (screen pixels x px): the point, two barbs, two shoulders
## where the tail starts, two tail corners. BARB_TRIS fills them.
static func barb_polygon(p: Vector2, dir: Vector2, h: float, length: float, width: float) -> PackedVector2Array:
	var side := dir.orthogonal()
	var hw := width * 0.5
	return PackedVector2Array([
		p + dir * 0.9 * h,
		p - dir * h + side * h,
		p - dir * 0.5 * h + side * hw,
		p - dir * length + side * hw,
		p - dir * length - side * hw,
		p - dir * 0.5 * h - side * hw,
		p - dir * h - side * h,
	])


## Draw one bolt, point-defense, flak or shell round of Aurelian (`round_team` 0) or Vhorr (1) on `proj`. R is the head's half-width
## (head_radius()), the tail follows tail(). Aurelian: the tail line and a round bead at the head of radius max(R, tail width / 2
## + 0.6) (2 drawing commands). Vhorr: one seven-point shape, a barbed head on the tail (barb_polygon()), and, where the
## head is 5 screen pixels across or more, a VOID triangle that hollows it (1 or 2 commands). Both are handed over as
## triangles already made (BARB_TRIS): the engine's own triangulation sums the map coordinates in 32-bit floats and can
## lose a shape this small ("triangulation failed", the round not drawn). `dim` is the round's colour strength
## (flak's tail is 0.9 of it); `minion` (1 or 0) makes every fixed size 0.85. Drawing only.
static func _draw_round(proj: Projectiles, k: int, p: Vector2, dir: Vector2, radius: float, col: Color, px: float, round_team: int, dim: float, minion: int) -> void:
	var size := minion_size(minion)
	var big_r := head_radius(k, radius, px, size)
	var t := tail(k, big_r, size)
	if round_team == Rules.HALCYON:
		var tail_col := Palette.with_alpha(col, 0.9 * dim) if k == Rules.W_FLAK else col
		_line(p, p - dir * t.x * px, tail_col, t.y * px)
		_disc(p, maxf(big_r, t.y * 0.5 + 0.6) * px, col)
	else:
		var h := barb_half(big_r, t.y)
		_shape(barb_polygon(p, dir, h * px, t.x * px, t.y * px), BARB_TRIS, col)
		if 2.0 * h >= 5.0:
			var side := dir.orthogonal()
			var hp := h * px
			_shape(PackedVector2Array([
				p + dir * 0.3 * hp,
				p - dir * 0.55 * hp + side * 0.45 * hp,
				p - dir * 0.55 * hp - side * 0.45 * hp,
			]), ONE_TRI, Palette.VOID)
	if not _gather:
		_send(proj)


## T-126b: the team's shape at the far end `b` of a beam (a Lance or ion beam of Aurelian or Vhorr) from `a`, whose core is `w` wide
## (world units) in `col`: Aurelian a bead of radius 2.2 screen pixels (1 command, 3 with the glow and the core); Vhorr a barb, a
## triangle (the end + 2.6 px ahead; the end - 2.4 px back, 2.8 px to either side) and, for a core 3 pixels wide or more, a VOID
## centre line 0.4 of the core's width along the beam (2 commands, 4 with the glow and the core). Drawing only.
## A fading Lance bolt passes `fade` (0 to 1, multiplies the VOID line's alpha) and `jag` (its jagged points; with some, the VOID
## centre line follows them instead of cutting straight across their gaps).
static func _draw_beam_end(proj: Projectiles, a: Vector2, b: Vector2, round_team: int, w: float, col: Color, px: float, fade := 1.0, jag := PackedVector2Array()) -> void:
	var span := b - a
	var dir := span / span.length() if span.length() > 0.0 else Vector2.RIGHT
	if round_team == Rules.HALCYON:
		proj.draw_circle(b, 2.2 * px, col)
		return
	var side := dir.orthogonal()
	RenderingServer.canvas_item_add_triangle_array(proj.get_canvas_item(), ONE_TRI, PackedVector2Array([
		b + dir * 2.6 * px,
		b - dir * 2.4 * px + side * 2.8 * px,
		b - dir * 2.4 * px - side * 2.8 * px,
	]), PackedColorArray([col]))
	if w >= 3.0 * px:
		var vc := Color(Palette.VOID.r, Palette.VOID.g, Palette.VOID.b, Palette.VOID.a * fade)
		if jag.size() >= 2:
			proj.draw_polyline(jag, vc, 0.4 * w)
		else:
			proj.draw_line(a, b, vc, 0.4 * w)


## How far (world units) a Lance bolt's jagged line strays from the straight line.
const BOLT_JAG := 10.0


## How many segments the jagged line from `a` to `b` has: one per 60 world units, 4 to 24.
static func _jag_segments(a: Vector2, b: Vector2) -> int:
	return clampi(int(a.distance_to(b) / 60.0), 4, 24)


## The seed both jag functions start from: the bolt's two end points, never the shared random sequence (the simulation draws
## from it; a draw here would change matches).
static func _jag_seed(a: Vector2, b: Vector2) -> int:
	return hash([Vector2i(a), Vector2i(b)])


## A Lance bolt as a jagged polyline from `a` to `b`: _jag_segments() segments (N + 1 points), the two ends kept, every inner
## point moved off the straight line at a right angle by -jag to +jag. The offsets come from a local generator seeded from the end
## points, so the same bolt always has the same jag (no flicker) and the shared random sequence is never touched.
static func jag_points(a: Vector2, b: Vector2, jag: float) -> PackedVector2Array:
	var n := _jag_segments(a, b)
	var span := b - a
	var side := (span / span.length()).orthogonal() if span.length() > 0.0 else Vector2.DOWN
	var rng := RandomNumberGenerator.new()
	rng.seed = _jag_seed(a, b)
	var pts := PackedVector2Array()
	pts.append(a)
	for i in range(1, n):
		pts.append(a + span * (float(i) / float(n)) + side * rng.randf_range(-jag, jag))
	pts.append(b)
	return pts


## The fork of a Lance bolt: one branch from the middle point of jag_points(a, b, jag), a quarter of the bolt's length long, 3
## segments jagged the same way with half of `jag`, leaning 25 degrees off the bolt's line to the side that its own generator
## (seeded with the jag seed plus 1) picks first. Starts at the middle point; 4 points. A caller that already holds the bolt's
## points hands them in as `made`, so they are not worked out twice.
static func fork_points(a: Vector2, b: Vector2, jag: float, made := PackedVector2Array()) -> PackedVector2Array:
	var bolt := made if not made.is_empty() else jag_points(a, b, jag)
	var start := bolt[int(_jag_segments(a, b) * 0.5)]
	var rng := RandomNumberGenerator.new()
	rng.seed = _jag_seed(a, b) + 1
	var sign_ := 25.0 if rng.randf() < 0.5 else -25.0
	var span := b - a
	var dir := span / span.length() if span.length() > 0.0 else Vector2.RIGHT
	dir = dir.rotated(deg_to_rad(sign_))
	var length := span.length() * 0.25
	var side := dir.orthogonal()
	var pts := PackedVector2Array()
	pts.append(start)
	for i in range(1, 3):
		pts.append(start + dir * length * (float(i) / 3.0) + side * rng.randf_range(-jag * 0.5, jag * 0.5))
	pts.append(start + dir * length)
	return pts

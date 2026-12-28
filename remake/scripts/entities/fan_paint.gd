class_name FanPaint
extends RefCounted
## WHAT THIS IS: the painter of a Bomber's fan: the lines that show where the
## three torpedoes of its run will fly. A part of RunPaint (which paints the bar
## and calls this), kept in its own file. Drawing only: it never changes the game.
##
## HOW IT WORKS: this is a "static library": it keeps no memory of its own.
##   - While a run is on, draw_lines() draws all three lanes from the gun, the
##     way a launch this tick would send them (RunFan.lanes()): the middle line
##     dashed and clear, the two edges of the fan fainter. Each line ends at the
##     torpedoes' reach (their speed times their flight time, from the lane's own
##     velocity) or at the first rock, which would stop the torpedo. The first
##     stretch of the middle line, as long as the arming distance, is not a
##     dashed line but a hollow strip (an outline): a torpedo that touches
##     something there is a dud, so a launch that close is wasted.
##   - Before a run, the pilot's own sight (draw_lines() with `sight` set) draws
##     the faint edges only (a one-lane gun its one line), and only while an enemy
##     lies within the reach inside the outer lines (enemy_in_fan(); a one-lane
##     gun: inside its spread), so it is a sight and not clutter.
##
## WHO USES IT: only RunPaint.draw().

## How clear (0..1) the middle line is.
const CENTER_ALPHA := 0.5
## How clear the two edges of the fan are while a run is on.
const EDGE_ALPHA := 0.3
## How clear the edges of the pilot's own sight are before a run.
const SIGHT_ALPHA := 0.18
## How long one dash is, in screen pixels.
const DASH_PX := 14.0


## True when lane `k` of a fan of `count` lanes is drawn: every lane while a run is on; for the pilot's own sight
## (`sight`) all but the middle one, and the one lane of a gun that has one.
static func draws_lane(count: int, k: int, sight: bool) -> bool:
	return not sight or count == 1 or k != count / 2


## The numbers of the drawn lanes, as a list (the check reads it; draw_lines asks lane by lane and makes no list).
static func drawn_lanes(count: int, sight: bool) -> Array[int]:
	var out: Array[int] = []
	for k in count:
		if draws_lane(count, k, sight):
			out.append(k)
	return out


## Draw the lanes of `ship`'s fan on `ci` (the ship's Visual node, whose _draw() is
## running; its origin is the ship's position and it is not turned). `px` is world
## units per screen pixel. With `sight` set only the faint lines of drawn_lanes() are drawn.
static func draw_lines(ci: CanvasItem, ship: Ship, px: float, sight: bool) -> void:
	var m := ship.run_mount
	var life := float(m.def["life"]) * ship.range_mult
	var radius := float(m.def.get("radius", 3.0))
	var arm := float(m.def.get("arm", 0.0))
	var col := Palette.bolt(ship.team)
	var lane_list := RunFan.lanes(m, ship.fan_points)
	var middle := lane_list.size() / 2
	for k in lane_list.size():
		if not draws_lane(lane_list.size(), k, sight):
			continue
		# The pilot's sight has only faint edge lines, also the one line of a one-lane gun.
		var is_middle := k == middle and not sight
		# Step 1: the line's length: the reach, or up to the first rock.
		var l: Array = lane_list[k]
		var from: Vector2 = l[0]
		var vel: Vector2 = l[1]
		var unit := vel.normalized()
		var length := vel.length() * life
		var rock := ship.world.asteroids.segment_hit(from, from + unit * length, radius)
		if not rock.is_empty():
			length *= clampf(float(rock["t"]), 0.0, 1.0)
		var a := from - ship.global_position
		# Step 2: the edges are one faint dashed line each.
		if not is_middle:
			ci.draw_dashed_line(a, a + unit * length, Palette.with_alpha(col, SIGHT_ALPHA if sight else EDGE_ALPHA), 1.2 * px, DASH_PX * px)
			continue
		# Step 3: the middle line: a hollow strip as long as the arming distance
		# (an outline as wide as the torpedo), then the dashed line.
		var hollow := minf(arm, length)
		if hollow > 0.0:
			var side := unit.orthogonal() * maxf(radius, 2.0 * px)
			var edge_col := Palette.with_alpha(col, CENTER_ALPHA)
			ci.draw_line(a + side, a + side + unit * hollow, edge_col, 1.2 * px)
			ci.draw_line(a - side, a - side + unit * hollow, edge_col, 1.2 * px)
			ci.draw_line(a + unit * hollow + side, a + unit * hollow - side, edge_col, 1.2 * px)
		if length > hollow:
			ci.draw_dashed_line(a + unit * hollow, a + unit * length, Palette.with_alpha(col, CENTER_ALPHA), 1.5 * px, DASH_PX * px)


## True when an enemy of `ship` that its team can see (an enemy ship, minion,
## turret or derelict, or an enemy mothership) lies inside the fan a launch now
## would make. Each lane runs from its own muzzle to its own end (its own
## velocity, the ship's motion in it, times the flight time): a unit's hit circle
## must touch a lane or lie between two neighbouring ones (a one-lane gun: the
## cone of its spread), a mothership's keel must cross a lane. The pilot's sight
## shows only then. Reads the game and changes nothing.
## A unit that died since the hash was filled may be freed but still stand in it, so each entry is checked before it is read.
static func enemy_in_fan(ship: Ship) -> bool:
	var m := ship.run_mount
	if ship.gun_is_out(m):
		return false
	var w := ship.world
	var lane_list := RunFan.lanes(m, ship.fan_points)
	var life := float(m.def["life"]) * ship.range_mult
	var half := RunFan.half_angle(m.def, ship.fan_points)
	# Step 1: a circle around the fan itself: its middle is the middle of the box that holds every lane's two ends (a
	# one-lane gun: its cone's two far corners), and it is wide enough for all of them.
	var spread := half if lane_list.size() == 1 else 0.0
	var first: Array = lane_list[0]
	var box := Rect2(_lane_end(first, 0.0, 0.0), Vector2.ZERO)
	for k in lane_list.size():
		var l: Array = lane_list[k]
		box = box.expand(_lane_end(l, 0.0, 0.0)).expand(_lane_end(l, life, -spread)).expand(_lane_end(l, life, spread))
	var centre := box.get_center()
	var span := 0.0
	for k in lane_list.size():
		var l: Array = lane_list[k]
		span = maxf(span, centre.distance_to(_lane_end(l, 0.0, 0.0)))
		span = maxf(span, centre.distance_to(_lane_end(l, life, -spread)))
		span = maxf(span, centre.distance_to(_lane_end(l, life, spread)))
	var near: Array = []
	w.unit_hash.query(centre, span + Projectiles.HASH_PAD, near)
	if w.big_count > 0:
		near.append_array(w.big_hash.query(centre, span + Projectiles.BODY_UNIT_RADIUS, []))
	for fan_v: Variant in near:
		if fan_v == null or not is_instance_valid(fan_v):
			continue
		var u := fan_v as Unit
		if not u.alive or u.team == ship.team or not (FogOff.is_on() or w.vision.is_visible(ship.team, u.global_position)):
			continue
		if _fan_touches(lane_list, life, half, u.global_position, u.hit_radius()):
			return true
	# Step 2: the enemy mothership: its hull is long, so its whole keel (a capsule) is tried against each lane, and
	# the keel point beside the place where the lane enters it must be seen.
	for ms: Mothership in w.motherships:
		if ms == null or not ms.alive or ms.team == ship.team:
			continue
		var along := Vector2.from_angle(ms.rotation)
		for k in lane_list.size():
			var l: Array = lane_list[k]
			var from := _lane_end(l, 0.0, 0.0)
			var to := _lane_end(l, life, 0.0)
			var t := Util.seg_capsule_t(from, to, ms.position, along, ms.half_len, ms.beam * 0.5)
			if t < 0.0:
				continue
			var keel := Util.closest_on_segment(from.lerp(to, t), ms.position + along * ms.half_len, ms.position - along * ms.half_len)
			if FogOff.is_on() or w.vision.is_visible(ship.team, keel):
				return true
	return false


## Where the lane `l` ([start, velocity]) stands after `secs` seconds of flight, swung by `turn` radians about its start.
static func _lane_end(l: Array, secs: float, turn: float) -> Vector2:
	var from: Vector2 = l[0]
	var vel: Vector2 = l[1]
	return from + (vel * secs).rotated(turn)


## Does the fan of `lane_list` (flight time `life`) touch the circle at `c` of radius `r`? A one-lane gun: the cone of
## `half` radians each way about its lane. More lanes: a lane, the line between two neighbouring far ends, or the
## ground between two neighbouring lanes (two triangles of their four ends).
static func _fan_touches(lane_list: Array, life: float, half: float, c: Vector2, r: float) -> bool:
	for k in lane_list.size():
		var l: Array = lane_list[k]
		var from := _lane_end(l, 0.0, 0.0)
		var to := _lane_end(l, life, 0.0)
		if lane_list.size() == 1:
			return _cone_touches(from, (to - from).angle(), half, from.distance_to(to), c, r)
		if Util.closest_on_segment(c, from, to).distance_to(c) <= r:
			return true
		if k == 0:
			continue
		var before: Array = lane_list[k - 1]
		var from0 := _lane_end(before, 0.0, 0.0)
		var to0 := _lane_end(before, life, 0.0)
		if Geometry2D.point_is_inside_triangle(c, from0, to0, to) or Geometry2D.point_is_inside_triangle(c, from0, to, from):
			return true
		if Util.closest_on_segment(c, to0, to).distance_to(c) <= r:
			return true
	return false


## Does the cone from `from`, pointing `heading` (radians) and `half` wide each
## way, reach out to `reach`, touch the circle at `c` of radius `r`?
static func _cone_touches(from: Vector2, heading: float, half: float, reach: float, c: Vector2, r: float) -> bool:
	var d := c - from
	var dist := d.length()
	if dist > reach + r:
		return false
	if dist <= r:
		return true
	return absf(Util.ang_diff(heading, d.angle())) <= half + asin(minf(1.0, r / dist))

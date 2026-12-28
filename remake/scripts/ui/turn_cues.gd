class_name TurnCues
extends Control
## WHAT THIS IS: the three turn cues of the pilot's own ship, drawn on the HUD layer: a short heading tick toward where the hull turns,
## a dotted turn-radius arc, and four small corner marks where the ship would come to rest on its shortest single key, with that key
## written beside them (the stop-here ghost). They tell the pilot where the nose is going, how wide the turn at this speed is, and how
## far the ship still drifts. Drawing only: they read the ship and the pointer and change nothing in the game (no field of a Unit, a
## Ship, the shots or the World is written).
##
## HOW IT WORKS: it belongs to the HUD, covers the whole screen and lets the mouse through (the shape of HudAlarm). It shows only for
## the ship the human flies, only while that ship moves faster than MIN_SPEED world units a second (the drift arrow's own floor), and
## only for the parts ShipRingParts.shown() says are on (the presets and the single switches of the pause menu). Every frame it draws again:
##   - the heading tick: a 1.5 pixel line from 2 pixels outside the ring to 22 pixels outside it, toward where the hull turns
##     (turn_aim(): the point the hull faces, or the nose in a torpedo run, or the side A or D kicks a ship of the line to). The ring is
##     the pilot's ring set's radius, max(24, the world shield ring on screen + 8) pixels (ring_px());
##   - the turn arc: it starts at the ship along its velocity and curves to the aim's side through the angle between the nose and
##     the aim (at most 180 degrees), on a circle of radius speed / turn rate (turn_radius(): the turn rate falls with speed, as
##     in ShipFlight and ShipLineFlight). Drawn as dashes, 2 pixels on and 5 off, and never longer than ARC_MAX_PX on the screen;
##   - the ghost: four corner marks (3 pixel legs) at the ship's drawn size, facing as the ship faces now, at the point where the
##     ship would come to rest on the shortest of its single keys (stop_plan(), worked out from the flight's own pushes and kept for
##     PLAN_TICKS ticks), with the key's name beside it.
## Colours are ICE with a fade (never the danger colour), nothing moves by itself and nothing blinks. The picture uses four drawing
## commands at most: one line and two multilines, counted in `drawn` for the check, and the key's name beside the ghost (a text,
## not counted in `drawn`).
##
## WHO USES IT: Hud.setup() makes one under the torpedo alarm and gives it the world. Not made in --sim-only runs (they have no HUD).
## tests/flight_cues_check.gd checks it.

## The slowest speed (world units a second) at which the cues show: the drift arrow's own floor.
const MIN_SPEED := 12.0
## The heading tick starts this many pixels outside the ring.
const TICK_START := 2.0
## The heading tick ends this many pixels outside the ring.
const TICK_END := 22.0
## The smallest ring radius (pixels).
const RING_MIN := 24.0
## The ring is the world shield ring on screen plus this many pixels.
const RING_PAD := 8.0
## The width of every line (pixels).
const LINE_W := 1.5
## The dashes of the turn arc: pixels on and pixels off.
const DASH_ON := 2.0
const DASH_OFF := 5.0  # (pixels off)
## The turn arc is never drawn longer than this on the screen (pixels).
const ARC_MAX_PX := 640.0
## The legs of the ghost's corner marks (pixels).
const GHOST_LEG := 3.0
## The shortest side of the ghost's box (pixels): the ship's drawn size is never less (ShipVisual.MIN_PX).
const GHOST_MIN_PX := 16.0
## The ghost's box is this share as wide as it is long.
const GHOST_BEAM := 0.6
## The strengths of the three parts (alpha of ICE): the heading tick, the turn arc and the ghost.
const TICK_ALPHA := 0.5
const ARC_ALPHA := 0.35  # (the turn arc's)
const GHOST_ALPHA := 0.4  # (the ghost's)
## How far ahead key_stop() looks, in seconds, and its step.
const STOP_LOOK := 12.0
const STOP_STEP := 1.0 / 30.0
## A ship at this speed (world units a second) or under counts as stopped.
const STOP_SPEED := 4.0
## A stop plan is kept this many ticks of match time: at most 10 are worked out a second.
const PLAN_TICKS := 6

## The length (world units) of turn_aim()'s answer while the pointer does not steer (a torpedo run, a kick): the Ctrl spot's.
const AIM_REACH := 600.0

## The game world (set by setup()).
var world: World
## How many drawing commands the last _draw() made (0 to 3): the check reads it.
var drawn := 0
## The key drawn beside the stop marker on the last _draw() ("" when none was drawn): the check reads it.
var hint := ""
## How many stop plans have been worked out: the check counts them.
var plans := 0
## The plan kept (stop_plan()), the ship it is for (its instance id) and the match tick it was made on.
var _plan: Dictionary = {}
var _plan_ship := 0
var _plan_tick := 0
## Where the hull is turning, as a vector from the ship in world units (turn_aim()); the tick and the arc aim along it.
var aim_now := Vector2.ZERO


## Remember the world, cover the whole screen and let the mouse through. Hud.setup() calls this once.
func setup(w: World) -> void:
	world = w
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Every frame: show only while the human flies fast enough, and draw again then (the pointer moves).
func _process(_dt: float) -> void:
	if world == null:
		return
	var s := cue_ship()
	var on := s != null and s.velocity.length() > MIN_SPEED
	if on != visible:
		visible = on
		if not on:
			drawn = 0
	if on:
		aim_now = turn_aim(s)
		queue_redraw()


## The direction ship `s`'s hull really turns toward: its nose during a torpedo run (ShipFlight turns nothing then); the side the
## nose spins to while A or D kicks a ship of the line (the test of ShipLineFlight.fly()); else the point the hull faces.
static func turn_aim(s: Ship) -> Vector2:
	var c := s.controls
	var nose := Vector2.from_angle(CameraRig.rot(s))
	if s.run_locked():
		return nose * AIM_REACH
	if s.f_line and s.kick_keys and absf(c.strafe) >= ShipLineFlight.KICK_KEY_MIN and c.forward >= 0.0:
		return nose.rotated(-signf(c.strafe) * PI * 0.5) * AIM_REACH
	return c.face_point - CameraRig.pos(s)


## The ship the cues belong to: the one the human flies, while it is flying and alive; otherwise null. No other ship ever gets cues, and
## none while the command view or the Admiral's board is open over the flight (the ship coasts then).
func cue_ship() -> Ship:
	var me := world.human if world != null else null
	if me == null or me.state != "flying" or me.ship == null or not is_instance_valid(me.ship) or not me.ship.alive or world.mode3():
		return null
	return me.ship


## The radius (world units) of the turn at speed `sp`: speed over the turn rate at that speed. The turn rate is the hull's own, less at
## speed (turn x (1 - bleed x share of top speed)), as ShipFlight works it out. 0 when the ship cannot turn.
static func turn_radius(sp: float, f_turn: float, f_bleed: float, f_max: float) -> float:
	var frac := minf(1.0, sp / f_max) if f_max > 0.0 else 0.0
	var rate := f_turn * (1.0 - f_bleed * frac)
	return sp / rate if rate > 0.001 else 0.0


## How far (world units) the ship still goes when it brakes at its strongest from speed `sp`: v squared over twice the braking, plus
## the speed times the seconds a ship of the line's engines need to swing round (0 for every other hull). 0 when it cannot brake.
static func stop_distance(sp: float, f_brake: float, f_brake_lag: float) -> float:
	if f_brake <= 0.001:
		return 0.0
	return sp * sp / (2.0 * f_brake) + sp * f_brake_lag


## The way the push of `action` points: a unit vector.
static func key_dir(s: Ship, action: String) -> Vector2:
	var f := Vector2.from_angle(s.rotation)
	if action == "thrust_forward":
		return f
	if action == "strafe_left":
		return Util.port_of(s.rotation)
	if action == "strafe_right":
		return -Util.port_of(s.rotation)
	return -f


## Where the ship comes to rest when one flight key is held from now, its nose where it points: the way it goes (world units), by the
## flight's own pushes (ShipFlight.fly() and ShipLineFlight.fly()). The key is held only while its push works against the speed; after
## that the ship coasts, with flight assist's grip on the sideways drift and the drag. The cap is f_max, the flight's own (on a road
## the road's). `action` is "thrust_back", "thrust_forward", "strafe_left", "strafe_right" or "" (no key). Vector2.INF when the ship
## has not come to rest within STOP_LOOK.
static func key_stop(s: Ship, action: String) -> Vector2:
	var f := Vector2.from_angle(s.rotation)
	var dir := key_dir(s, action) if action != "" else Vector2.ZERO
	var strafing := action.begins_with("strafe")
	var grip := s.f_assist * (s.f_trim if s.f_line else 1.0)
	var v := s.velocity
	var at := Vector2.ZERO
	var t := 0.0
	while v.length() > STOP_SPEED and t < STOP_LOOK:
		t += STOP_STEP
		var pushing := dir.dot(v) < -0.01
		var a := 0.0
		if pushing:
			if action == "thrust_back":
				a = s.f_reverse + (ShipLineFlight.brake_push(s, t, v.dot(f)) if s.f_line else 0.0)
			elif action == "thrust_forward":
				var share := minf(1.0, s.throttle + t / s.f_spool) if s.f_spool > 0.0 else 1.0
				a = share * (ShipLineFlight.ahead_push(s, t) if s.f_line else s.f_accel)
			else:
				a = s.f_strafe
		var before := v
		# The push never carries the ship past rest along its own line (the step is coarser than a tick).
		v += dir * minf(a * STOP_STEP, maxf(0.0, -dir.dot(v)))
		if v.length() > s.f_max:
			v *= 1.0 + (s.f_max / v.length() - 1.0) * (1.0 - exp(-s.f_cap_rate * STOP_STEP))
		if (s.controls.assist or s.run_locked()) and not (strafing and pushing):
			var along := f * v.dot(f)
			v = along + (v - along) * exp(-grip * STOP_STEP)
		v *= exp(-0.018 * STOP_STEP)
		at += (before + v) * 0.5 * STOP_STEP
	return at if v.length() <= STOP_SPEED else Vector2.INF


## The shortest stop the ship has on its present course and the key that does it: {"action", "offset", "dist"}. A key counts only when
## its push works against the motion; A and D only where they push sideways (not a ship of the line, not on a torpedo run). The brake
## key stays unless another key's stop is shorter. With no such key the action is "" and the way is the coast's. Empty when the ship
## does not come to rest within STOP_LOOK: no marker then.
## A side push leaves the speed along the nose alone: only the drag and the speed cap shrink it (the cap takes the whole speed
## down to f_max at most). With more of it than those two can bring under STOP_SPEED in the look ahead, key_stop() could only
## answer "not stopped" after the whole of it, so A and D are not worked out then.
static func stop_plan(s: Ship) -> Dictionary:
	var speed := s.velocity.length()
	var ahead := absf(s.velocity.dot(Vector2.from_angle(s.rotation)))
	var too_fast := STOP_SPEED / exp(-0.018 * (STOP_LOOK + 2.0 * STOP_STEP)) + 0.01
	var keys: Array[String] = ["thrust_back", "thrust_forward"]
	if not s.f_line and not s.run_locked():
		keys.append("strafe_left")
		keys.append("strafe_right")
	var action := ""
	var best := Vector2.INF
	var works := false
	for a: String in keys:
		if key_dir(s, a).dot(s.velocity) >= -0.01:
			continue
		works = true
		if a.begins_with("strafe") and ahead * minf(1.0, s.f_max / speed) > too_fast:
			continue
		var off := key_stop(s, a)
		if off.is_finite() and (action == "" or off.length() < best.length() - 0.5):
			best = off
			action = a
	if not works:
		best = key_stop(s, "")
	if not best.is_finite():
		return {}
	return {"action": action, "offset": best, "dist": best.length()}


## The plan to draw for `s`: kept for PLAN_TICKS ticks of match time, worked out again at once for another ship.
func _kept_plan(s: Ship) -> Dictionary:
	if s.get_instance_id() != _plan_ship or absi(world.tick_count - _plan_tick) >= PLAN_TICKS:
		_plan = stop_plan(s)
		_plan_ship = s.get_instance_id()
		_plan_tick = world.tick_count
		plans += 1
	return _plan


## The ring radius (pixels) the heading tick starts from: max(24, the world shield ring on screen + 8). `ring_world` is the shield ring's
## radius in world units (ShipVisual._ring_radius()); `z` the zoom.
static func ring_px(ring_world: float, z: float) -> float:
	return maxf(RING_MIN, ring_world * z + RING_PAD)


## Draw the three parts for the ship the human flies.
func _draw() -> void:
	hint = ""
	drawn = 0
	var s := cue_ship()
	if s == null:
		return
	var sp := s.velocity.length()
	if sp <= MIN_SPEED:
		return
	var xf := get_viewport().get_canvas_transform()
	var z := xf.get_scale().x
	var p := xf * CameraRig.pos(s)
	var aim := aim_now
	var ice := Palette.ICE
	# Part 1: the heading tick, toward the pointer, from the ring's edge outward.
	if ShipRingParts.shown("heading_tick") and aim.length() * z > ring_px(_ring_world(s, z), z) + TICK_START:
		var r := ring_px(_ring_world(s, z), z)
		var d := aim.normalized()
		draw_line(p + d * (r + TICK_START), p + d * (r + TICK_END), Palette.with_alpha(ice, TICK_ALPHA), LINE_W, true)
		drawn += 1
	# Part 2: the turn arc, dashes along a circle that starts at the ship along its velocity and curves to the pointer's side.
	if ShipRingParts.shown("turn_arc") and aim.length_squared() > 1.0:
		var pts := _arc_dashes(s, p, sp, z, aim)
		if not pts.is_empty():
			draw_multiline(pts, Palette.with_alpha(ice, ARC_ALPHA), LINE_W, true)
			drawn += 1
	# Part 3: the ghost, four corner marks where the ship would stop.
	if ShipRingParts.shown("ghost"):
		var pts := _ghost_corners(s, p, sp, z)
		if not pts.is_empty():
			draw_multiline(pts, Palette.with_alpha(ice, GHOST_ALPHA), LINE_W, true)
			drawn += 1


## The world shield ring's radius (world units) of ship `s` at zoom `z`: its picture's own number when it has one.
func _ring_world(s: Ship, z: float) -> float:
	var vis := s.get_node_or_null("Visual") as ShipVisual
	if vis != null:
		return vis._ring_radius(z)
	var length := float(s.def.get("length", 26.0))
	return maxf(length * maxf(1.0, GHOST_MIN_PX / maxf(0.001, length * z)) * 0.62, s.radius * 1.3)


## The dashes of the turn arc as a list of point pairs (screen pixels), or an empty list when there is no arc to show.
func _arc_dashes(s: Ship, p: Vector2, sp: float, z: float, aim: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var r := turn_radius(sp, s.f_turn, s.f_bleed, s.f_max) * z
	if r < 2.0:
		return out
	# The angle between the nose and the pointer, at most 180 degrees, and which side it turns to (clockwise on screen is positive).
	var nose := Vector2.from_angle(CameraRig.rot(s))
	var turn := nose.angle_to(aim)
	var side := 1.0 if turn >= 0.0 else -1.0
	var sweep := minf(absf(turn), PI)
	# The circle's middle is a radius to the side of the velocity; the arc runs from the ship round it through `sweep`.
	var heading := s.velocity / sp
	var centre := p + heading.rotated(side * PI * 0.5) * r
	var from := p - centre
	var length := minf(r * sweep, ARC_MAX_PX)
	var step := DASH_ON + DASH_OFF
	var at := 0.0
	while at < length:
		var end := minf(at + DASH_ON, length)
		out.append(centre + from.rotated(side * at / r))
		out.append(centre + from.rotated(side * end / r))
		at += step
	return out


## The four corner marks of the ghost as a list of point pairs (screen pixels), at the spot where the ship would come to rest on its
## shortest single key, with that key written beside it (and put in `hint`). An empty list when the ship does not come to rest soon or
## the mark would be far off screen.
func _ghost_corners(s: Ship, p: Vector2, _sp: float, z: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var plan := _kept_plan(s)
	if plan.is_empty():
		return out
	var offset := plan["offset"] as Vector2
	if offset.length() <= 0.01:
		return out
	var centre := p + offset * z
	var room := Rect2(Vector2.ZERO, size).grow(80.0)
	if not room.has_point(centre):
		return out
	var length := maxf(float(s.def.get("length", 26.0)) * z, GHOST_MIN_PX)
	var half := Vector2(length * 0.5, length * 0.5 * GHOST_BEAM)
	var rot := CameraRig.rot(s)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var corner := Vector2(half.x * sx, half.y * sy)
			out.append(centre + corner.rotated(rot))
			out.append(centre + (corner + Vector2(-sx * GHOST_LEG, 0.0)).rotated(rot))
			out.append(centre + corner.rotated(rot))
			out.append(centre + (corner + Vector2(0.0, -sy * GHOST_LEG)).rotated(rot))
	if String(plan["action"]) != "":
		hint = KeyMapText.key_of(String(plan["action"]))
		draw_string(get_theme_default_font(), centre + Vector2(half.x + 6.0, 4.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.with_alpha(Palette.ICE, GHOST_ALPHA))
	return out

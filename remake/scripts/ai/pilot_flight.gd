class_name PilotFlight
extends RefCounted
## WHAT THIS IS: how an AI pilot flies its ship to a point (a part of
## PilotAI): follow a route around the asteroids, slow down so we arrive
## without overshooting, get unstuck when pinned on a rock, and nudge away
## from rocks and mothership hulls just ahead.
##
## HOW IT WORKS:
##   - travel(): for long trips (or when we're off the open lanes, or when
##     a rock is in the way of the straight line) ask the map's route graph
##     (a network of safe paths, with jungle paths only for strike craft)
##     for a list of waypoints (stepping-stone points along the way), and
##     fly to them one by one.
##     The route starts at the cheapest dot of the graph that the ship can
##     really fly to (RouteGraph.entry(): a straight line clear of every rock
##     by the ship's radius). When there is none, the ship is in the rocks:
##     PilotEscape plans a way out at once.
##     Point the nose at the next waypoint, thrust when lined up, and brake
##     when we would overshoot the end. Slow down before a sharp corner of
##     the route, before a jungle gate and before the corner that leads out
##     of one, so we do not swing wide into the wall. If we make no real
##     progress for 4 seconds the ship is stalled
##     (stall()): it flies back along its own breadcrumb trail (PilotTrail)
##     to a spot where it can join the route graph and plans again, going
##     round the dot it was flying to (another gate, for example); if that
##     happens twice in the same place,
##     PilotEscape plans a way out of the rock pocket. A small ship in a
##     fight does not use travel(), so watch_pinned() does the same for a ship
##     that pushes forward and does not move.
##   - With the per-team switch ail_c4_flak on, a big ship (a frigate or bigger)
##     treats a gap between two structures (a lane turret and its defense post)
##     that is too narrow for it as a wall and flies round the wall's end first
##     (_round_narrow_gaps(); the route and the rock check know nothing of
##     structures, and a Flak Frigate wedged in that gap for the rest of the match).
##   - avoid_rocks(): look a little ahead of where we're going; if that spot
##     is inside a rock, turn and slide away from it (and brake if we're
##     heading straight in). It starts with avoid_hulls(): a ship about to
##     run into a mothership hull (the route knows only rocks) slides along
##     the hull instead of pinning itself against it.
##   - target_hidden(): is a rock between us and the target? PilotCombat
##     asks it so that nobody shoots into a rock.
##
## WHO USES IT: PilotCombat (steer and fight call travel, avoid_rocks,
## note_position, watch_pinned and target_hidden). travel() asks
## SiegeFixFeature.throttle() when the siege_fix variant is on. It reads the
## route graph (world.map.route), the asteroid field (world.asteroids) and the
## motherships' hulls (World.mothership(), Mothership.hull_dist; avoid_hulls),
## and makes a PilotEscape part for the rock pockets and a PilotTrail for the
## breadcrumbs. The planned route itself lives on the brain
## (PilotAI.path, path_i, path_goal) because tests read it.
##
## Timing note: the stuck timers here count 1/60 of a second per call:
## travel() is called at most once per tick, and the game runs 60 ticks a
## second. (Ticks where we dogfight instead don't count.)
## Angles are in radians ("rad"): 0.1 rad is about 6 degrees, 1 rad about
## 57 degrees.

## After a route plan found no way onto the route graph, travel() waits this
## many seconds before it plans again.
const REPLAN_WAIT := 1.0
## A ship in a fight is "pinned" when it asks for at least this much forward
## thrust (0..1) ...
const PINNED_FWD := 0.5
## ... and moves slower than this (world units a second) ...
const PINNED_SPEED := 30.0
## ... for this many seconds. It is then stalled, like a ship whose stuck timer
## fired in travel().
const PINNED_T := 3.0
## When a ship is stalled, the route dot it was flying to is not used in its
## routes for this many seconds: the new route goes round it, through another
## gate for example, and does not fly the same line again.
const BAN_T := 60.0

## The pilot brain this part belongs to (we read its goal, skill and orbit,
## and keep its route). It is reached through a weak link: see `_ai_ref`.
## Speed: every use of `ai` goes through the weak link (a small lookup), so each function below looks it up once into a local, `brain`, and uses that.
var ai: PilotAI:
	get:
		return _ai_ref.get_ref() as PilotAI

## A "weak" link to the brain. The brain holds this part with a normal
## (strong) link. If the part held the brain strongly too, each would keep
## the other alive forever and Godot could never free them (a memory leak).
## A weak link points at the brain without keeping it alive.
var _ai_ref: WeakRef
## Seconds without real progress toward the current waypoint.
var _stuck_t := 0.0
## Seconds left backing off to get unstuck (0 = not unsticking).
var _unstick_t := 0.0
## Did that back-off start in a fast slide tail first? Then it brakes instead of reversing. Chosen once, in stall():
## a ship that reverses is moving tail first itself a moment later.
var _unstick_brakes := false
## The waypoint we are measuring progress toward (INF = none yet).
var _prog_wp := Vector2.INF
## The closest we have come to that waypoint so far (world units).
var _prog_best := INF
## Calls until the next rock check (we look for rocks on every 5th call,
## about 12 times a second, because it's the costliest part of steering).
var _rock_t := 0
## The push away from rocks found by the last rock check (reused between
## checks).
var _rock_push := Vector2.ZERO
## A reusable list that the asteroid field fills with nearby rock numbers.
var _rocks := PackedInt32Array()
## Calls until travel() checks again whether a rock blocks the straight line
## to the goal (about 4 times a second).
var _line_t := 0
## The goal that the last straight-line check was made for.
var _line_goal := Vector2.INF
## The answer of the last straight-line check: true = a rock is in the way.
var _line_blocked := false
## Seconds the current target has been hidden behind rocks (it restarts from
## 0 once the target has been in the clear for half a second).
var hidden_t := 0.0
## Calls until target_hidden() checks again (about 4 times a second).
var _hid_t := 0
## The instance id of the target the hidden time is counted for (0: none yet).
var _hid_of := 0
## The target position that the last hidden check was made for.
var _hid_goal := Vector2.INF
## The answer of the last hidden check: true = a rock stops a shot.
var _hid := false
## How many calls in a row the target has been in the clear.
var _hid_clear := 0
## The part that gets the ship out of rock pockets (see PilotEscape).
var escape: PilotEscape
## The ail_c4_flak fix: the detour point the ship is flying to, to get round a
## gap between two structures that is too narrow for it (Vector2.INF = none).
var _gap_wp := Vector2.INF
## The ail_c4_flak fix: game time (seconds) after which the detour point is given up.
var _gap_until := 0.0
## The ail_c4_flak fix: game time (seconds) before which no new detour is looked for
## (set when a detour point was reached, so the ship can clear the structures).
var _gap_quiet := 0.0
## The ail_c4_flak fix: calls until the next look for a narrow gap on the way.
var _gap_t := 0
## Seconds left before travel() may plan a route again after a plan found no
## way onto the route graph (0 = it may).
var _replan_t := 0.0
## The breadcrumb trail of recent free spots (see PilotTrail).
var trail := PilotTrail.new()
## Game time (seconds) of the last time a ship of the line that could not stop
## short of a rock went back along its trail (see LINE_REPLAN_GAP).
var _line_replan_at := -999.0
## Calls until a ship of the line looks again for the ships of its group.
var _group_t := 0
## The speed limit the last look for the group found (INF = no group, no limit).
var _group_cap := INF
## The middle of the group ships the last look found (world position).
var _group_centre := Vector2.ZERO
## A reusable list that the ship search fills (read only).
var _group_scratch: Array = []
## Seconds the ship has asked for forward thrust in a fight without moving.
var _pin_t := 0.0
## Route dots that the ship's routes go round for a while: dot number -> game
## time (seconds) the ban ends.
var _banned := {}
## The world tick of the last thrust decision travel() made for a ship of the line (-1 = none yet) and
## what ruled it: 0 none (or an early return of travel()), 1 braking on the last leg, 2 at the wanted
## velocity already, 3 nose 0.6 rad or more off the velocity error with the error ahead of the nose, 4 the
## same with the error behind it, 5 pushing, 6 on a route leg or a narrow-gap detour with the nose 1.4 rad
## or more off the waypoint, 7 the same with the nose nearer. Only the audit reads them; no rule does.
var last_fwd_tick := -1
var last_fwd_why := 0


## On the last leg a ship of the line keeps this much speed (world units per
## second) above the speed it could still stop from, so that it creeps into the
## arrival circle instead of hanging at its edge.
const LINE_CREEP := 12.0
## Cruising on the last leg (the speed a ship of the line should have there is its top speed, so no stop
## is near), a ship below CRUISE_PUSH_SPEED times its top speed pushes whenever its nose is within
## CRUISE_CONE radians of the goal direction, as travel() does when it is lined up, even while its nose
## swings after a small velocity error (see _guide_line).
const CRUISE_CONE := 0.6
const CRUISE_PUSH_SPEED := 0.95 # Fraction of top speed below which cruising can push.
## A ship of the line that moves faster than this (world units per second) is
## not counted as stuck, however slowly it gets to the goal.
const LINE_STUCK_SPEED := 30.0
## A ship of the line counts a waypoint as reached within this share of its
## turning radius (its top speed over its turning speed at top speed)...
const LINE_REACH_SHARE := 0.8
## ...but never farther than this many world units.
const LINE_REACH_MAX := 1100.0
## A ship of the line looks for rocks as far ahead as it needs to stop (never
## less than the 0.6 seconds every ship looks ahead), but never farther than
## this many world units.
const LINE_LOOK_MAX := 1200.0
## A drifting ship also looks for rocks this far ahead (seconds of flight), nearer and farther than the 0.6 every ship looks.
const DRIFT_LOOK_NEAR := 0.3
const DRIFT_LOOK_FAR := 1.0
## A ship of the line that cannot stop short of a rock goes back along its own
## trail and plans its way again, but at most once in this many seconds (the
## backing off takes a second, so a ship must not do it on every look).
const LINE_REPLAN_GAP := 3.0
## The turning circle that decides a ship of the line's corner speed fits half
## of the shorter of the two legs at the corner, but never more than this many
## world units of it (a long leg does not make a fast corner safe).
const LINE_CORNER_R_MAX := 900.0
## A ship of the line is never held below this speed (world units per second)
## by a corner, so the slowest hulls still get round it.
const LINE_CORNER_MIN := 40.0
## A group of ships of the line counts the ships of its team within this many
## world units of each other.
const LINE_GROUP_R := 1500.0
## The group's speed limit is this times the top speed of its slowest ship.
const LINE_GROUP_FACTOR := 1.1
## A ship of the line this near (world units) to the enemy mothership's hull
## no longer waits for its group: the fight is on.
const LINE_GROUP_FREE := 4500.0
## A ship of the line is on a long trip, and waits for its group, when its goal
## is farther than this many world units.
const LINE_GROUP_LONG := 2500.0
## Calls between two looks for the group (about 4 a second).
const LINE_GROUP_EVERY := 15
## A ship of the line counts as heading somewhere only above this speed (world
## units per second): a ship at rest has no direction to compare.
const LINE_GROUP_MOVING := 20.0
## The ail_c4_flak fix: a gap between two structures counts as shut to a ship
## when it is narrower than the ship's width plus this (world units).
const GAP_MARGIN := 30.0
## The ail_c4_flak fix: the wall a narrow gap makes reaches this far (world
## units) past each structure's rim plus the ship's radius.
const GAP_WALL_PAD := 60.0
## The ail_c4_flak fix: the detour point lies this far (world units) beyond the
## wall's end and this far to the ship's side of it.
const GAP_AROUND := 100.0
## The ail_c4_flak fix: structures farther than this (world units) from the way
## to the waypoint are not looked at.
const GAP_LOOK := 800.0
## The ail_c4_flak fix: the detour point counts as reached within this (world units).
const GAP_REACH := 200.0
## The ail_c4_flak fix: the detour point is given up after this many seconds.
const GAP_GIVE_UP := 20.0
## The ail_c4_flak fix: seconds after a detour point is reached before the next
## look for a narrow gap (the ship clears the structures first).
const GAP_QUIET := 3.0
## The ail_c4_flak fix: calls between two looks for a narrow gap (about 10 a second).
const GAP_EVERY := 6


## Remember which brain we belong to.
func _init(owner: PilotAI) -> void:
	_ai_ref = weakref(owner)
	escape = PilotEscape.new(owner)


## Start measuring progress afresh (the stuck timer and the waypoint it
## watches). PilotEscape calls it when an escape path ends.
func reset_progress() -> void:
	_stuck_t = 0.0
	_prog_wp = Vector2.INF


## The ail_c4_flak fix (travel() step 1b). Two structures (lane turrets and
## defense posts, which ships cannot fly through) with a gap between them
## narrower than the ship plus GAP_MARGIN make a wall, reaching GAP_WALL_PAD past
## each rim plus the ship's radius. If the straight way from `p` to the
## waypoint `wp` crosses that wall, the ship is sent first to a detour point
## just past the wall's nearer end, on its own side of the wall, and the detour
## is kept until it is reached (or GAP_GIVE_UP seconds pass); for GAP_QUIET
## seconds after that no new wall is looked for, so the ship can fly clear.
## Returns the point to fly to: `wp` itself unless a detour applies. Looks only
## about 10 times a second (GAP_EVERY) and only at structures near the way.
func _round_narrow_gaps(ship: Ship, p: Vector2, wp: Vector2) -> Vector2:
	var world := ai.world
	# Step 1: a detour is on: keep flying to it until it is reached or too old.
	if _gap_wp != Vector2.INF:
		if p.distance_to(_gap_wp) < GAP_REACH or world.time > _gap_until:
			_gap_wp = Vector2.INF
			_gap_quiet = world.time + GAP_QUIET
		else:
			return _gap_wp
	if world.time < _gap_quiet:
		return wp
	_gap_t -= 1
	if _gap_t > 0:
		return wp
	_gap_t = GAP_EVERY
	# Step 2: the structures near the way to the waypoint.
	var solids: Array = []
	for t: Turret in world.turrets:
		if t.alive and Util.closest_on_segment(t.global_position, p, wp).distance_to(t.global_position) < GAP_LOOK:
			solids.append(t)
	for d: DefensePost in world.posts:
		if d.alive and Util.closest_on_segment(d.global_position, p, wp).distance_to(d.global_position) < GAP_LOOK:
			solids.append(d)
	# Step 3: every pair with a gap too narrow for the ship makes a wall; does
	# the way cross it?
	var width := 2.0 * ship.radius + GAP_MARGIN
	for i in solids.size():
		var a: Unit = solids[i]
		for j in range(i + 1, solids.size()):
			var b: Unit = solids[j]
			var ab := b.global_position - a.global_position
			var dist := ab.length()
			if dist < 1.0 or dist - a.radius - b.radius >= width:
				continue
			var u := ab / dist
			var wa := a.global_position - u * (a.radius + ship.radius + GAP_WALL_PAD)
			var wb := b.global_position + u * (b.radius + ship.radius + GAP_WALL_PAD)
			if Geometry2D.segment_intersects_segment(p, wp, wa, wb) == null:
				continue
			# Step 4: a detour point past the nearer end of the wall, on our side.
			var at_b := p.distance_squared_to(wb) < p.distance_squared_to(wa)
			var side := Vector2(-u.y, u.x)
			if side.dot(p - (a.global_position + b.global_position) * 0.5) < 0.0:
				side = -side
			_gap_wp = (wb if at_b else wa) + (u if at_b else -u) * GAP_AROUND + side * GAP_AROUND
			_gap_until = world.time + GAP_GIVE_UP
			Game.count_usage("ail_c4_gap_detours")
			return _gap_wp
	return wp


## Every tick (PilotCombat.steer() calls it): drop a breadcrumb when the ship
## is touching no rock.
func note_position(ship: Ship) -> void:
	trail.note(ship.global_position, ship.get_slide_collision_count() == 0, ship.get_instance_id())


## The route dots that are banned right now (the bans that have run out are
## forgotten).
func _banned_dots() -> PackedInt32Array:
	var out := PackedInt32Array()
	var now := ai.world.time
	for k in _banned.keys():
		if float(_banned[k]) > now:
			out.append(int(k))
		else:
			_banned.erase(k)
	return out


## Can the ship join the route graph from where it is, on its way to `to`: is
## there a dot it can fly to (RouteGraph.entry(), or on the new map entry_level() at the brain's route level, leaving out banned dots)?
## PilotEscape asks it to know when a retrace has brought the ship far enough
## out of the rocks.
func can_join_route(ship: Ship, to: Vector2) -> bool:
	var route := ai.world.map.route
	if JungleBigFeature.new_map_levels():
		var lv := ai.route_level(ship)
		return route.entry_level(ship.global_position, route.end_dot(ship.global_position, to, lv, ai.sight_pad(ship, to)), lv, ship.radius, _banned_dots()) >= 0
	var small := JungleBigFeature.route_small(ship)
	var b := route.end_dot(ship.global_position, to, RouteGraph.LEVEL_STRIKE if small else RouteGraph.LEVEL_LANES, ai.sight_pad(ship, to))
	return route.entry(ship.global_position, b, small, ship.radius, _banned_dots()) >= 0


## The ship is stalled: the stuck timer of travel() fired (no real progress
## for 4 s) or watch_pinned() found it pinned in a fight. `to` is the final
## goal of the trip. With `ban_dot`, the route dot the ship was flying to is
## banned for BAN_T seconds (not for a ship pinned in a fight: it was not
## flying its route). PilotEscape counts the stall (the first one retraces the
## ship's track, a second close by plans an escape); unless an escape or
## retrace is on, the ship backs off for a second, and the route is thrown
## away and planned again.
func stall(ship: Ship, to: Vector2, ban_dot := true) -> void:
	var brain := ai
	# Stopped on the last leg of its road: from now on a person's squadron may go round to the point (PilotAI.sight_pad()).
	if not brain.path.is_empty() and brain.path_i >= brain.path.size() - 1:
		brain.pinned_on_last_leg(to)
	if ban_dot and brain.path_i < brain.path.size() - 1:
		var dot := brain.world.map.route.dot_at(brain.path[brain.path_i])
		if dot >= 0:
			_banned[dot] = brain.world.time + BAN_T
	_unstick_t = 1.0
	_unstick_brakes = tail_first(ship) and ship.velocity.length() > 60.0
	brain.path = PackedVector2Array()
	brain.path_goal = Vector2.INF
	escape.note_unstick(ship, to)
	if escape.is_active():
		_unstick_t = 0.0


## In a fight a small ship flies at its target without travel(), so its stuck
## timer never runs. Call this every tick of the fight: a ship that asks for
## forward thrust (PINNED_FWD) but moves slower than PINNED_SPEED for PINNED_T
## seconds is pinned against a rock; it is stalled (stall()). Returns true on
## that tick, and the caller gives its target up.
func watch_pinned(ship: Ship) -> bool:
	if ship.controls.forward >= PINNED_FWD and ship.velocity.length() < PINNED_SPEED:
		_pin_t += 1.0 / 60.0
		if _pin_t > PINNED_T:
			_pin_t = 0.0
			stall(ship, ai.goal, false)
			return true
	else:
		_pin_t = 0.0
	return false


## Is the target hidden, i.e. does a rock stop a shot flying straight from
## the ship to `to`? Checked about 4 times a second (or when `to` moves 150
## units); called once per tick while fighting, which also times how long
## the target has been hidden (hidden_t).
func target_hidden(ship: Ship, to: Vector2, of: int = 0) -> bool:
	# A new target (`of`, its instance id) starts its own count.
	if of != _hid_of:
		if _hid_of != 0:
			hidden_t = 0.0
			_hid_clear = 0
		_hid_of = of
	_hid_t -= 1
	if _hid_t <= 0 or to.distance_to(_hid_goal) > 150.0:
		_hid_t = 15
		_hid_goal = to
		_hid = ai.world.asteroids.segment_blocked(ship.global_position, to)
	if _hid:
		hidden_t += 1.0 / 60.0
		_hid_clear = 0
	else:
		_hid_clear += 1
		if _hid_clear > 30:
			hidden_t = 0.0
	return _hid


## Do this computer pilot's own limits allow a boost on the way to its goal: a booster, more than half the battery,
## more than `need` to go and no jungle? The key needs 3,500; the boost that starts by itself 2,000.
static func boost_room(ship: Ship, left: float, in_jungle: bool, need := 3500.0) -> bool:
	return ship.can_boost and ship.energy.fraction() > 0.5 and left > need and not in_jungle


## Fly to a point and arrive slow (as in version 1 of the game): brake when
## the stopping distance would overshoot; kill sideways drift while lined
## up. Long trips follow the route graph (jungle paths for strike craft).
## `arrive` is how close (world units) counts as "there". `may_replan` is handed
## on to avoid_rocks(): the fight's own trips pass false, so a ship of the line
## that cannot stop short of a rock does not back off and drop its fight.
func travel(ship: Ship, to: Vector2, arrive: float, may_replan := true) -> void:
	var brain := ai
	var world := brain.world
	var c := ship.controls
	var p := ship.global_position
	var waypoint := to
	c.auto_ok = 0
	# Step 0: while an escape path is on (see PilotEscape), follow it and
	# nothing else.
	if escape.is_active() and escape.follow(ship):
		return
	# Step 1: long trips (over 2,500) or anywhere off the open lanes follow
	# a route. So does a short hop on the open lane when a rock is in the way
	# of the straight line (checked about 4 times a second, or when the goal
	# moves 150 units; playtest: the first jungler of every match flew
	# straight at its camp from a gate and clipped the wall beside it). Plan a
	# new route when we have none (after a plan that found no way onto the graph,
	# only once REPLAN_WAIT seconds have passed) or the goal moved over 600.
	# The map is asked about the ship's own place once; every step below reads the answer.
	var open_p := world.map.in_open_lane(p)
	var use_route := p.distance_to(to) > 2500.0 or not open_p
	if not use_route:
		_line_t -= 1
		if _line_t <= 0 or to.distance_to(_line_goal) > 150.0:
			_line_t = 15
			_line_goal = to
			_line_blocked = not world.asteroids.segment_hit(p, to, ship.radius + 8.0).is_empty()
		use_route = _line_blocked
	if use_route:
		_replan_t = maxf(0.0, _replan_t - 1.0 / 60.0)
		if brain.path_goal == Vector2.INF or brain.path_goal.distance_to(to) > 600.0 or (brain.path.is_empty() and _replan_t <= 0.0):
			var banned := _banned_dots()
			brain.path = JungleBigFeature.plan_route(world.map.route, ship, p, to, true, banned, brain.route_level(ship), brain.sight_pad(ship, to))
			# The bans cut every route or every way onto the graph: plan without them.
			if brain.path.is_empty() and not banned.is_empty():
				brain.path = JungleBigFeature.plan_route(world.map.route, ship, p, to, true, PackedInt32Array(), brain.route_level(ship), brain.sight_pad(ship, to))
			brain.path_i = 0
			brain.path_goal = to
			# No dot of the route graph that the ship can fly to from here: the
			# first leg would end at a dot that rocks hide, and the ship would
			# press itself against them. Plan an escape at once instead; the
			# route is planned again from where the escape ends. If no escape
			# can be planned, fly the old way, at the nearest dot.
			if brain.path.is_empty() and world.map.route.no_entry:
				_replan_t = REPLAN_WAIT
				if escape.plan_now(ship, to) and escape.follow(ship):
					return
				brain.path = JungleBigFeature.plan_route(world.map.route, ship, p, to, false, PackedInt32Array(), brain.route_level(ship), brain.sight_pad(ship, to))
		if not brain.path.is_empty():
			# Thread jungle gates (70 wide) precisely: near or in the jungle,
			# reach each waypoint (within 110 instead of 350) before turning
			# for the next (playtest: a 350 reach cut the corner into the
			# gate rocks and pinned ships).
			var reach := 350.0
			var nxt := mini(brain.path_i + 1, brain.path.size() - 1)
			if not open_p or not world.map.in_open_lane(brain.path[nxt]):
				reach = 110.0
				# A bomber turns at 1.15 rad/s; at its jungle speed of about 260
				# its turning circle is 226 units across, so a reach of 110 can
				# never be hit and it would circle every waypoint. Reach within
				# the turning radius instead (at most 300).
				if ship.f_turn < 2.0:
					reach = clampf(ship.f_max * 0.65 / ship.f_turn, 110.0, 300.0)
			# A ship of the line turns in a wide circle (a Battlecruiser at speed,
			# about 850 units across the radius), so a reach of 350 can never be hit
			# from the side and it would circle the waypoint: reach within most of
			# its turning radius instead.
			if ship.f_brake_lag > 0.0:
				reach = maxf(reach, minf(LINE_REACH_MAX, LINE_REACH_SHARE * ship.f_max / (ship.f_turn * (1.0 - ship.f_bleed))))
			brain.path_i = Steer.advance(brain.path, brain.path_i, p, reach)
			# Head for the current waypoint (on the last leg we fly
			# straight at `to`).
			if brain.path_i < brain.path.size() - 1:
				waypoint = brain.path[brain.path_i]
	# Step 1b: the ail_c4_flak fix. A big ship cannot pass between a lane
	# turret and the defense post 300 units from it (the gap is a little
	# narrower than a Flak Frigate), and the route knows only rocks, so it
	# flew into the gap, wedged there, and every new route led straight
	# back in. Such a gap is treated as a wall: fly round its end first.
	if ship.size_class >= Rules.SIZE_LARGE and FeatureRegistry.is_on_for(brain.profile.team, "ail_c4_flak"):
		waypoint = _round_narrow_gaps(ship, p, waypoint)
	# Step 2: unstick. No real progress toward the current waypoint for 4 s
	# (pinned on rocks, or circling one) -> the ship is stalled (see stall()):
	# the first time it flies back along its own track and plans again from a
	# spot where it can join the route graph (the second time in the same
	# place, it plans an escape instead: see PilotEscape); with no track it
	# backs off for a second. While backing off we reverse and slide, nothing
	# else; a ship that was already sliding tail first and fast brakes instead
	# and then drifts (reverse would drive it on).
	if _unstick_t > 0.0:
		_unstick_t -= 1.0 / 60.0
		c.face_point = p + Vector2.from_angle(ship.rotation) * 400.0
		c.forward = (1.0 if tail_first(ship) else 0.0) if _unstick_brakes else -1.0
		c.strafe = brain.orbit
		c.boost = false
		return
	# Step 3: measure progress. A new waypoint resets the count; getting
	# 150 closer than our best resets it; otherwise (unless we're within
	# 600 of arriving) the stuck timer runs.
	var wd := p.distance_to(waypoint)
	if waypoint.distance_to(_prog_wp) > 1.0:
		_prog_wp = waypoint
		_prog_best = wd
		_stuck_t = 0.0
	elif wd < _prog_best - 150.0:
		_prog_best = wd
		_stuck_t = 0.0
	elif p.distance_to(to) > arrive + 600.0:
		_stuck_t += 1.0 / 60.0
		# A ship of the line that is still moving is manoeuvring slowly (it
		# turns and stops slowly), not stuck.
		if ship.f_brake_lag > 0.0 and ship.velocity.length() > LINE_STUCK_SPEED:
			_stuck_t = 0.0
		if _stuck_t > 4.0:
			_stuck_t = 0.0
			stall(ship, to)
	# Step 4: how far off the nose is, how fast we're closing, and how far
	# we'd slide while braking (stopping distance = speed^2 / (2 x braking
	# power), the usual physics formula, plus the distance flown while a ship of
	# the line's engines swing round to brake).
	var dvec := waypoint - p
	var dist := dvec.length()
	if dist < 1.0:
		dist = 1.0
	var aim := dvec.angle()
	var err := absf(Util.ang_diff(ship.rotation, aim))
	var closing := ship.velocity.dot(dvec) / dist
	var rev := maxf(_least(ship, 40.0), ship.f_brake)
	var stop := closing * closing / (2.0 * rev) + maxf(closing, 0.0) * ship.f_brake_lag
	var left := p.distance_to(to) - arrive
	# Step 5: thrust: full when lined up (within 0.6 rad), a little when
	# half turned (within 1.4 rad), none otherwise. On the last leg, brake
	# hard if we'd overshoot; once we've arrived, brake gently while still
	# closing, else coast.
	var fwd := 1.0 if err < 0.6 else (0.25 if err < 1.4 else 0.0)
	if waypoint == to:
		# Braking pushes against the motion (as avoid_rocks() does): a ship that slides tail first brakes with its main engine.
		var way := -1.0 if ship.velocity.dot(Vector2.from_angle(ship.rotation)) < 0.0 else 1.0
		if left < stop * 1.15 and closing > 50.0:
			fwd = -1.0 * way
		elif left < 0.0:
			fwd = -0.6 * way if closing > 30.0 else 0.0
	# Step 6: work the controls. Nose at the waypoint (or straight ahead
	# when we're on top of it); side thrusters cancel sideways drift when
	# lined up (within 0.5 rad).
	var lat := ship.velocity.dot(Util.starboard_of(ship.rotation))
	c.face_point = waypoint if dist > 60.0 else p + Vector2.from_angle(ship.rotation) * 400.0
	c.forward = fwd
	c.strafe = clampf(lat / 120.0, -1.0, 1.0) if err < 0.5 else 0.0
	# On the last leg a ship of the line cannot stop on the spot, so it flies by
	# the speed it should have instead (see _guide_line).
	if ship.f_brake_lag > 0.0 and waypoint == to:
		last_fwd_tick = world.tick_count
		_guide_line(ship, dvec, dist, left, rev)
	elif ship.f_brake_lag > 0.0:
		last_fwd_tick = world.tick_count
		last_fwd_why = 6 if err >= 1.4 else 7
	# Step 7: boost on long straight runs in the open (more than 3,500 to
	# go, nose within 0.2 rad, energy over half full).
	var in_jungle := not open_p
	# One question of the limits for both: the key wants the same, only with more to go.
	var by_itself := err < 0.2 and boost_room(ship, left, in_jungle, 2000.0)
	c.boost = by_itself and left > 3500.0
	# Jungle paths are narrow: keep it slow enough to make the turns
	# (playtest: every rock death was a damaged ship racing home). The
	# speed limit is 55% of top speed plus 15% times skill (about 62% to
	# 69% for our pilots).
	# A ship sliding tail first is never asked for reverse here or at a corner: the reverse thrusters would drive it on.
	if in_jungle and not tail_first(ship) and ship.velocity.length() > allowed(ship, 0.55 + 0.15 * brain.skill):
		c.forward = minf(c.forward, 0.0 if err < 0.4 else -0.4)
	# Step 8: slow down before a sharp corner of the route, the entry into
	# the jungle (a gate) or the corner that leads out through a gate. A ship
	# coming down a lane at boost speed (about 1,000 units a second) cannot
	# turn through a gate: its turning circle is 300 units wide, so it swings
	# wide of the gate and rams the wall beside it (playtest: the first
	# jungler crashed at the same notch next to a gate 13 s after launch,
	# every match). The way out is the same corner the other way round: the
	# gate's inside dot is only about 200 units short of its narrowest part,
	# and the route turns there (45 degrees on median) from the winding
	# jungle path onto the gate's straight link, so a ship that takes it fast
	# is still turning at the gate and scrapes the rocks beside it. The
	# corner speed is 28-45% of top speed (at most 38% within 1,000 units of
	# the gate), and braking starts early enough (counting on 80% of the
	# braking power, and on the time a ship of the line's engines need to swing
	# round).
	if use_route and brain.path_i < brain.path.size() - 1:
		var after: Vector2 = brain.path[brain.path_i + 1]
		var v_in := (waypoint - p).normalized()
		var v_out := (after - waypoint).normalized()
		var turn := acos(clampf(v_in.dot(v_out), -1.0, 1.0))
		var open_after := world.map.in_open_lane(after)
		var open_wp := world.map.in_open_lane(waypoint)
		var to_jungle := not open_after and open_wp
		# Leaving the jungle through a gate: the next waypoint is the gate's inside
		# dot, the one after it is on the open lane, and the ship is in the jungle.
		var to_lane := open_after and not open_wp and not open_p
		# How far along the route is the first waypoint inside the jungle (the
		# far side of a gate)? Within 1,000 of it, fly the gate approach slowly.
		var gate_d := INF
		if open_p:
			var acc := dist
			for k in range(brain.path_i, brain.path.size()):
				if k > brain.path_i:
					acc += brain.path[k - 1].distance_to(brain.path[k])
				# A gate 1,000 or more away changes nothing below, and `acc` only grows: stop before asking the map.
				if acc >= 1000.0:
					break
				if not world.map.in_open_lane(brain.path[k]):
					gate_d = acc
					break
		var v_cap := INF
		if turn > 0.7 or to_jungle or to_lane:
			v_cap = maxf(120.0, allowed(ship, 0.28 if (turn > 1.2 or to_jungle or to_lane) else 0.45))
			# A ship of the line rounds a plain corner at the speed whose turning
			# circle fits it (the gate cases above keep their own cap).
			if _line_rules(ship) and not (to_jungle or to_lane):
				v_cap = line_corner_cap(ship, dist, (after - waypoint).length())
		if gate_d < 1000.0:
			v_cap = minf(v_cap, allowed(ship, 0.38))
		var v_now := ship.velocity.length()
		if v_now > v_cap:
			# Distance to the point where the cap applies: the corner (turn) or
			# 800 before the gate's far side.
			var cap_d := dist if (turn > 0.7 or to_jungle or to_lane) else maxf(0.0, gate_d - 800.0)
			var need := (v_now * v_now - v_cap * v_cap) / (2.0 * rev * 0.8) + v_now * ship.f_brake_lag
			if cap_d < need + 120.0 or gate_d < 800.0:
				if not tail_first(ship):
					c.forward = minf(c.forward, -0.8 if v_now > v_cap * 1.3 else 0.0)
				c.boost = false
				by_itself = false
	# Step 9: steer around mothership hulls and rocks just ahead.
	avoid_rocks(ship, may_replan)
	# Step 9b: a ship of the line on a long trip does not run far ahead of the
	# slower ships of its group.
	if _line_rules(ship):
		if p.distance_to(to) > LINE_GROUP_LONG:
			_hold_for_group(ship, p)
		else:
			_group_cap = INF
	# Step 10: the siege_fix:full feature holds a siege ship back that runs far
	# ahead of its fleet, so the slow capital ships arrive together
	# (SiegeFixFeature.throttle). Nothing happens unless that feature is on.
	if FeatureRegistry.active_for(world, ship.team, "siege_fix"):
		(world.features["siege_fix"] as SiegeFixFeature).throttle(ship)
	# Last, after every write of `forward` here: the permission holds until the next steering decision, 15 ticks at most.
	c.auto_ok = 15 if by_itself else 0


## Fly a ship of the line along the last leg of its route to the point `dvec`
## away (`dist` away, with `left` world units to go before the arrival circle,
## and `rev` the braking power). Such a ship carries its drift through a turn
## and needs a moment to swing its engines round to brake, so pointing the nose
## at the goal and thrusting would make it circle the goal. Instead it works
## out the velocity it should have (the fastest speed it can still stop from,
## plus LINE_CREEP, toward the goal) and the error between that and its
## velocity. Too fast for the stop: nose along the
## motion, brake. Otherwise: nose along the error, thrust when the nose is
## within 0.6 radians of it and the error runs ahead of the nose; cruising at top speed, also whenever
## the nose is within CRUISE_CONE of the goal and the ship is below CRUISE_PUSH_SPEED. This sets the
## controls' face point and forward; sideways drift is left to the flight assist,
## and while the ship brakes to the strafe the caller has set (ShipLineFlight.fly()).
func _guide_line(ship: Ship, dvec: Vector2, dist: float, left: float, rev: float) -> void:
	var c := ship.controls
	var p := ship.global_position
	var lag := ship.f_brake_lag
	var u := dvec / dist
	# Step 1: the speed it should have toward the goal.
	var vt := 0.0
	if left > 0.0:
		vt = minf(ship.f_max, rev * (-lag + sqrt(lag * lag + 2.0 * left / (1.15 * rev))) + LINE_CREEP)
	var err_v := u * vt - ship.velocity
	var emag := err_v.length()
	var f := Vector2.from_angle(ship.rotation)
	var sp := ship.velocity.length()
	# Step 2: too fast for the stop: keep the nose along the motion and brake
	# (the reverse thrusters at once, the engines as they come round).
	if ship.velocity.dot(u) > vt * 1.05 + 5.0 or (left <= 0.0 and sp > 15.0):
		if sp > 20.0:
			c.face_point = p + ship.velocity / sp * 400.0
		c.forward = -1.0 if ship.velocity.dot(f) > 4.0 else 0.0
		last_fwd_why = 1
		return
	# Step 3: otherwise point the nose along the velocity error and push when
	# the error is ahead of the nose.
	if emag > 25.0:
		c.face_point = p + err_v / emag * 400.0
	var along := err_v.dot(f)
	var off := absf(Util.ang_diff(ship.rotation, err_v.angle())) if emag > 25.0 else 0.0
	c.forward = clampf(along / 50.0, 0.2, 1.0) if (along > 8.0 and off < 0.6) else 0.0
	# Step 4: cruising (the wanted speed is top speed, so no stop is near): push while the nose is
	# within CRUISE_CONE of the goal and the ship is below CRUISE_PUSH_SPEED of top speed, so a nose
	# that swings after a small velocity error does not leave the engines off.
	if c.forward == 0.0 and vt >= ship.f_max and sp < ship.f_max * CRUISE_PUSH_SPEED and absf(Util.ang_diff(ship.rotation, u.angle())) < CRUISE_CONE:
		c.forward = 1.0
	last_fwd_why = 5 if c.forward > 0.0 else (2 if emag <= 25.0 else (3 if along > 0.0 else 4))

## Slide along a mothership hull instead of flying into it. A mothership is
## a solid wall to a ship, and once it has moved up into a lane (after
## 20:00) it lies right across the lane line. The route and avoid_rocks()
## know only rocks, and avoid_rocks() does nothing under 60 units a second,
## so ships (frigates and capitals above all, they turn slowly) flew into
## the hull and stayed pressed against it. A ship that is about to run into
## a mothership hull, its own or the enemy's, now turns to slide along it,
## toward the side it wants to go, a little outward. Not when the goal
## itself is within 600 of the hull (docking, defending, attacking it).
## It changes the controls' face point, forward and strafe; avoid_rocks()
## calls it first. Speed: it runs for every ship on every tick, and a ship is
## almost never near a hull, so a hull that is clearly too far away is
## skipped by a cheap distance check before the exact hull distance is worked
## out, and the direction we want to go is worked out only once a hull is
## near (the answers are the same). `speed` is the ship's speed when the caller
## has it already (below 0 = work it out here).
func avoid_hulls(ship: Ship, speed := -1.0) -> void:
	var brain := ai
	var c := ship.controls
	var p := ship.global_position
	if speed < 0.0:
		speed = ship.velocity.length()
	# How near the hull has to be to matter: our size, 140, and how far we
	# will travel while we turn (slower turners look further ahead).
	var trig := ship.radius + 140.0 + speed * clampf(1.2 / maxf(ship.f_turn, 0.3), 0.3, 3.0)
	# The way we want to go (unit vector). It is worked out when the first
	# hull near enough to matter is found, not before: this function changes
	# nothing until then, so the order of the work does not change the result.
	var want := Vector2.ZERO
	var have_want := false
	for ms: Mothership in brain.world.motherships:
		if ms == null or not ms.alive:
			continue
		# Cheap early out with the same answer as the hull_dist test below:
		# the hull surface is never nearer than (distance to the centre -
		# half_len - beam / 2), so a ship farther out than that plus `trig`
		# is not near.
		var far := ms.half_len + ms.beam * 0.5 + trig + 1.0
		if p.distance_squared_to(ms.global_position) > far * far:
			continue
		if ms.hull_dist(p) > trig or ms.hull_dist(brain.goal) < 600.0:
			continue
		if not have_want:
			want = c.face_point - p
			if want.length() < 1.0:
				return
			want = want.normalized()
			have_want = true
		var kf := ms.keel_arrow()
		var a := ms.global_position + kf
		var b := ms.global_position - kf
		# `n` points from the hull's keel (its centre line) to us. A ship
		# heading within about 75 degrees of straight away from it is fine.
		var n := (p - Util.closest_on_segment(p, a, b)).normalized()
		if want.dot(n) >= 0.25:
			continue
		# Slide along the hull the way we want to go, a little outward.
		var tang := Vector2(-n.y, n.x)
		if tang.dot(want) < 0.0:
			tang = -tang
		var dir := (tang + n * 0.5).normalized()
		c.face_point = p + dir * 400.0
		c.forward = maxf(c.forward, 0.6)
		c.strafe = clampf(Util.port_of(ship.rotation).dot(dir) * 1.5, -1.0, 1.0)
		return


## Nudge the nose away from mothership hulls (avoid_hulls()) and from rocks
## just ahead. It runs about once a tick; the rock search itself runs on
## every 5th call (about 12 times a second; it's the costliest part of
## steering), and the push it finds is reused in between. `may_replan` says
## whether a ship of the line that cannot stop short of a rock may go back along
## its trail and plan again: only travel() passes true, because the backing off
## makes a ship in a fight drop its fight, so the other callers (the fight code's
## dogfight steering and the wingmen's flying) keep the default, false. A big
## ship holding station in a fight, and a strike craft's two trips round a rock
## to a hidden target, fly through travel() with its own `may_replan` false, so
## none of them starts a replan in a fight.
func avoid_rocks(ship: Ship, may_replan := false) -> void:
	var brain := ai
	var c := ship.controls
	var v := ship.velocity
	var speed := v.length()
	avoid_hulls(ship, speed)
	# Step 1: nearly stopped (under 60 units a second): nothing to dodge.
	if speed < 60.0:
		return
	# Step 2: every 5th call, look at the spot we'll reach in 0.6 seconds.
	# Each rock overlapping it (rock radius + our radius + 30) pushes that
	# spot away from the rock's centre, harder the deeper the overlap.
	_rock_t -= 1
	if _rock_t <= 0:
		_rock_t = 5
		# A ship of the line, which needs a long way to stop, looks as far ahead as
		# its stop (at most LINE_LOOK_MAX), when that is farther.
		var look := ship.global_position + v * 0.6
		if _line_rules(ship):
			var reach := minf(line_stop_distance(ship), LINE_LOOK_MAX)
			if reach > speed * 0.6:
				look = ship.global_position + v.normalized() * reach
		var push := Vector2.ZERO
		# A drift keeps the old velocity, so a drifting ship looks at three spots, the nearest in time first, and takes the push of
		# the first that touches a rock only (added up, the pushes of several can cancel or point into the rock); every other ship
		# looks at one.
		for k in (3 if c.drift else 1):
			var spot := look
			if c.drift and k != 1:
				spot = ship.global_position + v * (DRIFT_LOOK_NEAR if k == 0 else DRIFT_LOOK_FAR)
			var touched := false
			# In open space no rock can reach that spot: skip the search (the
			# push would stay zero anyway; AsteroidField.clear_at()).
			if not brain.world.asteroids.clear_at(spot, ship.radius + 30.0):
				brain.world.asteroids.nearby(spot, ship.radius + 260.0, _rocks)
				for i in _rocks:
					var rc := brain.world.asteroids.pos[i]
					var rr := brain.world.asteroids.rad[i] + ship.radius + 30.0
					var d := spot.distance_to(rc)
					if d < rr and d > 0.01:
						push += (spot - rc) / d * (rr - d)
						touched = true
			if touched:
				break
		_rock_push = push
		# A ship of the line heading into a rock that it cannot stop short of
		# (its stop is longer than the way to the rock) goes back along its
		# trail and plans again, at most once in LINE_REPLAN_GAP seconds.
		if may_replan and _line_rules(ship) and push.length() > 1.0 and v.normalized().dot(-push.normalized()) > 0.6:
			var here := ship.global_position
			var hit := brain.world.asteroids.segment_hit(here, look, ship.radius)
			if not hit.is_empty() and line_stop_distance(ship) > float(hit["t"]) * here.distance_to(look) and brain.world.time - _line_replan_at >= LINE_REPLAN_GAP:
				_line_replan_at = brain.world.time
				stall(ship, brain.goal, false)
	# Step 3: turn the nose toward the push and slide that way; brake if
	# we're flying mostly straight at the rock.
	var push := _rock_push
	if push.length() > 1.0:
		var s := push.normalized()
		c.face_point = ship.global_position + (c.face_point - ship.global_position).normalized() * 300.0 + s * 400.0
		var port := Util.port_of(ship.rotation)
		c.strafe = clampf(c.strafe + port.dot(s) * 1.5, -1.0, 1.0)
		if ship.velocity.normalized().dot(-s) > 0.6:
			if ship.velocity.dot(Vector2.from_angle(ship.rotation)) < 0.0:
				# Moving tail-first into the rock: brake with the main engine;
				# the reverse thrusters would push us on toward the rock.
				c.forward = maxf(c.forward, 0.3)
			else:
				c.forward = minf(c.forward, -0.3)


## Is the ship moving tail first? Then reverse thrust speeds it up and the main engine is its brake. A speed limit that
## asked for reverse anyway drove a ship off the map at full reverse speed for minutes, and every new way back it
## planned from out there cost seconds (FREEZE1).
static func tail_first(ship: Ship) -> bool:
	return ship.velocity.dot(Vector2.from_angle(ship.rotation)) < 0.0


## The share `share` of a top speed that a computer pilot allows itself near a jungle gate or on the
## way to a bay: of the ship's ordinary top speed, never of the lane road's (Ship.slip).
static func allowed(ship: Ship, share: float) -> float:
	return (ship.f_max_plain if ship.slip else ship.f_max) * share


## Do the ship-of-the-line rules (rock look-ahead and replan, corner speed,
## group pace) apply to `ship`? Yes for a ship of the line flown by a computer
## pilot; no for one flown by a yard crew of the Admiral's squadrons (a crew's
## brain flies as it always did), and no for any ship that is not of the line.
func _line_rules(ship: Ship) -> bool:
	return ship.f_line and not Squads.is_crew(ai.profile)


## How far (world units) the ship of the line would still fly if it braked now:
## its speed squared over twice its braking power, plus the distance flown
## while its engines swing round to push back (the same sum travel() makes for
## the last leg, here along the ship's own motion).
func line_stop_distance(ship: Ship) -> float:
	var sp := ship.velocity.length()
	return sp * sp / (2.0 * maxf(_least(ship, 40.0), ship.f_brake)) + sp * ship.f_brake_lag


## The least braking power or turn rate a plan assumes: `bare` for a ship without a crew; for a crewed ship,
## whose real numbers may be lower, only a guard against dividing by zero.
static func _least(ship: Ship, bare: float) -> float:
	return bare if ship.air_crew == null else 0.001


## How many seconds the ship of the line needs to turn a quarter of a circle (90 degrees) at the
## turn rate it keeps at speed: a quarter turn over the turn rate times what the speed bleeds off
## it (the same product line_corner_cap() and the route reach use). The captain's fight reads it to
## decide how early to start turning its side to the enemy.
func line_quarter_turn_s(ship: Ship) -> float:
	return (PI / 2.0) / maxf(_least(ship, 0.05), ship.f_turn * (1.0 - ship.f_bleed))


## The speed (world units per second) at which a ship of the line may take a
## corner of its route: the speed whose turning circle (speed over the turn
## rate it keeps at speed) fits the corner. The circle may take half of the
## shorter of the two legs at the corner (`leg_in`, from the ship to the corner,
## and `leg_out`, from the corner to the next point), at most LINE_CORNER_R_MAX,
## and the speed is never below LINE_CORNER_MIN nor above the ship's top speed.
## travel() uses it for a ship of the line instead of a share of top speed.
func line_corner_cap(ship: Ship, leg_in: float, leg_out: float) -> float:
	var r := minf(0.5 * minf(leg_in, leg_out), LINE_CORNER_R_MAX)
	return clampf(r * ship.f_turn * (1.0 - ship.f_bleed), LINE_CORNER_MIN, ship.f_max)


## A ship of the line on a long trip stops thrusting when it runs ahead of
## slower ships of its own team that are heading the same way, so that the
## group arrives together. About 4 times a second (LINE_GROUP_EVERY) it looks
## at the ships of its team within LINE_GROUP_R that are moving within 45
## degrees of its own course (not the Admiral's crews: they go where the Admiral
## sends them, not with the pilots' group), takes the slowest top speed among them and itself,
## and sets the limit to LINE_GROUP_FACTOR times that (no limit when it is
## alone, or within LINE_GROUP_FREE of the enemy mothership's hull). Between
## looks it keeps the last answer: a ship that is over the limit and ahead of
## the middle of the others gets no forward thrust. The slowest ship's limit is
## LINE_GROUP_FACTOR times its own top speed, so it is held only when it boosts
## past that (and is ahead of the others); at its normal top speed it never is.
## `p` is the ship's position. It only reads the ships.
func _hold_for_group(ship: Ship, p: Vector2) -> void:
	var world := ai.world
	_group_t -= 1
	if _group_t <= 0:
		_group_t = LINE_GROUP_EVERY
		_group_cap = INF
		var ems := world.mothership(1 - ship.team)
		var near_enemy := ems != null and ems.alive and world.teams[ship.team].known_ems_hull_dist(p) < LINE_GROUP_FREE
		var v := ship.velocity
		var sp := v.length()
		if not near_enemy and sp > LINE_GROUP_MOVING:
			var slowest := ship.f_max
			var sum := Vector2.ZERO
			var n := 0
			for u: Unit in world.ship_hash.query(p, LINE_GROUP_R, _group_scratch):
				var o := u as Ship
				if o == null or o == ship or o.team != ship.team or not o.alive or not o.f_line or Squads.is_crew(o.profile):
					continue
				var ov := o.velocity
				var osp := ov.length()
				if osp <= LINE_GROUP_MOVING or v.dot(ov) < 0.70710678 * sp * osp:
					continue
				slowest = minf(slowest, o.f_max)
				sum += o.global_position
				n += 1
			if n > 0:
				_group_cap = LINE_GROUP_FACTOR * slowest
				_group_centre = sum / float(n)
	if _group_cap == INF:
		return
	var vel := ship.velocity
	if vel.length() > _group_cap and (_group_centre - p).dot(vel) < 0.0:
		ship.controls.forward = minf(ship.controls.forward, 0.0)

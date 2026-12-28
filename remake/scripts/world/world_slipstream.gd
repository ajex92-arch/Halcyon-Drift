class_name WorldSlipstream
extends Node2D
## WHAT THIS IS: the "Lane Slipstream" part of the world (feature A1 of the
## pacing_downtime fork). A pilot ship that is far BEHIND its own team's
## front line on a lane flies much faster along that lane, so the long
## trip back to the fight after every launch is shorter. It also draws a
## faint glowing road on each lane from the base to where the speed ends.
##
## HOW IT WORKS: SlipstreamFeature makes one of these when the match starts
## and asks World to call tick() every game tick. Every 0.25 s evaluate()
## does this:
##   1. For each team and lane it finds the FRONT: how far along the lane
##      (arc length "s", measured from that team's own mothership) the
##      team's furthest live minion has got, or its furthest live finished
##      lane turret plus 1,500. The lane lines are made once, from where the
##      motherships start, and do not move with a mothership.
##   2. For each pilot ship it asks "is it slipping?". Yes when ALL are true:
##      it is within the lane's half width plus 700 of a lane line and in open
##      space (never in the jungle); on that lane it is on the ROAD, which runs
##      from the mothership to 1,500 short of the front and never past the
##      lane's middle; it has neither taken nor dealt damage for 4 s; no enemy
##      pilot ship that its team can see is within 2,500; and (for computer
##      pilots) it is not on a jungle job. A wingman or a crew ship also needs a
##      place that lets it (_place_lets) or a leader that slips; holding a place does not.
##      A slipping ship has Ship.slip = true.
##   3. ShipStats calls apply() when it works out the ship's numbers: top
##      speed becomes twice the normal one but at most 1,000 (1,100 behind a
##      slipping leader; variant "on")
##      or exactly 1,100 for every hull (variant "flat"), the engine push is
##      raised so the ship really gets there (80% of the new top speed per
##      second) and boost is switched off.
## Every game tick (not only every 0.25 s) tick() also checks the ships that
## are slipping: a hit taken or dealt ends the slipstream at once (the
## ship's normal soft speed cap then bleeds the extra speed away in about a
## second). It adds up the pilot-seconds spent slipping, by hull size, into
## Game.usage ("slip_seconds", "slip_seconds_small", ... "_capital").
##
## WHO USES IT: SlipstreamFeature (scripts/features/slipstream.gd) makes it
## and hooks tick() into World.tick_hooks. ShipStats calls the static
## apply(). ShipStatus shows the LANE SPEED tag from Ship.slip.
##
## Words used here: the "front" of a lane is the furthest point along it
## that a team's minions or turrets hold; "arc length" is the distance
## walked along a lane line from its start (Util.project_on_polyline).

## Seconds between two evaluations of who is slipping.
const EVAL_EVERY := 0.25
## A ship must be at least this far (world units along the lane) behind the
## front to slip.
const BEHIND_FRONT := 1500.0
## A ship slips only within the lane's half width plus this much (world units)
## of the lane line, so the wider mid lane reaches further (see ship_reach).
const REACH_PAST_HALF := 700.0
## The road never runs further than this share of the lane's length from the
## team's own mothership: it stops at the lane's middle.
const ROAD_MAX_FRAC := 0.5
## A finished turret holds the front this much (world units) further up the
## lane than its own spot.
const TURRET_BONUS := 1500.0
## Seconds without taking or dealing damage that a ship needs before it can
## start slipping.
const QUIET_TIME := 4.0
## A visible enemy pilot ship closer than this (world units) stops the
## slipstream.
const ENEMY_BLOCK := 2500.0
## Minions count for the front only when they are within the lane's half width
## plus this much (world units) of the lane line (see minion_reach).
const MINION_PAST_HALF := 1600.0
## Variant "on": the slipping top speed is this multiple of the normal one.
const SPEED_MULT := 2.0
## Variant "on": the slipping top speed never goes above this (world units
## per second).
const SPEED_CAP := 1000.0
## Behind a slipping leader a follower's top speed goes up to this instead of SPEED_CAP
## (still at most SPEED_MULT times its own), so that it can close up.
const FOLLOW_CAP := 1100.0
## A crew ship that goes with no slipping ship starts to slip only with its place this far off ...
const FAR_ON := 3000.0
## ... and goes on until the place is this near again, so that it does not switch on and off.
const FAR_OFF := 2500.0
## A bought squadron's travel modes (idle: to its rally): with its slipping guide, or to a far place.
const TRAVEL_MODES := ["move", "defend", "push", "retreat", "idle"]
## The most leaders walked from a follower to one that slips by itself.
const CHAIN_STEPS := 4
## Variant "flat": the slipping top speed of every hull (world units per
## second).
const FLAT_SPEED := 1100.0
## While slipping the engine push is at least this share of the new top
## speed, per second (0.8 means it can reach top speed in 1.25 s).
const ACCEL_SHARE := 0.8
## A big ship has "arrived" when it is this close (world units) to the goal
## its brain flies to.
const ARRIVE_RADIUS := 2500.0
## The chevron at a road's end: how far its arms reach back, in pixels on the screen.
const MARK_BACK_PX := 16.0
## How far each arm of that chevron reaches to the side, in pixels on the screen.
const MARK_SIDE_PX := 12.0
## The width of the chevron's line, in pixels on the screen.
const MARK_WIDTH_PX := 4.0
## The pale blue that is mixed into a road's glow.
const BAND_COLOR := Color(0.55, 0.9, 1.0)
## How much of it is mixed in (the rest is the team's colour).
const BAND_MIX := 0.2
## How strong the wide band of the glow is (alpha).
const WIDE_ALPHA := 0.12
## How strong the narrow band is (alpha).
const NARROW_ALPHA := 0.26
## How strong the two chevrons are (alpha).
const MARK_ALPHA := 0.8
## How far behind the road's end the second chevron stands, in pixels on the screen.
const MARK_GAP_PX := 9.0

## The running match.
var world: World
## True for the "flat" variant (every hull slips at the same speed).
var flat := false
## True for the "probe" value: nobody slips, only the arrival times of big
## ships are measured (so the same measure can be taken on the normal game).
var probe := false
## The camera zoom the roads were last drawn at.
var _drawn_zoom := 0.0
## The big ships whose arrival has already been measured: Ship -> true.
var _arrived := {}
## Seconds until the next evaluation.
var _eval_t := 0.0
## Lane lines as each team walks them: team -> lane id -> points. Made once.
var _lines: Array = [{}, {}]
## The furthest the road may run on each of those lines (arc length), made once.
var _middle: Array = [{}, {}]
## The front of each team's lane: team -> lane id -> arc length (world
## units), or -1 when the team holds nothing on that lane.
var fronts: Array = [{}, {}]
## The ships slipping right now.
var slipping: Array[Ship] = []
## Match time (seconds) at which each slipping ship started, in the order of `slipping` (the same index).
var _since := PackedFloat64Array()
## The damage total of each slipping ship's pilot when it started (PilotProfile.damage_done), in the order of
## `slipping`. A rise means the ship dealt damage.
var _dealt_at_start := PackedFloat64Array()
## Pilot-seconds slipping that are not yet counted in Game.usage, by hull
## size name ("small" ... "capital").
var _pending := {"small": 0.0, "medium": 0.0, "large": 0.0, "capital": 0.0}


## Remember the world and the variant value ("flat" and "probe" flags), make
## the lane lines and draw under the units. SlipstreamFeature calls this
## once.
func setup(w: World, is_flat: bool, is_probe: bool) -> void:
	world = w
	flat = is_flat
	probe = is_probe
	z_index = -3
	for t in 2:
		for lane: String in MapLayout.LANE_ORDER:
			_lines[t][lane] = MapLayout.lane_points(lane, t)
			_middle[t][lane] = Util.polyline_length(_lines[t][lane]) * ROAD_MAX_FRAC
			fronts[t][lane] = -1.0


## The tick hook (World.tick_hooks): end the slipstream of any ship that was
## hit or fired, count the slipping time, and every EVAL_EVERY seconds work
## out who slips (evaluate()). `dt` is the tick length in seconds.
func tick(dt: float) -> void:
	# Step 1: ships already slipping: stop at once on a hit taken or dealt.
	if not slipping.is_empty():
		# How many stay on the road, by hull size.
		var stay := PackedInt32Array()
		stay.resize(Tech.TIERS.size())
		# Backwards by index, so a ship can leave the list while it is walked: no copy of the list in a tick.
		var i := slipping.size() - 1
		while i >= 0:
			var s: Variant = slipping[i]
			if not is_instance_valid(s):
				# A ship that is gone leaves by index: a typed function cannot be handed a freed object.
				_drop(i)
			elif not s.alive or s.last_damage_time >= _since[i] or s.profile.damage_done > _dealt_at_start[i] + 0.001:
				_stop(s)
			else:
				stay[s.size_class] += 1
			i -= 1
		# Step 2: count the pilot-seconds that are left, by hull size.
		_count_time(dt, stay)
	# Step 3: the 0.25 s evaluation.
	_eval_t -= dt
	if _eval_t <= 0.0:
		_eval_t = EVAL_EVERY
		evaluate()


## Work out the fronts, then switch each pilot ship's slipstream on or off
## (see HOW IT WORKS, steps 1 and 2).
func evaluate() -> void:
	_measure_arrivals()
	if probe:
		return
	_update_fronts()
	_decide()
	queue_redraw()


## One evaluation: every ship is asked before any flag changes; then the flags, then changed tops.
func _decide() -> void:
	var seen := {}
	var on := {}
	for s: Ship in world.ships:
		if s.alive and s.profile != null and _qualifies(s, seen):
			on[s] = true
	for s: Ship in world.ships:
		if s.alive and s.profile != null and s.slip != on.has(s):
			if s.slip:
				_stop(s)
			else:
				_start(s)
	for s: Ship in world.ships:
		if s.alive and s.slip and not flat and s.emp_t <= 0.0:
			# The leader is asked only where the two limits differ for this ship.
			var top := s.f_max_plain * SPEED_MULT
			if top > SPEED_CAP:
				top = minf(_cap(s), top)
			if not is_equal_approx(s.f_max, top):
				s.recompute_stats()


## Measure how long big ships (frigates and capital ships flown by the AI)
## take from launch to arrive (within ARRIVE_RADIUS of the goal their brain
## flies to, in lane state). Each trip is added once to Game.usage:
## "big_arrivals" (how many), "big_arrival_s_sum" (seconds added up) and
## "big_arrival_s_sq" (squared seconds added up), so the mean is sum / n and
## the spread (standard deviation) is sqrt(sq / n - mean^2). It is the
## "big-ship arrival spread" the A1b report needs; it only reads the game,
## never changes it.
func _measure_arrivals() -> void:
	# Step 1: forget ships that are gone.
	for key in _arrived.keys():
		if not is_instance_valid(key) or not (key as Ship).alive:
			_arrived.erase(key)
	# Step 2: each big AI ship that has not arrived yet.
	for s: Ship in world.ships:
		if not s.alive or s.size_class < Rules.SIZE_LARGE or _arrived.has(s):
			continue
		var brain := Deputy.pilot_of(s)
		if brain == null:
			continue
		var trip := world.time - s.launched_at
		if brain.state == "lane" and trip > 1.0 and s.global_position.distance_to(brain.goal) < ARRIVE_RADIUS:
			_arrived[s] = true
			Game.count_usage("big_arrivals")
			Game.count_usage("big_arrival_s_sum", int(round(trip)))
			Game.count_usage("big_arrival_s_sq", int(round(trip * trip)))


## Recompute fronts[team][lane] from the live minions and finished turrets.
func _update_fronts() -> void:
	# Step 1: start from "nothing held".
	for t in 2:
		for lane: String in MapLayout.LANE_ORDER:
			fronts[t][lane] = -1.0
	# Step 2: each live minion near its lane line pushes its team's front on.
	for m in world.minions:
		if not m.alive or m.team > 1 or not _lines[m.team].has(m.lane):
			continue
		var pr := Util.project_on_polyline(m.global_position, _lines[m.team][m.lane])
		if float(pr["dist"]) < minion_reach(m.lane) and float(pr["s"]) > float(fronts[m.team][m.lane]):
			fronts[m.team][m.lane] = float(pr["s"])
	# Step 3: each live finished LANE turret holds the front 1,500 further on (a
	# turret on a jungle node does not).
	for tu in world.turrets:
		if not tu.alive or not tu.is_built() or tu.team > 1 or tu.node == null or not _lines[tu.team].has(tu.node.lane):
			continue
		if not MapLayout.is_lane_site_kind(tu.node.node_kind):
			continue
		var pr2 := Util.project_on_polyline(tu.global_position, _lines[tu.team][tu.node.lane])
		var s_turret := float(pr2["s"]) + TURRET_BONUS
		if s_turret > float(fronts[tu.team][tu.node.lane]):
			fronts[tu.team][tu.node.lane] = s_turret


## How far from the lane line a ship may be and still slip on `lane`.
func ship_reach(lane: String) -> float:
	return float(MapLayout.LANES[lane]["half"]) + REACH_PAST_HALF


## How far from the lane line a minion may be and still push the front of `lane`.
func minion_reach(lane: String) -> float:
	return float(MapLayout.LANES[lane]["half"]) + MINION_PAST_HALF


## Where team `t`'s road on `lane` ends, as an arc length from its own
## mothership: BEHIND_FRONT short of the front, and never past the lane's
## middle. 0 or less means there is no road (-1 when the front is short of
## BEHIND_FRONT).
func road_end(t: int, lane: String) -> float:
	var front := float(fronts[t][lane])
	if front < BEHIND_FRONT:
		return -1.0
	return minf(front - BEHIND_FRONT, float(_middle[t][lane]))


## The line of team `t`'s road on `lane`, from its own mothership to where the
## speed ends, through the lane's own points. Empty when the lane has no road.
func road_points(t: int, lane: String) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var stop := road_end(t, lane)
	if stop <= 0.0:
		return pts
	# The lane's own points short of the stop (so the glow keeps the bends), then the stop.
	var line: PackedVector2Array = _lines[t][lane]
	var walked := 0.0
	for i in line.size():
		if i > 0:
			walked += line[i - 1].distance_to(line[i])
		if walked >= stop:
			break
		pts.append(line[i])
	pts.append(Util.polyline_at(line, stop))
	return pts


## The roads to draw, as [team, lane, points]: both teams' for a spectator, a
## player's own team's only.
func drawn_roads() -> Array:
	var roads: Array = []
	for t in 2:
		if world.viewer_team >= 0 and world.viewer_team != t:
			continue
		for lane: String in MapLayout.LANE_ORDER:
			var pts := road_points(t, lane)
			if pts.size() >= 2:
				roads.append([t, lane, pts])
	return roads


## The chevron at a road's end `tip`, its arms reaching towards `back`, in world
## units at camera zoom `zoom`, so that it keeps its size on the screen.
func mark_points(tip: Vector2, back: Vector2, zoom: float) -> PackedVector2Array:
	var side := back.orthogonal() * (MARK_SIDE_PX / zoom)
	var rear := tip + back * (MARK_BACK_PX / zoom)
	return PackedVector2Array([rear + side, tip, rear - side])


## Draw again as soon as the camera's zoom has changed, so the chevron does not
## wait for the next evaluation.
func _process(_delta: float) -> void:
	if not is_equal_approx(get_canvas_transform().get_scale().x, _drawn_zoom):
		queue_redraw()


## Does ship `s` slip right now: by itself, or behind a chain of leaders ending in one that does (a
## circle has none)? `seen` keeps this evaluation's answers: Ship -> [by itself, its leader if not], and under a
## team's number the places of the enemy ships that team sees (_foes()).
func _qualifies(s: Ship, seen := {}) -> bool:
	var at := s
	for step in CHAIN_STEPS + 1:
		if at != null and not seen.has(at):
			var may := _open(at, seen)
			var own := may and _place_lets(at)
			seen[at] = [own, leader_of(at) if may and not own else null]
		if at == null or seen[at][0]:
			return at != null
		at = seen[at][1]
	return false


## Do the quiet, the place in the map and the enemies let ship `s` slip? (HOW IT WORKS, step 2.)
func _open(s: Ship, seen := {}) -> bool:
	var now := world.time
	# Step 1: quiet for 4 s: nothing hit it, it dealt no damage and it did not
	# hurt an enemy ship. The pilot's profile keeps the match time of the last
	# damage dealt and taken, so a dock and a new launch do not forget them.
	var p := s.profile
	if now - s.last_damage_time < QUIET_TIME or now - s.aggro_time < QUIET_TIME \
			or now - p.dealt_at < QUIET_TIME or now - p.taken_at < QUIET_TIME:
		return false
	# Step 2: computer pilots on a jungle job do not slip (their route leaves
	# the lane through narrow gates and they brake for them by top speed).
	var pilot := Deputy.pilot_of(s)
	if pilot != null and PilotGoals.in_jungle(pilot):
		return false
	# Step 3: open space only (never inside the jungle).
	if not world.map.in_open_lane(s.global_position):
		return false
	# Step 4: a lane within reach whose road runs at least as far as we are.
	var behind := false
	for lane: String in MapLayout.LANE_ORDER:
		var stop := road_end(s.team, lane)
		if stop <= 0.0:
			continue
		var pr := Util.project_on_polyline(s.global_position, _lines[s.team][lane])
		if float(pr["dist"]) <= ship_reach(lane) and float(pr["s"]) <= stop:
			behind = true
			break
	if not behind:
		return false
	# Step 5: no enemy pilot ship that we can see within 2,500. Only those near enough from left to right are
	# measured (the 1.0 is room for the rounding of the distance).
	var here := s.global_position
	var foes := _foes(s.team, seen)
	var i := foes.bsearch(Vector2(here.x - ENEMY_BLOCK - 1.0, -INF))
	while i < foes.size() and foes[i].x <= here.x + ENEMY_BLOCK + 1.0:
		if foes[i].distance_to(here) < ENEMY_BLOCK:
			return false
		i += 1
	return true


## The places of the enemy pilot ships that team `team` sees, sorted from left to right (a PackedVector2Array
## sorts by x first). Made on the first ask and kept in `seen` under the team's number, so once an evaluation.
func _foes(team: int, seen: Dictionary) -> PackedVector2Array:
	if not seen.has(team):
		var places := PackedVector2Array()
		for e: Ship in world.ships:
			if e.team != team and e.alive and e.visible_to(team):
				places.append(e.global_position)
		places.sort()
		seen[team] = places
	return seen[team]


## The ship that ship `s` goes with, or null (every pilot): a wingman's leader while it
## follows or covers, its ward while it guards; in a bought squadron the charge of an escort, and
## the guide of a squadron that travels and has not arrived. Only a living one still in the match.
static func leader_of(s: Ship) -> Ship:
	var ai := s.controller as WingmanAI
	if ai == null or s.profile == null or not s.profile.is_crew:
		return null
	var lead: Variant = null
	if ai is SquadronBrain:
		var squad := (ai as SquadronBrain).sq
		var e: Dictionary = squad.engine if squad != null else {}
		var mode := str(e.get("mode", ""))
		var guide := int(e.get("guide", -1))
		if mode == "escort":
			lead = ai.world.orders.unit_by_uid(int(e.get("charge", 0)))
		elif mode in TRAVEL_MODES and guide != s.uid and not bool(e.get("anchored", false)):
			lead = ai.world.by_uid.get(guide)
	elif ai.mode == "follow" or ai.mode == "cover":
		lead = ai.leader
	elif ai.mode == "guard":
		lead = ai.ward
	# A leader that has just docked or died stays a valid object until the frame ends.
	if not is_instance_valid(lead) or not (lead is Ship) or not lead.alive or ai.world.by_uid.get(lead.uid) != lead:
		return null
	return lead as Ship


## Does the place of ship `s` let it slip by itself, with no leader? A pilot has none. A crew ship
## does on a long way of its own: home (a retreat too), back to a far
## leader, or to the far place of a squadron that travels (its rally too). Guard, hold, stop, attack,
## an arrived rally, regroup and the stand-in brain hold a place: no.
func _place_lets(s: Ship) -> bool:
	if not s.profile.is_crew:
		return true
	var ai := s.controller as WingmanAI
	if ai == null:
		return false
	var mode := ai.mode
	if ai is SquadronBrain:
		var squad := (ai as SquadronBrain).sq
		mode = str(squad.engine.get("mode", "")) if squad != null else ""
	var place := Vector2.INF
	if mode == "home" or mode == "retreat":
		place = world.mothership(s.team).global_position
	elif ai is SquadronBrain:
		if mode in TRAVEL_MODES:
			var e: Dictionary = (ai as SquadronBrain).sq.engine
			# The guide's place is the plan's anchor: the brain's goal can still be the last order's.
			if mode != "idle" or not bool(e.get("anchored", false)):
				place = e.get("anchor", ai.goal) if int(e.get("guide", -1)) == s.uid else ai.goal
	elif (mode == "follow" or mode == "cover") and leader_of(s) != null:
		place = ai.goal
	return place != Vector2.INF and s.global_position.distance_to(place) >= (FAR_OFF if s.slip else FAR_ON)


## The top speed limit of variant "on": higher behind a slipping leader.
static func _cap(s: Ship) -> float:
	var lead := leader_of(s)
	return FOLLOW_CAP if lead != null and lead.slip else SPEED_CAP


## Switch the slipstream on for ship `s` and remember when and how much
## damage its pilot had dealt (so a later hit or shot can end it at once).
func _start(s: Ship) -> void:
	s.slip = true
	slipping.append(s)
	_since.append(world.time)
	_dealt_at_start.append(s.profile.damage_done)
	s.recompute_stats()


## Switch the slipstream off for ship `s`. Its stats are worked out again at
## once, so its controller never plans with the road's numbers; the soft speed
## cap then slows it down.
func _stop(s: Ship) -> void:
	var i := slipping.find(s)
	if i >= 0:
		_drop(i)
	if is_instance_valid(s):
		s.slip = false
		if s.alive:
			s.recompute_stats()


## Take entry `i` off the list of slipping ships, with what was noted when it started.
func _drop(i: int) -> void:
	slipping.remove_at(i)
	_since.remove_at(i)
	_dealt_at_start.remove_at(i)


## Add this tick (`dt`) to the pilot-seconds of each hull size: one addition for each of its `ships` still
## slipping (so the sum is the same to the last bit as when the list itself was walked), and count the whole
## seconds in the tick in which a size has one.
func _count_time(dt: float, ships: PackedInt32Array) -> void:
	var full := false
	for k in ships.size():
		if ships[k] == 0:
			continue
		var tier: String = Tech.TIERS[k]
		var sum := float(_pending[tier])
		for n in ships[k]:
			sum += dt
		_pending[tier] = sum
		full = full or sum >= 1.0
	if full:
		_flush_usage()


## Move whole seconds of slipping time from _pending into Game.usage:
## "slip_seconds" (all hulls) and "slip_seconds_<size>".
func _flush_usage() -> void:
	for tier: String in _pending:
		var whole := int(floor(float(_pending[tier])))
		if whole > 0:
			_pending[tier] = float(_pending[tier]) - float(whole)
			Game.count_usage("slip_seconds", whole)
			Game.count_usage("slip_seconds_" + tier, whole)


## Raise the numbers of slipping ship `ship` (ShipStats.recompute calls this
## at its very end, only while Ship.slip is true): the top speed, the engine
## push, and no boost. An EMP'd ship is left alone.
static func apply(ship: Ship) -> void:
	# The ordinary top speed, for the limits a computer pilot sets itself.
	ship.f_max_plain = ship.f_max
	if ship.emp_t > 0.0:
		return
	var is_flat := Game.variant("slipstream") == "flat"
	var top := FLAT_SPEED if is_flat else minf(_cap(ship), ship.f_max * SPEED_MULT)
	ship.f_max = top
	ship.f_accel = maxf(ship.f_accel, ACCEL_SHARE * top)
	# A ship of the line brakes with its main engines too, so its strongest braking
	# (Ship.f_brake, which the computer plans its stops with) is worked out again
	# from the raised push.
	if ship.f_line:
		ship.f_brake = ShipLineFlight.brake_accel(ship)
	ship.can_boost = false


## The colour of team `team`'s road: its own colour with a little of the pale blue.
static func glow_colour(team: int) -> Color:
	return Palette.team(team).lerp(BAND_COLOR, BAND_MIX)


## Draw the faint glowing road of each shown team's lanes, from the base to
## where the speed ends, with two chevrons there. A spectator sees both teams'
## roads, a player only their own.
func _draw() -> void:
	if world == null:
		return
	_drawn_zoom = get_canvas_transform().get_scale().x
	var zoom := maxf(_drawn_zoom, 0.001)
	for road: Array in drawn_roads():
		var pts: PackedVector2Array = road[2]
		var col := glow_colour(int(road[0]))
		draw_polyline(pts, Palette.with_alpha(col, WIDE_ALPHA), 280.0, true)
		draw_polyline(pts, Palette.with_alpha(col, NARROW_ALPHA), 90.0, true)
		# A double chevron across the road where it stops, the same size on the screen at any zoom.
		var tip := pts[pts.size() - 1]
		var back := (pts[pts.size() - 2] - tip).normalized()
		draw_polyline(mark_points(tip, back, zoom), Palette.with_alpha(col, MARK_ALPHA), MARK_WIDTH_PX / zoom, true)
		draw_polyline(mark_points(tip + back * (MARK_GAP_PX / zoom), back, zoom), Palette.with_alpha(col, MARK_ALPHA), MARK_WIDTH_PX / zoom, true)

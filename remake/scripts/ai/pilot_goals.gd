class_name PilotGoals
extends RefCounted
## WHAT THIS IS: the part of an AI pilot's brain (PilotAI) that decides
## WHERE to fly. Each think it sets the brain's `goal` for the current
## state and, on a lane or in the jungle, which target to go for.
##
## HOW IT WORKS:
##   - think_lane(): find our "station" on the lane (a spot just behind our
##     minion wave, spread sideways by seat), and move it for special jobs:
##     the admiral's rally waypoint, defending a turret, a siege, defending
##     the mothership, or a test's hold point. Never park under an enemy
##     turret that our minions aren't tanking, and never on top of one of our
##     own turrets. Then choose what to attack: the enemy mothership during
##     an assault, a structure to push, an enemy pilot to hunt, and, with
##     nothing else to do, an enemy minion near our wave's front minion to
##     farm (fly out to gun reach of it and shoot, last hits first).
##     A ship of the line (the captain) parks across the lane at a plain
##     station (post_across: PilotCombat turns its broadside up and down the
##     lane), and at a siege holds on one side of the enemy mothership by
##     seat, a turn about the mothership's centre that keeps its distance.
##   - the opening (opening_active(), opening_goal()): at the start of the
##     match the station is somewhere else. For the first
##     Rules.AI_OPENING_HOLD (10) seconds every AI pilot waits near its own
##     mothership, so a human player can get their bearings. Then it flies
##     to its lane's anchor (our own outer lane turret, the turret nearest the
##     middle of the lane) and holds a spot behind it, even before any minion
##     has launched. The opening ends when our first minion wave reaches that
##     anchor (or at Rules.AI_OPENING_MAX seconds), and the pilot goes back to
##     the normal station behind the wave. Junglers count as "mid" for this:
##     they hold the mid lane's anchor. The flex pilot holds the anchor of the
##     lane its rotation starts on, the top lane (see rotation_lane() and
##     FLEX_ROTATION_SHIFT), and keeps that one for the whole opening.
##   - think_jungle(): ships that fly the jungle (flies_jungle: strike craft, and corvettes on the new map) pick the nearest derelict camp (camps on
##     our half of the map first) and clear it. A jungler joins the opening
##     first and goes to its camp when the opening ends.
##   - think_home(): retreating, or going home to shop: fly to a repair bay
##     or to the mothership, and ask to dock when close to it.
##
## WHO USES IT: PilotAI._think() calls think_lane, think_jungle or
## think_home, depending on PilotAI.state. It asks PilotTargeting what to
## shoot and PilotSenses about turrets and allies, and reads the admiral's
## orders from TeamState (waypoint, siege, defend).
##
## Words used here:
##   lane     one of the three wide flight paths ("top", "mid", "bot") that
##            run from one mothership to the other. Each team walks a lane
##            from its own mothership's end, so "how far along the lane"
##            (`s`, in world units) is 0 at our end.
##   station  the spot on the lane where we park while waiting for fights.
##   siege    the admiral's order to attack the enemy mothership along one
##            lane: first "gather" at a staging point, then "assault".
##   tanking  our minions stand in an enemy turret's range, so it shoots
##            them instead of us.
##   farm     to fly out to an enemy minion near our wave's front minion and
##            shoot it, hoping for the last hit (the one that pays), instead
##            of waiting at the station for a target to come into range.
##   opening  the first minutes of a match, before our first minion wave
##            gets to our outer turret (see the list above).
##   anchor   our own outer lane turret site on a lane (kind "outer" in
##            MapLayout.lane_sites()): the spot the opening is held at.

## How far (world units) short of the point level with the anchor node on
## the lane our wave's front minion may still be and count as "arrived".
## (A little early, so the pilots there turn to escort the wave as it comes
## up instead of waiting for it to pass.)
const OPENING_ARRIVE := 300.0
## In the opening, how far (world units) from the anchor node's centre we
## stand, on our side of it, in the first row. It clears the node's area
## (radius 560) and the turret just outside it.
const OPENING_STAND_OFF := 800.0
## The gap (world units) between neighbouring pilots' spots, at the
## anchor and at the hold spot by the mothership.
const OPENING_SPACING := 350.0
## The place at the anchor (column = place % 3, row = place / 3) where the
## computer admiral's ship stands when it covers a lane in the opening: the
## first column, second row, behind the pilots. The five pilots' seats use
## places 0-2 (seat / 2), so it is nobody else's.
const OPENING_ADMIRAL_PLACE := 3
## In the first seconds, how far (world units) past the mothership's bow
## the nearest row of hold spots lies.
const OPENING_HOLD_OUT := 600.0
## When we fall back during the opening, how far (world units) we back off
## toward our side.
const OPENING_FALLBACK := 2200.0
## Moves where the flex pilot's lane rotation starts (since 2026-10-17 the
## rotation starts on a side lane). The lane is picked from
## MapLayout.LANE_ORDER (top, mid, bot) by (seat number + this + the number
## of 90-second periods so far) modulo 3. With 0 a flex pilot in seat 7
## would start on the middle lane; with 2 it starts on the top lane and goes
## on to the middle, then the bottom, then the top again, for the whole match.
## (The standard 5 seats have no flex pilot; tests and rule variants can add one.)
## Both teams use the same number, so the two flex pilots start on the same
## lane (top stays top when the map is mirrored left to right, so the two
## sides stay symmetric).
const FLEX_ROTATION_SHIFT := 2

## Which side of the lane station each of the 5 pilot seats parks on: 0 = on
## the lane's middle line, -1 and +1 = 450 world units to one side or the
## other. The two mid pilots (seats 1 and 4) take the two sides, the top
## (0) and bottom (2) pilots hold the middle line, so no two pilots of a lane
## stand on the same spot. Seats past the list (the computer admiral's seat
## when it takes the field, and test seats) use `(slot % 3) - 1`.
const STATION_SIDE := [0, -1, 0, 0, 1]
## How far (world units) from the defend point a strike craft, and a corvette or bigger, still answers the base alarm
## (the "defend the mothership" step of the lane goal). They are the standard values of the profile rows react_reach_small and react_reach_big, which
## the computer Admiral reads for its own bought squadrons (AdmiralReactions), so the pilots and the squadrons share one
## rule.
const DEFEND_REACH_SMALL := AdmiralProfileData.TABLE["react_reach_small"][0] / 1000.0
const DEFEND_REACH_BIG := AdmiralProfileData.TABLE["react_reach_big"][0] / 1000.0

## The pilot brain this part belongs to (we read its profile and timers,
## and set its goal, target, state and camp). It is reached through a weak
## link: see `_ai_ref`.
## Speed: every use of `ai` goes through the weak link (a small lookup), so each function below looks it up once into a local, `brain`, and uses that.
var ai: PilotAI:
	get:
		return _ai_ref.get_ref() as PilotAI

## A "weak" link to the brain. The brain holds this part with a normal
## (strong) link. If the part held the brain strongly too, each would keep
## the other alive forever and Godot could never free them (a memory leak).
## A weak link points at the brain without keeping it alive.
var _ai_ref: WeakRef
## The s of the last _scan_front() answer (-1 = no wave out).
var _front_s := -1.0
## The lane lines of _lane_line(), by "<lane>/<team>" (shared by every brain).
static var _lines := {}
## The direction across the lane (a unit vector) in which a ship of the line at its plain lane post
## points its nose, so that its broadside faces up and down the lane; Vector2.ZERO when the post is not
## a plain one or the ship is not a ship of the line. _pick_station() sets it.
var post_across := Vector2.ZERO
## True while a jungler with no camp for it does the lane job (think_jungle()): in_jungle() answers false then, and
## _pick_station() gives it its own side of the lane.
var helping_lane := false
## The lane of the latest help, for the decision log (_help_lane() sets it; cover_lane is restored after its think).
var helped_lane := ""


## Remember which brain we belong to.
func _init(owner: PilotAI) -> void:
	_ai_ref = weakref(owner)


# --- lane -----------------------------------------------------------------------------------

## Our lane: the lane the computer admiral's ship is covering (PilotAI.
## cover_lane), else our role if it is "top", "mid" or "bot", otherwise
## "mid".
func lane_id() -> String:
	var brain := ai
	if brain.cover_lane != "":
		return brain.cover_lane
	return brain.profile.role if brain.profile.role in ["top", "mid", "bot"] else "mid"


## The furthest point our minions hold on a lane (how far our wave has
## pushed toward the enemy). Only minions within 2,500 of the lane line
## count. With no wave out, we hold near our inhibitor site on this lane (the
## turret site nearest our mothership): 80% of the way from the site to the
## lane line. With no such site, a quarter of the way along the lane.
func lane_front(lane: String, team: int) -> Vector2:
	var brain := ai
	var world := brain.world
	var pts := MapLayout.lane_points(lane, team)
	# Step 1: the furthest-along live minion of ours on this lane.
	var best_s := wave_front_s(lane, team)
	# Step 2: no wave out: hold near our inhibitor site on this lane.
	if best_s < 0.0:
		for n in world.nodes:
			if n.lane == lane and n.node_kind == "inhibitor" and n.side == team:
				return n.global_position + (Util.project_on_polyline(n.global_position, pts)["point"] - n.global_position) * 0.8
		best_s = Util.polyline_length(pts) * 0.25
	return Util.polyline_at(pts, best_s)


## How far along `lane` (`s`, in world units from `team`'s end) the front of
## that team's live minion wave has got, or -1 with no wave out. Only
## minions within 2,500 of the lane line count.
func wave_front_s(lane: String, team: int) -> float:
	_scan_front(lane, team)
	return _front_s


## The front minion of `team`'s live wave on `lane`: the minion that
## wave_front_s() measures (the furthest along the lane, among those within
## 2,500 of the lane line), or null with no wave out.
func front_minion(lane: String, team: int) -> Minion:
	return _scan_front(lane, team)


## The scan behind wave_front_s() and front_minion(): walk `team`'s live
## minions on `lane`, project each onto the lane line, and keep the one
## furthest along among those within 2,500 of the line. Returns that minion
## (or null) and leaves its `s` in _front_s (-1 with no wave out).
## Speed (F311): every think of every ship asks this, so it does the same sums
## as Util.project_on_polyline() inline, with the lane line and the length of
## the line before each point worked out once per lane and team (_lane_line),
## instead of building a Dictionary for each minion. The numbers, the order of
## the sums and so the answer are exactly the same.
func _scan_front(lane: String, team: int) -> Minion:
	var line := _lane_line(lane, team)
	var pts: PackedVector2Array = line[0]
	var cum: PackedFloat64Array = line[1]
	var n := pts.size()
	var best: Minion = null
	var best_s := -1.0
	for m in ai.world.minions:
		if m.team != team or not m.alive or m.lane != lane:
			continue
		var p := m.global_position
		# Util.project_on_polyline(p, pts), its "s" and "dist" only.
		var dist := INF
		var s := 0.0
		for i in n - 1:
			var q := Util.closest_on_segment(p, pts[i], pts[i + 1])
			var d := p.distance_to(q)
			if d < dist:
				dist = d
				s = cum[i] + pts[i].distance_to(q)
		if dist < 2500.0 and s > best_s:
			best_s = s
			best = m
	_front_s = best_s
	return best


## [the lane line as MapLayout.lane_points(lane, team) gives it, the length of
## the line before each of its points] (see _scan_front). Kept once per lane
## and team in _lines: MapLayout.LANES is a constant, so the line never changes.
## The lengths are added up in the same order as Util.project_on_polyline()
## adds them, so they are the same numbers.
static func _lane_line(lane: String, team: int) -> Array:
	var key := "%s/%d" % [lane, team]
	var got: Variant = _lines.get(key)
	if got != null:
		return got
	var pts := MapLayout.lane_points(lane, team)
	var cum := PackedFloat64Array()
	var s := 0.0
	for i in pts.size():
		cum.append(s)
		if i < pts.size() - 1:
			s += pts[i].distance_to(pts[i + 1])
	var line := [pts, cum]
	_lines[key] = line
	return line


## The lane the flex pilot works at match time `t` (seconds): it moves to the
## next lane (top, mid, bot, in MapLayout.LANE_ORDER) every 90 seconds, and
## its seat number plus FLEX_ROTATION_SHIFT sets where it starts (a flex
## pilot in seat 7 starts on the top lane).
func rotation_lane_at(t: float) -> String:
	return MapLayout.LANE_ORDER[(int(t / 90.0) + ai.profile.slot + FLEX_ROTATION_SHIFT) % 3]


## The lane the flex pilot works right now (rotation_lane_at() for the
## world's clock).
func rotation_lane() -> String:
	return rotation_lane_at(ai.world.time)


## The lane whose anchor this pilot holds in the opening: our own lane
## (lane_id()), which is the middle for junglers; for the flex pilot the lane
## its rotation starts on, kept for the whole opening (so it does not leave an
## anchor at 90 s, just before its wave gets there).
func opening_lane() -> String:
	return rotation_lane_at(0.0) if ai.profile.role == "flex" else lane_id()


## The anchor of `lane` for team `team`: the team's own "outer" lane turret
## site on it (the one nearest the middle of the lane), or null.
func anchor_node(lane: String, team: int) -> ResourceNode:
	for n in ai.world.nodes:
		if n.node_kind == "outer" and n.lane == lane and n.side == team:
			return n
	return null


## Is this pilot in the opening? True for the first Rules.AI_OPENING_HOLD
## seconds, and after that until our first minion wave has reached our lane's
## anchor (the wave's front is level with the anchor node, less
## OPENING_ARRIVE), or until Rules.AI_OPENING_MAX seconds of match time.
## The arrival is a fact about the team and the lane, not about this pilot:
## it is noted once in TeamState.first_wave_at (_note_first_waves()), by
## whichever pilot of the team looks first, and every pilot's opening ends by
## it, also a pilot that was dead, docked, retreating or flying home when the
## wave got there (it used to start a second opening when that wave died
## before the next one came). When the opening ends it ends for good:
## PilotAI.opening_done is set and this stays false from then on. The lane is
## opening_lane(): our own lane, the middle for junglers, and for the flex
## pilot the lane its rotation starts on.
func opening_active() -> bool:
	var brain := ai
	if brain.opening_done:
		return false
	var world := brain.world
	if world.time >= Rules.AI_OPENING_MAX:
		brain.opening_done = true
		return false
	if world.time < Rules.AI_OPENING_HOLD:
		return true
	var lane := opening_lane()
	if anchor_node(lane, brain.profile.team) == null:
		brain.opening_done = true
		return false
	var ts: TeamState = world.teams[brain.profile.team]
	_note_first_waves(ts)
	if ts.first_wave_at.has(lane):
		brain.opening_done = true
		return false
	return true


## Note, in TeamState.first_wave_at, every lane of team `ts` whose first
## minion wave has now reached that lane's anchor (its front is level with the
## anchor node, less OPENING_ARRIVE) and is not noted yet. It looks at all
## three lanes, whichever lane the asking pilot flies, so the arrival is
## noted even when no pilot of that lane is flying at that moment. A lane
## stays noted for the whole match.
func _note_first_waves(ts: TeamState) -> void:
	var now := ai.world.time
	for lane: String in MapLayout.LANE_ORDER:
		if ts.first_wave_at.has(lane):
			continue
		var node := anchor_node(lane, ts.team)
		if node == null:
			continue
		var s_node: float = Util.project_on_polyline(node.global_position, MapLayout.lane_points(lane, ts.team))["s"]
		if wave_front_s(lane, ts.team) >= s_node - OPENING_ARRIVE:
			ts.first_wave_at[lane] = now


## Where to fly during the opening: a spot by our mothership's bow for the
## first Rules.AI_OPENING_HOLD seconds, then our spot at our lane's anchor
## node (our own outer lane turret site). The spot is on our side of the node
## (toward our mothership), OPENING_STAND_OFF from its centre in the first row and
## OPENING_SPACING further back in the second row, and spread toward the
## lane line by seat so pilots do not stack (seat / 2 gives each of the five
## pilots its own place on a lane: places 0-2, the middle lane has three of
## them). The computer admiral's ship, when it covers a lane in the opening,
## stands in place OPENING_ADMIRAL_PLACE, which no pilot's seat uses. While
## falling back we back off OPENING_FALLBACK toward our side.
func opening_goal(ship: Ship) -> Vector2:
	var brain := ai
	var lane := opening_lane()
	var node := anchor_node(lane, ship.team)
	if brain.world.time < Rules.AI_OPENING_HOLD or node == null:
		return _opening_hold_spot(ship)
	var toward := Vector2(-1.0 if ship.team == Rules.HALCYON else 1.0, 0.0)
	var pts := MapLayout.lane_points(lane, ship.team)
	var inward := (Vector2(Util.project_on_polyline(node.global_position, pts)["point"]) - node.global_position).normalized()
	var idx := OPENING_ADMIRAL_PLACE if brain.profile.role == "admiral" else brain.profile.slot >> 1
	var col := idx % 3
	var row := 1 if idx >= 3 else 0
	var spot := node.global_position + toward * (OPENING_STAND_OFF + OPENING_SPACING * float(row)) + inward * (OPENING_SPACING * float(col))
	if brain.fallback_t > 0.0:
		spot += toward * OPENING_FALLBACK
	return spot


## The pilot's own spot for the opening hold: past our mothership's bow, in
## a grid of 3 rows (deeper out) by 4 columns (side to side) picked by seat,
## so each seat of a team gets a different spot (the grid has room for 12).
func _opening_hold_spot(ship: Ship) -> Vector2:
	var ms := ai.world.mothership(ship.team)
	if ms == null:
		return ship.global_position
	var slot := ai.profile.slot
	var ahead := Vector2.from_angle(ms.rotation)
	var side := Util.starboard_of(ms.rotation)
	return ms.global_position + ahead * (ms.half_len + OPENING_HOLD_OUT + OPENING_SPACING * float(slot % 3)) + side * (float(slot % 4) - 1.5) * OPENING_SPACING


## A jungler's help on a lane begins or ends: one line in the decision log each time (only with --admiral-log). The
## help's fall-back timer ends with it, so it is not carried into a camp fight.
func set_helping(on: bool) -> void:
	if helping_lane == on:
		return
	helping_lane = on
	var brain := ai
	if not on:
		brain.fallback_t = 0.0
	var lg := AdmiralLog.of(brain.world)
	if lg == null or not lg.enabled:
		return
	var text := "starts helping the %s lane: no camp is free for it" % lane_id() if on else "stops helping the lane: back to its own job"
	lg.pilot(brain.profile.team, PilotLog.who_of(brain), text, "plan", {"rule": "pilot.help" if on else "pilot.help_end", "seat": brain.profile.slot})


## Lane state: choose our station, keep out from under enemy turrets, then
## choose what to attack (assault, push, prey or farm). Sets the brain's goal,
## target, lock_target and intent.
func think_lane(ship: Ship) -> void:
	var brain := ai
	var world := brain.world
	var ts := world.teams[ship.team]
	# Step 1: where we'd like to park (this sets ai.goal). `free_lane` is the
	# lane of a plain station behind our wave, or "" when the opening or an
	# order (rally, defend, siege, hold point) put the goal somewhere else.
	var free_lane := _pick_station(ship, ts)
	var station := brain.goal
	# Step 2: don't park under an enemy turret unless our minions are
	# tanking it: move to 350 outside its range instead. Large and capital
	# ships ignore PD turrets (they shrug off their fire).
	for t in world.turrets:
		if t.team == ship.team or not t.alive or not t.is_built():
			continue
		var shrugs := ship.size_class >= Rules.SIZE_LARGE and t.ttype == "pd"
		if brain.goal.distance_to(t.global_position) < t.range_r + 250.0 and not brain.senses.minions_tanking(t, ship.team) and not shrugs:
			brain.goal = t.global_position + (brain.goal - t.global_position).normalized() * (t.range_r + 350.0)
	# Step 3: the best target near us. While falling back, that's all.
	brain.target = brain.targeting.pick_target(ship, PilotTargeting.engage_range(ship))
	brain.intent = ""
	if brain.fallback_t > 0.0:
		return
	# Step 4: assault. Once the enemy mothership is in reach and seen, big ships put
	# their main guns on it; their point defense and flak deal with the
	# defenders (who respawn right there and would otherwise soak every
	# shot).
	if ts.siege_phase == "assault" and not ship.is_small():
		var ems := world.mothership(1 - ship.team)
		if ems != null and ems.alive and ems.visible_to(ship.team) and ems.hull_dist(ship.global_position) < PilotTargeting.main_reach(ship) * 1.05:
			brain.target = ems
			brain.lock_target = ems
			brain.intent = "push"
			brain.goal = _spread_siege(ship, ems.global_position, PilotTargeting.standoff(ship, ems, station))
			return
	# Step 5: push. A structure our minions are tanking near our front (or
	# one a big ship can take on its own). It beats farming minions, but we
	# don't drop a pilot we're already fighting for it.
	var push := brain.targeting.push_target(ship, station)
	if push != null and (brain.target == null or brain.target.kind == Unit.K_MINION or brain.target == push):
		brain.target = push
		brain.lock_target = push
		brain.intent = "push"
		brain.goal = PilotTargeting.standoff(ship, push, station)
		return
	# Step 6: skirmish. Hunt an enemy pilot near our station when it's a
	# fair fight (unless we're already shooting a pilot).
	if brain.target == null or brain.target.kind != Unit.K_SHIP:
		var prey := brain.targeting.prey(ship, station)
		if prey != null:
			brain.target = prey
			brain.lock_target = prey
			brain.intent = "prey"
	# Step 7: farm. Nothing to shoot, no structure to push, no pilot to hunt,
	# and the goal is a plain station behind our wave (no order): fly out to
	# the best enemy minion near our wave's front minion, to gun reach of it
	# on our side of it, and shoot it (PilotTargeting.farm_target()).
	if brain.target == null and free_lane != "":
		var front := front_minion(free_lane, ship.team)
		if front != null:
			var farm := brain.targeting.farm_target(ship, front)
			if farm != null:
				brain.target = farm
				brain.lock_target = farm
				brain.intent = "farm"
				brain.goal = PilotTargeting.standoff(ship, farm, station)


## Set the brain's goal to our station on the lane: behind our wave front
## by a distance that grows with our size, spread sideways by seat (and
## kept off our own turrets), then moved for the admiral's orders, a turret
## in trouble, or a hold point. Each later step wins over the earlier ones.
## In the opening (see opening_active()) the first station is
## opening_goal() instead, unless a human admiral's waypoint rally applies
## to this seat (the AI admiral's waypoint does not count in the opening);
## the orders in the later steps (turret in trouble, siege, defend, hold
## point) still win. Returns the lane of the station when it is the plain
## station behind our wave, or "" when the opening or an order moved it.
func _pick_station(ship: Ship, ts: TeamState) -> String:
	var brain := ai
	var world := brain.world
	var profile := brain.profile
	# Step 1: which lane. Laners use their own; the flex pilot moves to the
	# next lane every 90 seconds.
	var lane := lane_id()
	if profile.role == "flex":
		lane = rotation_lane()
	# Late game (after 10:00): the two mid-lane pilots (seats 1 and 4) and the
	# flex pilot gather on the admiral's waypoint while it is up. The top and
	# bottom pilots keep their lanes: sending one of the three lane holders
	# would leave a lane empty. In the opening the same
	# seats obey a waypoint too, whatever the time, but only one a HUMAN
	# admiral placed (TeamState.waypoint_by_human): a human admiral's order
	# wins over the opening. The AI admiral's own waypoint, which goes up at
	# 60 s in every match, does not: it would pull those seats off their
	# anchors while the waves are still on their way (DESIGN.md C25).
	# With --ai-set post_guard=3 (a test option), seat 4 also leaves the
	# computer Admiral's waypoint alone while the middle defense post stands
	# alone (_mid_post_alone()).
	var opening := opening_active()
	var rally := ts.has_waypoint() and (world.time > 600.0 or (opening and ts.waypoint_by_human)) and (profile.slot in [1, 4] or profile.role == "flex")
	# An assault on a mothership that is not where we knew it (TeamState.known_ems, "lost") is not followed: no
	# siege goal, and no rally to the computer Admiral's waypoint. A person's waypoint stands, and so does a
	# person's siege (TeamState.siege_by): the pilots fly on to the place where the team knows the mothership.
	var siege_lost: bool = ts.siege_phase == "assault" and ts.siege_by != "human" and bool(ts.known_ems()["lost"])
	if siege_lost and not ts.waypoint_by_human:
		rally = false
	if rally and profile.slot == 4 and not ts.waypoint_by_human and AiSet.value(ship.team, "post_guard", 0.0) == 3.0 and _mid_post_alone(ship.team):
		rally = false
	# Feature hook (the group_late variant, GroupLateFeature): after 25:00 it
	# replaces this rally with its own grouping on the push lane. `grouped`
	# is empty (nothing changes) unless the feature is on, active for our
	# team, and wants this seat to move.
	var grouped := {}
	if not world.features.is_empty() and FeatureRegistry.active_for(world, ship.team, "group_late"):
		var grp: Object = world.features["group_late"]
		if grp.call("active", ship.team):
			rally = false
			grouped = grp.call("plan_for", ship, profile)
	if rally:
		lane = world.map.lane_for(ts.waypoint)
	elif not grouped.is_empty():
		lane = grouped["lane"]
	# Is the goal going to be the plain station behind our wave? (False in the
	# opening, under a rally or a feature's grouping, and, below, whenever an
	# order sets the goal.)
	var plain := not opening and not rally and grouped.is_empty()
	# The opening (no admiral order, no feature grouping): our own lane
	# (the middle for junglers and the flex pilot), and the station is the
	# one opening_goal() gives instead of a spot behind the wave.
	var pts: PackedVector2Array
	var across := Vector2.ZERO
	if opening and not rally and grouped.is_empty():
		lane = opening_lane()
		pts = MapLayout.lane_points(lane, ship.team)
		brain.goal = opening_goal(ship)
	else:
		# Step 2: stand back from our wave front: 500 (small), 750 (medium),
		# 900 (large) or 1,100 (capital), plus 2,200 more while falling back.
		pts = MapLayout.lane_points(lane, ship.team)
		var front := lane_front(lane, ship.team)
		var pr := Util.project_on_polyline(front, pts)
		var back := float([500.0, 750.0, 900.0, 1100.0][Rules.size_index(ship.size_class)])
		if brain.fallback_t > 0.0:
			back += 2200.0
		var s_goal := maxf(0.0, float(pr["s"]) - back)
		if not grouped.is_empty():
			s_goal = maxf(0.0, float(grouped["s_goal"]) - (2200.0 if brain.fallback_t > 0.0 else 0.0))
		if rally:
			# Hold at the waypoint unless the wave front is further on: move up
			# to 600 short of it, unless our station is already closer or past.
			var s_wp: float = Util.project_on_polyline(ts.waypoint, pts)["s"]
			s_goal = maxf(minf(s_goal, s_wp), s_wp - 600.0) if s_goal < s_wp else s_goal
		brain.goal = Util.polyline_at(pts, s_goal)
		# Step 3: spread pilots across the lane so they don't stack on one spot
		# (450 to one side, the middle, or 450 to the other side, by seat; see
		# STATION_SIDE. A very big hull, whose radius times 2.2 is more than
		# 450, spreads by that instead, so neighbours do not overlap).
		var side := Util.port_of((Util.polyline_at(pts, s_goal + 50.0) - Util.polyline_at(pts, s_goal)).angle())
		across = side
		var side_idx: int = STATION_SIDE[profile.slot] if profile.slot < STATION_SIDE.size() else (profile.slot % 3) - 1
		# A jungler helping a lane takes a side no laner of that lane holds: the middle lane's centre (seats 1 and 4
		# hold its two sides), else one side (the top and bottom laners hold the centre).
		if helping_lane:
			side_idx = 0 if lane == "mid" else 1
		brain.goal += side * float(side_idx) * maxf(450.0, ship.radius * 2.2)
		# Step 3b: keep the station off our own turrets and defense posts. A ship
		# cannot fly into one (they are solid), and a pilot counts as arrived once
		# it is within 160 of its goal (PilotCombat.steer), so a station nearer one
		# than its hull plus our radius plus 160 moves out along the line from its
		# centre to that distance. (A lane turret or post stands 400 or 500 off the
		# lane line, so the 450 spread alone would put a station on it.)
		# (The turrets first, then the posts, one list after the other; F311: no
		# joined copy of the two lists is made at every think any more.)
		for t: Unit in world.turrets:
			_clear_of(brain, ship, t, side)
		for t: Unit in world.posts:
			_clear_of(brain, ship, t, side)
	# Step 4: defend our turrets on this lane when enemy pilots are hitting
	# them (if within 9,000 of us, and not while falling back): park 300
	# from the turret, toward our end of the lane.
	var threatened := brain.senses.turret_under_attack(ship.team, lane)
	if threatened != null and brain.fallback_t <= 0.0 and threatened.global_position.distance_to(ship.global_position) < 9000.0:
		brain.goal = threatened.global_position + (Util.polyline_at(pts, 0.0) - threatened.global_position).normalized() * 300.0
		plain = false
	# Step 5: siege. When our admiral declares one (TeamState.siege_lane),
	# big ships and bombers converge on that lane and close on the enemy
	# mothership - the only win condition (playtest: 17 turrets fell in a
	# match but no mothership was ever touched while big ships held separate
	# stations).
	if brain.fallback_t <= 0.0 and ts.siege_lane != "" and not siege_lost and (not ship.is_small() or Ships.has_role(ship.hull_id, "siege")):
		plain = false
		if ts.siege_phase == "gather":
			# Mass at the staging point (spread 400 around it by seat) so the
			# slow capitals arrive together.
			brain.goal = ts.siege_stage_point(ts.siege_lane) + Vector2.from_angle(float(profile.slot) * 1.3) * 400.0
		else:
			brain.goal = siege_point(ts.siege_lane, ship)
	# Step 6: defend the mothership. Corvettes and bigger come back from far
	# (18,000), strike craft only from nearby (12,000), so the lanes keep
	# their pressure elsewhere. We ring the defend point 300 to 750 out
	# (bigger ships further), placed around it by seat.
	var answer_r := DEFEND_REACH_BIG if not ship.is_small() else DEFEND_REACH_SMALL
	if ts.defending(world.time) and ship.global_position.distance_to(ts.defend_point) < answer_r:
		brain.goal = ts.defend_point + Vector2.from_angle(float(profile.slot) * 0.9) * (300.0 + 150.0 * float(Rules.size_index(ship.size_class)))
		plain = false
	# Step 7: a test (or an order) pinned us to a point.
	if brain.hold_point != Vector2.INF:
		brain.goal = brain.hold_point
		plain = false
	post_across = across if (plain and PilotCombat.is_line(ship, profile)) else Vector2.ZERO
	return lane if plain else ""


## True while `team`'s middle defense post stands or is being built and no finished turret of the team is left on the
## team's middle node of kind "inhibitor" (a turret still being built does not count).
func _mid_post_alone(team: int) -> bool:
	var world := ai.world
	if world.defense_posts.site_of(team, "mid").post == null:
		return false
	for n in world.nodes:
		if n.lane == "mid" and n.node_kind == "inhibitor" and n.side == team:
			for t: Turret in world.turrets:
				if t.node == n and t.team == team and t.alive and t.is_built():
					return false
			return true
	return false


## Step 3b of _pick_station(): if our own live turret or defense post `t` is
## nearer the brain's goal than its hull plus our radius plus 160, move the
## goal out along the line from its centre to that distance (straight to
## `side` when the goal is on its centre).
func _clear_of(brain: PilotAI, ship: Ship, t: Unit, side: Vector2) -> void:
	if t.team != ship.team or not t.alive:
		return
	var clear: float = t.radius + ship.radius + 160.0
	var away: Vector2 = brain.goal - t.global_position
	if away.length() < clear:
		brain.goal = t.global_position + (away.normalized() if away.length() > 0.0 else side) * clear

## The point on our siege lane just inside our weapon reach (80% of our
## main reach) of the enemy mothership's hull. We walk back along the lane
## from where the team knows the mothership (TeamState.known_ems; it may
## have moved up the lane).
func siege_point(lane: String, ship: Ship) -> Vector2:
	var brain := ai
	var world := brain.world
	var ems := world.mothership(1 - ship.team)
	var ts := world.teams[ship.team]
	var at: Vector2 = ts.known_ems()["pos"]
	var pts := MapLayout.lane_points(lane, ship.team)
	var want := PilotTargeting.main_reach(ship) * 0.8
	var on := world.teams[ship.team].enemy_ms_on_lane(lane)
	if float(on["dist"]) > 4000.0:
		# The mothership is more than 4,000 off this lane (the admiral
		# re-targets the siege): close on it straight from here.
		return _spread_siege(ship, at, at + (ship.global_position - at).normalized() * (want + ems.half_len))
	# Binary search along the 15,000 of lane before it (the hull distance
	# shrinks as the lane closes on the mothership). Like guessing a number
	# by halving the range each time: 12 halvings narrow 15,000 down to
	# about 4 world units.
	var hi: float = on["s"]
	var lo := maxf(0.0, hi - 15000.0)
	for _i in 12:
		var mid := (lo + hi) * 0.5
		if ts.known_ems_hull_dist(Util.polyline_at(pts, mid)) >= want:
			lo = mid
		else:
			hi = mid
	return _spread_siege(ship, at, Util.polyline_at(pts, lo))


## A siege point for `ship`: for a ship of the line (not a yard crew's) the point `p` turned about
## `centre` (the enemy mothership's place) to one side or the other by seat (PilotCombat.siege_side), so two
## such ships hold on either side of the lane at the same distance; every other ship gets `p` as it is.
func _spread_siege(ship: Ship, centre: Vector2, p: Vector2) -> Vector2:
	if not PilotCombat.is_line(ship, ai.profile):
		return p
	return PilotCombat.spread_about(centre, p, PilotCombat.siege_side(ship) * PilotCombat.SIEGE_SPREAD)


# --- jungle and home ------------------------------------------------------------------------

## Is `brain` on the jungle's own job: the state "jungle", and not a jungler helping a lane?
static func in_jungle(brain: PilotAI) -> bool:
	return brain.state == "jungle" and not brain.goals.helping_lane


## May ship fly the jungle (its camps, its small gates and the bays anchored in it)? Strike craft always; on the new map a corvette too (its
## route level, PilotAI.level_of, is the corvette level of the jungle's small gates). Frigates and capital ships
## never. On the standard map only strike craft, as before. Pure.
static func flies_jungle(ship: Ship) -> bool:
	return ship.is_small() or (JungleBigFeature.new_map_levels() and PilotAI.level_of(ship) == RouteGraph.LEVEL_CORVETTE)


## Jungle state. Ships that cannot fly the jungle (flies_jungle: frigates and capital ships, and corvettes on the standard map) go back to the
## lane. Ships that fly it pick a derelict camp (the nearest, with camps on the
## enemy's half counting 6,000 further), fly to 450 from it, and shoot it
## once within 1,200 if seen and nothing better is in range. With no camp, back to
## the lane.
func think_jungle(ship: Ship) -> void:
	var brain := ai
	if not flies_jungle(ship):
		brain.state = "lane"
		return
	# Step 0: the opening. A jungler goes out with the lane pilots first (to
	# the mid lane's anchor: lane_id() is "mid" for it) and does everything a
	# lane pilot does there, including obeying the orders that win over the
	# opening (defend, hold point). Its camps wait until our first wave
	# reaches the anchor; the state stays "jungle", so the camp choice
	# below simply starts then.
	if opening_active():
		think_lane(ship)
		return
	# New map (four camps): with no camp up, stay a jungler and help the nearest lane until one is.
	if JungleBigFeature.new_map_levels() and brain.world.jungle_director.live_camps().is_empty():
		brain.camp = null
		_help_lane(ship)
		return
	# Step 1: our camp is gone (or we have none): choose a new one.
	if brain.camp == null or not is_instance_valid(brain.camp) or not brain.camp.alive:
		brain.camp = null
		# Start a camp only with most of our hull (shields regenerate on the
		# way).
		# (Not while an engine pod is out: ShipSystems.captain_holds().)
		if ship.hull_frac() < 0.6 and not brain.doomed and (ship.parts == null or not ship.parts.captain_holds()):
			brain.state = "retreat"
			return
		var bd := INF
		var lone := brain.senses.allies_near(ship, 2200.0) == 0
		for d: Unit in brain.world.jungle_director.live_camps():
			# Carriers (they launch snub fighters) are a two-pilot job, or a
			# Lance's. A jungler helping a lane does not leave it for one: the laner
			# beside it now would not come along.
			if (lone or helping_lane) and (d as Derelict).ctype == "carrier" and not Ships.has_role(ship.hull_id, "beam"):
				continue
			# Feature hook: a feature module may rule a camp out (see
			# _feature_allows_camp()); none is on by default.
			if not brain.world.features.is_empty() and not _feature_allows_camp(ship, d as Derelict):
				continue
			# Our side's quadrants first (a camp on the centre line is on both
			# sides).
			var mine := absf(d.global_position.x - MapLayout.CX) < 1.0 or MapLayout.home_side(d.global_position) == ship.team
			var dist := d.global_position.distance_to(ship.global_position) + (0.0 if mine else 6000.0)
			if dist < bd:
				bd = dist
				brain.camp = d
	# A camp to clear ends a help (before the target is picked: the camp's monsters count again).
	if brain.camp != null:
		set_helping(false)
	# Step 2: shoot the best target near us, and fly to the camp.
	brain.target = brain.targeting.pick_target(ship, PilotTargeting.engage_range(ship))
	if brain.camp != null:
		brain.goal = brain.camp.global_position + (ship.global_position - brain.camp.global_position).normalized() * 450.0
		# Close to the camp, our team seeing it and nothing else to shoot: take it,
		# unless we just gave it up because it was hidden behind rocks.
		if brain.target == null and brain.camp.visible_to(ship.team) and ship.global_position.distance_to(brain.camp.global_position) < 1200.0 \
				and not (brain.skip_id != 0 and brain.camp.get_instance_id() == brain.skip_id and brain.world.time < brain.skip_until):
			brain.target = brain.camp
	elif JungleBigFeature.new_map_levels():
		# Camps are up but none is for us (a lone pilot and a carrier, a feature's rule): the same.
		_help_lane(ship)
	else:
		brain.state = "lane"


## The lane job on the lane nearest to us; the state stays "jungle", so the next think looks for a camp again.
func _help_lane(ship: Ship) -> void:
	var brain := ai
	var was := brain.cover_lane
	brain.cover_lane = brain.world.map.lane_for(ship.global_position)
	helped_lane = lane_id()
	set_helping(true)
	# The fall-back is chosen with this think's job (think_lane() reads the timer).
	brain.consider_fallback(ship)
	think_lane(ship)
	brain.cover_lane = was


## Feature hook: may jungler `ship` clear camp `d`? Asks every feature in
## World.features that has allow_camp(brain, ship, d) -> bool; one "false" is
## enough to rule the camp out. (GroupLateFeature keeps junglers near the
## push lane; SalvageCoreFeature keeps a lone jungler off the Battleship.)
func _feature_allows_camp(ship: Ship, d: Derelict) -> bool:
	var brain := ai
	for f: Object in brain.world.features.values():
		if f.has_method("allow_camp") and not f.call("allow_camp", brain, ship, d):
			return false
	return true


## Does `ship` choose and keep its bay by the damage rule? (Not a wingman or a bought ship: they keep today's way home.)
func _minds_bay(ship: Ship) -> bool:
	return not ai is WingmanAI and HurtRule.minds(ship)


## The repair bay worth flying to for `ship` on its way home, or null (then it docks); `ms` is our mothership. The
## bay nearest the ship, when it is less than 60% as far as the mothership and the ship is not too thin in crew. With
## HurtRule on, the bay of a trip that runs stays (_trip_bay()), and a fresh one needs a drone that is free: a holed ship
## takes it however thin its crew (and, however far, when the mothership is out of reach alive); a whole one only a ship
## under frigate size with an engine or an aimed gun under half, or a cockpit under RepairData.COCKPIT_BAY_PCT percent.
func home_bay(ship: Ship, ms: Mothership) -> RepairBay:
	var brain := ai
	var minds := _minds_bay(ship)
	if minds:
		var kept := _trip_bay(ship)
		if kept != null:
			return kept
	var bay := brain.world.best_bay(ship.team, ship.global_position)
	# Ships that cannot fly the jungle (flies_jungle) cannot fly into it: a bay anchored there is out of
	# their reach (they'd pin themselves on the rocks).
	if bay == null or (not flies_jungle(ship) and not brain.world.map.in_open_lane(bay.global_position)):
		return null
	var near := bay.global_position.distance_to(ship.global_position) < ms.global_position.distance_to(ship.global_position) * 0.6
	var full := ship.air_crew == null or ship.air_crew.share() >= LifeData.BAY_CREW_SHARE
	if not minds:
		# A crewed ship too thin goes home to dock: its crew comes back only there, and at a bay it would wait for good.
		return bay if near and (full or not ship.by_function) else null
	if is_instance_valid(brain.bay_left) and bay == brain.bay_left:
		return null
	if HurtRule.holes(ship) > 0:
		var beyond := HurtRule.with_reserve(HurtRule.way_home(ship, ms)) >= HurtRule.until(ship, 0)
		return bay if (near or beyond) and _can_seal(bay, ship) else null
	# (A bay has one drone: on a frigate or a capital a part takes it a minute or three.)
	if ship.size_class < Rules.SIZE_LARGE and near and full and HurtRule.bay_hurt(ship) and _can_seal(bay, ship):
		return bay
	return null


## The bay of the trip that runs (PilotAI.trip_bay), or null. It is dropped when the breach it was chosen for is sealed
## (chosen for none: when no engine, aimed gun or cockpit is under half health), when it is dead, or when the ship has
## been inside its range without its drone for LifeData.BAY_WAIT_S in sum over the trip; that last bay is not chosen again in
## this trip.
func _trip_bay(ship: Ship) -> RepairBay:
	var brain := ai
	if not is_instance_valid(brain.trip_bay):
		return null
	var bay := brain.trip_bay
	var holed := HurtRule.holes(ship) > 0
	if holed:
		brain.trip_holed = true
	var over := not bay.alive or (not holed and (brain.trip_holed or not HurtRule.bay_hurt(ship, true)))
	var inside := ship.global_position.distance_to(bay.global_position) <= float(Structures.REPAIR_BAY["range"])
	var waits := not over and inside and not _can_seal(bay, ship)
	# The time since a look that found the ship waiting counts, whatever this one finds.
	if brain.bay_wait >= 0:
		brain.bay_waited += brain.world.tick_count - brain.bay_wait
	brain.bay_wait = brain.world.tick_count if waits else -1
	if waits and brain.bay_waited >= LifeData.BAY_WAIT_S * 60:
		brain.bay_left = bay
		brain.bay_waited = 0
		over = true
	if not over:
		return bay
	brain.trip_bay = null
	brain.bay_wait = -1
	return null


## May the drone of `bay` seal `ship` now: the bay repairs, and a live drone of it has no patient or has this ship.
func _can_seal(bay: RepairBay, ship: Ship) -> bool:
	if not bay.can_repair():
		return false
	for d: Variant in bay.drones:
		if not is_instance_valid(d) or not (d as RepairDrone).alive:
			continue
		var patient: Variant = (d as RepairDrone).target
		if patient == null or not is_instance_valid(patient) or patient == ship or not (patient as Unit).alive:
			return true
	return false


## Retreat and home states: shoot only what is within 900 while we leave,
## and fly to a repair bay (only when retreating, and only a bay home_bay()
## answers) or else to 200 past the
## mothership's bow (its front end), asking to dock once close to its hull.
func think_home(ship: Ship, ms: Mothership) -> void:
	set_helping(false)
	var brain := ai
	var c := ship.controls
	# Feature hooks: Recall (channel a recall far from home, and hold still
	# while it runs) and Bay shop (shop at a forward bay) may take over.
	for f in brain.world.features.values():
		if f.has_method("ai_think_home") and f.ai_think_home(brain, ship, ms):
			return
	brain.target = brain.targeting.pick_target(ship, 900.0)
	var bay := home_bay(ship, ms) if brain.state == "retreat" else null
	# The bay of a trip is chosen once.
	if bay != null and _minds_bay(ship) and not is_instance_valid(brain.trip_bay):
		brain.trip_bay = bay
		brain.trip_holed = HurtRule.holes(ship) > 0
		brain.bay_wait = -1
	if bay != null:
		brain.goal = bay.global_position
	else:
		brain.goal = ms.global_position + Vector2.from_angle(ms.rotation) * (ms.half_len + 200.0)
		# Close to the hull (90% of the docking radius): ask to dock.
		if ms.hull_dist(ship.global_position) < ms.dock_radius() * 0.9:
			c.dock = true

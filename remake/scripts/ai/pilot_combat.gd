class_name PilotCombat
extends RefCounted
## WHAT THIS IS: the AI pilot's hands on the controls, every tick (a part of
## PilotAI): either fight the current target, or fly toward the goal and
## only take the shots that are already lined up.
##
## HOW IT WORKS: steer() runs every tick. If we have a live target, aren't
## heading home or running away, and the target isn't far off, fight()
## flies the attack:
##   - medium and bigger ships hold a spot near the target, keep the nose
##     toward it (while still far from that spot they keep the nose they
##     fly with) and let their turrets aim; a big ship with a FIXED main
##     gun (the ion frigate) fires, and uses its special, only when the nose
##     points at the target;
##   - a ship of the line (a hull with its main guns on the beams, flown by a
##     computer pilot and, under an Attack order, by a bought crew: the captain) flies in three
##     phases instead (_steer_line): it approaches on a slant, the line of
##     sight 37.5 degrees off its heading; it starts turning its side to the
##     target early, when the gap to battery reach (the reach of its shortest
##     battery gun) is under its speed times a quarter-turn time plus a margin;
##     and it holds the side across the target once well inside that reach,
##     keeping its heading while the target is within
##     25 degrees of the beam and thrusting only to move out of the way. It
##     takes the side with more ready guns, then the fuller shield, then the
##     smaller turn, and shows its side to an enemy ship of the line whose
##     guns bear on it. At a lane post with nothing to shoot it lies across
##     the lane;
##   - bombers make torpedo runs (PilotRun): they fly to a launch distance,
##     line up on the lead point, hold fire for the wind-up with the heading
##     locked, and break off;
##   - other strike craft close in, then creep closer while sliding
##     sideways around the target, backing off when they get too close,
##     and fire when the nose points at it; one on a tail, a small enemy
##     behind it with its nose on it, breaks for 1.2 s when break_on() says
##     so (the start-screen switch, or the level table at Hard, Very hard and
##     Extreme for the enemy team);
##   - a beam gun aims straight at the target (a beam hits at once, so
##     there is nothing to lead). All of a ship's turrets take the one aim
##     point, so a ship whose first gun is a beam aims every turret straight
##     at the target: the battlecruiser (first gun: an ion turret) fires its
##     heavy cannon without lead;
##   - a bolt gun (the Lance's one committed bolt, which leaves a moment after
##     the press) aims at where the target will be when the bolt leaves, and
##     its pilot presses only when the gun is ready, the target is in reach and
##     in the open, and a line predicted that moment ahead (the target's move,
##     the own nose turning toward the aim point) would hit it with no rock in
##     the way (bolt_press_ok());
##   - a strike craft holds fire while a rock is between it and the target
##     (the shot would hit the rock), flies the route to its goal instead of
##     straight at a target more than HIDDEN_CLOSE away, and gives the target
##     up for 6 seconds once it has stayed hidden for 3;
##   - a strike craft that pushes forward without moving for 3 seconds is
##     pinned against a rock (PilotFlight.watch_pinned()): it flies back along
##     its own track and gives the target up for 6 seconds.
## Otherwise PilotFlight.travel() flies us to the goal. While an escape or a
## retrace (PilotEscape) is on, travel() flies it, fight or not.
##
## WHO USES IT: PilotAI.update() calls steer() every tick. It uses
## PilotFlight (travel, avoid_rocks, and target_hidden() with its hidden_t
## count) and PilotTargeting.main_reach(); when fight() gives up a hidden
## target it sets PilotAI.skip_id and skip_until and clears target and
## lock_target. It fills the ship's ShipControls (aim_point, face_point,
## forward, strafe, boost, fire, special).
##
## Words used here:
##   aim point   the world point the guns aim at.
##   face point  the world point the ship's nose turns toward.
##   strafe      sliding sideways with the side thrusters (+1 = to the left
##               (port), -1 = to the right (starboard)).
##   lead        aiming ahead of a moving target, where it will be when the
##               shot arrives (Util.lead_point).
##   special     each hull's special ability button (snap turn, focus
##               shot, ping...), see Ships.HULLS.
##   fixed gun   a gun bolted to the hull that fires straight ahead
##               (WeaponMount.FIXED): the whole ship turns to aim it.
##   beam        a gun whose shot hits instantly along a line (the lance,
##               the ion frigate), so it needs no lead.
##   bolt gun    a beam gun with a recharge (the Lance): one committed hit a
##               short delay after a fresh press, then the recharge.
##   angles      in radians: 0.1 is about 6 degrees, 1.0 about 57 degrees.

## A strike craft whose target is hidden behind a rock flies the route to its
## goal instead of straight at the target, unless the target is closer than
## this (world units).
const HIDDEN_CLOSE := 450.0
## The computer Fighter's drift (flight stage S3, step M1B). These numbers are guesses for the AI week to tune.
## The Snap turn is used, and a drift starts, when the nose is more than this (radians) off the aim point.
const SNAP_OFF_NOSE := 1.2
## It ends once the nose is within this (radians) of where it wants to point.
const DRIFT_STOP_ERR := 0.35
## The attack drift starts only within this distance (world units) of the target.
const DRIFT_RANGE := 900.0
## A drift that is on is held at least this long (seconds of world time), unless the target is lost from sight or the flight refuses it.
const DRIFT_MIN_SECS := 0.4
## A drift never lasts longer than this (seconds).
const DRIFT_MAX_SECS := 1.2
## After a drift ends, this long (seconds) passes before the next.
const DRIFT_WAIT_SECS := 1.0
## A drift starts only with energy for one second of it plus this much.
const DRIFT_RESERVE := 2.0
## A pilot whose skill is under this decides less often. (A seat's skill runs from PilotAI.SEAT_LOW to SEAT_LOW + SEAT_SPAN, 0.5965
## to 0.7965, middle about 0.70, so this line sits a little above the middle; a level's step moves a pilot up or down.)
const DRIFT_MID_SKILL := 0.725
## Such a pilot decides about a start once in this many seconds.
const DRIFT_SLOW_GAP := 1.0
## No drift starts when the ship's path over this many seconds enters a structure's reach (_path_hot()).
const DRIFT_AHEAD_SECS := 0.4
## The break turn: how long it lasts (seconds of world time).
const BREAK_SECS := 1.2
## The break turn: how long after it ends before another can start (seconds).
const BREAK_COOLDOWN := 4.0
## The break turn starts only when the nose is turned more than this (radians) from the target.
const BREAK_BEHIND := 2.1
## The break turn starts only when the target's nose is within this (radians) of pointing at us.
const BREAK_NOSE := 0.35
## The break turn starts only when the target is within this many times our first gun's reach.
const BREAK_REACH := 1.2
## How far (world units) from the ship the break's face point is, across the line to the target.
const BREAK_AIM := 400.0
## The angle (radians, 37.5 degrees) between a ship of the line's heading and the line of sight to its
## target while it closes in on a slant, so that the enemy sees a corner of the hull and not the bow.
const SLANT := PI * 37.5 / 180.0
## Extra world units added to the distance a ship of the line covers while it turns a quarter circle, so
## the turn starts a little early.
const TURN_MARGIN := 300.0
## How far (radians, 25 degrees) the nose may be from the point where the target sits on the beam before
## the hull is turned again: inside it the heading is kept.
const BEAM_BAND := PI * 25.0 / 180.0
## A quarter turn: this much more turning is worth one working gun (_pick_side()).
const GUN_TURN := PI * 0.5
## The side held is chosen again only when the turn to it is this much more than a quarter circle, so that a target crossing the bow
## or the stern does not swing the choice back and forth (_face_side()).
const SIDE_KEEP := PI / 18.0
## The slant starts when the gap to main reach is under this many times the turn-in distance.
const SLANT_ZONE := 1.5
## How far ahead (world units) along the slant the ship steers, kept under the 2,500 at which travel()
## plans a route.
const SLANT_CARROT := 2000.0
## Outside its battery reach a ship of the line turns its side to the target only while it closes faster than
## this (world units a second): the turn gives no thrust toward the target, so a slower one would stop short.
const CLOSE_MIN := 60.0
## A station outside the reach farther off than this (world units) is flown to nose first (as fight() does for the other big ships).
const STATION_NEAR := 500.0
## Getting round a mothership's hull: the room kept beyond the hull and the ship's radius, and how much farther along the
## keel than the end of the keel plus that room the corners flown to lie (world units).
const ROUND_CLEAR := 150.0
## (How much farther along the keel, see ROUND_CLEAR.)
const ROUND_PAST := 250.0
## The flight to a corner stops this far (world units) short of it.
const ROUND_STOP := 200.0
## This near its far corner (world units) a ship has arrived there (see ROUND_STOP).
const ROUND_ARRIVED := 250.0
## A ship that stays there with the line blocked asks for the end anew this long (seconds) after the last asking.
const ROUND_ASK := 1.0
## The way by an end whose far corner does not see the target counts this much longer: longer than any way round.
const ROUND_HIDDEN := 100000.0
## The end flown round is chosen for one trip: a line that was not blocked for this long (seconds) starts a new one.
const ROUND_FORGET := 2.0
## With our own hull between, how long (seconds) the hold is kept after the target stepped just out of reach.
const EDGE_KEEP_SECS := 2.0
## After such a stop the hold starts this share of the battery reach inside that reach (it ends at the reach), so
## that a ship hovering at the reach does not swing between the hold and the approach.
const SHORT_IN := 0.03
## The hold starts when the hull is this share of the battery reach inside that reach (so every
## battery gun on a side reaches the target), and ends when the gap to that reach is over zero.
const HOLD_KEEP := 0.15
## Ticks between two looks for an enemy ship of the line whose guns bear on us.
const EXPOSE_EVERY := 15
## How far (world units) the exposure look searches, over the longest main reach there is.
const EXPOSE_R := 2000.0
## How far (radians, about 20 degrees) a ship of the line is moved around the enemy mothership from the
## point the plain siege rule gives, to one side or the other by seat.
const SIEGE_SPREAD := 0.35
## The captain's first phase: closing in, the heading is the one travel() chose.
const PHASE_APPROACH := 0
## The captain's second phase: turning the side to the target while still closing.
const PHASE_TURN := 1
## The captain's third phase: the target is in reach, the side is shown and the ship stops closing.
const PHASE_HOLD := 2

## The pilot brain this part belongs to (we read its target, goal, state,
## skill and orbit). It is reached through a weak link: see `_ai_ref`.
## Speed: every use of `ai` goes through the weak link (a small lookup), so each function below looks it up once into a local, `brain`, and uses that.
var ai: PilotAI:
	get:
		return _ai_ref.get_ref() as PilotAI

## A "weak" link to the brain. The brain holds this part with a normal
## (strong) link. If the part held the brain strongly too, each would keep
## the other alive forever and Godot could never free them (a memory leak).
## A weak link points at the brain without keeping it alive.
var _ai_ref: WeakRef
## The side (+1 starboard, -1 port) a ship of the line turns toward its target.
var _side := 0.0
## The instance id of the target the side was chosen for (0 = none yet).
var _side_for := 0
## How often _hull_between() was asked and how many hull tests it ran (the cost case reads them; no rule does).
var hull_asks := 0
## (The hull tests run, see hull_asks.)
var hull_tests := 0
## Which end of a mothership's hull is flown round (_way_round()): the target and the hull it was chosen for, and the end
## (+1 or -1 along the keel).
var _round_tid := 0
## (The hull the end was chosen for.)
var _round_ms := 0
## (The end chosen.)
var _round_end := 1.0
## The side of the hull the ship goes round on (+1 or -1 across the keel): chosen with the end, and kept until the ship has
## passed the near tip; from there on it is the side the ship is on.
var _round_side := 1.0
## When the end was last chosen (World.time).
var _round_asked := 0.0
## When the line was last found blocked (World.time).
var _blocked_at := 0.0
## When the target was last in battery reach (World.time).
var _in_reach_at := 0.0
## Which phase the captain is in (PHASE_APPROACH, PHASE_TURN or PHASE_HOLD).
var _phase := 0
## True once the captain has stopped short of its battery reach: it then stays on the approach until it is just
## inside that reach (or the target changes), so that the phase does not swing with each change of speed.
var _short := false
## The gap (world units) to the shortest gun's reach and the same gap measured from the hold spot, as
## _steer_line() last worked them out. Only the audit reads them; no rule does.
var last_gap := 0.0
var last_hold_gap := 0.0
var last_gap_tick := -1
## Where fight() last meant the ship to stand. Only the check reads it.
var last_station := Vector2.ZERO
## The point on the target (the nearest spine point of a mothership) that _steer_line() last steered by.
## Only the audit reads it; no rule does.
var last_tp := Vector2.ZERO
## Which goal the approach flew to last (1 the slant carrot, 2 the hold spot, 0 none yet) and the goal point.
## Only the audit reads them; no rule does.
var last_goal_kind := 0
var last_goal_pos := Vector2.ZERO
## Ticks until the next look for an enemy whose guns bear on us.
var _expo_t := 0
## True when the last look found an enemy ship of the line whose guns bear on us.
var _expo_on := false
## True while we show our side to that enemy instead of to our target.
var _expo_hold := false
## True when the last think found a neighbour for Emergency Repair to mend (look_mates()).
var _mate_hurt := false
## Where the nearest such enemy was at the last look.
var _expo_at := Vector2.ZERO
## The list the spatial hash fills for the exposure look.
var _scratch: Array = []

## The break turn: the world time it ends (-1.0 when none was started). A break is running while the
## world time is below this.
var _break_until := -1.0
## The break turn: the world time its cooldown ends, so the next break can start.
var _break_cool_until := -1.0
## The break turn: which way it turns, +1.0 or -1.0, picked from the sideways drift when it started.
var _break_side := 1.0
## The computer's drift: the world time the one that is on began (-1.0 when none is), the earliest time the next may begin, and the
## earliest time a pilot under the middle skill decides again.
var _drift_from := -1.0
var _drift_free := -1.0
var _drift_ask := -1.0
## The instance id of the target the drift that is on was started for.
var _drift_for := 0
## True once the drift that is on was still asked for after rock avoidance, so the flight had it.
var _drift_flew := false
## The drift numbers this brain flies by (the constants, or a test's own).
var snap_off_nose := SNAP_OFF_NOSE
var drift_stop_err := DRIFT_STOP_ERR
var drift_range := DRIFT_RANGE
var drift_min_secs := DRIFT_MIN_SECS
var drift_max_secs := DRIFT_MAX_SECS
var drift_wait_secs := DRIFT_WAIT_SECS
var drift_reserve := DRIFT_RESERVE
var drift_mid_skill := DRIFT_MID_SKILL
var drift_slow_gap := DRIFT_SLOW_GAP
var drift_ahead_secs := DRIFT_AHEAD_SECS


## Remember which brain we belong to.
func _init(owner: PilotAI) -> void:
	_ai_ref = weakref(owner)
	var t: int = owner.profile.team
	snap_off_nose = AiSet.value(t, "snap_off_nose", SNAP_OFF_NOSE)
	drift_stop_err = AiSet.value(t, "drift_stop_err", DRIFT_STOP_ERR)
	drift_range = AiSet.value(t, "drift_range", DRIFT_RANGE)
	drift_min_secs = AiSet.value(t, "drift_min_secs", DRIFT_MIN_SECS)
	drift_max_secs = AiSet.value(t, "drift_max_secs", DRIFT_MAX_SECS)
	drift_wait_secs = AiSet.value(t, "drift_wait_secs", DRIFT_WAIT_SECS)
	drift_reserve = AiSet.value(t, "drift_reserve", DRIFT_RESERVE)
	drift_mid_skill = AiSet.value(t, "drift_mid_skill", DRIFT_MID_SKILL)
	drift_slow_gap = AiSet.value(t, "drift_slow_gap", DRIFT_SLOW_GAP)
	drift_ahead_secs = AiSet.value(t, "drift_ahead_secs", DRIFT_AHEAD_SECS)


## Is the break turn on for this pilot? Never for a pilot on the human's team (the break is for the computer
## pilots of the enemy team). Otherwise yes when the start screen's "Break turn (test)" switch is on (rule
## variant break_turn, every level), or when the difficulty level says so for this team
## (Difficulty.team_break_turn(): Hard, Very hard and Extreme). With no human seat the level route is off.
static func break_on(brain: PilotAI) -> bool:
	var world := brain.world
	var team := brain.profile.team
	var seat_team := world.human_team if (world.human_role == "pilot" or world.human_role == "admiral") else -1
	if team == seat_team:
		return false
	if FeatureRegistry.is_on_for(team, "break_turn"):
		return true
	return Difficulty.team_break_turn(seat_team, team)


## Forget the drift and its waiting times, and that the last ship stopped short of its reach (_short): a new ship has
## none (PilotAI._reset_after_launch() calls this at each launch).
func reset_drift() -> void:
	_short = false
	_round_tid = 0
	_drift_from = -1.0
	_drift_free = -1.0
	_drift_ask = -1.0
	_drift_flew = false


## Does the straight path `ship` flies in the next DRIFT_AHEAD_SECS seconds at its velocity now enter a mothership's hull (plus the
## ship's radius), or the range of an enemy turret or armed repair bay its team knows? A drift keeps the velocity, so none
## starts then. Asked once for each start, over the world's short lists of structures.
func _path_hot(ship: Ship) -> bool:
	var world := ai.world
	var a := ship.global_position
	var b := a + ship.velocity * drift_ahead_secs
	var steps := int(ceil(a.distance_to(b) / ship.radius))
	for t in 2:
		var ms := world.mothership(t)
		if ms == null or not ms.alive or a.distance_to(ms.global_position) > ms.half_len + ms.beam * 0.5 + ship.radius + a.distance_to(b):
			continue
		for i in steps + 1:
			if ms.hull_dist(a.lerp(b, float(i) / float(maxi(steps, 1)))) <= ship.radius:
				return true
	for tu: Turret in world.turrets:
		if tu.alive and tu.team != ship.team and tu.team != Rules.NEUTRAL and tu.is_built() and (tu.seen_mask & (1 << ship.team)) != 0 and Util.closest_on_segment(tu.global_position, a, b).distance_to(tu.global_position) < tu.range_r:
			return true
	for bay: RepairBay in world.bays:
		if bay.alive and bay.team != ship.team and (bay.seen_mask & (1 << ship.team)) != 0:
			for m: WeaponMount in bay.mounts:
				if Util.closest_on_segment(bay.global_position, a, b).distance_to(bay.global_position) < m.reach:
					return true
	return false


## Does the computer drift on this tick? `err` is how far (radians) the nose is from where it wants to point, `why` that the caller's
## reason to START a drift holds. Only a hull whose handling row has "drift_turn" (the Fighter) ever does, and only while its team sees
## the target. A crew (Squads.is_crew(): a wingman, a squadron ship, the crew of a bought ship) never starts one. The flight (ShipFlight)
## still applies every limit it applies to a human. No random draw: the same match drifts the same way.
func _drift_wanted(ship: Ship, err: float, why: bool) -> bool:
	var brain := ai
	var now := brain.world.time
	var row: Dictionary = Handling.row(ship.hull_id)
	if float(row.get("drift_turn", 0.0)) <= 0.0:
		return false
	# (_drift_able() is asked last: most ticks have no drift running and no reason to start one.)
	if _drift_from >= 0.0:
		var held := now - _drift_from
		return _drift_able(ship) and brain.target.get_instance_id() == _drift_for and held < drift_max_secs and (held < drift_min_secs or err >= drift_stop_err)
	if Squads.is_crew(brain.profile) or now < _drift_free or now < _drift_ask:
		return false
	# A pilot under the middle skill books its next asking time before the start conditions are read.
	if brain.skill < drift_mid_skill:
		_drift_ask = now + drift_slow_gap
	if not why or not _drift_able(ship) or ship.energy.value < float(row.get("drift_drain", 0.0)) + drift_reserve or _path_hot(ship):
		return false
	_drift_for = brain.target.get_instance_id()
	_drift_from = now
	return true


## Could a drift run now: the team sees the target, the booster works, no lockout and no torpedo run, energy enough and the
## speed at the drift's floor. It only reads.
func _drift_able(ship: Ship) -> bool:
	var target := ai.target
	var seen := target != null and target.visible_to(ship.team)
	return seen and ship.can_boost and not ship.systems_off() and not ship.run_locked() and ship.energy.value > ShipFlight.DRIFT_MIN_ENERGY and ship.velocity.length() >= ShipFlight.drift_floor(ship)


## Every tick: fight the target, or fly to the goal.
func steer(ship: Ship) -> void:
	var brain := ai
	# Step 1: let go of the trigger, boost and special buttons; forget a
	# target that died or was removed.
	var c := ship.controls
	c.fire = false
	c.boost = false
	c.special = false
	c.drift = false
	if brain.target != null and (not is_instance_valid(brain.target) or not brain.target.alive):
		brain.target = null
	# An enemy mothership that has gone out of our sight (TeamState.ms_in_sight) is forgotten too, as the target
	# and as the lock, before anything aims at it. (Both are asked is_instance_valid first: the brain may still
	# hold a unit that was removed, which does not compare as set but cannot be asked its type.)
	var ts := brain.world.teams[ship.team]
	if is_instance_valid(brain.target) and brain.target is Mothership and not ts.ms_in_sight(brain.target):
		brain.target = null
	if is_instance_valid(brain.lock_target) and brain.lock_target is Mothership and not ts.ms_in_sight(brain.lock_target):
		brain.lock_target = null
	# The breadcrumb trail of free spots (PilotTrail).
	brain.flight.note_position(ship)
	# Step 2: fight, unless going home, retreating, falling back (small
	# ships), or the target is still far away. A ship that is flying an escape
	# or a retrace (PilotEscape) flies it first.
	# (A big ship with every aimed gun out leaves too: it would close in with nothing to shoot with.)
	var leaving := brain.state == "retreat" or (brain.fallback_t > 0.0 and (ship.is_small() or brain.no_gun))
	if brain.target != null and brain.state != "home" and not leaving and not target_far(ship) and not brain.flight.escape.is_active():
		fight(ship)
	else:
		# Not fighting: whatever a ship of the line's last fight left of its look at an enemy
		# broadside is over, and of a stop short of its reach.
		_expo_on = false
		_expo_hold = false
		_short = false
		_round_tid = 0
		# Retreating (or falling back): fly away, and only take shots that
		# are already in front of the nose; never turn back to fight. A Bomber
		# takes none: a torpedo run holds the heading for 1.5 s.
		if brain.run.phase != PilotRun.IDLE:
			brain.run.abandon()
		brain.flight.travel(ship, brain.goal, 160.0)
		# A ship of the line at its lane post with nothing to shoot lies across the lane, its
		# broadside up and down it.
		var across := brain.goals.post_across
		if across != Vector2.ZERO and brain.state == "lane" and not leaving and is_line(ship, brain.profile) and ship.global_position.distance_to(brain.goal) < 600.0:
			var nose := Vector2.from_angle(ship.rotation)
			c.face_point = ship.global_position + (across if nose.dot(across) >= 0.0 else -across) * 400.0
		c.aim_point = c.face_point
		if leaving and brain.target != null and ship.run_mount == null:
			var to_t := brain.target.global_position - ship.global_position
			# Big ships' turrets swing round on their own; strike craft need
			# the target already in front of the nose (within 0.25 rad), and
			# so does a big ship whose main gun is fixed (the ion frigate;
			# within 0.1 rad).
			var arc_ok := not ship.is_small() or absf(Util.ang_diff(ship.rotation, to_t.angle())) < 0.25
			if not ship.is_small() and not ship.mounts.is_empty() and ship.mounts[0].mount_type == WeaponMount.FIXED:
				arc_ok = absf(Util.ang_diff(ship.rotation, to_t.angle())) < 0.1
			if to_t.length() < PilotTargeting.main_reach(ship) and arc_ok:
				var pd := brain.targeting.part_delta(ship, brain.target)
				c.aim_point = brain.target.global_position + pd if pd != Vector2.ZERO else brain.target.global_position
				c.fire = true
				# A bolt gun takes the shot only when the line worked out for the moment the bolt
				# leaves hits (the nose turns toward the face point meanwhile).
				var bolt := bolt_main(ship)
				if bolt != null:
					c.fire = bolt_press_ok(ship, bolt, brain.target, c.face_point)
	# Step 3: a Bomber's run that this tick's decisions did not carry on is
	# cancelled, not launched (PilotRun.settle()).
	if ship.run_mount != null:
		brain.run.settle(ship)
	# The computer's drift ended (its rule, a fight left, rock avoidance): the wait starts, if the flight ever had the drift.
	if c.drift:
		_drift_flew = true
	elif _drift_from >= 0.0:
		_drift_from = -1.0
		if _drift_flew:
			_drift_free = brain.world.time + drift_wait_secs
		_drift_flew = false


## A push/assault target still far away (a mothership or turret 15,000
## off): follow the route to our goal (the standoff point) first. Far means
## more than 3,500 from its edge (mothership: its hull), or more than 2.5
## times our main reach if that is bigger. (Playtest: fight() pointed the
## nose straight at it, through the jungle and around the base, and big
## ships crawled ~30 units a second toward a siege for minutes.)
func target_far(ship: Ship) -> bool:
	var brain := ai
	var target := brain.target
	var d: float
	if target is Mothership:
		d = (target as Mothership).hull_dist(ship.global_position)
	else:
		d = ship.global_position.distance_to(target.global_position) - target.radius
	return d > maxf(3500.0, PilotTargeting.main_reach(ship) * 2.5)


## The ship's first gun when it is a bolt gun that a beam-role strike craft carries (the Lance's one
## committed bolt: a weapon with a recharge), else null. Such a ship leads its aim by the delay and
## presses only when bolt_press_ok() says the bolt would hit.
static func bolt_main(ship: Ship) -> WeaponMount:
	if ship.mounts.is_empty() or not ship.mounts[0].is_bolt:
		return null
	if not Ships.has_role(ship.hull_id, "beam"):
		return null
	return ship.mounts[0]


## Would a bolt pressed now hit `target`? Yes only when the gun works, is ready (neither its delay nor its
## recharge runs) and a line worked out for the moment the bolt leaves (the gun's delay from now)
## hits the target's hull with no rock in the way. That line starts at the gun, moved on by the
## ship's own speed, and points along the nose as it will be then: the nose turns toward
## `face_point` at the ship's own turn rate (as ShipFlight.fly() does it), no further than the delay
## allows. The target's own move over the delay is taken off the line instead of added to the
## target, so the hull's real hit shape (a circle, a capsule or a mothership's keel) answers. The hit
## is asked with no padding, so a graze that the game's own beam would still count is not taken (a
## small margin). The rock test is the field's own segment test from the gun to the predicted hit.
## `target` is passed in: a squadron's one target is not always the brain's own.
func bolt_press_ok(ship: Ship, main: WeaponMount, target: Unit, face_point: Vector2) -> bool:
	if main == null or target == null or not main.is_bolt or ship.gun_is_out(main) or not main.ready():
		return false
	var delay := float(main.def.get("delay", 0.0))
	var speed_frac := minf(1.0, ship.velocity.length() / ship.f_max) if ship.f_max > 0.0 else 0.0
	var max_turn := ship.f_turn * (1.0 - ship.f_bleed * speed_frac) * delay
	var want := Util.ang_diff(ship.rotation, (face_point - ship.global_position).angle())
	var rot := Util.wrap_angle(ship.rotation + clampf(want, -max_turn, max_turn))
	var from := ship.global_position + ship.velocity * delay + main.offset.rotated(rot)
	var length := main.reach * ship.range_mult
	var dir := Vector2.from_angle(rot + main.angle)
	var shift := target.velocity * delay
	var t := target.hit_t(from - shift, from + dir * length - shift, 0.0)
	if t < 0.0:
		return false
	# A rock on the line before the target takes the bolt, so no press.
	return not ship.world.asteroids.segment_blocked(from, from + dir * length * maxf(t, 0.01))


## The point a big ship turns its hull toward to bring its guns to bear on `tp`: the point itself for
## every hull but a ship of the line (its main guns sit on the beams), whose nearer beam is turned to
## the target instead: a spot 400 units off, in the direction of the target turned a quarter turn away
## on the side that needs the smaller turn from the nose.
static func face_toward(ship: Ship, tp: Vector2) -> Vector2:
	if not bool(ship.def.get("side_battery", false)):
		return tp
	var bearing := (tp - ship.global_position).angle()
	var best := INF
	var want := bearing
	for side in [1.0, -1.0]:
		var desired: float = bearing - float(side) * PI * 0.5
		var turn := absf(Util.ang_diff(ship.rotation, desired))
		if turn < best:
			best = turn
			want = desired
	return ship.global_position + Vector2.from_angle(want) * 400.0


## Does `ship` carry its main guns on the beams (the hull row's side_battery key)? Read for an
## enemy ship too: a yard crew's guns bear as well.
static func has_broadside(ship: Ship) -> bool:
	return bool(ship.def.get("side_battery", false))


## Is `ship` flown by the captain's rules: a ship of the line that is not flown by a yard crew of
## the Admiral's squadrons? `profile` is the profile of the brain that flies it (a bought crew's captain is
## crew_mode()).
static func is_line(ship: Ship, profile: PilotProfile) -> bool:
	return has_broadside(ship) and not (profile != null and Squads.is_crew(profile))


## Is the test option --no-crew-captains given? The same truth test as the replay header's (OrderLog.opts_word()).
static func crews_off() -> bool:
	var v: Variant = Game.opt("no-crew-captains")
	return v != null and str(v) != "false" and str(v) != "0"


## The squadron mode ("attack", "hold", "move", ...) of the captain who flies `ship` with `profile`: a bought squadron's
## crew on a ship of the line. "" for everyone else, and for every crew under --no-crew-captains.
static func crew_mode(w: World, ship: Ship, profile: PilotProfile) -> String:
	if not has_broadside(ship) or profile == null or not Squads.is_crew(profile) or crews_off():
		return ""
	var squad: Squad = w.squads.get(profile.squad_id) as Squad
	return str(squad.engine.get("mode", "")) if SquadOrders.is_bought(squad) else ""


## How many battery guns on `side` (+1 starboard, -1 port) of `ship` can fire at all: a knocked-out one does not count.
static func battery_working(ship: Ship, side: float) -> int:
	var n := 0
	for m: WeaponMount in ship.mounts:
		if m.battery and signf(m.offset.y) == side and not ship.gun_is_out(m):
			n += 1
	return n


## How many battery guns on `side` (+1 starboard, -1 port) of `ship` are ready to fire: cooled
## down, not knocked out and not held back for a Broadside charge. On a crewed ship a beam at rest does not count either.
static func battery_ready(ship: Ship, side: float) -> int:
	var n := 0
	for m: WeaponMount in ship.mounts:
		if m.battery and signf(m.offset.y) == side and m.cd <= 0.0 and not m.hold and not ship.gun_is_out(m):
			if ship.air_crew == null or m.beam_off <= 0.0:
				n += 1
	return n


## How far (world units) the shortest-reaching battery gun of `ship` reaches, times its range bonus:
## the distance within which every battery gun on a side can hit. It is the main reach when the ship
## has no battery gun. A ship of the line holds inside it, not inside its longest gun's reach.
static func battery_reach(ship: Ship) -> float:
	var r := INF
	for m: WeaponMount in ship.mounts:
		if m.battery:
			r = minf(r, m.reach * ship.range_mult)
	return r if r < INF else PilotTargeting.main_reach(ship)


## Can any battery gun of `ship` turn to the world point `p`: is `p` inside a main arc (the
## bearings from 55 to 125 degrees off the nose on either side)?
static func in_main_arc(ship: Ship, p: Vector2) -> bool:
	var rel := Util.wrap_angle((p - ship.global_position).angle() - ship.rotation)
	for m: WeaponMount in ship.mounts:
		if m.battery and m.in_swing(rel, 0.0):
			return true
	return false


## Do the main guns of the ship of the line `e` bear on the world point `p` now: `p` is within the
## reach of `e`'s main guns and inside one of its main arcs? (A geometry test: `e`'s turrets swing
## on their own, so a point inside an arc is one they can reach.)
static func bears_on(e: Ship, p: Vector2) -> bool:
	return has_broadside(e) and e.global_position.distance_to(p) <= PilotTargeting.main_reach(e) and in_main_arc(e, p)


## Does a point defence gun of `ship` cover the bearing `rel` (radians off the nose)?
static func pd_covers(ship: Ship, rel: float) -> bool:
	for m: WeaponMount in ship.mounts:
		if m.mount_type == WeaponMount.AUTO and m.id.begins_with("pd_") and m.in_swing(rel, 0.0):
			return true
	return false


## The point `p` turned about `centre` by `ang` radians, keeping its distance from `centre`.
static func spread_about(centre: Vector2, p: Vector2, ang: float) -> Vector2:
	return centre + (p - centre).rotated(ang)


## Which side of the lane a ship of the line takes at a siege: +1.0 for the Admiral's ship and for an even
## seat number, -1.0 for an odd one. The two computer captains of a team sit in seats 1 and 5, both odd, so
## the Admiral's ship takes the other side of the enemy mothership from its captain.
static func siege_side(ship: Ship) -> float:
	if ship.profile == null or ship.profile.role == "admiral":
		return 1.0
	return 1.0 if ship.profile.slot % 2 == 0 else -1.0


## The point from which the line of sight to `tp` is exactly `alpha` radians off the heading toward the
## point, when the ship is at `ship_pos`: it lies beside `tp`, at right angles to the line from `tp`
## to the ship, on the side given by `side` (+1 puts the target on the starboard side of the
## heading). Worked out again every tick it keeps the course `alpha` off the line of sight.
static func slant_point(ship_pos: Vector2, tp: Vector2, side: float, alpha: float) -> Vector2:
	var away := ship_pos - tp
	var d := away.length()
	if d < 1.0:
		return ship_pos
	var n := (away / d).rotated(side * PI / 2.0)
	return tp + n * d * tan(alpha)


## Choose the side (+1 starboard, -1 port) to turn toward `tp`. With guns knocked out on unequal numbers: never a side with none
## while the other has some, else the working guns against the turn (GUN_TURN radians are worth one gun). Then, as with all guns
## working: the side with more guns ready, then the side with the fuller shield, then the side that needs the smaller turn from the
## nose. A shield difference under 1.0 is a tie.
func _pick_side(ship: Ship, tp: Vector2) -> float:
	var bearing := (tp - ship.global_position).angle()
	var turn_stbd := absf(Util.ang_diff(ship.rotation, bearing - PI * 0.5))
	var turn_port := absf(Util.ang_diff(ship.rotation, bearing + PI * 0.5))
	var work_stbd := battery_working(ship, 1.0)
	var work_port := battery_working(ship, -1.0)
	if work_stbd != work_port:
		if work_stbd == 0 or work_port == 0:
			return 1.0 if work_port == 0 else -1.0
		var score := float(work_stbd - work_port) - (turn_stbd - turn_port) / GUN_TURN
		if absf(score) > 0.001:
			return 1.0 if score > 0.0 else -1.0
	var ready_stbd := battery_ready(ship, 1.0)
	var ready_port := battery_ready(ship, -1.0)
	if ready_stbd != ready_port:
		return 1.0 if ready_stbd > ready_port else -1.0
	if ship.shields != null:
		var zone_stbd := ship.shields.values[Rules.ZONE_RIGHT]
		var zone_port := ship.shields.values[Rules.ZONE_LEFT]
		if absf(zone_stbd - zone_port) >= 1.0:
			return 1.0 if zone_stbd > zone_port else -1.0
	return 1.0 if turn_stbd <= turn_port else -1.0


## A ship of the line's attack on its target: close in on a slant, start turning its side to the
## target early (a quarter turn takes time at speed), and hold the side across the target once it is
## in reach. `tp` is the point to shoot at, `d` the distance to it and `hold` the spot the plain
## rule would fly to. It sets the ship's thrust and the face point; fight() sets the aim and the fire.
func _steer_line(ship: Ship, target: Unit, tp: Vector2, d: float, hold: Vector2) -> void:
	var brain := ai
	var c := ship.controls
	var pos := ship.global_position
	var reach_o := battery_reach(ship)
	var gap := d - target.hit_radius() - reach_o
	last_gap = gap
	last_gap_tick = brain.world.tick_count
	last_hold_gap = hold.distance_to(tp) - target.hit_radius() - reach_o
	last_tp = tp
	# On the road (Ship.slip) time the turn with the ordinary top speed: at the road's speed it starts far too early.
	var speed := minf(ship.velocity.length(), ship.f_max_plain) if ship.slip else ship.velocity.length()
	var lead := speed * brain.flight.line_quarter_turn_s(ship) + TURN_MARGIN
	# A new target: choose the side again and start from the approach.
	var tid := target.get_instance_id()
	if tid != _side_for:
		_side_for = tid
		_side = _pick_side(ship, tp)
		_phase = PHASE_APPROACH
		_short = false
	# Under an enemy broadside: the hull shows its side to that enemy, not to the target, for as long as
	# the enemy's guns bear on us (the look clears the flags).
	_look_exposure(ship)
	if _expo_on and not _expo_hold and absf(Util.ang_diff(ship.rotation, (_expo_at - pos).angle())) <= PI / 4.0:
		_expo_hold = true
		_side = _pick_side(ship, _expo_at)
	var show_at := _expo_at if _expo_hold else tp
	# A beam whose last gun was knocked out is not held: choose again at once.
	if battery_working(ship, _side) == 0 and battery_working(ship, -_side) > 0:
		_side = _pick_side(ship, show_at)
	# The phase: hold well inside the battery reach (and until the gap to it is over zero), and turn when inside
	# that reach or under a broadside (the nose is never turned in under one). Outside it, turn when the turn-in
	# distance is reached and the ship still closes. One that has stopped short approaches until it is just inside
	# the reach and then holds at once: the hold brakes on the nose's line and shows the side without flying anywhere.
	# A station outside the reach (a post, a ring, a waypoint) is never left for this: the captain turns side on at
	# it as before, and flies back to it nose first when it is far off. A target that has got far off starts a new
	# approach.
	var closing := ship.velocity.dot((tp - pos).normalized())
	var stays := last_hold_gap > 0.0
	# A mothership's hull across the line is no station: the guns do not reach through it, so fly round it and turn
	# side on once the line is free. (At a station outside the reach, and under an enemy broadside, the side stays shown.)
	# A hold at the edge of the reach: a target that steps just outside must not cost the broadside, so for a short while our
	# own hull is still no hull and the hold is kept (the nose cannot be pushed at the target through it). One that stays
	# outside is flown round to.
	if gap <= 0.0:
		_in_reach_at = brain.world.time
	var edge := _phase == PHASE_HOLD and gap > 0.0 and gap <= reach_o * HOLD_KEEP and brain.world.time - _in_reach_at < EDGE_KEEP_SECS
	var kept := false
	if not stays and not _expo_hold:
		var wall := _hull_between(ship, target, pos, tp, gap <= 0.0 or edge)
		kept = edge and wall == null and _hull_between(ship, target, pos, tp, false) != null
		if wall != null:
			if brain.world.time - _blocked_at > ROUND_FORGET:
				_round_tid = 0
			_blocked_at = brain.world.time
			_short = false
			_phase = PHASE_APPROACH
			last_goal_kind = 2
			last_goal_pos = _way_round(wall, ship, tp)
			brain.flight.travel(ship, last_goal_pos, ROUND_STOP, false)
			return
	if stays or gap > lead * SLANT_ZONE:
		_short = false
	if gap <= -reach_o * HOLD_KEEP or ((gap <= 0.0 or kept) and _phase == PHASE_HOLD) or (_short and gap <= -reach_o * SHORT_IN):
		_short = false
		_phase = PHASE_HOLD
	elif _expo_hold or (not _short and (gap <= 0.0 or ((gap <= lead or _phase == PHASE_TURN) and (closing > CLOSE_MIN or stays)))):
		_phase = PHASE_TURN
	else:
		_short = _short or (not stays and gap <= lead * SLANT_ZONE and (gap <= lead or _phase == PHASE_TURN))
		_phase = PHASE_APPROACH
	if _phase == PHASE_HOLD:
		# Reposition only with no target in reach: here just stop closing and show the side.
		# (Reverse pushes away from the target only while the nose leans toward it.)
		c.forward = -0.6 if ship.velocity.dot((tp - pos).normalized()) > 60.0 and Vector2.from_angle(ship.rotation).dot(tp - pos) > 0.0 else 0.0
		c.strafe = 0.0
		_face_side(ship, show_at)
	elif _phase == PHASE_TURN:
		brain.flight.travel(ship, hold, 200.0, false)
		# A station outside the reach that is far off, with the target out of reach too: keep travel()'s nose and fly there, as fight()
		# does for the other big ships (side on there is no push toward it, so the ship would lie still while the target is in sight).
		if _expo_hold or gap <= 0.0 or last_hold_gap <= 0.0 or pos.distance_to(hold) <= STATION_NEAR:
			_face_side(ship, show_at)
	elif _short and brain.world.asteroids.segment_hit(pos, tp, ship.radius + 8.0).is_empty():
		# Stopped short, the way clear: nose on the target and push. (travel() to a spot this near makes a heavy
		# hull weave round it, and the slant would first turn it away.)
		last_goal_kind = 2
		last_goal_pos = tp
		c.face_point = tp
		c.forward = 1.0 if absf(Util.ang_diff(ship.rotation, (tp - pos).angle())) < PilotFlight.CRUISE_CONE else 0.0
		c.strafe = 0.0
		# This push does not go through travel(), so the hulls and rocks are looked out for here, last.
		brain.flight.avoid_rocks(ship)
	else:
		_approach(ship, tp, gap, lead, hold)


## The mothership (either side's, never `target` itself) whose hull, widened by up to half the ship's radius, lies across the straight
## line from `pos` to `tp`, or null. A captain does not push or shoot along such a line. With the target in reach
## (`in_reach`) our own mothership is no hull: our shots pass through it.
func _hull_between(ship: Ship, target: Unit, pos: Vector2, tp: Vector2, in_reach: bool) -> Mothership:
	hull_asks += 1
	for t in 2:
		var ms := ai.world.mothership(t)
		if ms == null or not ms.alive or ms == target or (in_reach and t == ship.team):
			continue
		# A cheap test first, with the same answer (as in PilotFlight.avoid_hulls()): no point of a hull is farther from its
		# centre than half_len + beam / 2, so a line that stays farther off than that plus the widest pad misses it.
		var far := ms.half_len + ms.beam * 0.5 + ship.radius * 0.5 + 1.0
		if Util.closest_on_segment(ms.global_position, pos, tp).distance_squared_to(ms.global_position) > far * far:
			continue
		hull_tests += 1
		# The pad is half the ship's radius, and never so wide that an end of the line already lies inside it: a target (or a
		# ship) near a hull would else count as hidden from everywhere. (With the whole radius a captain could stop off the
		# end of a hull and count the line to a target close along the far side as blocked for good.)
		var pad := clampf(minf(ms.hull_dist(tp), ms.hull_dist(pos)) - 1.0, 0.0, ship.radius * 0.5)
		if ms.hit_t(pos, tp, pad) >= 0.0:
			return ms
	return null


## The point to fly to so as to get round the hull of `ms`, which lies across the line from `ship` to `tp`: a corner off one
## end of the hull, on the target's side once the way there is clear of the hull by half the ship's radius, else on the side
## the ship goes round on (from off the near tip, first a point out beside that tip). The end is the one with the shorter way
## among those where the target is seen from the place the ship stops at. (The flight's own hull avoidance does nothing
## while the brain's goal is near the hull, and the spot the plain rule would fly to can lie in front of the hull or inside
## it.)
func _way_round(ms: Mothership, ship: Ship, tp: Vector2) -> Vector2:
	var along := ms.keel_arrow().normalized()
	var across := along.orthogonal()
	var off := ms.beam * 0.5 + ship.radius + ROUND_CLEAR
	var out := ms.half_len + off + ROUND_PAST
	var pos := ship.global_position
	var mid := ms.global_position
	var a := mid + along * out
	var b := mid - along * out
	# At an end's far corner, the one on the target's side, the target is to be seen: from a place that the hull hides it
	# from, a captain would wait there for good.
	var beside := across * (signf((tp - mid).dot(across)) * off)
	# The end is chosen once for a target and a hull, else a target that patrols behind it turns the ship to and fro. It is
	# chosen anew only at its far corner with the line still blocked, there at most once a second (a target that moves a
	# little and stands must not hold the ship there): the ship then turns to the other end when that one sees the target
	# and this one does not.
	var known := _round_tid == _side_for and _round_ms == ms.get_instance_id()
	var there := known and pos.distance_to(mid + along * (_round_end * out) + beside) <= ROUND_ARRIVED
	if not known or (there and ai.world.time - _round_asked >= ROUND_ASK):
		_round_asked = ai.world.time
		_round_tid = _side_for
		_round_ms = ms.get_instance_id()
		var way_a := pos.distance_to(a) + a.distance_to(tp) + (0.0 if _sees(ms, ship, a + beside, tp) else ROUND_HIDDEN)
		var way_b := pos.distance_to(b) + b.distance_to(tp) + (0.0 if _sees(ms, ship, b + beside, tp) else ROUND_HIDDEN)
		_round_end = 1.0 if way_a <= way_b else -1.0
		# The side is chosen with the end: the one the ship and the target lie on, taken together.
		_round_side = -1.0 if (pos - mid).dot(across) + (tp - mid).dot(across) < 0.0 else 1.0
	var end := _round_end
	# Off the near tip the side is the one chosen: asked of the ship's place, it would turn over every time the ship crossed
	# the keel line, and hold it at the tip. Once past that tip the ship has a side of the hull, and that one is kept.
	var past := (pos - mid).dot(along) * end >= -ms.half_len
	if past:
		_round_side = -1.0 if (pos - mid).dot(across) < 0.0 else 1.0
	# The corner on the target's side, once it can be flown to straight. (Turning back to our own side's corner whenever the
	# line to the target grazed the end cap made a captain circle there behind a target that flies off.)
	var far := mid + along * (end * out) + beside
	if ms.hit_t(pos, far, ship.radius * 0.5) < 0.0:
		return far
	var on := mid + along * (end * out) + across * (_round_side * off)
	# Off the near tip the straight way to that corner runs into the hull, and a ship flown at it only slides round the tip:
	# it is flown out beside the tip first, till the way to the corner is clear.
	if not past and ms.hit_t(pos, on, ship.radius * 0.5) >= 0.0:
		return mid - along * (end * ms.half_len) + across * (_round_side * (off + ROUND_PAST))
	return on


## Is `tp` to be seen past the hull of `ms` from where the flight to `corner` stops, ROUND_STOP short of it on the straight
## way from the ship (the ship's own place when it is nearer than that): the same test and pad as _hull_between()'s.
func _sees(ms: Mothership, ship: Ship, corner: Vector2, tp: Vector2) -> bool:
	var from := corner + (ship.global_position - corner).limit_length(ROUND_STOP)
	var pad := clampf(minf(ms.hull_dist(tp), ms.hull_dist(from)) - 1.0, 0.0, ship.radius * 0.5)
	return ms.hit_t(from, tp, pad) < 0.0


## Is the caster's crew too thin for its own cast to mend it, on a ship the damage rule flies (not a bought one)?
func _mends_others_only(ship: Ship) -> bool:
	return HurtRule.minds(ship) and ship.air_crew != null and not ship.air_crew.can_repair()


## Is Emergency Repair worth casting on a ship that dies by function: something to mend on itself. Under the crew that
## may repair its own ship the cast does nothing for the caster, so then only a friendly neighbour inside its reach
## counts, as the last think found it.
func _emergency_worth(ship: Ship) -> bool:
	return _mate_hurt if _mends_others_only(ship) else ship.repair.needs(ship)


## The search for that neighbour, made at each think (not at every tick).
func look_mates(ship: Ship) -> void:
	_mate_hurt = String(ship.def.get("special", "")) == "emergency_repair" and _mends_others_only(ship) and _hurt_mate(ship)


## Is there a friendly ship or building inside the cast's reach with something to mend?
func _hurt_mate(ship: Ship) -> bool:
	# (650: the reach of the cast, ShipAbilities.)
	for u: Unit in ai.world.unit_hash.query(ship.global_position, 650.0, []):
		if u == ship or u.team != ship.team or not u.alive or u.global_position.distance_to(ship.global_position) >= 650.0:
			continue
		if u.by_function:
			if (u as Ship).repair.needs(u as Ship):
				return true
		elif (u.kind == Unit.K_SHIP or (u.is_structure() and u.kind != Unit.K_TURRET)) and u.hull < u.hull_max:
			return true
	return false


## Forget the enemy broadside last looked at, so that the next fight looks afresh.
func forget_exposure() -> void:
	_expo_t = 0
	_expo_on = false
	_expo_hold = false


## Every EXPOSE_EVERY ticks (the first look is on the first tick) look for the nearest visible enemy ship
## of the line within EXPOSE_R whose main guns bear on us, and keep the answer (_expo_on and where it
## was, _expo_at) until the next look. A look that finds none clears _expo_on and _expo_hold. Only enemies
## our team can see are read, as everywhere in the pilot's choices.
func _look_exposure(ship: Ship) -> void:
	_expo_t -= 1
	if _expo_t > 0:
		return
	_expo_t = EXPOSE_EVERY
	var pos := ship.global_position
	var best := INF
	var found := false
	for u: Unit in ai.world.ship_hash.query(pos, EXPOSE_R, _scratch):
		if u.kind != Unit.K_SHIP or not u.alive or u.team == ship.team or u.team == Rules.NEUTRAL:
			continue
		if not u.visible_to(ship.team):
			continue
		if u is Ship and bears_on(u as Ship, pos) and pos.distance_to(u.global_position) < best:
			best = pos.distance_to(u.global_position)
			_expo_at = u.global_position
			found = true
	_expo_on = found
	if not found:
		_expo_hold = false


## The approach of _steer_line(): inside SLANT_ZONE times the turn-in distance fly a near point on the
## slant (when it is on the open lane with no rock on the way), else fly to the hold spot as the plain
## rule does. The nose is the one travel() chose.
func _approach(ship: Ship, tp: Vector2, gap: float, lead: float, hold: Vector2) -> void:
	var brain := ai
	var pos := ship.global_position
	last_goal_kind = 2
	last_goal_pos = hold
	if gap <= lead * SLANT_ZONE:
		var sp := slant_point(pos, tp, _side, SLANT)
		var carrot := pos + (sp - pos).normalized() * minf(SLANT_CARROT, pos.distance_to(sp))
		# Nor is the slant flown to a point from which a hull hides the target: flown, it would lead back behind the hull just
		# gone round, and the captain would circle between the two.
		if brain.world.map.in_open_lane(carrot) and brain.world.asteroids.segment_hit(pos, carrot, ship.radius + 8.0).is_empty() \
				and _hull_between(ship, brain.target, carrot, tp, gap <= 0.0) == null:
			last_goal_kind = 1
			last_goal_pos = carrot
			brain.flight.travel(ship, carrot, 200.0, false)
			return
	brain.flight.travel(ship, hold, 200.0, false)


## Turn the hull so the target at `at` sits on the chosen side's beam: inside BEAM_BAND of that the
## heading is kept (the turn is made once), outside it the face point is the beam spot. The side is
## chosen again only when the turn to it is more than a quarter circle and SIDE_KEEP.
func _face_side(ship: Ship, at: Vector2) -> void:
	var pos := ship.global_position
	var bearing := (at - pos).angle()
	var want_nose := bearing - _side * PI / 2.0
	var err := absf(Util.ang_diff(ship.rotation, want_nose))
	if err > PI / 2.0 + SIDE_KEEP:
		_side = _pick_side(ship, at)
		want_nose = bearing - _side * PI / 2.0
		err = absf(Util.ang_diff(ship.rotation, want_nose))
	if err <= BEAM_BAND:
		ship.controls.face_point = pos + Vector2.from_angle(ship.rotation) * 400.0
	else:
		ship.controls.face_point = pos + Vector2.from_angle(want_nose) * 400.0


## Fly the attack on the brain's target (see HOW IT WORKS at the top).
func fight(ship: Ship) -> void:
	var brain := ai
	var c := ship.controls
	var target := brain.target
	# Step 1: where the target is. For a mothership, the closest point on
	# its spine (the line from bow to stern).
	var tp := target.global_position
	if target is Mothership:
		tp = Util.closest_on_segment(ship.global_position,
			target.global_position + Vector2.from_angle(target.rotation) * (target as Mothership).half_len,
			target.global_position - Vector2.from_angle(target.rotation) * (target as Mothership).half_len)
	var d := ship.global_position.distance_to(tp)
	# Step 2: our first gun's shot speed and reach (1,200 and 700 if we
	# have no gun).
	var main := ship.mounts[0] if not ship.mounts.is_empty() else null
	var speed := float(main.def.get("speed", 1200.0)) if main != null else 1200.0
	var reach := (main.reach * ship.range_mult) if main != null else 700.0
	# Step 3: aim ahead of the target (lead). Weaker pilots aim a little
	# off: an error of up to 0.06 rad at skill 0.5, swinging slowly back and
	# forth over time (a sine wave).
	var lead := Util.lead_point(ship.global_position, ship.velocity * 0.35, tp, target.velocity, speed)
	# A beam hits at once, so there is nothing to lead: aim straight at the
	# target. Every turret gets this one aim point, so it holds for all of the
	# ship's turrets when the first gun is a beam (the battlecruiser's heavy
	# cannon fires without lead; its two ion turrets are beams).
	if main != null and main.is_beam:
		lead = tp
	# A bolt gun's bolt leaves a moment after the press, so the nose tracks where the target will
	# be then: its own move over the delay.
	var bolt := bolt_main(ship)
	if bolt != null:
		lead = tp + target.velocity * float(bolt.def.get("delay", 0.0))
	var err := (1.0 - brain.skill) * 0.12 * sin(brain.world.time * 1.3 + float(brain.profile.slot))
	var aim := ship.global_position + (lead - ship.global_position).rotated(err)
	# A strike craft at a big ship with parts aims at the part it picked (PartAim), not at the middle.
	var part_off := brain.targeting.part_delta(ship, target)
	c.aim_point = aim + part_off if part_off != Vector2.ZERO else aim
	if ship.size_class >= Rules.SIZE_MEDIUM:
		# Big ships: turrets aim; the hull holds its station facing the enemy.
		c.face_point = face_toward(ship, tp) if d > 200.0 else ship.global_position + Vector2.from_angle(ship.rotation) * 400.0
		# Where to hold: for a push, the standoff point (goal); if our goal
		# is far from the target (more than 60% of our reach), the goal;
		# otherwise a spot at 75% of our reach from the target, on our side.
		var hold: Vector2
		if brain.intent == "push":
			# goal is already the standoff point for the structure.
			hold = brain.goal
		elif brain.goal.distance_to(tp) > reach * 0.6:
			hold = brain.goal
		else:
			hold = tp + (ship.global_position - tp).normalized() * reach * 0.75
		last_station = hold
		if is_line(ship, brain.profile) or crew_mode(brain.world, ship, brain.profile) == "attack":
			_steer_line(ship, target, tp, d, hold)
		else:
			brain.flight.travel(ship, hold, 200.0, false)
			# Far from the hold point (more than 500), keep the nose that travel()
			# chose (its thrust was worked out for it) and let the turrets aim.
			# The ion frigate's beam is fixed, so it turns to the target as soon as
			# the target is in reach.
			var far_hold := ship.global_position.distance_to(hold) > 500.0
			if not (far_hold and (not Ships.has_role(ship.hull_id, "fixed_beam") or d > reach + target.hit_radius())):
				c.face_point = face_toward(ship, tp)
		c.fire = d < reach + target.hit_radius()
		# A FIXED main gun (the ion frigate's burst beam) only starts when
		# the nose points at the target: one trigger pull commits the ship to
		# a whole 2 s burst.
		var fixed_main := main != null and main.mount_type == WeaponMount.FIXED
		if fixed_main and c.fire:
			var mp := main.world_pos()
			var tol := asin(clampf((target.hit_radius() + 2.0) / maxf(mp.distance_to(tp), 1.0), 0.0, 1.0)) + 0.02
			if absf(Util.ang_diff(ship.rotation, (tp - mp).angle())) > tol:
				c.fire = false
		# Use the special in reach (a logistics ship saves its emergency
		# repair, which heals allies nearby, until its own hull is below
		# 70%; a ship that dies by function also only while there is something to mend on it).
		# With a fixed main gun it goes off together with the burst.
		if ship.special_ready() and d < reach:
			c.special = String(ship.def.get("special", "")) != "emergency_repair" or (ship.hull_frac() < 0.7 and (not ship.by_function or _emergency_worth(ship)))
			if fixed_main:
				c.special = c.fire
		# No Broadside from a side with no working main gun: the charge would be spent on nothing.
		if c.special and String(ship.def.get("special", "")) == "broadside" and battery_working(ship, float(ship.side_of(c.aim_point))) == 0:
			c.special = false
		return
	# A target hidden behind rocks: hold fire (a shot would only hit the
	# rock), and once it has stayed hidden for 3 s give it up for 6 s (the
	# brain picks another target, or goes back to its station).
	var hidden := brain.flight.target_hidden(ship, tp, target.get_instance_id())
	if hidden and brain.flight.hidden_t > 3.0:
		brain.skip_id = target.get_instance_id()
		brain.skip_until = brain.world.time + 6.0
		brain.target = null
		brain.lock_target = null
		brain.flight.hidden_t = 0.0
		brain.flight.travel(ship, brain.goal, 160.0, false)
		c.aim_point = c.face_point
		return
	# A rock between us and a target that is not close: flying straight at it,
	# as the code below does, only pins the ship against the rock (the lane
	# walls). Go the way round instead: travel() to the goal, which is the
	# stand-off point for a push or a hunt and our station otherwise. Close to
	# the target the dogfight goes on, a rock that near can be flown round.
	if hidden and d > HIDDEN_CLOSE:
		brain.flight.travel(ship, brain.goal, 160.0, false)
		c.aim_point = c.face_point
		return
	# How far (in radians) the nose is from the aim point.
	var ang_err := absf(Util.ang_diff(ship.rotation, (aim - ship.global_position).angle()))
	match Ships.has_role(ship.hull_id, "torpedo"):
		true:
			# Torpedo runs: fly to a launch distance well inside the torpedo's
			# reach, line the nose up on the lead point, hold fire for the
			# wind-up with the heading locked, then break off (PilotRun).
			brain.run.fly(ship, target, tp, d, reach)
		_:
			# Dogfight: close to within 90% of our reach, then creep in at
			# 30% thrust while sliding sideways; back off when closer than
			# 60% of the "desired" distance (55% of our reach, 60% in a
			# lance), i.e. about a third of our reach.
			c.face_point = aim
			# The hull's role and special, each asked once.
			var beam := Ships.has_role(ship.hull_id, "beam")
			var special_name := String(ship.def.get("special", ""))
			var desired := reach * (0.6 if beam else 0.55)
			if d > reach * 0.9:
				# Out of reach: full ahead (boost when far and lined up).
				c.forward = 1.0
				c.boost = d > reach * 1.8 and ang_err < 0.25
				c.strafe = 0.0
			elif d < desired * 0.6:
				# Too close: back off while sliding.
				c.forward = -0.5
				c.strafe = brain.orbit
			else:
				c.forward = 0.3
				c.strafe = brain.orbit * 0.8
			if bolt != null:
				# A bolt gun presses only for a hit: ready, in reach, not hidden, and the line
				# worked out for the moment the bolt leaves hits with no rock on it. The press is
				# fresh by itself: while the delay or the recharge runs the gun is not ready, so
				# the trigger is let go on the next tick.
				c.fire = d < reach + target.hit_radius() and not hidden and bolt_press_ok(ship, bolt, target, c.face_point)
			else:
				c.fire = d < reach + target.hit_radius() and ang_err < (0.2 if beam else 0.16)
			# Fighters snap-turn when the target is far off the nose (more
			# than 1.2 rad) and within 600; scouts ping (reveal enemies)
			# when within 1,500.
			if special_name == "snap" and ang_err > snap_off_nose and d < 600.0:
				c.special = ship.special_ready()
			if special_name == "ping":
				c.special = ship.special_ready() and d < 1500.0
			# The break turn (see break_on()). It sits last in the arm so it overrides the face point, the
			# range rules, the fire line and the special rules above. A small craft that is behind us, within
			# 1.2 times our reach, with its nose on us, starts a break when none is running and the cooldown is
			# over; for BREAK_SECS the face point is across the line to it on the side picked at the start,
			# at full thrust and boost (a Fighter may drift instead, below), with no fire and no special (never the Snap turn).
			var now := brain.world.time
			var to_t := tp - ship.global_position
			if (now >= _break_until and now >= _break_cool_until and not hidden
					and ship.is_small() and target is Ship and (target as Ship).is_small()
					and d <= reach * BREAK_REACH
					and absf(Util.ang_diff(ship.rotation, to_t.angle())) > BREAK_BEHIND
					and absf(Util.ang_diff(target.rotation, (-to_t).angle())) < BREAK_NOSE
					and break_on(brain)):
				_break_side = 1.0 if brain.orbit > 0.0 else -1.0
				_break_until = now + BREAK_SECS
				_break_cool_until = _break_until + BREAK_COOLDOWN
			# How far the nose is from the face point: the aim point's error from above, unless a break moves the face point.
			var nose_err := ang_err
			if now < _break_until:
				c.face_point = ship.global_position + Vector2.from_angle(to_t.angle() + _break_side * PI * 0.5) * BREAK_AIM
				c.forward = 1.0
				c.strafe = 0.0
				c.boost = true
				c.fire = false
				c.special = false
				nose_err = absf(Util.ang_diff(ship.rotation, (c.face_point - ship.global_position).angle()))
			# The computer Fighter's drift (_drift_wanted()). Attack: the target behind it and near, and the Snap not ready. Escape: in a
			# break turn the drift brings the nose to the break's face point. Either way W is let go, with no boost and no slide of its own
			# (rock avoidance may still slide it); when the drift ends inside a break, the break's own full thrust and boost stand again.
			var why := nose_err > drift_stop_err
			if now >= _break_until:
				why = ang_err > snap_off_nose and d < drift_range and not (special_name == "snap" and ship.special_ready())
			if _drift_wanted(ship, nose_err, why):
				c.drift = true
				c.forward = 0.0
				c.strafe = 0.0
				c.boost = false
	# No shots into the rock between us and a hidden target (and no focus
	# shot spent on it).
	if hidden:
		c.fire = false
		if String(ship.def.get("special", "")) in ["focus"]:
			c.special = false
	# Step 4: don't fly into rocks while dogfighting (PilotFlight).
	brain.flight.avoid_rocks(ship)
	# Rock avoidance may have asked for the engine: a drift needs W and S let go, as the human's does, so it ends.
	if c.drift and absf(c.forward) > ShipFlight.DRIFT_W_BAND:
		c.drift = false
	# Step 5: a ship that pushes forward and does not move is pinned against a
	# rock. travel()'s stuck timer does not run in a fight, so PilotFlight
	# watches for it here; the ship is then stalled (it flies back along its
	# track) and gives the target up for 6 s, as for a hidden one.
	if brain.flight.watch_pinned(ship):
		brain.skip_id = target.get_instance_id()
		brain.skip_until = brain.world.time + 6.0
		brain.target = null
		brain.lock_target = null

class_name SquadronBrain
extends WingmanAI
## WHAT THIS IS: the brain of one ship of a bought squadron. It flies what the squadron's think (SquadronThink)
## decided and nothing more: the guide (the first living ship) flies to the anchor, the other ships fly the slots
## round the guide (or round the charge in an escort), and the ship fights the one target of the squadron while it
## stays inside its leash. It never goes shopping (it is not in World.pilot_ai) and decides nothing about retreating or
## docking: the squadron's think does (SquadronThink with DockRefit, which docks the ship from outside); in a Retreat it
## flies the route home without turning for the enemy and fires by the squadron's fire setting. It scans nothing itself.
##
## HOW IT WORKS: it is a WingmanAI whose thinking and steering are replaced (the wingman's route finding and
## slot-flying are reused: the velocity rule near a slot, the route finder past rocks). Every tick it asks whether it
## is its turn: it steers on every second tick and thinks about itself every 15 ticks (a turret that hunts it
## makes a small or medium ship step away for 2.5 seconds, unless the squadron stands under a Move, Hold or Stop
## order: then it stands firm). A steer reads the plan the squadron wrote in its record's engine notes: the target, the
## leash, the slot. On a Move the leading ship shoots on its way at the squadron's target when the leash refuses the
## fight, without turning for it. An Attack order is flown with the pilot brain's own steering (the standoff point of the unit,
## the mothership too). With no target for RESUME_TICKS ticks the ships go back to their slots; sooner they stand
## still. While a member is catching up the guide flies at SquadronRules.CATCH_THROTTLE of the throttle. The brain
## draws one random number when it is made (the parent's constructor), so a match with bought ships has its own
## baseline.
##
## WHO USES IT: Arrivals attaches one to each ship of a squadron whose brain value is "squad"; PilotAI asks
## holds_position() before it steps away from a turret; tests/squad_check.gd.

## The share of the ship's braking push the closing speed may use (the rest is room for error).
const BRAKE_SHARE := 0.5
## Until this tick the ship steps away from the turret that hunted it (-1: not stepping away).
var evade_until := -1
## The ship that steers now (its unit id), for the place-velocity and heading questions.
var _me_uid := 0
## The notes' mode, guide and anchored as the steer now running read them, handed to _fly_to() while `_told` is true. Off
## that steer (a call by hand) _fly_to() reads the notes itself.
var _told := false
var _mode := ""  # The notes' "mode".
var _guide := -1  # The notes' "guide" (-1: none).
var _anchored := false  # The notes' "anchored".
## Where the ship was going when it was stopped on the last leg of its road (INF: it was not; sight_pad()).
var _pin_to := Vector2.INF
## The order the ship flew when it was stopped: the very record, so that a new order is told from it.
var _pin_order: Dictionary = {}


## Make the brain for crew profile `p` at the stand-in's skill.
func _init(w: World, p: PilotProfile) -> void:
	super(w, p)
	skill = AiSet.value(p.team, "crew_skill", RtsHulls.STANDIN_SKILL)


## Give `ship` (flown by a crew of `squad`) the squadron brain.
static func attach(world: World, ship: Ship, squad: Squad) -> SquadronBrain:
	var ai := SquadronBrain.new(world, ship.profile)
	ai.sq = squad
	ai._reset_after_launch()
	ai.route_goal = Vector2.INF
	ship.controls.assist = true
	ship.controller = ai
	return ai


## The squadron record this ship belongs to (found again after a merge moved the ship to another record).
var sq: Squad = null


## Does p fly a crew whose squadron stands under a Move, Hold or Stop order (new brain) or a Move or Hold order
## (stand-in)? Then the ship does not step away from a turret that hunts it. False for a pilot, for a crew with no
## order and for an Attack or Retreat order.
static func holds_position(w: World, p: PilotProfile) -> bool:
	if p == null or not p.is_crew:
		return false
	var squad: Squad = w.squads.get(p.squad_id) as Squad
	if squad == null:
		return false
	if squad.brain == SquadronRules.BRAIN_SQUAD:
		return SquadronThink.stands_firm(squad)
	return Standin.holds_position(w, p)


## Keep where this ship was going, and under which order, when it was stopped on the last leg of its road. Only a stop on
## the way to the ordered point counts: a follower stopped on the way to its place by a leader that is far from the point
## says nothing about the road to it.
func pinned_on_last_leg(to: Vector2) -> void:
	if str(sq.order.get("target_kind", "")) != "point" or SquadronThink.point_of(sq.order.get("target")).distance_to(to) > 600.0:
		return
	_pin_to = to
	_pin_order = sq.order


## A ship of a squadron that flies to a point a person ordered it to by a Move or a Hold (not the Deputy) may end its road
## at a dot that sees it (PilotAI.sight_pad()), but only after it was stopped on the last leg of the road it had: a Move
## that works is flown as ever. A goal more than 600 from the one it was stopped on the way to (the hold of a blocked
## squadron) takes the short road and keeps the stop; a new order or arriving forgets it (update()), and a docked or dead
## ship takes its brain with it. Not in a fight, not while it steps away from a turret, and under no other order.
func sight_pad(ship: Ship, to: Vector2) -> float:
	if _pin_to == Vector2.INF or _pin_to.distance_to(to) > 600.0:
		return -1.0
	var kind := str(sq.order.get("kind", ""))
	if int(sq.order.get("person", 0)) != 1 or (kind != OrderKinds.MOVE and kind != OrderKinds.HOLD) or str(sq.order.get("target_kind", "")) != "point":
		return -1.0
	if target != null or world.tick_count < evade_until or not SquadronThink.dot_rules(world, profile.team):
		return -1.0
	return ship.radius + RouteGraph.ENTRY_MARGIN


## Every tick while flying (the ship calls it through its controller): think about itself now and then, steer on
## every second tick (every tick during a Bomber's torpedo run).
func update(ship: Ship, _dt: float) -> void:
	if sq == null or sq.id != profile.squad_id:
		sq = world.squads.get(profile.squad_id) as Squad
	if sq == null:
		return
	var tick := world.tick_count
	# A new order, or arriving, forgets the stop: the next road is the short one again. Every tick, so that an order that
	# comes and goes between two roads (a Ctrl order) counts too.
	if _pin_to != Vector2.INF and (not is_same(_pin_order, sq.order) or ship.global_position.distance_to(_pin_to) <= SquadronRules.ANCHOR_NEAR):
		_pin_to = Vector2.INF
	var thought := tick % SquadronRules.THINK_EVERY == ship.uid % SquadronRules.THINK_EVERY
	if thought:
		_think_ship(ship)
	if thought or (tick + ship.uid) % STEER_EVERY == 0 or run.phase != PilotRun.IDLE:
		orbit = _orbit_sign(tick, ship.uid)
		_steer(ship)


## The ship's own think: step away from a hunting turret (unless standing firm), note whether a rock lies across
## the line to its slot, and set the energy routing.
func _think_ship(ship: Ship) -> void:
	# (The size first: a large ship never steps away, so it does not look for the turret.)
	if ship.size_class < Rules.SIZE_LARGE:
		var hunter := senses.turret_targeting(ship)
		if hunter != null and not holds_position(world, profile):
			evade_until = world.tick_count + 150
			evade_from = hunter.global_position
			evade_t = 2.5
	if sq.engine.has("mode"):
		var slot := SquadronThink.slot_of(world, sq, ship)
		var d := ship.global_position.distance_to(slot)
		rock_between = d > DIRECT_MAX or not world.asteroids.segment_hit(ship.global_position, slot, ship.radius + 8.0).is_empty()
	systems.set_energy_and_shields(ship)
	# Vent by the pilots' own rule (PilotVent), from this ship's own energy and its own danger.
	vent.think(ship)


## Every steer: step away from a turret, fly an Attack, or fight the squadron's target inside the leash, else fly to
## the slot (standing still while the squadron has just lost its target).
func _steer(ship: Ship) -> void:
	var e := sq.engine
	if not e.has("mode"):
		return
	_me_uid = ship.uid
	var c := ship.controls
	var tick := world.tick_count
	var mode := str(e["mode"])
	# (The other two notes this steer asks about, read once: nothing writes them during a ship's steer.)
	var guide := int(e.get("guide", -1))
	var anchored := bool(e.get("anchored", false))
	# The seconds of stepping away left, kept in the parent's own member so a check can read both brains alike.
	evade_t = maxf(0.0, float(evade_until - tick) / 60.0)
	if tick < evade_until:
		var away := (ship.global_position - evade_from).normalized()
		goal = evade_from + away * 2600.0
		target = null
		lock_target = null
		intent = ""
		state = "lane"
		combat.steer(ship)
		return
	var t: Unit = null
	var tu := int(e.get("target", 0))
	if tu != 0:
		t = world.orders.unit_by_uid(tu)
		if t != null and (not is_instance_valid(t) or not t.alive):
			t = null
	# The enemy mothership out of our sight is not stood off or fought (TeamState.ms_in_sight).
	if t is Mothership and not world.teams[ship.team].ms_in_sight(t):
		t = null
	if t == null and PilotCombat.has_broadside(ship):
		combat.forget_exposure()
	if mode == "attack" and t != null:
		target = t
		lock_target = t
		intent = "push"
		state = "lane"
		goal = PilotTargeting.standoff(ship, t, ship.global_position)
		combat.steer(ship)
		return
	spacing_s = float(e.get("spacing", 110.0))
	jungle = bool(e.get("jungle", false))
	var slot := SquadronThink.slot_from(world, e, ship, mode, guide, anchored)
	# The big ships' fight code holds its station on the brain's goal: the slot.
	goal = slot
	intent = ""
	_mode = mode
	_guide = guide
	_anchored = anchored
	if mode == "retreat":
		_retreat_steer(ship, t, slot)
		return
	var fighting := false
	if t != null:
		target = t
		lock_target = t
		fighting = not combat.target_far(ship)
		if fighting:
			var lp: Vector2 = slot if str(e.get("leash", "slot")) == "slot" else (e.get("leash_at", slot) as Vector2)
			if ship.global_position.distance_to(lp) > float(e.get("chase", SquadronRules.HOLD_CHASE)):
				fighting = false
		if not fighting:
			target = null
			lock_target = null
	else:
		target = null
		lock_target = null
	c.fire = false
	c.boost = false
	c.special = false
	if fighting:
		combat.fight(ship)
	else:
		if run.phase != PilotRun.IDLE:
			run.abandon()
		if t == null and int(e.get("idle_t", SquadronRules.RESUME_TICKS)) < SquadronRules.RESUME_TICKS and anchored:
			# A fight just ended: stand still for a moment before going back to the slot.
			var sticks := SquadEngine.stick_values(Vector2.ZERO, ship.velocity, ship.rotation)
			c.forward = sticks.x
			c.strafe = sticks.y
			c.aim_point = c.face_point
		else:
			_told = true
			_fly_to(ship, slot)
			_told = false
			if ship.uid == guide and bool(e.get("catching", false)) and mode != "escort":
				c.forward = minf(c.forward, SquadronRules.CATCH_THROTTLE)
				c.boost = false
			# On a Move the leash is counted from the destination and refuses the fight all the way there: the leading ship
			# still takes its shots on the way, with no target on the brain (no turn, no chase, no other energy setting).
			if mode == "move" and t != null and ship.uid == guide and not anchored:
				_take_shot(ship, t)
	if ship.run_mount != null:
		run.settle(ship)


## The steer of a Retreat: fly to `slot` (the next point of the route, or the formation slot round the guide) and never turn
## for the enemy, but take the shots the pilot brain's own retreat takes (_take_shot) at the squadron's one target `t` (picked by the
## fire setting: none under hold fire). The attack run of a
## Bomber is dropped. The leash and the chase of the squadron's plan are not read: a chase of nothing would switch the guns off.
## A capital ship flies with the pilots' own braking flight (PilotFlight.travel), the rest with the slot flying.
func _retreat_steer(ship: Ship, t: Unit, slot: Vector2) -> void:
	var c := ship.controls
	target = t
	lock_target = t
	c.fire = false
	c.boost = false
	c.special = false
	if run.phase != PilotRun.IDLE:
		run.abandon()
	if RtsHulls.is_capital(sq.hull_id):
		# A capital ship brakes into its berth with the pilots' own flying (the slot flying circles a spot a heavy hull cannot stop on).
		flight.travel(ship, slot, 160.0)
	else:
		# (The notes _steer() read, which is the only caller.)
		_told = true
		_fly_to(ship, slot)
		_told = false
	c.aim_point = c.face_point
	if t != null and ship.run_mount == null:
		_take_shot(ship, t)
	if ship.run_mount != null:
		run.settle(ship)


## A shot on the way, with no turn for it: with `t` inside the main gun's reach and already in front of the nose (a small
## ship within 0.25 radian, a ship whose first mount is fixed within 0.1, a big ship's turrets swing on their own) the
## guns are aimed at it and fire. Writes only the aim point and the trigger; no shot during a Bomber's torpedo run.
func _take_shot(ship: Ship, t: Unit) -> void:
	if ship.run_mount != null:
		return
	var c := ship.controls
	var to_t := t.global_position - ship.global_position
	var arc_ok := not ship.is_small() or absf(Util.ang_diff(ship.rotation, to_t.angle())) < 0.25
	if not ship.is_small() and not ship.mounts.is_empty() and ship.mounts[0].mount_type == WeaponMount.FIXED:
		arc_ok = absf(Util.ang_diff(ship.rotation, to_t.angle())) < 0.1
	if to_t.length() < PilotTargeting.main_reach(ship) and arc_ok:
		c.aim_point = t.global_position
		c.fire = true
		# A ship whose main gun is a bolt gun takes the shot only when a bolt pressed now would
		# hit (the pilots' own press test), so a shot on the way is not a held trigger.
		var bolt := PilotCombat.bolt_main(ship)
		if bolt != null:
			c.fire = combat.bolt_press_ok(ship, bolt, t, c.face_point)


## Fly to `slot` with no target. Past a rock it is the wingman's route flying; otherwise the wingman's velocity rule with one change: the
## speed that closes on the slot is held to what the ship's own brakes can stop in the distance left (a heavy hull with weak brakes
## overshot the slot and swung round it without that).
func _fly_to(ship: Ship, slot: Vector2) -> void:
	if rock_between:
		super(ship, slot)
		return
	var c := ship.controls
	var p := ship.global_position
	var d := p.distance_to(slot)
	route_goal = Vector2.INF
	if path_goal != Vector2.INF:
		path = PackedVector2Array()
		path_goal = Vector2.INF
	# The squadron's notes, read once for the two questions below (by the steer that calls, else here).
	var e := sq.engine
	var mode := _mode if _told else str(e.get("mode", "idle"))
	var guide := _guide if _told else int(e.get("guide", -1))
	var first := _me_uid == guide
	var own := first or (_anchored if _told else bool(e.get("anchored", false))) or mode == "stop" or mode == "attack"
	# The velocity the place moves with (_place_velocity()'s rule). Only an escort asks it; `led`, the unit followed, is
	# kept for the closing below.
	var led: Variant = null
	var vel := Vector2.ZERO
	if mode == "escort":
		vel = _place_velocity()
	elif not own:
		led = world.by_uid.get(guide)
		if led != null and is_instance_valid(led) and (led as Unit).alive:
			vel = (led as Unit).velocity
	var brake := minf(ship.f_reverse, ship.f_strafe)
	if brake <= 0.0:
		brake = ship.f_accel
	var close := (slot - p) * SquadEngine.SLOT_PULL
	close = close.limit_length(sqrt(2.0 * BRAKE_SHARE * brake * d))
	# It follows the charge of an escort, or the guide while that one moves; the guide of a long Move boosts for itself.
	# Closing up, the cheap questions first: without a booster, on the lane road or in the jungle there is none; the map is
	# asked only when there is something to close up on.
	var closing := false
	if ship.can_boost and not ship.slip and not jungle:
		# A guide that is dead but not yet freed still counts here (closes_up()), though its velocity did not above.
		if mode == "escort":
			led = world.by_uid.get(int(e.get("charge", -1)))
		var far := mode == "move" and first and d > SquadEngine.MOVE_BOOST_DIST
		closing = SquadEngine.closes_up(ship, led, d, spacing_s, true, far) and world.map.in_open_lane(p) and world.map.in_open_lane(slot)
	var wanted := (vel + close).limit_length(ship.f_max * (ship.f_boost_cap if closing else 1.0))
	SquadEngine.drive(ship, wanted, closing)
	if wanted.length() > 20.0:
		c.face_point = p + wanted.normalized() * 400.0
	else:
		c.face_point = p + Vector2.from_angle(_place_heading()) * 400.0
	c.aim_point = c.face_point
	c.boost = (closing or (SquadEngine.may_boost(d, spacing_s, true, true) and not jungle and ship.can_boost and world.map.in_open_lane(p) and world.map.in_open_lane(slot))) and ship.energy.fraction() > BOOST_ENERGY
	flight.avoid_rocks(ship)


## The velocity the place itself moves with: the charge's in an escort, the guide's for a follower on the move,
## none for the guide, for ships holding slots round an anchor and for a Stop.
func _place_velocity() -> Vector2:
	var e := sq.engine
	var mode := str(e.get("mode", "idle"))
	if mode == "escort":
		var charge := world.orders.unit_by_uid(int(e.get("charge", 0)))
		return charge.velocity if charge != null else Vector2.ZERO
	if mode == "stop" or mode == "attack" or bool(e.get("anchored", false)) or _me_uid == int(e.get("guide", -1)):
		return Vector2.ZERO
	var g: Variant = world.by_uid.get(int(e.get("guide", -1)))
	if g != null and is_instance_valid(g) and (g as Unit).alive:
		return (g as Unit).velocity
	return Vector2.ZERO


## The heading (radians) the squadron faces: the frozen heading round an anchor, the charge's in an escort,
## else the guide's.
func _place_heading() -> float:
	var e := sq.engine
	if str(e.get("mode", "idle")) == "escort":
		var charge := world.orders.unit_by_uid(int(e.get("charge", 0)))
		return charge.rotation if charge != null else 0.0
	if bool(e.get("anchored", false)):
		return deg_to_rad(float(e.get("heading", 0.0)))
	var g: Variant = world.by_uid.get(int(e.get("guide", -1)))
	if g != null and is_instance_valid(g) and (g as Unit).alive:
		return (g as Unit).rotation
	return 0.0

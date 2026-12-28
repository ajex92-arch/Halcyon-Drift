class_name Minion
extends Unit
## WHAT THIS IS: a minion: one of the small computer-flown ships that each
## mothership sends down the three lanes in waves. One minion is not clever
## or strong, but together they push the lanes, keep enemy turrets busy and
## pay money to whoever shoots them down. DESIGN.md A8.
##
## HOW IT WORKS:
##   - Types: three, Snub-Fighter ("fighter"), Light Bomber ("bomber") and
##     Patrol Leader ("corvette"). A lane's wave (MinionDirector, Minions.WAVES)
##     is 1 Patrol Leader, 3 Snub-Fighters and 1 Light Bomber on the top and
##     bottom lanes and 2 Patrol Leaders, 5 Snub-Fighters and 4 Light Bombers
##     on the middle lane. `mtype` says which one this is; Minions.TYPES
##     holds its numbers (hull, speed, guns...).
##   - Walking the lane: with nobody to fight, a minion follows its lane's
##     points toward the enemy base at the wave's shared pace
##     (Minions.FORMATION_SPEED), so the wave stays together. The last
##     stretch goes to wherever the enemy mothership is now (it can move
##     from 20:00). A minion that starts outside its lane's corridor (its
##     mothership is parked up another lane) first follows the big-ship
##     route graph to the lane (World.lane_path_from). A minion that gets
##     outside the corridor later (after a chase, or pushed by rocks) aims
##     back at the lane line (MinionFlight.lane_move, `lane_line`).
##   - Picking a fight ("aggro", the gaming word for who a computer enemy
##     attacks): four times a second it looks around (MinionTargeting). It
##     likes, from most to least: an enemy ship that just hurt one of our
##     ships nearby, enemy minions, enemy structures, drones and wards, any
##     other enemy ship. Each liking is a head start in distance, so a much
##     nearer enemy can still win (the exact scores are in
##     MinionTargeting). Bombers prefer structures and bigger hulls. A
##     minion keeps its target until something scores 600 or more better
##     (MinionTargeting.RETARGET_MARGIN), never chases more than LEASH away
##     from its lane, and never picks (or keeps) a target that a rock hides.
##   - Fighting: each type flies its own way (MinionFlight): fighters circle
##     the target, bombers make straight attack runs, the Patrol Leader keeps
##     its distance. Fighters and bombers have fixed guns, so they turn the nose
##     to the aim point (the lead point, see `aim_pt`) and only fire while
##     the nose is on it.
##   - Damage rules live in Combat. While the damage modifiers are kept,
##     minions do x0.35 damage to turrets and x0.5 to motherships, so a wave
##     alone chips a turret slowly, but it keeps the turret busy while pilots
##     attack it. With the damage modifiers removed, a minion's hit does its
##     raw damage to every target, scaled only by its own strength
##     (Minion.stat_scale: match-time growth and Reinforced Waves research).
##   - A minion may carry an `order` instead of the lane walk (see `order`
##     below); nothing gives one now, so every minion walks its lane.
##   - Saving work: there are many minions, so the costly parts are spread
##     out. The game moves forward in small steps called ticks (60 per
##     second). Choosing a target and checking for rocks happen 4 times a
##     second (at different moments for different minions); steering and
##     shooting happen on every second tick (half the minions on each
##     tick); only "move by our velocity" runs on every tick.
##
## WHO USES IT: MinionDirector launches minions (World.spawn_minion ->
## WorldSpawner, which calls setup()) and changes their `order` and lane
## (set_lane()). World calls sim_update() every tick. Combat damages them
## and calls on_killed(); Economy pays the kill bounty from mdef. UnitVisual
## draws them by mtype; AI pilots and admirals count them by `lane`.

## How far (world units; 1 world unit is about one pixel at normal zoom) a
## minion may chase away from its "anchor" (the nearest point of its lane,
## or its ordered spot). Enemies further than this from the anchor are
## ignored, and a target that gets that far is let go.
const LEASH := 2200.0

# --- what it is ------------------------------------------------------------------------

## The minion type: "fighter", "bomber" or "corvette" (a key of
## Minions.TYPES). UnitVisual picks its drawing by this.
var mtype := "fighter"
## The lane it pushes: "top", "mid" or "bot" (MapLayout.LANE_ORDER).
var lane := "mid"
## This type's data row from Minions.TYPES (Economy reads its "bounty").
var mdef: Dictionary
## Its guns (WeaponMount). The first one sets the fighting range and the
## round speed used for aiming.
var mounts: Array[WeaponMount] = []
## Where walk() was last told by the corridor question that this minion is inside, and how far from that spot it is sure to
## be inside still (-1: nothing is kept). Any leg's distance changes by no more than the minion moves, so within
## lane_half less its distance to the leg that said yes (and 1 unit for rounding) the answer is still yes. Only walk()
## reads them; a write of `lane_line` or `lane_half` forgets them.
var _in_at := Vector2.ZERO
var _in_r := -1.0  # How far from _in_at the yes still holds.
## The lane's points, in world positions, from where it joined the lane to
## the enemy end (World.lane_path_from).
var path := PackedVector2Array()
## Which point of `path` it is flying to now (an index into `path`).
var path_i := 0
## The whole centre line of its lane, walked from its own end to the enemy's
## (MapLayout.lane_points). MinionFlight.lane_move measures how far it has
## strayed from it, and aims back at it, with this.
var lane_line := PackedVector2Array():
	set(v):
		lane_line = v
		_in_r = -1.0
## Half the width of its lane's corridor (MapLayout.LANES "half"): a minion
## further than this from `lane_line` is outside the corridor.
var lane_half := 900.0:
	set(v):
		lane_half = v
		_in_r = -1.0
## The leg of `lane_line` this minion was last found inside the corridor on: where MinionFlight._in_corridor() looks
## first. Only a hint: nothing else reads it.
var lane_leg := 0
## The enemy it is fighting, or null for nobody.
var target: Unit = null
## Seconds until its next "think" (target choice and rock check).
var think_t := 0.0
## True for a minion the free waves launched (MinionDirector sets it where it launches a queued
## minion): the practice range's Freeze waves removes these and no others.
var free_wave := false

# --- how it flies and fights (filled in from Minions.TYPES) ----------------------------

## Top speed, in world units per second.
var speed := 400.0
## How fast it can change its velocity, in world units per second, per
## second. MinionFlight.steer uses Minions.ALONG_ACCEL_MUL of it to speed up
## or slow down and Minions.SIDE_ACCEL_MUL of it to bend the path.
var accel := 400.0
## How fast it swings its nose, in radians per second (a radian is about 57
## degrees).
var turn := 2.0
## How far it looks for enemies to fight, in world units.
var aggro := 1000.0
## How sloppy its aim is, as a fraction of the distance to the target:
## 0.035 means up to 35 world units off at 1,000 away.
var aim_error := 0.03
## +1 or -1: which way it circles a target (a coin toss at birth).
var orbit := 1.0
## What the minion is told to do. One of:
##   {"type": "lane"} (the default) or {"type": "lane", "lane": id}:
##     walk the lane;
##   {"type": "move", "pos": Vector2} or {"type": "hold", "pos": Vector2}:
##     go to that spot and fight around it (both work the same way here).
## Nothing sets a minion's order now, so it stays the lane walk.
var order := {"type": "lane"}
## Strength multiplier on its hull, shield and gun damage (1.0 = normal).
## It grows with match time (+7% per full 5 minutes) and with the team's
## minion research; WorldSpawner.spawn_minion() works it out.
var stat_scale := 1.0

# --- working memory --------------------------------------------------------------------

## This think's aiming error: an arrow that is multiplied by the distance
## to the target and added to the aim point. It changes only at each think,
## so the aim is steadily off rather than shaking.
var _aim_offset := Vector2.ZERO
## The push away from nearby asteroids found at the last think (a velocity
## change per second, in world units per second, per second).
var _rock_push := Vector2.ZERO
## Seconds the minion has been held still by the rocks (MinionFlight.lane_move).
var _pin_t := 0.0
## Seconds left in which the rock push is off for it after it was pinned too long.
var _unpin_t := 0.0
## Flips on every tick; on ticks where it becomes true the minion only moves
## (see sim_update()).
var _skip := false
## A reusable list for searching the spatial hash (World.unit_hash, a grid
## that quickly finds the units near a point), so no new list is made on
## every search.
var _scratch: Array = []
## A reusable list for the asteroid search in Steer.avoid_rocks().
var _rocks := PackedInt32Array()
## The first gun's round speed (world units per second), for leading shots.
## setup() reads it once from the gun's data.
var _round_speed := 1000.0
## Where this minion aims at this step (world position): the lead point plus
## its aiming error. MinionFlight turns the nose of a fixed-gun minion
## toward it, and sim_update() lets a fixed gun fire only while the nose is
## on it.
var aim_pt := Vector2.ZERO


## Set the minion up for team `t` as a `type_id` on lane `lane_id`, at
## point `at`. `match_scale` becomes stat_scale. WorldSpawner.spawn_minion()
## calls this right after World gave it its uid. It draws two random
## numbers, in this order: its circling side, then its first think delay.
func setup(w: World, t: int, type_id: String, lane_id: String, at: Vector2, match_scale: float) -> void:
	# Step 1: who and what we are, and this type's numbers. Hull and shield
	# grow with the strength multiplier.
	world = w
	team = t
	mtype = type_id
	lane = lane_id
	kind = Unit.K_MINION
	mdef = Minions.TYPES[type_id]
	size_class = int(mdef["size"])
	radius = float(mdef["radius"])
	stat_scale = match_scale
	hull_max = float(mdef["hull"]) * stat_scale
	hull = hull_max
	# One shared shield pool (no zones), refilling at 10% of the type's base
	# shield per second after 4 s without a hit.
	shields = ShieldZones.new()
	shields.setup(float(mdef["shield"]) * stat_scale, float(mdef["shield"]) * 0.1, 4.0, true)
	# The type's pace (Minions.pace()): the Snub-Fighter flies at
	# Rules.SMALL_CRAFT_PACE of its row's top speed and accel; the Light Bomber
	# (its row says 1.0) and the Patrol Leader (size class 1) at 1.0.
	var pace := Minions.pace(type_id)
	speed = float(mdef["speed"]) * pace
	accel = AiSet.minion(team, type_id, "accel", float(mdef["accel"])) * pace
	turn = AiSet.minion(team, type_id, "turn", float(mdef["turn"]))
	aggro = float(mdef["aggro"])
	aim_error = AiSet.minion(team, type_id, "aim_error", float(mdef["aim_error"]))
	vision_radius = float(mdef["vision"])
	display_name = mdef["label"]
	# Step 2: circle left or right (a coin toss), start where we were
	# launched, facing the same way as our mothership. Minions take no part
	# in physics bumps (layer and mask 0): they move by setting `position`.
	orbit = 1.0 if randf() < 0.5 else -1.0
	position = at
	rotation = w.mothership(t).rotation
	collision_layer = 0
	collision_mask = 0
	# Step 3: the guns, all on the nose, each free to swing 150 degrees
	# either side. A gun whose data has a "prefer" entry picks its own
	# targets (an AUTO mount, like point defense); the first gun of a
	# medium-or-bigger minion (the corvette) swings toward the aim point (a
	# TURRET mount); anything else fires straight ahead (FIXED).
	var ai_on := AiSet.active()  # asked once: without --ai-set no gun builds a key or reads the table
	var first := true
	for wid: String in mdef["weapons"]:
		var wd: Dictionary = Weapons.get_def(wid)
		var mtype_name := "fixed"
		if wd.has("prefer"):
			mtype_name = "auto"
		elif size_class >= Rules.SIZE_MEDIUM and first:
			mtype_name = "turret"
		mounts.append(WeaponMount.new(self, wid, mtype_name, Vector2(radius, 0), 150.0))
		first = false
		# A test's own damage for this gun (--ai-set), on the mount's own copy.
		if ai_on:
			var own_dmg := AiSet.value(team, wid + "_dmg", -1.0)
			if own_dmg >= 0.0:
				var own: Dictionary = mounts[-1].def.duplicate()
				own["dmg"] = own_dmg
				mounts[-1].def = own
	# The first gun's round speed, used to aim (looked up once here instead
	# of on every fight step).
	_round_speed = float(mounts[0].def.get("speed", 1000.0))
	# Step 4: our lane's path, a random first think delay (0 to 0.25 s, so
	# minions launched together don't all think on the same tick), and
	# which half of the ticks we act on (by our uid being even or odd).
	set_lane(lane_id)
	think_t = randf() * 0.25
	_skip = uid % 2 == 0


## Switch to lane `lane_id` and get that lane's path from where we are now.
## setup() calls it.
func set_lane(lane_id: String) -> void:
	lane = lane_id
	path = world.lane_path_from(lane_id, team, position)
	path_i = 0
	lane_line = MapLayout.lane_points(lane_id, team)
	lane_half = float(MapLayout.LANES[lane_id]["half"])


## One tick of `tick_dt` seconds. World calls it every tick. Moving happens
## every tick; thinking, steering and shooting only on every second tick
## (see "Saving work" at the top).
func sim_update(tick_dt: float) -> void:
	if not alive:
		return
	# Step 1: move by our velocity (cheap, every tick), then act only on
	# every second tick. On those ticks `dt` covers both ticks.
	position += velocity * tick_dt
	_skip = not _skip
	if _skip:
		return
	var dt := tick_dt * 2.0
	# Step 2: timers: the hit flash, the shield refill, and the next think
	# (every 0.25 s). With profiling on, the think is also timed (in
	# microseconds, added up in world.prof["m_think"]).
	if flash > 0.0:
		flash = maxf(0.0, flash - dt)
	shields.tick(dt, 1.0)
	think_t -= dt
	if think_t <= 0.0:
		think_t = 0.25
		if world.profiling:
			var tt := Time.get_ticks_usec()
			_think()
			world.prof["m_think"] = int(world.prof.get("m_think", 0)) + (Time.get_ticks_usec() - tt)
		else:
			_think()
	# Step 3: by default aim 500 straight ahead and hold fire.
	var aim := position + Vector2.from_angle(rotation) * 500.0
	var firing := false
	if target != null and is_instance_valid(target) and target.alive:
		# Step 4: a target to fight. Aim where it will be when our round
		# gets there (a "lead" shot, using the first gun's round speed and
		# 35% of our own velocity), plus our steady aiming error, which
		# grows with the distance.
		var tp := MinionTargeting.target_point(self)
		var d := position.distance_to(tp)
		var m0 := mounts[0]
		var reach := m0.reach
		var lead := Util.lead_point(position, velocity * 0.35, tp, target.velocity, _round_speed)
		aim = lead + _aim_offset * d
		aim_pt = aim
		# Fly our type's fighting pattern, and fire once it is in reach.
		# (Against a mothership the distance is to its keel line, and its
		# radius is not added.)
		MinionFlight.combat_move(self, tp, d, reach, dt)
		firing = d < reach + (0.0 if target is Mothership else target.hit_radius())
		# A fixed gun fires along the nose, so it fires only while the nose is
		# on the aim point: within the angle that the target (its hit radius plus
		# 15) covers at that distance, but between 0.08 and 0.3 rad. (Playtest:
		# a quarter of the bomber torpedoes were fired 90 degrees or more off
		# the target.)
		if m0.mount_type == WeaponMount.FIXED and firing:
			var trad := 170.0 if target is Mothership else target.hit_radius()
			var ad := aim.distance_to(position)
			var tol := clampf(atan2(trad + 15.0, maxf(1.0, ad)), 0.08, 0.3)
			firing = absf(Util.ang_diff(rotation, (aim - position).angle())) < tol
	else:
		# Step 5: no target: forget it and walk the lane (or follow orders).
		target = null
		MinionFlight.lane_move(self, dt)
	# Step 6: every gun takes its turn. Damage is scaled by stat_scale, and
	# minion shots are free (no battery, so null).
	for m in mounts:
		# A nose gun at rest takes the short way (WeaponMount.rest()).
		if not firing and m.mount_type == WeaponMount.FIXED and m.run == null and not m.is_beam:
			m.rest(dt, 1.0)
		else:
			m.update(dt, aim, firing, 1.0, stat_scale, 1.0, null)


## One step of `dt` seconds with no target: down the lane (or to the ordered spot). It is MinionFlight's lane_move()
## written in one body (speed: a walking minion's step is the commonest thing in a match), with steer(), rock_push() and
## face() in it: the same sums in the same order, the velocity worked on in one local and written back once. A change to
## MinionFlight's steer(), rock_push() or face() is made here too. MinionFlight.lane_move() calls this.
func walk(dt: float) -> void:
	var goal: Vector2
	# Step 1: where to go. A "move" or "hold" order goes to the ordered spot (both work the same way here).
	match str(order.get("type", "lane")):
		"move", "hold":
			goal = order.get("pos", position)
		_:
			# No lane points at all: head straight for the enemy mothership.
			if path.is_empty():
				goal = world.mothership(1 - team).position
			else:
				# Move on to the next lane point once within 700 of this one.
				path_i = Steer.advance(path, path_i, position, 700.0)
				goal = path[path_i]
				# Lanes end at the enemy base; the mothership may have moved
				# (from 20:00), so the last leg goes to where it is now.
				if path_i >= path.size() - 1:
					var ems := world.mothership(1 - team)
					if ems != null and ems.alive:
						goal = ems.position
				elif not position.distance_to(_in_at) < _in_r:
					# A minion outside its lane's corridor (it chased a target or was pushed by rocks) aims
					# back at the lane line, REJOIN_AHEAD further on, not at the far corner: that would
					# take it tens of seconds to come back, flying along the jungle's edge.
					if MinionFlight._in_corridor(self):
						# Kept for the next steps (see _in_at).
						_in_at = position
						_in_r = lane_half - position.distance_to(Util.closest_on_segment(position, lane_line[lane_leg], lane_line[lane_leg + 1])) - 1.0
					else:
						var line := Util.project_on_polyline(position, lane_line)
						if float(line["dist"]) > lane_half:
							goal = Util.polyline_at(lane_line, float(line["s"]) + MinionFlight.REJOIN_AHEAD)
	# Step 2: the wanted velocity: straight at the goal at the wave's pace (never faster than
	# Minions.FORMATION_SPEED), slowing down within 300 of it (stopping within 1).
	var max_s := minf(speed, Minions.FORMATION_SPEED)
	var to := goal - position
	var d := to.length()
	var want := Vector2.ZERO
	if d >= 1.0:
		want = to / d * (max_s if d > 300.0 else max_s * d / 300.0)
	# Step 3: change the velocity toward it, as MinionFlight.steer() does.
	var vel := velocity
	var along_max := accel * Minions.ALONG_ACCEL_MUL * dt
	var speed_sq := vel.length_squared()
	if speed_sq <= Minions.MIN_HEADING_SPEED * Minions.MIN_HEADING_SPEED:
		vel = vel.move_toward(want, along_max)
	else:
		var dv := want - vel
		var heading := vel / sqrt(speed_sq)
		var along := dv.dot(heading)
		var side := dv.dot(heading.orthogonal())
		var side_max := accel * Minions.SIDE_ACCEL_MUL * dt
		var reach := (along * along) / (along_max * along_max) + (side * side) / (side_max * side_max)
		if reach <= 1.0:
			vel = want
		else:
			vel += dv / sqrt(reach)
	# Step 4: the rock push, as MinionFlight.rock_push() does ("going": the goal is still more than 300 away).
	if _unpin_t > 0.0:
		_unpin_t -= dt
	else:
		vel += _rock_push * dt
		if vel.length_squared() < MinionFlight.PINNED_SPEED * MinionFlight.PINNED_SPEED and d > 300.0 and _rock_push != Vector2.ZERO:
			_pin_t += dt
			if _pin_t >= MinionFlight.PINNED_S:
				_pin_t = 0.0
				_unpin_t = MinionFlight.UNPIN_S
		else:
			_pin_t = 0.0
	velocity = vel
	# Step 5: face the way we fly (MinionFlight.face()), but only when moving faster than
	# Minions.MIN_HEADING_SPEED, so a nearly still minion doesn't spin on the spot.
	if vel.length_squared() > Minions.MIN_HEADING_SPEED * Minions.MIN_HEADING_SPEED:
		rotation = Util.wrap_angle(rotation + clampf(Util.ang_diff(rotation, vel.angle()), -turn * dt, turn * dt))


## Four times a second: choose a target, roll a fresh aiming error and look
## for asteroids ahead.
func _think() -> void:
	MinionTargeting.pick_target(self)
	# A fresh, steady aiming error each think: low skill, but not random
	# noise. Its direction and its size (up to aim_error) are two random
	# numbers, drawn in that order.
	_aim_offset = Vector2.from_angle(randf() * TAU) * aim_error * randf()
	# The push away from asteroids, looking half a second ahead.
	_rock_push = Steer.avoid_rocks(world.asteroids, position, radius, velocity * 0.5, _rocks)


## Combat.kill() calls this when we die: a small explosion in our team's
## colour, 1.5x our size. (Economy pays the bounty separately.)
func on_killed(_info: DamageInfo) -> void:
	world.effects.explosion(position, radius * 1.5, Palette.team(team))
